# GESTIÓN IQ — Informe Técnico Completo y Especificación de Integración para OSSUM COR

**Fecha:** 2026-12-14  
**Audiencia:** Agente de desarrollo de **OSSUM COR** y Equipo Técnico Districorr  
**Objetivo:** Documentar en detalle el funcionamiento interno de **Gestión IQ** (Web Vue 3, Supabase PostgreSQL, RPCs, Triggers, Edge Functions, Storage y flujos operativos) y entregar la especificación técnica completa para que el agente de **OSSUM COR**:
1. Unifique el listado oficial de cirugías entre OSSUM COR y Gestión IQ bajo una **Fecha de Corte** (cero duplicados, cero pérdida del historial previo).
2. Reciba automáticamente en OSSUM las fichas completadas por los instrumentadores en Gestión IQ.
3. Transfiera el apartado de **Informes Diarios de Logística (Retiro / Entrega)** a OSSUM COR alimentado directamente desde el listado oficial de pacientes/cirugías de OSSUM.

> [!IMPORTANT]
> **Política de Seguridad:** Este documento no contiene claves, tokens ni valores de `.env`. Toda comunicación entre OSSUM COR y Gestión IQ debe ejecutarse por **HTTPS** contra Supabase Edge Functions usando autenticación Servidor-a-Servidor (`X-API-Key` con hash SHA-256) e `Idempotency-Key`. OSSUM COR nunca debe conectarse directamente al puerto PostgreSQL (5432) ni recibir la clave `service_role` de Gestión IQ.

---

## 1. Arquitectura General de Gestión IQ

**Confirmado por código y documentación:**
- **Frontend:** Vue 3 (Composition API `<script setup>`) + Vite + Vue Router + Tailwind CSS + `@supabase/supabase-js` + `jsPDF` / `jspdf-autotable` / `html2canvas` / `signature_pad`.
  - **Hosting:** Vercel (`https://gestion-iq-districorr.vercel.app`).
- **Backend (*Server-Centric*):** Supabase (`https://ugznvonyvtjfqskhubbi.supabase.co`).
  - La lógica crítica transaccional vive en **PostgreSQL RPCs** (`SECURITY DEFINER`), **Triggers**, **Vistas** y **RLS/Policies**.
  - **Edge Functions** en Deno/TypeScript (`supabase/functions/`) para operaciones externas (emails, IA, R2, Web Push, integraciones).
  - **Cronjobs (`pg_cron` + `pg_net`):** Ejecutan Edge Functions semanales en horario ART (UTC-3).
- **Almacenamiento desacoplado:**
  - **Supabase Storage (`firmas`):** Guarda firmas manuscritas en formato `.webp` (`firma-<reporte_id>-<timestamp>.webp`).
  - **Cloudflare R2 (vía Edge Function `b2-presigned-url`):** Guarda evidencias fotográficas de cirugía, controles de logística y comprobantes bancarios de pagos.

---

## 2. Mapa Completo de Rutas Web (`src/router/index.js`)

### 2.1. Rutas Públicas (Acceso sin sesión de Supabase Auth)
| Ruta | Componente | Comportamiento exacto |
|---|---|---|
| `/f/:short_code` | `FichaView.vue` | Busca `reporte_id` en `short_links` por `short_code`, carga la fila de `reportes` y muestra identificación/formulario o pantalla de ya enviado. |
| `/ficha/:token` | `FichaView.vue` | Igual que `/f/:short_code`, pero busca directamente en `reportes` por `token` (UUID). |
| `/resumen/:token` | `ActivitySummaryView.vue` | Portal del instrumentador. Valida `token` + `DNI` contra la RPC `autenticar_y_obtener_resumen(p_token, p_dni)`. Registra accesos en `ficha_access_logs`. |
| `/resumen-operativo/lote/:token` | `ResumenOperativoLoteView.vue` | Vista pública imprimible de lotes semanales de fichas para liquidación (`obtener_lote_por_token`). |
| `/logistica/informes/publico/:id` | `LogisticaDetalleInformeView.vue` | Lectura pública de un informe diario enviado vía link de correo (`obtener_informe_logistica_publico`). |
| `/reclamo` | `ReclamoView.vue` | Carga pública de reclamos/sugerencias. |

