# GESTIÓN IQ — Auditoría de Arquitectura de Software para Integración API con OSSUM COR

**Fecha:** 2026-10-10  
**Rol del auditor:** Senior Backend Architect + API Integration Engineer + Database Auditor  
**Objetivo:** Reconocimiento exhaustivo y diagnóstico arquitectónico del repositorio de **Gestión IQ** para el diseño de una API REST de integración con **OSSUM COR**.  
**Estado:** Auditoría exclusivamente de exploración y diseño. Sin modificaciones de código productivo ni base de datos.

---

## 1. Clasificación de Evidencia

Siguiendo las directrices de `AGENTS.md` y los estándares de auditoría de software, los hallazgos se clasifican taxativamente en:
- **[Verificado]:** Confirmado directamente mediante inspección de código fuente, archivos de configuración, dependencias o DDL en el repositorio.
- **[Inferido]:** Deducido de forma lógica y técnica a partir de patrones, dependencias o flujos existentes.
- **[Pendiente]:** Requiere definiciones de producto, acceso a entornos externos o decisiones bilaterales con el equipo de OSSUM COR.

---

## 2. Stack Tecnológico Real y Versiones

A diferencia de OSSUM COR (que opera con Next.js, TypeScript, Prisma y PostgreSQL), la inspección del repositorio de **Gestión IQ** revela una arquitectura radicalmente distinta en su capa de aplicación:

| Componente | Tecnología / Versión | Fuente de Evidencia | Estado |
|---|---|---|---|
| **Frontend Framework** | Vue 3 (`v3.4.21`) | `package.json` (L28) | [Verificado] |
| **Build Tool & Bundler** | Vite (`v5.2.11`) | `package.json` (L47), `vite.config.js` | [Verificado] |
| **Lenguaje Frontend** | JavaScript (ES Modules nativo) | `package.json` (L5: `"type": "module"`), archivos `.js` y `.vue` en `src/` | [Verificado] |
| **Routing** | Vue Router (`v4.5.1`) | `package.json` (L31), `src/router/index.js` | [Verificado] |
| **Estilos & UI** | Tailwind CSS (`v3.4.3`), PostCSS, Reka UI (`v2.10.4`), Lucide Vue Next | `package.json` (L23-24, L46), `tailwind.config.js` | [Verificado] |
| **Backend Primario** | Supabase Platform (PostgreSQL 17, PostgREST, GoTrue, Storage, Realtime) | `supabase/config.toml` (L34), `src/services/supabase.js` | [Verificado] |
| **Cliente SDK Backend** | `@supabase/supabase-js` (`v2.57.4`) | `package.json` (L15) | [Verificado] |
| **Serverless Compute** | Supabase Edge Functions (Deno runtime v2) | `supabase/config.toml` (L351-360), `supabase/functions/` | [Verificado] |
| **ORM / Query Builder** | **NINGUNO en uso.** No existe Prisma, Drizzle, Sequelize ni Knex. | Inspección de `package.json`, ausencia de `schema.prisma` | [Verificado] |
| **Validación de Datos** | Zod (`v4.1.8`) presente únicamente en `devDependencies` | `package.json` (L48). No está integrado como validador de runtime en API. | [Verificado] |
| **Generación Documental** | jsPDF (`v3.0.3`), jspdf-autotable (`v5.0.2`), html2canvas (`v1.4.1`) | `package.json` (L20-22), `src/services/pdfGenerator.js` | [Verificado] |
| **Firma Digital en Canvas** | signature_pad (`v5.1.2`) | `package.json` (L25), `src/views/FichaView.vue` | [Verificado] |
| **Almacenamiento Desacoplado** | Cloudflare R2 vía AWS S3 SDK (`@aws-sdk/client-s3`) | `supabase/functions/b2-presigned-url/index.ts` (L4) | [Verificado] |
| **Base de Datos Motor** | PostgreSQL versión 17 (administrada por Supabase) | `supabase/config.toml` (L34: `major_version = 17`) | [Verificado] |
| **Extensiones DB Activas** | `pg_cron`, `pg_net`, `pgcrypto` / `uuid-ossp` | `supabase/migrations/20260909_actualizar_programacion_resumen.sql` (L40-57) | [Verificado] |

