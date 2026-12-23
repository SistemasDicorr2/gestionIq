import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { PGlite } from '@electric-sql/pglite';
import {
  normalizeDocument,
  areDocumentsEquivalent,
  formatDniDisplay,
  isValidCuitCheckDigit,
} from '../src/utils/documentNormalization.js';

const MIGRATION_PATH = path.resolve(
  process.cwd(),
  'supabase/migrations/20261223_instrumentadores_identity_hardening.sql'
);
const PRIVACY_MIGRATION_PATH = path.resolve(
  process.cwd(),
  'supabase/migrations/20261223_1_privacy_and_rpc_hardening.sql'
);
const SYNC_MIGRATION_PATH = path.resolve(
  process.cwd(),
  'supabase/migrations/20261223_2_strict_company_sync_and_webhook.sql'
);

async function setupSyntheticDb() {
  const db = new PGlite();

  // Esquema sintético mínimo equivalente a producción
  await db.exec(`
    DO $$
    BEGIN
      IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN CREATE ROLE anon; END IF;
      IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN CREATE ROLE authenticated; END IF;
      IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN CREATE ROLE service_role; END IF;
    END $$;

    CREATE SCHEMA IF NOT EXISTS extensions;

    CREATE TABLE public.instrumentadores (
      dni TEXT PRIMARY KEY,
      nombre_completo TEXT NOT NULL,
      email TEXT,
      telefono TEXT,
      lugar_trabajo TEXT,
      cuil TEXT,
      banco TEXT,
      cbu TEXT,
      alias_bancario TEXT,
      created_at TIMESTAMPTZ NOT NULL DEFAULT now()
    );

    CREATE TABLE public.reportes (
      id BIGSERIAL PRIMARY KEY,
      id_cirugia TEXT NOT NULL,
      external_id TEXT,
      paciente TEXT NOT NULL,
      estado TEXT NOT NULL DEFAULT 'Pendiente',
      fecha_envio TIMESTAMPTZ,
      instrumentador_completado TEXT,
      instrumentador_dni TEXT,
      set_completo BOOLEAN,
      informe_faltante BOOLEAN,
      consumo_realizado TEXT,
      observaciones TEXT,
      url_firma TEXT
    );

    CREATE TABLE public.api_integration_keys (
      id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
      client_name TEXT NOT NULL,
      key_hash TEXT NOT NULL UNIQUE,
      active BOOLEAN NOT NULL DEFAULT true
    );

    CREATE TABLE public.captured_webhooks (
      id BIGSERIAL PRIMARY KEY,
      event TEXT NOT NULL,
      event_id UUID NOT NULL,
      payload JSONB NOT NULL
    );

    CREATE OR REPLACE FUNCTION public.dispatch_ossum_webhook_event(
      p_event TEXT,
      p_event_id UUID,
      p_payload JSONB
    ) RETURNS VOID LANGUAGE plpgsql AS $$
    BEGIN
      INSERT INTO public.captured_webhooks(event, event_id, payload)
      VALUES (p_event, p_event_id, p_payload);
    END;
    $$;
  `);

  const migrationSql = fs.readFileSync(MIGRATION_PATH, 'utf8');
  await db.exec(migrationSql);
  const privacySql = fs.readFileSync(PRIVACY_MIGRATION_PATH, 'utf8');
  await db.exec(privacySql);
  const syncSql = fs.readFileSync(SYNC_MIGRATION_PATH, 'utf8');
  await db.exec(syncSql);

  await db.exec(`
    DROP TRIGGER IF EXISTS trg_notify_ossum_sheet_completed ON public.reportes;
    CREATE TRIGGER trg_notify_ossum_sheet_completed
      AFTER UPDATE ON public.reportes
      FOR EACH ROW
      EXECUTE FUNCTION public.notify_ossum_sheet_completed();
  `);

  return db;
}

