-- Migration: 20261216_r2_evidences_bridge_and_indexes.sql
-- 1. Índices faltantes en public.reporte_evidencias (supabase-postgres-best-practices)
-- 2. Trigger webhook saliente surgery.evidences_added separando Instrumentadores vs Consumo (Logística Interna)
-- 3. Habilitar evento surgery.evidences_added en api_webhook_subscriptions para OSSUM COR

BEGIN;

-- 1. Índices de rendimiento en public.reporte_evidencias
CREATE INDEX IF NOT EXISTS idx_reporte_evidencias_reporte_area
  ON public.reporte_evidencias (reporte_id, area);

CREATE INDEX IF NOT EXISTS idx_reporte_evidencias_control_id
  ON public.reporte_evidencias (logistica_control_id)
  WHERE logistica_control_id IS NOT NULL;

-- 2. Habilitar surgery.evidences_added en la suscripción de OSSUM COR
UPDATE public.api_webhook_subscriptions
SET events = ARRAY['surgery.sheet_completed', 'surgery.evidences_added']
WHERE client_name = 'OSSUM COR'
  AND NOT ('surgery.evidences_added' = ANY(events));

-- 3. Trigger saliente cuando se adjunta evidencia R2 a una cirugía vinculada con OSSUM COR
CREATE OR REPLACE FUNCTION public.notify_ossum_evidences_added()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_rep RECORD;
  v_ctrl RECORD;
  v_sub RECORD;
  v_r2_base TEXT;
  v_area TEXT;
  v_category TEXT;
  v_public_url TEXT;
  v_event_id UUID := gen_random_uuid();
  v_occurred_at TIMESTAMPTZ := COALESCE(NEW.created_at, now());
  v_payload JSONB;
  v_payload_text TEXT;
  v_signature TEXT;
BEGIN
  IF NEW.reporte_id IS NULL THEN
    RETURN NEW;
  END IF;

  SELECT id, id_cirugia, external_id
  INTO v_rep
  FROM public.reportes
  WHERE id = NEW.reporte_id;

  IF NOT FOUND OR v_rep.external_id IS NULL THEN
    RETURN NEW;
  END IF;

  -- Clasificación estricta: Instrumentadores vs Consumo (Logística Interna)
  v_area := COALESCE(
    NULLIF(BTRIM(NEW.area), ''),
    CASE WHEN NEW.logistica_control_id IS NOT NULL THEN 'logistica' ELSE 'instrumentadores' END
  );

  v_category := CASE
    WHEN LOWER(v_area) = 'logistica' OR NEW.logistica_control_id IS NOT NULL THEN 'consumo_logistica'
    ELSE 'instrumentadores'
  END;

  -- Obtener metadata del control de logística si corresponde
  IF NEW.logistica_control_id IS NOT NULL THEN
    SELECT estado, observaciones, fecha_retiro
    INTO v_ctrl
    FROM public.logistica_controles
    WHERE id = NEW.logistica_control_id;
  END IF;

  -- Base URL pública de R2
  SELECT NULLIF(BTRIM(value #>> '{}'), '')
  INTO v_r2_base
  FROM public.resumen_operativo_config
  WHERE key = 'r2_public_url';

  v_public_url := CASE
    WHEN v_r2_base IS NOT NULL THEN RTRIM(v_r2_base, '/') || '/' || LTRIM(NEW.object_key, '/')
    ELSE NULL
  END;

  v_payload := jsonb_build_object(
    'event', 'surgery.evidences_added',
    'event_id', v_event_id::text,
    'occurred_at', to_char(v_occurred_at AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'data', jsonb_build_object(
      'reporte_id', v_rep.id,
      'id_cirugia', v_rep.id_cirugia,
      'external_id', v_rep.external_id,
      'evidence', jsonb_build_object(
        'id', NEW.id,
        'area', v_area,
        'category', v_category,
        'logistica_control_id', NEW.logistica_control_id,
        'control_estado', CASE WHEN NEW.logistica_control_id IS NOT NULL THEN v_ctrl.estado ELSE NULL END,
        'control_observaciones', CASE WHEN NEW.logistica_control_id IS NOT NULL THEN v_ctrl.observaciones ELSE NULL END,
        'control_fecha_retiro', CASE WHEN NEW.logistica_control_id IS NOT NULL THEN v_ctrl.fecha_retiro ELSE NULL END,
        'object_key', NEW.object_key,
        'file_name', NEW.file_name,
        'content_type', NEW.content_type,
        'size_bytes', NEW.size_bytes,
        'url', v_public_url,
        'created_at', to_char(v_occurred_at AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')
      )
    )
  );

  v_payload_text := v_payload::text;

  FOR v_sub IN
    SELECT id, target_url, webhook_secret
    FROM public.api_webhook_subscriptions
    WHERE active = true
      AND 'surgery.evidences_added' = ANY(events)
      AND target_url IS NOT NULL
      AND target_url NOT LIKE '%<DOMINIO%'
  LOOP
    v_signature := 'sha256=' || encode(
      hmac(
        convert_to(v_payload_text, 'utf8'),
        convert_to(v_sub.webhook_secret, 'utf8'),
        'sha256'
      ),
      'hex'
    );

    PERFORM net.http_post(
      url := v_sub.target_url,
      headers := jsonb_build_object(
        'Content-Type', 'application/json',
        'X-GIQ-Signature', v_signature
      ),
      body := v_payload
    );
  END LOOP;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_reporte_evidencias_webhook_added ON public.reporte_evidencias;
CREATE TRIGGER trg_reporte_evidencias_webhook_added
  AFTER INSERT ON public.reporte_evidencias
  FOR EACH ROW
  EXECUTE FUNCTION public.notify_ossum_evidences_added();

COMMIT;
