# Task: Hardening de Identidad y Normalización Documental de Instrumentadores (DEV)

## Contexto
Coordinar Gestión IQ con OSSUM COR para evitar duplicación de instrumentadores, soportar estados (`activo`, `consolidado`, `inactivo`, `pendiente_revision`), centralizar la normalización DNI ↔ CUIL, separar lectura/confirmación en `IdentificationWizard.vue` y preparar `GET /instrumentadores`, `POST /instrumentadores/sync`, `GET /instrumentadores/audit-dry-run` y webhook `surgery.sheet_completed`.

**Restricción absoluta:** Solo desarrollo local y pruebas con datos sintéticos en PGlite. No ejecutar migraciones en producción, no modificar registros reales, no desplegar Edge Functions.

## Plan
- [x] Leer contexto obligatorio (`AGENTS.md`, `gestion-iq-safe-coding.md`, `docs/11`, `docs/07`, `docs/10`, `docs/13`) y código afectado.
- [x] Crear helper centralizado `src/utils/documentNormalization.js` (DNI 7/8 dígitos, ceros iniciales, CUIT/CUIL 20/23/24/27 + dígito verificador).
- [x] Crear migración SQL no destructiva `supabase/migrations/20261223_instrumentadores_identity_hardening.sql` (estados, auditoría, prevención de ciclos, `normalize_ar_document`, `consultar_instrumentador_por_dni`, `registrar_instrumentador_confirmado`, compatibilidad `identificar_instrumentador_por_dni`, `notify_ossum_sheet_completed`).
- [x] Actualizar `supabase/functions/integrations-v1/index.ts` (`GET /instrumentadores`, `GET /instrumentadores/sync-status`, `POST /instrumentadores/sync`, `GET /instrumentadores/audit-dry-run`).
- [x] Actualizar `src/components/IdentificationWizard.vue` (consulta read-only, pantalla de confirmación antes de registrar DNI nuevo, manejo de `consolidated`/`inactive`/`pending_review`).
- [x] Escribir y ejecutar suite de pruebas sintéticas con PGlite + `node:test` (`tests/instrumentadores-identity.test.mjs`).
- [x] Documentar contrato de integración y guía de validación en `docs/14_INSTRUMENTADORES_IDENTITY_CONTRACT.md` y verificar `npm run build`.

## Archivos involucrados
- `src/utils/documentNormalization.js`
- `supabase/migrations/20261223_instrumentadores_identity_hardening.sql`
- `supabase/functions/integrations-v1/index.ts`
- `src/components/IdentificationWizard.vue`
- `tests/instrumentadores-identity.test.mjs`
- `docs/14_INSTRUMENTADORES_IDENTITY_CONTRACT.md`

## Riesgos
- No desplegar ni ejecutar en PROD sin aprobación previa.
- Mantener compatibilidad backward de `identificar_instrumentador_por_dni`, `GET /instrumentadores` y `surgery.sheet_completed`.

## Verificación
- [ ] Suite de pruebas PGlite + `node:test` (12+ escenarios)
- [ ] `npm run build`
- [ ] No se tocó Supabase PROD ni datos reales