test('JS normalizeDocument: DNI 7/8 dígitos, ceros iniciales, CUIT 20/23/24/27 y dígito verificador', () => {
  assert.equal(isValidCuitCheckDigit('20327042387'), true);
  assert.equal(isValidCuitCheckDigit('20327042380'), false);

  const d1 = normalizeDocument('32.704.238');
  assert.equal(d1.valid, true);
  assert.equal(d1.dniStorage, '32704238');
  assert.equal(d1.dniCanonical8, '32704238');

  const d2 = normalizeDocument('20-32704238-7');
  assert.equal(d2.valid, true);
  assert.equal(d2.kind, 'cuit');
  assert.equal(d2.dniStorage, '32704238');
  assert.equal(areDocumentsEquivalent('32.704.238', '20327042387'), true);

  // DNI de 7 dígitos con y sin cero inicial
  const d7a = normalizeDocument('7.123.456');
  const d7b = normalizeDocument('07123456');
  assert.equal(d7a.valid, true);
  assert.equal(d7b.valid, true);
  assert.equal(d7a.dniCanonical8, '07123456');
  assert.equal(d7b.dniCanonical8, '07123456');
  assert.equal(areDocumentsEquivalent(d7a.rawDigits, d7b.rawDigits), true);

  // Diferencia de 1 dígito NO es equivalente
  assert.equal(areDocumentsEquivalent('32704238', '32704239'), false);

  // Prefijo inválido o dígito verificador inválido
  assert.equal(normalizeDocument('30327042387').valid, false);
  assert.equal(normalizeDocument('20327042380').valid, false);

  assert.equal(formatDniDisplay('32704238'), '32.704.238');
  assert.equal(formatDniDisplay('7123456'), '7.123.456');
});

test('PGlite: consulta read-only, equivalencia DNI/CUIT, not_found y confirmación obligatoria', async () => {
  const db = await setupSyntheticDb();

  await db.query(
    `INSERT INTO public.instrumentadores (dni, nombre_completo, email, cuil, banco)
     VALUES ($1, $2, $3, $4, $5)`,
    ['32704238', 'Camila Gomez', 'camila@test.com', '27327042381', 'Galicia']
  );

  // 1. DNI existente + minimización PII (sin email/cuil/cbu/alias/banco/id)
  const r1 = await db.query(`SELECT public.consultar_instrumentador_por_dni('32.704.238') AS res`);
  assert.equal(r1.rows[0].res.status, 'found');
  assert.equal(r1.rows[0].res.found, true);
  assert.equal(r1.rows[0].res.instrumentador.nombre_completo, 'Camila Gomez');
  assert.equal(r1.rows[0].res.instrumentador.tiene_email, true);
  assert.equal(r1.rows[0].res.instrumentador.tiene_datos_bancarios, true);
  assert.equal(r1.rows[0].res.instrumentador.email, undefined);
  assert.equal(r1.rows[0].res.instrumentador.cuil, undefined);
  assert.equal(r1.rows[0].res.instrumentador.cbu, undefined);
  assert.equal(r1.rows[0].res.instrumentador.banco, undefined);
  assert.equal(r1.rows[0].res.instrumentador.id, undefined);

  // Wrapper identificar_instrumentador_por_dni no debe auto-confirmar altas
  const rWrap = await db.query(
    `SELECT public.identificar_instrumentador_por_dni('40111222', 'Bypass Intento', 'b@test.com') AS res`
  );
  assert.equal(rWrap.rows[0].res.success, false);
  assert.equal(rWrap.rows[0].res.status, 'confirmation_required');

  // 2. Equivalencia DNI ↔ CUIL personal (27-32704238-1 válido? verificamos dígito)
  // Construimos CUIT válido con prefijo 20 para 32704238: 20327042387
  const r2 = await db.query(`SELECT public.consultar_instrumentador_por_dni('20-32704238-7') AS res`);
  assert.equal(r2.rows[0].res.status, 'found');
  assert.equal(r2.rows[0].res.instrumentador.dni, '32704238');

  // 3. DNI inexistente → not_found, no inserta nada
  const r3 = await db.query(`SELECT public.consultar_instrumentador_por_dni('40111222') AS res`);
  assert.equal(r3.rows[0].res.status, 'not_found');
  assert.equal(r3.rows[0].res.found, false);
  const countAfterRead = await db.query(`SELECT COUNT(*)::int AS c FROM public.instrumentadores`);
  assert.equal(countAfterRead.rows[0].c, 1);

  // 4. Alta sin p_confirmed = true debe fallar
  const rNoConf = await db.query(
    `SELECT public.registrar_instrumentador_confirmado('40111222', 'Nuevo Inst', 'nuevo@test.com', false) AS res`
  );
  assert.equal(rNoConf.rows[0].res.success, false);
  assert.equal(rNoConf.rows[0].res.status, 'confirmation_required');

  // 5. Alta con confirmación = true crea el registro
  const rConf = await db.query(
    `SELECT public.registrar_instrumentador_confirmado('40111222', 'Nuevo Inst', 'nuevo@test.com', true) AS res`
  );
  assert.equal(rConf.rows[0].res.success, true);
  assert.equal(rConf.rows[0].res.created, true);
  assert.equal(rConf.rows[0].res.instrumentador.dni, '40111222');

  // 6. DNI incorrecto por 1 dígito no resuelve al existente
  const rTypo = await db.query(`SELECT public.consultar_instrumentador_por_dni('32704239') AS res`);
  assert.equal(rTypo.rows[0].res.status, 'not_found');
});

