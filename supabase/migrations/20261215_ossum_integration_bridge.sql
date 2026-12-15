-- Migration: 20261215_ossum_integration_bridge.sql
-- Puente de integración OSSUM COR <-> Gestión IQ
-- 1. Columnas external_id y updated_at en public.reportes
-- 2. Columna ossum_movement_id en public.logistica_informe_movimientos
-- 3. Tablas api_integration_keys, integration_idempotency_keys y api_webhook_subscriptions
-- 4. Trigger pg_net + HMAC-SHA256 para webhook saliente surgery.sheet_completed

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgcrypto;
CREATE EXTENSION IF NOT EXISTS pg_net;

-- 1. Columnas en public.reportes
ALTER TABLE public.reportes
  ADD COLUMN IF NOT EXISTS external_id TEXT,
  ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ NOT NULL DEFAULT now();

CREATE UNIQUE INDEX IF NOT EXISTS idx_reportes_external_id_unique
  ON public.reportes (external_id)
  WHERE external_id IS NOT NULL;

CREATE OR REPLACE FUNCTION public.set_reportes_updated_at()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  NEW.updated_at = now();
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_reportes_updated_at ON public.reportes;
CREATE TRIGGER trg_reportes_updated_at
  BEFORE UPDATE ON public.reportes
  FOR EACH ROW
  EXECUTE FUNCTION public.set_reportes_updated_at();

-- 2. Columna de idempotencia en public.logistica_informe_movimientos
ALTER TABLE public.logistica_informe_movimientos
  ADD COLUMN IF NOT EXISTS ossum_movement_id TEXT;

CREATE UNIQUE INDEX IF NOT EXISTS idx_logistica_mov_ossum_id_unique
  ON public.logistica_informe_movimientos (ossum_movement_id)
  WHERE ossum_movement_id IS NOT NULL;

-- 3. Tabla de API Keys S2S (solo hash SHA-256)
CREATE TABLE IF NOT EXISTS public.api_integration_keys (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  client_name TEXT NOT NULL,
  key_hash TEXT NOT NULL UNIQUE,
  scopes TEXT[] NOT NULL DEFAULT ARRAY['surgeries:read', 'surgeries:write', 'logistics:read', 'logistics:write'],
  active BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  last_used_at TIMESTAMPTZ
);

ALTER TABLE public.api_integration_keys ENABLE ROW LEVEL SECURITY;

-- 4. Store de Idempotency-Key para POST
CREATE TABLE IF NOT EXISTS public.integration_idempotency_keys (
  idempotency_key TEXT NOT NULL,
  endpoint TEXT NOT NULL,
  response_status INTEGER NOT NULL,
  response_body JSONB NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (idempotency_key, endpoint)
);

ALTER TABLE public.integration_idempotency_keys ENABLE ROW LEVEL SECURITY;

-- 5. Suscripciones de Webhooks salientes
CREATE TABLE IF NOT EXISTS public.api_webhook_subscriptions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  client_name TEXT NOT NULL UNIQUE,
  target_url TEXT NOT NULL,
  webhook_secret TEXT NOT NULL,
  events TEXT[] NOT NULL DEFAULT ARRAY['surgery.sheet_completed'],
  active BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

ALTER TABLE public.api_webhook_subscriptions ENABLE ROW LEVEL SECURITY;

-- 6. Trigger saliente surgery.sheet_completed vía pg_net + HMAC-SHA256
CREATE OR REPLACE FUNCTION public.notify_ossum_sheet_completed()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_sub RECORD;
  v_event_id UUID := gen_random_uuid();
  v_occurred_at TIMESTAMPTZ := COALESCE(NEW.fecha_envio, now());
  v_payload JSONB;
  v_payload_text TEXT;
  v_signature TEXT;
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

    v_payload_text := v_payload::text;

    FOR v_sub IN
      SELECT id, target_url, webhook_secret
      FROM public.api_webhook_subscriptions
      WHERE active = true
        AND 'surgery.sheet_completed' = ANY(events)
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
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_reportes_webhook_sheet_completed ON public.reportes;
CREATE TRIGGER trg_reportes_webhook_sheet_completed
  AFTER UPDATE ON public.reportes
  FOR EACH ROW
  EXECUTE FUNCTION public.notify_ossum_sheet_completed();

COMMIT;
