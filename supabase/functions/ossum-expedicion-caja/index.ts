import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
};

const OSSUM_EXPEDICION_URL =
  "https://ossum-corev1-qlls.vercel.app/api/integrations/giq/expedicion-caja";

function jsonResponse(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { status: 200, headers: corsHeaders });
  }

  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL") || "";
    const supabaseAnonKey = Deno.env.get("SUPABASE_ANON_KEY") || "";
    const supabaseServiceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
    const webhookSecret = Deno.env.get("GIQ_WEBHOOK_SECRET") || "";

    if (!supabaseUrl || !supabaseAnonKey) {
      return jsonResponse({ success: false, error: "Supabase env missing" }, 500);
    }
    if (!webhookSecret) {
      return jsonResponse({ success: false, error: "GIQ_WEBHOOK_SECRET not configured" }, 500);
    }

    const url = new URL(req.url);
    const body = req.method === "POST" ? await req.json().catch(() => ({})) : {};

    let externalId = String(url.searchParams.get("external_id") || body?.external_id || "").trim();
    const reporteId = String(url.searchParams.get("reporte_id") || body?.reporte_id || "").trim();
    let idCirugia = String(url.searchParams.get("id_cirugia") || body?.id_cirugia || "").trim();
    const reporteToken = String(url.searchParams.get("reporte_token") || body?.reporte_token || body?.reporteToken || "").trim();
    const includeBase64 = Boolean(body?.include_base64 || url.searchParams.get("include_base64") === "true");
    let stage = String(url.searchParams.get("stage") || body?.stage || "").trim();

    // 1. Validar sesión autenticada (@districorr.com.ar) o token válido de ficha pública (solo stage=salida)
    let isAuthenticatedAdmin = false;
    const authHeader = req.headers.get("Authorization") || "";
    if (authHeader && authHeader !== `Bearer ${supabaseAnonKey}`) {
      const supabaseAuth = createClient(supabaseUrl, supabaseAnonKey, {
        global: { headers: { Authorization: authHeader } },
      });
      const {
        data: { user },
        error: userErr,
      } = await supabaseAuth.auth.getUser();

      if (!userErr && user && (user.email || "").toLowerCase().endsWith("@districorr.com.ar")) {
        isAuthenticatedAdmin = true;
      }
    }

    if (!isAuthenticatedAdmin) {
      if (!reporteId || !reporteToken || !supabaseServiceKey) {
        return jsonResponse({ success: false, error: "Acceso no autorizado" }, 401);
      }

      const supabaseAdmin = createClient(supabaseUrl, supabaseServiceKey);
      const { data: rep, error: repErr } = await supabaseAdmin
        .from("reportes")
        .select("id, estado, external_id, id_cirugia")
        .eq("id", Number(reporteId))
        .eq("token", reporteToken)
        .in("estado", ["Pendiente", "Enviado"])
        .maybeSingle();

      if (repErr || !rep) {
        return jsonResponse({ success: false, error: "Ficha no autorizada" }, 403);
      }

      if (!externalId && rep.external_id) externalId = String(rep.external_id);
      if (!idCirugia && rep.id_cirugia) idCirugia = String(rep.id_cirugia);

      // Los instrumentadores públicos solo ven las fotos de salida de caja
      stage = "salida";
    } else if (reporteId && (!externalId || !idCirugia) && supabaseServiceKey) {
      // Enriquecer también para admin si solo envió reporte_id
      const supabaseAdmin = createClient(supabaseUrl, supabaseServiceKey);
      const { data: rep } = await supabaseAdmin
        .from("reportes")
        .select("external_id, id_cirugia")
        .eq("id", Number(reporteId))
        .maybeSingle();
      if (rep) {
        if (!externalId && rep.external_id) externalId = String(rep.external_id);
        if (!idCirugia && rep.id_cirugia) idCirugia = String(rep.id_cirugia);
      }
    }

    if (!externalId && !reporteId && !idCirugia) {
      return jsonResponse(
        { success: false, error: "Se requiere external_id, reporte_id o id_cirugia" },
        400
      );
    }

    const qs = new URLSearchParams();
    if (externalId) qs.set("external_id", externalId);
    if (reporteId) qs.set("reporte_id", reporteId);
    if (idCirugia) qs.set("id_cirugia", idCirugia);
    if (stage) qs.set("stage", stage);

    // 3. Consultar endpoint S2S de OSSUM COR sin exponer GIQ_WEBHOOK_SECRET al navegador
    const ossumRes = await fetch(`${OSSUM_EXPEDICION_URL}?${qs.toString()}`, {
      method: "GET",
      headers: {
        Authorization: `Bearer ${webhookSecret}`,
        "X-GIQ-Secret": webhookSecret,
      },
    });

    if (ossumRes.status === 404) {
      const ct = ossumRes.headers.get("content-type") || "";
      const isRouteMissing = ct.includes("text/html");
      return jsonResponse({
        success: true,
        ...(isRouteMissing ? { warning: "Endpoint /api/integrations/giq/expedicion-caja aún no está desplegado en OSSUM COR (404 HTML)." } : {}),
        data: {
          batches: [],
          totalBatches: 0,
          totalPhotos: 0,
        },
      });
    }

    const ossumData = await ossumRes.json().catch(() => null);
    if (!ossumRes.ok) {
      return jsonResponse(
        {
          success: false,
          error: ossumData?.error || ossumData?.message || `OSSUM HTTP ${ossumRes.status}`,
        },
        ossumRes.status
      );
    }

    const payloadData = ossumData?.data ?? ossumData;

    // Si se solicita para PDF, adjuntar dataUrl en base64 evitando bloqueos CORS en el navegador
    if (includeBase64 && Array.isArray(payloadData?.batches)) {
      for (const batch of payloadData.batches) {
        if (!Array.isArray(batch?.photos)) continue;
        await Promise.all(
          batch.photos.map(async (photo: Record<string, unknown>) => {
            const targetUrl = String(photo?.url || photo?.thumbUrl || "");
            if (!targetUrl) return;
            try {
              const imgRes = await fetch(targetUrl);
              if (!imgRes.ok) return;
              const buf = new Uint8Array(await imgRes.arrayBuffer());
              let bin = "";
              for (let i = 0; i < buf.length; i++) bin += String.fromCharCode(buf[i]);
              const b64 = btoa(bin);
              const ct = imgRes.headers.get("content-type") || String(photo.contentType || "image/webp");
              photo.dataUrl = `data:${ct};base64,${b64}`;
            } catch {
              // Ignorar foto individual si falla descarga
            }
          })
        );
      }
    }

    return jsonResponse({ success: true, data: payloadData });
  } catch (err: unknown) {
    const message = err instanceof Error ? err.message : String(err);
    return jsonResponse({ success: false, error: message }, 500);
  }
});
