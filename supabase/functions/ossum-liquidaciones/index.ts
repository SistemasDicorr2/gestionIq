import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
};

const OSSUM_LIQUIDACIONES_URL =
  "https://ossum-corev1-qlls.vercel.app/api/integrations/giq/liquidaciones";

const ALLOWED_PARAMS = [
  "numero",
  "lote",
  "kind",
  "state",
  "paymentState",
  "external_id",
  "reporte_id",
  "id_cirugia",
  "from",
  "to",
  "take",
  "skip",
] as const;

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

    // 1. Validar sesión autenticada (@districorr.com.ar)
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

    // 2. Construir query params hacia OSSUM COR (soporta GET query o POST body)
    const url = new URL(req.url);
    const body = req.method === "POST" ? await req.json().catch(() => ({})) : {};
    const qs = new URLSearchParams();

    for (const key of ALLOWED_PARAMS) {
      const val = url.searchParams.get(key) ?? body?.[key];
      if (val !== undefined && val !== null && String(val).trim() !== "") {
        qs.set(key, String(val).trim());
      }
    }

    const targetUrl = qs.toString()
      ? `${OSSUM_LIQUIDACIONES_URL}?${qs.toString()}`
      : OSSUM_LIQUIDACIONES_URL;

    const ossumRes = await fetch(targetUrl, {
      method: "GET",
      headers: {
        Authorization: `Bearer ${webhookSecret}`,
        "X-GIQ-Secret": webhookSecret,
      },
    });

    const ct = ossumRes.headers.get("content-type") || "";
    if (ossumRes.status === 404 && ct.includes("text/html")) {
      return jsonResponse({
        success: true,
        warning: "Endpoint /api/integrations/giq/liquidaciones aún no está desplegado en OSSUM COR (404 HTML).",
        data: { items: [], total: 0 },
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

    return jsonResponse({ success: true, data: ossumData?.data ?? ossumData });
  } catch (err: unknown) {
    const message = err instanceof Error ? err.message : String(err);
    return jsonResponse({ success: false, error: message }, 500);
  }
});
