-- ============================================================================
-- PAQUETE 1 (PRIORITARIO): Privacidad, Minimización PII y Permisos RPC
-- Fecha: 2026-12-23
--   1. Minimización de datos PII en consultar_instrumentador_por_dni y
--      registrar_instrumentador_confirmado (sin email, cuil, cbu, alias, banco ni id).
--   2. Protección de confirmación en identificar_instrumentador_por_dni.
--   3. Revocación explícita de EXECUTE a PUBLIC, anon y authenticated en
--      resolve_instrumentador_identity.
-- ============================================================================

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

REVOKE ALL ON FUNCTION public.resolve_instrumentador_identity(TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.resolve_instrumentador_identity(TEXT) TO service_role;
