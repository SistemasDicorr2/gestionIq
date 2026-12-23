import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, x-api-key, idempotency-key, content-type",
  "Access-Control-Allow-Methods": "GET, POST, PUT, PATCH, OPTIONS",
};

const APP_BASE_URL = "https://gestion-iq-districorr.vercel.app";
const SYSTEM_LOGISTICA_USER_ID = "552c50a5-b803-4a52-bec1-735d9295c420"; // logistica@districorr.com.ar

const VALID_TIPOS_MOVIMIENTO = new Set([
  "Entrega de cajas",
  "Retiro de cajas",
  "Devolución de implantes",
  "Entrega o retiro de documentación",
  "Traslado interno",
  "Otra gestión",
  "Incidencia",
]);

function jsonResponse(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

// Normalización documental centralizada (compatible con OSSUM COR y PostgreSQL)
const PERSONAL_CUIT_PREFIXES = new Set(["20", "23", "24", "27"]);
const CUIT_WEIGHTS = [5, 4, 3, 2, 7, 6, 5, 4, 3, 2];

function isValidCuitCheckDigit(digits11: string): boolean {
  if (!/^\d{11}$/.test(digits11)) return false;
  let sum = 0;
  for (let i = 0; i < 10; i++) {
    sum += Number(digits11[i]) * CUIT_WEIGHTS[i];
  }
  const mod = 11 - (sum % 11);
  const expected = mod === 11 ? 0 : mod === 10 ? 9 : mod;
  return Number(digits11[10]) === expected;
}

interface NormalizedDocument {
  valid: boolean;
  kind: "dni" | "cuit" | "invalid";
  rawDigits: string;
  dniStorage: string | null;
  dniCanonical8: string | null;
  cuit: string | null;
  cuitValid: boolean | null;
  reason: string | null;
}

function normalizeArDocument(raw: unknown): NormalizedDocument {
  const rawDigits = String(raw ?? "").replace(/\D/g, "");
  if (!rawDigits) {
    return { valid: false, kind: "invalid", rawDigits: "", dniStorage: null, dniCanonical8: null, cuit: null, cuitValid: null, reason: "empty" };
  }
  if (rawDigits.length === 11) {
    const prefix = rawDigits.slice(0, 2);
    if (!PERSONAL_CUIT_PREFIXES.has(prefix)) {
      return { valid: false, kind: "invalid", rawDigits, dniStorage: null, dniCanonical8: null, cuit: rawDigits, cuitValid: false, reason: "unsupported_cuit_prefix" };
    }
    if (!isValidCuitCheckDigit(rawDigits)) {
      return { valid: false, kind: "invalid", rawDigits, dniStorage: null, dniCanonical8: null, cuit: rawDigits, cuitValid: false, reason: "invalid_cuit_check_digit" };
    }
    const middle8 = rawDigits.slice(2, 10);
    const dniStorage = middle8.replace(/^0+/, "") || "0";
    if (dniStorage.length < 7 || dniStorage.length > 8) {
      return { valid: false, kind: "invalid", rawDigits, dniStorage: null, dniCanonical8: null, cuit: rawDigits, cuitValid: true, reason: "invalid_embedded_dni_length" };
    }
    return { valid: true, kind: "cuit", rawDigits, dniStorage, dniCanonical8: middle8, cuit: rawDigits, cuitValid: true, reason: null };
  }
  const stripped = rawDigits.replace(/^0+/, "");
  if (rawDigits.length >= 7 && rawDigits.length <= 8 && stripped.length >= 7 && stripped.length <= 8) {
    return { valid: true, kind: "dni", rawDigits, dniStorage: stripped, dniCanonical8: stripped.padStart(8, "0"), cuit: null, cuitValid: null, reason: null };
  }
  return { valid: false, kind: "invalid", rawDigits, dniStorage: null, dniCanonical8: null, cuit: null, cuitValid: null, reason: "invalid_length" };
}

function normalizeNameForTypoCheck(name: unknown): string {
  return String(name ?? "")
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .toLowerCase()
    .replace(/[^a-z0-9\s]/g, " ")
    .replace(/\s+/g, " ")
    .trim()
    .split(" ")
    .filter(Boolean)
    .sort()
    .join(" ");
}

function hammingDistance(a: string, b: string): number {
  if (a.length !== b.length) return 99;
  let diff = 0;
  for (let i = 0; i < a.length; i++) {
    if (a[i] !== b[i]) diff++;
  }
  return diff;
}

async function sha256Hex(input: string): Promise<string> {
  const bytes = new TextEncoder().encode(input);
  const digest = await crypto.subtle.digest("SHA-256", bytes);
  return Array.from(new Uint8Array(digest))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

function normalizePath(urlStr: string): string {
  const url = new URL(urlStr);
  const path = url.pathname;
  const idx = path.indexOf("/integrations-v1");
  const sub = idx >= 0 ? path.slice(idx + "/integrations-v1".length) : path;
  return sub.replace(/\/+$/, "") || "/";
}

function mapTipoMovimiento(raw: string): string {
  const val = (raw || "").trim();
  if (VALID_TIPOS_MOVIMIENTO.has(val)) return val;
  const lower = val.toLowerCase();
  if (lower.includes("entrega")) return "Entrega de cajas";
  if (lower.includes("retiro")) return "Retiro de cajas";
  if (lower.includes("devoluc")) return "Devolución de implantes";
  if (lower.includes("doc")) return "Entrega o retiro de documentación";
  if (lower.includes("traslado")) return "Traslado interno";
  if (lower.includes("incidencia")) return "Incidencia";
  return "Otra gestión";
}

serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { status: 200, headers: corsHeaders });
  }

  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL") || "";
    const supabaseServiceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
    if (!supabaseUrl || !supabaseServiceKey) {
      return jsonResponse({ success: false, error: "Server credentials missing" }, 500);
    }

    const supabase = createClient(supabaseUrl, supabaseServiceKey);

    // 1. Autenticación S2S vía X-API-Key
    const apiKey = req.headers.get("x-api-key") || "";
    if (!apiKey) {
      return jsonResponse({ success: false, error: "Missing X-API-Key header" }, 401);
    }

    const keyHash = await sha256Hex(apiKey.trim());
    const { data: keyRecord, error: keyErr } = await supabase
      .from("api_integration_keys")
      .select("id, client_name, scopes, active")
      .eq("key_hash", keyHash)
      .eq("active", true)
      .maybeSingle();

    if (keyErr || !keyRecord) {
      return jsonResponse({ success: false, error: "Invalid or inactive API Key" }, 401);
    }

    // Actualizar last_used_at sin bloquear
    supabase
      .from("api_integration_keys")
      .update({ last_used_at: new Date().toISOString() })
      .eq("id", keyRecord.id)
      .then(() => {});

    const routePath = normalizePath(req.url);
    const urlObj = new URL(req.url);

    // 2. Idempotencia para POST
    const idempotencyKey = req.headers.get("idempotency-key")?.trim() || "";
    if (req.method === "POST" && idempotencyKey) {
      const { data: cached } = await supabase
        .from("integration_idempotency_keys")
        .select("response_status, response_body")
        .eq("idempotency_key", idempotencyKey)
        .eq("endpoint", routePath)
        .maybeSingle();

      if (cached) {
        return jsonResponse(cached.response_body, cached.response_status);
      }
    }

    const saveIdempotent = async (status: number, body: unknown) => {
      if (req.method === "POST" && idempotencyKey) {
        await supabase.from("integration_idempotency_keys").upsert({
          idempotency_key: idempotencyKey,
          endpoint: routePath,
          response_status: status,
          response_body: body,
        });
      }
      return jsonResponse(body, status);
    };

    // =========================================================================
    // POST /surgeries — Upsert idempotente por external_id + short_link
    // =========================================================================
    if (req.method === "POST" && routePath === "/surgeries") {
      const body = await req.json().catch(() => null);
      if (!body || !body.external_id || !body.paciente || !body.medico) {
        return jsonResponse(
          { success: false, error: "Campos obligatorios: external_id, paciente, medico" },
          400
        );
      }

      const pacienteTrimmed = String(body.paciente).trim();
      const pacienteUpper = pacienteTrimmed.toUpperCase();
      if (
        !pacienteTrimmed ||
        pacienteUpper === "SIN PACIENTE" ||
        pacienteUpper.includes("D08PATIENT") ||
        pacienteUpper.includes("SYNTHETIC")
      ) {
        return jsonResponse(
          { success: false, error: "Paciente inválido o en borrador (SIN PACIENTE / sintético). No se sincroniza." },
          422
        );
      }

      const fechaCx = body.fecha_cirugia ? String(body.fecha_cirugia).trim() : "";
      if (!/^\d{4}-\d{2}-\d{2}/.test(fechaCx)) {
        return jsonResponse(
          { success: false, error: "fecha_cirugia obligatoria en formato YYYY-MM-DD." },
          422
        );
      }

      const externalId = String(body.external_id).trim();
      const { data: existing } = await supabase
        .from("reportes")
        .select("id, id_cirugia, estado, token")
        .eq("external_id", externalId)
        .maybeSingle();

      let reporteId: number;
      let idCirugia: string;
      let estado: string;
      let statusCode = 200;

      const cleanDni = body.instrumentador_dni
        ? String(body.instrumentador_dni).replace(/\D/g, "") || null
        : null;

      // Separar referencias administrativas de OSSUM hacia info_adicional para no pisar observaciones del instrumentador
      const rawObs = body.observaciones ? String(body.observaciones).trim() : "";
      const rawInfoAdic = (body.info_adicional || body.referencias)
        ? String(body.info_adicional || body.referencias).trim()
        : "";
      const isRefInObs = /^\[Referencias:/i.test(rawObs);
      const finalInfoAdicional = rawInfoAdic || (isRefInObs ? rawObs : null);
      const finalObservaciones = isRefInObs ? null : (rawObs || null);

      if (!existing) {
        // INSERT nuevo: forzar estado = 'Pendiente' (el default SQL es 'pendientes')
        const newToken = crypto.randomUUID();
        const insertPayload: Record<string, unknown> = {
          external_id: externalId,
          paciente: String(body.paciente).trim(),
          medico: String(body.medico).trim(),
          fecha_cirugia: body.fecha_cirugia || null,
          lugar_cirugia: body.lugar_cirugia ? String(body.lugar_cirugia).trim() : null,
          cliente: body.cliente ? String(body.cliente).trim() : null,
          tipo_cirugia: body.tipo_cirugia ? String(body.tipo_cirugia).trim() : null,
          material: body.material ? String(body.material).trim() : null,
          instrumentador: body.instrumentador ? String(body.instrumentador).trim() : null,
          instrumentador_dni: cleanDni,
          representante_ventas: body.representante_ventas ? String(body.representante_ventas).trim() : null,
          info_adicional: finalInfoAdicional,
          observaciones: finalObservaciones,
          estado: "Pendiente",
          estado_pago: "Pendiente",
          token: newToken,
        };

        const { data: inserted, error: insErr } = await supabase
          .from("reportes")
          .insert([insertPayload])
          .select("id, id_cirugia, estado")
          .single();

        if (insErr || !inserted) {
          return jsonResponse({ success: false, error: insErr?.message || "Insert failed" }, 500);
        }

        reporteId = inserted.id;
        idCirugia = inserted.id_cirugia;
        estado = inserted.estado;
        statusCode = 201;
      } else {
        reporteId = existing.id;
        idCirugia = existing.id_cirugia;
        estado = existing.estado;

        // Solo actualizar campos operativos si sigue Pendiente
        if (existing.estado === "Pendiente") {
          const updatePayload: Record<string, unknown> = {
            paciente: String(body.paciente).trim(),
            medico: String(body.medico).trim(),
          };
          if (body.fecha_cirugia !== undefined) updatePayload.fecha_cirugia = body.fecha_cirugia || null;
          if (body.lugar_cirugia !== undefined) updatePayload.lugar_cirugia = body.lugar_cirugia ? String(body.lugar_cirugia).trim() : null;
          if (body.cliente !== undefined) updatePayload.cliente = body.cliente ? String(body.cliente).trim() : null;
          if (body.tipo_cirugia !== undefined) updatePayload.tipo_cirugia = body.tipo_cirugia ? String(body.tipo_cirugia).trim() : null;
          if (body.material !== undefined) updatePayload.material = body.material ? String(body.material).trim() : null;
          if (body.instrumentador !== undefined) updatePayload.instrumentador = body.instrumentador ? String(body.instrumentador).trim() : null;
          if (cleanDni !== null) updatePayload.instrumentador_dni = cleanDni;
          if (body.representante_ventas !== undefined) updatePayload.representante_ventas = body.representante_ventas ? String(body.representante_ventas).trim() : null;
          if (finalInfoAdicional !== null) updatePayload.info_adicional = finalInfoAdicional;
          if (body.observaciones !== undefined && !isRefInObs) updatePayload.observaciones = finalObservaciones;

          await supabase.from("reportes").update(updatePayload).eq("id", reporteId);
        }
      }

      // Asegurar short_link sin regenerar si ya existe
      let shortCode = "";
      const { data: existingLink } = await supabase
        .from("short_links")
        .select("short_code")
        .eq("reporte_id", reporteId)
        .limit(1)
        .maybeSingle();

      if (existingLink?.short_code) {
        shortCode = existingLink.short_code;
      } else {
        const { data: createdCode, error: linkErr } = await supabase.rpc("create_short_link", {
          p_reporte_id: reporteId,
        });
        if (!linkErr && createdCode) {
          shortCode = String(createdCode);
        }
      }

      const respBody = {
        success: true,
        data: {
          reporte_id: reporteId,
          id_cirugia: idCirugia,
          estado,
          short_url: shortCode ? `${APP_BASE_URL}/f/${shortCode}` : null,
        },
      };

      return await saveIdempotent(statusCode, respBody);
    }

    // =========================================================================
    // POST /logistics/events — Registra entrega/retiro desde OSSUM COR
    // =========================================================================
    if (req.method === "POST" && routePath === "/logistics/events") {
      const body = await req.json().catch(() => null);
      if (!body || (!body.external_id && !body.reporte_id) || !body.ossum_movement_id || !body.tipo_movimiento) {
        return jsonResponse(
          { success: false, error: "Campos obligatorios: (external_id o reporte_id), ossum_movement_id, tipo_movimiento" },
          400
        );
      }

      const ossumMovementId = String(body.ossum_movement_id).trim();
      const { data: dupMov } = await supabase
        .from("logistica_informe_movimientos")
        .select("id, informe_id, reporte_id")
        .eq("ossum_movement_id", ossumMovementId)
        .maybeSingle();

      if (dupMov) {
        return await saveIdempotent(200, { success: true, duplicated: true, data: dupMov });
      }

      let repQuery = supabase
        .from("reportes")
        .select("id, id_cirugia, cliente, paciente, medico, lugar_cirugia, fecha_cirugia");

      if (body.external_id) {
        repQuery = repQuery.eq("external_id", String(body.external_id).trim());
      } else {
        repQuery = repQuery.eq("id", Number(body.reporte_id));
      }

      const { data: rep } = await repQuery.maybeSingle();

      if (!rep) {
        return jsonResponse({ success: false, error: "Cirugía no encontrada para external_id/reporte_id" }, 404);
      }

      const fechaStr = (body.occurred_at ? String(body.occurred_at) : new Date().toISOString()).slice(0, 10);

      // Resolver operador responsable por email si OSSUM lo envía; fallback al usuario sistema de logística
      let targetUserId = SYSTEM_LOGISTICA_USER_ID;
      let resolvedZona = body.zona ? String(body.zona).trim() : "OSSUM Sync";
      const reqEmail = body.responsable_email ? String(body.responsable_email).trim().toLowerCase() : "";

      if (reqEmail) {
        const { data: usersPage } = await supabase.auth.admin.listUsers({ page: 1, perPage: 200 });
        const matched = usersPage?.users?.find((u) => (u.email || "").toLowerCase() === reqEmail);
        if (matched) {
          targetUserId = matched.id;
          if (!body.zona && matched.user_metadata?.zona) {
            resolvedZona = String(matched.user_metadata.zona);
          }
        }
      }

      // Buscar borrador abierto para esa fecha y operador (o crear uno nuevo en estado 'borrador' para revisión y envío por correo)
      let { data: informe } = await supabase
        .from("logistica_informes_diarios")
        .select("id")
        .eq("fecha", fechaStr)
        .eq("responsable_user_id", targetUserId)
        .eq("estado", "borrador")
        .order("created_at", { ascending: false })
        .limit(1)
        .maybeSingle();

      if (!informe) {
        const { data: createdInf, error: infErr } = await supabase
          .from("logistica_informes_diarios")
          .insert([{
            fecha: fechaStr,
            responsable_user_id: targetUserId,
            responsable_nombre: body.responsable_nombre || "OSSUM COR",
            zona: resolvedZona,
            estado: "borrador",
          }])
          .select("id")
          .single();

        if (infErr || !createdInf) {
          return jsonResponse({ success: false, error: infErr?.message || "No se pudo crear informe" }, 500);
        }
        informe = createdInf;
      }

      const tipoMov = mapTipoMovimiento(String(body.tipo_movimiento));
      const { data: mov, error: movErr } = await supabase
        .from("logistica_informe_movimientos")
        .insert([{
          informe_id: informe.id,
          reporte_id: rep.id,
          ossum_movement_id: ossumMovementId,
          id_cirugia_snapshot: rep.id_cirugia,
          cliente_snapshot: rep.cliente,
          paciente_snapshot: rep.paciente,
          medico_snapshot: rep.medico,
          institucion_snapshot: rep.lugar_cirugia,
          fecha_cirugia_snapshot: rep.fecha_cirugia,
          tipo_movimiento: tipoMov,
          destino: body.destino || rep.lugar_cirugia || null,
          cantidad_cajas: Math.max(0, Number(body.cantidad_cajas || 0)),
          cantidad_bultos: Math.max(0, Number(body.cantidad_bultos || 0)),
          observaciones: body.observaciones || null,
        }])
        .select("id, informe_id, reporte_id, tipo_movimiento")
        .single();

      if (movErr) {
        return jsonResponse({ success: false, error: movErr.message }, 500);
      }

      return await saveIdempotent(201, { success: true, data: mov });
    }

    // =========================================================================
    // GET /logistics/shipments?pending_retiro=true
    // =========================================================================
    if (req.method === "GET" && routePath === "/logistics/shipments") {
      const pendingRetiro = urlObj.searchParams.get("pending_retiro") === "true";

      const { data: entregas, error: entErr } = await supabase
        .from("logistica_informe_movimientos")
        .select("reporte_id, created_at")
        .eq("tipo_movimiento", "Entrega de cajas")
        .not("reporte_id", "is", null)
        .order("created_at", { ascending: false })
        .limit(300);

      if (entErr) {
        return jsonResponse({ success: false, error: entErr.message }, 500);
      }

      const reporteIds = Array.from(new Set((entregas || []).map((e) => e.reporte_id).filter(Boolean)));
      if (reporteIds.length === 0) {
        return jsonResponse({ success: true, data: [] });
      }

      let pendingIds = reporteIds;
      if (pendingRetiro) {
        const [{ data: retiros }, { data: controles }] = await Promise.all([
          supabase
            .from("logistica_informe_movimientos")
            .select("reporte_id")
            .in("reporte_id", reporteIds)
            .in("tipo_movimiento", ["Retiro de cajas", "Traslado interno"]),
          supabase
            .from("logistica_controles")
            .select("cirugia_id")
            .in("cirugia_id", reporteIds),
        ]);

        const closedSet = new Set<number>([
          ...(retiros || []).map((r) => r.reporte_id),
          ...(controles || []).map((c) => c.cirugia_id),
        ]);
        pendingIds = reporteIds.filter((id) => !closedSet.has(id));
      }

      if (pendingIds.length === 0) {
        return jsonResponse({ success: true, data: [] });
      }

      const { data: reps, error: repsErr } = await supabase
        .from("reportes")
        .select("id, id_cirugia, external_id, paciente, medico, lugar_cirugia, cliente, fecha_cirugia")
        .in("id", pendingIds)
        .order("fecha_cirugia", { ascending: false });

      if (repsErr) {
        return jsonResponse({ success: false, error: repsErr.message }, 500);
      }

      const formatted = (reps || []).map((r) => ({
        reporte_id: r.id,
        id_cirugia: r.id_cirugia,
        external_id: r.external_id,
        paciente: r.paciente,
        medico: r.medico,
        lugar_cirugia: r.lugar_cirugia,
        cliente: r.cliente,
        fecha_cirugia: r.fecha_cirugia,
      }));

      return jsonResponse({ success: true, data: formatted });
    }

    // =========================================================================
    // GET /surgeries y GET /surgeries/:id
    // =========================================================================
    if (req.method === "GET" && routePath === "/surgeries") {
      const unlinked = urlObj.searchParams.get("unlinked") === "true";
      const fromDate = urlObj.searchParams.get("from")?.trim() || "";
      const defaultLimit = unlinked ? 100 : 50;
      const limit = Math.min(200, Math.max(1, Number(urlObj.searchParams.get("limit") || defaultLimit)));
      const updatedSince = urlObj.searchParams.get("updated_since");
      const externalId = urlObj.searchParams.get("external_id");

      let query = supabase
        .from("reportes")
        .select("id, id_cirugia, external_id, paciente, medico, fecha_cirugia, lugar_cirugia, cliente, estado, fecha_envio, instrumentador, instrumentador_completado, instrumentador_dni, set_completo, informe_faltante, consumo_realizado, observaciones, url_firma, created_at, updated_at")
        .order(unlinked ? "id" : "updated_at", { ascending: false })
        .limit(limit);

      if (unlinked) query = query.is("external_id", null);
      if (fromDate && /^\d{4}-\d{2}-\d{2}$/.test(fromDate)) {
        query = query.or(`fecha_cirugia.gte.${fromDate},created_at.gte.${fromDate}T00:00:00Z`);
      }
      if (updatedSince) query = query.gte("updated_at", updatedSince);
      if (externalId) query = query.eq("external_id", externalId);

      const { data, error } = await query;
      if (error) return jsonResponse({ success: false, error: error.message }, 500);
      const formatted = (data || []).map((r) => ({ reporte_id: r.id, ...r }));
      return jsonResponse({ success: true, data: formatted });
    }

    if (req.method === "GET" && routePath.startsWith("/surgeries/")) {
      const r2PublicBase = (Deno.env.get("R2_PUBLIC_URL") || "").replace(/\/+$/, "");
      const subPath = routePath.slice("/surgeries/".length);
      const isEvidencesEndpoint = subPath.endsWith("/evidences");
      const rawIdParam = isEvidencesEndpoint ? subPath.slice(0, -"/evidences".length) : subPath;
      const idParam = decodeURIComponent(rawIdParam);

      let query = supabase
        .from("reportes")
        .select("id, id_cirugia, external_id, paciente, medico, fecha_cirugia, lugar_cirugia, cliente, estado, fecha_envio, instrumentador_completado, instrumentador_dni, set_completo, informe_faltante, consumo_realizado, observaciones, info_adicional, url_firma, updated_at");

      if (idParam.startsWith("ext:")) {
        query = query.eq("external_id", idParam.slice(4));
      } else if (idParam.startsWith("CX-")) {
        query = query.eq("id_cirugia", idParam);
      } else {
        query = query.eq("id", Number(idParam));
      }

      const { data, error } = await query.maybeSingle();
      if (error) return jsonResponse({ success: false, error: error.message }, 500);
      if (!data) return jsonResponse({ success: false, error: "Not found" }, 404);

      // Consultar evidencias R2 y separar estrictamente Instrumentadores vs Consumo (Logística Interna)
      const { data: evRows, error: evErr } = await supabase
        .from("reporte_evidencias")
        .select("id, area, logistica_control_id, object_key, file_name, content_type, size_bytes, created_at")
        .eq("reporte_id", data.id)
        .order("created_at", { ascending: true });

      if (evErr) return jsonResponse({ success: false, error: evErr.message }, 500);

      const controlIds = Array.from(
        new Set((evRows || []).map((e) => e.logistica_control_id).filter(Boolean))
      );
      const controlMap = new Map<number, { estado: string | null; observaciones: string | null; fecha_retiro: string | null }>();
      if (controlIds.length > 0) {
        const { data: ctrlRows } = await supabase
          .from("logistica_controles")
          .select("id, estado, observaciones, fecha_retiro")
          .in("id", controlIds);
        (ctrlRows || []).forEach((c) => controlMap.set(c.id, c));
      }

      const instrumentadores: Record<string, unknown>[] = [];
      const consumoLogistica: Record<string, unknown>[] = [];

      for (const ev of evRows || []) {
        const areaNorm = (ev.area || (ev.logistica_control_id ? "logistica" : "instrumentadores")).toLowerCase().trim();
        const isLogistica = areaNorm === "logistica" || Boolean(ev.logistica_control_id);
        const ctrl = ev.logistica_control_id ? controlMap.get(ev.logistica_control_id) : undefined;
        const cleanKey = String(ev.object_key || "").replace(/^\/+/, "");
        const item = {
          id: ev.id,
          area: isLogistica ? "logistica" : "instrumentadores",
          category: isLogistica ? "consumo_logistica" : "instrumentadores",
          logistica_control_id: ev.logistica_control_id || null,
          control_estado: ctrl?.estado ?? null,
          control_observaciones: ctrl?.observaciones ?? null,
          control_fecha_retiro: ctrl?.fecha_retiro ?? null,
          object_key: ev.object_key,
          file_name: ev.file_name,
          content_type: ev.content_type,
          size_bytes: ev.size_bytes,
          url: r2PublicBase && cleanKey ? `${r2PublicBase}/${cleanKey}` : null,
          created_at: ev.created_at,
        };
        if (isLogistica) {
          consumoLogistica.push(item);
        } else {
          instrumentadores.push(item);
        }
      }

      const areaFilter = urlObj.searchParams.get("area")?.toLowerCase().trim();
      const evidences = {
        instrumentadores: areaFilter === "logistica" ? [] : instrumentadores,
        consumo_logistica: areaFilter === "instrumentadores" ? [] : consumoLogistica,
      };

      if (isEvidencesEndpoint) {
        return jsonResponse({
          success: true,
          data: {
            reporte_id: data.id,
            id_cirugia: data.id_cirugia,
            external_id: data.external_id,
            evidences,
          },
        });
      }

      return jsonResponse({ success: true, data: { ...data, evidences } });
    }

    // =========================================================================
    // PATCH /surgeries/:id/link — Vincular cirugía previa (external_id NULL) con OSSUM
    // =========================================================================
    if (req.method === "PATCH" && routePath.startsWith("/surgeries/") && routePath.endsWith("/link")) {
      const rawIdParam = routePath.slice("/surgeries/".length, -"/link".length);
      const idParam = decodeURIComponent(rawIdParam);
      const body = await req.json().catch(() => null);

      const newExternalId = body?.external_id ? String(body.external_id).trim() : "";
      if (!newExternalId) {
        return jsonResponse({ success: false, error: "Campo obligatorio: external_id" }, 400);
      }

      let findQuery = supabase
        .from("reportes")
        .select("id, id_cirugia, external_id, estado");

      if (idParam.startsWith("CX-")) {
        findQuery = findQuery.eq("id_cirugia", idParam);
      } else {
        findQuery = findQuery.eq("id", Number(idParam));
      }

      const { data: target, error: findErr } = await findQuery.maybeSingle();
      if (findErr) return jsonResponse({ success: false, error: findErr.message }, 500);
      if (!target) return jsonResponse({ success: false, error: "Cirugía no encontrada" }, 404);

      if (target.external_id && target.external_id !== newExternalId) {
        return jsonResponse(
          { success: false, error: `La cirugía ya está vinculada a otro external_id (${target.external_id})` },
          409
        );
      }

      if (!target.external_id) {
        const { data: conflictRow } = await supabase
          .from("reportes")
          .select("id, id_cirugia")
          .eq("external_id", newExternalId)
          .neq("id", target.id)
          .maybeSingle();

        if (conflictRow) {
          return jsonResponse(
            { success: false, error: `El external_id ${newExternalId} ya pertenece a ${conflictRow.id_cirugia}` },
            409
          );
        }

        const { error: updErr } = await supabase
          .from("reportes")
          .update({ external_id: newExternalId })
          .eq("id", target.id);

        if (updErr) return jsonResponse({ success: false, error: updErr.message }, 500);
      }

      let shortCode = "";
      const { data: existingLink } = await supabase
        .from("short_links")
        .select("short_code")
        .eq("reporte_id", target.id)
        .limit(1)
        .maybeSingle();

      if (existingLink?.short_code) {
        shortCode = existingLink.short_code;
      } else {
        const { data: createdCode, error: linkErr } = await supabase.rpc("create_short_link", {
          p_reporte_id: target.id,
        });
        if (!linkErr && createdCode) shortCode = String(createdCode);
      }

      return jsonResponse({
        success: true,
        data: {
          reporte_id: target.id,
          id_cirugia: target.id_cirugia,
          external_id: newExternalId,
          estado: target.estado,
          short_url: shortCode ? `${APP_BASE_URL}/f/${shortCode}` : null,
        },
      });
    }

    // =========================================================================
    // PATCH /surgeries/:id y POST /surgeries/:id/billing (Nivel 5 Bidireccional)
    // =========================================================================
    if (
      (req.method === "PATCH" && routePath.startsWith("/surgeries/")) ||
      (req.method === "POST" && routePath.startsWith("/surgeries/") && routePath.endsWith("/billing"))
    ) {
      const isBillingOnly = routePath.endsWith("/billing");
      const rawIdParam = isBillingOnly
        ? routePath.slice("/surgeries/".length, -"/billing".length)
        : routePath.slice("/surgeries/".length);
      const idParam = decodeURIComponent(rawIdParam);
      const body = await req.json().catch(() => null);

      if (!body || typeof body !== "object") {
        return jsonResponse({ success: false, error: "JSON body inválido" }, 400);
      }

      let findQuery = supabase
        .from("reportes")
        .select("id, id_cirugia, external_id, paciente, medico, fecha_cirugia, lugar_cirugia, estado, instrumentador_dni, instrumentador");

      if (idParam.startsWith("ext:")) {
        findQuery = findQuery.eq("external_id", idParam.slice(4));
      } else if (idParam.startsWith("CX-")) {
        findQuery = findQuery.eq("id_cirugia", idParam);
      } else {
        findQuery = findQuery.eq("id", Number(idParam));
      }

      const { data: current, error: findErr } = await findQuery.maybeSingle();
      if (findErr) return jsonResponse({ success: false, error: findErr.message }, 500);
      if (!current) return jsonResponse({ success: false, error: "Cirugía no encontrada" }, 404);

      const updateFields: Record<string, unknown> = {};

      // Campos de facturación OSSUM (permitidos en cualquier estado)
      if (body.ossum_billing_status !== undefined) {
        updateFields.ossum_billing_status = body.ossum_billing_status ? String(body.ossum_billing_status).toLowerCase().trim() : null;
      }
      if (body.ossum_billed_amount !== undefined) {
        updateFields.ossum_billed_amount = body.ossum_billed_amount !== null ? Number(body.ossum_billed_amount) : null;
      }
      if (body.ossum_invoice_number !== undefined) {
        updateFields.ossum_invoice_number = body.ossum_invoice_number ? String(body.ossum_invoice_number).trim() : null;
      }
      if (body.ossum_billed_at !== undefined) {
        updateFields.ossum_billed_at = body.ossum_billed_at || null;
      }

      let isCancelled = false;
      let isRescheduled = false;

      // Campos operativos bidireccionales (solo si no es /billing y sigue Pendiente)
      if (!isBillingOnly && current.estado === "Pendiente") {
        if (body.estado === "Expirado") {
          updateFields.estado = "Expirado";
          isCancelled = true;
        }
        if (body.fecha_cirugia !== undefined && body.fecha_cirugia !== current.fecha_cirugia) {
          updateFields.fecha_cirugia = body.fecha_cirugia || null;
          isRescheduled = true;
        }
        if (body.lugar_cirugia !== undefined && body.lugar_cirugia !== current.lugar_cirugia) {
          updateFields.lugar_cirugia = body.lugar_cirugia ? String(body.lugar_cirugia).trim() : null;
          isRescheduled = true;
        }
        if (body.medico !== undefined) updateFields.medico = String(body.medico).trim();
        if (body.paciente !== undefined) updateFields.paciente = String(body.paciente).trim();
        if (body.material !== undefined) updateFields.material = body.material ? String(body.material).trim() : null;
        if (body.instrumentador !== undefined) updateFields.instrumentador = body.instrumentador ? String(body.instrumentador).trim() : null;
        if (body.instrumentador_dni !== undefined) {
          updateFields.instrumentador_dni = body.instrumentador_dni ? String(body.instrumentador_dni).replace(/\D/g, "") || null : null;
        }
      }

      if (Object.keys(updateFields).length > 0) {
        const { error: updErr } = await supabase
          .from("reportes")
          .update(updateFields)
          .eq("id", current.id);
        if (updErr) return jsonResponse({ success: false, error: updErr.message }, 500);
      }

      // Notificar al instrumentador asignado por Push + Email si se canceló o reprogramó
      const targetDni = String(updateFields.instrumentador_dni ?? current.instrumentador_dni ?? "").replace(/\D/g, "");
      let notified = false;
      if ((isCancelled || isRescheduled) && targetDni) {
        const title = isCancelled
          ? `Cirugía cancelada (${current.id_cirugia})`
          : `Cirugía reprogramada (${current.id_cirugia})`;
        const nuevaFecha = String(updateFields.fecha_cirugia ?? current.fecha_cirugia ?? "");
        const nuevoLugar = String(updateFields.lugar_cirugia ?? current.lugar_cirugia ?? "");
        const bodyMsg = isCancelled
          ? `La cirugía de ${current.paciente} fue cancelada desde coordinación.`
          : `Se actualizó la cirugía de ${current.paciente}: ${nuevaFecha}${nuevoLugar ? ` · ${nuevoLugar}` : ""}.`;

        // Web Push (no bloqueante)
        fetch(`${supabaseUrl}/functions/v1/enviar-notificacion-push`, {
          method: "POST",
          headers: {
            Authorization: `Bearer ${supabaseServiceKey}`,
            "Content-Type": "application/json",
          },
          body: JSON.stringify({
            dni: targetDni,
            title,
            body: bodyMsg,
            url: `${APP_BASE_URL}/ficha/${current.id}`,
          }),
        }).catch(() => {});

        // Email transaccional si el instrumentador tiene correo registrado
        const { data: instRow } = await supabase
          .from("instrumentadores")
          .select("email, nombre_completo")
          .eq("dni", targetDni)
          .maybeSingle();

        if (instRow?.email && instRow.email.includes("@")) {
          fetch(`${supabaseUrl}/functions/v1/send-email`, {
            method: "POST",
            headers: {
              Authorization: `Bearer ${supabaseServiceKey}`,
              "Content-Type": "application/json",
            },
            body: JSON.stringify({
              to: instRow.email,
              type: "transactional",
              dni: targetDni,
              subject: `${title} — ${current.paciente}`,
              html: `<p>Hola ${instRow.nombre_completo || ""},</p><p>${bodyMsg}</p><p>Districorr · Gestión IQ</p>`,
            }),
          }).catch(() => {});
        }
        notified = true;
      }

      return jsonResponse({
        success: true,
        data: {
          reporte_id: current.id,
          id_cirugia: current.id_cirugia,
          updated_fields: Object.keys(updateFields),
          notified_instrumentador: notified,
        },
      });
    }

    // =========================================================================
    // GET /instrumentadores — Listado vigente de activos (excluye inactivos/consolidados/pendientes)
    // =========================================================================
    if (req.method === "GET" && routePath === "/instrumentadores") {
      const companyId = urlObj.searchParams.get("company_id")?.trim() || "";
      let query = supabase
        .from("instrumentadores")
        .select("id, dni, nombre_completo, email, telefono, lugar_trabajo, cuil, banco, cbu, alias_bancario, ossum_contact_id, ossum_company_id, created_at, updated_at")
        .eq("activo", true)
        .eq("estado_identidad", "activo")
        .order("nombre_completo", { ascending: true });

      if (companyId) {
        query = query.or(`ossum_company_id.eq.${companyId},ossum_company_id.is.null`);
      }

      const { data, error } = await query;
      if (error) return jsonResponse({ success: false, error: error.message }, 500);
      return jsonResponse({ success: true, data: data || [] });
    }

    // =========================================================================
    // GET /instrumentadores/sync-status — Desactivaciones y consolidaciones verificadas
    // =========================================================================
    if (req.method === "GET" && routePath === "/instrumentadores/sync-status") {
      const { data, error } = await supabase
        .from("instrumentadores")
        .select("id, dni, nombre_completo, activo, estado_identidad, merged_into_dni, merged_into_id, desactivado_at, motivo_desactivacion, ossum_contact_id, ossum_company_id, updated_at")
        .neq("estado_identidad", "activo")
        .order("updated_at", { ascending: false });

      if (error) return jsonResponse({ success: false, error: error.message }, 500);
      return jsonResponse({ success: true, data: data || [] });
    }

    // =========================================================================
    // GET /instrumentadores/audit-dry-run — Auditoría read-only de identidades
    // =========================================================================
    if (req.method === "GET" && routePath === "/instrumentadores/audit-dry-run") {
      const { data: rows, error } = await supabase
        .from("instrumentadores")
        .select("id, dni, nombre_completo, email, cuil, cbu, activo, estado_identidad, merged_into_dni, ossum_contact_id, created_at")
        .order("created_at", { ascending: true });

      if (error) return jsonResponse({ success: false, error: error.message }, 500);

      const all = rows || [];
      let activos = 0;
      let inactivos = 0;
      let consolidados = 0;
      let pendientesRevision = 0;

      const byCanonical8 = new Map<string, typeof all>();
      const equivalenciasDniCuil: Record<string, unknown>[] = [];
      const conflictosDocumentales: Record<string, unknown>[] = [];
      const posiblesErroresTipeo: Record<string, unknown>[] = [];
      const registrosRevision: Record<string, unknown>[] = [];

      for (const r of all) {
        const est = r.estado_identidad || (r.activo === false ? "inactivo" : "activo");
        if (est === "activo" && r.activo !== false) activos++;
        else if (est === "consolidado") consolidados++;
        else if (est === "pendiente_revision") {
          pendientesRevision++;
          registrosRevision.push({ id: r.id, dni: r.dni, nombre_completo: r.nombre_completo, motivo: "estado_pendiente_revision" });
        } else inactivos++;

        const normDni = normalizeArDocument(r.dni);
        if (!normDni.valid) {
          conflictosDocumentales.push({ id: r.id, dni: r.dni, motivo: normDni.reason || "dni_invalido" });
        } else if (normDni.dniCanonical8) {
          const arr = byCanonical8.get(normDni.dniCanonical8) || [];
          arr.push(r);
          byCanonical8.set(normDni.dniCanonical8, arr);
        }

        if (r.cuil) {
          const normCuil = normalizeArDocument(r.cuil);
          if (!normCuil.valid) {
            conflictosDocumentales.push({ id: r.id, dni: r.dni, cuil: r.cuil, motivo: normCuil.reason || "cuil_invalido" });
          } else if (normDni.valid && normCuil.dniCanonical8 === normDni.dniCanonical8) {
            equivalenciasDniCuil.push({ id: r.id, dni: r.dni, cuil: r.cuil, dni_canonical_8: normDni.dniCanonical8 });
          } else if (normDni.valid && normCuil.dniCanonical8 !== normDni.dniCanonical8) {
            conflictosDocumentales.push({
              id: r.id,
              dni: r.dni,
              cuil: r.cuil,
              motivo: "dni_y_cuil_no_coinciden",
            });
          }
        }
      }

      const dniDuplicados: Record<string, unknown>[] = [];
      for (const [canon8, group] of byCanonical8.entries()) {
        if (group.length > 1) {
          dniDuplicados.push({
            dni_canonical_8: canon8,
            cantidad: group.length,
            dnis: group.map((g) => g.dni),
          });
        }
      }

      // Detectar posibles errores de tipeo (distancia de 1 dígito + mismo nombre normalizado)
      const activeWithCanon = all
        .map((r) => ({ row: r, norm: normalizeArDocument(r.dni), normName: normalizeNameForTypoCheck(r.nombre_completo) }))
        .filter((x) => x.norm.valid && x.norm.dniCanonical8 && x.normName);

      for (let i = 0; i < activeWithCanon.length; i++) {
        for (let j = i + 1; j < activeWithCanon.length; j++) {
          const a = activeWithCanon[i];
          const b = activeWithCanon[j];
          if (a.norm.dniCanonical8 !== b.norm.dniCanonical8 &&
              a.normName === b.normName &&
              hammingDistance(a.norm.dniCanonical8!, b.norm.dniCanonical8!) === 1) {
            posiblesErroresTipeo.push({
              nombre_normalizado: a.normName,
              dni_a: a.row.dni,
              dni_b: b.row.dni,
            });
          }
        }
      }

      return jsonResponse({
        success: true,
        dry_run: true,
        summary: {
          total_instrumentadores: all.length,
          activos,
          inactivos,
          consolidados,
          pendientes_revision: pendientesRevision,
          dni_duplicados: dniDuplicados.length,
          equivalencias_dni_cuil: equivalenciasDniCuil.length,
          conflictos_documentales: conflictosDocumentales.length,
          posibles_errores_tipeo: posiblesErroresTipeo.length,
          registros_pendientes_revision: registrosRevision.length,
          fichas_excluidas_ossum: inactivos + consolidados + pendientesRevision,
        },
        details: {
          dni_duplicados: dniDuplicados,
          equivalencias_dni_cuil: equivalenciasDniCuil.slice(0, 50),
          conflictos_documentales: conflictosDocumentales,
          posibles_errores_tipeo: posiblesErroresTipeo,
          registros_pendientes_revision: registrosRevision,
        },
      });
    }

    // =========================================================================
    // POST /instrumentadores/sync — Sincronización fill_missing con resolución documental
    // =========================================================================
    if (req.method === "POST" && routePath === "/instrumentadores/sync") {
      const body = await req.json().catch(() => null);
      const rawItems = Array.isArray(body)
        ? body
        : Array.isArray(body?.items)
          ? body.items
          : body && typeof body === "object" && body.dni !== undefined
            ? [body]
            : null;

      if (!rawItems) {
        return jsonResponse(
          { success: false, error: "Body inválido: se esperaba un objeto, arreglo o { items: [] }" },
          400
        );
      }

      const SYNC_FIELDS = [
        "nombre_completo",
        "email",
        "telefono",
        "lugar_trabajo",
        "cuil",
        "banco",
        "cbu",
        "alias_bancario",
      ] as const;

      const cleanStr = (val: unknown): string =>
        val === null || val === undefined ? "" : String(val).trim();
      const isEmpty = (val: unknown): boolean => cleanStr(val) === "";

      const { data: allRows, error: fetchErr } = await supabase
        .from("instrumentadores")
        .select("id, dni, nombre_completo, email, telefono, lugar_trabajo, cuil, banco, cbu, alias_bancario, activo, estado_identidad, merged_into_dni, ossum_contact_id");

      if (fetchErr) return jsonResponse({ success: false, error: fetchErr.message }, 500);

      const byDniExact = new Map<string, Record<string, unknown>>();
      const byCanonical8 = new Map<string, Record<string, unknown>[]>();
      const byOssumContact = new Map<string, Record<string, unknown>>();

      const indexRow = (row: Record<string, unknown>) => {
        const dniKey = String(row.dni);
        byDniExact.set(dniKey, row);
        if (row.ossum_contact_id) byOssumContact.set(String(row.ossum_contact_id), row);

        const normDni = normalizeArDocument(row.dni);
        if (normDni.valid && normDni.dniCanonical8) {
          const list = byCanonical8.get(normDni.dniCanonical8) || [];
          list.push(row);
          byCanonical8.set(normDni.dniCanonical8, list);
        }
        if (row.cuil) {
          const normCuil = normalizeArDocument(row.cuil);
          if (normCuil.valid && normCuil.dniCanonical8 && normCuil.dniCanonical8 !== normDni.dniCanonical8) {
            const list = byCanonical8.get(normCuil.dniCanonical8) || [];
            list.push(row);
            byCanonical8.set(normCuil.dniCanonical8, list);
          }
        }
      };

      for (const row of allRows || []) indexRow(row);

      let created = 0;
      let updated = 0;
      let skipped = 0;
      let skippedInactive = 0;
      let conflicts = 0;

      for (const item of rawItems) {
        if (!item || typeof item !== "object") {
          skipped++;
          continue;
        }

        const rec = item as Record<string, unknown>;
        const normDni = normalizeArDocument(rec.dni);
        const normCuil = rec.cuil ? normalizeArDocument(rec.cuil) : null;

        if (!normDni.valid || !normDni.dniCanonical8 || !normDni.dniStorage) {
          conflicts++;
          continue;
        }

        if (normCuil && (!normCuil.valid || normCuil.dniCanonical8 !== normDni.dniCanonical8)) {
          conflicts++;
          continue;
        }

        // 1. Verificar vinculación previa por ossum_contact_id
        const ossumId = cleanStr(rec.ossum_contact_id);
        let matched: Record<string, unknown> | undefined = ossumId ? byOssumContact.get(ossumId) : undefined;

        // 2. Buscar documentos equivalentes por dniCanonical8
        if (!matched) {
          const candidates = byCanonical8.get(normDni.dniCanonical8) || [];
          if (candidates.length > 1) {
            conflicts++;
            continue;
          }
          matched = candidates[0];
        }

        // 3. Seguir consolidación si aplica (hasta 10 saltos)
        if (matched && matched.estado_identidad === "consolidado" && matched.merged_into_dni) {
          let hops = 0;
          let curr: Record<string, unknown> | undefined = matched;
          while (curr && curr.estado_identidad === "consolidado" && curr.merged_into_dni && hops < 10) {
            hops++;
            curr = byDniExact.get(String(curr.merged_into_dni));
          }
          matched = curr;
        }

        if (matched) {
          // 4. Nunca reactivar automáticamente registros inactivos o pendientes de revisión
          const estado = String(matched.estado_identidad || (matched.activo === false ? "inactivo" : "activo"));
          if (estado !== "activo" || matched.activo === false) {
            skippedInactive++;
            continue;
          }

          const patch: Record<string, string> = {};
          for (const field of SYNC_FIELDS) {
            const incoming = cleanStr(rec[field]);
            if (incoming && isEmpty(matched[field])) {
              patch[field] = incoming;
            }
          }
          if (ossumId && isEmpty(matched.ossum_contact_id)) {
            patch.ossum_contact_id = ossumId;
          }

          if (Object.keys(patch).length > 0) {
            const { error: updErr } = await supabase
              .from("instrumentadores")
              .update(patch)
              .eq("dni", matched.dni);
            if (updErr) return jsonResponse({ success: false, error: updErr.message }, 500);
            Object.assign(matched, patch);
            updated++;
          } else {
            skipped++;
          }
        } else {
          // 5. Crear únicamente si realmente falta el instrumentador
          const nombre = cleanStr(rec.nombre_completo);
          if (!nombre) {
            skipped++;
            continue;
          }

          const newRow: Record<string, unknown> = {
            dni: normDni.dniStorage,
            nombre_completo: nombre,
            activo: true,
            estado_identidad: "activo",
            origen_registro: "ossum_cor",
          };
          if (ossumId) newRow.ossum_contact_id = ossumId;
          if (normDni.cuit && !rec.cuil) newRow.cuil = normDni.cuit;
          for (const field of SYNC_FIELDS) {
            if (field === "nombre_completo") continue;
            const incoming = cleanStr(rec[field]);
            if (incoming) newRow[field] = incoming;
          }

          const { data: insertedRow, error: insErr } = await supabase
            .from("instrumentadores")
            .insert(newRow)
            .select("id, dni, nombre_completo, email, telefono, lugar_trabajo, cuil, banco, cbu, alias_bancario, activo, estado_identidad, merged_into_dni, ossum_contact_id")
            .single();
          if (insErr) return jsonResponse({ success: false, error: insErr.message }, 500);
          if (insertedRow) indexRow(insertedRow);
          created++;
        }
      }

      return await saveIdempotent(200, {
        success: true,
        created,
        updated,
        skipped,
        skipped_inactive: skippedInactive,
        conflicts,
      });
    }

    return jsonResponse({ success: false, error: `Route not found: ${req.method} ${routePath}` }, 404);
  } catch (err: unknown) {
    const message = err instanceof Error ? err.message : String(err);
    return jsonResponse({ success: false, error: message }, 500);
  }
});
