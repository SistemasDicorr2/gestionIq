-- ============================================================================
-- Correcciones de Revisión Codex (Gestión IQ)
-- Fecha: 2026-12-23
--   1. Minimización de datos PII en consultar_instrumentador_por_dni y
--      registrar_instrumentador_confirmado (sin email, cuil, cbu, alias, banco ni id).
--   2. Protección de confirmación en identificar_instrumentador_por_dni.
--   3. Revocación explícita de EXECUTE a anon/authenticated en funciones internas
--      (resolve_instrumentador_identity, sync_instrumentador_from_ossum).
--   4. Aislamiento por empresa en api_integration_keys (ossum_company_id).
--   5. Consistencia de notify_ossum_sheet_completed para identidades consolidadas.
--   6. RPC transaccional sync_instrumentador_from_ossum con pg_advisory_xact_lock
--      compartido con registrar_instrumentador_confirmado.
-- ============================================================================

-- 1. Aislamiento por empresa en api_integration_keys
ALTER TABLE public.api_integration_keys
  ADD COLUMN IF NOT EXISTS ossum_company_id TEXT;

-- 2. Minimización PII en consultar_instrumentador_por_dni (uso público / anon)
CREATE OR REPLACE FUNCTION public.consultar_instrumentador_por_dni(p_dni TEXT)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_res JSONB;
  v_status TEXT;
  v_inst JSONB;
  v_has_email BOOLEAN;
  v_has_bank BOOLEAN;
BEGIN
  v_res := public.resolve_instrumentador_identity(p_dni);
  IF NOT COALESCE((v_res->>'valid')::boolean, false) THEN
    RETURN jsonb_build_object(
      'success', false,
      'status', 'invalid_document',
      'found', false,
      'error', 'Por favor, ingrese un DNI o CUIL personal válido.'
    );
  END IF;

  v_status := v_res->>'status';

  IF v_status IN ('found', 'consolidated') THEN
    v_inst := v_res->'instrumentador';
    v_has_email := trim(COALESCE(v_inst->>'email', '')) <> '';
    v_has_bank := (
      trim(COALESCE(v_inst->>'cbu', '')) <> ''
      OR trim(COALESCE(v_inst->>'alias_bancario', '')) <> ''
      OR trim(COALESCE(v_inst->>'banco', '')) <> ''
    );

    RETURN jsonb_build_object(
      'success', true,
      'status', v_status,
      'found', true,
      'created', false,
      'normalized_dni', v_res->'norm'->>'dni_storage',
      'instrumentador', jsonb_build_object(
        'dni', v_inst->>'dni',
        'nombre_completo', v_inst->>'nombre_completo',
        'tiene_email', v_has_email,
        'tiene_datos_bancarios', v_has_bank
      )
    );
  END IF;

  IF v_status = 'inactive' THEN
    RETURN jsonb_build_object(
      'success', true,
      'status', 'inactive',
      'found', false,
      'created', false,
      'normalized_dni', v_res->'norm'->>'dni_storage',
      'instrumentador', NULL,
      'message', 'Tu legajo figura inactivo. Comunicate con administración para habilitarlo.'
    );
  END IF;

  IF v_status = 'pending_review' THEN
    RETURN jsonb_build_object(
      'success', true,
      'status', 'pending_review',
      'found', false,
      'created', false,
      'normalized_dni', v_res->'norm'->>'dni_storage',
      'instrumentador', NULL,
      'message', 'Detectamos una observación documental en tu legajo. Comunicate con administración para revisarlo.'
    );
  END IF;

  RETURN jsonb_build_object(
    'success', true,
    'status', 'not_found',
    'found', false,
    'created', false,
    'normalized_dni', v_res->'norm'->>'dni_storage',
    'instrumentador', NULL
  );
END;
$$;

