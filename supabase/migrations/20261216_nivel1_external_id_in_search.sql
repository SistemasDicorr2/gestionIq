-- Migration: 20261216_nivel1_external_id_in_search.sql
-- Nivel 1: Exponer external_id en search_reportes_avanzado para mostrar el badge OSSUM en la tabla principal de Gestión IQ.

BEGIN;

DROP FUNCTION IF EXISTS public.search_reportes_avanzado(
    text, text, text, text, date, date, text, integer, integer, integer, integer, integer, integer
);

CREATE OR REPLACE FUNCTION public.search_reportes_avanzado(
    p_paciente text DEFAULT NULL::text,
    p_medico text DEFAULT NULL::text,
    p_instrumentador text DEFAULT NULL::text,
    p_estado text DEFAULT 'todos'::text,
    p_start_date date DEFAULT NULL::date,
    p_end_date date DEFAULT NULL::date,
    p_date_filter_field text DEFAULT 'fecha_cirugia'::text,
    p_rating_puntualidad_max integer DEFAULT NULL::integer,
    p_rating_condiciones_max integer DEFAULT NULL::integer,
    p_rating_asesoramiento_max integer DEFAULT NULL::integer,
    p_rating_evaluacion_general_max integer DEFAULT NULL::integer,
    p_page integer DEFAULT 1,
    p_items_per_page integer DEFAULT 10
)
RETURNS TABLE(
    id bigint,
    cliente text,
    paciente text,
    medico text,
    instrumentador text,
    lugar_cirugia text,
    fecha_cirugia date,
    tipo_cirugia text,
    material text,
    observaciones text,
    info_adicional text,
    estado text,
    created_at timestamp with time zone,
    token uuid,
    set_completo boolean,
    informe_faltante boolean,
    rating_puntualidad smallint,
    rating_condiciones smallint,
    rating_asesoramiento smallint,
    rating_evaluacion_general smallint,
    representante_ventas text,
    tipo_logistica text,
    transporte_utilizado text,
    acepta_terminos boolean,
    instrumentador_completado text,
    url_firma text,
    consumo_realizado text,
    fecha_envio timestamp with time zone,
    email_cliente text,
    mensaje_inicio text,
    id_cirugia text,
    duracion_cirugia text,
    instrumentador_dni text,
    puntaje_iq numeric,
    clasificacion_cirugia text,
    estado_pago text,
    pago_id bigint,
    monto_a_pagar numeric,
    total_count bigint,
    external_id text
)
LANGUAGE plpgsql
AS $function$
DECLARE
    query_sql TEXT;
    where_clause TEXT := '';
    offset_val INT;
    date_column TEXT;
BEGIN
    IF p_date_filter_field = 'fecha_envio' THEN
        date_column := 'r.fecha_envio';
    ELSE
        date_column := 'r.fecha_cirugia';
    END IF;

    IF p_paciente IS NOT NULL AND p_paciente <> '' THEN where_clause := where_clause || ' AND r.paciente ILIKE ''%'' || ' || quote_literal(p_paciente) || ' || ''%'''; END IF;
    IF p_medico IS NOT NULL AND p_medico <> '' THEN where_clause := where_clause || ' AND r.medico ILIKE ''%'' || ' || quote_literal(p_medico) || ' || ''%'''; END IF;
    IF p_instrumentador IS NOT NULL AND p_instrumentador <> '' THEN where_clause := where_clause || ' AND r.instrumentador_completado ILIKE ''%'' || ' || quote_literal(p_instrumentador) || ' || ''%'''; END IF;
    IF p_estado IS NOT NULL AND p_estado <> 'todos' AND p_estado <> '' THEN where_clause := where_clause || ' AND r.estado = ' || quote_literal(p_estado); END IF;
    IF p_start_date IS NOT NULL THEN where_clause := where_clause || ' AND ' || date_column || ' >= ' || quote_literal(p_start_date::TEXT); END IF;
    IF p_end_date IS NOT NULL THEN where_clause := where_clause || ' AND ' || date_column || ' <= ' || quote_literal(p_end_date::TEXT); END IF;
    IF p_rating_puntualidad_max IS NOT NULL THEN where_clause := where_clause || ' AND r.rating_puntualidad <= ' || p_rating_puntualidad_max; END IF;
    IF p_rating_condiciones_max IS NOT NULL THEN where_clause := where_clause || ' AND r.rating_condiciones <= ' || p_rating_condiciones_max; END IF;
    IF p_rating_asesoramiento_max IS NOT NULL THEN where_clause := where_clause || ' AND r.rating_asesoramiento <= ' || p_rating_asesoramiento_max; END IF;
    IF p_rating_evaluacion_general_max IS NOT NULL THEN where_clause := where_clause || ' AND r.rating_evaluacion_general <= ' || p_rating_evaluacion_general_max; END IF;

    offset_val := (p_page - 1) * p_items_per_page;

    query_sql := '
        SELECT 
            r.id, r.cliente, r.paciente, r.medico, r.instrumentador, r.lugar_cirugia,
            r.fecha_cirugia, r.tipo_cirugia, r.material, r.observaciones, r.info_adicional,
            r.estado, r.created_at, r.token, r.set_completo, r.informe_faltante,
            r.rating_puntualidad, r.rating_condiciones, r.rating_asesoramiento, r.rating_evaluacion_general,
            r.representante_ventas, r.tipo_logistica, r.transporte_utilizado, r.acepta_terminos,
            r.instrumentador_completado, r.url_firma, r.consumo_realizado, r.fecha_envio,
            r.email_cliente, r.mensaje_inicio, r.id_cirugia, r.duracion_cirugia,
            r.instrumentador_dni, r.puntaje_iq, r.clasificacion_cirugia, r.estado_pago,
            r.pago_id, r.monto_a_pagar,
            count(*) OVER() as total_count,
            r.external_id
        FROM public.reportes r
        WHERE 1=1' || where_clause || '
        ORDER BY r.created_at DESC
        LIMIT ' || p_items_per_page || '
        OFFSET ' || offset_val;

    RETURN QUERY EXECUTE query_sql;
END;
$function$;

GRANT EXECUTE ON FUNCTION public.search_reportes_avanzado(
    text, text, text, text, date, date, text, integer, integer, integer, integer, integer, integer
) TO authenticated, anon, service_role;

COMMIT;
