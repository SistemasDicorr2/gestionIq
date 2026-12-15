# GESTIÓN IQ — Hoja de Ruta de Implementación Técnica (Roadmap) para Integración API

**Fecha:** 2026-10-10  
**Rol del auditor:** Senior Technical Project Manager + Backend Delivery Lead  
**Objetivo:** Plan de trabajo secuencial, compuertas de calidad (Quality Gates), dependencias y estrategias de rollback para la puesta en marcha de la integración con **OSSUM COR**.  
**Estado:** Documento de planificación y gobernanza técnica.

---

## 1. Visión General y Principio de Evolución Segura

> **Regla de Oro:** "Avanzar sin romper."  
> Ninguna fase de integración debe interferir con la operatoria diaria en vivo de los instrumentadores, coordinadores y depósito de Gestión IQ. Cada hito debe ser verificable, reversible y aislado.

---

## 2. Fases de Implementación

```
┌─────────────────────────────────────────────────────────────────────────────────────────────┐
│ FASE 0: PREPARACIÓN Y BLINDAJE (Semana 1)                                                   │
│ • Clonar Supabase a ambiente Staging                                                        │
│ • Agregar columnas seguras (`external_id`, `updated_at`) sin romper esquemas                │
│ • Crear tablas auxiliares de API Keys y Logs de Auditoría                                   │
└──────────────────────────────────────────────┬──────────────────────────────────────────────┘
                                               │ [Compuerta 1: Staging validado y tests de regresión OK]
                                               ▼
┌─────────────────────────────────────────────────────────────────────────────────────────────┐
│ FASE 1: API READ-ONLY (Semana 2)                                                            │
│ • Edge Function `integrations-v1` con autenticación S2S por API Key                         │
│ • Endpoints de lectura: `GET /surgeries`, `GET /surgeries/{id}`, `GET /logistics/shipments` │
│ • Homologación de consumo desde el entorno de desarrollo de OSSUM COR                       │
└──────────────────────────────────────────────┬──────────────────────────────────────────────┘
                                               │ [Compuerta 2: Cero impacto en producción y consumo auditado]
                                               ▼
┌─────────────────────────────────────────────────────────────────────────────────────────────┐
│ FASE 2: INGESTA DE ESCRITURA CONTROLADA (Semana 3)                                          │
│ • Endpoint `POST /surgeries` con soporte de `Idempotency-Key`                               │
│ • Validación estricta con Zod DTO y RPC atómica de inserción                                │
│ • Pruebas de concurrencia y prevención de cirugías duplicadas                               │
└──────────────────────────────────────────────┬──────────────────────────────────────────────┘
                                               │ [Compuerta 3: 100% pruebas de idempotencia exitosas]
                                               ▼
┌─────────────────────────────────────────────────────────────────────────────────────────────┐
│ FASE 3: WEBHOOKS Y NOTIFICACIONES ASÍNCRONAS (Semana 4)                                     │
│ • Configuración de triggers PostgreSQL con `pg_net` para eventos de Ficha Enviada           │
│ • Despacho seguro con firmas HMAC-SHA256                                                    │
│ • Reintentos automáticos con retroceso exponencial (Backoff)                                │
└──────────────────────────────────────────────┬──────────────────────────────────────────────┘
                                               │ [Compuerta 4: Latencia < 2s en notificación de fichas]
                                               ▼
┌─────────────────────────────────────────────────────────────────────────────────────────────┐
│ FASE 4: SINCRONIZACIÓN AVANZADA Y RECONCILIACIÓN (Opcional / Futuro)                         │
│ • Algoritmo formal de resolución de conflictos ante ediciones concurrentes                  │
│ • Matriz de homologación de estados quirúrgicos bidireccionales                             │
└─────────────────────────────────────────────────────────────────────────────────────────────┘
```

---

## 3. Desglose Detallado por Fase

### Fase 0: Preparación y Blindaje de Base de Datos
- **Entregables:**
  1. Instancia de Supabase Staging creada a partir de backup read-only de producción.
  2. Migración SQL `20261015_api_integration_scaffolding.sql`:
     - Columna `external_id` (TEXT UNIQUE) en `reportes`.
     - Columna `updated_at` (TIMESTAMPTZ) con trigger automático en `reportes`.
     - Tabla `api_integration_keys` (almacena hashes SHA-256 de API Keys y scopes).
     - Tabla `api_request_logs` (trazabilidad de llamadas HTTP externas).
- **Criterio de Aceptación:** El frontend de Gestión IQ en Staging y Producción sigue funcionando al 100% sin anomalías.

### Fase 1: API de Solo Lectura (Read-Only)
- **Entregables:**
  1. Scaffolding de Edge Function en `supabase/functions/integrations-v1/index.ts`.
  2. Middleware de autenticación Bearer API Key con verificación de hash y scopes.
  3. Implementación de:
     - `GET /surgeries`: Lectura paginada con filtros reutilizando `search_reportes_avanzado`.
     - `GET /surgeries/{id}`: Detalle completo de expediente con evidencias asociadas.
     - `GET /logistics/shipments`: Consulta de guías y remitos generados.
- **Criterio de Aceptación:** OSSUM COR puede listar y visualizar cirugías de prueba en Staging sin errores 500 y con tiempos de respuesta menores a 400 ms.

### Fase 2: Escritura Controlada (Ingesta de Cirugías)
- **Entregables:**
  1. Endpoint `POST /surgeries` en `integrations-v1`.
  2. Validador Zod `CreateSurgeryDTO`.
  3. Middleware de idempotencia que intercepta la cabecera `Idempotency-Key` y previene inserciones dobles.
  4. Generación automática del token de ficha digital UUID y del enlace corto.
- **Criterio de Aceptación:** Enviar dos peticiones consecutivas idénticas con la misma `Idempotency-Key` retorna el mismo resultado (201 en la primera, 200 en la segunda) sin generar registros duplicados en `reportes`.

### Fase 3: Webhooks Asíncronos
- **Entregables:**
  1. Tabla `api_webhook_subscriptions` (URL de destino, secret HMAC, eventos suscritos).
  2. Trigger PL/pgSQL en `reportes` que dispara `net.http_post` al pasar a `'Enviado'`.
  3. Payload estructurado con firma `X-GIQ-Signature: sha256=...`.
- **Criterio de Aceptación:** Al completar una Ficha Digital en Gestión IQ, el endpoint receptor en OSSUM COR recibe el evento en menos de 3 segundos con firma verificada.

---

## 4. Estrategia de Rollback y Desactivación de Emergencia

Cada fase cuenta con un mecanismo de apagado instantáneo (Kill-Switch):
1. **Desactivación de API Keys:** En caso de tráfico anómalo o sospecha de brecha de seguridad, cambiar `is_active = false` en `api_integration_keys` corta inmediatamente el acceso en menos de 100 ms.
2. **Desactivación de Edge Function:** La Edge Function puede desactivarse en `supabase/config.toml` o desde el dashboard de Supabase sin tocar la base de datos ni el frontend.
3. **Desactivación de Webhooks:** Deshabilitar el trigger de notificación mediante `ALTER TABLE reportes DISABLE TRIGGER trg_webhook_ficha_enviada;` detiene todo tráfico saliente de inmediato.
