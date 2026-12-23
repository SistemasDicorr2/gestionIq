-- ============================================================================
-- Actualización de submit_ficha_cirugia para resolver identidad vía
-- public.resolve_instrumentador_identity (equivalencia CUIL/DNI y consolidados)
-- ============================================================================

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
  v_res jsonb;
  v_res_status text;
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

  v_res := public.resolve_instrumentador_identity(v_dni);
  v_res_status := v_res->>'status';

  IF v_res_status IN ('found', 'consolidated') THEN
    v_dni := v_res->'instrumentador'->>'dni';
    IF v_inst_nombre = '' THEN
      v_inst_nombre := v_res->'instrumentador'->>'nombre_completo';
    END IF;
  ELSIF v_res_status IN ('inactive', 'pending_review') THEN
    RETURN jsonb_build_object('success', false, 'code', 'VALIDATION', 'error', 'El legajo del instrumentador requiere revisión administrativa.');
  ELSE
    RETURN jsonb_build_object('success', false, 'code', 'VALIDATION', 'error', 'El instrumentador no está registrado.');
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

  IF v_url_firma = '' THEN
    RETURN jsonb_build_object('success', false, 'code', 'VALIDATION', 'error', 'La firma digital es obligatoria.');
  END IF;

  IF NOT v_acepta THEN
    RETURN jsonb_build_object('success', false, 'code', 'VALIDATION', 'error', 'Debe aceptar los términos para enviar la ficha.');
  END IF;

  UPDATE public.reportes
  SET
    instrumentador_completado = v_inst_nombre,
    instrumentador_dni        = v_dni,
    set_completo              = v_set_completo,
    informe_faltante          = v_informe_faltante,
    rating_puntualidad        = v_r_punt,
    rating_condiciones        = v_r_cond,
    rating_asesoramiento      = v_r_ases,
    rating_evaluacion_general = v_r_gen,
    consumo_realizado         = NULLIF(v_consumo, ''),
    observaciones             = NULLIF(trim(COALESCE(p_payload->>'observaciones', '')), ''),
    tipo_logistica            = NULLIF(v_tipo_logistica, ''),
    url_firma                 = v_url_firma,
    acepta_terminos           = true,
    estado                    = 'Enviado',
    fecha_envio               = now()
  WHERE id = v_rep.id;

  RETURN jsonb_build_object('success', true, 'already_submitted', false, 'reporte_id', v_rep.id);
END;
$$;
