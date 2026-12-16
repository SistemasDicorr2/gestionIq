-- Migration: 20261216_nivel5_resilience_bidir_billing.sql
-- Nivel 5:
-- 1. Cola de reintentos y auditoría de webhooks (api_webhook_deliveries + pg_cron cada 5 min)
-- 2. Campos de liquidación cruzada OSSUM Facturación <-> Gestión IQ Pagos en public.reportes

BEGIN;

-- 1. Columnas de facturación OSSUM en public.reportes
ALTER TABLE public.reportes
  ADD COLUMN IF NOT EXISTS ossum_billing_status TEXT,
  ADD COLUMN IF NOT EXISTS ossum_billed_amount NUMERIC,
  ADD COLUMN IF NOT EXISTS ossum_invoice_number TEXT,
  ADD COLUMN IF NOT EXISTS ossum_billed_at TIMESTAMPTZ;

-- 2. Tabla de auditoría y cola de reintentos (Dead-Letter Queue)
CREATE TABLE IF NOT EXISTS public.api_webhook_deliveries (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  subscription_id UUID REFERENCES public.api_webhook_subscriptions(id) ON DELETE CASCADE,
  event TEXT NOT NULL,
  event_id UUID NOT NULL,
  target_url TEXT NOT NULL,
  payload JSONB NOT NULL,
  signature TEXT NOT NULL,
  pg_net_request_id BIGINT,
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'delivered', 'retrying', 'failed_permanent')),
  http_code INTEGER,
  error_message TEXT,
  attempts INTEGER NOT NULL DEFAULT 1,
  max_attempts INTEGER NOT NULL DEFAULT 6,
  next_retry_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  delivered_at TIMESTAMPTZ
);

ALTER TABLE public.api_webhook_deliveries ENABLE ROW LEVEL SECURITY;

CREATE INDEX IF NOT EXISTS idx_webhook_deliveries_retry_queue
  ON public.api_webhook_deliveries (status, next_retry_at)
  WHERE status IN ('pending', 'retrying');

CREATE INDEX IF NOT EXISTS idx_webhook_deliveries_pg_net
  ON public.api_webhook_deliveries (pg_net_request_id)
  WHERE pg_net_request_id IS NOT NULL;

