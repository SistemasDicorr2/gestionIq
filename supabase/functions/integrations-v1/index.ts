import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, x-api-key, idempotency-key, content-type",
  "Access-Control-Allow-Methods": "GET, POST, PUT, OPTIONS",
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
          observaciones: body.observaciones ? String(body.observaciones).trim() : null,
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
          if (body.observaciones !== undefined) updatePayload.observaciones = body.observaciones ? String(body.observaciones).trim() : null;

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
      if (!body || !body.external_id || !body.ossum_movement_id || !body.tipo_movimiento) {
        return jsonResponse(
          { success: false, error: "Campos obligatorios: external_id, ossum_movement_id, tipo_movimiento" },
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

      const { data: rep } = await supabase
        .from("reportes")
        .select("id, id_cirugia, cliente, paciente, medico, lugar_cirugia, fecha_cirugia")
        .eq("external_id", String(body.external_id).trim())
        .maybeSingle();

      if (!rep) {
        return jsonResponse({ success: false, error: "Cirugía no encontrada para external_id" }, 404);
      }

      const fechaStr = (body.occurred_at ? String(body.occurred_at) : new Date().toISOString()).slice(0, 10);

      // Buscar o crear cabecera diaria para el usuario sistema de logística
      let { data: informe } = await supabase
        .from("logistica_informes_diarios")
        .select("id")
        .eq("fecha", fechaStr)
        .eq("responsable_user_id", SYSTEM_LOGISTICA_USER_ID)
        .maybeSingle();

      if (!informe) {
        const { data: createdInf, error: infErr } = await supabase
          .from("logistica_informes_diarios")
          .insert([{
            fecha: fechaStr,
            responsable_user_id: SYSTEM_LOGISTICA_USER_ID,
            responsable_nombre: body.responsable_nombre || "OSSUM COR",
            zona: "OSSUM Sync",
            estado: "enviado",
            enviado_at: new Date().toISOString(),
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
      const limit = Math.min(100, Math.max(1, Number(urlObj.searchParams.get("limit") || 50)));
      const updatedSince = urlObj.searchParams.get("updated_since");
      const externalId = urlObj.searchParams.get("external_id");

      let query = supabase
        .from("reportes")
        .select("id, id_cirugia, external_id, paciente, medico, fecha_cirugia, lugar_cirugia, cliente, estado, fecha_envio, instrumentador_completado, instrumentador_dni, set_completo, informe_faltante, consumo_realizado, observaciones, url_firma, updated_at")
        .order("updated_at", { ascending: false })
        .limit(limit);

      if (updatedSince) query = query.gte("updated_at", updatedSince);
      if (externalId) query = query.eq("external_id", externalId);

      const { data, error } = await query;
      if (error) return jsonResponse({ success: false, error: error.message }, 500);
      return jsonResponse({ success: true, data: data || [] });
    }

    if (req.method === "GET" && routePath.startsWith("/surgeries/")) {
      const idParam = decodeURIComponent(routePath.slice("/surgeries/".length));
      let query = supabase
        .from("reportes")
        .select("id, id_cirugia, external_id, paciente, medico, fecha_cirugia, lugar_cirugia, cliente, estado, fecha_envio, instrumentador_completado, instrumentador_dni, set_completo, informe_faltante, consumo_realizado, observaciones, url_firma, updated_at");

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
      return jsonResponse({ success: true, data });
    }

    return jsonResponse({ success: false, error: `Route not found: ${req.method} ${routePath}` }, 404);
  } catch (err: unknown) {
    const message = err instanceof Error ? err.message : String(err);
    return jsonResponse({ success: false, error: message }, 500);
  }
});
