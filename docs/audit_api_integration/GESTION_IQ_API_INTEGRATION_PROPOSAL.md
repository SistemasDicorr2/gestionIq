# GESTIÓN IQ — Propuesta de Integración API REST (v1) con OSSUM COR

**Fecha:** 2026-10-10  
**Rol del auditor:** Senior API Integration Engineer + Distributed Systems Architect  
**Objetivo:** Diseño integral de la API REST versionada `/api/integrations/v1` para la intercomunicación segura entre **Gestión IQ** y **OSSUM COR**.  
**Estado:** Propuesta técnica de diseño y arquitectura. No implementa código productivo.

---

## 1. Principios de Diseño de la Integración

1. **Aislamiento Estricto de Base de Datos:** OSSUM COR **nunca** tendrá conexión directa (puerto 5432) a la base de datos PostgreSQL de Gestión IQ, ni poseerá la clave `service_role`. Toda comunicación se realizará mediante HTTPS contra endpoints REST securizados.
2. **Máxima Reutilización:** La API se implementará sobre **Supabase Edge Functions** (Deno + TypeScript), reutilizando la infraestructura serverless existente (`supabase/functions/`) y las funciones PL/pgSQL auditadas (`search_reportes_avanzado`, `buscar_cirugias_logistica`).
3. **Seguridad por Diseño (Zero-Trust S2S):** Autenticación Servidor a Servidor mediante API Keys criptográficamente seguras con hash SHA-256 almacenado en base de datos y control de scopes de acceso.
4. **Resiliencia e Idempotencia:** Soporte mandatario de `Idempotency-Key` en operaciones de escritura y seguimiento de identificadores externos (`external_id`).

---

## 2. Arquitectura de Comunicación y Autenticación S2S

```
┌─────────────────────────────────┐                 ┌────────────────────────────────────────────────────────┐
│            OSSUM COR            │                 │                       GESTIÓN IQ                       │
│  (Next.js / Prisma / Supabase)  │                 │                (Supabase Edge Network)                 │
└────────────────┬────────────────┘                 └───────────────────────────┬────────────────────────────┘
                 │                                                              │
                 │ 1. HTTPS POST/GET /functions/v1/integrations-v1/...          │
                 │    Header: X-API-Key: giq_live_xxxx                          │
                 │    Header: X-Tenant-Id: ossum-tenant-123                     │
                 │    Header: Idempotency-Key: uuid-v4 (si es escritura)        │
                 ├─────────────────────────────────────────────────────────────►│
                 │                                                              │ 2. Edge Middleware:
                 │                                                              │    - Valida Hash SHA-256 de API Key
                 │                                                              │    - Verifica Scopes de recurso
                 │                                                              │    - Registra Request Log
                 │                                                              │
                 │                                                              │ 3. Validación Zod DTO
                 │                                                              │ 4. Invoca RPC segura en PostgreSQL
                 │                                                              │
                 │ 5. Response 200 OK / 201 Created / 409 Conflict              │
                 │◄─────────────────────────────────────────────────────────────┤
                 │                                                              │
                 │                                  [Opcional: Evento Asíncrono]│
                 │                                                              │ 6. Trigger SQL detecta cambio
                 │ 7. Webhook HTTPS POST /webhooks/giq-events                   │ 7. pg_net despacha evento HTTP
                 │    Header: X-Signature-SHA256: hmac_hex                      │
                 │◄─────────────────────────────────────────────────────────────┤
```

### 2.1. Autenticación Servidor a Servidor (S2S)
- No se utilizarán sesiones de usuario ni logins interactivos.
- Se adoptará el esquema **Bearer API Key**:
  `Authorization: Bearer giq_live_9f83b2...` o cabecera dedicada `X-API-Key: giq_live_9f83b2...`.
