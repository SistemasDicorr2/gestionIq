-- Fix urgente: 991 fichas Pendientes y 1300 Enviadas tenían token IS NULL (solo tenían short_code en short_links)
-- Esto hacía que submit_ficha_cirugia y registrar_evidencia_ficha fallaran con "Faltan parámetros obligatorios."

-- 1. Asegurar DEFAULT gen_random_uuid() en public.reportes.token
ALTER TABLE public.reportes ALTER COLUMN token SET DEFAULT gen_random_uuid();

-- 2. Backfill seguro de token en filas existentes con token IS NULL
-- (No cambia estado, por lo que no dispara triggers de Enviado ni webhooks)
UPDATE public.reportes
SET token = gen_random_uuid()
WHERE token IS NULL;

-- 3. Defensa adicional en get_ficha_by_token: si alguna fila entrara por short_code sin token, asignarlo en el momento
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

  -- Garantizar que la fila tenga token UUID antes de devolverla
  UPDATE public.reportes
  SET token = gen_random_uuid()
  WHERE id = v_reporte_id AND token IS NULL;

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