### 2.2. Rutas Privadas — Administración (`app_metadata.role === 'admin'`)
- `/admin` (`AdminView.vue`): Listado maestro de cirugías (`search_reportes_avanzado`), alta manual (`NewSurgeryModal.vue`), generación de short links (`GenerateLinkModal.vue`), drawer de detalle (`ReportDrawer.vue`) y PDF.
- `/admin/resumen-operativo` (`ResumenOperativoView.vue`): Panel semanal de cierre, anomalías (*Cajas Devueltas sin Ficha*), lotes semanales y configuración de correos (`ConfigurarDestinatariosModal.vue`).
- `/admin/pagos`, `/admin/conciliacion`, `/admin/historial-pagos`: Estación de pagos rápidos, conciliación bancaria con IA (`procesar-comprobante-ia`) y órdenes de pago (`registrar_orden_de_pago`).
- `/admin/instrumentadores`: Padrón (`instrumentadores`), estadísticas, tokens permanentes (`generar_activity_token`) y rankings IVO.
- `/admin/logistica-control`, `/admin/control-consumo`: Control físico de devolución de cajas en depósito (`logistica_controles`).

### 2.3. Rutas Privadas — Logística (`app_metadata.role IN ('logistica', 'admin')`)
- `/logistica/informes` (`LogisticaInformesView.vue`): Borradores activos, informes enviados y reaperturas.
- `/logistica/informes/nuevo` (`LogisticaNuevoInformeView.vue`): Carga de movimientos diarios (Entrega, Retiro, Traslado, Incidencia, etc.), autoguardado con control de versiones (`guardar_borrador_informe_logistica`) y cierre (`enviar_informe_logistica`).
- `/logistica/informes/:id` (`LogisticaDetalleInformeView.vue`): Vista detalle, exportación PDF vectorial (`logisticaPdfGenerator.js`) y distribución por email.
- `/logistica/informes/historial` (`LogisticaHistorialView.vue`): Historial por rango de fechas.
- `/logistica/guia-envio` (`GuiaEnvioLogisticaView.vue`): Guías de transporte (`logistica_guias_envio`).

---

## 3. Modelo de Datos Exacto en Supabase

### 3.1. Tabla Central: `public.reportes` (38 columnas — Verificado en vivo en Supabase)
**Confirmado por Supabase (consulta `information_schema` en producción):**
- **PK:** `id` (`bigint NOT NULL`)
- **Únicos:** `id_cirugia` (`text NOT NULL DEFAULT ('CX-' || nextval('reportes_id_cirugia_seq')::text)`), `token` (`uuid`)
- **Foreign Keys:**
  - `instrumentador_dni -> public.instrumentadores(dni)`
  - `pago_id -> public.pagos(id)`
- **Constraints y Regla Crítica de `INSERT`:**
  - `estado` tiene default SQL `'pendientes'::text`, pero la aplicación y el check esperan `'Pendiente'`, `'Enviado'` o `'Expirado'`. **Todo `INSERT` desde API/RPC debe enviar explícitamente `estado = 'Pendiente'`.**
  - `estado_pago` (`text DEFAULT 'Pendiente'`): `'Pendiente'`, `'Pagado'`
  - `rating_*` (`smallint`): entre `1` y `5`
