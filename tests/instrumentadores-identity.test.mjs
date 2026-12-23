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

  // 1. DNI existente
  const r1 = await db.query(`SELECT public.consultar_instrumentador_por_dni('32.704.238') AS res`);
  assert.equal(r1.rows[0].res.status, 'found');
  assert.equal(r1.rows[0].res.found, true);
  assert.equal(r1.rows[0].res.instrumentador.nombre_completo, 'Camila Gomez');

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
  assert.equal(resCons.rows[0].res.consolidated_from_dni, '99681347');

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