- Las claves tendrán el formato: `giq_[env]_[random_32_bytes_hex]`.
- En la base de datos de Gestión IQ se almacenará únicamente el hash `SHA-256` de la clave, fecha de expiración, empresa asociada en OSSUM y scopes permitidos:
  ```sql
  -- Tabla conceptual de autenticación S2S
  CREATE TABLE IF NOT EXISTS public.api_integration_keys (
      id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
      client_name TEXT NOT NULL, -- 'OSSUM COR'
      key_hash TEXT NOT NULL UNIQUE,
      scopes TEXT[] NOT NULL DEFAULT '{"surgeries:read"}',
      tenant_id TEXT, -- Tenant de OSSUM COR
      is_active BOOLEAN NOT NULL DEFAULT true,
      created_at TIMESTAMPTZ DEFAULT NOW(),
      last_used_at TIMESTAMPTZ
  );
  ```

### 2.2. Autorización y Scopes de Permisos
Cada endpoint exigirá un scope granular antes de procesar la solicitud:
- `surgeries:read`: Lectura de cirugías y estado de fichas.
- `surgeries:write`: Creación y actualización de expedientes quirúrgicos.
- `logistics:read`: Consulta de remitos, guías y entrega de cajas.
- `instrumentadores:read`: Consulta de técnicos e instrumentadores.

---

## 3. Estrategia de Sincronización: Unidireccional vs. Bidireccional

| Dimensión | Alternativa A: Sincronización Unidireccional (Recomendada Fase 1) | Alternativa B: Sincronización Bidireccional Completa (Fase Avanzada) |
|---|---|---|
| **Flujo de Datos** | **OSSUM $\rightarrow$ IQ:** Creación y programación de cirugías.<br>**IQ $\rightarrow$ OSSUM:** Lectura de ficha digital completada, firma y logística. | Ambos sistemas pueden modificar estado, reprogramar fechas, actualizar cirujanos, cancelar cirugías y editar datos simultáneamente. |
| **Beneficios** | - Claridad absoluta en la Fuente de Verdad.<br>- Cero posibilidad de loops infinitos de actualización.<br>- Implementación rápida, de bajísimo riesgo y fácilmente auditable.<br>- No requiere resolución compleja de conflictos en tiempo real. | - Datos sincronizados en tiempo real en ambas direcciones ante cualquier cambio en cualquiera de las dos interfaces de usuario. |
| **Riesgos** | - Si un usuario edita un dato en Gestión IQ (ej: cambia la fecha de cirugía), ese cambio no se replica automáticamente en OSSUM si no se consulta la API. | - **Riesgo crítico de colisiones y race conditions.**<br>- Ambigüedad sobre qué sistema gana ante ediciones concurrentes.<br>- Complejidad elevada de reconciliación y reintentos. |
| **Requisitos Técnicos** | - Endpoint `POST /surgeries` en IQ.<br>- Endpoints `GET /surgeries` y `GET /surgeries/{id}` en IQ.<br>- Clave externa `external_id`. | - Cola de eventos de mensajería (RabbitMQ/Kafka/SQS o outbox pattern).<br>- Identificadores globales de versión/etag.<br>- Algoritmo estricto de resolución de conflictos (Last-Write-Wins o vector clocks). |

---

## 4. Catálogo Detallado de Endpoints Propuestos (API v1)

Todos los endpoints se alojan bajo el prefijo:  
`https://<project-ref>.supabase.co/functions/v1/integrations-v1/`

### 4.1. `GET /surgeries` — Listado de Cirugías con Filtros y Paginación

- **Método:** `GET`
- **Ruta:** `/surgeries`
- **Propósito:** Permite a OSSUM COR consultar cirugías registradas, estado de la ficha digital postoperatoria y tracking general.
- **Servicio Reutilizable:** Encapsula la RPC existente `search_reportes_avanzado`.
- **Permisos:** Scope `surgeries:read`.
- **Parámetros de Consulta (Query Params):**
  - `page` (int, default 1)
  - `limit` (int, default 20, max 100)
  - `status` (string, enum: `'Pendiente'`, `'Enviado'`, `'Expirado'`)
  - `date_from` (ISO Date, `YYYY-MM-DD`)
  - `date_to` (ISO Date, `YYYY-MM-DD`)
  - `external_id` (string, filtro directo por ID de OSSUM)
  - `updated_since` (ISO Timestamp, para sincronización incremental)