-- 3. Helper unificado para encolar y despachar webhooks con registro en api_webhook_deliveries
CREATE OR REPLACE FUNCTION public.dispatch_ossum_webhook_event(
  p_event TEXT,
  p_event_id UUID,
  p_payload JSONB
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_sub RECORD;
  v_payload_text TEXT := p_payload::text;
  v_signature TEXT;
  v_req_id BIGINT;
BEGIN
  FOR v_sub IN
    SELECT id, target_url, webhook_secret
    FROM public.api_webhook_subscriptions
    WHERE active = true
      AND p_event = ANY(events)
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

    SELECT net.http_post(
      url := v_sub.target_url,
      headers := jsonb_build_object(
        'Content-Type', 'application/json',
        'X-GIQ-Signature', v_signature
      ),
      body := p_payload
    ) INTO v_req_id;

    INSERT INTO public.api_webhook_deliveries (
      subscription_id,
      event,
      event_id,
      target_url,
      payload,
      signature,
      pg_net_request_id,
      status,
      attempts
    ) VALUES (
      v_sub.id,
      p_event,
      p_event_id,
      v_sub.target_url,
      p_payload,
      v_signature,
      v_req_id,
      'pending',
      1
    );
  END LOOP;
END;
$$;

-- 4. Actualizar triggers existentes para usar dispatch_ossum_webhook_event
CREATE OR REPLACE FUNCTION public.notify_ossum_sheet_completed()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_event_id UUID := gen_random_uuid();
  v_occurred_at TIMESTAMPTZ := COALESCE(NEW.fecha_envio, now());
  v_payload JSONB;
BEGIN
  IF (OLD.estado IS DISTINCT FROM 'Enviado')
     AND NEW.estado = 'Enviado'
     AND NEW.external_id IS NOT NULL THEN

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
        'instrumentador_completado', NEW.instrumentador_completado,
        'instrumentador_dni', NEW.instrumentador_dni,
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

CREATE OR REPLACE FUNCTION public.notify_ossum_evidences_added()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_rep RECORD;
  v_ctrl RECORD;
  v_r2_base TEXT;
  v_area TEXT;
  v_category TEXT;
  v_public_url TEXT;
  v_event_id UUID := gen_random_uuid();
  v_occurred_at TIMESTAMPTZ := COALESCE(NEW.created_at, now());
  v_payload JSONB;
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

  v_area := COALESCE(
    NULLIF(BTRIM(NEW.area), ''),
    CASE WHEN NEW.logistica_control_id IS NOT NULL THEN 'logistica' ELSE 'instrumentadores' END
  );

  v_category := CASE
    WHEN LOWER(v_area) = 'logistica' OR NEW.logistica_control_id IS NOT NULL THEN 'consumo_logistica'
    ELSE 'instrumentadores'
  END;

  IF NEW.logistica_control_id IS NOT NULL THEN
    SELECT estado, observaciones, fecha_retiro
    INTO v_ctrl
    FROM public.logistica_controles
    WHERE id = NEW.logistica_control_id;
  END IF;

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

  PERFORM public.dispatch_ossum_webhook_event('surgery.evidences_added', v_event_id, v_payload);

  RETURN NEW;
END;
$$;

-- 5. Procesador de respuestas pg_net y reintentos con exponential backoff
CREATE OR REPLACE FUNCTION public.process_webhook_deliveries_and_retries()
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, net, extensions
AS $$
DECLARE
  v_del RECORD;
  v_resp RECORD;
  v_new_req_id BIGINT;
  v_delivered_cnt INTEGER := 0;
  v_requeued_cnt INTEGER := 0;
  v_retried_cnt INTEGER := 0;
BEGIN
  -- Paso A: Revisar respuestas de pg_net para entregas pendientes/en reintento
  FOR v_del IN
    SELECT id, pg_net_request_id, attempts, max_attempts, created_at
    FROM public.api_webhook_deliveries
    WHERE status IN ('pending', 'retrying')
      AND pg_net_request_id IS NOT NULL
    ORDER BY created_at ASC
    LIMIT 100
  LOOP
    SELECT status_code, error_msg, timed_out
    INTO v_resp
    FROM net._http_response
    WHERE id = v_del.pg_net_request_id;

    IF FOUND THEN
      IF v_resp.status_code BETWEEN 200 AND 299 AND NOT COALESCE(v_resp.timed_out, false) THEN
        UPDATE public.api_webhook_deliveries
        SET status = 'delivered',
            http_code = v_resp.status_code,
            error_message = NULL,
            delivered_at = now()
        WHERE id = v_del.id;
        v_delivered_cnt := v_delivered_cnt + 1;
      ELSE
        IF v_del.attempts >= v_del.max_attempts THEN
          UPDATE public.api_webhook_deliveries
          SET status = 'failed_permanent',
              http_code = v_resp.status_code,
              error_message = COALESCE(v_resp.error_msg, 'HTTP ' || COALESCE(v_resp.status_code::text, 'timeout'))
          WHERE id = v_del.id;
        ELSE
          UPDATE public.api_webhook_deliveries
          SET status = 'retrying',
              http_code = v_resp.status_code,
              error_message = COALESCE(v_resp.error_msg, 'HTTP ' || COALESCE(v_resp.status_code::text, 'timeout')),
              next_retry_at = now() + (POWER(2, LEAST(v_del.attempts, 6)) * INTERVAL '1 minute')
          WHERE id = v_del.id;
          v_requeued_cnt := v_requeued_cnt + 1;
        END IF;
      END IF;
    ELSIF v_del.created_at < now() - INTERVAL '3 minutes' THEN
      -- Si pg_net limpió la respuesta o no respondió en 3 min
      IF v_del.attempts >= v_del.max_attempts THEN
        UPDATE public.api_webhook_deliveries
        SET status = 'failed_permanent',
            error_message = 'No response recorded in pg_net'
        WHERE id = v_del.id;
      ELSE
        UPDATE public.api_webhook_deliveries
        SET status = 'retrying',
            next_retry_at = now() + (POWER(2, LEAST(v_del.attempts, 6)) * INTERVAL '1 minute')
        WHERE id = v_del.id;
        v_requeued_cnt := v_requeued_cnt + 1;
      END IF;
    END IF;
  END LOOP;

  -- Paso B: Re-despachar los reintentos vencidos
  FOR v_del IN
    SELECT id, target_url, payload, signature, attempts
    FROM public.api_webhook_deliveries
    WHERE status = 'retrying'
      AND next_retry_at IS NOT NULL
      AND next_retry_at <= now()
    ORDER BY next_retry_at ASC
    LIMIT 50
  LOOP
    SELECT net.http_post(
      url := v_del.target_url,
      headers := jsonb_build_object(
        'Content-Type', 'application/json',
        'X-GIQ-Signature', v_del.signature
      ),
      body := v_del.payload
    ) INTO v_new_req_id;

    UPDATE public.api_webhook_deliveries
    SET pg_net_request_id = v_new_req_id,
        attempts = v_del.attempts + 1,
        next_retry_at = NULL
    WHERE id = v_del.id;

    v_retried_cnt := v_retried_cnt + 1;
  END LOOP;

  RETURN jsonb_build_object(
    'delivered', v_delivered_cnt,
    'requeued', v_requeued_cnt,
    'retried', v_retried_cnt
  );
END;
$$;

-- 6. Cronjob cada 5 minutos para reintentos de webhooks fallidos
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
    IF EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'retry-failed-webhooks') THEN
      PERFORM cron.unschedule('retry-failed-webhooks');
    END IF;
    PERFORM cron.schedule(
      'retry-failed-webhooks',
      '*/5 * * * *',
      'SELECT public.process_webhook_deliveries_and_retries();'
    );
  END IF;
END $$;

COMMIT;
