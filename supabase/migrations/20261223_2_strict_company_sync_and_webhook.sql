-- ============================================================================
-- PAQUETE 2: Aislamiento estricto por empresa, protección bidireccional,
--            vinculación explícita y consistencia del webhook
-- Fecha: 2026-12-23
-- ============================================================================

ALTER TABLE public.api_integration_keys
  ADD COLUMN IF NOT EXISTS ossum_company_id TEXT;

-- Circuito explícito y auditable para vincular un instrumentador histórico o
-- registrado desde ficha quirúrgica (ossum_company_id IS NULL) a una empresa.
CREATE OR REPLACE FUNCTION public.vincular_instrumentador_empresa(
  p_dni TEXT,
  p_company_id TEXT,
  p_actor TEXT DEFAULT 'admin',
  p_motivo TEXT DEFAULT 'Vinculación explícita a empresa'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_norm JSONB;
  v_company TEXT;
  v_res JSONB;
  v_target public.instrumentadores%ROWTYPE;
BEGIN
  v_company := NULLIF(trim(COALESCE(p_company_id, '')), '');
  IF v_company IS NULL THEN
    RETURN jsonb_build_object('success', false, 'error', 'company_id es obligatorio.');
  END IF;

  v_norm := public.normalize_ar_document(p_dni);
  IF NOT COALESCE((v_norm->>'valid')::boolean, false) THEN
    RETURN jsonb_build_object('success', false, 'error', 'DNI inválido.');
  END IF;

  v_res := public.resolve_instrumentador_identity(v_norm->>'dni_canonical_8');
  IF (v_res->>'status') NOT IN ('found', 'consolidated') THEN
    RETURN jsonb_build_object('success', false, 'error', 'Instrumentador activo no encontrado.');
  END IF;

  SELECT * INTO v_target
  FROM public.instrumentadores
  WHERE dni = (v_res->'instrumentador'->>'dni')
  FOR UPDATE;

  IF v_target.ossum_company_id IS NOT NULL AND v_target.ossum_company_id <> v_company THEN
    RETURN jsonb_build_object('success', false, 'error', 'El instrumentador ya pertenece a otra empresa.');
  END IF;

  IF v_target.ossum_company_id = v_company THEN
    RETURN jsonb_build_object('success', true, 'already_linked', true, 'dni', v_target.dni, 'ossum_company_id', v_company);
  END IF;

  UPDATE public.instrumentadores
  SET ossum_company_id = v_company
  WHERE dni = v_target.dni;

  INSERT INTO public.instrumentadores_identity_audit (
    dni, instrumentador_id, action, previous_state, new_state, motivo, actor, source, metadata
  ) VALUES (
    v_target.dni, v_target.id, 'company_linked', v_target.estado_identidad, v_target.estado_identidad,
    p_motivo, COALESCE(NULLIF(trim(p_actor), ''), 'admin'), 'explicit_company_link',
    jsonb_build_object('ossum_company_id', v_company)
  );

  RETURN jsonb_build_object('success', true, 'already_linked', false, 'dni', v_target.dni, 'ossum_company_id', v_company);
END;
$$;

-- Sincronización transaccional desde OSSUM con protección bidireccional,
-- aislamiento estricto por empresa y prohibición de auto-asignar sin empresa.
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
BEGIN
  -- 1. Aislamiento estricto: rechazar company_id nulo o vacío
  v_company_id := NULLIF(trim(COALESCE(p_company_id, '')), '');
  IF v_company_id IS NULL THEN
    RETURN jsonb_build_object('outcome', 'conflict', 'reason', 'missing_company_id');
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

  v_ossum_id := NULLIF(trim(COALESCE(p_item->>'ossum_contact_id', '')), '');
  v_nombre := trim(COALESCE(p_item->>'nombre_completo', ''));

  -- Mismo advisory lock transaccional que registrar_instrumentador_confirmado
  PERFORM pg_advisory_xact_lock(hashtext('inst_doc_' || v_dni_8));

  -- 2. Verificar vinculación previa por ossum_contact_id dentro de la empresa
  IF v_ossum_id IS NOT NULL THEN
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

    -- Instrumentadores sin empresa asignada NO se auto-asignan en sincronización ordinaria
    IF v_matched.ossum_company_id IS NULL THEN
      RETURN jsonb_build_object('outcome', 'conflict', 'reason', 'unassigned_company_requires_explicit_link');
    END IF;

    IF v_matched.ossum_company_id <> v_company_id THEN
      RETURN jsonb_build_object('outcome', 'conflict', 'reason', 'company_scope_mismatch');
    END IF;

    -- Protección bidireccional: si ya tiene ossum_contact_id y el recibido es distinto -> conflict sin modificar nada
    IF v_matched.ossum_contact_id IS NOT NULL
       AND v_ossum_id IS NOT NULL
       AND v_matched.ossum_contact_id <> v_ossum_id THEN
      RETURN jsonb_build_object('outcome', 'conflict', 'reason', 'contradictory_ossum_contact_id_for_dni');
    END IF;

    -- Fill missing únicamente sobre campos vacíos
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
      ossum_contact_id = CASE WHEN trim(COALESCE(ossum_contact_id, '')) = '' AND v_ossum_id IS NOT NULL THEN v_ossum_id ELSE ossum_contact_id END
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
        OR (trim(COALESCE(ossum_contact_id, '')) = '' AND v_ossum_id IS NOT NULL)
      );

    GET DIAGNOSTICS v_patch_count = ROW_COUNT;
    IF v_patch_count > 0 THEN
      RETURN jsonb_build_object('outcome', 'updated', 'dni', v_matched.dni);
    ELSE
      RETURN jsonb_build_object('outcome', 'skipped', 'dni', v_matched.dni);
    END IF;
  END IF;

  -- 4. Alta nueva únicamente si realmente falta y tiene nombre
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