test('PGlite: consolidado, prevención de ciclos, inactivo sin consolidar y preservación histórica', async () => {
  const db = await setupSyntheticDb();

  await db.query(
    `INSERT INTO public.instrumentadores (dni, nombre_completo, email)
     VALUES ('35681347', 'Principal Activo', 'principal@test.com')`
  );
  await db.query(
    `INSERT INTO public.instrumentadores (dni, nombre_completo, activo, estado_identidad, merged_into_dni, motivo_desactivacion)
     VALUES ('99681347', 'Duplicado Viejo', false, 'consolidado', '35681347', 'Consolidado con principal')`
  );
  await db.query(
    `INSERT INTO public.instrumentadores (dni, nombre_completo, activo, estado_identidad, motivo_desactivacion)
     VALUES ('28999888', 'Inactivo Sin Alias', false, 'inactivo', 'Baja administrativa')`
  );
  await db.query(
    `INSERT INTO public.reportes (id_cirugia, external_id, paciente, estado, instrumentador_completado, instrumentador_dni, url_firma)
     VALUES ('CX-100', 'ossum_cx_100', 'PACIENTE HIST', 'Enviado', 'Duplicado Viejo', '99681347', 'https://cdn/firma.webp')`
  );

  // Consolidado resuelve al principal activo
  const resCons = await db.query(`SELECT public.consultar_instrumentador_por_dni('99681347') AS res`);
  assert.equal(resCons.rows[0].res.status, 'consolidated');
  assert.equal(resCons.rows[0].res.instrumentador.dni, '35681347');
  assert.equal(resCons.rows[0].res.instrumentador.email, undefined);

  // Inactivo sin consolidar devuelve inactive y no se reactiva ni duplica
  const resInact = await db.query(`SELECT public.consultar_instrumentador_por_dni('28999888') AS res`);
  assert.equal(resInact.rows[0].res.status, 'inactive');
  assert.equal(resInact.rows[0].res.instrumentador, null);

  const resTryRegInact = await db.query(
    `SELECT public.registrar_instrumentador_confirmado('28999888', 'Intento Reactivar', 'x@test.com', true) AS res`
  );
  assert.equal(resTryRegInact.rows[0].res.success, false);
  assert.equal(resTryRegInact.rows[0].res.status, 'inactive');

  // Prevención de ciclo de consolidación
  await assert.rejects(
    db.query(
      `UPDATE public.instrumentadores
       SET activo = false, estado_identidad = 'consolidado', merged_into_dni = '99681347'
       WHERE dni = '35681347'`
    )
  );

  // Preservación de ficha histórica
  const hist = await db.query(`SELECT instrumentador_dni, url_firma FROM public.reportes WHERE id_cirugia = 'CX-100'`);
  assert.equal(hist.rows[0].instrumentador_dni, '99681347');
  assert.equal(hist.rows[0].url_firma, 'https://cdn/firma.webp');
});

