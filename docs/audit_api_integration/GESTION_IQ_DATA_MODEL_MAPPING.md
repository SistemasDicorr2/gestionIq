# GESTIÓN IQ — Auditoría del Modelo de Datos y Mapeo con OSSUM COR

**Fecha:** 2026-10-10  
**Rol del auditor:** Senior Database Auditor + Data Integration Engineer  
**Objetivo:** Mapeo exhaustivo de tablas, modelos, relaciones, campos sensibles, fuentes de verdad y compatibilidad estructural entre **Gestión IQ** y el sistema central **OSSUM COR**.  
**Estado:** Auditoría exclusivamente de lectura y análisis de contratos de datos.

---

## 1. Metodología y Criterios de Clasificación

Cada entidad analizada ha sido extraída directamente de la base de datos de PostgreSQL y código de Gestión IQ. Se clasifica cada dato como:
- **[Verificado]:** Tabla, columna, constraint o trigger presente en el repositorio.
- **[Inferido]:** Equivalencia o necesidad funcional inferida a partir de la arquitectura de OSSUM COR descrita en el brief.
- **[Pendiente]:** Mapeo o definición de modelo pendiente de resolución entre ambos equipos técnicos.

---

## 2. Inventario y Auditoría Detallada por Entidad

### 2.1. Cirugías y Expedientes

| Atributo | Detalle en Gestión IQ |
|---|---|
| **Modelo y Tabla Real** | `public.reportes` [Verificado en `Documentacion/reportes.txt`] |
| **Identificadores** | PK: `id` (BIGINT IDENTITY). Alternativo único: `id_cirugia` (TEXT, formato `'CX-0000'`, generado vía sequence `reportes_id_cirugia_seq`). Token público: `token` (UUID UNIQUE). |
| **Relaciones Físicas** | - `instrumentador_dni` $\rightarrow$ `instrumentadores(dni)` (FK) [Verificado]<br>- `pago_id` $\rightarrow$ `pagos(id)` (FK) [Verificado]<br>- `reporte_evidencias(reporte_id)` $\rightarrow$ `reportes(id)` (1 a N) [Verificado]<br>- `short_links(reporte_id)` $\rightarrow$ `reportes(id)` (1 a N) [Verificado] |
| **Campos Disponibles** | `id`, `id_cirugia`, `token`, `cliente`, `paciente`, `medico`, `instrumentador`, `instrumentador_dni`, `lugar_cirugia`, `fecha_cirugia`, `tipo_cirugia`, `material`, `observaciones`, `info_adicional`, `estado`, `created_at`, `set_completo`, `informe_faltante`, `rating_puntualidad`, `rating_condiciones`, `rating_asesoramiento`, `rating_evaluacion_general`, `representante_ventas`, `tipo_logistica`, `transporte_utilizado`, `acepta_terminos`, `instrumentador_completado`, `url_firma`, `consumo_realizado`, `fecha_envio`, `email_cliente`, `mensaje_inicio`, `duracion_cirugia`, `puntaje_iq`, `clasificacion_cirugia`, `estado_pago`, `pago_id`, `monto_a_pagar`. |
| **Campos Sensibles** | `paciente` (Dato clínico/personal protegido), `url_firma` (Firma digital manuscrita en storage), `rating_*` (Evaluación de desempeño profesional), `monto_a_pagar` / `estado_pago` (Datos económicos confidenciales). |
| **Fuente de Verdad** | Gestión IQ es la fuente de verdad del **circuito de ejecución quirúrgica, ficha digital postoperatoria y rating**. Si OSSUM COR gestiona la autorización previa del expediente, OSSUM es fuente de verdad del expediente antes de la cirugía. |
| **Servicios / RPCs** | Lectura: `search_reportes_avanzado`, `search_reportes_for_selector`, `buscar_cirugias_logistica`.<br>Escritura: `NewSurgeryModal.vue` (`supabase.from('reportes').insert()`), `FichaView.vue` (actualización de ficha), `registrar_orden_de_pago` (cambio de `estado_pago`). |
| **Posibilidades API** | Exponible en lectura completa (filtrando datos económicos según rol). Exponible para creación controlada desde OSSUM COR (`POST /api/integrations/v1/surgeries`). |
| **Restricciones** | No debe permitirse a OSSUM COR alterar campos de evaluación (`puntaje_iq`, `rating_*`) ni campos de liquidación económica sin autorización. |

