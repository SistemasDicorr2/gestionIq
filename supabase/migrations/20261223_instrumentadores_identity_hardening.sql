-- ============================================================================
-- Gestión IQ — Hardening de Identidad y Normalización Documental (DEV)
-- Fecha: 2026-12-23
-- Migración NO DESTRUCTIVA:
--   1. Estados de instrumentadores (activo, consolidado, inactivo, pendiente_revision)
--   2. Auditoría de identidad y prevención de ciclos/autorreferencias
--   3. Normalización documental centralizada (DNI 7-8 dígitos y CUIT/CUIL 20/23/24/27)
--   4. Separación lectura (consultar_instrumentador_por_dni) / alta confirmada
--      (registrar_instrumentador_confirmado) + compatibilidad identificar_instrumentador_por_dni
--   5. Preservación de datos históricos (reportes, firmas, evidencias, pagos)
--   6. Webhook surgery.sheet_completed con identidad vigente y estable
-- ============================================================================

-- 1. Columnas de estado, consolidación y trazabilidad en public.instrumentadores
ALTER TABLE public.instrumentadores
  ADD COLUMN IF NOT EXISTS id UUID NOT NULL DEFAULT gen_random_uuid(),
  ADD COLUMN IF NOT EXISTS activo BOOLEAN NOT NULL DEFAULT true,
  ADD COLUMN IF NOT EXISTS estado_identidad TEXT NOT NULL DEFAULT 'activo',
  ADD COLUMN IF NOT EXISTS merged_into_dni TEXT,
  ADD COLUMN IF NOT EXISTS merged_into_id UUID,
  ADD COLUMN IF NOT EXISTS desactivado_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS motivo_desactivacion TEXT,
  ADD COLUMN IF NOT EXISTS desactivado_por TEXT,
  ADD COLUMN IF NOT EXISTS origen_registro TEXT NOT NULL DEFAULT 'gestion_iq',
  ADD COLUMN IF NOT EXISTS ossum_contact_id TEXT,
  ADD COLUMN IF NOT EXISTS ossum_company_id TEXT,
  ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ NOT NULL DEFAULT now();

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'uq_instrumentadores_id'
  ) THEN
    ALTER TABLE public.instrumentadores ADD CONSTRAINT uq_instrumentadores_id UNIQUE (id);
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'fk_instrumentadores_merged_into_dni'
  ) THEN
    ALTER TABLE public.instrumentadores
      ADD CONSTRAINT fk_instrumentadores_merged_into_dni
      FOREIGN KEY (merged_into_dni) REFERENCES public.instrumentadores(dni);
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'chk_instrumentadores_estado_identidad'
  ) THEN
    ALTER TABLE public.instrumentadores
      ADD CONSTRAINT chk_instrumentadores_estado_identidad
      CHECK (estado_identidad IN ('activo', 'consolidado', 'inactivo', 'pendiente_revision'));
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'chk_instrumentadores_no_self_merge_dni'
  ) THEN
    ALTER TABLE public.instrumentadores
      ADD CONSTRAINT chk_instrumentadores_no_self_merge_dni
      CHECK (merged_into_dni IS NULL OR merged_into_dni <> dni);
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'chk_instrumentadores_no_self_merge_id'
  ) THEN
    ALTER TABLE public.instrumentadores
      ADD CONSTRAINT chk_instrumentadores_no_self_merge_id
      CHECK (merged_into_id IS NULL OR merged_into_id <> id);
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'chk_instrumentadores_state_consistency'
  ) THEN
    ALTER TABLE public.instrumentadores
      ADD CONSTRAINT chk_instrumentadores_state_consistency
      CHECK (
        (estado_identidad = 'activo' AND activo = true AND merged_into_dni IS NULL)
        OR (estado_identidad = 'consolidado' AND activo = false AND merged_into_dni IS NOT NULL)
        OR (estado_identidad = 'inactivo' AND activo = false AND merged_into_dni IS NULL)
        OR (estado_identidad = 'pendiente_revision' AND activo = false)
      );
  END IF;
