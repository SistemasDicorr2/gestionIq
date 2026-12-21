-- Fase 3: Cierre progresivo de RLS y Storage tras migrar frontend a RPCs seguras (Fase 1 + Fase 2)

-- 1. Asegurar que autenticar_y_obtener_resumen y get_instrumentador_activity operen como SECURITY DEFINER
-- (necesario antes de cerrar SELECT directo de anon sobre instrumentadores, reportes e instrumentador_tokens)
CREATE OR REPLACE FUNCTION public.autenticar_y_obtener_resumen(p_token text, p_dni text)
RETURNS json
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $function$
DECLARE
  v_instrumentador_dni text;
  v_instrumentador_info json;
  v_activity_data json;
BEGIN
  SELECT dni INTO v_instrumentador_dni
  FROM public.instrumentadores
  WHERE activity_token = p_token AND dni = p_dni;

  IF v_instrumentador_dni IS NOT NULL THEN
    SELECT row_to_json(i)
    INTO v_instrumentador_info
    FROM (
      SELECT dni, nombre_completo, alias, telefono, lugar_trabajo, cuil, cbu, alias_bancario, banco, email
      FROM public.instrumentadores
      WHERE dni = v_instrumentador_dni
    ) i;

    SELECT json_agg(row_to_json(t))
    INTO v_activity_data
    FROM (
      SELECT
        r.id,
        r.fecha_cirugia,
        r.paciente,
        r.cliente AS cliente_nombre,
        r.medico AS medico_nombre,
        r.estado,
        r.estado_pago,
        r.monto_a_pagar,
        r.tipo_cirugia,
        op.comprobante_object_key,
        op.fecha_emision AS fecha_pago,
        p.orden_de_pago_id
      FROM public.reportes r
      LEFT JOIN public.pagos p ON r.pago_id = p.id
      LEFT JOIN public.ordenes_de_pago op ON p.orden_de_pago_id = op.id
      WHERE r.instrumentador_dni = v_instrumentador_dni
      ORDER BY r.fecha_cirugia DESC
    ) t;

    RETURN json_build_object(
      'instrumentador_info', v_instrumentador_info,
      'activity_summary', coalesce(v_activity_data, '[]'::json)
    );
  ELSE
    RETURN NULL;
  END IF;
END;
$function$;

ALTER FUNCTION public.get_instrumentador_activity(text)
  SECURITY DEFINER
  SET search_path = public, extensions;

-- 2. Garantizar cobertura completa para usuarios administrativos (authenticated) antes de retirar políticas abiertas
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'public' AND tablename = 'instrumentadores'
      AND policyname = 'Allow authenticated users full access'
  ) THEN
    CREATE POLICY "Allow authenticated users full access"
      ON public.instrumentadores
      FOR ALL
      TO authenticated
      USING (true)
      WITH CHECK (true);
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'public' AND tablename = 'instrumentador_tokens'
      AND policyname = 'Allow authenticated users full access'
  ) THEN
    CREATE POLICY "Allow authenticated users full access"
      ON public.instrumentador_tokens
      FOR ALL
      TO authenticated
      USING (true)
      WITH CHECK (true);
  END IF;
END $$;

-- 3. Retirar políticas abiertas / anónimas directas reemplazadas por RPCs SECURITY DEFINER
DROP POLICY IF EXISTS "Permitir todas las operaciones de escritura en reportes" ON public.reportes;
DROP POLICY IF EXISTS "Allow anon read access to relevant reports" ON public.reportes;
DROP POLICY IF EXISTS "Allow anon update for pending reports" ON public.reportes;

DROP POLICY IF EXISTS "Public instrumentadores are viewable by everyone" ON public.instrumentadores;
DROP POLICY IF EXISTS "Anyone can create an instrumentador" ON public.instrumentadores;

DROP POLICY IF EXISTS "Allow public read access" ON public.instrumentador_tokens;

DROP POLICY IF EXISTS "Allow anon insert for accessible reports" ON public.reporte_evidencias;
DROP POLICY IF EXISTS "Allow anon select for accessible reports evidence" ON public.reporte_evidencias;

DROP POLICY IF EXISTS "Allow public read access" ON public.short_links;

-- 4. Storage: retirar políticas TEMP DEBUG y acotar bucket firmas (máx 5 MB, solo imágenes webp/png/jpeg)
DROP POLICY IF EXISTS "TEMP DEBUG - Allow All Anon Inserts" ON storage.objects;
DROP POLICY IF EXISTS "TEMP DEBUG - Allow All Anon Selects" ON storage.objects;

UPDATE storage.buckets
SET
  file_size_limit = 5242880,
  allowed_mime_types = ARRAY['image/webp', 'image/png', 'image/jpeg']
WHERE id = 'firmas';