- **Columnas completas (38):**
  - **Identificación y programación:** `id` (`bigint`), `id_cirugia` (`text`), `token` (`uuid`), `created_at` (`timestamptz DEFAULT now()`), `fecha_cirugia` (`date`), `cliente` (`text` — obra social/prepaga), `paciente` (`text NOT NULL`), `medico` (`text NOT NULL`), `lugar_cirugia` (`text` — sanatorio/clínica), `tipo_cirugia` (`text`), `material` (`text`), `representante_ventas` (`text`), `email_cliente` (`text`), `mensaje_inicio` (`text`).
  - **Asignación previa (opcional):** `instrumentador` (`text`), `instrumentador_dni` (`text`).
  - **Completado por instrumentador (`FichaForm.vue`):** `estado` (`text`), `fecha_envio` (`timestamptz`), `instrumentador_completado` (`text`), `set_completo` (`boolean`), `informe_faltante` (`boolean`, solo aplica cuando `set_completo = false`), `rating_puntualidad` (`smallint`), `rating_condiciones` (`smallint`), `rating_asesoramiento` (`smallint`), `rating_evaluacion_general` (`smallint`), `puntaje_iq` (`numeric`), `consumo_realizado` (`text`), `observaciones` (`text`), `info_adicional` (`text`), `tipo_logistica` (`text`: `'con_logistica' | 'sin_logistica'`), `transporte_utilizado` (`text`), `duracion_cirugia` (`text`), `acepta_terminos` (`boolean DEFAULT false`), `url_firma` (`text`).
  - **Liquidación económica (protegida, NO modificar desde OSSUM):** `estado_pago` (`text`), `pago_id` (`bigint`), `monto_a_pagar` (`numeric DEFAULT 0`), `clasificacion_cirugia` (`text`).

> [!WARNING]
> **Dato crítico de modelado:** En Gestión IQ **NO existe tabla `pacientes`, ni FK obligatoria a `medicos` o `instituciones`**. En `reportes`, `paciente`, `medico`, `lugar_cirugia` y `cliente` son texto plano desnormalizado (`medico` es `NOT NULL`). Al sincronizar desde OSSUM COR, OSSUM debe enviar esos strings formateados (ej. `paciente: "APELLIDO, NOMBRE"`).

- **Triggers confirmados en vivo sobre `public.reportes`:**
  - `on_ficha_enviada_create_notification` (`AFTER UPDATE`): al actualizar `estado` a `'Enviado'`, crea notificación interna.
  - `trigger_calculate_puntaje_iq_on_update` (`BEFORE UPDATE`): antes de actualizar a `'Enviado'`, calcula `puntaje_iq`.
  - `trigger_set_fecha_envio` (`BEFORE UPDATE`): setea automáticamente `fecha_envio`.

- **Cronjobs activos confirmados en vivo (`cron.job`, horario UTC):**
  - `send-reporte-pagos-semanal`: `43 11 * * 4` (Jueves 08:43 ART)
  - `alerta-cajas-devueltas-sin-ficha`: `0 11 * * 1,4` (Lunes y Jueves 08:00 ART)
  - `send-resumen-operativo-semanal`: `30 10 * * 5` (Viernes 07:30 ART)

### 3.2. Instrumentadores, Links y Evidencias
- `public.instrumentadores`:
  - PK: `dni` (`TEXT`, solo dígitos).
  - Columnas: `nombre_completo`, `email`, `telefono`, `lugar_trabajo`, `cuil`, `banco`, `cbu`, `alias_bancario`, `activity_token` (`TEXT UNIQUE`), `alias`, `puntos_manuales`, `created_at`.
- `public.short_links`:
  - `short_code` (`TEXT`), `reporte_id` (`BIGINT REFERENCES reportes(id)`), `created_at`.
  - Se genera llamando a `supabase.rpc('create_short_link', { p_reporte_id })`.
- `public.reporte_evidencias`:
  - Metadata de imágenes/archivos en Cloudflare R2 (`reporte_id`, `object_key`, `file_name`, `content_type`, `size_bytes`).
- `public.ficha_access_logs` y `public.ficha_access_events`:
  - Auditoría de apertura de fichas y portal (`/resumen/:token`) por `dni`, `token`, `accessed_at`, `user_agent`.

### 3.3. Módulo de Informes Diarios de Logística (Lo que se traslada a OSSUM COR)
**Confirmado por migraciones `20260805_logistica_informes_diarios.sql`, `20260910_logistica_entrega_a_retiro.sql` y `20260925_logistica_reapertura_y_concurrencia.sql`:**