-- 3. Minimización PII en registrar_instrumentador_confirmado
CREATE OR REPLACE FUNCTION public.registrar_instrumentador_confirmado(
  p_dni TEXT,
  p_nombre_completo TEXT,
  p_email TEXT DEFAULT NULL,
  p_confirmed BOOLEAN DEFAULT false
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_norm JSONB;
  v_dni_8 TEXT;
  v_dni_storage TEXT;
  v_cuit TEXT;
  v_nombre TEXT;
  v_email TEXT;
  v_res JSONB;
  v_status TEXT;
  v_inst public.instrumentadores%ROWTYPE;
  v_found_inst JSONB;
BEGIN
  IF COALESCE(p_confirmed, false) IS NOT TRUE THEN
    RETURN jsonb_build_object(
      'success', false,
      'status', 'confirmation_required',
      'error', 'Se requiere confirmación explícita del DNI antes de registrar un instrumentador nuevo.'
    );
  END IF;

  v_norm := public.normalize_ar_document(p_dni);
  IF NOT COALESCE((v_norm->>'valid')::boolean, false) THEN
    RETURN jsonb_build_object(
      'success', false,
      'status', 'invalid_document',
      'error', 'Por favor, ingrese un DNI válido.'
    );
  END IF;

  v_nombre := trim(COALESCE(p_nombre_completo, ''));
  v_email := lower(trim(COALESCE(p_email, '')));

  IF v_nombre = '' THEN
    RETURN jsonb_build_object('success', false, 'error', 'El nombre y apellido son obligatorios.');
  END IF;

  IF v_email <> '' AND v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' THEN
    RETURN jsonb_build_object('success', false, 'error', 'El correo electrónico ingresado no es válido.');
  END IF;

  v_dni_8 := v_norm->>'dni_canonical_8';
  v_dni_storage := v_norm->>'dni_storage';
  v_cuit := NULLIF(v_norm->>'cuit', '');

  PERFORM pg_advisory_xact_lock(hashtext('inst_doc_' || v_dni_8));

  v_res := public.resolve_instrumentador_identity(v_dni_8);
  v_status := v_res->>'status';

  IF v_status IN ('found', 'consolidated') THEN
    v_found_inst := v_res->'instrumentador';
    RETURN jsonb_build_object(
      'success', true,
      'status', v_status,
      'found', true,
      'created', false,
      'instrumentador', jsonb_build_object(
        'dni', v_found_inst->>'dni',
        'nombre_completo', v_found_inst->>'nombre_completo',
        'tiene_email', trim(COALESCE(v_found_inst->>'email', '')) <> '',
        'tiene_datos_bancarios', (
          trim(COALESCE(v_found_inst->>'cbu', '')) <> ''
          OR trim(COALESCE(v_found_inst->>'alias_bancario', '')) <> ''
          OR trim(COALESCE(v_found_inst->>'banco', '')) <> ''
        )
      )
    );
  END IF;

  IF v_status IN ('inactive', 'pending_review') THEN
    RETURN jsonb_build_object(
      'success', false,
      'status', v_status,
      'found', false,
      'created', false,
      'error', 'Este documento requiere revisión administrativa antes de operar.'
    );
  END IF;

  INSERT INTO public.instrumentadores (
    dni, nombre_completo, email, cuil, activo, estado_identidad, origen_registro
  )
  VALUES (
    v_dni_storage, v_nombre, NULLIF(v_email, ''), v_cuit, true, 'activo', 'gestion_iq'
  )
  ON CONFLICT (dni) DO NOTHING
  RETURNING * INTO v_inst;

  IF NOT FOUND THEN
    SELECT * INTO v_inst FROM public.instrumentadores WHERE dni = v_dni_storage;
    RETURN jsonb_build_object(
      'success', true,
      'status', 'found',
      'found', true,
      'created', false,
      'instrumentador', jsonb_build_object(
        'dni', v_inst.dni,
        'nombre_completo', v_inst.nombre_completo,
        'tiene_email', trim(COALESCE(v_inst.email, '')) <> '',
        'tiene_datos_bancarios', (
          trim(COALESCE(v_inst.cbu, '')) <> ''
          OR trim(COALESCE(v_inst.alias_bancario, '')) <> ''
          OR trim(COALESCE(v_inst.banco, '')) <> ''
        )
      )
    );
  END IF;

  INSERT INTO public.instrumentadores_identity_audit (
    dni, instrumentador_id, action, previous_state, new_state, source, metadata
  ) VALUES (
    v_inst.dni, v_inst.id, 'created_confirmed', NULL, 'activo', 'ficha_wizard',
    jsonb_build_object('dni_canonical_8', v_dni_8, 'kind', v_norm->>'kind')
  );

  RETURN jsonb_build_object(
    'success', true,
    'status', 'found',
    'found', true,
    'created', true,
    'instrumentador', jsonb_build_object(
      'dni', v_inst.dni,
      'nombre_completo', v_inst.nombre_completo,
      'tiene_email', trim(COALESCE(v_inst.email, '')) <> '',
      'tiene_datos_bancarios', false
    )
  );
END;
$$;

-- 4. Wrapper identificar_instrumentador_por_dni: solo lectura cuando no hay nombre,
--    nunca auto-confirma altas (exige registrar_instrumentador_confirmado)
CREATE OR REPLACE FUNCTION public.identificar_instrumentador_por_dni(
  p_dni TEXT,
  p_nombre_completo TEXT DEFAULT NULL,
  p_email TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
BEGIN
  IF trim(COALESCE(p_nombre_completo, '')) = '' THEN
    RETURN public.consultar_instrumentador_por_dni(p_dni);
  END IF;

  RETURN jsonb_build_object(
    'success', false,
    'status', 'confirmation_required',
    'error', 'El alta de un instrumentador nuevo requiere confirmación explícita mediante registrar_instrumentador_confirmado.'
  );
END;
$$;

-- 5. RPC transaccional para POST /instrumentadores/sync (lock compartido inst_doc_)
CREATE OR REPLACE FUNCTION public.sync_instrumentador_from_ossum(
  p_item JSONB,
  p_company_id TEXT DEFAULT NULL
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
  v_company_id := NULLIF(trim(COALESCE(p_company_id, p_item->>'ossum_company_id', '')), '');
  v_nombre := trim(COALESCE(p_item->>'nombre_completo', ''));

  -- Mismo advisory lock transaccional que registrar_instrumentador_confirmado
  PERFORM pg_advisory_xact_lock(hashtext('inst_doc_' || v_dni_8));

  -- 1. Verificar vinculación previa por ossum_contact_id (con validación anti-contradicción)
  IF v_ossum_id IS NOT NULL THEN
    SELECT * INTO v_matched
    FROM public.instrumentadores
    WHERE ossum_contact_id = v_ossum_id
      AND (v_company_id IS NULL OR ossum_company_id = v_company_id OR ossum_company_id IS NULL)
    LIMIT 1;

    IF FOUND THEN
      IF (public.normalize_ar_document(v_matched.dni)->>'dni_canonical_8') <> v_dni_8 THEN
        RETURN jsonb_build_object('outcome', 'conflict', 'reason', 'contradictory_document_for_ossum_contact_id');
      END IF;
    END IF;
  END IF;

  -- 2. Resolver identidad documental dentro de la transacción
  v_res := public.resolve_instrumentador_identity(v_dni_8);
  v_status := v_res->>'status';

  IF v_status IN ('inactive', 'pending_review') THEN
    RETURN jsonb_build_object('outcome', 'skipped_inactive', 'status', v_status);
  END IF;

  IF v_status IN ('found', 'consolidated') THEN
    v_target_dni := v_res->'instrumentador'->>'dni';
    SELECT * INTO v_matched FROM public.instrumentadores WHERE dni = v_target_dni FOR UPDATE;

    -- Aislamiento por empresa: no modificar registros de otra empresa distinta
    IF v_company_id IS NOT NULL AND v_matched.ossum_company_id IS NOT NULL AND v_matched.ossum_company_id <> v_company_id THEN
      RETURN jsonb_build_object('outcome', 'conflict', 'reason', 'company_scope_mismatch');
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
      ossum_contact_id = CASE WHEN trim(COALESCE(ossum_contact_id, '')) = '' AND v_ossum_id IS NOT NULL THEN v_ossum_id ELSE ossum_contact_id END,
      ossum_company_id = CASE WHEN trim(COALESCE(ossum_company_id, '')) = '' AND v_company_id IS NOT NULL THEN v_company_id ELSE ossum_company_id END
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
        OR (trim(COALESCE(ossum_company_id, '')) = '' AND v_company_id IS NOT NULL)
      );

    GET DIAGNOSTICS v_patch_count = ROW_COUNT;
    IF v_patch_count > 0 THEN
      RETURN jsonb_build_object('outcome', 'updated', 'dni', v_matched.dni);
    ELSE
      RETURN jsonb_build_object('outcome', 'skipped', 'dni', v_matched.dni);
    END IF;
  END IF;

  -- 3. Alta nueva únicamente si realmente falta y tiene nombre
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

-- 6. Consistencia del webhook surgery.sheet_completed cuando la identidad fue consolidada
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
        -- Siempre calcular dni_8 sobre el DNI del destino vigente, no del origen consolidado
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

-- 7. Permisos explícitos estrictos (revocar anon/authenticated en funciones internas)
REVOKE ALL ON FUNCTION public.resolve_instrumentador_identity(TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.resolve_instrumentador_identity(TEXT) TO service_role;

REVOKE ALL ON FUNCTION public.sync_instrumentador_from_ossum(JSONB, TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.sync_instrumentador_from_ossum(JSONB, TEXT) TO service_role;
