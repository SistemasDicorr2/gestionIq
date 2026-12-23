# Contrato de Identidad y Sincronización de Instrumentadores (DEV)

> **Estado:** Implementado en desarrollo y validado con pruebas sintéticas locales (`PGlite` + `node:test`).  
> **Pendiente de aprobación:** Migración en Supabase PROD y deploy de `integrations-v1`.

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

## 3. RPCs de identificación

- `public.consultar_instrumentador_por_dni(p_dni TEXT)` — **solo lectura** (`found`, `consolidated`, `inactive`, `not_found`, `pending_review`). Nunca expone datos de terceros.
- `public.registrar_instrumentador_confirmado(p_dni TEXT, p_nombre_completo TEXT, p_email TEXT, p_confirmed BOOLEAN)` — requiere `p_confirmed = true`, toma `pg_advisory_xact_lock` por DNI canónico de 8 dígitos y revalida dentro de la transacción.
- `public.identificar_instrumentador_por_dni(...)` — se conserva como wrapper compatible.

## 4. Endpoints `integrations-v1`

- `GET /instrumentadores` (soporta `?company_id=...`): devuelve solo `activo = true` y `estado_identidad = 'activo'`.
- `GET /instrumentadores/sync-status`: expone desactivaciones y consolidaciones verificadas (`merged_into_dni`, `merged_into_id`, `desactivado_at`, `motivo_desactivacion`).
- `POST /instrumentadores/sync`: mantiene `fill_missing`, resuelve equivalencias DNI ↔ CUIT (prefijos `20/23/24/27` + módulo 11), sigue consolidaciones y nunca reactiva inactivos.
- `GET /instrumentadores/audit-dry-run`: auditoría **read-only**.

### Ejemplo de respuesta `GET /instrumentadores/audit-dry-run`

```json
{
  "success": true,
  "dry_run": true,
  "summary": {
    "total_instrumentadores": 159,
    "activos": 148,
    "inactivos": 5,
    "consolidados": 6,
    "pendientes_revision": 0,
    "dni_duplicados": 0,
    "equivalencias_dni_cuil": 142,
    "conflictos_documentales": 0,
    "posibles_errores_tipeo": 1,
    "registros_pendientes_revision": 0,
    "fichas_excluidas_ossum": 11
  }
}
```

## 5. Webhook `surgery.sheet_completed`

Agrega de forma compatible dentro de `data`:
- `instrumentador_id` (UUID estable)
- `instrumentador_dni` (normalizado vigente)
- `instrumentador_dni_8` (8 dígitos canónico para comparación)
- `ossum_company_id`

## 6. Pasos posteriores para validar antes de pasar a producción

1. Ejecutar `GET /instrumentadores/audit-dry-run` en entorno aislado/copia para revisar `dni_duplicados`, `conflictos_documentales` y `posibles_errores_tipeo`.
2. Aprobar y aplicar `20261223_instrumentadores_identity_hardening.sql` en Supabase (con backup previo).
3. Desplegar `integrations-v1` y publicar frontend (`IdentificationWizard.vue`).
4. Verificar `consultar_instrumentador_por_dni` y `GET /instrumentadores` antes de habilitar la sincronización en OSSUM COR.
