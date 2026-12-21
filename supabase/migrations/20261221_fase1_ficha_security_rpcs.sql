-- Fase 1: Remediación aditiva del circuito de instrumentadores (RPCs SECURITY DEFINER + DEFAULT 'Pendiente')
-- No elimina políticas RLS existentes todavía (se cierran en Fase 3 tras migrar y validar el frontend).

-- 1. Corregir DEFAULT inválido de reportes.estado ('pendientes' -> 'Pendiente')
ALTER TABLE public.reportes ALTER COLUMN estado SET DEFAULT 'Pendiente';

-- 2. Índice para reutilización rápida de tokens vigentes de actividad
CREATE INDEX IF NOT EXISTS idx_instrumentador_tokens_dni_expires
  ON public.instrumentador_tokens (instrumentador_dni, expires_at DESC);

-- 3. Actualizar create_instrumentador_token para reutilizar token vigente (evita duplicación en recargas)
CREATE OR REPLACE FUNCTION public.create_instrumentador_token(
  p_instrumentador_dni text,
  p_dias_validez integer DEFAULT 3
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_dni text;
  v_existing_token text;
  v_new_token text;
  v_days integer;
BEGIN
  v_dni := regexp_replace(COALESCE(p_instrumentador_dni, ''), '\D', '', 'g');
  IF length(v_dni) < 7 THEN
    RAISE EXCEPTION 'DNI inválido para generar token';
  END IF;

  v_days := GREATEST(1, LEAST(COALESCE(p_dias_validez, 3), 30));

  SELECT token INTO v_existing_token
  FROM public.instrumentador_tokens
  WHERE instrumentador_dni = v_dni
    AND expires_at > now() + interval '12 hours'
  ORDER BY expires_at DESC
  LIMIT 1;

  IF v_existing_token IS NOT NULL THEN
    RETURN v_existing_token;
  END IF;

  v_new_token := encode(gen_random_bytes(16), 'hex');

  INSERT INTO public.instrumentador_tokens (instrumentador_dni, token, expires_at)
  VALUES (
    v_dni,
    v_new_token,
    now() + make_interval(days => v_days)
  );

  RETURN v_new_token;
END;
$$;

-- 4. RPC: get_ficha_by_token — devuelve solo campos operativos autorizados de la ficha
CREATE OR REPLACE FUNCTION public.get_ficha_by_token(
  p_token text DEFAULT NULL,
  p_short_code text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_reporte_id bigint;
  v_uuid uuid;
  v_row jsonb;
BEGIN
  IF NULLIF(trim(COALESCE(p_short_code, '')), '') IS NOT NULL THEN
    SELECT sl.reporte_id INTO v_reporte_id
    FROM public.short_links sl
    WHERE sl.short_code = trim(p_short_code)
    LIMIT 1;

    IF v_reporte_id IS NULL THEN
      RETURN jsonb_build_object('success', false, 'error', 'El enlace corto no es válido o ha expirado.');
    END IF;
  ELSIF NULLIF(trim(COALESCE(p_token, '')), '') IS NOT NULL THEN
    BEGIN
      v_uuid := trim(p_token)::uuid;
    EXCEPTION WHEN invalid_text_representation THEN
      RETURN jsonb_build_object('success', false, 'error', 'El enlace no es válido o ha expirado.');
    END;

    SELECT r.id INTO v_reporte_id
    FROM public.reportes r
    WHERE r.token = v_uuid
    LIMIT 1;

    IF v_reporte_id IS NULL THEN
      RETURN jsonb_build_object('success', false, 'error', 'El enlace no es válido o ha expirado.');
    END IF;
  ELSE
    RETURN jsonb_build_object('success', false, 'error', 'Enlace inválido. No se proporcionó un identificador.');
  END IF;

  SELECT jsonb_build_object(
    'id', r.id,
    'id_cirugia', r.id_cirugia,
    'token', r.token,
    'paciente', r.paciente,
    'medico', r.medico,
    'lugar_cirugia', r.lugar_cirugia,
    'fecha_cirugia', r.fecha_cirugia,
    'tipo_cirugia', r.tipo_cirugia,
    'material', r.material,
    'cliente', r.cliente,
    'observaciones', r.observaciones,
    'info_adicional', r.info_adicional,
    'mensaje_inicio', r.mensaje_inicio,
    'estado', r.estado,
    'fecha_envio', r.fecha_envio,
    'instrumentador', r.instrumentador,
    'instrumentador_completado', r.instrumentador_completado,
    'instrumentador_dni', r.instrumentador_dni,
    'representante_ventas', r.representante_ventas
  )
  INTO v_row
  FROM public.reportes r
  WHERE r.id = v_reporte_id;

  IF v_row IS NULL THEN
    RETURN jsonb_build_object('success', false, 'error', 'No se pudo encontrar la cirugía asociada al enlace.');
  END IF;

  RETURN jsonb_build_object('success', true, 'data', v_row);
END;
$$;

-- 5. RPC: identificar_instrumentador_por_dni — consulta/alta segura sin exponer datos bancarios
CREATE OR REPLACE FUNCTION public.identificar_instrumentador_por_dni(
  p_dni text,
  p_nombre_completo text DEFAULT NULL,
  p_email text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_dni text;
  v_nombre text;
  v_email text;
  v_inst record;
BEGIN
  v_dni := regexp_replace(COALESCE(p_dni, ''), '\D', '', 'g');
  IF length(v_dni) < 7 THEN
    RETURN jsonb_build_object('success', false, 'error', 'Por favor, ingrese un DNI válido.');
  END IF;

  SELECT dni, nombre_completo, email
  INTO v_inst
  FROM public.instrumentadores
  WHERE dni = v_dni
  LIMIT 1;

  IF FOUND THEN
    RETURN jsonb_build_object(
      'success', true,
      'found', true,
      'created', false,
      'instrumentador', jsonb_build_object(
        'dni', v_inst.dni,
        'nombre_completo', v_inst.nombre_completo,
        'email', v_inst.email
      )
    );
  END IF;

  v_nombre := trim(COALESCE(p_nombre_completo, ''));
  v_email := lower(trim(COALESCE(p_email, '')));

  IF v_nombre = '' THEN
    RETURN jsonb_build_object(
      'success', true,
      'found', false,
      'created', false,
      'instrumentador', NULL
    );
  END IF;

  IF v_email <> '' AND v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' THEN
    RETURN jsonb_build_object('success', false, 'error', 'El correo electrónico ingresado no es válido.');
  END IF;

  INSERT INTO public.instrumentadores (dni, nombre_completo, email)
  VALUES (v_dni, v_nombre, NULLIF(v_email, ''))
  ON CONFLICT (dni) DO NOTHING;

  SELECT dni, nombre_completo, email
  INTO v_inst
  FROM public.instrumentadores
  WHERE dni = v_dni
  LIMIT 1;

  RETURN jsonb_build_object(
    'success', true,
    'found', true,
    'created', true,
    'instrumentador', jsonb_build_object(
      'dni', v_inst.dni,
      'nombre_completo', v_inst.nombre_completo,
      'email', v_inst.email
    )
  );
END;
$$;

-- 6. RPC: submit_ficha_cirugia — envío transaccional e idempotente con bloqueo FOR UPDATE
CREATE OR REPLACE FUNCTION public.submit_ficha_cirugia(
  p_reporte_id bigint,
  p_token uuid,
  p_payload jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_rep public.reportes%ROWTYPE;
  v_dni text;
  v_inst_nombre text;
  v_set_completo boolean;
  v_informe_faltante boolean;
  v_r_punt smallint;
  v_r_cond smallint;
  v_r_ases smallint;
  v_r_gen smallint;
  v_consumo text;
  v_tipo_logistica text;
  v_url_firma text;
  v_acepta boolean;
BEGIN
  IF p_reporte_id IS NULL OR p_token IS NULL OR p_payload IS NULL THEN
    RETURN jsonb_build_object('success', false, 'code', 'BAD_REQUEST', 'error', 'Faltan parámetros obligatorios.');
  END IF;

  SELECT * INTO v_rep
  FROM public.reportes
  WHERE id = p_reporte_id
    AND token = p_token
  FOR UPDATE;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'code', 'NOT_FOUND', 'error', 'Ficha no encontrada o token inválido.');
  END IF;

  IF v_rep.estado = 'Enviado' THEN
    RETURN jsonb_build_object('success', true, 'already_submitted', true, 'reporte_id', v_rep.id);
  END IF;

  IF v_rep.estado <> 'Pendiente' THEN
    RETURN jsonb_build_object(
      'success', false,
      'code', 'INVALID_STATE',
      'error', 'Esta ficha ya no se encuentra disponible para envío (estado: ' || v_rep.estado || ').'
    );
  END IF;

  v_dni := regexp_replace(COALESCE(p_payload->>'instrumentador_dni', ''), '\D', '', 'g');
  v_inst_nombre := trim(COALESCE(p_payload->>'instrumentador_completado', ''));
  v_consumo := trim(COALESCE(p_payload->>'consumo_realizado', ''));
  v_tipo_logistica := trim(COALESCE(p_payload->>'tipo_logistica', ''));
  v_url_firma := trim(COALESCE(p_payload->>'url_firma', ''));
  v_acepta := COALESCE((p_payload->>'acepta_terminos')::boolean, false);

  IF length(v_dni) < 7 THEN
    RETURN jsonb_build_object('success', false, 'code', 'VALIDATION', 'error', 'DNI de instrumentador inválido.');
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.instrumentadores WHERE dni = v_dni) THEN
    RETURN jsonb_build_object('success', false, 'code', 'VALIDATION', 'error', 'El instrumentador no está registrado.');
  END IF;

  IF v_inst_nombre = '' THEN
    SELECT nombre_completo INTO v_inst_nombre FROM public.instrumentadores WHERE dni = v_dni;
  END IF;

  IF p_payload->'set_completo' IS NULL OR jsonb_typeof(p_payload->'set_completo') <> 'boolean' THEN
    RETURN jsonb_build_object('success', false, 'code', 'VALIDATION', 'error', 'Debe indicar si recibió el set completo.');
  END IF;
  v_set_completo := (p_payload->>'set_completo')::boolean;

  IF v_set_completo = false THEN
    IF p_payload->'informe_faltante' IS NULL OR jsonb_typeof(p_payload->'informe_faltante') <> 'boolean' THEN
      RETURN jsonb_build_object('success', false, 'code', 'VALIDATION', 'error', 'Debe indicar si se informó a tiempo sobre la falta.');
    END IF;
    v_informe_faltante := (p_payload->>'informe_faltante')::boolean;
  ELSE
    v_informe_faltante := NULL;
  END IF;

  v_r_punt := COALESCE((p_payload->>'rating_puntualidad')::smallint, 0);
  v_r_cond := COALESCE((p_payload->>'rating_condiciones')::smallint, 0);
  v_r_ases := COALESCE((p_payload->>'rating_asesoramiento')::smallint, 0);
  v_r_gen  := COALESCE((p_payload->>'rating_evaluacion_general')::smallint, 0);

  IF v_r_punt NOT BETWEEN 1 AND 5
     OR v_r_cond NOT BETWEEN 1 AND 5
     OR v_r_ases NOT BETWEEN 1 AND 5
     OR v_r_gen NOT BETWEEN 1 AND 5 THEN
    RETURN jsonb_build_object('success', false, 'code', 'VALIDATION', 'error', 'Todas las calificaciones deben estar entre 1 y 5.');
  END IF;

  IF v_consumo = '' THEN
    RETURN jsonb_build_object('success', false, 'code', 'VALIDATION', 'error', 'El consumo realizado es obligatorio.');
  END IF;

  IF v_tipo_logistica = '' THEN
    RETURN jsonb_build_object('success', false, 'code', 'VALIDATION', 'error', 'Debe seleccionar una opción de logística.');
  END IF;

  IF NOT v_acepta THEN
    RETURN jsonb_build_object('success', false, 'code', 'VALIDATION', 'error', 'Debe aceptar los términos para continuar.');
  END IF;

  IF v_url_firma = '' THEN
    RETURN jsonb_build_object('success', false, 'code', 'VALIDATION', 'error', 'La firma digital es obligatoria.');
  END IF;

  UPDATE public.reportes
  SET
    instrumentador_dni = v_dni,
    instrumentador_completado = v_inst_nombre,
    set_completo = v_set_completo,
    informe_faltante = v_informe_faltante,
    rating_puntualidad = v_r_punt,
    rating_condiciones = v_r_cond,
    rating_asesoramiento = v_r_ases,
    rating_evaluacion_general = v_r_gen,
    consumo_realizado = v_consumo,
    representante_ventas = NULLIF(trim(COALESCE(p_payload->>'representante_ventas', '')), ''),
    observaciones = NULLIF(trim(COALESCE(p_payload->>'observaciones', '')), ''),
    tipo_logistica = v_tipo_logistica,
    transporte_utilizado = NULLIF(trim(COALESCE(p_payload->>'transporte_utilizado', '')), ''),
    duracion_cirugia = NULLIF(trim(COALESCE(p_payload->>'duracion_cirugia', '')), ''),
    acepta_terminos = true,
    url_firma = v_url_firma,
    estado = 'Enviado',
    fecha_envio = now()
  WHERE id = v_rep.id;

  RETURN jsonb_build_object('success', true, 'already_submitted', false, 'reporte_id', v_rep.id);
END;
$$;

-- 7. RPCs: obtener_evidencias_ficha y registrar_evidencia_ficha (evidencias post-envío seguras)
CREATE OR REPLACE FUNCTION public.obtener_evidencias_ficha(
  p_reporte_id bigint,
  p_token uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_items jsonb;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.reportes
    WHERE id = p_reporte_id
      AND token = p_token
      AND estado IN ('Pendiente', 'Enviado')
  ) THEN
    RETURN jsonb_build_object('success', false, 'error', 'Ficha no autorizada.');
  END IF;

  SELECT COALESCE(jsonb_agg(to_jsonb(re) ORDER BY re.created_at ASC), '[]'::jsonb)
  INTO v_items
  FROM public.reporte_evidencias re
  WHERE re.reporte_id = p_reporte_id
    AND re.area = 'instrumentadores';

  RETURN jsonb_build_object('success', true, 'data', v_items);
END;
$$;

CREATE OR REPLACE FUNCTION public.registrar_evidencia_ficha(
  p_reporte_id bigint,
  p_token uuid,
  p_evidences jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_item jsonb;
  v_inserted jsonb := '[]'::jsonb;
  v_row public.reporte_evidencias%ROWTYPE;
BEGIN
  IF p_evidences IS NULL OR jsonb_typeof(p_evidences) <> 'array' OR jsonb_array_length(p_evidences) = 0 THEN
    RETURN jsonb_build_object('success', false, 'error', 'No se recibieron evidencias válidas.');
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.reportes
    WHERE id = p_reporte_id
      AND token = p_token
      AND estado IN ('Pendiente', 'Enviado')
  ) THEN
    RETURN jsonb_build_object('success', false, 'error', 'Ficha no autorizada para adjuntar evidencias.');
  END IF;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_evidences)
  LOOP
    IF NULLIF(trim(COALESCE(v_item->>'object_key', '')), '') IS NULL THEN
      CONTINUE;
    END IF;

    INSERT INTO public.reporte_evidencias (
      reporte_id,
      object_key,
      file_name,
      content_type,
      size_bytes,
      area
    )
    VALUES (
      p_reporte_id,
      trim(v_item->>'object_key'),
      NULLIF(trim(COALESCE(v_item->>'file_name', '')), ''),
      NULLIF(trim(COALESCE(v_item->>'content_type', '')), ''),
      NULLIF(v_item->>'size_bytes', '')::bigint,
      'instrumentadores'
    )
    RETURNING * INTO v_row;

    v_inserted := v_inserted || jsonb_build_array(to_jsonb(v_row));
  END LOOP;

  RETURN jsonb_build_object('success', true, 'data', v_inserted);
END;
$$;

-- 8. Permisos de ejecución explícitos (anon + authenticated)
REVOKE ALL ON FUNCTION public.get_ficha_by_token(text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_ficha_by_token(text, text) TO anon, authenticated;

REVOKE ALL ON FUNCTION public.identificar_instrumentador_por_dni(text, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.identificar_instrumentador_por_dni(text, text, text) TO anon, authenticated;

REVOKE ALL ON FUNCTION public.submit_ficha_cirugia(bigint, uuid, jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.submit_ficha_cirugia(bigint, uuid, jsonb) TO anon, authenticated;

REVOKE ALL ON FUNCTION public.obtener_evidencias_ficha(bigint, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.obtener_evidencias_ficha(bigint, uuid) TO anon, authenticated;

REVOKE ALL ON FUNCTION public.registrar_evidencia_ficha(bigint, uuid, jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.registrar_evidencia_ficha(bigint, uuid, jsonb) TO anon, authenticated;

REVOKE ALL ON FUNCTION public.create_instrumentador_token(text, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.create_instrumentador_token(text, integer) TO anon, authenticated;