1. **`public.logistica_informes_diarios`:**
   - `id` (`UUID PK`), `fecha` (`DATE`), `responsable_user_id` (`UUID`), `responsable_nombre` (`TEXT`), `zona` (`TEXT`, default `'Formosa'`), `observacion_general` (`TEXT`), `estado` (`'borrador' | 'enviado' | 'corregido'`), `version` (`INTEGER`), `enviado_at`, `corregido_at`, `corregido_por`.
   - Constraint: `UNIQUE (fecha, responsable_user_id)`.
2. **`public.logistica_informe_movimientos`:**
   - `id` (`UUID PK`), `informe_id` (`UUID REFERENCES logistica_informes_diarios(id) ON DELETE CASCADE`), `reporte_id` (`BIGINT REFERENCES reportes(id) ON DELETE SET NULL`).
   - Snapshots: `id_cirugia_snapshot`, `cliente_snapshot`, `paciente_snapshot`, `medico_snapshot`, `institucion_snapshot`, `fecha_cirugia_snapshot`.
   - Movimiento: `tipo_movimiento` (`'Entrega de cajas' | 'Retiro de cajas' | 'Devolución de implantes' | 'Entrega o retiro de documentación' | 'Traslado interno' | 'Otra gestión' | 'Incidencia'`).
   - Cantidades y detalle: `destino`, `cantidad_cajas` (`INT >= 0`), `cantidad_bultos` (`INT >= 0`), `resultado`, `observaciones`, `orden`.
   - Pendientes de caja/material: `tiene_pendiente` (`BOOLEAN`), `cantidad_pendiente` (`INT`), `detalle_pendiente` (`TEXT` — obligatorio si `tiene_pendiente = true`), `motivo_pendiente` (`TEXT`).
   - Trazabilidad Entrega $\rightarrow$ Retiro: `movimiento_origen_id` (`UUID REFERENCES logistica_informe_movimientos(id) ON DELETE RESTRICT`), `trazabilidad_activa` (`BOOLEAN`).
3. **`public.logistica_controles`:**
   - Control físico de devolución en depósito (`cirugia_id -> reportes(id)`, `estado`: `'ok' | 'problemas' | 'revision'`, `observaciones`, `fecha_retiro`).
4. **Dependencia cruzada importante en Gestión IQ:**
   - `ResumenOperativoView.vue` marca una cirugía como anomalía (**"📦 Cajas Devueltas s/ Ficha"**) cuando `estado = 'Pendiente'` **y** (`tiene_control` en `logistica_controles` **o** existen movimientos `'Entrega de cajas'` + `'Retiro de cajas'`/`'Traslado a Central'` en `logistica_informe_movimientos`).
   - `ReportDrawer.vue` muestra esos movimientos en la línea de tiempo de cada cirugía.

### 3.4. Pagos (Solo lectura / Prohibido tocar desde OSSUM)
- `public.ordenes_de_pago` y `public.pagos`: Liquidaciones emitidas por tesorería. **OSSUM COR no debe escribir en estas tablas ni modificar `reportes.pago_id` o `reportes.estado_pago`.**

---

## 4. Flujos Operativos Actuales en Gestión IQ

### 4.1. Ciclo de la Ficha Digital (`/f/:short_code`)
1. Se crea la cirugía en `reportes` (`estado = 'Pendiente'`) y se genera su link corto en `short_links` (`create_short_link`).
2. El instrumentador abre `/f/:short_code`:
   - `FichaView.vue` consulta `short_links` $\rightarrow$ `reportes`.
   - Si `estado === 'Enviado'`, muestra pantalla de confirmación y link al portal (`/resumen/:token`).
   - Si `estado === 'Pendiente'`, muestra `IdentificationWizard.vue` (el instrumentador ingresa su DNI y se valida contra `instrumentadores`).
