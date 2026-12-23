-- ============================================================================
-- PAQUETE 3 (PENDIENTE DE APROBACIÓN — SOLO DESARROLLO LOCAL)
-- Fecha: 2026-12-23
--   1. ossum_contact_id obligatorio en sync_instrumentador_from_ossum.
--   2. Protección de datos bancarios relacionados (CBU, alias, banco).
--   3. Validación de nombres incompatibles.
--   4. Protección del webhook surgery.sheet_completed cuando la identidad no
--      tiene empresa verificada / coincide con la cirugía, + cola de
--      reprocesamiento idempotente (ossum_webhook_pending_identities).
--   5. Lock dual (documento + ossum_contact_id).
-- ============================================================================

ALTER TABLE public.reportes
  ADD COLUMN IF NOT EXISTS ossum_company_id TEXT;

CREATE TABLE IF NOT EXISTS public.ossum_webhook_pending_identities (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  reporte_id BIGINT NOT NULL UNIQUE,
  external_id TEXT,
  instrumentador_dni TEXT,
  reason TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'reprocessed')),
  payload_snapshot JSONB,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  reprocessed_at TIMESTAMPTZ
);

CREATE OR REPLACE FUNCTION public.normalize_person_name_tokens(p_name TEXT)
RETURNS TEXT[]
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT COALESCE(
    array_agg(DISTINCT tok ORDER BY tok),
    ARRAY[]::TEXT[]
  )
  FROM unnest(
    regexp_split_to_array(
      trim(regexp_replace(
        translate(lower(COALESCE(p_name, '')), 'áéíóúüñàèìòù', 'aeiouunaeiou'),
        '[^a-z0-9\s]+', ' ', 'g'
      )),
      '\s+'
    )
  ) AS tok
  WHERE tok <> '' AND length(tok) > 1;
$$;