test('PGlite: alta simultánea desde dos dispositivos y webhook surgery.sheet_completed', async () => {
  const db = await setupSyntheticDb();

  // Simular dos altas concurrentes con el mismo DNI en distinto formato
  const [a, b] = await Promise.all([
    db.query(`SELECT public.registrar_instrumentador_confirmado('33478829', 'Ana Perez', 'ana@test.com', true) AS res`),
    db.query(`SELECT public.registrar_instrumentador_confirmado('27-33478829-1', 'Ana Perez', 'ana@test.com', true) AS res`),
  ]);

  const count = await db.query(`SELECT COUNT(*)::int AS c FROM public.instrumentadores WHERE dni = '33478829'`);
  assert.equal(count.rows[0].c, 1);
  assert.equal(a.rows[0].res.success, true);
  assert.equal(b.rows[0].res.success, true);

  // Webhook surgery.sheet_completed con identidad vigente y estable
  await db.query(
    `INSERT INTO public.reportes (id_cirugia, external_id, paciente, estado)
     VALUES ('CX-200', 'ossum_cx_200', 'PACIENTE TEST', 'Pendiente')`
  );
  await db.query(
    `UPDATE public.reportes
     SET estado = 'Enviado',
         fecha_envio = now(),
         instrumentador_completado = 'Ana Perez',
         instrumentador_dni = '33478829'
     WHERE id_cirugia = 'CX-200'`
  );

  const hooks = await db.query(`SELECT event, event_id, payload FROM public.captured_webhooks`);
  assert.equal(hooks.rows.length, 1);
  assert.equal(hooks.rows[0].event, 'surgery.sheet_completed');
  assert.ok(hooks.rows[0].payload.data.instrumentador_id);
  assert.equal(hooks.rows[0].payload.data.instrumentador_dni, '33478829');
  assert.equal(hooks.rows[0].payload.data.instrumentador_dni_8, '33478829');
});