3. Completa `FichaForm.vue` en 3 pasos:
   - **Paso 1 (Cuestionario):** `set_completo` (`true`/`false`), `informe_faltante` (obligatorio `true`/`false` si `set_completo === false`), 4 calificaciones `1..5`.
   - **Paso 2 (Consumo y Logística):** `consumo_realizado` (requerido), `observaciones`, `tipo_logistica` (`'con_logistica' | 'sin_logistica'`, requerido), `transporte_utilizado`, `duracion_cirugia`, `representante_ventas`.
   - **Paso 3 (Firma):** Firma manuscrita en canvas $\rightarrow$ subida a bucket `firmas` (`url_firma`), `acepta_terminos = true`.
4. Al enviar: `reportes` pasa a `estado = 'Enviado'`, `fecha_envio = NOW()`, se genera/obtiene `activity_token` (`create_instrumentador_token`) y en `SubmissionSuccess.vue` puede subir fotos de remito/parte a R2 (`reporte_evidencias`).

### 4.2. Ciclo del Portal del Instrumentador (`/resumen/:token`)
1. El instrumentador ingresa con su `activity_token` permanente y su `DNI`.
2. `ActivitySummaryView.vue` invoca `autenticar_y_obtener_resumen(p_token, p_dni)`.
3. Muestra su historial de cirugías enviadas (`estado = 'Enviado'`), estado de pago (`Pendiente` / `Pagado`), comprobantes descargables de R2 y hoja de vida profesional.
4. Registra su acceso en `ficha_access_logs` y consulta esa tabla para no volver a pedirle el correo en ingresos posteriores.

---

## 5. Estrategia de Convivencia y Fecha de Corte (Cero Duplicados)

Para que las cirugías históricas de Gestión IQ y las nuevas de OSSUM COR convivan sin solaparse ni duplicarse al instrumentador:

1. **Fecha de Corte (`FECHA_CORTE`, ej. `2026-12-15T00:00:00-03:00`):**
   - **Anteriores a `FECHA_CORTE`:** Quedan intactas en Gestión IQ (`external_id IS NULL`). **OSSUM COR NO debe enviarlas** a Gestión IQ. Se completan y pagan en Gestión IQ normalmente.
   - **Desde `FECHA_CORTE` en adelante:** Nacen **exclusivamente en OSSUM COR** y se sincronizan a Gestión IQ con `external_id` único.
   - En Gestión IQ se restringirá/ocultará el alta manual (`NewSurgeryModal.vue`) tras la fecha de corte para impedir doble carga humana.
2. **Identificador único `external_id` en `public.reportes`:**
   - Se agregará `external_id TEXT UNIQUE` + `updated_at TIMESTAMPTZ` en `public.reportes`.
   - Toda creación/actualización desde OSSUM hace **UPSERT por `external_id`** + cabecera `Idempotency-Key`.
   - Si en OSSUM primero cargan la cirugía sin instrumentador y luego logística o coordinación asigna el instrumentador al marcar la entrega, OSSUM re-envía el `external_id` con los nuevos datos y Gestión IQ **actualiza la misma fila** sin duplicar la cirugía.
3. **Transición de casos en curso (cargados antes del corte):**
   - Si excepcionalmente existiera una cirugía cargada manualmente en Gestión IQ antes del corte que también figura en OSSUM, se vincula manualmente su `external_id` en Gestión IQ antes de sincronizarla, o se deja finalizar en Gestión IQ sin enviarla desde OSSUM.

---

## 6. Especificación Exacta de la API Puente y Webhooks

Base URL propuesta en Gestión IQ:
`https://ugznvonyvtjfqskhubbi.supabase.co/functions/v1/integrations-v1`

Cabeceras obligatorias en todas las llamadas desde OSSUM COR:
- `X-API-Key: <GIQ_INTEGRATION_API_KEY>` (validada en Gestión IQ contra tabla `api_integration_keys` por hash SHA-256 + scopes).
- `Content-Type: application/json`
- `Idempotency-Key: <uuid-v4>` (obligatoria en `POST` / `PUT`).