- **Contrato de Respuesta Propuesto (JSON Conceptual):**
  ```json
  {
    "success": true,
    "data": [
      {
        "id": 1420,
        "id_cirugia": "CX-1420",
        "external_id": "ossum_cx_8829a10f",
        "patient_name": "Gómez, Juan Carlos",
        "doctor_name": "Dr. Pacheco Nicolás",
        "institution": "Clínica San Martín",
        "health_insurance": "OSDE",
        "surgery_type": "Artroplastia de Rodilla",
        "surgery_date": "2026-10-12",
        "status": "Enviado",
        "digital_sheet": {
          "completed": true,
          "completed_at": "2026-10-12T14:30:00Z",
          "instrumentador_dni": "35892110",
          "instrumentador_nombre": "Rodríguez, Laura",
          "has_signature": true,
          "signature_url": "https://ugznvonyvtjfqskhubbi.supabase.co/storage/v1/object/public/firmas/ficha_1420.png"
        },
        "created_at": "2026-10-09T18:00:00Z"
      }
    ],
    "pagination": {
      "current_page": 1,
      "per_page": 20,
      "total_items": 145,
      "total_pages": 8
    }
  }
  ```

---

### 4.2. `GET /surgeries/{id}` — Detalle Completo de Cirugía y Evidencias

- **Método:** `GET`
- **Ruta:** `/surgeries/{id}` (donde `id` puede ser el `id` numérico, `id_cirugia` o `external_id` precedido de `ext:`)
- **Propósito:** Obtener el expediente completo con evidencias fotográficas cargadas en Cloudflare R2 y consumos registrados.
- **Servicio Reutilizable:** Consulta combinada de `reportes`, `reporte_evidencias` y `logistica_controles`.
- **Permisos:** Scope `surgeries:read`.
- **Contrato de Respuesta Propuesto (JSON Conceptual):**
  ```json
  {
    "success": true,
    "data": {
      "id": 1420,
      "id_cirugia": "CX-1420",
      "external_id": "ossum_cx_8829a10f",
      "patient_name": "Gómez, Juan Carlos",
      "doctor_name": "Dr. Pacheco Nicolás",
      "institution": "Clínica San Martín",
      "surgery_date": "2026-10-12",
      "status": "Enviado",
      "materials_consumed": "Set de Rodilla Modular + 2 Tornillos Canulados",
      "observations": "Sin complicaciones durante el acto quirúrgico",
      "evidences": [
        {
          "id": "uuid-evidencia-1",
          "file_name": "rx_control_post.jpg",
          "content_type": "image/jpeg",
          "download_url": "https://ugznvonyvtjfqskhubbi.supabase.co/functions/v1/b2-presigned-url?key=evidencias/1420/rx_control_post.jpg"
        }
      ]
    }
  }
  ```

---

### 4.3. `POST /surgeries` — Ingesta / Creación de Cirugía desde OSSUM COR

- **Método:** `POST`
- **Ruta:** `/surgeries`
- **Propósito:** Permitir que OSSUM COR despache la programación quirúrgica hacia Gestión IQ para que el instrumentador y la logística comiencen la gestión operativa.
- **Servicio Reutilizable:** Reutiliza el flujo de inserción de `NewSurgeryModal.vue` (`supabase.from('reportes').insert()`), pero blindado con validación Zod y soporte de `external_id`.
- **Permisos:** Scope `surgeries:write`.
- **Cabeceras Obligatorias:**
  - `Idempotency-Key: <UUIDv4>` (Garantiza que llamadas duplicadas de red retornen el mismo resultado sin duplicar la cirugía).