CREATE OR REPLACE FUNCTION public.sync_instrumentador_from_ossum(
  p_item JSONB,
  p_company_id TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_norm_dni JSONB;
  v_norm_cuil JSONB;
  v_dni_8 TEXT;
  v_dni_storage TEXT;
  v_ossum_id TEXT;
  v_company_id TEXT;
  v_nombre TEXT;
  v_matched public.instrumentadores%ROWTYPE;
  v_res JSONB;
  v_status TEXT;
  v_target_dni TEXT;
  v_patch_count INTEGER := 0;
  v_new_id UUID;
  v_in_cbu TEXT;
  v_in_alias TEXT;
  v_in_banco TEXT;
  v_cur_cbu TEXT;
  v_cur_alias TEXT;
  v_cur_banco TEXT;
  v_tok_cur TEXT[];
  v_tok_in TEXT[];
  v_lock_a TEXT;
  v_lock_b TEXT;
BEGIN
  -- 1. Aislamiento estricto: company_id y ossum_contact_id obligatorios
  v_company_id := NULLIF(trim(COALESCE(p_company_id, '')), '');
  IF v_company_id IS NULL THEN
    RETURN jsonb_build_object('outcome', 'conflict', 'reason', 'missing_company_id');
  END IF;

  v_ossum_id := NULLIF(trim(COALESCE(p_item->>'ossum_contact_id', '')), '');
  IF v_ossum_id IS NULL THEN
    RETURN jsonb_build_object('outcome', 'conflict', 'reason', 'missing_ossum_contact_id');
  END IF;

  v_norm_dni := public.normalize_ar_document(p_item->>'dni');
  IF NOT COALESCE((v_norm_dni->>'valid')::boolean, false) THEN
    RETURN jsonb_build_object('outcome', 'conflict', 'reason', COALESCE(v_norm_dni->>'reason', 'invalid_dni'));
  END IF;

  v_dni_8 := v_norm_dni->>'dni_canonical_8';
  v_dni_storage := v_norm_dni->>'dni_storage';

  IF NULLIF(trim(COALESCE(p_item->>'cuil', '')), '') IS NOT NULL THEN
    v_norm_cuil := public.normalize_ar_document(p_item->>'cuil');
    IF NOT COALESCE((v_norm_cuil->>'valid')::boolean, false)
       OR (v_norm_cuil->>'dni_canonical_8') <> v_dni_8 THEN
      RETURN jsonb_build_object('outcome', 'conflict', 'reason', 'dni_cuil_mismatch');
    END IF;
  END IF;

  v_nombre := trim(COALESCE(p_item->>'nombre_completo', ''));

  -- Lock concurrente determinístico sobre documento y ossum_contact_id
  v_lock_a := 'inst_doc_' || v_dni_8;
  v_lock_b := 'inst_ossum_' || v_company_id || '_' || v_ossum_id;
  IF v_lock_a <= v_lock_b THEN
    PERFORM pg_advisory_xact_lock(hashtext(v_lock_a));
    PERFORM pg_advisory_xact_lock(hashtext(v_lock_b));
  ELSE
    PERFORM pg_advisory_xact_lock(hashtext(v_lock_b));
    PERFORM pg_advisory_xact_lock(hashtext(v_lock_a));
  END IF;

  -- 2. Verificar vinculación previa por ossum_contact_id
  SELECT * INTO v_matched
  FROM public.instrumentadores
  WHERE ossum_contact_id = v_ossum_id
  LIMIT 1;

  IF FOUND THEN
    IF v_matched.ossum_company_id IS DISTINCT FROM v_company_id THEN
      RETURN jsonb_build_object('outcome', 'conflict', 'reason', 'company_scope_mismatch');
    END IF;
    IF (public.normalize_ar_document(v_matched.dni)->>'dni_canonical_8') <> v_dni_8 THEN
      RETURN jsonb_build_object('outcome', 'conflict', 'reason', 'contradictory_document_for_ossum_contact_id');
    END IF;
  END IF;

  -- 3. Resolver identidad documental dentro de la transacción
  v_res := public.resolve_instrumentador_identity(v_dni_8);
  v_status := v_res->>'status';

  IF v_status IN ('inactive', 'pending_review') THEN
    RETURN jsonb_build_object('outcome', 'skipped_inactive', 'status', v_status);
  END IF;

  IF v_status IN ('found', 'consolidated') THEN
    v_target_dni := v_res->'instrumentador'->>'dni';
    SELECT * INTO v_matched FROM public.instrumentadores WHERE dni = v_target_dni FOR UPDATE;

    IF v_matched.ossum_company_id IS NULL THEN
      RETURN jsonb_build_object('outcome', 'conflict', 'reason', 'unassigned_company_requires_explicit_link');
    END IF;

    IF v_matched.ossum_company_id <> v_company_id THEN
      RETURN jsonb_build_object('outcome', 'conflict', 'reason', 'company_scope_mismatch');
    END IF;

    IF v_matched.ossum_contact_id IS NOT NULL AND v_matched.ossum_contact_id <> v_ossum_id THEN
      RETURN jsonb_build_object('outcome', 'conflict', 'reason', 'contradictory_ossum_contact_id_for_dni');
    END IF;

    -- Validación de nombres incompatibles (si ambos tienen tokens y no comparten ninguno)
    IF v_nombre <> '' AND trim(COALESCE(v_matched.nombre_completo, '')) <> '' THEN
      v_tok_cur := public.normalize_person_name_tokens(v_matched.nombre_completo);
      v_tok_in := public.normalize_person_name_tokens(v_nombre);
      IF array_length(v_tok_cur, 1) > 0 AND array_length(v_tok_in, 1) > 0 AND NOT (v_tok_cur && v_tok_in) THEN
        RETURN jsonb_build_object('outcome', 'conflict', 'reason', 'incompatible_name_for_dni');
      END IF;
    END IF;

    -- Protección de datos bancarios relacionados (CBU + alias + banco)
    v_cur_cbu := regexp_replace(COALESCE(v_matched.cbu, ''), '\D', '', 'g');
    v_in_cbu := regexp_replace(COALESCE(p_item->>'cbu', ''), '\D', '', 'g');
    v_cur_alias := lower(trim(COALESCE(v_matched.alias_bancario, '')));
    v_in_alias := lower(trim(COALESCE(p_item->>'alias_bancario', '')));
    v_cur_banco := lower(trim(COALESCE(v_matched.banco, '')));
    v_in_banco := lower(trim(COALESCE(p_item->>'banco', '')));

    IF v_cur_cbu <> '' AND v_in_cbu <> '' AND v_cur_cbu <> v_in_cbu THEN
      RETURN jsonb_build_object('outcome', 'conflict', 'reason', 'bank_cbu_mismatch');
    END IF;
    IF v_cur_alias <> '' AND v_in_alias <> '' AND v_cur_alias <> v_in_alias THEN
      RETURN jsonb_build_object('outcome', 'conflict', 'reason', 'bank_alias_mismatch');
    END IF;
    IF v_cur_banco <> '' AND v_in_banco <> '' AND v_cur_banco <> v_in_banco THEN
      RETURN jsonb_build_object('outcome', 'conflict', 'reason', 'bank_name_mismatch');
    END IF;
    IF v_cur_cbu <> '' AND v_cur_alias = '' AND v_in_alias <> '' AND v_in_cbu = '' THEN
      RETURN jsonb_build_object('outcome', 'conflict', 'reason', 'bank_alias_unverified_without_cbu');
    END IF;
    IF v_cur_alias <> '' AND v_cur_cbu = '' AND v_in_cbu <> '' AND v_in_alias = '' THEN
      RETURN jsonb_build_object('outcome', 'conflict', 'reason', 'bank_cbu_unverified_without_alias');
    END IF;

    -- Fill missing únicamente sobre campos vacíos y sin conflictos
    UPDATE public.instrumentadores
    SET
      nombre_completo = CASE WHEN trim(COALESCE(nombre_completo, '')) = '' AND v_nombre <> '' THEN v_nombre ELSE nombre_completo END,
      email = CASE WHEN trim(COALESCE(email, '')) = '' AND NULLIF(trim(COALESCE(p_item->>'email', '')), '') IS NOT NULL THEN trim(p_item->>'email') ELSE email END,
      telefono = CASE WHEN trim(COALESCE(telefono, '')) = '' AND NULLIF(trim(COALESCE(p_item->>'telefono', '')), '') IS NOT NULL THEN trim(p_item->>'telefono') ELSE telefono END,
      lugar_trabajo = CASE WHEN trim(COALESCE(lugar_trabajo, '')) = '' AND NULLIF(trim(COALESCE(p_item->>'lugar_trabajo', '')), '') IS NOT NULL THEN trim(p_item->>'lugar_trabajo') ELSE lugar_trabajo END,
      cuil = CASE WHEN trim(COALESCE(cuil, '')) = '' AND NULLIF(trim(COALESCE(p_item->>'cuil', '')), '') IS NOT NULL THEN trim(p_item->>'cuil') ELSE cuil END,
      banco = CASE WHEN trim(COALESCE(banco, '')) = '' AND NULLIF(trim(COALESCE(p_item->>'banco', '')), '') IS NOT NULL THEN trim(p_item->>'banco') ELSE banco END,
      cbu = CASE WHEN trim(COALESCE(cbu, '')) = '' AND NULLIF(trim(COALESCE(p_item->>'cbu', '')), '') IS NOT NULL THEN trim(p_item->>'cbu') ELSE cbu END,
      alias_bancario = CASE WHEN trim(COALESCE(alias_bancario, '')) = '' AND NULLIF(trim(COALESCE(p_item->>'alias_bancario', '')), '') IS NOT NULL THEN trim(p_item->>'alias_bancario') ELSE alias_bancario END,
      ossum_contact_id = CASE WHEN trim(COALESCE(ossum_contact_id, '')) = '' THEN v_ossum_id ELSE ossum_contact_id END
    WHERE dni = v_matched.dni
      AND (
        (trim(COALESCE(nombre_completo, '')) = '' AND v_nombre <> '')
        OR (trim(COALESCE(email, '')) = '' AND NULLIF(trim(COALESCE(p_item->>'email', '')), '') IS NOT NULL)
        OR (trim(COALESCE(telefono, '')) = '' AND NULLIF(trim(COALESCE(p_item->>'telefono', '')), '') IS NOT NULL)
        OR (trim(COALESCE(lugar_trabajo, '')) = '' AND NULLIF(trim(COALESCE(p_item->>'lugar_trabajo', '')), '') IS NOT NULL)
        OR (trim(COALESCE(cuil, '')) = '' AND NULLIF(trim(COALESCE(p_item->>'cuil', '')), '') IS NOT NULL)
        OR (trim(COALESCE(banco, '')) = '' AND NULLIF(trim(COALESCE(p_item->>'banco', '')), '') IS NOT NULL)
        OR (trim(COALESCE(cbu, '')) = '' AND NULLIF(trim(COALESCE(p_item->>'cbu', '')), '') IS NOT NULL)
        OR (trim(COALESCE(alias_bancario, '')) = '' AND NULLIF(trim(COALESCE(p_item->>'alias_bancario', '')), '') IS NOT NULL)
        OR trim(COALESCE(ossum_contact_id, '')) = ''
      );

    GET DIAGNOSTICS v_patch_count = ROW_COUNT;
    IF v_patch_count > 0 THEN
      RETURN jsonb_build_object('outcome', 'updated', 'dni', v_matched.dni);
    ELSE
      RETURN jsonb_build_object('outcome', 'skipped', 'dni', v_matched.dni);
    END IF;
  END IF;

  -- 4. Alta nueva únicamente si realmente falta, tiene nombre y ossum_contact_id
  IF v_nombre = '' THEN
    RETURN jsonb_build_object('outcome', 'skipped', 'reason', 'missing_name');
  END IF;

  INSERT INTO public.instrumentadores (
    dni, nombre_completo, email, telefono, lugar_trabajo, cuil, banco, cbu, alias_bancario,
    activo, estado_identidad, origen_registro, ossum_contact_id, ossum_company_id
  )
  VALUES (
    v_dni_storage,
    v_nombre,
    NULLIF(trim(COALESCE(p_item->>'email', '')), ''),
    NULLIF(trim(COALESCE(p_item->>'telefono', '')), ''),
    NULLIF(trim(COALESCE(p_item->>'lugar_trabajo', '')), ''),
    COALESCE(NULLIF(trim(COALESCE(p_item->>'cuil', '')), ''), NULLIF(v_norm_dni->>'cuit', '')),
    NULLIF(trim(COALESCE(p_item->>'banco', '')), ''),
    NULLIF(trim(COALESCE(p_item->>'cbu', '')), ''),
    NULLIF(trim(COALESCE(p_item->>'alias_bancario', '')), ''),
    true,
    'activo',
    'ossum_cor',
    v_ossum_id,
    v_company_id
  )
  ON CONFLICT (dni) DO NOTHING
  RETURNING id INTO v_new_id;

  IF v_new_id IS NULL THEN
    RETURN jsonb_build_object('outcome', 'skipped', 'dni', v_dni_storage);
  END IF;

  RETURN jsonb_build_object('outcome', 'created', 'dni', v_dni_storage, 'id', v_new_id);
END;
$$;

-- Helper para construir y emitir el webhook protegiendo identidades sin empresa o en conflicto
CREATE OR REPLACE FUNCTION public.build_and_dispatch_sheet_webhook(
  p_rep public.reportes,
  p_event_id UUID DEFAULT gen_random_uuid()
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_occurred_at TIMESTAMPTZ := COALESCE(p_rep.fecha_envio, now());
  v_raw_dni TEXT;
  v_res JSONB;
  v_res_status TEXT;
  v_inst JSONB;
  v_inst_dni TEXT;
  v_inst_dni_8 TEXT;
  v_inst_id TEXT;
  v_inst_nombre TEXT;
  v_inst_company_id TEXT;
  v_consolidated_from TEXT;
  v_verified BOOLEAN := false;
  v_pending_reason TEXT := NULL;
  v_payload JSONB;
BEGIN
  v_raw_dni := NULLIF(regexp_replace(COALESCE(p_rep.instrumentador_dni, ''), '\D', '', 'g'), '');

  IF v_raw_dni IS NULL THEN
    v_pending_reason := 'missing_instrumentador_dni';
  ELSE
    v_res := public.resolve_instrumentador_identity(v_raw_dni);
    v_res_status := v_res->>'status';

    IF v_res_status IN ('found', 'consolidated') THEN
      v_inst := v_res->'instrumentador';
      v_inst_company_id := NULLIF(trim(COALESCE(v_inst->>'ossum_company_id', '')), '');

      IF v_inst_company_id IS NULL THEN
        v_pending_reason := 'unassigned_company';
      ELSIF p_rep.ossum_company_id IS NOT NULL AND p_rep.ossum_company_id <> v_inst_company_id THEN
        v_pending_reason := 'surgery_company_mismatch';
      ELSE
        v_verified := true;
        v_inst_id := v_inst->>'id';
        v_inst_dni := v_inst->>'dni';
        v_inst_dni_8 := public.normalize_ar_document(v_inst_dni)->>'dni_canonical_8';
        v_inst_nombre := COALESCE(p_rep.instrumentador_completado, v_inst->>'nombre_completo');
        v_consolidated_from := v_res->>'consolidated_from_dni';
      END IF;
    ELSE
      v_pending_reason := COALESCE(v_res_status, 'unverified_identity');
    END IF;
  END IF;

  v_payload := jsonb_build_object(
    'event', 'surgery.sheet_completed',
    'event_id', p_event_id::text,
    'occurred_at', to_char(v_occurred_at AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'data', jsonb_build_object(
      'reporte_id', p_rep.id,
      'id_cirugia', p_rep.id_cirugia,
      'external_id', p_rep.external_id,
      'estado', p_rep.estado,
      'fecha_envio', to_char(v_occurred_at AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
      'identity_verified', v_verified,
      'identity_pending_reason', v_pending_reason,
      'instrumentador_id', CASE WHEN v_verified THEN v_inst_id ELSE NULL END,
      'instrumentador_completado', CASE WHEN v_verified THEN v_inst_nombre ELSE NULL END,
      'instrumentador_dni', CASE WHEN v_verified THEN v_inst_dni ELSE NULL END,
      'instrumentador_dni_8', CASE WHEN v_verified THEN v_inst_dni_8 ELSE NULL END,
      'instrumentador_dni_origen', CASE WHEN v_verified THEN v_consolidated_from ELSE NULL END,
      'ossum_company_id', CASE WHEN v_verified THEN v_inst_company_id ELSE p_rep.ossum_company_id END,
      'set_completo', p_rep.set_completo,
      'informe_faltante', p_rep.informe_faltante,
      'consumo_realizado', p_rep.consumo_realizado,
      'observaciones', p_rep.observaciones,
      'url_firma', p_rep.url_firma
    )
  );

  IF NOT v_verified THEN
    INSERT INTO public.ossum_webhook_pending_identities (
      reporte_id, external_id, instrumentador_dni, reason, status, payload_snapshot
    ) VALUES (
      p_rep.id, p_rep.external_id, v_raw_dni, COALESCE(v_pending_reason, 'unverified'), 'pending', v_payload
    )
    ON CONFLICT (reporte_id) DO UPDATE
      SET instrumentador_dni = EXCLUDED.instrumentador_dni,
          reason = EXCLUDED.reason,
          status = 'pending',
          payload_snapshot = EXCLUDED.payload_snapshot;
  END IF;

  PERFORM public.dispatch_ossum_webhook_event('surgery.sheet_completed', p_event_id, v_payload);
  RETURN jsonb_build_object('verified', v_verified, 'reason', v_pending_reason, 'event_id', p_event_id);
END;
$$;

CREATE OR REPLACE FUNCTION public.notify_ossum_sheet_completed()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
BEGIN
  IF (OLD.estado IS DISTINCT FROM 'Enviado')
     AND NEW.estado = 'Enviado'
     AND NEW.external_id IS NOT NULL THEN
    PERFORM public.build_and_dispatch_sheet_webhook(NEW, gen_random_uuid());
  END IF;
  RETURN NEW;
END;
$$;

-- Reprocesamiento idempotente tras vinculación aprobada
CREATE OR REPLACE FUNCTION public.reprocess_pending_ossum_webhooks(p_reporte_id BIGINT DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_pending RECORD;
  v_rep public.reportes%ROWTYPE;
  v_res JSONB;
  v_reprocessed INTEGER := 0;
  v_still_pending INTEGER := 0;
BEGIN
  FOR v_pending IN
    SELECT *
    FROM public.ossum_webhook_pending_identities
    WHERE status = 'pending'
      AND (p_reporte_id IS NULL OR reporte_id = p_reporte_id)
    FOR UPDATE SKIP LOCKED
  LOOP
    SELECT * INTO v_rep FROM public.reportes WHERE id = v_pending.reporte_id;
    IF NOT FOUND OR v_rep.external_id IS NULL OR v_rep.estado <> 'Enviado' THEN
      CONTINUE;
    END IF;

    v_res := public.build_and_dispatch_sheet_webhook(v_rep, gen_random_uuid());
    IF COALESCE((v_res->>'verified')::boolean, false) THEN
      UPDATE public.ossum_webhook_pending_identities
      SET status = 'reprocessed', reprocessed_at = now()
      WHERE id = v_pending.id;
      v_reprocessed := v_reprocessed + 1;
    ELSE
      v_still_pending := v_still_pending + 1;
    END IF;
  END LOOP;

  RETURN jsonb_build_object('reprocessed', v_reprocessed, 'still_pending', v_still_pending);
END;
$$;

REVOKE ALL ON FUNCTION public.normalize_person_name_tokens(TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.normalize_person_name_tokens(TEXT) TO service_role;

REVOKE ALL ON FUNCTION public.sync_instrumentador_from_ossum(JSONB, TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.sync_instrumentador_from_ossum(JSONB, TEXT) TO service_role;

REVOKE ALL ON FUNCTION public.build_and_dispatch_sheet_webhook(public.reportes, UUID) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.build_and_dispatch_sheet_webhook(public.reportes, UUID) TO service_role;

REVOKE ALL ON FUNCTION public.reprocess_pending_ossum_webhooks(BIGINT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.reprocess_pending_ossum_webhooks(BIGINT) TO service_role;