### 6.1. Endpoint 1: `POST /surgeries` (OSSUM $\rightarrow$ Gestión IQ)
Crea o actualiza una cirugía en `public.reportes` (upsert por `external_id`) y genera automáticamente su `short_code` en `short_links` si aún no tiene uno.

**Request JSON:**
```json
{
  "external_id": "ossum_cx_88291",
  "paciente": "GOMEZ, JUAN CARLOS",
  "medico": "DR. PACHECO NICOLAS",
  "fecha_cirugia": "2026-12-15",
  "lugar_cirugia": "SANATORIO LELONG - FORMOSA",
  "cliente": "OSDE",
  "tipo_cirugia": "OSTEOSINTESIS 3.5 TITANIO",
  "material": "CAJA OS-35 + PLACA BLOQUEADA",
  "instrumentador": "Marta Brugger",
  "instrumentador_dni": "28584730",
  "representante_ventas": "Leticia Torres",
  "observaciones": "Observación operativa opcional"
}
```
- **Reglas de negocio en Gestión IQ al recibir `POST /surgeries`:**
  - Si `external_id` no existe: inserta en `reportes` con `estado = 'Pendiente'`, `estado_pago = 'Pendiente'`, `token = gen_random_uuid()`, llama a `create_short_link(id)`.
  - Si `external_id` ya existe y `reportes.estado = 'Pendiente'`: actualiza los campos operativos (`paciente`, `medico`, `fecha_cirugia`, `lugar_cirugia`, `cliente`, `tipo_cirugia`, `material`, `instrumentador`, `instrumentador_dni`, `representante_ventas`).
  - Si `external_id` ya existe y `reportes.estado = 'Enviado'`: **no sobrescribe** los datos cargados por el instrumentador (`consumo_realizado`, `url_firma`, `rating_*`, `estado`); responde `200 OK` con el estado actual.

**Response JSON (`201 Created` o `200 OK`):**
```json
{
  "success": true,
  "action": "created",
  "data": {
    "reporte_id": 2450,
    "id_cirugia": "CX-3450",
    "external_id": "ossum_cx_88291",
    "estado": "Pendiente",
    "token": "a1b2c3d4-e5f6-7890-abcd-ef1234567890",
    "short_code": "xY9kLm",
    "short_url": "https://gestion-iq-districorr.vercel.app/f/xY9kLm"
  }
}
```

### 6.2. Endpoint 2: `GET /surgeries` y `GET /surgeries/:id` (OSSUM $\rightarrow$ Gestión IQ)
Respaldo de consulta paginada o puntual (donde `:id` acepta `reporte_id`, `id_cirugia` o `ext:<external_id>`). Útil para reconciliación o si un webhook falló. Devuelve estado, ficha completada, evidencias en R2 (URLs firmadas) y link de firma.

### 6.3. Endpoint 3: `POST /logistics/events` (OSSUM $\rightarrow$ Gestión IQ, recomendado)
Cuando logística marca **Entrega** o **Retiro** en OSSUM COR sobre una cirugía vinculada (`external_id` / `reporte_id`), OSSUM puede notificar el movimiento para que Gestión IQ siga mostrando la trazabilidad en el Drawer y detectando *"Cajas Devueltas sin Ficha"*:
```json
{
  "external_id": "ossum_cx_88291",
  "ossum_movement_id": "mov_99123",
  "tipo_movimiento": "Entrega de cajas",
  "cantidad_cajas": 2,
  "cantidad_bultos": 1,
  "destino": "SANATORIO LELONG - FORMOSA",
  "responsable_nombre": "log.formosa",
  "observaciones": "Entregado en portería",
  "occurred_at": "2026-12-15T11:20:00Z"
}
```

### 6.4. Endpoint 4: `GET /logistics/shipments?pending_retiro=true` (OSSUM $\rightarrow$ Gestión IQ, transición)
Permite a OSSUM consultar entregas realizadas en Gestión IQ **antes de la fecha de corte** que todavía no tienen retiro registrado, para que logística no pierda visibilidad durante las primeras 2–4 semanas de migración.