> **Hallazgo Crítico de Stack [Verificado]:**  
> Gestión IQ **no es una aplicación Next.js**, no corre sobre un servidor Node.js propio ni utiliza Prisma. Es una Single Page Application (SPA) pura montada sobre Vite y servida en hosting estático (Vercel), cuya lógica de backend reside íntegramente en PostgreSQL (RPCs, Triggers, RLS) y Supabase Edge Functions en Deno.

---

## 3. Estructura Frontend vs. Backend

```
g:\GestionIQ 2026 07\gestionIq\
├── src/                               # Frontend SPA (Vue 3 + Vite)
│   ├── components/                    # Modales, tablas y UI reactiva
│   ├── composables/                   # useAuthorization, useToasts, etc.
│   ├── layouts/                       # AdminLayout.vue, LogisticaLayout.vue
│   ├── router/index.js                # Rutas públicas y protegidas con Navigation Guards
│   ├── services/                      # Clientes de servicios (supabase.js, resendService.js)
│   └── views/                         # Pantallas operativas (Admin, Pagos, Logística, etc.)
├── supabase/                          # Backend Server-Centric
│   ├── config.toml                    # Configuración de servicios locales Supabase
│   ├── functions/                     # Edge Functions en TypeScript / Deno
│   │   ├── b2-presigned-url/          # Generación de URLs prefirmadas para Cloudflare R2
│   │   ├── enviar-notificacion-push/  # Envío de notificaciones Web Push VAPID
│   │   ├── procesar-comprobante-ia/   # Parsing OCR/IA de transferencias bancarias
│   │   ├── send-email/                # Envío de correos transaccionales vía Resend
│   │   ├── send-reporte-cajas-sin-ficha/ # Tarea batch de control de cajas devueltas
│   │   ├── send-reporte-pagos-semanal/   # Notificación batch de liquidaciones
│   │   └── send-resumen-operativo-semanal/ # Resumen semanal para dirección
│   └── migrations/                    # Scripts SQL versionados (logística, cron, push, lotes)
└── docs/                              # Especificaciones de arquitectura, seguridad y flujos
```

### 3.1. Modelo Arquitectónico [Verificado]
El proyecto implementa una arquitectura **Server-Centric en PostgreSQL**:
1. **El cliente Vue (`src/`) es un presentador liviano:** Consume datos mediante PostgREST (`supabase.from('tabla').select()`) o mediante llamadas a Procedimientos Almacenados (`supabase.rpc('nombre_funcion', params)`).
2. **La lógica transaccional reside en la base de datos:** El cálculo del índice de calidad IVO (`v_reportes_con_ivo`), el registro de lotes de pago (`registrar_orden_de_pago`), la reapertura de jornadas logísticas (`reabrir_informe_logistica`) y el cálculo de puntajes se ejecutan dentro del motor SQL vía funciones PL/pgSQL.
3. **El backend no dispone de un servidor API HTTP intermedio propio en Node.js:** No existen Express, Fastify, Nest.js ni Server Actions.

---

## 4. API Routes, Server Actions y Servicios Existentes

### 4.1. Ausencia de API Routes tradicionales [Verificado]
Al ser un proyecto Vue 3 + Vite:
- No existen endpoints tipo `/api/*` servidos por Node.js dentro de este repositorio.
- No existen Next.js Server Actions.
- La comunicación HTTP externa se canaliza exclusivamente por dos vías:
  1. **PostgREST de Supabase:** `https://<project-ref>.supabase.co/rest/v1/*` (invocado por el SDK de Supabase).
  2. **Edge Functions de Supabase:** `https://<project-ref>.supabase.co/functions/v1/<function-name>` (ejecutadas en Deno Runtime en el edge global).

