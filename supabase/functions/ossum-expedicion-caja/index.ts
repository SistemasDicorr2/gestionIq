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
    const webhookSecret = Deno.env.get("GIQ_WEBHOOK_SECRET") || "";

    if (!supabaseUrl || !supabaseAnonKey) {
      return jsonResponse({ success: false, error: "Supabase env missing" }, 500);
    }
    if (!webhookSecret) {
      return jsonResponse({ success: false, error: "GIQ_WEBHOOK_SECRET not configured" }, 500);
    }

    // 1. Validar sesión autenticada de usuario Gestión IQ (@districorr.com.ar)
    const authHeader = req.headers.get("Authorization") || "";
    if (!authHeader || authHeader === `Bearer ${supabaseAnonKey}`) {
      return jsonResponse({ success: false, error: "Sesión requerida" }, 401);
    }

    const supabaseAuth = createClient(supabaseUrl, supabaseAnonKey, {
      global: { headers: { Authorization: authHeader } },
    });
    const {
      data: { user },
      error: userErr,
    } = await supabaseAuth.auth.getUser();

    if (userErr || !user || !(user.email || "").toLowerCase().endsWith("@districorr.com.ar")) {
      return jsonResponse({ success: false, error: "Acceso no autorizado" }, 401);
    }

    // 2. Extraer parámetros (soporta GET query params o POST body vía supabase.functions.invoke)
    const url = new URL(req.url);
    const body = req.method === "POST" ? await req.json().catch(() => ({})) : {};

    const externalId = String(url.searchParams.get("external_id") || body?.external_id || "").trim();
    const reporteId = String(url.searchParams.get("reporte_id") || body?.reporte_id || "").trim();
    const idCirugia = String(url.searchParams.get("id_cirugia") || body?.id_cirugia || "").trim();
    const stage = String(url.searchParams.get("stage") || body?.stage || "").trim();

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
      return jsonResponse({
        success: true,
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

    return jsonResponse({ success: true, data: ossumData });
  } catch (err: unknown) {
    const message = err instanceof Error ? err.message : String(err);
    return jsonResponse({ success: false, error: message }, 500);
  }
});
