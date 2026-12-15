# GESTIÓN IQ — Auditoría de Riesgos de Seguridad y Protección de Datos en Integración API

**Fecha:** 2026-10-10  
**Rol del auditor:** Senior Security Architect + Compliance & Data Privacy Auditor  
**Objetivo:** Evaluación de riesgos de seguridad, vectores de ataque, cumplimiento normativo y directrices defensivas para la integración de **Gestión IQ** con **OSSUM COR**.  
**Estado:** Auditoría de seguridad técnica. Sin exposición de secretos, contraseñas ni tokens reales.

---

## 1. Riesgos de Acceso Privilegiado y Límites de RLS

### 1.1. Peligro del uso de `service_role` hacia Sistemas Externos [Crítico]
- **Vulnerabilidad potencial:** Una práctica común e incorrecta en integraciones con Supabase consiste en compartir la clave `SUPABASE_SERVICE_ROLE_KEY` con el sistema tercero para que realice consultas directas mediante `@supabase/supabase-js`.
- **Impacto catastrófico:** En Supabase/PostgreSQL, la clave `service_role` **bypassea de forma total e irrevocable todas las políticas de Row Level Security (RLS)**, grants y restricciones de rol. Si OSSUM COR dispusiera de dicha credencial:
  1. Tendría acceso irrestricto de lectura y escritura a las tablas de pagos (`ordenes_de_pago`, `pagos`).
  2. Podría visualizar datos bancarios de instrumentadores (CBU, Alias, DNI, Banco).
  3. Podría alterar registros históricos, firmas digitales y tablas de configuración.
- **Directriz Innegociable:** **PROHIBIDO COMPARTIR `SUPABASE_SERVICE_ROLE_KEY`.** OSSUM COR solo se comunicará contra endpoints HTTPS securizados de la API v1 que actuarán como barrera perimetral.

### 1.2. Limitaciones Actuales de RLS en Gestión IQ [Verificado]
Según la auditoría de seguridad consolidada (`docs/13_SECURITY_AUDIT_CURRENT_STATE.md`):
- Varias tablas operativas tienen RLS desactivado (`medicos`, `clientes`, `configuracion`, `files`).
- La tabla `reportes` posee una política pública heredada muy permisiva: `Permitir todas las operaciones de escritura en reportes` para el rol `public`.
- **Riesgo para la API:** Si la API perimetral delegase la seguridad a las políticas actuales de Supabase sin un middleware propio, una petición maliciosa podría modificar datos que deberían ser inmutables.
- **Mitigación:** Toda Edge Function de integración debe validar esquemas con Zod y comunicarse con PostgreSQL mediante funciones almacenadas (`SECURITY DEFINER` con `search_path = ''` explícito y validación interna de parámetros).

---

## 2. Aislamiento Multiempresa (Multi-Tenant Risk)

### 2.1. Riesgo de Colisión de Tenancy [Crítico]
- **Situación:** Gestión IQ es **monotenant** (diseñado exclusivamente para la logística y trazabilidad de Districorr). OSSUM COR es **multitenant** (alberga múltiples distribuidoras, sanatorios y empresas de ortopedia).
- **Vector de Falla:** Si no se aísla de forma explícita la vinculación de cuentas:
  - Una empresa 'A' en OSSUM COR podría acceder accidentalmente a cirugías o remitos que pertenecen a otra empresa operada por Gestión IQ.
- **Defensa Obligatoria:**
  1. Cada API Key emitida en Gestión IQ estará irrevocablemente atada a un único `tenant_id` de OSSUM COR.
  2. Todas las consultas SQL filtrarán de forma forzosa por dicho contexto.
  3. No se permitirá la inyección de consultas genéricas o globales a través de la API.

---

## 3. Gestión de Credenciales y Secretos

### 3.1. Principio de Conocimiento Cero (Zero-Knowledge)
- **Generación:** Las API Keys para OSSUM COR se generarán con generadores pseudoaleatorios criptográficos (`crypto.getRandomValues()`) con al menos 256 bits de entropía.
- **Almacenamiento:** Gestión IQ **nunca almacenará la clave en texto plano**. Solo se guardará el hash criptográfico `SHA-256` en la tabla `api_integration_keys`.
- **Validación en Runtime:** Al recibir la petición, la Edge Function calcula `SHA-256(received_key)` y busca coincidencia exacta con el hash almacenado.
- **Rotación:** Se debe soportar coexistencia de dos claves activas por cliente durante ventanas de migración o rotación (overlap de 72 horas).