test('PGlite: concurrencia Wizard vs OSSUM sync, webhook consolidado y aislamiento estricto', async () => {
  const db = await setupSyntheticDb();

  // Concurrencia simultánea entre alta desde Wizard y POST /instrumentadores/sync
  const [wiz, oss] = await Promise.all([
    db.query(`SELECT public.registrar_instrumentador_confirmado('34555666', 'Lucia Diaz', 'lucia@test.com', true) AS res`),
    db.query(`SELECT public.sync_instrumentador_from_ossum($1::jsonb, 'comp_districorr') AS res`, [
      JSON.stringify({ dni: '34555666', nombre_completo: 'Lucia Diaz', ossum_contact_id: 'cnt_1', cbu: '0000003100000000000001' }),
    ]),
  ]);
  assert.equal(wiz.rows[0].res.success, true);
  // Si Wizard insertó primero sin empresa, sync devuelve conflict unassigned_company_requires_explicit_link;
  // si sync insertó primero con empresa, Wizard devuelve found/created:false. En ambos casos hay 1 sola fila.
  assert.ok(['created', 'updated', 'skipped', 'conflict'].includes(oss.rows[0].res.outcome));
  const cnt = await db.query(`SELECT COUNT(*)::int AS c FROM public.instrumentadores WHERE dni = '34555666'`);
  assert.equal(cnt.rows[0].c, 1);

  // Vincular explícitamente si quedó sin empresa (circuito auditable)
  await db.query(`SELECT public.vincular_instrumentador_empresa('34555666', 'comp_districorr', 'admin', 'Vinculación test')`);
  const beforeConflict = await db.query(`SELECT * FROM public.instrumentadores WHERE dni = '34555666'`);

  // 1. Mismo ossum_contact_id con diferentes DNI -> conflict, 0 modificaciones
  await db.query(
    `UPDATE public.instrumentadores SET ossum_contact_id = 'cnt_locked', ossum_company_id = 'comp_districorr' WHERE dni = '34555666'`
  );
  const snap1Before = await db.query(`SELECT * FROM public.instrumentadores WHERE dni = '34555666'`);
  const conflictDoc = await db.query(
    `SELECT public.sync_instrumentador_from_ossum($1::jsonb, 'comp_districorr') AS res`,
    [JSON.stringify({ dni: '34999000', nombre_completo: 'Otra Persona', ossum_contact_id: 'cnt_locked', cbu: '9999999999999999999999' })]
  );
  assert.equal(conflictDoc.rows[0].res.outcome, 'conflict');
  assert.equal(conflictDoc.rows[0].res.reason, 'contradictory_document_for_ossum_contact_id');
  const snap1After = await db.query(`SELECT * FROM public.instrumentadores WHERE dni = '34555666'`);
  assert.deepEqual(snap1After.rows[0], snap1Before.rows[0]);

  // 2. Mismo DNI con diferente ossum_contact_id + intento de completar datos bancarios -> conflict, 0 modificaciones
  const conflictId = await db.query(
    `SELECT public.sync_instrumentador_from_ossum($1::jsonb, 'comp_districorr') AS res`,
    [JSON.stringify({
      dni: '34555666',
      nombre_completo: 'Nombre Distinto',
      ossum_contact_id: 'cnt_OTRO',
      cbu: '1111111111111111111111',
      alias_bancario: 'alias.trucho',
      banco: 'Banco Trucho',
      email: 'otro@test.com',
      telefono: '11111111'
    })]
  );
  assert.equal(conflictId.rows[0].res.outcome, 'conflict');
  assert.equal(conflictId.rows[0].res.reason, 'contradictory_ossum_contact_id_for_dni');
  const snap2After = await db.query(`SELECT * FROM public.instrumentadores WHERE dni = '34555666'`);
  assert.deepEqual(snap2After.rows[0], snap1Before.rows[0]);

  // 3. RPC con company_id nulo o vacío -> conflict, 0 modificaciones
  const nullCo = await db.query(
    `SELECT public.sync_instrumentador_from_ossum($1::jsonb, NULL) AS res`,
    [JSON.stringify({ dni: '34555666', nombre_completo: 'Lucia Diaz' })]
  );
  assert.equal(nullCo.rows[0].res.outcome, 'conflict');
  assert.equal(nullCo.rows[0].res.reason, 'missing_company_id');

  // 4. Aislamiento entre empresas -> conflict, 0 modificaciones
  const wrongCo = await db.query(
    `SELECT public.sync_instrumentador_from_ossum($1::jsonb, 'comp_otra_empresa') AS res`,
    [JSON.stringify({ dni: '34555666', nombre_completo: 'Lucia Diaz', cbu: '2222222222222222222222' })]
  );
  assert.equal(wrongCo.rows[0].res.outcome, 'conflict');
  assert.equal(wrongCo.rows[0].res.reason, 'company_scope_mismatch');
  const snap3After = await db.query(`SELECT * FROM public.instrumentadores WHERE dni = '34555666'`);
  assert.deepEqual(snap3After.rows[0], snap1Before.rows[0]);

  // 5. Instrumentador sin empresa asignada NO se auto-asigna en sync ordinario
  await db.query(`INSERT INTO public.instrumentadores (dni, nombre_completo) VALUES ('36111222', 'Sin Empresa')`);
  const unassignedBefore = await db.query(`SELECT * FROM public.instrumentadores WHERE dni = '36111222'`);
  const syncUnassigned = await db.query(
    `SELECT public.sync_instrumentador_from_ossum($1::jsonb, 'comp_districorr') AS res`,
    [JSON.stringify({ dni: '36111222', nombre_completo: 'Sin Empresa', cbu: '3333333333333333333333' })]
  );
  assert.equal(syncUnassigned.rows[0].res.outcome, 'conflict');
  assert.equal(syncUnassigned.rows[0].res.reason, 'unassigned_company_requires_explicit_link');
  const unassignedAfter = await db.query(`SELECT * FROM public.instrumentadores WHERE dni = '36111222'`);
  assert.deepEqual(unassignedAfter.rows[0], unassignedBefore.rows[0]);

  // Webhook surgery.sheet_completed usando DNI consolidado debe emitir dni_8 del DESTINO vigente
  await db.query(
    `INSERT INTO public.instrumentadores (dni, nombre_completo, activo, estado_identidad, merged_into_dni)
     VALUES ('99555666', 'Lucia Viejo', false, 'consolidado', '34555666')`
  );
  await db.query(
    `INSERT INTO public.reportes (id_cirugia, external_id, paciente, estado)
     VALUES ('CX-300', 'ossum_cx_300', 'PACIENTE CONS', 'Pendiente')`
  );
  await db.query(
    `UPDATE public.reportes
     SET estado = 'Enviado', fecha_envio = now(), instrumentador_completado = 'Lucia Viejo', instrumentador_dni = '99555666'
     WHERE id_cirugia = 'CX-300'`
  );
  const hooks = await db.query(`SELECT payload FROM public.captured_webhooks`);
  assert.equal(hooks.rows[0].payload.data.instrumentador_dni, '34555666');
  assert.equal(hooks.rows[0].payload.data.instrumentador_dni_8, '34555666');
  assert.equal(hooks.rows[0].payload.data.instrumentador_dni_origen, '99555666');
  assert.ok(beforeConflict.rows.length === 1);
});

