/*
  Verifica que los he_sp_* del release SGH_NEW_TRANS existen en HOTELDB.
  Ejecutar después del despliegue. Filas con existe=0 → SP no cargado.
*/
USE [HOTELDB];
GO

SET NOCOUNT ON;

SELECT @@VERSION AS version_sql_server;
GO

DECLARE @esperados TABLE (nombre sysname NOT NULL PRIMARY KEY);

INSERT INTO @esperados (nombre) VALUES
 (N'he_sp_usuario_validar_estado'),
 (N'he_sp_usuario_obtener_campamentos_y_perfiles'),
 (N'he_sp_usuario_obtener_para_login'),
 (N'he_sp_usuario_actualizar_password'),
 (N'he_sp_usuario_cambiar_password_por_rut'),
 (N'he_sp_usuario_reemplazar_hash'),
 (N'he_sp_usuario_retirar_md5'),
 (N'he_sp_usuario_registrar_intento_fallido'),
 (N'he_sp_usuario_obtener_historial_contrasenas'),
 (N'he_sp_usuario_reiniciar_intentos'),
 (N'he_sp_menu_obtener_por_perfil'),
 (N'he_sp_censo_buscar'),
 (N'he_sp_censo_buscar_por_usuario'),
 (N'he_sp_censo_listar_catalogo'),
 (N'he_sp_censo_obtener_habitacion_qr'),
 (N'he_sp_censo_filtro_pertenece'),
 (N'he_sp_censo_guardar'),
 (N'he_sp_reserva_buscar'),
 (N'he_sp_reserva_listar_catalogo'),
 (N'he_sp_reserva_crear'),
 (N'he_sp_reserva_esta_en_campamento'),
 (N'he_sp_reserva_actualizar'),
 (N'he_sp_reserva_registrar_movimiento'),
 (N'he_sp_reserva_anular'),
 (N'he_sp_reserva_reversar_movimiento'),
 (N'he_sp_bano_listar'),
 (N'he_sp_bano_habitaciones_activas_por_bano'),
 (N'he_sp_bano_guardar'),
 (N'he_sp_cama_listar_por_habitacion'),
 (N'he_sp_cama_guardar'),
 (N'he_sp_habitacion_sincronizar_camas'),
 (N'he_sp_tipo_cama_listar'),
 (N'he_sp_tipo_cama_guardar'),
 (N'he_sp_habitacion_catalogo'),
 (N'he_sp_habitacion_id_por_nombre'),
 (N'he_sp_habitacion_listar'),
 (N'he_sp_habitacion_obtener'),
 (N'he_sp_habitacion_guardar'),
 (N'he_sp_solicitud_buscar'),
 (N'he_sp_solicitud_obtener_primera_reserva'),
 (N'he_sp_solicitud_listar_catalogo'),
 (N'he_sp_solicitud_contacto_correo'),
 (N'he_sp_solicitud_listar_organizacion'),
 (N'he_sp_solicitud_guardar'),
 (N'he_sp_solicitud_anular'),
 (N'he_sp_solicitud_listar_pasajeros'),
 (N'he_sp_solicitud_reservas_por_pasajero'),
 (N'he_sp_solicitud_agregar_cupos'),
 (N'he_sp_solicitud_eliminar_pasajero'),
 (N'he_sp_solicitud_guardar_pasajero'),
 (N'he_sp_solicitud_habitaciones_disponibles'),
 (N'he_sp_solicitud_asignar_habitacion'),
 (N'he_sp_solicitud_desasignar_habitacion'),
 (N'he_sp_solicitud_generar_reservas'),
 (N'he_sp_solicitud_asegurar_periodo'),
 (N'he_sp_reserva_finalizar_checkout'),
 (N'he_sp_solicitud_cargar_pasajero');

SELECT
    e.nombre,
    CASE WHEN OBJECT_ID(N'dbo.' + e.nombre, N'P') IS NULL THEN 0 ELSE 1 END AS existe
FROM @esperados AS e
ORDER BY existe, e.nombre;

SELECT
    SUM(CASE WHEN OBJECT_ID(N'dbo.' + e.nombre, N'P') IS NULL THEN 1 ELSE 0 END) AS faltan,
    COUNT(*) AS total_esperados
FROM @esperados AS e;
GO