### 6.5. Webhook Saliente: `surgery.sheet_completed` (Gestión IQ $\rightarrow$ OSSUM COR)
Disparado por trigger `pg_net` en Gestión IQ cuando `reportes.estado` cambia de `'Pendiente'` a `'Enviado'`.
- **Destino:** Endpoint HTTPS en OSSUM COR (ej. `POST /api/webhooks/giq-ficha-completada`).
- **Cabecera de seguridad:** `X-GIQ-Signature: sha256=<hmac_sha256(body, GIQ_WEBHOOK_SECRET)>`.
- **Payload JSON exacto:**
```json
{
  "event": "surgery.sheet_completed",
  "event_id": "uuid-unico-evento",
  "occurred_at": "2026-12-15T18:42:10Z",
  "data": {
    "reporte_id": 2450,
    "id_cirugia": "CX-3450",
    "external_id": "ossum_cx_88291",
    "estado": "Enviado",
    "fecha_envio": "2026-12-15T18:42:10Z",
    "instrumentador_completado": "Marta Brugger",
    "instrumentador_dni": "28584730",
    "set_completo": false,
    "informe_faltante": false,
    "consumo_realizado": "1 x Placa bloqueada 3.5\n4 x Tornillos corticales 3.5",
    "observaciones": "Faltó mecha 2.5",
    "tipo_logistica": "con_logistica",
    "transporte_utilizado": "Moto",
    "duracion_cirugia": "2 horas",
    "representante_ventas": "Leticia Torres",
    "url_firma": "https://ugznvonyvtjfqskhubbi.supabase.co/storage/v1/object/public/firmas/firma-2450-1795784112392.webp"
  }
}
```

---

## 7. Guía Detallada de Implementación para el Agente de OSSUM COR

### 7.1. Cambios de Base de Datos / Schema en OSSUM COR
1. En la tabla/modelo de **Cirugías** de OSSUM, agregar campos de integración con Gestión IQ:
   - `giq_reporte_id` (Int/BigInt, nullable, indexado)
   - `giq_id_cirugia` (String, nullable)
   - `giq_short_url` (String, nullable)
   - `giq_estado` (Enum/String: `'Pendiente' | 'Enviado' | 'Expirado'`, nullable)
   - `giq_synced_at` (DateTime, nullable)
   - `giq_ficha_enviada_at` (DateTime, nullable)
   - `giq_consumo_realizado` (Text, nullable)
   - `giq_set_completo` (Boolean, nullable)
   - `giq_informe_faltante` (Boolean, nullable)
   - `giq_observaciones` (Text, nullable)
   - `giq_instrumentador_completado` (String, nullable)
   - `giq_instrumentador_dni` (String, nullable)
   - `giq_url_firma` (String, nullable)
2. Para el **apartado de Informes Diarios de Logística en OSSUM COR**, modelar:
   - **Cabecera de Informe Diario** (`fecha`, `responsable_user_id`, `responsable_nombre`, `zona`, `observacion_general`, `estado`: `'borrador' | 'enviado' | 'corregido'`, `enviado_at`).
   - **Movimientos de Logística** vinculados directamente a la **Cirugía de OSSUM** (`cirugia_id`, `tipo_movimiento`: `'Entrega de cajas' | 'Retiro de cajas' | 'Devolución de implantes' | 'Documentación' | 'Traslado interno' | 'Otra gestión' | 'Incidencia'`, `cantidad_cajas`, `cantidad_bultos`, `destino`, `transporte`, `observaciones`, `tiene_pendiente`, `cantidad_pendiente`, `detalle_pendiente`, `motivo_pendiente`, `movimiento_origen_id` para vincular Retiro $\rightarrow$ Entrega).