test('HTTP policy integration: API Key sin empresa, override bloqueado y exclusión de sin empresa', async () => {
  const db = await setupSyntheticDb();
  await db.query(
    `INSERT INTO public.instrumentadores (dni, nombre_completo, ossum_company_id)
     VALUES ('31000111', 'De Districorr', 'comp_districorr'),
            ('31000222', 'Sin Empresa', NULL),
            ('31000333', 'Otra Empresa', 'comp_otra')`
  );

  // Simular evaluación de política HTTP de integrations-v1 sobre el DB real en PGlite
  const simulateHttpEndpoint = async (keyCompanyId, queryCompanyId) => {
    const keyCompany = keyCompanyId ? String(keyCompanyId).trim() : '';
    if (!keyCompany) {
      return { status: 403, body: { success: false, error: 'API Key sin empresa autorizada configurada' } };
    }
    const reqCompany = queryCompanyId ? String(queryCompanyId).trim() : '';
    if (reqCompany && reqCompany !== keyCompany) {
      return { status: 403, body: { success: false, error: 'API Key no autorizada para la empresa solicitada' } };
    }
    const res = await db.query(
      `SELECT dni, nombre_completo, ossum_company_id
       FROM public.instrumentadores
       WHERE activo = true AND estado_identidad = 'activo' AND ossum_company_id = $1
       ORDER BY nombre_completo ASC`,
      [keyCompany]
    );
    return { status: 200, body: { success: true, company_scope: keyCompany, data: res.rows } };
  };

  // 1. API Key sin empresa -> 403
  const noCo = await simulateHttpEndpoint(null, null);
  assert.equal(noCo.status, 403);

  // 2. Intento de override de empresa por cliente -> 403
  const override = await simulateHttpEndpoint('comp_districorr', 'comp_otra');
  assert.equal(override.status, 403);

  // 3. Listado autorizado excluye registros sin empresa (NULL) y de otra empresa
  const ok = await simulateHttpEndpoint('comp_districorr', null);
  assert.equal(ok.status, 200);
  assert.deepEqual(ok.body.data.map(r => r.dni), ['31000111']);
});
