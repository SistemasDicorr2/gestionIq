# Contrato de Identidad y Sincronización de Instrumentadores (Gestión IQ)

> **Estado:** Desplegado y verificado en producción (`main` `0b1043d`, Supabase `ugznvonyvtjfqskhubbi` y Edge Function `integrations-v1`).  
> **Pendiente:** Coordinación final con `GIQ_INSTRUMENTADOR_IDENTITY_CONTRACT_V1.md` desde OSSUM COR.

## 1. Diagnóstico de causa raíz

1. `identificar_instrumentador_por_dni` consultaba únicamente `WHERE dni = v_dni` y permitía altas inmediatas sin confirmación previa ni cruce con `cuil`.
2. `GET /instrumentadores` devolvía la tabla completa sin filtrar fichas inactivas o consolidadas.
3. `POST /instrumentadores/sync` matcheaba solo por `dni` exacto sin resolver equivalencias DNI ↔ CUIT/CUIL, consolidaciones ni estados inactivos.
4. `IdentificationWizard.vue` habilitaba el alta directa ante cualquier DNI no encontrado, exponiendo el circuito a errores de tipeo de un dígito.

## 2. Esquema y estados (`public.instrumentadores`)

Migración propuesta: [20261223_instrumentadores_identity_hardening.sql](file:///g:/GestionIQ%202026%2007/gestionIq/supabase/migrations/20261223_instrumentadores_identity_hardening.sql)

| Estado (`estado_identidad`) | `activo` | `merged_into_dni` | Comportamiento |
| --- | --- | --- | --- |
| `activo` | `true` | `NULL` | Opera normalmente; incluido en `GET /instrumentadores`. |
| `consolidado` | `false` | Requerido | Resuelve a la identidad principal activa; excluido de activos. |
| `inactivo` | `false` | `NULL` | Bloqueado sin auto-reactivación; derivado a revisión administrativa. |
| `pendiente_revision` | `false` | Opcional | Bloqueado hasta validación administrativa. |

- Auditoría completa en `public.instrumentadores_identity_audit`.
- Trigger `trg_instrumentadores_consolidation_guard` impide autorreferencias, ciclos y destinos inactivos/inexistentes.
- Datos históricos (`reportes`, `url_firma`, `reporte_evidencias`, `pagos`, `ordenes_de_pago`) se preservan intactos.

## 3. RPCs de identificación y minimización PII

- `public.consultar_instrumentador_por_dni(p_dni TEXT)` — **solo lectura** (`found`, `consolidated`, `inactive`, `not_found`, `pending_review`). Por minimización de datos para `anon`, devuelve únicamente `{ dni, nombre_completo, tiene_email, tiene_datos_bancarios }` (sin `email`, `cuil`, `cbu`, `alias_bancario`, `banco` ni `id`).
- `public.registrar_instrumentador_confirmado(p_dni TEXT, p_nombre_completo TEXT, p_email TEXT, p_confirmed BOOLEAN)` — requiere `p_confirmed = true`, toma `pg_advisory_xact_lock(hashtext('inst_doc_' || v_dni_8))`, revalida dentro de la transacción y devuelve la misma respuesta mínima.
- `public.identificar_instrumentador_por_dni(...)` — solo lectura cuando no recibe nombre; **rechaza** altas sin confirmación explícita (`confirmation_required`).
- `public.resolve_instrumentador_identity(TEXT)` y `public.sync_instrumentador_from_ossum(JSONB, TEXT)` — ejecutables **únicamente** por `service_role` (revocados para `PUBLIC`, `anon`, `authenticated`).
- `public.submit_ficha_cirugia(...)` — resuelve `instrumentador_dni` vía `resolve_instrumentador_identity`.

## 4. Endpoints `integrations-v1` y aislamiento por empresa

- **Aislamiento (`api_integration_keys.ossum_company_id`)**: si la API Key tiene `ossum_company_id` configurado, queda fijada a esa empresa (`403 Forbidden` si se solicita otra). Los registros legacy con `ossum_company_id IS NULL` se incluyen únicamente cuando `include_unassigned !== 'false'`.
- `GET /instrumentadores`: devuelve solo `activo = true` y `estado_identidad = 'activo'` dentro del alcance de empresa.
- `GET /instrumentadores/sync-status`: aplica el mismo alcance de empresa y expone desactivaciones/consolidaciones verificadas.
- `POST /instrumentadores/sync`: mantiene `fill_missing` ejecutando `sync_instrumentador_from_ossum` (mismo lock transaccional `inst_doc_` que el wizard), valida contradicciones en `ossum_contact_id` y nunca reactiva inactivos.
- `GET /instrumentadores/audit-dry-run`: auditoría **read-only** que separa `posibles_errores_tipeo` (solo entre activos) de `diferencias_consolidadas` y `conflictos_documentales`.

### Resultado real verificado (`GET /instrumentadores/audit-dry-run`)

```json
{
  "success": true,
  "dry_run": true,
  "summary": {
    "total_instrumentadores": 93,
    "activos": 92,
    "inactivos": 0,
    "consolidados": 1,
    "pendientes_revision": 0,
    "dni_duplicados": 0,
    "equivalencias_dni_cuil": 6,
    "conflictos_documentales": 0,
    "posibles_errores_tipeo": 1,
    "registros_pendientes_revision": 0,
    "fichas_excluidas_ossum": 1
  }
}
```
*(Nota: el caso `29881068 → 29881067` de Maria Elisabeth Casco ya quedó consolidado sin modificar reportes históricos.)*

## 5. Webhook `surgery.sheet_completed`

Agrega de forma compatible dentro de `data` (siempre resuelto al destino activo cuando hubo consolidación):
- `instrumentador_id` (UUID estable del destino vigente)
- `instrumentador_dni` (normalizado del destino vigente)
- `instrumentador_dni_8` (8 dígitos canónico del destino vigente)
- `instrumentador_dni_origen` (DNI histórico consolidado, solo si aplica)
- `ossum_company_id`

## 6. Estado actual y próximos pasos con OSSUM COR

1. Migraciones `20261223_instrumentadores_identity_hardening.sql` y `20261223_submit_ficha_identity_resolution.sql` aplicadas en Supabase (`ugznvonyvtjfqskhubbi`).
2. Edge Function `integrations-v1` desplegada con `GET /instrumentadores`, `GET /instrumentadores/sync-status`, `POST /instrumentadores/sync` (`fill_missing`) y `GET /instrumentadores/audit-dry-run`.
3. Frontend desplegado en `main` (`IdentificationWizard.vue`, `documentNormalization.js` y `InstrumentadoresView.vue`).
4. Resta validar los fixtures compartidos y `GIQ_INSTRUMENTADOR_IDENTITY_CONTRACT_V1.md` con el agente de OSSUM COR antes de habilitar sincronización automática o `mode: "ossum_master"`.