---

### 2.2. Pacientes

| Atributo | Detalle en Gestión IQ |
|---|---|
| **Modelo y Tabla Real** | **NO EXISTE TABLA `pacientes`.** [Verificado] |
| **Estructura en DB** | El paciente se almacena como una columna escalar plana `paciente` de tipo `TEXT NOT NULL` directamente en la tabla `reportes` (ej: `"GÓMEZ, JUAN CARLOS"`). |
| **Identificadores** | Ninguno. No hay DNI, fecha de nacimiento, historia clínica ni identificador de paciente. |
| **Relaciones** | Inexistentes. |
| **Campos Sensibles** | Nombre del paciente en texto plano. Vulnerabilidad ante la Ley 25.326 de Protección de Datos Personales. |
| **Fuente de Verdad** | OSSUM COR debe ser la fuente de verdad de la entidad `Paciente` (con ID, DNI, género, cobertura). Gestión IQ solo recibe el snapshot del nombre. |
| **Mapeo con OSSUM COR** | OSSUM COR tiene un modelo relacional `Patient` con UUID o ID autonumérico. Al sincronizar hacia Gestión IQ, se concatena `Apellido, Nombre` en `reportes.paciente`. |

---

### 2.3. Médicos Cirujanos

| Atributo | Detalle en Gestión IQ |
|---|---|
| **Modelo y Tabla Real** | `reportes.medico` (TEXT) y tabla catálogo `public.medicos` [Verificado]. |
| **Estructura en DB** | La tabla transaccional `reportes` desnormaliza el médico como string (ej: `"Dr. Pacheco Nicolás"`). La tabla catálogo `medicos` existe como tabla auxiliar de autocompletado en Supabase, pero con RLS desactivado y sin FK obligatoria en `reportes`. |
| **Campos Sensibles** | Matrícula nacional/provincial, teléfono si existiere en el catálogo. |
| **Fuente de Verdad** | OSSUM COR (maestro de prestadores médicos) o catálogo compartido. |
| **Mapeo con OSSUM COR** | OSSUM COR cuenta con `Doctor` / `Surgeon` (ID, matrícula, especialidad). Se requiere un campo opcional `ossum_doctor_id` o resolución por matching difuso de texto normalizado. |

---

### 2.4. Instituciones y Clientes (Financiadores / Obras Sociales)

| Atributo | Detalle en Gestión IQ |
|---|---|
| **Modelo y Tabla Real** | `reportes.lugar_cirugia` (Institución/Sanatorio, TEXT) y `reportes.cliente` (Financiador/Prepaga, TEXT). Tablas catálogo `public.clientes` y `public.localidades`. |
| **Estructura en DB** | Desnormalizado en `reportes`. No existe relación de foreign key rígida para evitar bloquear la carga rápida en quirófano. |
| **Campos Sensibles** | Convenios comerciales o emails corporativos en `clientes.email_cliente`. |
| **Fuente de Verdad** | OSSUM COR para clientes/instituciones habilitadas; Gestión IQ para el registro operativo del lugar físico donde se realizó la cirugía. |
| **Mapeo con OSSUM COR** | En OSSUM COR `Institution` (Sanatorio) y `HealthInsurance` / `Client` (Obra Social) son entidades separadas con ID único. En Gestión IQ: `lugar_cirugia` $\leftrightarrow$ `Institution.name`; `cliente` $\leftrightarrow$ `Client.name`. |

---

### 2.5. Coordinadores y Responsables

| Atributo | Detalle en Gestión IQ |
|---|---|
| **Modelo y Tabla Real** | `auth.users` (Supabase Auth) [Verificado]. |
| **Campos en Tablas** | - `logistica_informes_diarios.responsable_user_id` (UUID $\rightarrow$ `auth.users.id`).<br>- `logistica_guias_envio.created_by_user_id` (UUID $\rightarrow$ `auth.users.id`).<br>- Roles asignados en `raw_app_meta_data->>'role'`. |
| **Campos Sensibles** | Email, UUID de autenticación, hash de contraseñas (inaccesible vía PostgREST). |
| **Fuente de Verdad** | Gestión IQ para sus usuarios internos; OSSUM COR para sus coordinadores. |
| **Mapeo con OSSUM COR** | Mapeo mediante correo electrónico corporativo o UUID de federación. |

