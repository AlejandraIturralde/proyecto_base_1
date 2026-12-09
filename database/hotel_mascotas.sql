--
-- PostgreSQL database dump
--

\restrict PLfzJejwc0OcaGmlIh2QvPBcyOZT0Z7OsMtI3xor6TUZ4KoagZegAtbMpiNEKTh

-- Dumped from database version 18.3
-- Dumped by pg_dump version 18.3

-- Started on 2026-12-09 00:01:21

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- TOC entry 301 (class 1255 OID 33282)
-- Name: fn_activar_alojamiento(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fn_activar_alojamiento(p_id_alojamiento integer) RETURNS boolean
    LANGUAGE plpgsql
    AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM alojamiento
        WHERE id_alojamiento = p_id_alojamiento
    ) THEN
        RAISE EXCEPTION 'El alojamiento no existe';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM alojamiento_categoria_aceptada
        WHERE id_alojamiento = p_id_alojamiento
          AND estado = TRUE
    ) THEN
        RAISE EXCEPTION
            'Debe configurar al menos una categoría de mascota aceptada';
    END IF;

    UPDATE alojamiento
    SET activo = TRUE,
        fecha_publicacion = COALESCE(fecha_publicacion, CURRENT_TIMESTAMP)
    WHERE id_alojamiento = p_id_alojamiento;

    RETURN TRUE;
END;
$$;