### 4.2. Servicios Frontend en `src/services/` [Verificado]
- `supabase.js`: Inicializa la instancia singleton de `@supabase/supabase-js` exportando `supabase` (`VITE_SUPABASE_URL` y `VITE_SUPABASE_ANON_KEY`).
- `comprobanteNotificationService.js`: Orquesta el despacho de emails transaccionales cuando se carga una orden de pago.
- `logisticaPdfGenerator.js` y `pdfGenerator.js`: Generación cliente en memoria de comprobantes y remitos mediante `jsPDF`.
- `webPushService.js`: Suscripción y registro de endpoints de Service Workers para notificaciones push en el navegador.

---

## 5. Configuración de Supabase y PostgreSQL

### 5.1. Esquema y Configuración PostgREST [Verificado]
Según `supabase/config.toml` (L7-18):
- **Esquemas expuestos:** `["public", "graphql_public"]`.
- **Search path extra:** `["public", "extensions"]`.
- **Límite de filas por petición (`max_rows`):** `1000`.
- **Modo de conexión del pooler:** Modo `transaction` con puerto `54329` y `default_pool_size = 20`.

### 5.2. Catálogo de RPCs Reutilizables [Verificado]
Las funciones almacenadas en `public` que constituyen los contratos de backend existentes más relevantes para una integración son:

| RPC | Parámetros Clave | Tipo | Utilidad para Integración |
|---|---|---|---|
| `search_reportes_avanzado` | `p_paciente, p_medico, p_estado, p_start_date, p_end_date, p_page, p_items_per_page` | Read-only | Búsqueda paginada con filtros múltiples de cirugías (`reportes`). Retorna `total_count`. |
| `search_reportes_for_selector` | `p_query` | Read-only | Búsqueda predictiva ultrarrápida por paciente, ID de cirugía o médico. |
| `buscar_cirugias_logistica` | `p_query, p_fecha` | Read-only (`SECURITY DEFINER`) | Búsqueda acotada con validación de roles en JWT (`app_metadata.role`). |
| `obtener_informe_logistica_publico` | `p_informe_id` (UUID) | Read-only (`SECURITY DEFINER`) | Obtención del informe consolidado diario con movimientos. |
| `autenticar_y_obtener_resumen` | `p_token, p_dni` | Read-only (`SECURITY DEFINER`) | Consulta segura de actividad quirúrgica e histórico de un instrumentador. |
| `get_instrumentadores_con_stats` | Ninguno | Read-only | Listado maestro de instrumentadores con puntaje IVO y cantidad de fichas. |
| `obtener_cirugias_pendientes` | Ninguno | Read-only | Listado de cirugías con ficha enviada pendientes de liquidación. |
| `registrar_orden_de_pago` | `p_orden` (JSONB) | Transaccional write (`SECURITY DEFINER`) | Crea orden, genera registros en `pagos` y actualiza `reportes.estado_pago = 'Pagado'`. |

---

## 6. Autenticación, Sesiones y Permisos

### 6.1. Autenticación Operativa [Verificado]
- Basada en **Supabase Auth (GoTrue)**.
- El usuario inicia sesión mediante `supabase.auth.signInWithPassword()` (`src/views/LoginView.vue`).
- La sesión se mantiene en LocalStorage/IndexedDB administrada por el SDK.
- Las solicitudes HTTP hacia Supabase incluyen el header `Authorization: Bearer <JWT_ACCESS_TOKEN>`.

### 6.2. Roles y Autorización en Frontend [Verificado]
En `src/router/index.js` (L201-242), el guard global evalúa:
```javascript
// L206-207 en src/router/index.js
const userRole = user ? (user.app_metadata?.role || user.user_metadata?.role || 'admin') : null;
```
Roles identificados en el código:
1. `admin`: Acceso irrestricto a todos los paneles (cirugías, estadísticas, pagos, configuración, conciliación).
2. `logistica`: Acceso restringido al submódulo `/logistica/*` (informes diarios, guías de envío).
3. `coord`: Acceso a `/admin/cajas-knowledge` y coordinación quirúrgica.