---

### 2.6. Estados Quirúrgicos

| Atributo | Detalle en Gestión IQ |
|---|---|
| **Modelo y Tabla Real** | `reportes.estado` y `reportes.estado_pago` [Verificado]. |
| **Valores Permitidos** | - `reportes.estado`: `'Pendiente'`, `'Enviado'`, `'Expirado'` (Check constraint SQL `reportes_estado_check`).<br>- `reportes.estado_pago`: `'Pendiente'`, `'Pagado'` (Check constraint SQL `chk_estado_pago`). |
| **Semántica Operativa** | - `'Pendiente'`: Cirugía agendada o realizada, pero cuya Ficha Digital aún no ha sido completada ni firmada por el instrumentador.<br>- `'Enviado'`: Ficha completada, firmada y con evidencias cargadas.<br>- `'Expirado'`: Enlace temporal de ficha vencido sin completar. |
| **Mapeo con OSSUM COR** | OSSUM COR suele poseer un ciclo de vida más extenso (ej: `PROGRAMADA` $\rightarrow$ `CONFIRMADA` $\rightarrow$ `EN_CURSO` $\rightarrow$ `REALIZADA` $\rightarrow$ `CERRADA_OPERATIVAMENTE` $\rightarrow$ `FACTURADA`). Se requiere una matriz de homologación de estados. |

---

### 2.7. Fechas y Programación

| Atributo | Detalle en Gestión IQ |
|---|---|
| **Campos en DB** | - `fecha_cirugia` (DATE): Fecha pautada o ejecutada.<br>- `fecha_envio` (DATE): Fecha en que se completó la ficha.<br>- `created_at` (TIMESTAMPTZ): Registro de la cirugía en el sistema. |
| **Zona Horaria** | Configurado en frontend y Edge Functions como `America/Argentina/Buenos_Aires` (ART, UTC-3). |
| **Mapeo con OSSUM COR** | Todas las APIs REST deben transmitir marcas temporales en estándar ISO 8601 UTC (`YYYY-MM-DDTHH:mm:ssZ`). |

---

### 2.8. Autorizaciones y Trazabilidad de Acceso

| Atributo | Detalle en Gestión IQ |
|---|---|
| **Modelo y Tablas** | `reportes.token` (UUID), `short_links` (short_code), `ficha_access_events`, `ficha_access_logs`. |
| **Mecanismo** | El instrumentador accede mediante un token opaco o enlace corto (`/f/:short_code` $\rightarrow$ `/ficha/:token`). Al firmar, se almacena `url_firma` (en el bucket `firmas`) y se guarda `acepta_terminos = true`. |
| **Trazabilidad** | `ficha_access_logs` registra `ip_address`, `user_agent`, `opened_at` y `instrumentador_dni`. |

---

### 2.9. Remitos, Consumos y Recursos Operativos

| Atributo | Detalle en Gestión IQ |
|---|---|
| **Modelo y Tablas** | 1. `public.logistica_controles`: Controles de consumo post-cirugía y conteo de piezas.<br>2. `public.logistica_informes_diarios` y `logistica_informe_movimientos`: Jornadas logísticas diarias, entrega y retiro de cajas de instrumental.<br>3. `public.logistica_guias_envio`: Remitos y guías de transporte (formulario REG03-01-01-C).<br>4. `public.cajas_codigos`, `cajas_diccionario`, `cajas_knowledge`: Catálogo e inventario de cajas de instrumental quirúrgico. |
| **Campos Clave** | `cantidad_cajas`, `cantidad_bultos`, `tipo_movimiento`, `numero_guia`, `transporte`, `destino`, `resultado`, `tiene_pendiente`, `cantidad_pendiente`. |
| **Fuente de Verdad** | Gestión IQ es la fuente de verdad de la **operación logística física en territorio y depósito** (entrega, retiro y consumo real de implantes). |
| **Mapeo con OSSUM COR** | OSSUM COR puede consumir los remitos generados y el estado de entrega/retiro de materiales para habilitar la facturación de la cirugía. |