- **Esquema de Validación de Request (Zod DTO):**
  ```typescript
  // Esquema conceptual en Edge Function
  const CreateSurgerySchema = z.object({
    external_id: z.string().min(1, "external_id es requerido"),
    patient_name: z.string().min(3, "Nombre de paciente requerido"),
    doctor_name: z.string().min(3, "Nombre de médico requerido"),
    surgery_date: z.string().regex(/^\d{4}-\d{2}-\d{2}$/, "Formato fecha YYYY-MM-DD"),
    institution: z.string().optional(),
    health_insurance: z.string().optional(),
    surgery_type: z.string().optional(),
    materials_requested: z.string().optional(),
    notes: z.string().optional(),
    assigned_technician_dni: z.string().optional()
  });
  ```
- **Contrato de Request (JSON Conceptual):**
  ```json
  {
    "external_id": "ossum_cx_8829a10f",
    "patient_name": "Pérez, Marcela",
    "doctor_name": "Dr. Fernández Roberto",
    "surgery_date": "2026-10-15",
    "institution": "Sanatorio Mayo",
    "health_insurance": "Swiss Medical",
    "surgery_type": "Osteosíntesis de Tobillo",
    "materials_requested": "Caja OS-35 + Placa Bloqueada 3.5mm",
    "notes": "Paciente alérgica al látex",
    "assigned_technician_dni": "35892110"
  }
  ```
- **Contrato de Respuesta (201 Created):**
  ```json
  {
    "success": true,
    "message": "Cirugía programada exitosamente en Gestión IQ",
    "data": {
      "id": 1421,
      "id_cirugia": "CX-1421",
      "external_id": "ossum_cx_8829a10f",
      "status": "Pendiente",
      "sheet_token": "a1b2c3d4-e5f6-7890-abcd-ef1234567890",
      "sheet_public_url": "https://gestion-iq-districorr.vercel.app/ficha/a1b2c3d4-e5f6-7890-abcd-ef1234567890"
    }
  }
  ```
- **Manejo de Conflicto (409 Conflict):**
  Si el `external_id` ya fue procesado con anterioridad, se devuelve el registro existente sin reinsertar.

---

### 4.4. `GET /logistics/shipments` — Consulta de Remitos y Despachos de Cajas

- **Método:** `GET`
- **Ruta:** `/logistics/shipments`
- **Propósito:** Permitir a OSSUM COR consultar las guías de envío emitidas (REG03-01-01-C) y el estado de entrega o retiro de cajas de instrumental asociadas a cirugías.
- **Servicio Reutilizable:** Lectura sobre `logistica_guias_envio` e `informe_logistica_movimientos`.
- **Permisos:** Scope `logistics:read`.
- **Contrato de Respuesta Propuesto (JSON Conceptual):**
  ```json
  {
    "success": true,
    "data": [
      {
        "id": "uuid-guia-envio",
        "id_cirugia": "CX-1420",
        "external_id": "ossum_cx_8829a10f",
        "waybill_number": "GUIA-2026-0891",
        "carrier": "Transporte Don Pedro",
        "destination": "Clínica San Martín",
        "shipment_date": "2026-10-11",
        "boxes_count": 2,
        "status": "Entregado"
      }
    ]
  }
  ```

---

## 5. Webhooks Salientes (Gestión IQ $\rightarrow$ OSSUM COR)

Para evitar que OSSUM COR ejecute polling constante consumiendo recursos de base de datos, Gestión IQ notificará eventos clave:

### 5.1. Eventos Disponibles
1. `surgery.sheet_completed`: Disparado cuando el instrumentador firma y envía la Ficha Digital (`reportes.estado` pasa a `'Enviado'`).
2. `surgery.materials_consumed`: Disparado cuando se guardan los consumos definitivos de la cirugía.
3. `logistics.boxes_returned`: Disparado cuando logística confirma la devolución de cajas en depósito.

### 5.2. Mecanismo de Disparo
- Mediante la extensión **`pg_net`** de PostgreSQL (ya presente y utilizada en `supabase/migrations/20260909_actualizar_programacion_resumen.sql`).
- Un trigger de base de datos invoca `net.http_post()` hacia la URL de webhook provista por OSSUM COR.
- Cabecera de autenticación con firma HMAC:
  `X-GIQ-Signature: sha256=<hmac_secret(payload)>`.