> **Vulnerabilidad Crítica Detectada [Verificado]:**  
> La línea 207 de `src/router/index.js` aplica un fallback por defecto a `'admin'` si el usuario carece de rol en su metadata. Adicionalmente, `user_metadata` es editable por el propio usuario en Supabase si no se desactiva explícitamente. Aunque el frontend bloquea rutas, **la seguridad perimetral de cualquier API debe recaer exclusivamente en PostgreSQL o en una capa server-side que valide claims criptográficos del JWT o API Keys Hasheadas.**

---

## 7. Arquitectura Multiempresa (Tenancy)

### 7.1. Diagnóstico de Tenancy en Gestión IQ [Verificado]
- **Gestión IQ es estrictamente MONOEMPRESA (Single-Tenant).**
- En ninguna tabla operativa (`reportes`, `instrumentadores`, `logistica_informes_diarios`, `cajas_codigos`, `ordenes_de_pago`) existe una columna `tenant_id`, `empresa_id` u `organizacion_id`.
- Todo el sistema está configurado y parametrizado para la operatoria exclusiva de **Districorr** (Corrientes / Formosa / Chaco, Argentina).
- La columna `reportes.cliente` almacena el nombre de la Obra Social, Prepaga o Sanatorio vinculado a la cirugía (ej: 'OSDE', 'IASEP', 'PAMI', 'Swiss Medical'), **no el tenant del sistema**.

### 7.2. Contraste Arquitectónico con OSSUM COR [Inferido de Brief]
- OSSUM COR implementa arquitectura SaaS multiempresa con aislamiento estricto por `empresa_id`.
- **Implicancia directa para la integración:** La API de integración deberá recibir obligatoriamente el identificador de tenant de OSSUM COR y gestionarlo como metadato de contexto en Gestión IQ, o asociar una API Key de integración dedicada a un único tenant convenido, impidiendo la mezcla de información entre diferentes clientes de OSSUM.

---

## 8. Validadores, Middleware y Auditoría

| Aspecto | Estado en Gestión IQ | Evidencia |
|---|---|---|
| **Middleware de Red / API** | Inexistente a nivel aplicación. PostgREST expone directo PostgreSQL a la web. | Arquitectura SPA directa. |
| **Validadores de Entrada** | Frontend: validación HTML5 y lógica Vue. Backend: Check constraints en SQL (`chk_asesoramiento`, `reportes_estado_check`). Zod presente en `devDependencies` pero sin uso en producción. | `Documentacion/reportes.txt` (L47-86), `package.json` (L48). |
| **Auditoría de Eventos** | Parcial: tablas `ficha_access_events`, `ficha_access_logs`, `pdf_generation_log`, `short_link_events`. Sin log centralizado de peticiones HTTP API. | `supabase/migrations/20260909_ficha_access_logs.sql`. |
| **Control de Concurrencia** | Implementado en Logística mediante columna `version` y control de reaperturas. Ausente en `reportes`. | `supabase/migrations/20260925_logistica_reapertura_y_concurrencia.sql`. |

---

## 9. Dependencias Reutilizables para la API Externa

Para construir una API REST perimetral `/api/integrations/v1` sin introducir sobrecarga ni dependencias redundantes:
1. **Supabase Edge Functions (Deno Runtime):** Ya presente en el repositorio (`supabase/functions/`). Permite montar endpoints REST en TypeScript con tipado estricto, sin necesidad de desplegar un backend Node.js independiente.
2. **Zod (`v4.1.8`):** Puede promoverse a `dependencies` o importarse en Deno (`npm:zod@4.1.8` o `https://deno.land/x/zod`) para validar esquemas de request/response con parsing estricto.
3. **`@supabase/supabase-js`:** Utilizable dentro de las Edge Functions para interactuar con la base de datos utilizando el `service_role` restringido y context-aware.
4. **Extensiones de Base de Datos (`pg_net`, `pg_cron`):** Ya activas en Supabase, permiten programar webhooks asíncronos hacia OSSUM COR disparados por triggers de base de datos.