END $$;

CREATE INDEX IF NOT EXISTS idx_instrumentadores_activo_estado
  ON public.instrumentadores (activo, estado_identidad);

CREATE INDEX IF NOT EXISTS idx_instrumentadores_merged_into_dni
  ON public.instrumentadores (merged_into_dni)
  WHERE merged_into_dni IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_instrumentadores_ossum_contact_id
  ON public.instrumentadores (ossum_contact_id)
  WHERE ossum_contact_id IS NOT NULL;

-- 2. Tabla de auditoría de identidad
CREATE TABLE IF NOT EXISTS public.instrumentadores_identity_audit (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  dni TEXT NOT NULL,
  instrumentador_id UUID,
  action TEXT NOT NULL,
  previous_state TEXT,
  new_state TEXT,
  merged_into_dni TEXT,
  motivo TEXT,
  actor TEXT,
  source TEXT NOT NULL DEFAULT 'system',
  metadata JSONB NOT NULL DEFAULT '{}'::jsonb,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_inst_identity_audit_dni
  ON public.instrumentadores_identity_audit (dni, created_at DESC);

-- 3. Trigger para prevenir ciclos, destinos inválidos y mantener updated_at
CREATE OR REPLACE FUNCTION public.trg_prevent_instrumentador_consolidation_cycle()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_curr_dni TEXT;
  v_target RECORD;
  v_hops INTEGER := 0;
BEGIN
  NEW.updated_at := now();

  IF NEW.estado_identidad = 'consolidado' THEN
    IF NEW.merged_into_dni IS NULL THEN
      RAISE EXCEPTION 'Un instrumentador consolidado debe indicar merged_into_dni.';
    END IF;
    IF NEW.merged_into_dni = NEW.dni THEN
      RAISE EXCEPTION 'Autorreferencia prohibida en consolidación (%).', NEW.dni;
    END IF;

    v_curr_dni := NEW.merged_into_dni;
    LOOP
      v_hops := v_hops + 1;
      IF v_hops > 10 THEN
        RAISE EXCEPTION 'Ciclo o cadena excesiva de consolidación detectada para %.', NEW.dni;
      END IF;
      IF v_curr_dni = NEW.dni THEN
        RAISE EXCEPTION 'Ciclo de consolidación detectado para %.', NEW.dni;
      END IF;

      SELECT id, dni, activo, estado_identidad, merged_into_dni
      INTO v_target
      FROM public.instrumentadores
      WHERE dni = v_curr_dni;

      IF NOT FOUND THEN
        RAISE EXCEPTION 'Destino de consolidación inexistente: %.', v_curr_dni;
      END IF;

      IF v_hops = 1 THEN
        NEW.merged_into_id := v_target.id;
      END IF;

      IF v_target.estado_identidad = 'activo' AND v_target.activo = true THEN
        EXIT;
      ELSIF v_target.estado_identidad = 'consolidado' AND v_target.merged_into_dni IS NOT NULL THEN
        v_curr_dni := v_target.merged_into_dni;
      ELSE
        RAISE EXCEPTION 'El destino de consolidación % no está activo (estado: %).', v_target.dni, v_target.estado_identidad;
      END IF;
    END LOOP;
  ELSE
    NEW.merged_into_id := NULL;
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_instrumentadores_consolidation_guard ON public.instrumentadores;
CREATE TRIGGER trg_instrumentadores_consolidation_guard
  BEFORE INSERT OR UPDATE ON public.instrumentadores
  FOR EACH ROW
  EXECUTE FUNCTION public.trg_prevent_instrumentador_consolidation_cycle();

-- 4. Normalización documental centralizada (DNI 7/8 dígitos y CUIT/CUIL personal 20/23/24/27)
CREATE OR REPLACE FUNCTION public.normalize_ar_document(p_raw TEXT)
RETURNS JSONB
LANGUAGE plpgsql
IMMUTABLE
AS $$
DECLARE
  v_digits TEXT;
  v_prefix TEXT;
  v_weights INTEGER[] := ARRAY[5, 4, 3, 2, 7, 6, 5, 4, 3, 2];
  v_sum INTEGER := 0;
  v_mod INTEGER;
  v_expected INTEGER;
  v_middle8 TEXT;
  v_storage TEXT;
  i INTEGER;
BEGIN
  v_digits := regexp_replace(COALESCE(p_raw, ''), '\D', '', 'g');

  IF v_digits = '' THEN
    RETURN jsonb_build_object(
      'valid', false, 'kind', 'invalid', 'raw_digits', '',
      'dni_storage', NULL, 'dni_canonical_8', NULL, 'cuit', NULL,
      'cuit_valid', NULL, 'reason', 'empty'
    );
  END IF;

  IF length(v_digits) = 11 THEN
    v_prefix := substr(v_digits, 1, 2);
    IF v_prefix NOT IN ('20', '23', '24', '27') THEN
      RETURN jsonb_build_object(
        'valid', false, 'kind', 'invalid', 'raw_digits', v_digits,
        'dni_storage', NULL, 'dni_canonical_8', NULL, 'cuit', v_digits,
        'cuit_valid', false, 'reason', 'unsupported_cuit_prefix'
      );
    END IF;

    FOR i IN 1..10 LOOP
      v_sum := v_sum + (substr(v_digits, i, 1)::INTEGER * v_weights[i]);
    END LOOP;
    v_mod := 11 - (v_sum % 11);
    v_expected := CASE WHEN v_mod = 11 THEN 0 WHEN v_mod = 10 THEN 9 ELSE v_mod END;

    IF substr(v_digits, 11, 1)::INTEGER <> v_expected THEN
      RETURN jsonb_build_object(
        'valid', false, 'kind', 'invalid', 'raw_digits', v_digits,
        'dni_storage', NULL, 'dni_canonical_8', NULL, 'cuit', v_digits,
        'cuit_valid', false, 'reason', 'invalid_cuit_check_digit'
      );
    END IF;

    v_middle8 := substr(v_digits, 3, 8);
    v_storage := COALESCE(NULLIF(ltrim(v_middle8, '0'), ''), '0');
    IF length(v_storage) < 7 OR length(v_storage) > 8 THEN
      RETURN jsonb_build_object(
        'valid', false, 'kind', 'invalid', 'raw_digits', v_digits,
        'dni_storage', NULL, 'dni_canonical_8', NULL, 'cuit', v_digits,
        'cuit_valid', true, 'reason', 'invalid_embedded_dni_length'
      );
    END IF;

    RETURN jsonb_build_object(
      'valid', true, 'kind', 'cuit', 'raw_digits', v_digits,
      'dni_storage', v_storage, 'dni_canonical_8', v_middle8, 'cuit', v_digits,
      'cuit_valid', true, 'reason', NULL
    );
  END IF;

  v_storage := ltrim(v_digits, '0');
  IF length(v_digits) BETWEEN 7 AND 8 AND length(v_storage) BETWEEN 7 AND 8 THEN
    RETURN jsonb_build_object(
      'valid', true, 'kind', 'dni', 'raw_digits', v_digits,
      'dni_storage', v_storage, 'dni_canonical_8', lpad(v_storage, 8, '0'), 'cuit', NULL,
      'cuit_valid', NULL, 'reason', NULL
    );
  END IF;

  RETURN jsonb_build_object(
    'valid', false, 'kind', 'invalid', 'raw_digits', v_digits,
    'dni_storage', NULL, 'dni_canonical_8', NULL, 'cuit', NULL,
    'cuit_valid', NULL, 'reason', 'invalid_length'
  );
END;
$$;

-- 5. Resolución interna centralizada de identidad (solo lectura)
CREATE OR REPLACE FUNCTION public.resolve_instrumentador_identity(p_raw_doc TEXT)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_norm JSONB;
  v_dni_8 TEXT;
  v_matches RECORD;
  v_match_count INTEGER := 0;
  v_primary public.instrumentadores%ROWTYPE;
  v_target public.instrumentadores%ROWTYPE;
  v_curr_dni TEXT;
  v_hops INTEGER := 0;
BEGIN
  v_norm := public.normalize_ar_document(p_raw_doc);
  IF NOT COALESCE((v_norm->>'valid')::boolean, false) THEN
    RETURN jsonb_build_object(
      'valid', false,
      'status', 'invalid_document',
      'norm', v_norm
    );
  END IF;

  v_dni_8 := v_norm->>'dni_canonical_8';

  FOR v_matches IN
    SELECT *
    FROM public.instrumentadores i
    WHERE (public.normalize_ar_document(i.dni)->>'dni_canonical_8') = v_dni_8
       OR (
         i.cuil IS NOT NULL
         AND COALESCE((public.normalize_ar_document(i.cuil)->>'valid')::boolean, false) = true
         AND (public.normalize_ar_document(i.cuil)->>'dni_canonical_8') = v_dni_8
       )
  LOOP
    v_match_count := v_match_count + 1;
    IF v_match_count = 1 THEN
      v_primary := v_matches;
    END IF;
  END LOOP;

  IF v_match_count = 0 THEN
    RETURN jsonb_build_object('valid', true, 'status', 'not_found', 'norm', v_norm);
  END IF;

  IF v_match_count > 1 THEN
    RETURN jsonb_build_object(
      'valid', true,
      'status', 'pending_review',
      'reason', 'multiple_matching_identities',
      'norm', v_norm
    );
  END IF;

  IF v_primary.estado_identidad = 'consolidado' AND v_primary.merged_into_dni IS NOT NULL THEN
    v_curr_dni := v_primary.merged_into_dni;
    LOOP
      v_hops := v_hops + 1;
      IF v_hops > 10 THEN
        RETURN jsonb_build_object('valid', true, 'status', 'pending_review', 'reason', 'consolidation_cycle', 'norm', v_norm);
      END IF;

      SELECT * INTO v_target FROM public.instrumentadores WHERE dni = v_curr_dni;
      IF NOT FOUND THEN
        RETURN jsonb_build_object('valid', true, 'status', 'pending_review', 'reason', 'missing_consolidation_target', 'norm', v_norm);
      END IF;

      IF v_target.estado_identidad = 'activo' AND v_target.activo = true THEN
        RETURN jsonb_build_object(
          'valid', true,
          'status', 'consolidated',
          'consolidated_from_dni', v_primary.dni,
          'norm', v_norm,
          'instrumentador', row_to_json(v_target)::jsonb
        );
      ELSIF v_target.estado_identidad = 'consolidado' AND v_target.merged_into_dni IS NOT NULL THEN
        v_curr_dni := v_target.merged_into_dni;
      ELSE
        RETURN jsonb_build_object('valid', true, 'status', 'pending_review', 'reason', 'inactive_consolidation_target', 'norm', v_norm);
      END IF;
    END LOOP;
  END IF;

  IF v_primary.estado_identidad = 'inactivo' OR (v_primary.activo = false AND v_primary.estado_identidad <> 'pendiente_revision') THEN
    RETURN jsonb_build_object(
      'valid', true,
      'status', 'inactive',
      'norm', v_norm
    );
  END IF;

  IF v_primary.estado_identidad = 'pendiente_revision' THEN
    RETURN jsonb_build_object(
      'valid', true,
      'status', 'pending_review',
      'reason', 'flagged_pending_review',
      'norm', v_norm
    );
  END IF;

  RETURN jsonb_build_object(
    'valid', true,
    'status', 'found',
    'norm', v_norm,
    'instrumentador', row_to_json(v_primary)::jsonb
  );
END;
$$;

-- 6. RPC de consulta estrictamente de lectura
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
    RETURN jsonb_build_object(
      'success', true,
      'status', v_status,
      'found', true,
      'created', false,
      'consolidated_from_dni', v_res->>'consolidated_from_dni',
      'normalized_dni', v_res->'norm'->>'dni_storage',
      'instrumentador', jsonb_build_object(
        'id', v_inst->>'id',
        'dni', v_inst->>'dni',
        'nombre_completo', v_inst->>'nombre_completo',
        'email', v_inst->>'email',
        'cuil', v_inst->>'cuil',
        'cbu', v_inst->>'cbu',
        'alias_bancario', v_inst->>'alias_bancario',
        'banco', v_inst->>'banco'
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

-- 7. RPC de alta explícita confirmada con bloqueo transaccional anti-duplicados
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

  -- Bloqueo transaccional por documento canónico (previene altas simultáneas desde 2 dispositivos)
  PERFORM pg_advisory_xact_lock(hashtext('inst_doc_' || v_dni_8));

  -- Revalidación dentro de la transacción
  v_res := public.resolve_instrumentador_identity(v_dni_8);
  v_status := v_res->>'status';

  IF v_status IN ('found', 'consolidated') THEN
    RETURN jsonb_build_object(
      'success', true,
      'status', v_status,
      'found', true,
      'created', false,
      'consolidated_from_dni', v_res->>'consolidated_from_dni',
      'instrumentador', jsonb_build_object(
        'id', v_res->'instrumentador'->>'id',
        'dni', v_res->'instrumentador'->>'dni',
        'nombre_completo', v_res->'instrumentador'->>'nombre_completo',
        'email', v_res->'instrumentador'->>'email',
        'cuil', v_res->'instrumentador'->>'cuil',
        'cbu', v_res->'instrumentador'->>'cbu',
        'alias_bancario', v_res->'instrumentador'->>'alias_bancario',
        'banco', v_res->'instrumentador'->>'banco'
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
        'id', v_inst.id,
        'dni', v_inst.dni,
        'nombre_completo', v_inst.nombre_completo,
        'email', v_inst.email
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
      'id', v_inst.id,
      'dni', v_inst.dni,
      'nombre_completo', v_inst.nombre_completo,
      'email', v_inst.email
    )
  );
END;
$$;

-- 8. Wrapper compatible para consumidores existentes de identificar_instrumentador_por_dni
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

  RETURN public.registrar_instrumentador_confirmado(p_dni, p_nombre_completo, p_email, true);
END;
$$;

-- 9. Actualizar webhook surgery.sheet_completed para enviar identidad vigente y estable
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
        v_inst_dni_8 := v_res->'norm'->>'dni_canonical_8';
        v_company_id := v_inst->>'ossum_company_id';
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

-- 10. Permisos explícitos
REVOKE ALL ON FUNCTION public.normalize_ar_document(TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.normalize_ar_document(TEXT) TO anon, authenticated, service_role;

REVOKE ALL ON FUNCTION public.resolve_instrumentador_identity(TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.resolve_instrumentador_identity(TEXT) TO service_role;

REVOKE ALL ON FUNCTION public.consultar_instrumentador_por_dni(TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.consultar_instrumentador_por_dni(TEXT) TO anon, authenticated, service_role;

REVOKE ALL ON FUNCTION public.registrar_instrumentador_confirmado(TEXT, TEXT, TEXT, BOOLEAN) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.registrar_instrumentador_confirmado(TEXT, TEXT, TEXT, BOOLEAN) TO anon, authenticated, service_role;

REVOKE ALL ON FUNCTION public.identificar_instrumentador_por_dni(TEXT, TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.identificar_instrumentador_por_dni(TEXT, TEXT, TEXT) TO anon, authenticated, service_role;