---

## 3. Matriz de Homologación de Entidades (Gestión IQ $\leftrightarrow$ OSSUM COR)

| Concepto de Negocio | Modelo en Gestión IQ | Modelo Esperado en OSSUM COR | Discrepancia Arquitectónica | Estado de Mapeo |
|---|---|---|---|---|
| **Cirugía / Expediente** | `public.reportes` (`id` BIGINT, `id_cirugia` TEXT) | `Surgery` / `File` (UUID) | Identificador entero en IQ vs UUID en OSSUM. IQ no almacena número de expediente formal de OSSUM. | [Pendiente]: Agregar `external_id` / `ossum_file_id` en IQ. |
| **Paciente** | `reportes.paciente` (TEXT desnormalizado) | `Patient` (Tabla relacional con UUID, DNI, etc.) | IQ no tiene tabla normalizada. Solo recibe string de nombre. | [Verificado]: Requiere transformación a string plano en IQ. |
| **Cirujano** | `reportes.medico` (TEXT) | `Doctor` (Tabla relacional con Matrícula) | IQ no valida matrícula médica ni IDs externos. | [Pendiente]: Homologar por nombre o mapeo relacional. |
| **Sanatorio / Clínica** | `reportes.lugar_cirugia` (TEXT) | `Institution` (Tabla relacional) | IQ es un campo de texto libre con sugerencias. | [Pendiente]: Diccionario de equivalencias. |
| **Obra Social / Prepaga** | `reportes.cliente` (TEXT) | `Client` / `HealthInsurance` (Tabla relacional) | IQ almacena la denominación comercial como texto. | [Pendiente]: Catálogo de clientes normalizado. |
| **Instrumentador** | `public.instrumentadores` (`dni` PK, `nombre_completo`) | `SurgicalTechnician` / `Staff` | IQ usa `dni` como PK de tipo TEXT. Alta compatibilidad si OSSUM usa DNI. | [Verificado]: Compatible mediante matching por DNI. |
| **Cajas e Instrumental** | `public.cajas_codigos` (`codigo` UNIQUE) | `Box` / `InstrumentSet` | IQ tiene codificación única por set (ej: 'OS-35-01'). | [Verificado]: Alta compatibilidad por código unívoco. |
| **Remito / Guía Logística** | `public.logistica_guias_envio` | `DispatchNote` / `Waybill` | IQ almacena metadatos y PDF generado. | [Verificado]: Compatible para lectura/descarga. |
| **Firma Digital Ficha** | `reportes.url_firma` (Bucket `firmas`) | `DigitalSignature` / `Attachment` | IQ almacena imagen PNG de trazado manuscrito. | [Verificado]: URL descargable o exportable. |
| **Liquidación / Pago** | `ordenes_de_pago`, `pagos` | `PaymentOrder` / `FeeSettlement` | Dominio estrictamente interno de Districorr. No debe sincronizarse bidireccionalmente. | [Restricción]: Excluido de sincronización pública. |

---

## 4. Campos Faltantes en Gestión IQ para Integración Nativa

Para soportar una integración limpia y resiliente con OSSUM COR sin romper la base de datos actual, se identifican las siguientes necesidades estructurales:

1. **`reportes.external_id` (TEXT / UUID, Nullable, Indexado):**  
   Permitirá almacenar el identificador único del expediente o cirugía de OSSUM COR, evitando duplicados y garantizando idempotencia.
2. **`reportes.updated_at` (TIMESTAMPTZ, Default NOW()):**  
   Actualmente `reportes` tiene `created_at`, pero **carece de una columna `updated_at` con trigger automático**. Esto dificulta la sincronización incremental eficiente (Change Data Capture / delta sync) basada en marcas de tiempo.
3. **`reportes.sync_status` (TEXT, Default 'local'):**  
   Permitirá auditar si el registro fue creado por el frontend de Gestión IQ o ingestando vía API desde OSSUM COR (`'synced_from_ossum'`).