-- Consistencia del webhook surgery.sheet_completed para identidades consolidadas
CREATE OR REPLACE FUNCTION public.notify_ossum_sheet_completed()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_event_id UUID := gen_random_uuid();
  v_occurred_at TIMESTAMPTZ := COALESCE(NEW.fecha_envio, now());
  v_res JSONB;
  v_inst JSONB;
  v_inst_dni TEXT;
  v_inst_dni_8 TEXT;
  v_inst_id TEXT;
  v_company_id TEXT;
  v_consolidated_from TEXT;
  v_payload JSONB;
BEGIN
  IF (OLD.estado IS DISTINCT FROM 'Enviado')
     AND NEW.estado = 'Enviado'
     AND NEW.external_id IS NOT NULL THEN

    v_inst_dni := NULLIF(regexp_replace(COALESCE(NEW.instrumentador_dni, ''), '\D', '', 'g'), '');
    IF v_inst_dni IS NOT NULL THEN
      v_res := public.resolve_instrumentador_identity(v_inst_dni);
      IF (v_res->>'status') IN ('found', 'consolidated') THEN
        v_inst := v_res->'instrumentador';
        v_inst_id := v_inst->>'id';
        v_inst_dni := v_inst->>'dni';
        v_inst_dni_8 := public.normalize_ar_document(v_inst_dni)->>'dni_canonical_8';
        v_company_id := v_inst->>'ossum_company_id';
        v_consolidated_from := v_res->>'consolidated_from_dni';
      ELSE
        v_inst_dni_8 := public.normalize_ar_document(v_inst_dni)->>'dni_canonical_8';
      END IF;
    END IF;

    v_payload := jsonb_build_object(
      'event', 'surgery.sheet_completed',
      'event_id', v_event_id::text,
      'occurred_at', to_char(v_occurred_at AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
      'data', jsonb_build_object(
        'reporte_id', NEW.id,
        'id_cirugia', NEW.id_cirugia,
        'external_id', NEW.external_id,
        'estado', NEW.estado,
        'fecha_envio', to_char(v_occurred_at AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
        'instrumentador_id', v_inst_id,
        'instrumentador_completado', NEW.instrumentador_completado,
        'instrumentador_dni', v_inst_dni,
        'instrumentador_dni_8', v_inst_dni_8,
        'instrumentador_dni_origen', v_consolidated_from,
        'ossum_company_id', v_company_id,
        'set_completo', NEW.set_completo,
        'informe_faltante', NEW.informe_faltante,
        'consumo_realizado', NEW.consumo_realizado,
        'observaciones', NEW.observaciones,
        'url_firma', NEW.url_firma
      )
    );

    PERFORM public.dispatch_ossum_webhook_event('surgery.sheet_completed', v_event_id, v_payload);
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.vincular_instrumentador_empresa(TEXT, TEXT, TEXT, TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.vincular_instrumentador_empresa(TEXT, TEXT, TEXT, TEXT) TO service_role;

REVOKE ALL ON FUNCTION public.sync_instrumentador_from_ossum(JSONB, TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.sync_instrumentador_from_ossum(JSONB, TEXT) TO service_role;