### 7.2. Servicios y Endpoints a Construir en OSSUM COR
1. **`syncSurgeryToGestionIQ(surgeryId)`:**
   - Se dispara al crear una cirugía nueva en OSSUM (`created_at >= FECHA_CORTE`), al editar sus datos principales mientras `giq_estado !== 'Enviado'`, o al asignar/cambiar el instrumentador en coordinación o logística.
   - Usa cola/reintento seguro (no bloquear la UI de OSSUM si Gestión IQ demora; guardar error de sync para reintento).
2. **`POST /api/webhooks/giq-ficha-completada`:**
   - Valida `X-GIQ-Signature` con HMAC-SHA256 usando `GIQ_WEBHOOK_SECRET`.
   - Busca la cirugía por `external_id` (o `giq_reporte_id`) y persiste consumo, faltantes, instrumentador, fecha de envío y URL de firma.
   - Si el evento ya estaba aplicado (`giq_estado === 'Enviado'`), retorna `200 OK` sin error (idempotencia).
3. **Flujo UI de Retiro / Entrega $\rightarrow$ Informe Diario en OSSUM COR:**
   - En la vista actual de **Retiro / Entrega** sobre el listado de cirugías de OSSUM:
     - Al marcar **Entrega** o **Retiro** (cajas, bultos, chofer, pendientes, observaciones) sobre un paciente, el movimiento se guarda automáticamente en el **borrador de Informe Diario del día** para ese responsable/zona (sin tener que volver a buscar ni tipear al paciente).
     - Si en ese momento el usuario completa o cambia el instrumentador asignado, OSSUM dispara `syncSurgeryToGestionIQ` para que Gestión IQ tenga ese dato al instante.
   - En la nueva vista **Informes Diarios de Logística** dentro de OSSUM COR:
     - Muestra los movimientos ya agrupados del día, permite reordenar/editar/agregar una gestión manual si no tiene cirugía, cerrar/enviar el informe (`enviado`), reabrirlo si hace falta corregir, generar PDF imprimible y enviarlo por correo.
     - Durante los primeros 30 días post-corte, incluir en el buscador de "Pendientes de Retiro" una consulta opcional a `GET /integrations-v1/logistics/shipments?pending_retiro=true` de Gestión IQ para las cajas entregadas antes de la fecha de corte.

### 7.3. Variables de Entorno Necesarias en OSSUM COR (a configurar tras crear la API Key en Gestión IQ)
```env
GIQ_INTEGRATION_BASE_URL="https://ugznvonyvtjfqskhubbi.supabase.co/functions/v1/integrations-v1"
GIQ_INTEGRATION_API_KEY="<se_provee_al_crear_api_key_en_giq>"
GIQ_WEBHOOK_SECRET="<secreto_compartido_hmac_sha256>"
GIQ_CUTOVER_DATE="2026-12-15T00:00:00-03:00"
```

---

## 8. Resumen de Responsabilidades por Sistema

| Responsabilidad | Sistema Dueño | Sincronización |
|---|---|---|
| Alta y listado maestro de cirugías (desde Fecha de Corte) | **OSSUM COR** | OSSUM $\rightarrow$ Gestión IQ (`POST /surgeries`) |
| Cirugías históricas (antes de Fecha de Corte) | **Gestión IQ** | Intactas en IQ (solo lectura desde OSSUM si se requiere) |
| Asignación inicial de instrumentador | **OSSUM COR** | OSSUM $\rightarrow$ Gestión IQ (`POST /surgeries`) |
| Ficha digital pública (`/f/:code`), firma `.webp` y evidencias R2 | **Gestión IQ** | Gestión IQ $\rightarrow$ OSSUM (Webhook `surgery.sheet_completed`) |
| Portal del instrumentador (`/resumen/:token`) y Pagos | **Gestión IQ** | Exclusivo de Gestión IQ (intocable desde OSSUM) |
| Retiro / Entrega e Informes Diarios de Logística (desde Fecha de Corte) | **OSSUM COR** | Opcional: OSSUM $\rightarrow$ IQ (`POST /logistics/events`) para alerta *Cajas s/ Ficha* |