---

## 4. Protección de Datos Clínicos y Personales (Ley 25.326 Argentina)

### 4.1. Marco Legal Aplicable
Dado que Gestión IQ opera en la República Argentina, está alcanzado por la **Ley Nacional Nº 25.326 de Protección de los Datos Personales**:
- **Datos de Pacientes (Datos Sensibles de Salud, Art. 2 y Art. 7):** El nombre del paciente, el sanatorio y el procedimiento quirúrgico constituyen información de salud especialmente protegida.
- **Datos de Instrumentadores:** DNI, CUIL, teléfono y datos bancarios (CBU/Alias) son datos de carácter personal y financiero.

### 4.2. Riesgos de Exposición Indebida
- Exponer el nombre completo del paciente en endpoints sin cifrado HTTPS o con logs que impriman el cuerpo de la petición.
- Filtrar información económica o de liquidación de instrumentadores en las respuestas a OSSUM COR.
- Exponer URLs de firmas digitales almacenadas en buckets públicos.

### 4.3. Medidas de Protección Perimetral
1. **Minimización de Datos (Data Minimization):** Los endpoints de la API hacia OSSUM COR **nunca incluirán** honorarios, montos pagados (`monto_a_pagar`), estados de liquidación (`estado_pago`, `pago_id`), ni datos bancarios de instrumentadores.
2. **Sanitización de Logs:** El sistema de auditoría de API (`api_request_logs`) **debe enmascarar** el nombre del paciente y cualquier dato sensible antes de guardar el payload de depuración.

---

## 5. Vulnerabilidades Heredadas del Repositorio que Afectan el Perímetro

La auditoría del código actual identificó tres riesgos preexistentes que deben aislarse para la integración:

| Vulnerabilidad Detectada | Ubicación en Código | Riesgo para la API | Acción Correctiva Obligatoria |
|---|---|---|---|
| **CORS Abierto (`*`) en Edge Functions** | `supabase/functions/b2-presigned-url/index.ts` (L9) | Permite invocación directa desde cualquier navegador en la web si no hay autenticación estricta. | La nueva función `integrations-v1` debe restringir CORS al dominio de origen de OSSUM COR o descartar cabeceras CORS de navegador para peticiones S2S. |
| **Buckets de Storage Públicos** | `supabase/config.toml`, buckets `firmas` y `documentos` | Las firmas manuscritas de los instrumentadores son accesibles públicamente conociendo el nombre del archivo. | Para la integración con OSSUM COR, no retornar URLs públicas crudas; generar URLs prefirmadas de corta duración (TTL 15 minutos). |
| **Fallback inseguro de Rol en Router** | `src/router/index.js` (L207) | Si un usuario carece de rol, el frontend asume `'admin'`. | La API de integración no utiliza el router de Vue ni tokens de sesión frontend; opera 100% aislada en Deno Edge Runtime. |
| **Inexistencia de Ambiente Staging** | `docs/12_CONSOLIDATED_TECHNICAL_ARCHITECTURE.md` | Probar la API de integración contra producción arriesga datos operativos reales. | Mandatario: Instanciar un proyecto Supabase Staging para homologación antes de activar la integración. |

---

## 6. Prevención de Ataques de Denegación de Servicio (DoS) y Abuso

1. **Rate Limiting:** Implementar un límite de peticiones en la Edge Function mediante cabeceras estándar:
   - Máximo 60 peticiones/minuto por API Key para lecturas.
   - Máximo 10 peticiones/minuto para escrituras (`POST /surgeries`).
2. **Timeouts Estrictos:** Limitar la ejecución de cada endpoint a 5.000 ms para evitar que transacciones lentas agoten el pool de conexiones de Supabase.
3. **Payload Size Limit:** Restringir el tamaño del cuerpo de la petición a un máximo de `1 MB` para evitar ataques de agotamiento de memoria en Deno.