--
-- TOC entry 316 (class 1255 OID 40966)
-- Name: fn_alojamiento_disponible(integer, date, date, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fn_alojamiento_disponible(p_id_alojamiento integer, p_fecha_ingreso date, p_fecha_salida date, p_id_reserva_excluir integer DEFAULT NULL::integer) RETURNS boolean
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_capacidad INTEGER;
    v_ocupadas INTEGER;
BEGIN

    IF p_fecha_salida <= p_fecha_ingreso THEN
        RETURN FALSE;
    END IF;

    SELECT a.capacidad_total
    INTO v_capacidad
    FROM alojamiento a
    JOIN cuidador c
        ON c.id_cuidador = a.id_cuidador
    WHERE a.id_alojamiento = p_id_alojamiento
      AND a.activo = TRUE
      AND c.estado_verificacion = 'VERIFICADO';

    IF v_capacidad IS NULL THEN
        RETURN FALSE;
    END IF;

    SELECT COUNT(*)
    INTO v_ocupadas
    FROM reserva r
    WHERE r.id_alojamiento = p_id_alojamiento
      AND r.estado_reserva IN (
          'ACEPTADA',
          'EN_CURSO'
      )
      AND r.id_reserva <>
          COALESCE(p_id_reserva_excluir, -1)
      AND r.fecha_ingreso < p_fecha_salida
      AND r.fecha_salida > p_fecha_ingreso;

    RETURN v_ocupadas < v_capacidad;

END;
$$;


--
-- TOC entry 298 (class 1255 OID 33211)
-- Name: fn_auditar_cambios(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fn_auditar_cambios() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_id_registro INTEGER;
    v_anterior JSONB;
    v_nuevo JSONB;
BEGIN
    IF TG_OP = 'INSERT' THEN
        v_nuevo := TO_JSONB(NEW) - 'contrasena_hash';
        v_id_registro := NULLIF(v_nuevo ->> TG_ARGV[0], '')::INTEGER;

    ELSIF TG_OP = 'UPDATE' THEN
        v_anterior := TO_JSONB(OLD) - 'contrasena_hash';
        v_nuevo := TO_JSONB(NEW) - 'contrasena_hash';
        v_id_registro := NULLIF(v_nuevo ->> TG_ARGV[0], '')::INTEGER;

    ELSE
        v_anterior := TO_JSONB(OLD) - 'contrasena_hash';
        v_id_registro := NULLIF(v_anterior ->> TG_ARGV[0], '')::INTEGER;
    END IF;

    INSERT INTO control_cambios (
        usuario_bd,
        fecha_hora,
        accion,
        tabla_afectada,
        id_registro_afectado,
        descripcion
    )
    VALUES (
        CURRENT_USER,
        NOW(),
        TG_OP,
        TG_TABLE_NAME,
        v_id_registro,
        CASE
            WHEN TG_OP = 'INSERT' THEN
                'Nuevo: ' || v_nuevo::TEXT

            WHEN TG_OP = 'UPDATE' THEN
                'Anterior: ' || v_anterior::TEXT ||
                ' | Nuevo: ' || v_nuevo::TEXT

            ELSE
                'Eliminado: ' || v_anterior::TEXT
        END
    );

    IF TG_OP = 'DELETE' THEN
        RETURN OLD;
    END IF;

    RETURN NEW;
END;
$$;


--
-- TOC entry 285 (class 1255 OID 33199)
-- Name: fn_categoria_mascota(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fn_categoria_mascota(p_id_mascota integer) RETURNS integer
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_id_categoria INTEGER;
BEGIN
    SELECT c.id_categoria
    INTO v_id_categoria
    FROM mascota m
    JOIN categoria_tamano c ON c.id_especie = m.id_especie
    WHERE m.id_mascota = p_id_mascota
      AND m.peso_kg >= c.peso_min_kg
      AND (c.peso_max_kg IS NULL OR m.peso_kg < c.peso_max_kg)
    ORDER BY c.peso_min_kg DESC
    LIMIT 1;

    IF v_id_categoria IS NULL THEN
        RAISE EXCEPTION 'No existe una categoría de tamaño compatible con la mascota';
    END IF;

    RETURN v_id_categoria;
END;
$$;


--
-- TOC entry 284 (class 1255 OID 33197)
-- Name: fn_evitar_solapamiento_categorias(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fn_evitar_solapamiento_categorias() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
    IF EXISTS (
        SELECT 1
        FROM categoria_tamano c
        WHERE c.id_especie = NEW.id_especie
          AND c.id_categoria <> COALESCE(NEW.id_categoria, -1)
          AND numrange(c.peso_min_kg, c.peso_max_kg, '[)')
              && numrange(NEW.peso_min_kg, NEW.peso_max_kg, '[)')
    ) THEN
        RAISE EXCEPTION 'El rango de peso se cruza con otra categoría de la misma especie';
    END IF;

    RETURN NEW;
END;
$$;


--
-- TOC entry 321 (class 1255 OID 40972)
-- Name: fn_registrar_accesorio_entregado(character varying, character varying, integer, character varying, character varying, text, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fn_registrar_accesorio_entregado(p_nombre_accesorio character varying, p_descripcion character varying, p_cantidad integer, p_estado_entrega character varying, p_estado_devolucion character varying, p_observaciones text, p_id_reserva integer) RETURNS integer
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_id INTEGER;
BEGIN
    INSERT INTO accesorio_entregado (
        nombre_accesorio,
        descripcion,
        cantidad,
        estado_entrega,
        estado_devolucion,
        observaciones,
        id_reserva
    )
    VALUES (
        p_nombre_accesorio,
        p_descripcion,
        p_cantidad,
        p_estado_entrega,
        p_estado_devolucion,
        p_observaciones,
        p_id_reserva
    );

    SELECT MAX(id_accesorio_entregado)
    INTO v_id
    FROM accesorio_entregado;

    RETURN v_id;
END;
$$;


--
-- TOC entry 315 (class 1255 OID 40964)
-- Name: fn_registrar_alojamiento(character varying, character varying, text, character varying, character varying, character varying, character varying, integer, numeric, boolean, boolean, boolean, text, boolean, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fn_registrar_alojamiento(p_nombre character varying, p_tipo_alojamiento character varying, p_descripcion text, p_provincia character varying, p_ciudad character varying, p_direccion character varying, p_referencia character varying, p_capacidad_total integer, p_precio_noche numeric, p_tiene_patio boolean, p_tiene_cerramiento boolean, p_convive_con_mascotas boolean, p_reglas_generales text, p_ofrece_transporte boolean, p_id_cuidador integer) RETURNS integer
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_id_alojamiento INTEGER;
BEGIN

    INSERT INTO alojamiento (
        nombre,
        tipo_alojamiento,
        descripcion,
        provincia,
        ciudad,
        direccion,
        referencia,
        capacidad_total,
        precio_noche,
        tiene_patio,
        tiene_cerramiento,
        convive_con_mascotas,
        reglas_generales,
        ofrece_transporte,
        activo,
        id_cuidador
    )
    VALUES (
        p_nombre,
        p_tipo_alojamiento,
        p_descripcion,
        p_provincia,
        p_ciudad,
        p_direccion,
        p_referencia,
        p_capacidad_total,
        p_precio_noche,
        p_tiene_patio,
        p_tiene_cerramiento,
        p_convive_con_mascotas,
        p_reglas_generales,
        p_ofrece_transporte,
        FALSE,
        p_id_cuidador
    );

    SELECT MAX(id_alojamiento)
    INTO v_id_alojamiento
    FROM alojamiento;

    RETURN v_id_alojamiento;

END;
$$;


--
-- TOC entry 307 (class 1255 OID 33299)
-- Name: fn_registrar_caracteristica(character varying, text, character varying, boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fn_registrar_caracteristica(p_nombre_caracteristica character varying, p_descripcion text, p_categoria character varying, p_estado boolean) RETURNS integer
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_id INTEGER;
BEGIN
    INSERT INTO caracteristica (
        nombre_caracteristica,
        descripcion,
        categoria,
        estado
    )
    VALUES (
        p_nombre_caracteristica,
        p_descripcion,
        p_categoria,
        p_estado
    );

    SELECT MAX(id_caracteristica)
    INTO v_id
    FROM caracteristica;

    RETURN v_id;
END;
$$;


--
-- TOC entry 300 (class 1255 OID 33281)
-- Name: fn_registrar_categoria_aceptada(integer, text, integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fn_registrar_categoria_aceptada(p_cantidad_maxima integer, p_observaciones text, p_id_alojamiento integer, p_id_categoria integer) RETURNS integer
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_id_aceptacion INTEGER;
BEGIN
    IF p_cantidad_maxima IS NULL OR p_cantidad_maxima <= 0 THEN
        RAISE EXCEPTION 'La cantidad máxima debe ser mayor que cero';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM alojamiento
        WHERE id_alojamiento = p_id_alojamiento
    ) THEN
        RAISE EXCEPTION 'El alojamiento indicado no existe';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM categoria_tamano
        WHERE id_categoria = p_id_categoria
    ) THEN
        RAISE EXCEPTION 'La categoría indicada no existe';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM alojamiento_categoria_aceptada
        WHERE id_alojamiento = p_id_alojamiento
          AND id_categoria = p_id_categoria
          AND estado = TRUE
    ) THEN
        RAISE EXCEPTION 'La categoría ya está configurada para este alojamiento';
    END IF;

    INSERT INTO alojamiento_categoria_aceptada (
        cantidad_maxima,
        observaciones,
        estado,
        id_alojamiento,
        id_categoria
    )
    VALUES (
        p_cantidad_maxima,
        NULLIF(TRIM(p_observaciones), ''),
        TRUE,
        p_id_alojamiento,
        p_id_categoria
    )
    RETURNING id_aceptacion
    INTO v_id_aceptacion;

    RETURN v_id_aceptacion;
END;
$$;


--
-- TOC entry 309 (class 1255 OID 33301)
-- Name: fn_registrar_categoria_tamano(character varying, numeric, numeric, text, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fn_registrar_categoria_tamano(p_nombre_categoria character varying, p_peso_min_kg numeric, p_peso_max_kg numeric, p_descripcion text, p_id_especie integer) RETURNS integer
    LANGUAGE plpgsql
    AS $$

DECLARE

    v_id INTEGER;

BEGIN

    INSERT INTO categoria_tamano (

        nombre_categoria,
        peso_min_kg,
        peso_max_kg,
        descripcion,
        id_especie

    )

    VALUES (

        p_nombre_categoria,
        p_peso_min_kg,
        p_peso_max_kg,
        p_descripcion,
        p_id_especie

    );

    SELECT MAX(id_categoria)
    INTO v_id
    FROM categoria_tamano;

    RETURN v_id;

END;
$$;


--
-- TOC entry 312 (class 1255 OID 40969)
-- Name: fn_registrar_contacto_emergencia(character varying, character varying, character varying, boolean, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fn_registrar_contacto_emergencia(p_nombre_contacto character varying, p_telefono_contacto character varying, p_parentesco character varying, p_es_contacto_principal boolean, p_id_usuario integer) RETURNS integer
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_id INTEGER;
BEGIN
    IF p_es_contacto_principal = TRUE THEN
        UPDATE contacto_emergencia
        SET es_contacto_principal = FALSE
        WHERE id_usuario = p_id_usuario;
    END IF;

    INSERT INTO contacto_emergencia (
        nombre_contacto,
        telefono_contacto,
        parentesco,
        es_contacto_principal,
        id_usuario
    )
    VALUES (
        p_nombre_contacto,
        p_telefono_contacto,
        p_parentesco,
        p_es_contacto_principal,
        p_id_usuario
    );

    SELECT MAX(id_contacto_emergencia)
    INTO v_id
    FROM contacto_emergencia;

    RETURN v_id;
END;
$$;


--
-- TOC entry 323 (class 1255 OID 40965)
-- Name: fn_registrar_cuidador(text, text, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fn_registrar_cuidador(p_descripcion_perfil text, p_experiencia text, p_id_usuario integer) RETURNS integer
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_id_cuidador INTEGER;
BEGIN
    IF p_descripcion_perfil IS NULL
       OR BTRIM(p_descripcion_perfil) = '' THEN

        RAISE EXCEPTION
            'La descripción del espacio es obligatoria.';
    END IF;

    IF p_experiencia IS NULL
       OR BTRIM(p_experiencia) = '' THEN

        RAISE EXCEPTION
            'La experiencia cuidando mascotas es obligatoria.';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM usuario
        WHERE id_usuario = p_id_usuario
          AND activo = TRUE
    ) THEN
        RAISE EXCEPTION
            'El usuario no existe o está inactivo.';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM cuidador
        WHERE id_usuario = p_id_usuario
    ) THEN
        RAISE EXCEPTION
            'El usuario ya tiene un perfil de cuidador.';
    END IF;

    INSERT INTO cuidador (
        descripcion_perfil,
        experiencia,
        fecha_solicitud,
        estado_verificacion,
        fecha_verificacion,
        observacion,
        id_usuario,
        id_administrador_verificador
    )
    VALUES (
        BTRIM(p_descripcion_perfil),
        BTRIM(p_experiencia),
        CURRENT_TIMESTAMP,
        'VERIFICADO',
        CURRENT_TIMESTAMP,
        'Perfil aprobado automáticamente',
        p_id_usuario,
        NULL
    );

    SELECT MAX(id_cuidador)
    INTO v_id_cuidador
    FROM cuidador
    WHERE id_usuario = p_id_usuario;

    RETURN v_id_cuidador;
END;
$$;


--
-- TOC entry 319 (class 1255 OID 40970)
-- Name: fn_registrar_detalle_cuidado(character varying, character varying, character varying, character varying, text, text, text, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fn_registrar_detalle_cuidado(p_tipo_alimento character varying, p_cantidad_alimento character varying, p_horario_alimentacion character varying, p_horario_paseo character varying, p_cuidados_especiales text, p_comportamiento_importante text, p_observaciones text, p_id_reserva integer) RETURNS integer
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_id INTEGER;
BEGIN
    INSERT INTO detalle_cuidado (
        tipo_alimento,
        cantidad_alimento,
        horario_alimentacion,
        horario_paseo,
        cuidados_especiales,
        comportamiento_importante,
        observaciones,
        id_reserva
    )
    VALUES (
        p_tipo_alimento,
        p_cantidad_alimento,
        p_horario_alimentacion,
        p_horario_paseo,
        p_cuidados_especiales,
        p_comportamiento_importante,
        p_observaciones,
        p_id_reserva
    );

    SELECT MAX(id_detalle_cuidado)
    INTO v_id
    FROM detalle_cuidado;

    RETURN v_id;
END;
$$;


--
-- TOC entry 317 (class 1255 OID 40967)
-- Name: fn_registrar_especie(character varying, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fn_registrar_especie(p_nombre_especie character varying, p_descripcion text) RETURNS integer
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_id INTEGER;
BEGIN
    INSERT INTO especie (
        nombre_especie,
        descripcion
    )
    VALUES (
        p_nombre_especie,
        p_descripcion
    );

    SELECT MAX(id_especie)
    INTO v_id
    FROM especie;

    RETURN v_id;
END;
$$;


--
-- TOC entry 318 (class 1255 OID 40968)
-- Name: fn_registrar_foto_alojamiento(character varying, character varying, integer, boolean, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fn_registrar_foto_alojamiento(p_url_foto character varying, p_descripcion character varying, p_orden_visualizacion integer, p_es_foto_principal boolean, p_id_alojamiento integer) RETURNS integer
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_id INTEGER;
BEGIN
    IF p_es_foto_principal = TRUE THEN
        UPDATE foto_alojamiento
        SET es_foto_principal = FALSE
        WHERE id_alojamiento = p_id_alojamiento;
    END IF;

    INSERT INTO foto_alojamiento (
        url_foto,
        descripcion,
        orden_visualizacion,
        es_foto_principal,
        id_alojamiento
    )
    VALUES (
        p_url_foto,
        p_descripcion,
        p_orden_visualizacion,
        p_es_foto_principal,
        p_id_alojamiento
    );

    SELECT MAX(id_foto)
    INTO v_id
    FROM foto_alojamiento;

    RETURN v_id;
END;
$$;


--
-- TOC entry 314 (class 1255 OID 33307)
-- Name: fn_registrar_mascota(character varying, character, numeric, character varying, boolean, character varying, text, text, text, boolean, character varying, character varying, character varying, text, integer, integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fn_registrar_mascota(p_nombre character varying, p_sexo character, p_peso_kg numeric, p_color character varying, p_esterilizado boolean, p_microchip character varying, p_alergias text, p_enfermedades text, p_comportamiento_general text, p_convive_con_otros boolean, p_nombre_veterinario_contacto character varying, p_telefono_veterinario_contacto character varying, p_raza character varying, p_observaciones text, p_id_usuario integer, p_id_especie integer, p_edad integer) RETURNS integer
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_id_mascota INTEGER;
BEGIN

    INSERT INTO mascota (
        nombre,
        sexo,
        peso_kg,
        color,
        esterilizado,
        microchip,
        alergias,
        enfermedades,
        comportamiento_general,
        convive_con_otros,
        nombre_veterinario_contacto,
        telefono_veterinario_contacto,
        raza,
        observaciones,
        id_usuario,
        id_especie,
        edad
    )
    VALUES (
        p_nombre,
        p_sexo,
        p_peso_kg,
        p_color,
        p_esterilizado,
        p_microchip,
        p_alergias,
        p_enfermedades,
        p_comportamiento_general,
        p_convive_con_otros,
        p_nombre_veterinario_contacto,
        p_telefono_veterinario_contacto,
        p_raza,
        p_observaciones,
        p_id_usuario,
        p_id_especie,
        p_edad
    );

    SELECT MAX(id_mascota)
    INTO v_id_mascota
    FROM mascota;

    RETURN v_id_mascota;

END;
$$;


--
-- TOC entry 308 (class 1255 OID 33300)
-- Name: fn_registrar_mascota_caracteristica(character varying, text, boolean, integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fn_registrar_mascota_caracteristica(p_nivel character varying, p_descripcion text, p_estado boolean, p_id_mascota integer, p_id_caracteristica integer) RETURNS integer
    LANGUAGE plpgsql
    AS $$

DECLARE

    v_id INTEGER;

BEGIN

    INSERT INTO mascota_caracteristica(

        nivel,
        descripcion,
        estado,
        id_mascota,
        id_caracteristica

    )

    VALUES(

        p_nivel,
        p_descripcion,
        p_estado,
        p_id_mascota,
        p_id_caracteristica

    );

    SELECT MAX(id_mascota_caracteristica)

    INTO v_id

    FROM mascota_caracteristica;

    RETURN v_id;

END;
$$;


--
-- TOC entry 311 (class 1255 OID 33303)
-- Name: fn_registrar_mascota_vacuna(date, date, character varying, text, integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fn_registrar_mascota_vacuna(p_fecha_vacunacion date, p_fecha_proxima_dosis date, p_veterinaria_aplicacion character varying, p_observaciones text, p_id_mascota integer, p_id_vacuna integer) RETURNS integer
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_id INTEGER;
BEGIN

    INSERT INTO mascota_vacuna (
        fecha_vacunacion,
        fecha_proxima_dosis,
        veterinaria_aplicacion,
        observaciones,
        id_mascota,
        id_vacuna
    )
    VALUES (
        p_fecha_vacunacion,
        p_fecha_proxima_dosis,
        p_veterinaria_aplicacion,
        p_observaciones,
        p_id_mascota,
        p_id_vacuna
    );

    SELECT MAX(id_mascota_vacuna)
    INTO v_id
    FROM mascota_vacuna;

    RETURN v_id;

END;
$$;


--
-- TOC entry 320 (class 1255 OID 40971)
-- Name: fn_registrar_medicacion_reserva(character varying, character varying, character varying, character varying, date, date, numeric, numeric, numeric, character varying, text, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fn_registrar_medicacion_reserva(p_nombre_medicamento character varying, p_dosis character varying, p_frecuencia character varying, p_horario_medicamento character varying, p_fecha_inicio date, p_fecha_fin date, p_cantidad_entregada numeric, p_cantidad_utilizada numeric, p_cantidad_devuelta numeric, p_unidad_medida character varying, p_indicaciones text, p_id_reserva integer) RETURNS integer
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_id INTEGER;
BEGIN
    INSERT INTO medicacion_reserva (
        nombre_medicamento,
        dosis,
        frecuencia,
        horario_medicamento,
        fecha_inicio,
        fecha_fin,
        cantidad_entregada,
        cantidad_utilizada,
        cantidad_devuelta,
        unidad_medida,
        indicaciones,
        id_reserva
    )
    VALUES (
        p_nombre_medicamento,
        p_dosis,
        p_frecuencia,
        p_horario_medicamento,
        p_fecha_inicio,
        p_fecha_fin,
        p_cantidad_entregada,
        p_cantidad_utilizada,
        p_cantidad_devuelta,
        p_unidad_medida,
        p_indicaciones,
        p_id_reserva
    );

    SELECT MAX(id_medicacion_reserva)
    INTO v_id
    FROM medicacion_reserva;

    RETURN v_id;
END;
$$;


--
-- TOC entry 304 (class 1255 OID 33285)
-- Name: fn_registrar_pago(timestamp without time zone, numeric, character varying, character varying, character varying, character varying, text, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fn_registrar_pago(p_fecha_pago timestamp without time zone, p_monto numeric, p_forma_pago character varying, p_estado_pago character varying, p_numero_comprobante character varying, p_tipo_pago character varying, p_observaciones text, p_id_reserva integer) RETURNS integer
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_id_pago INTEGER;
BEGIN
    INSERT INTO pago (
        fecha_pago,
        monto,
        forma_pago,
        estado_pago,
        numero_comprobante,
        tipo_pago,
        observaciones,
        id_reserva
    )
    VALUES (
        p_fecha_pago,
        p_monto,
        UPPER(TRIM(p_forma_pago)),
        UPPER(TRIM(p_estado_pago)),
        NULLIF(TRIM(p_numero_comprobante), ''),
        UPPER(TRIM(p_tipo_pago)),
        NULLIF(TRIM(p_observaciones), ''),
        p_id_reserva
    )
    RETURNING id_pago
    INTO v_id_pago;

    RETURN v_id_pago;
END;
$$;


--
-- TOC entry 322 (class 1255 OID 40973)
-- Name: fn_registrar_regla_alojamiento_caracteristica(boolean, text, boolean, integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fn_registrar_regla_alojamiento_caracteristica(p_acepta boolean, p_condiciones text, p_estado boolean, p_id_alojamiento integer, p_id_caracteristica integer) RETURNS integer
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_id INTEGER;
BEGIN
    INSERT INTO regla_alojamiento_caracteristica (
        acepta,
        condiciones,
        estado,
        id_alojamiento,
        id_caracteristica
    )
    VALUES (
        p_acepta,
        p_condiciones,
        p_estado,
        p_id_alojamiento,
        p_id_caracteristica
    );

    SELECT MAX(id_regla_caracteristica)
    INTO v_id
    FROM regla_alojamiento_caracteristica;

    RETURN v_id;
END;
$$;


--
-- TOC entry 305 (class 1255 OID 33286)
-- Name: fn_registrar_resena(integer, text, integer, integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fn_registrar_resena(p_calificacion integer, p_comentario text, p_id_reserva integer, p_id_usuario_autor integer, p_id_usuario_evaluado integer) RETURNS integer
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_id_resena INTEGER;
BEGIN
    IF p_calificacion IS NULL
       OR p_calificacion < 1
       OR p_calificacion > 5 THEN
        RAISE EXCEPTION
            'La calificación debe estar entre 1 y 5';
    END IF;

    IF p_id_usuario_autor = p_id_usuario_evaluado THEN
        RAISE EXCEPTION
            'Un usuario no puede calificarse a sí mismo';
    END IF;

    INSERT INTO resena (
        calificacion,
        comentario,
        id_reserva,
        id_usuario_autor,
        id_usuario_evaluado
    )
    VALUES (
        p_calificacion,
        NULLIF(TRIM(p_comentario), ''),
        p_id_reserva,
        p_id_usuario_autor,
        p_id_usuario_evaluado
    )
    RETURNING id_resena
    INTO v_id_resena;

    RETURN v_id_resena;
END;
$$;


--
-- TOC entry 302 (class 1255 OID 33284)
-- Name: fn_registrar_reserva(date, date, text, text, text, numeric, boolean, integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fn_registrar_reserva(p_fecha_ingreso date, p_fecha_salida date, p_mensaje_solicitud text, p_instrucciones_generales text, p_observaciones_recogida text, p_descuento numeric, p_acepta_reglas_alojamiento boolean, p_id_mascota integer, p_id_alojamiento integer) RETURNS integer
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_id_reserva INTEGER;
BEGIN
    INSERT INTO reserva (
        fecha_ingreso,
        fecha_salida,
        estado_reserva,
        mensaje_solicitud,
        instrucciones_generales,
        observaciones_recogida,
        descuento,
        acepta_reglas_alojamiento,
        id_mascota,
        id_alojamiento
    )
    VALUES (
        p_fecha_ingreso,
        p_fecha_salida,
        'SOLICITADA',
        NULLIF(TRIM(p_mensaje_solicitud), ''),
        NULLIF(TRIM(p_instrucciones_generales), ''),
        NULLIF(TRIM(p_observaciones_recogida), ''),
        COALESCE(p_descuento, 0),
        p_acepta_reglas_alojamiento,
        p_id_mascota,
        p_id_alojamiento
    )
    RETURNING id_reserva
    INTO v_id_reserva;

    RETURN v_id_reserva;
END;
$$;


--
-- TOC entry 306 (class 1255 OID 33287)
-- Name: fn_registrar_transporte(character varying, numeric, character varying, character varying, timestamp without time zone, timestamp without time zone, text, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fn_registrar_transporte(p_modalidad character varying, p_precio_acordado numeric, p_direccion_recogida character varying, p_direccion_entrega character varying, p_fecha_hora_recogida timestamp without time zone, p_fecha_hora_entrega timestamp without time zone, p_observaciones text, p_id_reserva integer) RETURNS integer
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_id_transporte INTEGER;
    v_estado_reserva VARCHAR(25);
BEGIN
    SELECT estado_reserva
    INTO v_estado_reserva
    FROM reserva
    WHERE id_reserva = p_id_reserva;

    IF v_estado_reserva IS NULL THEN
        RAISE EXCEPTION
            'La reserva indicada no existe';
    END IF;

    IF v_estado_reserva IN ('CANCELADA', 'RECHAZADA') THEN
        RAISE EXCEPTION
            'No se puede registrar transporte para una reserva cancelada o rechazada';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM transporte
        WHERE id_reserva = p_id_reserva
    ) THEN
        RAISE EXCEPTION
            'La reserva ya tiene un transporte registrado';
    END IF;

    IF p_precio_acordado IS NULL
       OR p_precio_acordado < 0 THEN
        RAISE EXCEPTION
            'El precio acordado no puede ser nulo ni negativo';
    END IF;

    IF p_fecha_hora_recogida IS NOT NULL
       AND p_fecha_hora_entrega IS NOT NULL
       AND p_fecha_hora_entrega <= p_fecha_hora_recogida THEN
        RAISE EXCEPTION
            'La fecha de entrega debe ser posterior a la fecha de recogida';
    END IF;

    INSERT INTO transporte (
        modalidad,
        precio_acordado,
        direccion_recogida,
        direccion_entrega,
        fecha_hora_recogida,
        fecha_hora_entrega,
        estado_transporte,
        observaciones,
        id_reserva
    )
    VALUES (
        UPPER(TRIM(p_modalidad)),
        p_precio_acordado,
        NULLIF(TRIM(p_direccion_recogida), ''),
        NULLIF(TRIM(p_direccion_entrega), ''),
        p_fecha_hora_recogida,
        p_fecha_hora_entrega,
        'PENDIENTE',
        NULLIF(TRIM(p_observaciones), ''),
        p_id_reserva
    )
    RETURNING id_transporte
    INTO v_id_transporte;

    RETURN v_id_transporte;
END;
$$;


--
-- TOC entry 313 (class 1255 OID 33304)
-- Name: fn_registrar_usuario(character varying, character varying, character varying, character varying, character varying, character varying, date, character varying, character varying); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fn_registrar_usuario(p_nombre character varying, p_apellido character varying, p_cedula character varying, p_telefono character varying, p_email character varying, p_contrasena_hash character varying, p_fecha_nacimiento date, p_foto_perfil character varying, p_direccion_domicilio character varying) RETURNS integer
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_id_usuario INTEGER;
BEGIN

    INSERT INTO usuario (
        nombre,
        apellido,
        cedula,
        telefono,
        email,
        contrasena_hash,
        fecha_nacimiento,
        foto_perfil,
        direccion_domicilio,
        rol_sistema,
        activo
    )
    VALUES (
        p_nombre,
        p_apellido,
        p_cedula,
        p_telefono,
        p_email,
        p_contrasena_hash,
        p_fecha_nacimiento,
        p_foto_perfil,
        p_direccion_domicilio,
        'USUARIO',
        TRUE
    );

    SELECT MAX(id_usuario)
    INTO v_id_usuario
    FROM usuario;

    RETURN v_id_usuario;

END;
$$;


--
-- TOC entry 310 (class 1255 OID 33302)
-- Name: fn_registrar_vacuna(character varying, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fn_registrar_vacuna(p_nombre_vacuna character varying, p_descripcion text) RETURNS integer
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_id INTEGER;
BEGIN

    INSERT INTO vacuna (
        nombre_vacuna,
        descripcion
    )
    VALUES (
        p_nombre_vacuna,
        p_descripcion
    );

    SELECT MAX(id_vacuna)
    INTO v_id
    FROM vacuna;

    RETURN v_id;

END;
$$;


--
-- TOC entry 286 (class 1255 OID 33201)
-- Name: fn_validar_alojamiento_publicable(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fn_validar_alojamiento_publicable() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
    NEW.nombre := INITCAP(TRIM(NEW.nombre));
    NEW.ciudad := INITCAP(TRIM(NEW.ciudad));
    NEW.direccion := TRIM(NEW.direccion);

    IF NEW.activo = TRUE THEN
        IF NOT EXISTS (
            SELECT 1
            FROM cuidador c
            WHERE c.id_cuidador = NEW.id_cuidador
              AND c.estado_verificacion = 'VERIFICADO'
        ) THEN
            RAISE EXCEPTION 'El alojamiento solo puede publicarse si el cuidador está verificado';
        END IF;

        IF NOT EXISTS (
            SELECT 1
            FROM alojamiento_categoria_aceptada aca
            WHERE aca.id_alojamiento = NEW.id_alojamiento
              AND aca.estado = TRUE
        ) THEN
            RAISE EXCEPTION 'Debe configurar al menos una categoría de mascota aceptada';
        END IF;

        IF NEW.fecha_publicacion IS NULL THEN
            NEW.fecha_publicacion := CURRENT_TIMESTAMP;
        END IF;
    END IF;

    RETURN NEW;
END;
$$;


--
-- TOC entry 299 (class 1255 OID 33195)
-- Name: fn_validar_mascota_datos(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fn_validar_mascota_datos() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
    IF NEW.nombre IS NULL OR TRIM(NEW.nombre) = '' THEN
        RAISE EXCEPTION 'El nombre de la mascota es obligatorio';
    END IF;

    IF NEW.sexo IS NULL OR NEW.sexo NOT IN ('M', 'H') THEN
        RAISE EXCEPTION 'El sexo debe ser M o H';
    END IF;

    IF NEW.peso_kg IS NULL OR NEW.peso_kg <= 0 THEN
        RAISE EXCEPTION 'El peso debe ser mayor que cero';
    END IF;

    IF NEW.edad IS NULL OR NEW.edad < 0 THEN
        RAISE EXCEPTION 'La edad no puede ser negativa';
    END IF;

    IF NEW.edad > 40 THEN
        RAISE EXCEPTION 'La edad de la mascota no es válida';
    END IF;

    IF NEW.id_usuario IS NULL OR NEW.id_usuario <= 0 THEN
        RAISE EXCEPTION 'El usuario de la mascota es obligatorio';
    END IF;

    IF NEW.id_especie IS NULL OR NEW.id_especie <= 0 THEN
        RAISE EXCEPTION 'La especie de la mascota es obligatoria';
    END IF;

    RETURN NEW;
END;
$$;


--
-- TOC entry 289 (class 1255 OID 33209)
-- Name: fn_validar_medicacion_reserva(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fn_validar_medicacion_reserva() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
    IF COALESCE(NEW.cantidad_utilizada, 0)
       + COALESCE(NEW.cantidad_devuelta, 0)
       > COALESCE(NEW.cantidad_entregada, 0) THEN
        RAISE EXCEPTION 'La cantidad utilizada más la devuelta no puede superar la cantidad entregada';
    END IF;

    RETURN NEW;
END;
$$;


--
-- TOC entry 290 (class 1255 OID 33205)
-- Name: fn_validar_pago(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fn_validar_pago() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_total_reserva NUMERIC(10,2);
    v_total_pagado  NUMERIC(10,2);
BEGIN
    -- Obtener el total acordado de la reserva
    SELECT total_acordado
    INTO v_total_reserva
    FROM reserva
    WHERE id_reserva = NEW.id_reserva;

    IF v_total_reserva IS NULL THEN
        RAISE EXCEPTION
            'La reserva % no existe.',
            NEW.id_reserva;
    END IF;

    -- Solo validar pagos aprobados
    IF NEW.estado_pago = 'APROBADO' THEN

        SELECT COALESCE(SUM(p.monto), 0)
        INTO v_total_pagado
        FROM pago p
        WHERE p.id_reserva = NEW.id_reserva
          AND p.estado_pago = 'APROBADO'
          AND (
              TG_OP = 'INSERT'
              OR p.id_pago <> NEW.id_pago
          );

        v_total_pagado :=
            v_total_pagado + NEW.monto;

        IF v_total_pagado > v_total_reserva THEN
            RAISE EXCEPTION
                'Los pagos aprobados no pueden superar el total de la reserva';
        END IF;
    END IF;

    RETURN NEW;
END;
$$;


--
-- TOC entry 288 (class 1255 OID 33207)
-- Name: fn_validar_resena(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fn_validar_resena() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_estado VARCHAR(25);
    v_propietario INTEGER;
    v_cuidador INTEGER;
BEGIN
    SELECT r.estado_reserva, m.id_usuario, c.id_usuario
    INTO v_estado, v_propietario, v_cuidador
    FROM reserva r
    JOIN mascota m ON m.id_mascota = r.id_mascota
    JOIN alojamiento a ON a.id_alojamiento = r.id_alojamiento
    JOIN cuidador c ON c.id_cuidador = a.id_cuidador
    WHERE r.id_reserva = NEW.id_reserva;

    IF v_estado IS NULL THEN
        RAISE EXCEPTION 'La reserva indicada no existe';
    END IF;

    IF v_estado <> 'FINALIZADA' THEN
        RAISE EXCEPTION 'Solo se puede calificar una reserva finalizada';
    END IF;

    IF NOT (
        (NEW.id_usuario_autor = v_propietario AND NEW.id_usuario_evaluado = v_cuidador)
        OR
        (NEW.id_usuario_autor = v_cuidador AND NEW.id_usuario_evaluado = v_propietario)
    ) THEN
        RAISE EXCEPTION 'La reseña solo puede realizarse entre los participantes de la reserva';
    END IF;

    NEW.comentario := NULLIF(TRIM(NEW.comentario), '');
    RETURN NEW;
END;
$$;


--
-- TOC entry 283 (class 1255 OID 33193)
-- Name: fn_validar_usuario_datos(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fn_validar_usuario_datos() RETURNS trigger
    LANGUAGE plpgsql
    AS $_$
BEGIN
    NEW.nombre := INITCAP(TRIM(NEW.nombre));
    NEW.apellido := INITCAP(TRIM(NEW.apellido));
    NEW.cedula := TRIM(NEW.cedula);
    NEW.telefono := NULLIF(TRIM(NEW.telefono), '');
    NEW.email := LOWER(TRIM(NEW.email));
    NEW.direccion_domicilio := NULLIF(TRIM(NEW.direccion_domicilio), '');

    IF NEW.nombre IS NULL OR LENGTH(NEW.nombre) < 2 THEN
        RAISE EXCEPTION 'El nombre debe tener al menos 2 caracteres';
    END IF;

    IF NEW.apellido IS NULL OR LENGTH(NEW.apellido) < 2 THEN
        RAISE EXCEPTION 'El apellido debe tener al menos 2 caracteres';
    END IF;

    IF NEW.cedula IS NULL OR NEW.cedula !~ '^[0-9]{10}$' THEN
        RAISE EXCEPTION 'La cédula debe contener exactamente 10 números';
    END IF;

    IF NEW.telefono IS NULL OR NEW.telefono !~ '^09[0-9]{8}$' THEN
        RAISE EXCEPTION 'El teléfono debe comenzar con 09 y contener 10 números';
    END IF;

    IF NEW.email IS NULL OR NEW.email !~* '^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$' THEN
        RAISE EXCEPTION 'El correo electrónico no es válido';
    END IF;

    IF NEW.contrasena_hash IS NULL OR LENGTH(TRIM(NEW.contrasena_hash)) < 6 THEN
        RAISE EXCEPTION 'La contraseña debe tener al menos 6 caracteres';
    END IF;

    IF NEW.fecha_nacimiento IS NULL THEN
        RAISE EXCEPTION 'La fecha de nacimiento es obligatoria';
    END IF;

    IF NEW.fecha_nacimiento > CURRENT_DATE THEN
        RAISE EXCEPTION 'La fecha de nacimiento no puede ser futura';
    END IF;

    IF NEW.fecha_nacimiento < CURRENT_DATE - INTERVAL '100 years' THEN
        RAISE EXCEPTION 'La edad no puede superar los 100 años';
    END IF;

    IF NEW.direccion_domicilio IS NULL THEN
        RAISE EXCEPTION 'La dirección es obligatoria';
    END IF;

    IF EXISTS (
        SELECT 1 FROM usuario u
        WHERE u.cedula = NEW.cedula
          AND u.id_usuario <> COALESCE(NEW.id_usuario, -1)
    ) THEN
        RAISE EXCEPTION 'La cédula ya está registrada';
    END IF;

    IF EXISTS (
        SELECT 1 FROM usuario u
        WHERE LOWER(TRIM(u.email)) = NEW.email
          AND u.id_usuario <> COALESCE(NEW.id_usuario, -1)
    ) THEN
        RAISE EXCEPTION 'El correo electrónico ya está registrado';
    END IF;

    RETURN NEW;
END;
$_$;


--
-- TOC entry 303 (class 1255 OID 33203)
-- Name: fn_validar_y_calcular_reserva(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fn_validar_y_calcular_reserva() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_id_categoria INTEGER;
    v_usuario_propietario INTEGER;
    v_usuario_cuidador INTEGER;
    v_precio_actual NUMERIC(10,2);
    v_alojamiento_activo BOOLEAN;
    v_estado_cuidador VARCHAR(20);
    v_noches INTEGER;
    v_subtotal NUMERIC(10,2);
BEGIN
    IF NEW.fecha_salida <= NEW.fecha_ingreso THEN
        RAISE EXCEPTION
            'La fecha de salida debe ser posterior a la fecha de ingreso';
    END IF;

    SELECT m.id_usuario
    INTO v_usuario_propietario
    FROM mascota m
    WHERE m.id_mascota = NEW.id_mascota;

    SELECT
        c.id_usuario,
        a.precio_noche,
        a.activo,
        c.estado_verificacion
    INTO
        v_usuario_cuidador,
        v_precio_actual,
        v_alojamiento_activo,
        v_estado_cuidador
    FROM alojamiento a
    JOIN cuidador c
        ON c.id_cuidador = a.id_cuidador
    WHERE a.id_alojamiento = NEW.id_alojamiento;

    IF v_usuario_propietario IS NULL THEN
        RAISE EXCEPTION 'La mascota indicada no existe';
    END IF;

    IF v_usuario_cuidador IS NULL THEN
        RAISE EXCEPTION 'El alojamiento indicado no existe';
    END IF;

    IF v_usuario_propietario = v_usuario_cuidador THEN
        RAISE EXCEPTION
            'Un usuario no puede reservar su propio alojamiento';
    END IF;

    IF NEW.estado_reserva IN (
        'SOLICITADA',
        'ACEPTADA',
        'EN_CURSO'
    ) THEN

        IF v_alojamiento_activo = FALSE
           OR v_estado_cuidador <> 'VERIFICADO' THEN

            RAISE EXCEPTION
                'El alojamiento no está publicado o su cuidador no está verificado';
        END IF;

        IF NEW.acepta_reglas_alojamiento = FALSE THEN
            RAISE EXCEPTION
                'Debe aceptar las reglas del alojamiento';
        END IF;

        v_id_categoria :=
            fn_categoria_mascota(NEW.id_mascota);

        IF NOT EXISTS (
            SELECT 1
            FROM alojamiento_categoria_aceptada aca
            WHERE aca.id_alojamiento = NEW.id_alojamiento
              AND aca.id_categoria = v_id_categoria
              AND aca.estado = TRUE
        ) THEN
            RAISE EXCEPTION
                'El alojamiento no acepta la categoría de tamaño de esta mascota';
        END IF;

        IF EXISTS (
            SELECT 1
            FROM reserva r
            WHERE r.id_mascota = NEW.id_mascota
              AND r.id_reserva <>
                  COALESCE(NEW.id_reserva, -1)
              AND r.estado_reserva IN (
                  'SOLICITADA',
                  'ACEPTADA',
                  'EN_CURSO'
              )
              AND r.fecha_ingreso < NEW.fecha_salida
              AND r.fecha_salida > NEW.fecha_ingreso
        ) THEN
            RAISE EXCEPTION
                'La mascota ya tiene otra reserva en esas fechas';
        END IF;
    END IF;

    IF NEW.estado_reserva IN (
        'ACEPTADA',
        'EN_CURSO'
    )
    AND NOT fn_alojamiento_disponible(
        NEW.id_alojamiento,
        NEW.fecha_ingreso,
        NEW.fecha_salida,
        NEW.id_reserva
    ) THEN
        RAISE EXCEPTION
            'El alojamiento no tiene capacidad disponible para esas fechas';
    END IF;

    IF TG_OP = 'INSERT' THEN
        NEW.precio_noche_acordado :=
            v_precio_actual;
    END IF;

    NEW.descuento :=
        COALESCE(NEW.descuento, 0);

    v_noches :=
        NEW.fecha_salida - NEW.fecha_ingreso;

    v_subtotal :=
        v_noches * NEW.precio_noche_acordado;

    IF NEW.descuento < 0
       OR NEW.descuento > v_subtotal THEN

        RAISE EXCEPTION
            'El descuento no puede ser negativo ni superar el subtotal';
    END IF;

    NEW.total_acordado :=
        v_subtotal - NEW.descuento;

    IF NEW.estado_reserva = 'ACEPTADA'
       AND NEW.fecha_confirmacion IS NULL THEN

        NEW.fecha_confirmacion :=
            CURRENT_TIMESTAMP;
    END IF;

    RETURN NEW;
END;
$$;


--
-- TOC entry 293 (class 1255 OID 33229)
-- Name: sp_aceptar_reserva(integer, integer); Type: PROCEDURE; Schema: public; Owner: -
--

CREATE PROCEDURE public.sp_aceptar_reserva(IN p_id_reserva integer, IN p_id_usuario_cuidador integer)
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_id_alojamiento INTEGER;
    v_fecha_ingreso DATE;
    v_fecha_salida DATE;
BEGIN
    SELECT r.id_alojamiento, r.fecha_ingreso, r.fecha_salida
    INTO v_id_alojamiento, v_fecha_ingreso, v_fecha_salida
    FROM reserva r
    JOIN alojamiento a ON a.id_alojamiento = r.id_alojamiento
    JOIN cuidador c ON c.id_cuidador = a.id_cuidador
    WHERE r.id_reserva = p_id_reserva
      AND r.estado_reserva = 'SOLICITADA'
      AND c.id_usuario = p_id_usuario_cuidador;

    IF v_id_alojamiento IS NULL THEN
        RAISE EXCEPTION 'La reserva no existe, no está solicitada o no pertenece a este cuidador';
    END IF;

    IF NOT fn_alojamiento_disponible(
        v_id_alojamiento,
        v_fecha_ingreso,
        v_fecha_salida,
        p_id_reserva
    ) THEN
        RAISE EXCEPTION 'No existe capacidad disponible para aceptar la reserva';
    END IF;

    UPDATE reserva
    SET estado_reserva = 'ACEPTADA',
        fecha_confirmacion = CURRENT_TIMESTAMP
    WHERE id_reserva = p_id_reserva;
END;
$$;


--
-- TOC entry 296 (class 1255 OID 33232)
-- Name: sp_actualizar_estados_reserva(); Type: PROCEDURE; Schema: public; Owner: -
--

CREATE PROCEDURE public.sp_actualizar_estados_reserva()
    LANGUAGE plpgsql
    AS $$
BEGIN
    UPDATE reserva
    SET estado_reserva = 'EN_CURSO'
    WHERE estado_reserva = 'ACEPTADA'
      AND CURRENT_DATE >= fecha_ingreso
      AND CURRENT_DATE <= fecha_salida;

    UPDATE reserva
    SET estado_reserva = 'FINALIZADA'
    WHERE estado_reserva IN ('ACEPTADA', 'EN_CURSO')
      AND CURRENT_DATE > fecha_salida;
END;
$$;


--
-- TOC entry 295 (class 1255 OID 33231)
-- Name: sp_cancelar_reserva(integer, integer); Type: PROCEDURE; Schema: public; Owner: -
--

CREATE PROCEDURE public.sp_cancelar_reserva(IN p_id_reserva integer, IN p_id_usuario_solicitante integer)
    LANGUAGE plpgsql
    AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM reserva r
        JOIN mascota m ON m.id_mascota = r.id_mascota
        JOIN alojamiento a ON a.id_alojamiento = r.id_alojamiento
        JOIN cuidador c ON c.id_cuidador = a.id_cuidador
        WHERE r.id_reserva = p_id_reserva
          AND r.estado_reserva IN ('SOLICITADA', 'ACEPTADA')
          AND p_id_usuario_solicitante IN (m.id_usuario, c.id_usuario)
    ) THEN
        RAISE EXCEPTION 'La reserva no puede cancelarse por este usuario o en su estado actual';
    END IF;

    UPDATE reserva
    SET estado_reserva = 'CANCELADA'
    WHERE id_reserva = p_id_reserva;
END;
$$;


--
-- TOC entry 287 (class 1255 OID 33228)
-- Name: sp_despublicar_alojamiento(integer, integer); Type: PROCEDURE; Schema: public; Owner: -
--

CREATE PROCEDURE public.sp_despublicar_alojamiento(IN p_id_alojamiento integer, IN p_id_usuario_cuidador integer)
    LANGUAGE plpgsql
    AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM alojamiento a
        JOIN cuidador c ON c.id_cuidador = a.id_cuidador
        WHERE a.id_alojamiento = p_id_alojamiento
          AND c.id_usuario = p_id_usuario_cuidador
    ) THEN
        RAISE EXCEPTION 'El alojamiento no pertenece al usuario indicado';
    END IF;

    UPDATE alojamiento
    SET activo = FALSE
    WHERE id_alojamiento = p_id_alojamiento;
END;
$$;


--
-- TOC entry 292 (class 1255 OID 33227)
-- Name: sp_publicar_alojamiento(integer, integer); Type: PROCEDURE; Schema: public; Owner: -
--

CREATE PROCEDURE public.sp_publicar_alojamiento(IN p_id_alojamiento integer, IN p_id_usuario_cuidador integer)
    LANGUAGE plpgsql
    AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM alojamiento a
        JOIN cuidador c ON c.id_cuidador = a.id_cuidador
        WHERE a.id_alojamiento = p_id_alojamiento
          AND c.id_usuario = p_id_usuario_cuidador
    ) THEN
        RAISE EXCEPTION 'El alojamiento no pertenece al usuario indicado';
    END IF;

    UPDATE alojamiento
    SET activo = TRUE
    WHERE id_alojamiento = p_id_alojamiento;
END;
$$;


--
-- TOC entry 294 (class 1255 OID 33230)
-- Name: sp_rechazar_reserva(integer, integer); Type: PROCEDURE; Schema: public; Owner: -
--

CREATE PROCEDURE public.sp_rechazar_reserva(IN p_id_reserva integer, IN p_id_usuario_cuidador integer)
    LANGUAGE plpgsql
    AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM reserva r
        JOIN alojamiento a ON a.id_alojamiento = r.id_alojamiento
        JOIN cuidador c ON c.id_cuidador = a.id_cuidador
        WHERE r.id_reserva = p_id_reserva
          AND r.estado_reserva = 'SOLICITADA'
          AND c.id_usuario = p_id_usuario_cuidador
    ) THEN
        RAISE EXCEPTION 'La reserva no existe, no está solicitada o no pertenece a este cuidador';
    END IF;

    UPDATE reserva
    SET estado_reserva = 'RECHAZADA'
    WHERE id_reserva = p_id_reserva;
END;
$$;


--
-- TOC entry 297 (class 1255 OID 33275)
-- Name: sp_refrescar_estadisticas(); Type: PROCEDURE; Schema: public; Owner: -
--

CREATE PROCEDURE public.sp_refrescar_estadisticas()
    LANGUAGE plpgsql
    AS $$
BEGIN
    REFRESH MATERIALIZED VIEW mv_estadisticas_plataforma;
END;
$$;


--
-- TOC entry 291 (class 1255 OID 33226)
-- Name: sp_verificar_cuidador(integer, integer, character varying, text); Type: PROCEDURE; Schema: public; Owner: -
--

CREATE PROCEDURE public.sp_verificar_cuidador(IN p_id_cuidador integer, IN p_id_administrador integer, IN p_estado character varying, IN p_observacion text)
    LANGUAGE plpgsql
    AS $$
BEGIN
    p_estado := UPPER(TRIM(p_estado));

    IF p_estado NOT IN ('VERIFICADO', 'RECHAZADO') THEN
        RAISE EXCEPTION 'El estado debe ser VERIFICADO o RECHAZADO';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM usuario u
        WHERE u.id_usuario = p_id_administrador
          AND u.rol_sistema = 'ADMINISTRADOR'
    ) THEN
        RAISE EXCEPTION 'El usuario indicado no es administrador';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM cuidador c
        WHERE c.id_cuidador = p_id_cuidador
    ) THEN
        RAISE EXCEPTION 'El cuidador no existe';
    END IF;

    UPDATE cuidador
    SET estado_verificacion = p_estado,
        id_administrador_verificador = p_id_administrador,
        fecha_verificacion = CURRENT_TIMESTAMP,
        observacion = p_observacion
    WHERE id_cuidador = p_id_cuidador;

    IF p_estado = 'RECHAZADO' THEN
        UPDATE alojamiento
        SET activo = FALSE
        WHERE id_cuidador = p_id_cuidador;
    END IF;
END;
$$;


SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- TOC entry 254 (class 1259 OID 25427)
-- Name: accesorio_entregado; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.accesorio_entregado (
    id_accesorio_entregado integer NOT NULL,
    nombre_accesorio character varying(150) NOT NULL,
    descripcion character varying(250),
    cantidad integer DEFAULT 1 NOT NULL,
    estado_entrega character varying(100),
    estado_devolucion character varying(100),
    observaciones text,
    id_reserva integer NOT NULL,
    CONSTRAINT accesorio_entregado_cantidad_check CHECK ((cantidad > 0))
);


--
-- TOC entry 253 (class 1259 OID 25426)
-- Name: accesorio_entregado_id_accesorio_entregado_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.accesorio_entregado_id_accesorio_entregado_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- TOC entry 5404 (class 0 OID 0)
-- Dependencies: 253
-- Name: accesorio_entregado_id_accesorio_entregado_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.accesorio_entregado_id_accesorio_entregado_seq OWNED BY public.accesorio_entregado.id_accesorio_entregado;


--
-- TOC entry 224 (class 1259 OID 25075)
-- Name: alojamiento; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.alojamiento (
    id_alojamiento integer NOT NULL,
    nombre character varying(150) NOT NULL,
    tipo_alojamiento character varying(50) NOT NULL,
    descripcion text,
    provincia character varying(100),
    ciudad character varying(100) NOT NULL,
    direccion character varying(250) NOT NULL,
    referencia character varying(250),
    capacidad_total integer NOT NULL,
    precio_noche numeric(10,2) NOT NULL,
    tiene_patio boolean DEFAULT false NOT NULL,
    tiene_cerramiento boolean DEFAULT false NOT NULL,
    convive_con_mascotas boolean DEFAULT false NOT NULL,
    reglas_generales text,
    ofrece_transporte boolean DEFAULT false NOT NULL,
    activo boolean DEFAULT false NOT NULL,
    fecha_publicacion timestamp without time zone DEFAULT CURRENT_TIMESTAMP,
    id_cuidador integer NOT NULL,
    CONSTRAINT alojamiento_capacidad_total_check CHECK ((capacidad_total > 0)),
    CONSTRAINT alojamiento_precio_noche_check CHECK ((precio_noche >= (0)::numeric))
);


--
-- TOC entry 232 (class 1259 OID 25164)
-- Name: alojamiento_categoria_aceptada; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.alojamiento_categoria_aceptada (
    id_aceptacion integer NOT NULL,
    cantidad_maxima integer,
    observaciones text,
    estado boolean DEFAULT true NOT NULL,
    id_alojamiento integer NOT NULL,
    id_categoria integer NOT NULL,
    CONSTRAINT alojamiento_categoria_aceptada_cantidad_maxima_check CHECK (((cantidad_maxima IS NULL) OR (cantidad_maxima > 0)))
);


--
-- TOC entry 231 (class 1259 OID 25163)
-- Name: alojamiento_categoria_aceptada_id_aceptacion_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.alojamiento_categoria_aceptada_id_aceptacion_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- TOC entry 5405 (class 0 OID 0)
-- Dependencies: 231
-- Name: alojamiento_categoria_aceptada_id_aceptacion_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.alojamiento_categoria_aceptada_id_aceptacion_seq OWNED BY public.alojamiento_categoria_aceptada.id_aceptacion;


--
-- TOC entry 223 (class 1259 OID 25074)
-- Name: alojamiento_id_alojamiento_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.alojamiento_id_alojamiento_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- TOC entry 5406 (class 0 OID 0)
-- Dependencies: 223
-- Name: alojamiento_id_alojamiento_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.alojamiento_id_alojamiento_seq OWNED BY public.alojamiento.id_alojamiento;


--
-- TOC entry 234 (class 1259 OID 25191)
-- Name: caracteristica; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.caracteristica (
    id_caracteristica integer NOT NULL,
    nombre_caracteristica character varying(150) NOT NULL,
    descripcion text,
    categoria character varying(50) NOT NULL,
    estado boolean DEFAULT true NOT NULL
);


--
-- TOC entry 233 (class 1259 OID 25190)
-- Name: caracteristica_id_caracteristica_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.caracteristica_id_caracteristica_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- TOC entry 5407 (class 0 OID 0)
-- Dependencies: 233
-- Name: caracteristica_id_caracteristica_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.caracteristica_id_caracteristica_seq OWNED BY public.caracteristica.id_caracteristica;


--
-- TOC entry 230 (class 1259 OID 25142)
-- Name: categoria_tamano; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.categoria_tamano (
    id_categoria integer NOT NULL,
    nombre_categoria character varying(50) NOT NULL,
    peso_min_kg numeric(6,2) NOT NULL,
    peso_max_kg numeric(6,2),
    descripcion text,
    id_especie integer NOT NULL,
    CONSTRAINT categoria_tamano_check CHECK (((peso_max_kg IS NULL) OR (peso_max_kg > peso_min_kg))),
    CONSTRAINT categoria_tamano_peso_min_kg_check CHECK ((peso_min_kg >= (0)::numeric))
);


--
-- TOC entry 229 (class 1259 OID 25141)
-- Name: categoria_tamano_id_categoria_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.categoria_tamano_id_categoria_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- TOC entry 5408 (class 0 OID 0)
-- Dependencies: 229
-- Name: categoria_tamano_id_categoria_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.categoria_tamano_id_categoria_seq OWNED BY public.categoria_tamano.id_categoria;


--
-- TOC entry 246 (class 1259 OID 25330)
-- Name: contacto_emergencia; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.contacto_emergencia (
    id_contacto_emergencia integer NOT NULL,
    nombre_contacto character varying(150) NOT NULL,
    telefono_contacto character varying(20) NOT NULL,
    parentesco character varying(50),
    es_contacto_principal boolean DEFAULT false NOT NULL,
    id_usuario integer NOT NULL
);


--
-- TOC entry 245 (class 1259 OID 25329)
-- Name: contacto_emergencia_id_contacto_emergencia_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.contacto_emergencia_id_contacto_emergencia_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- TOC entry 5409 (class 0 OID 0)
-- Dependencies: 245
-- Name: contacto_emergencia_id_contacto_emergencia_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.contacto_emergencia_id_contacto_emergencia_seq OWNED BY public.contacto_emergencia.id_contacto_emergencia;


--
-- TOC entry 262 (class 1259 OID 25536)
-- Name: control_cambios; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.control_cambios (
    id_control integer NOT NULL,
    usuario_bd character varying(100),
    fecha_hora timestamp without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    accion character varying(20) NOT NULL,
    tabla_afectada character varying(100) NOT NULL,
    id_registro_afectado integer,
    descripcion text,
    CONSTRAINT control_cambios_accion_check CHECK (((accion)::text = ANY ((ARRAY['INSERT'::character varying, 'UPDATE'::character varying, 'DELETE'::character varying])::text[])))
);


--
-- TOC entry 261 (class 1259 OID 25535)
-- Name: control_cambios_id_control_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.control_cambios_id_control_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- TOC entry 5410 (class 0 OID 0)
-- Dependencies: 261
-- Name: control_cambios_id_control_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.control_cambios_id_control_seq OWNED BY public.control_cambios.id_control;


--
-- TOC entry 222 (class 1259 OID 25047)
-- Name: cuidador; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.cuidador (
    id_cuidador integer NOT NULL,
    descripcion_perfil text,
    experiencia text,
    fecha_solicitud timestamp without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    estado_verificacion character varying(20) DEFAULT 'PENDIENTE'::character varying NOT NULL,
    fecha_verificacion timestamp without time zone,
    observacion text,
    id_usuario integer NOT NULL,
    id_administrador_verificador integer,
    CONSTRAINT cuidador_estado_verificacion_check CHECK (((estado_verificacion)::text = ANY ((ARRAY['PENDIENTE'::character varying, 'VERIFICADO'::character varying, 'RECHAZADO'::character varying])::text[])))
);


--
-- TOC entry 221 (class 1259 OID 25046)
-- Name: cuidador_id_cuidador_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.cuidador_id_cuidador_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- TOC entry 5411 (class 0 OID 0)
-- Dependencies: 221
-- Name: cuidador_id_cuidador_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.cuidador_id_cuidador_seq OWNED BY public.cuidador.id_cuidador;


--
-- TOC entry 250 (class 1259 OID 25387)
-- Name: detalle_cuidado; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.detalle_cuidado (
    id_detalle_cuidado integer NOT NULL,
    tipo_alimento character varying(150),
    cantidad_alimento character varying(100),
    horario_alimentacion character varying(150),
    horario_paseo character varying(150),
    cuidados_especiales text,
    comportamiento_importante text,
    observaciones text,
    id_reserva integer NOT NULL
);


--
-- TOC entry 249 (class 1259 OID 25386)
-- Name: detalle_cuidado_id_detalle_cuidado_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.detalle_cuidado_id_detalle_cuidado_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- TOC entry 5412 (class 0 OID 0)
-- Dependencies: 249
-- Name: detalle_cuidado_id_detalle_cuidado_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.detalle_cuidado_id_detalle_cuidado_seq OWNED BY public.detalle_cuidado.id_detalle_cuidado;


--
-- TOC entry 228 (class 1259 OID 25129)
-- Name: especie; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.especie (
    id_especie integer NOT NULL,
    nombre_especie character varying(50) NOT NULL,
    descripcion text
);


--
-- TOC entry 227 (class 1259 OID 25128)
-- Name: especie_id_especie_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.especie_id_especie_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- TOC entry 5413 (class 0 OID 0)
-- Dependencies: 227
-- Name: especie_id_especie_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.especie_id_especie_seq OWNED BY public.especie.id_especie;


--
-- TOC entry 226 (class 1259 OID 25109)
-- Name: foto_alojamiento; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.foto_alojamiento (
    id_foto integer NOT NULL,
    url_foto character varying(500) NOT NULL,
    descripcion character varying(250),
    orden_visualizacion integer,
    es_foto_principal boolean DEFAULT false NOT NULL,
    id_alojamiento integer NOT NULL,
    CONSTRAINT foto_alojamiento_orden_visualizacion_check CHECK (((orden_visualizacion IS NULL) OR (orden_visualizacion > 0)))
);


--
-- TOC entry 225 (class 1259 OID 25108)
-- Name: foto_alojamiento_id_foto_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.foto_alojamiento_id_foto_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- TOC entry 5414 (class 0 OID 0)
-- Dependencies: 225
-- Name: foto_alojamiento_id_foto_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.foto_alojamiento_id_foto_seq OWNED BY public.foto_alojamiento.id_foto;


--
-- TOC entry 238 (class 1259 OID 25235)
-- Name: mascota; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.mascota (
    id_mascota integer NOT NULL,
    nombre character varying(100) NOT NULL,
    sexo character(1) NOT NULL,
    peso_kg numeric(6,2) NOT NULL,
    color character varying(100),
    esterilizado boolean,
    microchip character varying(100),
    alergias text,
    enfermedades text,
    comportamiento_general text,
    convive_con_otros boolean,
    nombre_veterinario_contacto character varying(150),
    telefono_veterinario_contacto character varying(20),
    raza character varying(100),
    observaciones text,
    id_usuario integer NOT NULL,
    id_especie integer NOT NULL,
    edad integer,
    CONSTRAINT mascota_edad_check CHECK ((edad >= 0)),
    CONSTRAINT mascota_peso_kg_check CHECK ((peso_kg > (0)::numeric)),
    CONSTRAINT mascota_sexo_check CHECK ((sexo = ANY (ARRAY['M'::bpchar, 'H'::bpchar])))
);


--
-- TOC entry 240 (class 1259 OID 25264)
-- Name: mascota_caracteristica; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.mascota_caracteristica (
    id_mascota_caracteristica integer NOT NULL,
    nivel character varying(20),
    descripcion text,
    estado boolean DEFAULT true NOT NULL,
    id_mascota integer NOT NULL,
    id_caracteristica integer NOT NULL,
    CONSTRAINT mascota_caracteristica_nivel_check CHECK (((nivel IS NULL) OR ((nivel)::text = ANY ((ARRAY['LEVE'::character varying, 'MODERADO'::character varying, 'ALTO'::character varying])::text[]))))
);


--
-- TOC entry 239 (class 1259 OID 25263)
-- Name: mascota_caracteristica_id_mascota_caracteristica_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.mascota_caracteristica_id_mascota_caracteristica_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- TOC entry 5415 (class 0 OID 0)
-- Dependencies: 239
-- Name: mascota_caracteristica_id_mascota_caracteristica_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.mascota_caracteristica_id_mascota_caracteristica_seq OWNED BY public.mascota_caracteristica.id_mascota_caracteristica;


--
-- TOC entry 237 (class 1259 OID 25234)
-- Name: mascota_id_mascota_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.mascota_id_mascota_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- TOC entry 5416 (class 0 OID 0)
-- Dependencies: 237
-- Name: mascota_id_mascota_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.mascota_id_mascota_seq OWNED BY public.mascota.id_mascota;


--
-- TOC entry 244 (class 1259 OID 25304)
-- Name: mascota_vacuna; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.mascota_vacuna (
    id_mascota_vacuna integer NOT NULL,
    fecha_vacunacion date NOT NULL,
    fecha_proxima_dosis date,
    veterinaria_aplicacion character varying(150),
    observaciones text,
    id_mascota integer NOT NULL,
    id_vacuna integer NOT NULL,
    CONSTRAINT mascota_vacuna_check CHECK (((fecha_proxima_dosis IS NULL) OR (fecha_proxima_dosis >= fecha_vacunacion)))
);


--
-- TOC entry 243 (class 1259 OID 25303)
-- Name: mascota_vacuna_id_mascota_vacuna_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.mascota_vacuna_id_mascota_vacuna_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- TOC entry 5417 (class 0 OID 0)
-- Dependencies: 243
-- Name: mascota_vacuna_id_mascota_vacuna_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.mascota_vacuna_id_mascota_vacuna_seq OWNED BY public.mascota_vacuna.id_mascota_vacuna;


--
-- TOC entry 252 (class 1259 OID 25405)
-- Name: medicacion_reserva; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.medicacion_reserva (
    id_medicacion_reserva integer NOT NULL,
    nombre_medicamento character varying(150) NOT NULL,
    dosis character varying(100) NOT NULL,
    frecuencia character varying(100),
    horario_medicamento character varying(150),
    fecha_inicio date,
    fecha_fin date,
    cantidad_entregada numeric(10,2),
    cantidad_utilizada numeric(10,2),
    cantidad_devuelta numeric(10,2),
    unidad_medida character varying(30),
    indicaciones text,
    id_reserva integer NOT NULL,
    CONSTRAINT medicacion_reserva_cantidad_devuelta_check CHECK (((cantidad_devuelta IS NULL) OR (cantidad_devuelta >= (0)::numeric))),
    CONSTRAINT medicacion_reserva_cantidad_entregada_check CHECK (((cantidad_entregada IS NULL) OR (cantidad_entregada >= (0)::numeric))),
    CONSTRAINT medicacion_reserva_cantidad_utilizada_check CHECK (((cantidad_utilizada IS NULL) OR (cantidad_utilizada >= (0)::numeric))),
    CONSTRAINT medicacion_reserva_check CHECK (((fecha_fin IS NULL) OR (fecha_inicio IS NULL) OR (fecha_fin >= fecha_inicio)))
);


--
-- TOC entry 251 (class 1259 OID 25404)
-- Name: medicacion_reserva_id_medicacion_reserva_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.medicacion_reserva_id_medicacion_reserva_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- TOC entry 5418 (class 0 OID 0)
-- Dependencies: 251
-- Name: medicacion_reserva_id_medicacion_reserva_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.medicacion_reserva_id_medicacion_reserva_seq OWNED BY public.medicacion_reserva.id_medicacion_reserva;


--
-- TOC entry 258 (class 1259 OID 25472)
-- Name: pago; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.pago (
    id_pago integer NOT NULL,
    fecha_registro timestamp without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    fecha_pago timestamp without time zone,
    monto numeric(10,2) NOT NULL,
    forma_pago character varying(30) NOT NULL,
    estado_pago character varying(20) DEFAULT 'PENDIENTE'::character varying NOT NULL,
    numero_comprobante character varying(100),
    tipo_pago character varying(20) NOT NULL,
    observaciones text,
    id_reserva integer NOT NULL,
    CONSTRAINT pago_check CHECK ((((estado_pago)::text <> 'APROBADO'::text) OR (fecha_pago IS NOT NULL))),
    CONSTRAINT pago_estado_pago_check CHECK (((estado_pago)::text = ANY ((ARRAY['PENDIENTE'::character varying, 'APROBADO'::character varying, 'RECHAZADO'::character varying, 'REEMBOLSADO'::character varying, 'ANULADO'::character varying])::text[]))),
    CONSTRAINT pago_monto_check CHECK ((monto > (0)::numeric)),
    CONSTRAINT pago_tipo_pago_check CHECK (((tipo_pago)::text = ANY ((ARRAY['PARCIAL'::character varying, 'COMPLETO'::character varying, 'REEMBOLSO'::character varying])::text[])))
);


--
-- TOC entry 248 (class 1259 OID 25348)
-- Name: reserva; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.reserva (
    id_reserva integer NOT NULL,
    fecha_solicitud timestamp without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    fecha_ingreso date NOT NULL,
    fecha_salida date NOT NULL,
    estado_reserva character varying(25) DEFAULT 'SOLICITADA'::character varying NOT NULL,
    mensaje_solicitud text,
    instrucciones_generales text,
    observaciones_recogida text,
    precio_noche_acordado numeric(10,2) NOT NULL,
    descuento numeric(10,2) DEFAULT 0 NOT NULL,
    total_acordado numeric(10,2),
    acepta_reglas_alojamiento boolean DEFAULT false NOT NULL,
    fecha_confirmacion timestamp without time zone,
    id_mascota integer NOT NULL,
    id_alojamiento integer NOT NULL,
    CONSTRAINT reserva_check CHECK ((fecha_salida >= fecha_ingreso)),
    CONSTRAINT reserva_descuento_check CHECK ((descuento >= (0)::numeric)),
    CONSTRAINT reserva_estado_reserva_check CHECK (((estado_reserva)::text = ANY ((ARRAY['SOLICITADA'::character varying, 'ACEPTADA'::character varying, 'RECHAZADA'::character varying, 'CANCELADA'::character varying, 'EN_CURSO'::character varying, 'FINALIZADA'::character varying])::text[]))),
    CONSTRAINT reserva_precio_noche_acordado_check CHECK ((precio_noche_acordado >= (0)::numeric)),
    CONSTRAINT reserva_total_acordado_check CHECK (((total_acordado IS NULL) OR (total_acordado >= (0)::numeric)))
);


--
-- TOC entry 220 (class 1259 OID 25023)
-- Name: usuario; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.usuario (
    id_usuario integer NOT NULL,
    nombre character varying(100) NOT NULL,
    apellido character varying(100) NOT NULL,
    cedula character varying(20) NOT NULL,
    telefono character varying(20),
    email character varying(150) NOT NULL,
    contrasena_hash character varying(255) NOT NULL,
    fecha_nacimiento date,
    foto_perfil character varying(500),
    direccion_domicilio character varying(250),
    fecha_registro timestamp without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    rol_sistema character varying(20) DEFAULT 'USUARIO'::character varying NOT NULL,
    activo boolean DEFAULT true NOT NULL,
    CONSTRAINT usuario_rol_sistema_check CHECK (((rol_sistema)::text = ANY ((ARRAY['USUARIO'::character varying, 'ADMINISTRADOR'::character varying])::text[])))
);


--
-- TOC entry 271 (class 1259 OID 33263)
-- Name: mv_estadisticas_plataforma; Type: MATERIALIZED VIEW; Schema: public; Owner: -
--

CREATE MATERIALIZED VIEW public.mv_estadisticas_plataforma AS
 SELECT ( SELECT count(*) AS count
           FROM public.usuario) AS total_usuarios,
    ( SELECT count(*) AS count
           FROM public.cuidador
          WHERE ((cuidador.estado_verificacion)::text = 'VERIFICADO'::text)) AS cuidadores_verificados,
    ( SELECT count(*) AS count
           FROM public.alojamiento
          WHERE (alojamiento.activo = true)) AS alojamientos_publicados,
    ( SELECT count(*) AS count
           FROM public.mascota) AS total_mascotas,
    ( SELECT count(*) AS count
           FROM public.reserva
          WHERE ((reserva.estado_reserva)::text = 'SOLICITADA'::text)) AS reservas_solicitadas,
    ( SELECT count(*) AS count
           FROM public.reserva
          WHERE ((reserva.estado_reserva)::text = 'ACEPTADA'::text)) AS reservas_aceptadas,
    ( SELECT count(*) AS count
           FROM public.reserva
          WHERE ((reserva.estado_reserva)::text = 'EN_CURSO'::text)) AS reservas_en_curso,
    ( SELECT count(*) AS count
           FROM public.reserva
          WHERE ((reserva.estado_reserva)::text = 'FINALIZADA'::text)) AS reservas_finalizadas,
    ( SELECT COALESCE(sum(
                CASE
                    WHEN ((pago.tipo_pago)::text = 'REEMBOLSO'::text) THEN (- pago.monto)
                    ELSE pago.monto
                END), (0)::numeric) AS "coalesce"
           FROM public.pago
          WHERE ((pago.estado_pago)::text = 'APROBADO'::text)) AS ingresos_netos_aprobados,
    CURRENT_TIMESTAMP AS fecha_actualizacion
  WITH NO DATA;


--
-- TOC entry 257 (class 1259 OID 25471)
-- Name: pago_id_pago_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.pago_id_pago_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- TOC entry 5419 (class 0 OID 0)
-- Dependencies: 257
-- Name: pago_id_pago_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.pago_id_pago_seq OWNED BY public.pago.id_pago;


--
-- TOC entry 236 (class 1259 OID 25208)
-- Name: regla_alojamiento_caracteristica; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.regla_alojamiento_caracteristica (
    id_regla_caracteristica integer CONSTRAINT regla_alojamiento_caracteristi_id_regla_caracteristica_not_null NOT NULL,
    acepta boolean NOT NULL,
    condiciones text,
    estado boolean DEFAULT true NOT NULL,
    id_alojamiento integer NOT NULL,
    id_caracteristica integer NOT NULL
);


--
-- TOC entry 235 (class 1259 OID 25207)
-- Name: regla_alojamiento_caracteristica_id_regla_caracteristica_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.regla_alojamiento_caracteristica_id_regla_caracteristica_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- TOC entry 5420 (class 0 OID 0)
-- Dependencies: 235
-- Name: regla_alojamiento_caracteristica_id_regla_caracteristica_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.regla_alojamiento_caracteristica_id_regla_caracteristica_seq OWNED BY public.regla_alojamiento_caracteristica.id_regla_caracteristica;


--
-- TOC entry 260 (class 1259 OID 25501)
-- Name: resena; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.resena (
    id_resena integer NOT NULL,
    calificacion integer NOT NULL,
    comentario text,
    fecha_resena timestamp without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    id_reserva integer NOT NULL,
    id_usuario_autor integer NOT NULL,
    id_usuario_evaluado integer NOT NULL,
    CONSTRAINT resena_calificacion_check CHECK (((calificacion >= 1) AND (calificacion <= 5))),
    CONSTRAINT resena_check CHECK ((id_usuario_autor <> id_usuario_evaluado))
);


--
-- TOC entry 259 (class 1259 OID 25500)
-- Name: resena_id_resena_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.resena_id_resena_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- TOC entry 5421 (class 0 OID 0)
-- Dependencies: 259
-- Name: resena_id_resena_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.resena_id_resena_seq OWNED BY public.resena.id_resena;


--
-- TOC entry 247 (class 1259 OID 25347)
-- Name: reserva_id_reserva_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.reserva_id_reserva_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- TOC entry 5422 (class 0 OID 0)
-- Dependencies: 247
-- Name: reserva_id_reserva_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.reserva_id_reserva_seq OWNED BY public.reserva.id_reserva;


--
-- TOC entry 263 (class 1259 OID 25557)
-- Name: topcuidadores; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.topcuidadores AS
 SELECT u.nombre AS nombre_cuidador,
    u.apellido AS apellido_cuidador,
    sum(p.monto) AS total_ingresos,
    count(r.id_reserva) AS total_mascotas
   FROM ((((public.usuario u
     JOIN public.cuidador c ON ((u.id_usuario = c.id_usuario)))
     JOIN public.alojamiento a ON ((c.id_cuidador = a.id_cuidador)))
     JOIN public.reserva r ON ((a.id_alojamiento = r.id_alojamiento)))
     JOIN public.pago p ON ((r.id_reserva = p.id_reserva)))
  GROUP BY u.id_usuario, u.nombre, u.apellido;


--
-- TOC entry 264 (class 1259 OID 25562)
-- Name: topespecies; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.topespecies AS
 SELECT e.nombre_especie AS especie,
    count(r.id_reserva) AS cantidad_reservas
   FROM ((public.especie e
     JOIN public.mascota m ON ((e.id_especie = m.id_especie)))
     JOIN public.reserva r ON ((m.id_mascota = r.id_mascota)))
  GROUP BY e.nombre_especie
  ORDER BY (count(r.id_reserva)) DESC;


--
-- TOC entry 256 (class 1259 OID 25447)
-- Name: transporte; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.transporte (
    id_transporte integer NOT NULL,
    modalidad character varying(30) NOT NULL,
    precio_acordado numeric(10,2) NOT NULL,
    direccion_recogida character varying(250),
    direccion_entrega character varying(250),
    fecha_hora_recogida timestamp without time zone,
    fecha_hora_entrega timestamp without time zone,
    estado_transporte character varying(20) DEFAULT 'PENDIENTE'::character varying NOT NULL,
    observaciones text,
    id_reserva integer NOT NULL,
    CONSTRAINT transporte_estado_transporte_check CHECK (((estado_transporte)::text = ANY ((ARRAY['PENDIENTE'::character varying, 'PROGRAMADO'::character varying, 'FINALIZADO'::character varying, 'CANCELADO'::character varying])::text[]))),
    CONSTRAINT transporte_modalidad_check CHECK (((modalidad)::text = ANY ((ARRAY['RECOGIDA'::character varying, 'ENTREGA'::character varying, 'RECOGIDA_Y_ENTREGA'::character varying])::text[]))),
    CONSTRAINT transporte_precio_acordado_check CHECK ((precio_acordado >= (0)::numeric))
);


--
-- TOC entry 255 (class 1259 OID 25446)
-- Name: transporte_id_transporte_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.transporte_id_transporte_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- TOC entry 5423 (class 0 OID 0)
-- Dependencies: 255
-- Name: transporte_id_transporte_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.transporte_id_transporte_seq OWNED BY public.transporte.id_transporte;


--
-- TOC entry 219 (class 1259 OID 25022)
-- Name: usuario_id_usuario_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.usuario_id_usuario_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- TOC entry 5424 (class 0 OID 0)
-- Dependencies: 219
-- Name: usuario_id_usuario_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.usuario_id_usuario_seq OWNED BY public.usuario.id_usuario;


--
-- TOC entry 242 (class 1259 OID 25291)
-- Name: vacuna; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.vacuna (
    id_vacuna integer NOT NULL,
    nombre_vacuna character varying(100) NOT NULL,
    descripcion text
);


--
-- TOC entry 241 (class 1259 OID 25290)
-- Name: vacuna_id_vacuna_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.vacuna_id_vacuna_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- TOC entry 5425 (class 0 OID 0)
-- Dependencies: 241
-- Name: vacuna_id_vacuna_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.vacuna_id_vacuna_seq OWNED BY public.vacuna.id_vacuna;


--
-- TOC entry 265 (class 1259 OID 33233)
-- Name: vw_alojamientos_publicados; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.vw_alojamientos_publicados AS
 SELECT a.id_alojamiento,
    a.nombre,
    a.tipo_alojamiento,
    a.descripcion,
    a.provincia,
    a.ciudad,
    a.direccion,
    a.capacidad_total,
    a.precio_noche,
    a.tiene_patio,
    a.tiene_cerramiento,
    a.convive_con_mascotas,
    a.ofrece_transporte,
    a.fecha_publicacion,
    u.id_usuario AS id_usuario_cuidador,
    (((u.nombre)::text || ' '::text) || (u.apellido)::text) AS cuidador,
    COALESCE(cal.promedio, (0)::numeric) AS calificacion_promedio,
    COALESCE(cal.total_resenas, (0)::bigint) AS total_resenas,
    foto.url_foto AS foto_principal
   FROM ((((public.alojamiento a
     JOIN public.cuidador c ON ((c.id_cuidador = a.id_cuidador)))
     JOIN public.usuario u ON ((u.id_usuario = c.id_usuario)))
     LEFT JOIN LATERAL ( SELECT round(avg(r.calificacion), 2) AS promedio,
            count(*) AS total_resenas
           FROM public.resena r
          WHERE (r.id_usuario_evaluado = u.id_usuario)) cal ON (true))
     LEFT JOIN LATERAL ( SELECT fa.url_foto
           FROM public.foto_alojamiento fa
          WHERE (fa.id_alojamiento = a.id_alojamiento)
          ORDER BY fa.es_foto_principal DESC, fa.orden_visualizacion, fa.id_foto
         LIMIT 1) foto ON (true))
  WHERE ((a.activo = true) AND ((c.estado_verificacion)::text = 'VERIFICADO'::text));


--
-- TOC entry 267 (class 1259 OID 33243)
-- Name: vw_estado_financiero_reserva; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.vw_estado_financiero_reserva AS
 SELECT r.id_reserva,
    r.estado_reserva,
    r.total_acordado,
    COALESCE(sum(
        CASE
            WHEN (((p.estado_pago)::text = 'APROBADO'::text) AND ((p.tipo_pago)::text = 'REEMBOLSO'::text)) THEN (- p.monto)
            WHEN ((p.estado_pago)::text = 'APROBADO'::text) THEN p.monto
            ELSE (0)::numeric
        END), (0)::numeric) AS total_pagado,
    (r.total_acordado - COALESCE(sum(
        CASE
            WHEN (((p.estado_pago)::text = 'APROBADO'::text) AND ((p.tipo_pago)::text = 'REEMBOLSO'::text)) THEN (- p.monto)
            WHEN ((p.estado_pago)::text = 'APROBADO'::text) THEN p.monto
            ELSE (0)::numeric
        END), (0)::numeric)) AS saldo_pendiente
   FROM (public.reserva r
     LEFT JOIN public.pago p ON ((p.id_reserva = r.id_reserva)))
  GROUP BY r.id_reserva, r.estado_reserva, r.total_acordado;


--
-- TOC entry 269 (class 1259 OID 33253)
-- Name: vw_mascotas_con_categoria; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.vw_mascotas_con_categoria AS
 SELECT m.id_mascota,
    m.nombre,
    m.sexo,
    m.edad,
    m.peso_kg,
    m.color,
    m.esterilizado,
    m.microchip,
    m.raza,
    e.id_especie,
    e.nombre_especie,
    cat.id_categoria,
    cat.nombre_categoria,
    u.id_usuario,
    (((u.nombre)::text || ' '::text) || (u.apellido)::text) AS propietario
   FROM (((public.mascota m
     JOIN public.especie e ON ((e.id_especie = m.id_especie)))
     JOIN public.usuario u ON ((u.id_usuario = m.id_usuario)))
     LEFT JOIN LATERAL ( SELECT c.id_categoria,
            c.nombre_categoria
           FROM public.categoria_tamano c
          WHERE ((c.id_especie = m.id_especie) AND (m.peso_kg >= c.peso_min_kg) AND ((c.peso_max_kg IS NULL) OR (m.peso_kg < c.peso_max_kg)))
          ORDER BY c.peso_min_kg DESC
         LIMIT 1) cat ON (true));


--
-- TOC entry 268 (class 1259 OID 33248)
-- Name: vw_perfil_cuidadores; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.vw_perfil_cuidadores AS
 SELECT c.id_cuidador,
    u.id_usuario,
    (((u.nombre)::text || ' '::text) || (u.apellido)::text) AS cuidador,
    u.email,
    u.telefono,
    c.descripcion_perfil,
    c.experiencia,
    c.estado_verificacion,
    c.fecha_verificacion,
    ( SELECT count(*) AS count
           FROM public.alojamiento a
          WHERE ((a.id_cuidador = c.id_cuidador) AND (a.activo = true))) AS alojamientos_publicados,
    ( SELECT count(*) AS count
           FROM (public.reserva r
             JOIN public.alojamiento a ON ((a.id_alojamiento = r.id_alojamiento)))
          WHERE ((a.id_cuidador = c.id_cuidador) AND ((r.estado_reserva)::text = 'FINALIZADA'::text))) AS reservas_finalizadas,
    ( SELECT round(avg(re.calificacion), 2) AS round
           FROM public.resena re
          WHERE (re.id_usuario_evaluado = u.id_usuario)) AS calificacion_promedio
   FROM (public.cuidador c
     JOIN public.usuario u ON ((u.id_usuario = c.id_usuario)));


--
-- TOC entry 270 (class 1259 OID 33258)
-- Name: vw_resenas_detalladas; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.vw_resenas_detalladas AS
 SELECT re.id_resena,
    re.calificacion,
    re.comentario,
    re.fecha_resena,
    re.id_reserva,
    ua.id_usuario AS id_usuario_autor,
    (((ua.nombre)::text || ' '::text) || (ua.apellido)::text) AS autor,
    ue.id_usuario AS id_usuario_evaluado,
    (((ue.nombre)::text || ' '::text) || (ue.apellido)::text) AS evaluado
   FROM ((public.resena re
     JOIN public.usuario ua ON ((ua.id_usuario = re.id_usuario_autor)))
     JOIN public.usuario ue ON ((ue.id_usuario = re.id_usuario_evaluado)));


--
-- TOC entry 266 (class 1259 OID 33238)
-- Name: vw_reservas_detalladas; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.vw_reservas_detalladas AS
 SELECT r.id_reserva,
    r.fecha_solicitud,
    r.fecha_ingreso,
    r.fecha_salida,
    (r.fecha_salida - r.fecha_ingreso) AS numero_noches,
    r.estado_reserva,
    r.precio_noche_acordado,
    r.descuento,
    r.total_acordado,
    m.id_mascota,
    m.nombre AS mascota,
    up.id_usuario AS id_usuario_propietario,
    (((up.nombre)::text || ' '::text) || (up.apellido)::text) AS propietario,
    a.id_alojamiento,
    a.nombre AS alojamiento,
    uc.id_usuario AS id_usuario_cuidador,
    (((uc.nombre)::text || ' '::text) || (uc.apellido)::text) AS cuidador,
    COALESCE(pg.total_pagado, (0)::numeric) AS total_pagado,
    (r.total_acordado - COALESCE(pg.total_pagado, (0)::numeric)) AS saldo_pendiente
   FROM ((((((public.reserva r
     JOIN public.mascota m ON ((m.id_mascota = r.id_mascota)))
     JOIN public.usuario up ON ((up.id_usuario = m.id_usuario)))
     JOIN public.alojamiento a ON ((a.id_alojamiento = r.id_alojamiento)))
     JOIN public.cuidador c ON ((c.id_cuidador = a.id_cuidador)))
     JOIN public.usuario uc ON ((uc.id_usuario = c.id_usuario)))
     LEFT JOIN LATERAL ( SELECT COALESCE(sum(
                CASE
                    WHEN ((p.tipo_pago)::text = 'REEMBOLSO'::text) THEN (- p.monto)
                    ELSE p.monto
                END), (0)::numeric) AS total_pagado
           FROM public.pago p
          WHERE ((p.id_reserva = r.id_reserva) AND ((p.estado_pago)::text = 'APROBADO'::text))) pg ON (true));


--
-- TOC entry 5076 (class 2604 OID 25430)
-- Name: accesorio_entregado id_accesorio_entregado; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.accesorio_entregado ALTER COLUMN id_accesorio_entregado SET DEFAULT nextval('public.accesorio_entregado_id_accesorio_entregado_seq'::regclass);


--
-- TOC entry 5045 (class 2604 OID 25078)
-- Name: alojamiento id_alojamiento; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.alojamiento ALTER COLUMN id_alojamiento SET DEFAULT nextval('public.alojamiento_id_alojamiento_seq'::regclass);


--
-- TOC entry 5056 (class 2604 OID 25167)
-- Name: alojamiento_categoria_aceptada id_aceptacion; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.alojamiento_categoria_aceptada ALTER COLUMN id_aceptacion SET DEFAULT nextval('public.alojamiento_categoria_aceptada_id_aceptacion_seq'::regclass);


--
-- TOC entry 5058 (class 2604 OID 25194)
-- Name: caracteristica id_caracteristica; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.caracteristica ALTER COLUMN id_caracteristica SET DEFAULT nextval('public.caracteristica_id_caracteristica_seq'::regclass);


--
-- TOC entry 5055 (class 2604 OID 25145)
-- Name: categoria_tamano id_categoria; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.categoria_tamano ALTER COLUMN id_categoria SET DEFAULT nextval('public.categoria_tamano_id_categoria_seq'::regclass);


--
-- TOC entry 5067 (class 2604 OID 25333)
-- Name: contacto_emergencia id_contacto_emergencia; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.contacto_emergencia ALTER COLUMN id_contacto_emergencia SET DEFAULT nextval('public.contacto_emergencia_id_contacto_emergencia_seq'::regclass);


--
-- TOC entry 5085 (class 2604 OID 25539)
-- Name: control_cambios id_control; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.control_cambios ALTER COLUMN id_control SET DEFAULT nextval('public.control_cambios_id_control_seq'::regclass);


--
-- TOC entry 5042 (class 2604 OID 25050)
-- Name: cuidador id_cuidador; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cuidador ALTER COLUMN id_cuidador SET DEFAULT nextval('public.cuidador_id_cuidador_seq'::regclass);


--
-- TOC entry 5074 (class 2604 OID 25390)
-- Name: detalle_cuidado id_detalle_cuidado; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.detalle_cuidado ALTER COLUMN id_detalle_cuidado SET DEFAULT nextval('public.detalle_cuidado_id_detalle_cuidado_seq'::regclass);


--
-- TOC entry 5054 (class 2604 OID 25132)
-- Name: especie id_especie; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.especie ALTER COLUMN id_especie SET DEFAULT nextval('public.especie_id_especie_seq'::regclass);


--
-- TOC entry 5052 (class 2604 OID 25112)
-- Name: foto_alojamiento id_foto; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.foto_alojamiento ALTER COLUMN id_foto SET DEFAULT nextval('public.foto_alojamiento_id_foto_seq'::regclass);


--
-- TOC entry 5062 (class 2604 OID 25238)
-- Name: mascota id_mascota; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mascota ALTER COLUMN id_mascota SET DEFAULT nextval('public.mascota_id_mascota_seq'::regclass);


--
-- TOC entry 5063 (class 2604 OID 25267)
-- Name: mascota_caracteristica id_mascota_caracteristica; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mascota_caracteristica ALTER COLUMN id_mascota_caracteristica SET DEFAULT nextval('public.mascota_caracteristica_id_mascota_caracteristica_seq'::regclass);


--
-- TOC entry 5066 (class 2604 OID 25307)
-- Name: mascota_vacuna id_mascota_vacuna; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mascota_vacuna ALTER COLUMN id_mascota_vacuna SET DEFAULT nextval('public.mascota_vacuna_id_mascota_vacuna_seq'::regclass);


--
-- TOC entry 5075 (class 2604 OID 25408)
-- Name: medicacion_reserva id_medicacion_reserva; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.medicacion_reserva ALTER COLUMN id_medicacion_reserva SET DEFAULT nextval('public.medicacion_reserva_id_medicacion_reserva_seq'::regclass);


--
-- TOC entry 5080 (class 2604 OID 25475)
-- Name: pago id_pago; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.pago ALTER COLUMN id_pago SET DEFAULT nextval('public.pago_id_pago_seq'::regclass);


--
-- TOC entry 5060 (class 2604 OID 25211)
-- Name: regla_alojamiento_caracteristica id_regla_caracteristica; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.regla_alojamiento_caracteristica ALTER COLUMN id_regla_caracteristica SET DEFAULT nextval('public.regla_alojamiento_caracteristica_id_regla_caracteristica_seq'::regclass);


--
-- TOC entry 5083 (class 2604 OID 25504)
-- Name: resena id_resena; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.resena ALTER COLUMN id_resena SET DEFAULT nextval('public.resena_id_resena_seq'::regclass);


--
-- TOC entry 5069 (class 2604 OID 25351)
-- Name: reserva id_reserva; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.reserva ALTER COLUMN id_reserva SET DEFAULT nextval('public.reserva_id_reserva_seq'::regclass);


--
-- TOC entry 5078 (class 2604 OID 25450)
-- Name: transporte id_transporte; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.transporte ALTER COLUMN id_transporte SET DEFAULT nextval('public.transporte_id_transporte_seq'::regclass);


--
-- TOC entry 5038 (class 2604 OID 25026)
-- Name: usuario id_usuario; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.usuario ALTER COLUMN id_usuario SET DEFAULT nextval('public.usuario_id_usuario_seq'::regclass);


--
-- TOC entry 5065 (class 2604 OID 25294)
-- Name: vacuna id_vacuna; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.vacuna ALTER COLUMN id_vacuna SET DEFAULT nextval('public.vacuna_id_vacuna_seq'::regclass);


--
-- TOC entry 5187 (class 2606 OID 25440)
-- Name: accesorio_entregado accesorio_entregado_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.accesorio_entregado
    ADD CONSTRAINT accesorio_entregado_pkey PRIMARY KEY (id_accesorio_entregado);


--
-- TOC entry 5147 (class 2606 OID 25179)
-- Name: alojamiento_categoria_aceptada alojamiento_categoria_aceptada_id_alojamiento_id_categoria_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.alojamiento_categoria_aceptada
    ADD CONSTRAINT alojamiento_categoria_aceptada_id_alojamiento_id_categoria_key UNIQUE (id_alojamiento, id_categoria);


--
-- TOC entry 5149 (class 2606 OID 25177)
-- Name: alojamiento_categoria_aceptada alojamiento_categoria_aceptada_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.alojamiento_categoria_aceptada
    ADD CONSTRAINT alojamiento_categoria_aceptada_pkey PRIMARY KEY (id_aceptacion);


--
-- TOC entry 5134 (class 2606 OID 25102)
-- Name: alojamiento alojamiento_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.alojamiento
    ADD CONSTRAINT alojamiento_pkey PRIMARY KEY (id_alojamiento);


--
-- TOC entry 5151 (class 2606 OID 25206)
-- Name: caracteristica caracteristica_nombre_caracteristica_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.caracteristica
    ADD CONSTRAINT caracteristica_nombre_caracteristica_key UNIQUE (nombre_caracteristica);


--
-- TOC entry 5153 (class 2606 OID 25204)
-- Name: caracteristica caracteristica_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.caracteristica
    ADD CONSTRAINT caracteristica_pkey PRIMARY KEY (id_caracteristica);


--
-- TOC entry 5143 (class 2606 OID 25157)
-- Name: categoria_tamano categoria_tamano_id_especie_nombre_categoria_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.categoria_tamano
    ADD CONSTRAINT categoria_tamano_id_especie_nombre_categoria_key UNIQUE (id_especie, nombre_categoria);


--
-- TOC entry 5145 (class 2606 OID 25155)
-- Name: categoria_tamano categoria_tamano_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.categoria_tamano
    ADD CONSTRAINT categoria_tamano_pkey PRIMARY KEY (id_categoria);


--
-- TOC entry 5176 (class 2606 OID 25341)
-- Name: contacto_emergencia contacto_emergencia_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.contacto_emergencia
    ADD CONSTRAINT contacto_emergencia_pkey PRIMARY KEY (id_contacto_emergencia);


--
-- TOC entry 5201 (class 2606 OID 25549)
-- Name: control_cambios control_cambios_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.control_cambios
    ADD CONSTRAINT control_cambios_pkey PRIMARY KEY (id_control);


--
-- TOC entry 5130 (class 2606 OID 25063)
-- Name: cuidador cuidador_id_usuario_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cuidador
    ADD CONSTRAINT cuidador_id_usuario_key UNIQUE (id_usuario);


--
-- TOC entry 5132 (class 2606 OID 25061)
-- Name: cuidador cuidador_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cuidador
    ADD CONSTRAINT cuidador_pkey PRIMARY KEY (id_cuidador);


--
-- TOC entry 5181 (class 2606 OID 25398)
-- Name: detalle_cuidado detalle_cuidado_id_reserva_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.detalle_cuidado
    ADD CONSTRAINT detalle_cuidado_id_reserva_key UNIQUE (id_reserva);


--
-- TOC entry 5183 (class 2606 OID 25396)
-- Name: detalle_cuidado detalle_cuidado_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.detalle_cuidado
    ADD CONSTRAINT detalle_cuidado_pkey PRIMARY KEY (id_detalle_cuidado);


--
-- TOC entry 5139 (class 2606 OID 25140)
-- Name: especie especie_nombre_especie_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.especie
    ADD CONSTRAINT especie_nombre_especie_key UNIQUE (nombre_especie);


--
-- TOC entry 5141 (class 2606 OID 25138)
-- Name: especie especie_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.especie
    ADD CONSTRAINT especie_pkey PRIMARY KEY (id_especie);


--
-- TOC entry 5136 (class 2606 OID 25122)
-- Name: foto_alojamiento foto_alojamiento_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.foto_alojamiento
    ADD CONSTRAINT foto_alojamiento_pkey PRIMARY KEY (id_foto);


--
-- TOC entry 5164 (class 2606 OID 25279)
-- Name: mascota_caracteristica mascota_caracteristica_id_mascota_id_caracteristica_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mascota_caracteristica
    ADD CONSTRAINT mascota_caracteristica_id_mascota_id_caracteristica_key UNIQUE (id_mascota, id_caracteristica);


--
-- TOC entry 5166 (class 2606 OID 25277)
-- Name: mascota_caracteristica mascota_caracteristica_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mascota_caracteristica
    ADD CONSTRAINT mascota_caracteristica_pkey PRIMARY KEY (id_mascota_caracteristica);


--
-- TOC entry 5159 (class 2606 OID 25252)
-- Name: mascota mascota_microchip_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mascota
    ADD CONSTRAINT mascota_microchip_key UNIQUE (microchip);


--
-- TOC entry 5161 (class 2606 OID 25250)
-- Name: mascota mascota_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mascota
    ADD CONSTRAINT mascota_pkey PRIMARY KEY (id_mascota);


--
-- TOC entry 5172 (class 2606 OID 25318)
-- Name: mascota_vacuna mascota_vacuna_id_mascota_id_vacuna_fecha_vacunacion_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mascota_vacuna
    ADD CONSTRAINT mascota_vacuna_id_mascota_id_vacuna_fecha_vacunacion_key UNIQUE (id_mascota, id_vacuna, fecha_vacunacion);


--
-- TOC entry 5174 (class 2606 OID 25316)
-- Name: mascota_vacuna mascota_vacuna_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mascota_vacuna
    ADD CONSTRAINT mascota_vacuna_pkey PRIMARY KEY (id_mascota_vacuna);


--
-- TOC entry 5185 (class 2606 OID 25420)
-- Name: medicacion_reserva medicacion_reserva_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.medicacion_reserva
    ADD CONSTRAINT medicacion_reserva_pkey PRIMARY KEY (id_medicacion_reserva);


--
-- TOC entry 5193 (class 2606 OID 25494)
-- Name: pago pago_numero_comprobante_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.pago
    ADD CONSTRAINT pago_numero_comprobante_key UNIQUE (numero_comprobante);


--
-- TOC entry 5195 (class 2606 OID 25492)
-- Name: pago pago_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.pago
    ADD CONSTRAINT pago_pkey PRIMARY KEY (id_pago);


--
-- TOC entry 5155 (class 2606 OID 25223)
-- Name: regla_alojamiento_caracteristica regla_alojamiento_caracterist_id_alojamiento_id_caracterist_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.regla_alojamiento_caracteristica
    ADD CONSTRAINT regla_alojamiento_caracterist_id_alojamiento_id_caracterist_key UNIQUE (id_alojamiento, id_caracteristica);


--
-- TOC entry 5157 (class 2606 OID 25221)
-- Name: regla_alojamiento_caracteristica regla_alojamiento_caracteristica_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.regla_alojamiento_caracteristica
    ADD CONSTRAINT regla_alojamiento_caracteristica_pkey PRIMARY KEY (id_regla_caracteristica);


--
-- TOC entry 5197 (class 2606 OID 25519)
-- Name: resena resena_id_reserva_id_usuario_autor_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.resena
    ADD CONSTRAINT resena_id_reserva_id_usuario_autor_key UNIQUE (id_reserva, id_usuario_autor);


--
-- TOC entry 5199 (class 2606 OID 25517)
-- Name: resena resena_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.resena
    ADD CONSTRAINT resena_pkey PRIMARY KEY (id_resena);


--
-- TOC entry 5179 (class 2606 OID 25375)
-- Name: reserva reserva_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.reserva
    ADD CONSTRAINT reserva_pkey PRIMARY KEY (id_reserva);


--
-- TOC entry 5189 (class 2606 OID 25465)
-- Name: transporte transporte_id_reserva_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.transporte
    ADD CONSTRAINT transporte_id_reserva_key UNIQUE (id_reserva);


--
-- TOC entry 5191 (class 2606 OID 25463)
-- Name: transporte transporte_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.transporte
    ADD CONSTRAINT transporte_pkey PRIMARY KEY (id_transporte);


--
-- TOC entry 5121 (class 2606 OID 25043)
-- Name: usuario usuario_cedula_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.usuario
    ADD CONSTRAINT usuario_cedula_key UNIQUE (cedula);


--
-- TOC entry 5123 (class 2606 OID 33306)
-- Name: usuario usuario_cedula_unique; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.usuario
    ADD CONSTRAINT usuario_cedula_unique UNIQUE (cedula);


--
-- TOC entry 5125 (class 2606 OID 25045)
-- Name: usuario usuario_email_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.usuario
    ADD CONSTRAINT usuario_email_key UNIQUE (email);


--
-- TOC entry 5127 (class 2606 OID 25041)
-- Name: usuario usuario_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.usuario
    ADD CONSTRAINT usuario_pkey PRIMARY KEY (id_usuario);


--
-- TOC entry 5168 (class 2606 OID 25302)
-- Name: vacuna vacuna_nombre_vacuna_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.vacuna
    ADD CONSTRAINT vacuna_nombre_vacuna_key UNIQUE (nombre_vacuna);


--
-- TOC entry 5170 (class 2606 OID 25300)
-- Name: vacuna vacuna_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.vacuna
    ADD CONSTRAINT vacuna_pkey PRIMARY KEY (id_vacuna);


--
-- TOC entry 5177 (class 1259 OID 33180)
-- Name: ux_contacto_principal_por_usuario; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX ux_contacto_principal_por_usuario ON public.contacto_emergencia USING btree (id_usuario) WHERE (es_contacto_principal = true);


--
-- TOC entry 5137 (class 1259 OID 33179)
-- Name: ux_foto_principal_por_alojamiento; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX ux_foto_principal_por_alojamiento ON public.foto_alojamiento USING btree (id_alojamiento) WHERE (es_foto_principal = true);


--
-- TOC entry 5162 (class 1259 OID 33178)
-- Name: ux_mascota_microchip_normalizado; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX ux_mascota_microchip_normalizado ON public.mascota USING btree (upper(TRIM(BOTH FROM microchip))) WHERE ((microchip IS NOT NULL) AND (TRIM(BOTH FROM microchip) <> ''::text));


--
-- TOC entry 5128 (class 1259 OID 33177)
-- Name: ux_usuario_email_normalizado; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX ux_usuario_email_normalizado ON public.usuario USING btree (lower(TRIM(BOTH FROM email)));


--
-- TOC entry 5231 (class 2620 OID 33214)
-- Name: alojamiento trg_auditar_alojamiento; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trg_auditar_alojamiento AFTER INSERT OR DELETE OR UPDATE ON public.alojamiento FOR EACH ROW EXECUTE FUNCTION public.fn_auditar_cambios('id_alojamiento');


--
-- TOC entry 5230 (class 2620 OID 33213)
-- Name: cuidador trg_auditar_cuidador; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trg_auditar_cuidador AFTER INSERT OR DELETE OR UPDATE ON public.cuidador FOR EACH ROW EXECUTE FUNCTION public.fn_auditar_cambios('id_cuidador');


--
-- TOC entry 5234 (class 2620 OID 33215)
-- Name: mascota trg_auditar_mascota; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trg_auditar_mascota AFTER INSERT OR DELETE OR UPDATE ON public.mascota FOR EACH ROW EXECUTE FUNCTION public.fn_auditar_cambios('id_mascota');


--
-- TOC entry 5239 (class 2620 OID 33217)
-- Name: pago trg_auditar_pago; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trg_auditar_pago AFTER INSERT OR DELETE OR UPDATE ON public.pago FOR EACH ROW EXECUTE FUNCTION public.fn_auditar_cambios('id_pago');


--
-- TOC entry 5241 (class 2620 OID 33218)
-- Name: resena trg_auditar_resena; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trg_auditar_resena AFTER INSERT OR DELETE OR UPDATE ON public.resena FOR EACH ROW EXECUTE FUNCTION public.fn_auditar_cambios('id_resena');


--
-- TOC entry 5236 (class 2620 OID 33216)
-- Name: reserva trg_auditar_reserva; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trg_auditar_reserva AFTER INSERT OR DELETE OR UPDATE ON public.reserva FOR EACH ROW EXECUTE FUNCTION public.fn_auditar_cambios('id_reserva');


--
-- TOC entry 5228 (class 2620 OID 33212)
-- Name: usuario trg_auditar_usuario; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trg_auditar_usuario AFTER INSERT OR DELETE OR UPDATE ON public.usuario FOR EACH ROW EXECUTE FUNCTION public.fn_auditar_cambios('id_usuario');


--
-- TOC entry 5233 (class 2620 OID 33198)
-- Name: categoria_tamano trg_evitar_solapamiento_categorias; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trg_evitar_solapamiento_categorias BEFORE INSERT OR UPDATE ON public.categoria_tamano FOR EACH ROW EXECUTE FUNCTION public.fn_evitar_solapamiento_categorias();


--
-- TOC entry 5232 (class 2620 OID 33202)
-- Name: alojamiento trg_validar_alojamiento_publicable; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trg_validar_alojamiento_publicable BEFORE INSERT OR UPDATE ON public.alojamiento FOR EACH ROW EXECUTE FUNCTION public.fn_validar_alojamiento_publicable();


--
-- TOC entry 5235 (class 2620 OID 33196)
-- Name: mascota trg_validar_mascota_datos; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trg_validar_mascota_datos BEFORE INSERT OR UPDATE ON public.mascota FOR EACH ROW EXECUTE FUNCTION public.fn_validar_mascota_datos();


--
-- TOC entry 5238 (class 2620 OID 33210)
-- Name: medicacion_reserva trg_validar_medicacion_reserva; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trg_validar_medicacion_reserva BEFORE INSERT OR UPDATE ON public.medicacion_reserva FOR EACH ROW EXECUTE FUNCTION public.fn_validar_medicacion_reserva();


--
-- TOC entry 5240 (class 2620 OID 33206)
-- Name: pago trg_validar_pago; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trg_validar_pago BEFORE INSERT OR UPDATE ON public.pago FOR EACH ROW EXECUTE FUNCTION public.fn_validar_pago();


--
-- TOC entry 5242 (class 2620 OID 33208)
-- Name: resena trg_validar_resena; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trg_validar_resena BEFORE INSERT OR UPDATE ON public.resena FOR EACH ROW EXECUTE FUNCTION public.fn_validar_resena();


--
-- TOC entry 5229 (class 2620 OID 33194)
-- Name: usuario trg_validar_usuario_datos; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trg_validar_usuario_datos BEFORE INSERT OR UPDATE ON public.usuario FOR EACH ROW EXECUTE FUNCTION public.fn_validar_usuario_datos();


--
-- TOC entry 5237 (class 2620 OID 33204)
-- Name: reserva trg_validar_y_calcular_reserva; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trg_validar_y_calcular_reserva BEFORE INSERT OR UPDATE ON public.reserva FOR EACH ROW EXECUTE FUNCTION public.fn_validar_y_calcular_reserva();


--
-- TOC entry 5222 (class 2606 OID 25441)
-- Name: accesorio_entregado accesorio_entregado_id_reserva_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.accesorio_entregado
    ADD CONSTRAINT accesorio_entregado_id_reserva_fkey FOREIGN KEY (id_reserva) REFERENCES public.reserva(id_reserva);


--
-- TOC entry 5207 (class 2606 OID 25180)
-- Name: alojamiento_categoria_aceptada alojamiento_categoria_aceptada_id_alojamiento_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.alojamiento_categoria_aceptada
    ADD CONSTRAINT alojamiento_categoria_aceptada_id_alojamiento_fkey FOREIGN KEY (id_alojamiento) REFERENCES public.alojamiento(id_alojamiento);


--
-- TOC entry 5208 (class 2606 OID 25185)
-- Name: alojamiento_categoria_aceptada alojamiento_categoria_aceptada_id_categoria_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.alojamiento_categoria_aceptada
    ADD CONSTRAINT alojamiento_categoria_aceptada_id_categoria_fkey FOREIGN KEY (id_categoria) REFERENCES public.categoria_tamano(id_categoria);


--
-- TOC entry 5204 (class 2606 OID 25103)
-- Name: alojamiento alojamiento_id_cuidador_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.alojamiento
    ADD CONSTRAINT alojamiento_id_cuidador_fkey FOREIGN KEY (id_cuidador) REFERENCES public.cuidador(id_cuidador);


--
-- TOC entry 5206 (class 2606 OID 25158)
-- Name: categoria_tamano categoria_tamano_id_especie_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.categoria_tamano
    ADD CONSTRAINT categoria_tamano_id_especie_fkey FOREIGN KEY (id_especie) REFERENCES public.especie(id_especie);


--
-- TOC entry 5217 (class 2606 OID 25342)
-- Name: contacto_emergencia contacto_emergencia_id_usuario_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.contacto_emergencia
    ADD CONSTRAINT contacto_emergencia_id_usuario_fkey FOREIGN KEY (id_usuario) REFERENCES public.usuario(id_usuario);


--
-- TOC entry 5202 (class 2606 OID 25069)
-- Name: cuidador cuidador_id_administrador_verificador_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cuidador
    ADD CONSTRAINT cuidador_id_administrador_verificador_fkey FOREIGN KEY (id_administrador_verificador) REFERENCES public.usuario(id_usuario);


--
-- TOC entry 5203 (class 2606 OID 25064)
-- Name: cuidador cuidador_id_usuario_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cuidador
    ADD CONSTRAINT cuidador_id_usuario_fkey FOREIGN KEY (id_usuario) REFERENCES public.usuario(id_usuario);


--
-- TOC entry 5220 (class 2606 OID 25399)
-- Name: detalle_cuidado detalle_cuidado_id_reserva_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.detalle_cuidado
    ADD CONSTRAINT detalle_cuidado_id_reserva_fkey FOREIGN KEY (id_reserva) REFERENCES public.reserva(id_reserva);


--
-- TOC entry 5205 (class 2606 OID 25123)
-- Name: foto_alojamiento foto_alojamiento_id_alojamiento_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.foto_alojamiento
    ADD CONSTRAINT foto_alojamiento_id_alojamiento_fkey FOREIGN KEY (id_alojamiento) REFERENCES public.alojamiento(id_alojamiento);


--
-- TOC entry 5213 (class 2606 OID 25285)
-- Name: mascota_caracteristica mascota_caracteristica_id_caracteristica_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mascota_caracteristica
    ADD CONSTRAINT mascota_caracteristica_id_caracteristica_fkey FOREIGN KEY (id_caracteristica) REFERENCES public.caracteristica(id_caracteristica);


--
-- TOC entry 5214 (class 2606 OID 25280)
-- Name: mascota_caracteristica mascota_caracteristica_id_mascota_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mascota_caracteristica
    ADD CONSTRAINT mascota_caracteristica_id_mascota_fkey FOREIGN KEY (id_mascota) REFERENCES public.mascota(id_mascota);


--
-- TOC entry 5211 (class 2606 OID 25258)
-- Name: mascota mascota_id_especie_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mascota
    ADD CONSTRAINT mascota_id_especie_fkey FOREIGN KEY (id_especie) REFERENCES public.especie(id_especie);


--
-- TOC entry 5212 (class 2606 OID 25253)
-- Name: mascota mascota_id_usuario_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mascota
    ADD CONSTRAINT mascota_id_usuario_fkey FOREIGN KEY (id_usuario) REFERENCES public.usuario(id_usuario);


--
-- TOC entry 5215 (class 2606 OID 25319)
-- Name: mascota_vacuna mascota_vacuna_id_mascota_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mascota_vacuna
    ADD CONSTRAINT mascota_vacuna_id_mascota_fkey FOREIGN KEY (id_mascota) REFERENCES public.mascota(id_mascota);


--
-- TOC entry 5216 (class 2606 OID 25324)
-- Name: mascota_vacuna mascota_vacuna_id_vacuna_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mascota_vacuna
    ADD CONSTRAINT mascota_vacuna_id_vacuna_fkey FOREIGN KEY (id_vacuna) REFERENCES public.vacuna(id_vacuna);


--
-- TOC entry 5221 (class 2606 OID 25421)
-- Name: medicacion_reserva medicacion_reserva_id_reserva_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.medicacion_reserva
    ADD CONSTRAINT medicacion_reserva_id_reserva_fkey FOREIGN KEY (id_reserva) REFERENCES public.reserva(id_reserva);


--
-- TOC entry 5224 (class 2606 OID 25495)
-- Name: pago pago_id_reserva_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.pago
    ADD CONSTRAINT pago_id_reserva_fkey FOREIGN KEY (id_reserva) REFERENCES public.reserva(id_reserva);


--
-- TOC entry 5209 (class 2606 OID 25224)
-- Name: regla_alojamiento_caracteristica regla_alojamiento_caracteristica_id_alojamiento_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.regla_alojamiento_caracteristica
    ADD CONSTRAINT regla_alojamiento_caracteristica_id_alojamiento_fkey FOREIGN KEY (id_alojamiento) REFERENCES public.alojamiento(id_alojamiento);


--
-- TOC entry 5210 (class 2606 OID 25229)
-- Name: regla_alojamiento_caracteristica regla_alojamiento_caracteristica_id_caracteristica_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.regla_alojamiento_caracteristica
    ADD CONSTRAINT regla_alojamiento_caracteristica_id_caracteristica_fkey FOREIGN KEY (id_caracteristica) REFERENCES public.caracteristica(id_caracteristica);


--
-- TOC entry 5225 (class 2606 OID 25520)
-- Name: resena resena_id_reserva_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.resena
    ADD CONSTRAINT resena_id_reserva_fkey FOREIGN KEY (id_reserva) REFERENCES public.reserva(id_reserva);


--
-- TOC entry 5226 (class 2606 OID 25525)
-- Name: resena resena_id_usuario_autor_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.resena
    ADD CONSTRAINT resena_id_usuario_autor_fkey FOREIGN KEY (id_usuario_autor) REFERENCES public.usuario(id_usuario);


--
-- TOC entry 5227 (class 2606 OID 25530)
-- Name: resena resena_id_usuario_evaluado_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.resena
    ADD CONSTRAINT resena_id_usuario_evaluado_fkey FOREIGN KEY (id_usuario_evaluado) REFERENCES public.usuario(id_usuario);


--
-- TOC entry 5218 (class 2606 OID 25381)
-- Name: reserva reserva_id_alojamiento_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.reserva
    ADD CONSTRAINT reserva_id_alojamiento_fkey FOREIGN KEY (id_alojamiento) REFERENCES public.alojamiento(id_alojamiento);


--
-- TOC entry 5219 (class 2606 OID 25376)
-- Name: reserva reserva_id_mascota_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.reserva
    ADD CONSTRAINT reserva_id_mascota_fkey FOREIGN KEY (id_mascota) REFERENCES public.mascota(id_mascota);


--
-- TOC entry 5223 (class 2606 OID 25466)
-- Name: transporte transporte_id_reserva_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.transporte
    ADD CONSTRAINT transporte_id_reserva_fkey FOREIGN KEY (id_reserva) REFERENCES public.reserva(id_reserva);


-- Completed on 2026-12-09 00:01:22

--
-- PostgreSQL database dump complete
--

\unrestrict PLfzJejwc0OcaGmlIh2QvPBcyOZT0Z7OsMtI3xor6TUZ4KoagZegAtbMpiNEKTh

