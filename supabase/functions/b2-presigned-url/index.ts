// supabase/functions/b2-presigned-url/index.ts

import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { S3Client, PutObjectCommand, DeleteObjectCommand } from "@aws-sdk/client-s3";
import { getSignedUrl } from "@aws-sdk/s3-request-presigner";

// --- CABECERAS CORS ---
const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

// --- CONFIGURACIÓN DE R2 ---
const R2_ACCOUNT_ID = Deno.env.get("R2_ACCOUNT_ID")!;
const R2_ACCESS_KEY_ID = Deno.env.get("R2_ACCESS_KEY_ID")!;
const R2_SECRET_ACCESS_KEY = Deno.env.get("R2_SECRET_ACCESS_KEY")!;
const R2_BUCKET_NAME = Deno.env.get("R2_BUCKET_NAME")!;
const SUPABASE_URL = Deno.env.get("SUPABASE_URL") || "";
const SUPABASE_ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY") || "";
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";

const ALLOWED_PUBLIC_MIMES = new Set([
  "image/jpeg",
  "image/png",
  "image/webp",
  "image/heic",
  "image/heif",
  "application/pdf",
]);

const s3Client = new S3Client({
  region: "auto",
  endpoint: `https://${R2_ACCOUNT_ID}.r2.cloudflarestorage.com`,
  credentials: {
    accessKeyId: R2_ACCESS_KEY_ID,
    secretAccessKey: R2_SECRET_ACCESS_KEY,
  },
  forcePathStyle: true,
});

serve(async (req) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders });
  }

  try {
    const payload = await req.json();
    const { action, objectKey: keyToDelete, area, contentType, owner, extension, isThumb, baseName, reporteToken } = payload;

    // 1. Verificar si hay usuario autenticado (@districorr.com.ar)
    let isAuthenticatedAdmin = false;
    const authHeader = req.headers.get("Authorization") || "";
    if (authHeader && SUPABASE_URL && SUPABASE_ANON_KEY && authHeader !== `Bearer ${SUPABASE_ANON_KEY}`) {
      const supabaseAuth = createClient(SUPABASE_URL, SUPABASE_ANON_KEY, {
        global: { headers: { Authorization: authHeader } },
      });
      const { data: { user }, error: userErr } = await supabaseAuth.auth.getUser();
      if (!userErr && user && (user.email || "").toLowerCase().endsWith("@districorr.com.ar")) {
        isAuthenticatedAdmin = true;
      }
    }

    // --- ACCIÓN DE ELIMINACIÓN DIRECTA DE OBJETO EN R2 (SOLO USUARIOS AUTENTICADOS) ---
    if (action === 'delete' && keyToDelete) {
      if (!isAuthenticatedAdmin) {
        return new Response(
          JSON.stringify({ error: "No autorizado para eliminar archivos." }),
          { headers: { ...corsHeaders, "Content-Type": "application/json" }, status: 401 }
        );
      }
      const deleteCommand = new DeleteObjectCommand({
        Bucket: R2_BUCKET_NAME,
        Key: keyToDelete,
      });
      await s3Client.send(deleteCommand);

      return new Response(
        JSON.stringify({ success: true, deletedKey: keyToDelete }),
        {
          headers: { ...corsHeaders, "Content-Type": "application/json" },
          status: 200,
        }
      );
    }

    // --- GENERACIÓN DE URL FIRMADA PARA SUBIDA ---
    if (!area || !contentType || !extension || !baseName) {
      throw new Error("Faltan parámetros requeridos (area, contentType, extension, baseName).");
    }

    // Si no es usuario autenticado, validar contexto de ficha pública de instrumentador
    if (!isAuthenticatedAdmin) {
      if (area !== 'instrumentadores' || !owner || !reporteToken) {
        return new Response(
          JSON.stringify({ error: "No autorizado: se requiere sesión o token de ficha válido." }),
          { headers: { ...corsHeaders, "Content-Type": "application/json" }, status: 401 }
        );
      }

      if (!ALLOWED_PUBLIC_MIMES.has(String(contentType).toLowerCase())) {
        return new Response(
          JSON.stringify({ error: "Tipo de archivo no permitido." }),
          { headers: { ...corsHeaders, "Content-Type": "application/json" }, status: 400 }
        );
      }

      const supabaseAdmin = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);
      const { data: rep, error: repErr } = await supabaseAdmin
        .from("reportes")
        .select("id, estado")
        .eq("id", Number(owner))
        .eq("token", String(reporteToken).trim())
        .in("estado", ["Pendiente", "Enviado"])
        .maybeSingle();

      if (repErr || !rep) {
        return new Response(
          JSON.stringify({ error: "Ficha no autorizada o expirada para subir evidencias." }),
          { headers: { ...corsHeaders, "Content-Type": "application/json" }, status: 403 }
        );
      }
    }

    const timestamp = new Date().toISOString().split('T')[0].replace(/-/g, '/');
    const finalName = isThumb ? `${baseName}_thumb` : baseName;

    let objectKey = `${area}/${finalName}.${extension}`;
    if (area === 'logistica') {
      objectKey = `logistica/${timestamp}/${finalName}.${extension}`;
    } else if (area === 'instrumentadores') {
      objectKey = `instrumentadores/${owner}/comprobantes/${finalName}.${extension}`;
    }

    const command = new PutObjectCommand({
      Bucket: R2_BUCKET_NAME,
      Key: objectKey,
      ContentType: contentType,
    });

    const uploadUrl = await getSignedUrl(s3Client, command, { expiresIn: 300 });

    return new Response(
      JSON.stringify({ uploadUrl, objectKey }),
      {
        headers: { ...corsHeaders, "Content-Type": "application/json" },
        status: 200,
      }
    );

  } catch (error) {
    console.error("!!! ERROR EN LA EDGE FUNCTION b2-presigned-url !!!", error);
    return new Response(
      JSON.stringify({ error: "Error en el servidor.", details: error.message }),
      {
        headers: { ...corsHeaders, "Content-Type": "application/json" },
        status: 500,
      }
    );
  }
});
