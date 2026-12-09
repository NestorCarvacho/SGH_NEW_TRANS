/*
  Diagnóstico login SGH en HOTELDB (misma base que appsettings).
  Reemplazar @Rut por el RUT de prueba (como lo escribe el usuario en la web).
*/
USE [HOTELDB];
GO

DECLARE @Rut varchar(20) = N'12345678-9';  -- <-- cambiar

DECLARE @RutNorm varchar(20) = @Rut;
DECLARE @p int = CHARINDEX(N'-', @RutNorm);
IF @p > 0
    SET @RutNorm = STUFF(@RutNorm, @p, 1, N'');

SELECT @@SERVERNAME AS servidor, DB_NAME() AS base_datos;
SELECT @Rut AS rut_ingresado, @RutNorm AS rut_normalizado_app;

SELECT OBJECT_ID(N'dbo.he_sp_usuario_obtener_para_login', N'P') AS existe_sp_login;

EXEC dbo.he_sp_usuario_obtener_para_login @Rut = @RutNorm, @LoginInterno = 0;

DECLARE @RutConPuntos varchar(20) = REPLACE(@Rut, N'-', N'');
SET @RutConPuntos = REPLACE(@RutConPuntos, N'.', N'');
IF @RutConPuntos <> @RutNorm
    EXEC dbo.he_sp_usuario_obtener_para_login @Rut = @RutConPuntos, @LoginInterno = 0;

SELECT u.Id, u.Rut, u.IsActive,
       LEN(u.Password) AS len_password,
       LEN(u.PasswordV2) AS len_password_v2,
       u.Md5Retirado,
       u.IntentosFallidos,
       u.BloqueadaHasta
FROM dbo.Usuarios AS u
WHERE u.Rut = @RutNorm OR u.Rut = @Rut;

GO