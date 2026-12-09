USE [HOTELDB];
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

IF COL_LENGTH('dbo.Usuarios', 'Password') IS NULL
    THROW 51000, 'No existe dbo.Usuarios.Password.', 1;
IF COL_LENGTH('dbo.Usuarios', 'Password') < 200
    ALTER TABLE dbo.Usuarios ALTER COLUMN Password nvarchar(100) NULL;
GO

IF COL_LENGTH('dbo.HistoricoPassword', 'Password') IS NULL
    THROW 51001, 'No existe dbo.HistoricoPassword.Password.', 1;
IF COL_LENGTH('dbo.HistoricoPassword', 'Password') < 200
    ALTER TABLE dbo.HistoricoPassword ALTER COLUMN Password nvarchar(100) NOT NULL;
GO

IF COL_LENGTH('dbo.Usuarios', 'Md5Retirado') IS NULL
BEGIN
    ALTER TABLE dbo.Usuarios ADD Md5Retirado bit NOT NULL
        CONSTRAINT DF_Usuarios_Md5Retirado DEFAULT (0) WITH VALUES;
END
GO

IF COL_LENGTH('dbo.Usuarios', 'PasswordV2') IS NULL
BEGIN
    ALTER TABLE dbo.Usuarios ADD PasswordV2 nvarchar(100) NULL;
END
GO

IF COL_LENGTH('dbo.Usuarios', 'IntentosFallidos') IS NULL
BEGIN
    ALTER TABLE dbo.Usuarios ADD IntentosFallidos int NOT NULL
        CONSTRAINT DF_Usuarios_IntentosFallidos DEFAULT (0) WITH VALUES;
END
GO

IF COL_LENGTH('dbo.Usuarios', 'BloqueadaHasta') IS NULL
BEGIN
    ALTER TABLE dbo.Usuarios ADD BloqueadaHasta datetime NULL;
END
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_usuario_validar_estado
    @Rut varchar(20)
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @ret int;
    EXEC dbo.USU_ValidaEstadoUsuario @rut = @Rut, @ret = @ret OUTPUT;
    SELECT @ret AS Estado;
END
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_usuario_obtener_campamentos_y_perfiles
    @Rut varchar(20)
AS
BEGIN
    SET NOCOUNT ON;
    EXEC dbo.USU_ObtieneCampamentosYPerfilesUsuario @UsuarioRut = @Rut;
END
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_usuario_obtener_para_login
    @Rut varchar(20),
    @LoginInterno int = 0
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-20
    --  description: Fila activa del usuario con hashes MD5/BCrypt y bloqueo para verificar credenciales.
    --======================================================
    SET NOCOUNT ON;
    SELECT TOP (1)
        u.Id,
        u.Rut,
        u.Nombre,
        u.Apellidos,
        u.Password AS HashContrasena,
        u.PasswordV2 AS HashContrasenaV2,
        u.PerfilId,
        u.EmpresaMandanteId,
        u.Md5Retirado,
        CASE
            WHEN u.BloqueadaHasta IS NOT NULL AND u.BloqueadaHasta > GETDATE() THEN 1
            ELSE 0
        END AS Bloqueada
    FROM dbo.Usuarios AS u WITH (NOLOCK)
    WHERE u.Rut = @Rut
      AND u.IsActive = 1
      AND (
            NULLIF(LTRIM(RTRIM(u.Password)), N'') IS NOT NULL
            OR NULLIF(LTRIM(RTRIM(u.PasswordV2)), N'') IS NOT NULL
          )
    ORDER BY u.FechaCreacion DESC, u.Id DESC;
END
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_usuario_actualizar_password
    @Rut varchar(20),
    @PasswordHash varchar(200),
    @HuellaMd5 varchar(32) = NULL,
    @Ret int OUTPUT
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-20
    --  description: Graba BCrypt en PasswordV2, historial y valida huella MD5 según Listas.usrpasshist.
    --======================================================
    SET NOCOUNT ON;
    SET @Ret = -1;
    SET XACT_ABORT ON;

    IF @PasswordHash IS NULL OR LEN(@PasswordHash) <> 60 OR @PasswordHash NOT LIKE '$2%'
        RETURN;

    IF @HuellaMd5 IS NOT NULL
       AND (LEN(@HuellaMd5) <> 32 OR @HuellaMd5 LIKE '%[^0-9A-Fa-f]%')
        RETURN;

    DECLARE @CantidadHistorico int;
    SELECT @CantidadHistorico = TRY_CONVERT(int, Descripcion)
    FROM dbo.Listas
    WHERE IdTabla = 34 AND Valor1 = 'usrpasshist';

    SET @CantidadHistorico = ISNULL(@CantidadHistorico, 0);
    IF @CantidadHistorico < 0
        SET @CantidadHistorico = 0;

    IF @HuellaMd5 IS NOT NULL AND EXISTS
    (
        SELECT 1
        FROM
        (
            SELECT TOP (@CantidadHistorico) Password
            FROM dbo.HistoricoPassword WITH (NOLOCK)
            WHERE Rut = @Rut
            ORDER BY FechaCreacion DESC, Id DESC
        ) AS h
        WHERE h.Password = @HuellaMd5
    )
    BEGIN
        SET @Ret = -3;
        RETURN;
    END

    DECLARE @UsuarioCreacion int;
    SELECT TOP (1) @UsuarioCreacion = Id
    FROM dbo.Usuarios WITH (NOLOCK)
    WHERE Rut = @Rut
    ORDER BY CASE WHEN IsActive = 1 THEN 0 ELSE 1 END, FechaCreacion DESC, Id DESC;

    IF @UsuarioCreacion IS NULL
        RETURN;

    BEGIN TRANSACTION;

    UPDATE dbo.Usuarios
    SET PasswordV2 = @PasswordHash,
        Md5Retirado = 1,
        IntentosFallidos = 0,
        BloqueadaHasta = NULL
    WHERE Rut = @Rut;

    IF @@ROWCOUNT = 0
    BEGIN
        ROLLBACK TRANSACTION;
        RETURN;
    END

    INSERT INTO dbo.HistoricoPassword (Rut, Password, FechaCreacion, UsuarioCreacion)
    VALUES (@Rut, @PasswordHash, SYSDATETIME(), @UsuarioCreacion);

    COMMIT TRANSACTION;
    SET @Ret = 0;
END
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_usuario_cambiar_password_por_rut
    @Rut varchar(25),
    @PasswordHash varchar(200),
    @Ret int OUTPUT
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-20
    --  description: Cambio administrativo por RUT; solo hash BCrypt generado en la aplicación.
    --======================================================
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET @Ret = -1;

    IF NULLIF(LTRIM(RTRIM(@Rut)), '') IS NULL
       OR @PasswordHash IS NULL
       OR LEN(@PasswordHash) <> 60
       OR @PasswordHash NOT LIKE '$2%'
        RETURN;

    DECLARE @UsuarioId int;
    SELECT TOP (1) @UsuarioId = Id
    FROM dbo.Usuarios WITH (NOLOCK)
    WHERE Rut = @Rut
      AND IsActive = 1
    ORDER BY FechaCreacion DESC, Id DESC;

    IF @UsuarioId IS NULL
        RETURN;

    BEGIN TRANSACTION;

    UPDATE dbo.Usuarios
    SET PasswordV2 = @PasswordHash,
        Md5Retirado = 1,
        IntentosFallidos = 0,
        BloqueadaHasta = NULL
    WHERE Id = @UsuarioId;

    IF @@ROWCOUNT <> 1
    BEGIN
        ROLLBACK TRANSACTION;
        RETURN;
    END

    INSERT INTO dbo.HistoricoPassword
        (Rut, Password, FechaCreacion, UsuarioCreacion)
    VALUES
        (@Rut, @PasswordHash, SYSDATETIME(), @UsuarioId);

    COMMIT TRANSACTION;
    SET @Ret = 0;
END
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_usuario_reemplazar_hash
    @Rut varchar(20),
    @PasswordHash varchar(200),
    @Ret int OUTPUT
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-20
    --  description: Migra huella MD5 vigente en Password a PasswordV2 cuando V2 está vacío.
    --======================================================
    SET NOCOUNT ON;
    SET @Ret = -1;
    IF @PasswordHash IS NULL OR LEN(@PasswordHash) <> 60 OR @PasswordHash NOT LIKE '$2%'
        RETURN;

    UPDATE dbo.Usuarios
    SET PasswordV2 = @PasswordHash,
        Md5Retirado = 1
    WHERE Rut = @Rut
      AND NULLIF(LTRIM(RTRIM(PasswordV2)), N'') IS NULL
      AND LEN(Password) = 32
      AND Password NOT LIKE '%[^0-9A-Fa-f]%';

    IF @@ROWCOUNT > 0
        SET @Ret = 0;
END
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_usuario_retirar_md5
    @Rut varchar(20),
    @Ret int OUTPUT
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-20
    --  description: Marca Md5Retirado; copia BCrypt desde Password a PasswordV2 sin alterar Password legado.
    --======================================================
    SET NOCOUNT ON;
    SET @Ret = -1;
    UPDATE dbo.Usuarios
    SET Md5Retirado = 1,
        PasswordV2 = CASE
            WHEN NULLIF(LTRIM(RTRIM(PasswordV2)), N'') IS NULL
                 AND Password LIKE '$2%'
                 AND LEN(Password) >= 50 THEN Password
            ELSE PasswordV2
        END
    WHERE Rut = @Rut
      AND (
            NULLIF(LTRIM(RTRIM(PasswordV2)), N'') IS NOT NULL
            OR (Password LIKE '$2%' AND LEN(Password) >= 50)
          );

    IF @@ROWCOUNT > 0
        SET @Ret = 0;
END
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_usuario_registrar_intento_fallido
    @Rut varchar(20),
    @Intentos int OUTPUT,
    @Bloqueada bit OUTPUT
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-20
    --  description: Registra intento fallido y bloqueo temporal según ReglasCuenta (umbrales en aplicación).
    --======================================================
    SET NOCOUNT ON;

    DECLARE @Ahora datetime = GETDATE();
    SET @Intentos = 0;
    SET @Bloqueada = 0;

    UPDATE dbo.Usuarios
    SET IntentosFallidos = 0,
        BloqueadaHasta = NULL
    WHERE Rut = @Rut
      AND BloqueadaHasta IS NOT NULL
      AND BloqueadaHasta <= @Ahora;

    UPDATE dbo.Usuarios
    SET IntentosFallidos = IntentosFallidos + 1,
        BloqueadaHasta = CASE
            WHEN IntentosFallidos + 1 >= 5 THEN DATEADD(minute, 10, @Ahora)
            ELSE NULL
        END
    WHERE Rut = @Rut
      AND (BloqueadaHasta IS NULL OR BloqueadaHasta <= @Ahora);

    SELECT
        @Intentos = ISNULL(MAX(IntentosFallidos), 0),
        @Bloqueada = CONVERT(bit, ISNULL(MAX(CASE
            WHEN BloqueadaHasta IS NOT NULL AND BloqueadaHasta > @Ahora THEN 1
            ELSE 0
        END), 0))
    FROM dbo.Usuarios
    WHERE Rut = @Rut;
END
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_usuario_obtener_historial_contrasenas
    @Rut varchar(20)
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-20
    --  description: Devuelve las últimas contraseñas del historial según usrpasshist en Listas.
    --======================================================
    SET NOCOUNT ON;

    DECLARE @Cantidad int;
    SELECT @Cantidad = TRY_CONVERT(int, Descripcion)
    FROM dbo.Listas
    WHERE IdTabla = 34 AND Valor1 = 'usrpasshist';

    SET @Cantidad = ISNULL(@Cantidad, 0);
    IF @Cantidad < 0
        SET @Cantidad = 0;

    SELECT TOP (@Cantidad) Password
    FROM dbo.HistoricoPassword
    WHERE Rut = @Rut
    ORDER BY FechaCreacion DESC, Id DESC;
END
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_usuario_reiniciar_intentos
    @Rut varchar(20)
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-20
    --  description: Limpia intentos fallidos y bloqueo tras autenticación exitosa.
    --======================================================
    SET NOCOUNT ON;

    UPDATE dbo.Usuarios
    SET IntentosFallidos = 0,
        BloqueadaHasta = NULL
    WHERE Rut = @Rut;
END
GO
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_menu_obtener_por_perfil
    @PerfilId int
AS
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-20
    --  description: Lista ítems de menú activos asignados al perfil (Menus + MenusPerfil).
    --======================================================
SET NOCOUNT ON;

SELECT
    m.Id,
    m.Nombre,
    m.Link,
    m.PadreId,
    m.Ubicacion,
    m.Orden,
    m.Icono
FROM dbo.Menus m
INNER JOIN dbo.MenusPerfil mp ON mp.MenuId = m.Id
WHERE mp.PerfilId = @PerfilId
  AND m.IsActive = 1
ORDER BY m.Ubicacion, m.Orden, m.Nombre;
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_censo_buscar
    @EmpresaMandanteId int,
    @CampamentoId int,
    @ModuloId int,
    @PisoId int,
    @HabitacionId int,
    @FechaCenso datetime2,
    @Turno varchar(10)
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-19
    --  description: Obtiene los censos de un campamento, con opción de filtrar por módulo, piso y habitación.
    --======================================================
    SET NOCOUNT ON;

    IF @CampamentoId <= 0
        RETURN;

    IF @ModuloId > 0 AND NOT EXISTS (
        SELECT 1
        FROM dbo.Pabellones
        WHERE Id = @ModuloId
          AND CampamentoId = @CampamentoId
          AND IsActive = 1)
        RETURN;

    IF @PisoId > 0 AND NOT EXISTS (
        SELECT 1
        FROM dbo.Modulos AS m
        INNER JOIN dbo.Pabellones AS p ON p.Id = m.PabellonId
        WHERE m.Id = @PisoId
          AND p.CampamentoId = @CampamentoId
          AND m.IsActive = 1)
        RETURN;

    IF @HabitacionId > 0 AND NOT EXISTS (
        SELECT 1
        FROM dbo.Habitaciones AS h
        INNER JOIN dbo.Modulos AS m ON m.Id = h.ModuloId
        INNER JOIN dbo.Pabellones AS p ON p.Id = m.PabellonId
        WHERE h.Id = @HabitacionId
          AND p.CampamentoId = @CampamentoId
          AND h.IsActive = 1)
        RETURN;

    EXEC dbo.HAB_ObtieneCensos
        @empresaMandante = @EmpresaMandanteId,
        @campamento = @CampamentoId,
        @modulo = @ModuloId,
        @piso = @PisoId,
        @habitacion = @HabitacionId,
        @fechaCenso = @FechaCenso,
        @turno = @Turno;
END
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_censo_buscar_por_usuario
    @EmpresaMandanteId int,
    @CampamentoId int,
    @Fecha date,
    @UsuarioId int
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-19
    --  description: Obtiene los censos de un usuario en un campamento específico.
    --======================================================
    SET NOCOUNT ON;

    EXEC dbo.CSO_ObtieneCensoByUser
        @empresaMandante = @EmpresaMandanteId,
        @campamento = @CampamentoId,
        @fecha = @Fecha,
        @usuario = @UsuarioId;
END
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_censo_listar_catalogo
    @CampamentoId int
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-23
    --  description: Catálogo censo con tipos de instalación y habitaciones QR (capacidad).
    --======================================================
    SET NOCOUNT ON;

    SELECT p.Id, p.Nombre AS Etiqueta, 0 AS PadreId
    FROM dbo.Pabellones AS p WITH (NOLOCK)
    WHERE p.IsActive = 1
      AND p.CampamentoId = @CampamentoId
    ORDER BY p.Nombre;

    SELECT m.Id, m.Nombre AS Etiqueta, m.PabellonId AS PadreId
    FROM dbo.Modulos AS m WITH (NOLOCK)
    INNER JOIN dbo.Pabellones AS p WITH (NOLOCK) ON p.Id = m.PabellonId
    WHERE m.IsActive = 1
      AND p.CampamentoId = @CampamentoId
    ORDER BY m.Nombre;

    SELECT h.Id, h.Nombre AS Etiqueta, h.ModuloId AS PadreId
    FROM dbo.Habitaciones AS h WITH (NOLOCK)
    INNER JOIN dbo.Modulos AS m WITH (NOLOCK) ON m.Id = h.ModuloId
    INNER JOIN dbo.Pabellones AS p WITH (NOLOCK) ON p.Id = m.PabellonId
    WHERE h.IsActive = 1
      AND p.CampamentoId = @CampamentoId
    ORDER BY h.Nombre;

    SELECT t.Id, t.Nombre AS Etiqueta, 0 AS PadreId
    FROM dbo.TiposInstalacion AS t WITH (NOLOCK)
    WHERE t.IsActive = 1
      AND (t.EmpresaMandanteId IS NULL OR EXISTS (
          SELECT 1 FROM dbo.Campamentos AS c
          WHERE c.Id = @CampamentoId AND c.EmpresaMandanteId = t.EmpresaMandanteId))
    ORDER BY t.Nombre;

    SELECT
        h.Id,
        h.Nombre AS Etiqueta,
        h.ModuloId AS PadreId,
        ISNULL(h.TipoInstalacionId, 0) AS TipoInstalacionId,
        ISNULL((
            SELECT COUNT(*)
            FROM dbo.Camas AS c WITH (NOLOCK)
            WHERE c.HabitacionId = h.Id AND c.IsActive = 1 AND c.Habilitada = 1
        ), CASE WHEN ISNULL(h.CantidadCamas, 0) > 0 THEN h.CantidadCamas ELSE 0 END) AS Capacidad
    FROM dbo.Habitaciones AS h WITH (NOLOCK)
    INNER JOIN dbo.Modulos AS m WITH (NOLOCK) ON m.Id = h.ModuloId
    INNER JOIN dbo.Pabellones AS p WITH (NOLOCK) ON p.Id = m.PabellonId
    WHERE h.IsActive = 1
      AND p.CampamentoId = @CampamentoId
    ORDER BY h.Nombre;
END
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_censo_obtener_habitacion_qr
    @CampamentoId int,
    @HabitacionId int
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-23
    --  description: Detalle de habitación para censo QR (módulo, piso, capacidad).
    --======================================================
    SET NOCOUNT ON;

    SELECT
        h.Id AS HabitacionId,
        h.Nombre AS Habitacion,
        p.Nombre AS Modulo,
        m.Nombre AS Piso,
        ISNULL((
            SELECT COUNT(*)
            FROM dbo.Camas AS c WITH (NOLOCK)
            WHERE c.HabitacionId = h.Id AND c.IsActive = 1 AND c.Habilitada = 1
        ), CASE WHEN ISNULL(h.CantidadCamas, 0) > 0 THEN h.CantidadCamas ELSE 0 END) AS Capacidad
    FROM dbo.Habitaciones AS h WITH (NOLOCK)
    INNER JOIN dbo.Modulos AS m WITH (NOLOCK) ON m.Id = h.ModuloId
    INNER JOIN dbo.Pabellones AS p WITH (NOLOCK) ON p.Id = m.PabellonId
    WHERE h.Id = @HabitacionId
      AND h.IsActive = 1
      AND p.CampamentoId = @CampamentoId;
END
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_censo_filtro_pertenece
    @CampamentoId int,
    @ModuloId int,
    @PisoId int,
    @HabitacionId int
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-19
    --  description: Verifica si pabellón, piso (módulo) u habitación del filtro pertenecen al campamento.
    --======================================================
    SET NOCOUNT ON;

    DECLARE @pertenece bit = 1;

    IF @CampamentoId <= 0
        SET @pertenece = 0;

    IF @ModuloId > 0 AND NOT EXISTS (
        SELECT 1
        FROM dbo.Pabellones WITH (NOLOCK)
        WHERE Id = @ModuloId
          AND CampamentoId = @CampamentoId
          AND IsActive = 1)
        SET @pertenece = 0;

    IF @PisoId > 0 AND NOT EXISTS (
        SELECT 1
        FROM dbo.Modulos AS m WITH (NOLOCK)
        INNER JOIN dbo.Pabellones AS p WITH (NOLOCK) ON p.Id = m.PabellonId
        WHERE m.Id = @PisoId
          AND p.CampamentoId = @CampamentoId
          AND m.IsActive = 1)
        SET @pertenece = 0;

    IF @HabitacionId > 0 AND NOT EXISTS (
        SELECT 1
        FROM dbo.Habitaciones AS h WITH (NOLOCK)
        INNER JOIN dbo.Modulos AS m WITH (NOLOCK) ON m.Id = h.ModuloId
        INNER JOIN dbo.Pabellones AS p WITH (NOLOCK) ON p.Id = m.PabellonId
        WHERE h.Id = @HabitacionId
          AND p.CampamentoId = @CampamentoId
          AND h.IsActive = 1)
        SET @pertenece = 0;

    SELECT @pertenece AS Pertenece;
END
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_censo_guardar
    @Id varchar(20),
    @HabitacionId int,
    @Cantidad int,
    @Fecha datetime2,
    @Turno varchar(10),
    @UsuarioId int,
    @CampamentoId int
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-19
    --  description: Persiste camas ocupadas de una fila de censo vía CSO_GuardaCenso; valida habitación en campamento.
    --======================================================
    SET NOCOUNT ON;

    IF NOT EXISTS (
        SELECT 1
        FROM dbo.Habitaciones AS h WITH (NOLOCK)
        INNER JOIN dbo.Modulos AS m WITH (NOLOCK) ON m.Id = h.ModuloId
        INNER JOIN dbo.Pabellones AS p WITH (NOLOCK) ON p.Id = m.PabellonId
        WHERE h.Id = @HabitacionId
          AND p.CampamentoId = @CampamentoId
          AND h.IsActive = 1)
    BEGIN
        SELECT 1 AS Resultado, N'La habitación no corresponde al campamento de la sesión.' AS Mensaje;
        RETURN;
    END

    DECLARE @ret int;
    EXEC dbo.CSO_GuardaCenso
        @id = @Id,
        @habitacion = @HabitacionId,
        @cantidad = @Cantidad,
        @fecha = @Fecha,
        @tipoTurno = @Turno,
        @usuario = @UsuarioId,
        @ret = @ret OUTPUT;
END
GO
GO

SET NOCOUNT ON;
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_censo_listar_catalogo
    @CampamentoId int
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-23
    --  description: Catálogo censo con tipos de instalación y habitaciones QR (capacidad).
    --======================================================
    SET NOCOUNT ON;

    SELECT p.Id, p.Nombre AS Etiqueta, 0 AS PadreId
    FROM dbo.Pabellones AS p WITH (NOLOCK)
    WHERE p.IsActive = 1
      AND p.CampamentoId = @CampamentoId
    ORDER BY p.Nombre;

    SELECT m.Id, m.Nombre AS Etiqueta, m.PabellonId AS PadreId
    FROM dbo.Modulos AS m WITH (NOLOCK)
    INNER JOIN dbo.Pabellones AS p WITH (NOLOCK) ON p.Id = m.PabellonId
    WHERE m.IsActive = 1
      AND p.CampamentoId = @CampamentoId
    ORDER BY m.Nombre;

    SELECT h.Id, h.Nombre AS Etiqueta, h.ModuloId AS PadreId
    FROM dbo.Habitaciones AS h WITH (NOLOCK)
    INNER JOIN dbo.Modulos AS m WITH (NOLOCK) ON m.Id = h.ModuloId
    INNER JOIN dbo.Pabellones AS p WITH (NOLOCK) ON p.Id = m.PabellonId
    WHERE h.IsActive = 1
      AND p.CampamentoId = @CampamentoId
    ORDER BY h.Nombre;

    SELECT t.Id, t.Nombre AS Etiqueta, 0 AS PadreId
    FROM dbo.TiposInstalacion AS t WITH (NOLOCK)
    WHERE t.IsActive = 1
      AND (t.EmpresaMandanteId IS NULL OR EXISTS (
          SELECT 1 FROM dbo.Campamentos AS c
          WHERE c.Id = @CampamentoId AND c.EmpresaMandanteId = t.EmpresaMandanteId))
    ORDER BY t.Nombre;

    SELECT
        h.Id,
        h.Nombre AS Etiqueta,
        h.ModuloId AS PadreId,
        ISNULL(h.TipoInstalacionId, 0) AS TipoInstalacionId,
        ISNULL((
            SELECT COUNT(*)
            FROM dbo.Camas AS c WITH (NOLOCK)
            WHERE c.HabitacionId = h.Id AND c.IsActive = 1 AND c.Habilitada = 1
        ), CASE WHEN ISNULL(h.CantidadCamas, 0) > 0 THEN h.CantidadCamas ELSE 0 END) AS Capacidad
    FROM dbo.Habitaciones AS h WITH (NOLOCK)
    INNER JOIN dbo.Modulos AS m WITH (NOLOCK) ON m.Id = h.ModuloId
    INNER JOIN dbo.Pabellones AS p WITH (NOLOCK) ON p.Id = m.PabellonId
    WHERE h.IsActive = 1
      AND p.CampamentoId = @CampamentoId
    ORDER BY h.Nombre;
END
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_censo_obtener_habitacion_qr
    @CampamentoId int,
    @HabitacionId int
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-23
    --  description: Detalle de habitación para censo QR (módulo, piso, capacidad).
    --======================================================
    SET NOCOUNT ON;

    SELECT
        h.Id AS HabitacionId,
        h.Nombre AS Habitacion,
        p.Nombre AS Modulo,
        m.Nombre AS Piso,
        ISNULL((
            SELECT COUNT(*)
            FROM dbo.Camas AS c WITH (NOLOCK)
            WHERE c.HabitacionId = h.Id AND c.IsActive = 1 AND c.Habilitada = 1
        ), CASE WHEN ISNULL(h.CantidadCamas, 0) > 0 THEN h.CantidadCamas ELSE 0 END) AS Capacidad
    FROM dbo.Habitaciones AS h WITH (NOLOCK)
    INNER JOIN dbo.Modulos AS m WITH (NOLOCK) ON m.Id = h.ModuloId
    INNER JOIN dbo.Pabellones AS p WITH (NOLOCK) ON p.Id = m.PabellonId
    WHERE h.Id = @HabitacionId
      AND h.IsActive = 1
      AND p.CampamentoId = @CampamentoId;
END
GO
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_reserva_buscar
    @CampamentoId int,
    @Id int = 0,
    @AreaId int = 0,
    @Origen varchar(20) = '0',
    @SolicitudId int = 0,
    @Estado varchar(2) = '0',
    @FechaReserva date = NULL,
    @FechaReservaDesde date = NULL,
    @FechaReservaHasta date = NULL,
    @FechaLlegada date = NULL,
    @FechaSalida date = NULL,
    @CheckIn date = NULL,
    @CheckOut date = NULL,
    @PasajeroId int = 0,
    @HabitacionId int = 0,
    @TieneAgua varchar(2) = '0',
    @MaxFilas int = 5000
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-20
    --  description: Listado de reservas con filtros; rango 30 días y TOP @MaxFilas por defecto.
    --======================================================
    SET NOCOUNT ON;

    DECLARE @DesdeEfectivo date = @FechaReservaDesde;
    DECLARE @HastaEfectivo date = @FechaReservaHasta;

    IF @DesdeEfectivo IS NULL AND @HastaEfectivo IS NULL AND @FechaReserva IS NULL
       AND @FechaLlegada IS NULL AND @FechaSalida IS NULL AND @CheckIn IS NULL AND @CheckOut IS NULL
    BEGIN
        SET @HastaEfectivo = CAST(GETDATE() AS date);
        SET @DesdeEfectivo = DATEADD(day, -7, @HastaEfectivo);
    END

    SELECT TOP (@MaxFilas)
        r.Id,
        r.AreaEmpresaContratistaId AS AreaId,
        r.PasajeroId,
        r.HabitacionId,
        r.TurnoId,
        RTRIM(ISNULL(e.Nombre, '')) + ' - ' + RTRIM(ISNULL(a.Nombre, '')) AS GrupoEmpresa,
        LTRIM(RTRIM(ISNULL(u.Nombre, '') + ' ' + ISNULL(u.Apellidos, ''))) AS Pasajero,
        RTRIM(ISNULL(h.Nombre, '')) AS Habitacion,
        RTRIM(ISNULL(le.Descripcion, r.Estado)) AS Estado,
        RTRIM(r.Estado) AS EstadoNumero,
        CONVERT(varchar(10), r.FechaReserva, 103) AS FechaReserva,
        CONVERT(varchar(10), r.FechaLlegada, 103) + ' ' + CONVERT(varchar(5), r.FechaLlegada, 108) AS Llegada,
        CASE
            WHEN r.FechaSalida IS NULL THEN '<Sin Asignar>'
            ELSE CONVERT(varchar(10), r.FechaSalida, 103) + ' ' + CONVERT(varchar(5), r.FechaSalida, 108)
        END AS Salida,
        CASE WHEN r.CheckIn IS NULL THEN NULL ELSE CONVERT(varchar(10), r.CheckIn, 103) + ' ' + CONVERT(varchar(5), r.CheckIn, 108) END AS CheckIn,
        CASE WHEN r.CheckOut IS NULL THEN NULL ELSE CONVERT(varchar(10), r.CheckOut, 103) + ' ' + CONVERT(varchar(5), r.CheckOut, 108) END AS CheckOut
    FROM dbo.Reservas AS r WITH (NOLOCK)
    LEFT JOIN dbo.AreasEmpresa AS a WITH (NOLOCK) ON a.Id = r.AreaEmpresaContratistaId
    LEFT JOIN dbo.Empresas AS e WITH (NOLOCK) ON e.Id = a.EmpresaId
    LEFT JOIN dbo.Usuarios AS u WITH (NOLOCK) ON u.Id = r.PasajeroId
    LEFT JOIN dbo.Habitaciones AS h WITH (NOLOCK) ON h.Id = r.HabitacionId
    LEFT JOIN dbo.Listas AS le WITH (NOLOCK) ON le.IdTabla = r.EstadoTabla AND le.Valor1 = r.Estado
    WHERE r.CampamentoId = @CampamentoId
      AND (@Id = 0 OR r.Id = @Id)
      AND (@AreaId = 0 OR r.AreaEmpresaContratistaId = @AreaId)
      AND (@Origen = '0' OR r.OrigenReserva = @Origen)
      AND (@SolicitudId = 0 OR r.SolicitudAlojamientoId = @SolicitudId)
      AND (
            @Estado = '0'
            OR (@Estado = 'I' AND r.Estado = 'A' AND r.CheckIn IS NOT NULL AND r.CheckOut IS NULL)
            OR (@Estado = 'O' AND r.Estado = 'A' AND r.CheckIn IS NOT NULL AND r.CheckOut IS NOT NULL)
            OR (@Estado = 'A' AND r.Estado = 'A' AND r.CheckIn IS NULL AND r.CheckOut IS NULL)
            OR (@Estado = 'N' AND r.Estado = 'N')
            OR (@Estado = 'F' AND r.Estado = 'F')
          )
      AND (
            (@DesdeEfectivo IS NOT NULL AND r.FechaReserva >= @DesdeEfectivo
                AND (@HastaEfectivo IS NULL OR r.FechaReserva < DATEADD(day, 1, @HastaEfectivo)))
            OR (@DesdeEfectivo IS NULL AND @FechaReserva IS NOT NULL
                AND r.FechaReserva >= @FechaReserva
                AND r.FechaReserva < DATEADD(day, 1, @FechaReserva))
          )
      AND (@FechaLlegada IS NULL OR CONVERT(date, r.FechaLlegada) = @FechaLlegada)
      AND (@FechaSalida IS NULL OR CONVERT(date, r.FechaSalida) = @FechaSalida)
      AND (@CheckIn IS NULL OR CONVERT(date, r.CheckIn) = @CheckIn)
      AND (@CheckOut IS NULL OR CONVERT(date, r.CheckOut) = @CheckOut)
      AND (@PasajeroId = 0 OR r.PasajeroId = @PasajeroId)
      AND (@HabitacionId = 0 OR r.HabitacionId = @HabitacionId)
      AND (
            @TieneAgua = '0'
            OR (@TieneAgua = '1' AND r.TieneAgua = 1)
            OR (@TieneAgua <> '0' AND @TieneAgua <> '1' AND r.TieneAgua = 0)
          )
    ORDER BY r.Id DESC
    OPTION (RECOMPILE);
END
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_reserva_listar_catalogo
    @EmpresaMandanteId int,
    @CampamentoId int
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-20
    --  description: Catálogos para formulario: áreas, estados, pasajeros, habitaciones y turnos.
    --======================================================
    SET NOCOUNT ON;

    SELECT a.Id, e.Nombre + ' - ' + a.Nombre AS Etiqueta
    FROM dbo.EmpresasMandanteAreasEmpresaContratista AS rel WITH (NOLOCK)
    INNER JOIN dbo.AreasEmpresa AS a WITH (NOLOCK) ON a.Id = rel.AreaEmpresaContratistaId
    INNER JOIN dbo.Empresas AS e WITH (NOLOCK) ON e.Id = a.EmpresaId
    WHERE rel.EmpresaMandanteId = @EmpresaMandanteId
      AND a.IsActive = 1
    ORDER BY Etiqueta;

    SELECT Valor1 AS Id, Descripcion AS Etiqueta
    FROM dbo.Listas WITH (NOLOCK)
    WHERE IdTabla = 5
    ORDER BY Orden, Descripcion;

    SELECT u.Id, LTRIM(RTRIM(ISNULL(u.Rut, '') + ' - ' + u.Nombre + ' ' + u.Apellidos)) AS Etiqueta
    FROM dbo.Usuarios AS u WITH (NOLOCK)
    WHERE u.EmpresaMandanteId = @EmpresaMandanteId
      AND u.IsActive = 1
    ORDER BY Etiqueta;

    SELECT h.Id, h.Nombre AS Etiqueta
    FROM dbo.Habitaciones AS h WITH (NOLOCK)
    INNER JOIN dbo.Modulos AS m WITH (NOLOCK) ON m.Id = h.ModuloId
    INNER JOIN dbo.Pabellones AS p WITH (NOLOCK) ON p.Id = m.PabellonId
    WHERE h.IsActive = 1
      AND h.IsReservable = 1
      AND (@CampamentoId = 0 OR p.CampamentoId = @CampamentoId)
    ORDER BY h.Nombre;

    SELECT Id, Nombre, TipoTurno
    FROM dbo.Turnos WITH (NOLOCK)
    WHERE EmpresaMandanteId = @EmpresaMandanteId
      AND IsActive = 1
    ORDER BY Nombre;
END
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_reserva_crear
    @EmpresaMandanteId int,
    @CampamentoId int,
    @AreaId int,
    @FechaReserva datetime2,
    @FechaLlegada datetime2,
    @FechaSalida datetime2 = NULL,
    @Observacion nvarchar(200) = NULL,
    @TurnoId int,
    @UsuarioId int,
    @Id int OUTPUT
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-20
    --  description: Alta de reserva manual (origen R, estado P) con tablas legado 5, 6 y 10.
    --======================================================
    SET NOCOUNT ON;

    DECLARE @TipoTurno varchar(20);
    SELECT @TipoTurno = TipoTurno
    FROM dbo.Turnos WITH (NOLOCK)
    WHERE Id = @TurnoId
      AND EmpresaMandanteId = @EmpresaMandanteId
      AND IsActive = 1;

    IF @TipoTurno IS NULL
    BEGIN
        RAISERROR('El turno no corresponde a la empresa de la sesión.', 16, 1);
        RETURN;
    END

    IF NOT EXISTS (
        SELECT 1
        FROM dbo.EmpresasMandanteAreasEmpresaContratista WITH (NOLOCK)
        WHERE EmpresaMandanteId = @EmpresaMandanteId
          AND AreaEmpresaContratistaId = @AreaId)
    BEGIN
        RAISERROR('El área no corresponde a la empresa de la sesión.', 16, 1);
        RETURN;
    END

    INSERT INTO dbo.Reservas (
        EmpresaMandanteId,
        CampamentoId,
        AreaEmpresaContratistaId,
        OrigenReservaTabla,
        OrigenReserva,
        SolicitudAlojamientoId,
        FechaReserva,
        FechaLlegada,
        FechaSalida,
        Observacion,
        EstadoTabla,
        Estado,
        PasajeroId,
        TurnoId,
        TipoTurnoTabla,
        TipoTurno,
        TieneAgua,
        FechaCreacion,
        UsuarioCreacionId,
        FechaActualizacion)
    VALUES (
        @EmpresaMandanteId,
        @CampamentoId,
        @AreaId,
        5,
        'R',
        NULL,
        @FechaReserva,
        @FechaLlegada,
        @FechaSalida,
        @Observacion,
        6,
        'P',
        @UsuarioId,
        @TurnoId,
        10,
        @TipoTurno,
        0,
        GETDATE(),
        @UsuarioId,
        GETDATE());

    SET @Id = CAST(SCOPE_IDENTITY() AS int);
END
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_reserva_esta_en_campamento
    @ReservaId int,
    @CampamentoId int
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-20
    --  description: Indica si la reserva pertenece al campamento de sesión.
    --======================================================
    SET NOCOUNT ON;
    SELECT CAST(CASE WHEN EXISTS (
        SELECT 1
        FROM dbo.Reservas WITH (NOLOCK)
        WHERE Id = @ReservaId
          AND CampamentoId = @CampamentoId
    ) THEN 1 ELSE 0 END AS bit) AS Pertenece;
END
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_reserva_actualizar
    @ReservaId int,
    @EmpresaMandanteId int,
    @CampamentoId int,
    @AreaId int,
    @FechaReserva datetime2,
    @FechaLlegada datetime2,
    @FechaSalida datetime2 = NULL,
    @Observacion nvarchar(200) = NULL,
    @TurnoId int,
    @PasajeroId int = NULL,
    @HabitacionId int = NULL,
    @Estado char(1),
    @TieneAgua bit,
    @UsuarioId int
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-20
    --  description: Edición de reserva; valida turno, área, fechas y cupo en habitación.
    --======================================================
    SET NOCOUNT ON;

    IF NOT EXISTS (SELECT 1 FROM dbo.Reservas WITH (NOLOCK) WHERE Id = @ReservaId AND CampamentoId = @CampamentoId)
        THROW 51020, 'La reserva no corresponde al campamento.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.Turnos WITH (NOLOCK) WHERE Id = @TurnoId AND EmpresaMandanteId = @EmpresaMandanteId AND IsActive = 1)
        THROW 51021, 'El turno no corresponde a la empresa.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.EmpresasMandanteAreasEmpresaContratista WITH (NOLOCK)
                   WHERE EmpresaMandanteId = @EmpresaMandanteId AND AreaEmpresaContratistaId = @AreaId)
        THROW 51022, 'El área no corresponde a la empresa.', 1;
    IF @FechaSalida IS NOT NULL AND @FechaSalida < @FechaLlegada
        THROW 51023, 'La fecha de salida no puede ser anterior a la llegada.', 1;
    IF @HabitacionId IS NOT NULL
       AND EXISTS (
           SELECT 1
           FROM dbo.Habitaciones AS h WITH (NOLOCK)
           WHERE h.Id = @HabitacionId
             AND h.CantidadCamas IS NOT NULL
             AND (
                 SELECT COUNT_BIG(1)
                 FROM dbo.Reservas AS r2 WITH (NOLOCK)
                 WHERE r2.HabitacionId = @HabitacionId
                   AND r2.Id <> @ReservaId
                   AND r2.Estado NOT IN ('N', 'F')
                   AND r2.FechaLlegada <= ISNULL(@FechaSalida, @FechaLlegada)
                   AND ISNULL(r2.FechaSalida, r2.FechaLlegada) >= @FechaLlegada
             ) >= h.CantidadCamas
       )
        THROW 51024, 'La habitacion no tiene camas disponibles para el periodo indicado.', 1;

    UPDATE dbo.Reservas
    SET EmpresaMandanteId = @EmpresaMandanteId,
        AreaEmpresaContratistaId = @AreaId,
        FechaReserva = @FechaReserva,
        FechaLlegada = @FechaLlegada,
        FechaSalida = @FechaSalida,
        Observacion = @Observacion,
        TurnoId = @TurnoId,
        PasajeroId = @PasajeroId,
        HabitacionId = @HabitacionId,
        Estado = @Estado,
        TieneAgua = @TieneAgua,
        UsuarioActualizacionId = @UsuarioId,
        FechaActualizacion = GETDATE()
    WHERE Id = @ReservaId AND CampamentoId = @CampamentoId;
END
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_reserva_registrar_movimiento
    @ReservaId int,
    @Fecha datetime2,
    @UsuarioId int,
    @Operacion char(1),
    @CampamentoId int,
    @Ret int OUTPUT
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-20
    --  description: Check-in u out vía RES_RealizaCheckX; en out invoca he_sp_reserva_finalizar_checkout.
    --======================================================
    SET NOCOUNT ON;

    IF NOT EXISTS (
        SELECT 1
        FROM dbo.Reservas WITH (NOLOCK)
        WHERE Id = @ReservaId
          AND CampamentoId = @CampamentoId)
    BEGIN
        RAISERROR('La reserva no corresponde al campamento de la sesión.', 16, 1);
        RETURN;
    END

    EXEC dbo.RES_RealizaCheckX
        @reservaId = @ReservaId,
        @fecha = @Fecha,
        @usuario = @UsuarioId,
        @operacion = @Operacion,
        @ret = @Ret OUTPUT;

    IF @Operacion = 'O' AND ISNULL(@Ret, 0) > 0
        EXEC dbo.he_sp_reserva_finalizar_checkout @ReservaId = @ReservaId, @UsuarioId = @UsuarioId;
END
GO
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_reserva_anular
    @ReservaId int,
    @EmpresaMandanteId int,
    @CampamentoId int,
    @UsuarioId int
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-23
    --  description: Anula una reserva.
    --======================================================
    SET NOCOUNT ON;

    IF NOT EXISTS (
        SELECT 1 FROM dbo.Reservas WITH (UPDLOCK, HOLDLOCK)
        WHERE Id = @ReservaId AND CampamentoId = @CampamentoId)
        THROW 51020, 'La reserva no corresponde al campamento.', 1;

    IF EXISTS (
        SELECT 1 FROM dbo.Reservas WITH (NOLOCK)
        WHERE Id = @ReservaId AND Estado IN ('N', 'F'))
        THROW 51025, 'La reserva ya está anulada o finalizada.', 1;

    UPDATE dbo.Reservas
    SET Estado = 'N',
        UsuarioActualizacionId = @UsuarioId,
        FechaActualizacion = GETDATE()
    WHERE Id = @ReservaId AND CampamentoId = @CampamentoId;
END
GO
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_reserva_reversar_movimiento
    @ReservaId int,
    @CampamentoId int,
    @UsuarioId int
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-23
    --  description: Reversa el último movimiento operativo de una reserva.
    --======================================================
    SET NOCOUNT ON;

    IF NOT EXISTS (
        SELECT 1
        FROM dbo.Reservas WITH (UPDLOCK, HOLDLOCK)
        WHERE Id = @ReservaId AND CampamentoId = @CampamentoId)
    BEGIN
        RAISERROR('La reserva no corresponde al campamento.', 16, 1);
        RETURN;
    END;

    DECLARE @Estado char(1);
    DECLARE @CheckIn datetime;
    DECLARE @CheckOut datetime;

    SELECT @Estado = Estado, @CheckIn = CheckIn, @CheckOut = CheckOut
    FROM dbo.Reservas WITH (NOLOCK)
    WHERE Id = @ReservaId;

    IF @Estado <> 'A'
    BEGIN
        RAISERROR('Solo se puede anular movimientos en reservas asignadas.', 16, 1);
        RETURN;
    END;

    IF @CheckOut IS NOT NULL
    BEGIN
        UPDATE dbo.Reservas
        SET CheckOut = NULL,
            UsuarioActualizacionId = @UsuarioId,
            FechaActualizacion = GETDATE()
        WHERE Id = @ReservaId AND CampamentoId = @CampamentoId;
        RETURN;
    END;

    IF @CheckIn IS NOT NULL
    BEGIN
        UPDATE dbo.Reservas
        SET CheckIn = NULL,
            UsuarioActualizacionId = @UsuarioId,
            FechaActualizacion = GETDATE()
        WHERE Id = @ReservaId AND CampamentoId = @CampamentoId;
        RETURN;
    END;

    RAISERROR('La reserva no tiene check-in ni check-out para anular.', 16, 1);
END
GO
GO

IF OBJECT_ID(N'dbo.Banos', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.Banos
    (
        Id                   int            NOT NULL IDENTITY(1, 1),
        CampamentoId         int            NOT NULL,
        CodigoNombre         nvarchar(100)  NOT NULL,
        Ubicacion            nvarchar(200)  NOT NULL,
        TipoSexo             varchar(10)    NOT NULL,
        Estado               varchar(20)    NOT NULL CONSTRAINT DF_Banos_Estado DEFAULT ('ACTIVO'),
        IsActive             bit            NOT NULL CONSTRAINT DF_Banos_IsActive DEFAULT (1),
        FechaCreacion        datetime2(7)   NOT NULL CONSTRAINT DF_Banos_FechaCreacion DEFAULT (SYSUTCDATETIME()),
        UsuarioCreacionId    int            NULL,
        FechaActualizacion   datetime2(7)   NULL,
        UsuarioActualizacionId int          NULL,
        CONSTRAINT PK_Banos PRIMARY KEY CLUSTERED (Id),
        CONSTRAINT FK_Banos_Campamento FOREIGN KEY (CampamentoId) REFERENCES dbo.Campamentos (Id)
    );

    CREATE UNIQUE NONCLUSTERED INDEX UX_Banos_Campamento_Codigo_Ubicacion
        ON dbo.Banos (CampamentoId, CodigoNombre, Ubicacion)
        WHERE IsActive = 1;
END
GO

IF OBJECT_ID(N'dbo.Camas', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.Camas
    (
        Id                   int            NOT NULL IDENTITY(1, 1),
        HabitacionId         int            NOT NULL,
        CodigoCama           nvarchar(50)   NOT NULL,
        Habilitada           bit            NOT NULL CONSTRAINT DF_Camas_Habilitada DEFAULT (1),
        Orden                int            NOT NULL CONSTRAINT DF_Camas_Orden DEFAULT (0),
        IsActive             bit            NOT NULL CONSTRAINT DF_Camas_IsActive DEFAULT (1),
        FechaCreacion        datetime2(7)   NOT NULL CONSTRAINT DF_Camas_FechaCreacion DEFAULT (SYSUTCDATETIME()),
        UsuarioCreacionId    int            NULL,
        FechaActualizacion   datetime2(7)   NULL,
        UsuarioActualizacionId int          NULL,
        CONSTRAINT PK_Camas PRIMARY KEY CLUSTERED (Id),
        CONSTRAINT FK_Camas_Habitacion FOREIGN KEY (HabitacionId) REFERENCES dbo.Habitaciones (Id)
    );

    IF NOT EXISTS (
        SELECT 1
        FROM sys.indexes i
        INNER JOIN sys.tables t
            ON i.object_id = t.object_id
        INNER JOIN sys.schemas s
            ON t.schema_id = s.schema_id
        WHERE i.name = N'UX_Camas_Habitacion_Codigo'
          AND t.name = N'Camas'
          AND s.name = N'dbo'
    )
    BEGIN
        CREATE UNIQUE NONCLUSTERED INDEX UX_Camas_Habitacion_Codigo
            ON dbo.Camas (HabitacionId, CodigoCama)
            WHERE IsActive = 1;
    END;
    
END
GO

IF COL_LENGTH(N'dbo.Habitaciones', N'BanoId') IS NULL
    ALTER TABLE dbo.Habitaciones ADD BanoId int NULL;
GO

IF COL_LENGTH(N'dbo.Habitaciones', N'BanoId') IS NOT NULL
   AND NOT EXISTS (SELECT 1 FROM sys.foreign_keys WHERE name = N'FK_Habitaciones_Banos')
BEGIN
    ALTER TABLE dbo.Habitaciones WITH NOCHECK
        ADD CONSTRAINT FK_Habitaciones_Banos FOREIGN KEY (BanoId) REFERENCES dbo.Banos (Id);
END
GO

IF COL_LENGTH(N'dbo.Habitaciones', N'PermiteUsoExclusivo') IS NULL
    ALTER TABLE dbo.Habitaciones ADD PermiteUsoExclusivo bit NOT NULL CONSTRAINT DF_Habitaciones_PermiteUsoExclusivo DEFAULT (0);
GO

IF COL_LENGTH(N'dbo.Habitaciones', N'PermiteUsoPorTurnos') IS NULL
    ALTER TABLE dbo.Habitaciones ADD PermiteUsoPorTurnos bit NOT NULL CONSTRAINT DF_Habitaciones_PermiteUsoPorTurnos DEFAULT (0);
GO

IF COL_LENGTH(N'dbo.Habitaciones', N'TiempoHigienizacionMin') IS NULL
    ALTER TABLE dbo.Habitaciones ADD TiempoHigienizacionMin int NULL;
GO

IF OBJECT_ID(N'dbo.Camas', N'U') IS NOT NULL
BEGIN
    ;WITH n AS (
        SELECT 1 AS numero
        UNION ALL
        SELECT numero + 1 FROM n WHERE numero < 100
    )
    INSERT INTO dbo.Camas (HabitacionId, CodigoCama, Habilitada, Orden, IsActive)
    SELECT h.Id,
           CONCAT(N'Cama ', n.numero),
           CASE WHEN h.IsActive = 1 THEN 1 ELSE 0 END,
           n.numero,
           1
    FROM dbo.Habitaciones AS h WITH (NOLOCK)
    INNER JOIN n ON n.numero <= CASE WHEN ISNULL(h.CantidadCamas, 0) < 1 THEN 1 ELSE h.CantidadCamas END
    WHERE NOT EXISTS (SELECT 1 FROM dbo.Camas AS c WHERE c.HabitacionId = h.Id AND c.IsActive = 1)
    OPTION (MAXRECURSION 200);
END
GO

UPDATE h
SET PermiteUsoPorTurnos = CASE WHEN ISNULL(h.MinutosMin, 0) > 0 OR ISNULL(h.MinutosMax, 0) > 0 THEN 1 ELSE 0 END,
    PermiteUsoExclusivo = CASE WHEN ISNULL(h.PersonasCantidadMax, 0) >= ISNULL(h.CantidadCamas, 1) AND h.CantidadCamas > 0 THEN 1 ELSE 0 END,
    TiempoHigienizacionMin = CASE WHEN h.TiempoHigienizacionMin IS NULL THEN h.MinutosMin ELSE h.TiempoHigienizacionMin END
FROM dbo.Habitaciones AS h
WHERE h.PermiteUsoPorTurnos = 0
  AND (ISNULL(h.MinutosMin, 0) > 0 OR ISNULL(h.MinutosMax, 0) > 0);
GO
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_bano_listar
    @CampamentoId int,
    @SoloActivos int = 1,
    @BanoId int = 0
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-20
    --  description: Lista baños del campamento y cantidad de habitaciones vinculadas.
    --======================================================
    SET NOCOUNT ON;

    SELECT
        b.Id,
        b.CodigoNombre,
        b.Ubicacion,
        b.TipoSexo,
        b.Estado,
        CAST(ISNULL(b.IsActive, 0) AS bit) AS IsActive,
        (SELECT COUNT(*) FROM dbo.Habitaciones AS h WITH (NOLOCK)
         WHERE h.BanoId = b.Id AND h.IsActive = 1) AS HabitacionesVinculadas
    FROM dbo.Banos AS b WITH (NOLOCK)
    WHERE b.CampamentoId = @CampamentoId
      AND (@SoloActivos = 0 OR b.IsActive = 1)
      AND (@BanoId = 0 OR b.Id = @BanoId)
    ORDER BY b.Ubicacion, b.CodigoNombre;
END
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_bano_habitaciones_activas_por_bano
    @BanoId int,
    @CampamentoId int
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-20
    --  description: Habitaciones activas asociadas a un baño en el campamento.
    --======================================================
    SET NOCOUNT ON;

    SELECT
        h.Id,
        h.Nombre
    FROM dbo.Habitaciones AS h WITH (NOLOCK)
    INNER JOIN dbo.Modulos AS m WITH (NOLOCK) ON m.Id = h.ModuloId
    INNER JOIN dbo.Pabellones AS p WITH (NOLOCK) ON p.Id = m.PabellonId
    WHERE h.BanoId = @BanoId
      AND h.IsActive = 1
      AND p.CampamentoId = @CampamentoId
    ORDER BY h.Nombre, h.Id;
END
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_bano_guardar
    @Id int,
    @CampamentoId int,
    @CodigoNombre nvarchar(100),
    @Ubicacion nvarchar(200),
    @TipoSexo varchar(10),
    @Estado varchar(20),
    @IsActive bit,
    @UsuarioId int,
    @IdResultado int OUTPUT,
    @Mensaje nvarchar(500) OUTPUT
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-20
    --  description: Alta y edición de baño; aplica RN-01 inactivación y RN-02 compatibilidad de genero.
    --======================================================
    SET NOCOUNT ON;
    SET @Mensaje = NULL;
    SET @IdResultado = 0;

    IF @CampamentoId <= 0
    BEGIN
        SET @Mensaje = N'Campamento inválido.';
        RETURN;
    END

    IF EXISTS (
        SELECT 1 FROM dbo.Banos WITH (NOLOCK)
        WHERE CampamentoId = @CampamentoId
          AND CodigoNombre = @CodigoNombre
          AND Ubicacion = @Ubicacion
          AND IsActive = 1
          AND Id <> @Id)
    BEGIN
        SET @Mensaje = N'Ya existe un baño activo con el mismo código en esa ubicación.';
        RETURN;
    END

    IF @Id > 0 AND @IsActive = 0
    BEGIN
        IF EXISTS (SELECT 1 FROM dbo.Habitaciones WITH (NOLOCK) WHERE BanoId = @Id AND IsActive = 1)
        BEGIN
            SET @Mensaje = N'RN-01: No puede inactivar el baño mientras tenga habitaciones activas vinculadas.';
            RETURN;
        END
    END

    IF @Id = 0
    BEGIN
        INSERT INTO dbo.Banos (CampamentoId, CodigoNombre, Ubicacion, TipoSexo, Estado, IsActive, UsuarioCreacionId)
        VALUES (@CampamentoId, @CodigoNombre, @Ubicacion, @TipoSexo, @Estado, @IsActive, @UsuarioId);
        SET @IdResultado = SCOPE_IDENTITY();
    END
    ELSE
    BEGIN
        IF NOT EXISTS (SELECT 1 FROM dbo.Banos WHERE Id = @Id AND CampamentoId = @CampamentoId)
        BEGIN
            SET @Mensaje = N'El baño no pertenece al campamento.';
            RETURN;
        END

        IF EXISTS (
            SELECT 1
            FROM dbo.Habitaciones AS h WITH (NOLOCK)
            WHERE h.BanoId = @Id AND h.IsActive = 1
              AND NOT (
                    @TipoSexo IN ('MIXTO', 'M', 'F')
                    OR (@TipoSexo = 'M' AND h.Sexo IN ('M', 'MIXTO', 'HOMBRE'))
                    OR (@TipoSexo = 'F' AND h.Sexo IN ('F', 'MIXTO', 'MUJER'))
                    OR (@TipoSexo = 'MUJER' AND h.Sexo IN ('F', 'MIXTO', 'MUJER'))
                    OR (@TipoSexo = 'HOMBRE' AND h.Sexo IN ('M', 'MIXTO', 'HOMBRE'))
                  ))
        BEGIN
            SET @Mensaje = N'RN-02: Hay habitaciones vinculadas con sexo incompatible con el baño.';
            RETURN;
        END

        UPDATE dbo.Banos
        SET CodigoNombre = @CodigoNombre,
            Ubicacion = @Ubicacion,
            TipoSexo = @TipoSexo,
            Estado = @Estado,
            IsActive = @IsActive,
            FechaActualizacion = SYSUTCDATETIME(),
            UsuarioActualizacionId = @UsuarioId
        WHERE Id = @Id;
        SET @IdResultado = @Id;
    END
END
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_cama_listar_por_habitacion
    @HabitacionId int,
    @CampamentoId int,
    @SoloActivas int = 1
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-20
    --  description: Camas de una habitación con tipo e inventario (CU-HAB-02).
    --======================================================
    SET NOCOUNT ON;

    SELECT
        c.Id,
        c.HabitacionId,
        c.CodigoCama,
        c.Habilitada,
        c.Orden,
        c.IsActive
    FROM dbo.Camas AS c WITH (NOLOCK)
    INNER JOIN dbo.Habitaciones AS h WITH (NOLOCK) ON h.Id = c.HabitacionId
    INNER JOIN dbo.Modulos AS m WITH (NOLOCK) ON m.Id = h.ModuloId
    INNER JOIN dbo.Pabellones AS p WITH (NOLOCK) ON p.Id = m.PabellonId
    WHERE c.HabitacionId = @HabitacionId
      AND p.CampamentoId = @CampamentoId
      AND (@SoloActivas = 0 OR c.IsActive = 1)
    ORDER BY c.Orden, c.CodigoCama;
END
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_cama_guardar
    @Id int,
    @HabitacionId int,
    @CodigoCama nvarchar(50),
    @Habilitada bit,
    @Orden int,
    @IsActive bit,
    @CampamentoId int,
    @UsuarioId int,
    @IdResultado int OUTPUT,
    @Mensaje nvarchar(500) OUTPUT
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-20
    --  description: Alta y edición de cama; actualiza conteos en Habitaciones.
    --======================================================
    SET NOCOUNT ON;
    SET @Mensaje = NULL;
    SET @IdResultado = 0;

    IF NOT EXISTS (
        SELECT 1 FROM dbo.Habitaciones AS h
        INNER JOIN dbo.Modulos AS m ON m.Id = h.ModuloId
        INNER JOIN dbo.Pabellones AS p ON p.Id = m.PabellonId
        WHERE h.Id = @HabitacionId AND p.CampamentoId = @CampamentoId)
    BEGIN
        SET @Mensaje = N'La habitación no pertenece al campamento.';
        RETURN;
    END

    IF @Id > 0
    BEGIN
        DECLARE @HabitacionRegistrada int;
        SELECT @HabitacionRegistrada = c.HabitacionId
        FROM dbo.Camas AS c WITH (NOLOCK)
        WHERE c.Id = @Id;

        IF @HabitacionRegistrada IS NULL
        BEGIN
            SET @Mensaje = N'La cama no existe.';
            RETURN;
        END

        IF @HabitacionRegistrada <> @HabitacionId
        BEGIN
            SET @Mensaje = N'Una cama no puede asignarse a otra habitación.';
            RETURN;
        END
    END

    IF @Id = 0
    BEGIN
        INSERT INTO dbo.Camas (HabitacionId, CodigoCama, Habilitada, Orden, IsActive, UsuarioCreacionId)
        VALUES (@HabitacionId, @CodigoCama, @Habilitada, @Orden, @IsActive, @UsuarioId);
        SET @IdResultado = SCOPE_IDENTITY();
    END
    ELSE
    BEGIN
        UPDATE c
        SET CodigoCama = @CodigoCama,
            Habilitada = @Habilitada,
            Orden = @Orden,
            IsActive = @IsActive,
            FechaActualizacion = SYSUTCDATETIME(),
            UsuarioActualizacionId = @UsuarioId
        FROM dbo.Camas AS c WITH (NOLOCK)
        WHERE c.Id = @Id AND c.HabitacionId = @HabitacionId;

        IF @@ROWCOUNT = 0
        BEGIN
            SET @Mensaje = N'No se pudo actualizar la cama.';
            RETURN;
        END

        SET @IdResultado = @Id;
    END

    DECLARE @fisicas int, @operativas int;
    SELECT @fisicas = COUNT(*) FROM dbo.Camas WHERE HabitacionId = @HabitacionId AND IsActive = 1;
    SELECT @operativas = COUNT(*) FROM dbo.Camas WHERE HabitacionId = @HabitacionId AND IsActive = 1 AND Habilitada = 1;

    UPDATE dbo.Habitaciones WITH (NOLOCK)
    SET CantidadCamas = CASE WHEN @fisicas > 0 THEN @fisicas ELSE CantidadCamas END
    WHERE Id = @HabitacionId;
END
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_habitacion_sincronizar_camas
    @HabitacionId int,
    @CantidadObjetivo int,
    @CampamentoId int,
    @UsuarioId int
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-20
    --  description: Crea o ajusta filas en Camas según CantidadCamas de la habitación.
    --======================================================
    SET NOCOUNT ON;

    IF @CantidadObjetivo < 1
        THROW 51080, 'La habitación debe tener al menos 1 cama.', 1;

    IF NOT EXISTS (
        SELECT 1 FROM dbo.Habitaciones AS h WITH (NOLOCK)
        INNER JOIN dbo.Modulos AS m WITH (NOLOCK) ON m.Id = h.ModuloId
        INNER JOIN dbo.Pabellones AS p WITH (NOLOCK) ON p.Id = m.PabellonId
        WHERE h.Id = @HabitacionId AND p.CampamentoId = @CampamentoId)
        THROW 51081, 'La habitación no pertenece al campamento.', 1;

    WHILE (SELECT COUNT(*) FROM dbo.Camas WHERE HabitacionId = @HabitacionId AND IsActive = 1) < @CantidadObjetivo
    BEGIN
        DECLARE @n int = (SELECT COUNT(*) FROM dbo.Camas WHERE HabitacionId = @HabitacionId AND IsActive = 1) + 1;
        INSERT INTO dbo.Camas (HabitacionId, CodigoCama, Habilitada, Orden, IsActive, UsuarioCreacionId)
        VALUES (@HabitacionId, CONCAT(N'Cama ', @n), 1, @n, 1, @UsuarioId);
    END

    UPDATE dbo.Camas
    SET IsActive = 0, FechaActualizacion = SYSUTCDATETIME(), UsuarioActualizacionId = @UsuarioId
    WHERE HabitacionId = @HabitacionId
      AND IsActive = 1
      AND Orden > @CantidadObjetivo;

    UPDATE dbo.Habitaciones SET CantidadCamas = @CantidadObjetivo WHERE Id = @HabitacionId;
END
GO
GO

IF OBJECT_ID(N'dbo.TipoCama', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.TipoCama
    (
        Id                     int            NOT NULL IDENTITY(1, 1),
        CampamentoId           int            NOT NULL,
        Nombre                 nvarchar(100)  NOT NULL,
        AnchoCm                smallint       NOT NULL,
        LargoCm                smallint       NOT NULL,
        IsActive               bit            NOT NULL CONSTRAINT DF_TipoCama_IsActive DEFAULT (1),
        FechaCreacion          datetime2(7)   NOT NULL CONSTRAINT DF_TipoCama_FechaCreacion DEFAULT (SYSUTCDATETIME()),
        UsuarioCreacionId      int            NULL,
        FechaActualizacion     datetime2(7)   NULL,
        UsuarioActualizacionId int            NULL,
        CONSTRAINT PK_TipoCama PRIMARY KEY CLUSTERED (Id),
        CONSTRAINT FK_TipoCama_Campamento FOREIGN KEY (CampamentoId) REFERENCES dbo.Campamentos (Id),
        CONSTRAINT CK_TipoCama_AnchoPos CHECK (AnchoCm > 0),
        CONSTRAINT CK_TipoCama_LargoPos CHECK (LargoCm > 0)
    );

    IF NOT EXISTS (
        SELECT 1
        FROM sys.indexes i
        INNER JOIN sys.tables t
            ON i.object_id = t.object_id
        INNER JOIN sys.schemas s
            ON t.schema_id = s.schema_id
        WHERE i.name = N'UX_TipoCama_Campamento_Nombre'
          AND t.name = N'TipoCama'
          AND s.name = N'dbo'
    )
    BEGIN
        CREATE UNIQUE NONCLUSTERED INDEX UX_TipoCama_Campamento_Nombre
            ON dbo.TipoCama (CampamentoId, Nombre)
            WHERE IsActive = 1;
    END;

END
GO

IF COL_LENGTH(N'dbo.Camas', N'TipoCamaId') IS NULL
    ALTER TABLE dbo.Camas ADD TipoCamaId int NULL;
GO

IF COL_LENGTH(N'dbo.Camas', N'TipoCamaId') IS NOT NULL
   AND NOT EXISTS (SELECT 1 FROM sys.foreign_keys WHERE name = N'FK_Camas_TipoCama')
BEGIN
    ALTER TABLE dbo.Camas WITH NOCHECK
        ADD CONSTRAINT FK_Camas_TipoCama FOREIGN KEY (TipoCamaId) REFERENCES dbo.TipoCama (Id);
END
GO

IF COL_LENGTH(N'dbo.Camas', N'FechaColchon') IS NULL
    ALTER TABLE dbo.Camas ADD FechaColchon date NULL;
GO

IF COL_LENGTH(N'dbo.Camas', N'ColchonObservacion') IS NULL
    ALTER TABLE dbo.Camas ADD ColchonObservacion nvarchar(500) NULL;
GO

IF COL_LENGTH(N'dbo.Camas', N'FechaCambioRopa') IS NULL
    ALTER TABLE dbo.Camas ADD FechaCambioRopa date NULL;
GO

IF COL_LENGTH(N'dbo.Camas', N'RopaCamaObservacion') IS NULL
    ALTER TABLE dbo.Camas ADD RopaCamaObservacion nvarchar(500) NULL;
GO
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_tipo_cama_listar
    @CampamentoId int,
    @SoloActivos int = 1,
    @TipoCamaId int = 0
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-24
    --  description: Catálogo de tipos de cama por campamento.
    --======================================================
    SET NOCOUNT ON;

    SELECT
        t.Id,
        t.CampamentoId,
        t.Nombre,
        t.AnchoCm,
        t.LargoCm,
        t.IsActive,
        (SELECT COUNT(*) FROM dbo.Camas AS c WITH (NOLOCK)
         WHERE c.TipoCamaId = t.Id AND c.IsActive = 1) AS CamasVinculadas
    FROM dbo.TipoCama AS t WITH (NOLOCK)
    WHERE t.CampamentoId = @CampamentoId
      AND (@SoloActivos = 0 OR t.IsActive = 1)
      AND (@TipoCamaId = 0 OR t.Id = @TipoCamaId)
    ORDER BY t.Nombre;
END
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_tipo_cama_guardar
    @Id int,
    @CampamentoId int,
    @Nombre nvarchar(100),
    @AnchoCm smallint,
    @LargoCm smallint,
    @IsActive bit,
    @UsuarioId int,
    @IdResultado int OUTPUT,
    @Mensaje nvarchar(500) OUTPUT
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-20
    --  description: Alta y edición de tipo de cama.
    --======================================================
    SET NOCOUNT ON;
    SET @Mensaje = NULL;
    SET @IdResultado = 0;

    IF @CampamentoId <= 0
    BEGIN
        SET @Mensaje = N'Campamento inválido.';
        RETURN;
    END

    IF NULLIF(LTRIM(RTRIM(@Nombre)), N'') IS NULL
    BEGIN
        SET @Mensaje = N'Ingrese el nombre del tipo de cama.';
        RETURN;
    END

    IF @AnchoCm <= 0 OR @LargoCm <= 0
    BEGIN
        SET @Mensaje = N'Ancho y largo deben ser mayores que cero.';
        RETURN;
    END

    IF EXISTS (
        SELECT 1 FROM dbo.TipoCama WITH (NOLOCK)
        WHERE CampamentoId = @CampamentoId
          AND Nombre = @Nombre
          AND IsActive = 1
          AND Id <> @Id)
    BEGIN
        SET @Mensaje = N'Ya existe un tipo de cama activo con ese nombre.';
        RETURN;
    END

    IF @Id = 0
    BEGIN
        INSERT INTO dbo.TipoCama (CampamentoId, Nombre, AnchoCm, LargoCm, IsActive, UsuarioCreacionId)
        VALUES (@CampamentoId, @Nombre, @AnchoCm, @LargoCm, @IsActive, @UsuarioId);
        SET @IdResultado = SCOPE_IDENTITY();
    END
    ELSE
    BEGIN
        IF NOT EXISTS (SELECT 1 FROM dbo.TipoCama WHERE Id = @Id AND CampamentoId = @CampamentoId)
        BEGIN
            SET @Mensaje = N'El tipo de cama no pertenece al campamento.';
            RETURN;
        END

        UPDATE dbo.TipoCama
        SET Nombre = @Nombre,
            AnchoCm = @AnchoCm,
            LargoCm = @LargoCm,
            IsActive = @IsActive,
            FechaActualizacion = SYSUTCDATETIME(),
            UsuarioActualizacionId = @UsuarioId
        WHERE Id = @Id;
        SET @IdResultado = @Id;
    END
END
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_cama_listar_por_habitacion
    @HabitacionId int,
    @CampamentoId int,
    @SoloActivas int = 1
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-20
    --  description: Camas de una habitación con tipo e inventario (CU-HAB-02).
    --======================================================
    SET NOCOUNT ON;

    SELECT
        c.Id,
        c.HabitacionId,
        c.CodigoCama,
        c.Habilitada,
        c.Orden,
        c.IsActive,
        c.TipoCamaId,
        t.Nombre AS TipoCamaNombre,
        t.AnchoCm AS TipoCamaAnchoCm,
        t.LargoCm AS TipoCamaLargoCm,
        c.FechaColchon,
        c.ColchonObservacion,
        c.FechaCambioRopa,
        c.RopaCamaObservacion
    FROM dbo.Camas AS c WITH (NOLOCK)
    INNER JOIN dbo.Habitaciones AS h WITH (NOLOCK) ON h.Id = c.HabitacionId
    INNER JOIN dbo.Modulos AS m WITH (NOLOCK) ON m.Id = h.ModuloId
    INNER JOIN dbo.Pabellones AS p WITH (NOLOCK) ON p.Id = m.PabellonId
    LEFT JOIN dbo.TipoCama AS t WITH (NOLOCK) ON t.Id = c.TipoCamaId
    WHERE c.HabitacionId = @HabitacionId
      AND p.CampamentoId = @CampamentoId
      AND (@SoloActivas = 0 OR c.IsActive = 1)
    ORDER BY c.Orden, c.CodigoCama;
END
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_cama_guardar
    @Id int,
    @HabitacionId int,
    @CodigoCama nvarchar(50),
    @Habilitada bit,
    @Orden int,
    @IsActive bit,
    @TipoCamaId int = NULL,
    @FechaColchon date = NULL,
    @ColchonObservacion nvarchar(500) = NULL,
    @FechaCambioRopa date = NULL,
    @RopaCamaObservacion nvarchar(500) = NULL,
    @CampamentoId int,
    @UsuarioId int,
    @IdResultado int OUTPUT,
    @Mensaje nvarchar(500) OUTPUT
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-20
    --  description: Alta y edición de cama; actualiza conteos en Habitaciones.
    --======================================================
    SET NOCOUNT ON;
    SET @Mensaje = NULL;
    SET @IdResultado = 0;

    IF NOT EXISTS (
        SELECT 1 FROM dbo.Habitaciones AS h WITH (NOLOCK)
        INNER JOIN dbo.Modulos AS m WITH (NOLOCK) ON m.Id = h.ModuloId
        INNER JOIN dbo.Pabellones AS p WITH (NOLOCK) ON p.Id = m.PabellonId
        WHERE h.Id = @HabitacionId AND p.CampamentoId = @CampamentoId)
    BEGIN
        SET @Mensaje = N'La habitación no pertenece al campamento.';
        RETURN;
    END

    IF @TipoCamaId IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM dbo.TipoCama WITH (NOLOCK)
        WHERE Id = @TipoCamaId AND CampamentoId = @CampamentoId AND IsActive = 1)
    BEGIN
        SET @Mensaje = N'El tipo de cama no es válido para el campamento.';
        RETURN;
    END

    IF @Id > 0
    BEGIN
        DECLARE @HabitacionRegistrada int;
        SELECT @HabitacionRegistrada = c.HabitacionId
        FROM dbo.Camas AS c WITH (NOLOCK)
        WHERE c.Id = @Id;

        IF @HabitacionRegistrada IS NULL
        BEGIN
            SET @Mensaje = N'La cama no existe.';
            RETURN;
        END

        IF @HabitacionRegistrada <> @HabitacionId
        BEGIN
            SET @Mensaje = N'Una cama no puede asignarse a otra habitación.';
            RETURN;
        END
    END

    IF @Id = 0
    BEGIN
        INSERT INTO dbo.Camas (
            HabitacionId, CodigoCama, Habilitada, Orden, IsActive,
            TipoCamaId, FechaColchon, ColchonObservacion, FechaCambioRopa, RopaCamaObservacion,
            UsuarioCreacionId)
        VALUES (
            @HabitacionId, @CodigoCama, @Habilitada, @Orden, @IsActive,
            @TipoCamaId, @FechaColchon, @ColchonObservacion, @FechaCambioRopa, @RopaCamaObservacion,
            @UsuarioId);
        SET @IdResultado = SCOPE_IDENTITY();
    END
    ELSE
    BEGIN
        UPDATE c
        SET CodigoCama = @CodigoCama,
            Habilitada = @Habilitada,
            Orden = @Orden,
            IsActive = @IsActive,
            TipoCamaId = @TipoCamaId,
            FechaColchon = @FechaColchon,
            ColchonObservacion = @ColchonObservacion,
            FechaCambioRopa = @FechaCambioRopa,
            RopaCamaObservacion = @RopaCamaObservacion,
            FechaActualizacion = SYSUTCDATETIME(),
            UsuarioActualizacionId = @UsuarioId
        FROM dbo.Camas AS c WITH (NOLOCK)
        WHERE c.Id = @Id AND c.HabitacionId = @HabitacionId;

        IF @@ROWCOUNT = 0
        BEGIN
            SET @Mensaje = N'No se pudo actualizar la cama.';
            RETURN;
        END

        SET @IdResultado = @Id;
    END

    DECLARE @fisicas int, @operativas int;
    SELECT @fisicas = COUNT(*) FROM dbo.Camas WHERE HabitacionId = @HabitacionId AND IsActive = 1;
    SELECT @operativas = COUNT(*) FROM dbo.Camas WHERE HabitacionId = @HabitacionId AND IsActive = 1 AND Habilitada = 1;

    UPDATE dbo.Habitaciones WITH (NOLOCK)
    SET CantidadCamas = CASE WHEN @fisicas > 0 THEN @fisicas ELSE CantidadCamas END
    WHERE Id = @HabitacionId;
END
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_habitacion_catalogo
    @CampamentoId int,
    @MineraId int
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-24
    --  description: Catálogos escritorio habitaciones (incluye tipos de cama).
    --======================================================
    SET NOCOUNT ON;

    SELECT p.Id, p.Nombre AS Etiqueta, 0 AS PadreId
FROM dbo.Pabellones AS p WITH (NOLOCK)    
    WHERE p.IsActive = 1 AND p.CampamentoId = @CampamentoId
    ORDER BY p.Nombre;

    SELECT m.Id, m.Nombre AS Etiqueta, m.PabellonId AS PadreId
    FROM dbo.Modulos AS m WITH (NOLOCK)
    INNER JOIN dbo.Pabellones AS p WITH (NOLOCK) ON p.Id = m.PabellonId
    WHERE m.IsActive = 1 AND p.CampamentoId = @CampamentoId
    ORDER BY m.Nombre;

    SELECT l.Valor1 AS Id, l.Descripcion AS Etiqueta, 0 AS PadreId
    FROM dbo.Listas AS l WITH (NOLOCK)
    WHERE l.IdTabla = 11 AND l.Tipo = 'Detalle' AND l.Valor1 <> '0'
    ORDER BY l.Descripcion;

    SELECT l.Valor1 AS Id, l.Descripcion AS Etiqueta, 0 AS PadreId
    FROM dbo.Listas AS l WITH (NOLOCK)
    WHERE l.IdTabla = 8 AND l.Tipo = 'Detalle' AND l.Valor1 <> '0'
    ORDER BY l.Descripcion;

    SELECT t.Id, t.Nombre AS Etiqueta, 0 AS PadreId
    FROM dbo.TiposInstalacion AS t WITH (NOLOCK)
    WHERE t.IsActive = 1 AND (@MineraId = 0 OR t.EmpresaMandanteId = @MineraId)
    ORDER BY t.Nombre;

    SELECT s.Id, s.Nombre AS Etiqueta, 0 AS PadreId
    FROM dbo.StandardsHabitacion AS s WITH (NOLOCK)
    WHERE s.IsActive = 1
    ORDER BY s.Nombre;

    SELECT b.Id, b.CodigoNombre + N' (' + b.Ubicacion + N')' AS Etiqueta, 0 AS PadreId
    FROM dbo.Banos AS b WITH (NOLOCK)
    WHERE b.CampamentoId = @CampamentoId
      AND (b.IsActive = 1 OR b.Estado = N'ACTIVO')
      AND b.Estado <> N'INACTIVO'
    ORDER BY b.Ubicacion, b.CodigoNombre;

    IF OBJECT_ID(N'dbo.TipoCama', N'U') IS NOT NULL
        SELECT tc.Id,
               tc.Nombre + N' (' + CAST(tc.AnchoCm AS nvarchar(10)) + N'×' + CAST(tc.LargoCm AS nvarchar(10)) + N' cm)' AS Etiqueta,
               0 AS PadreId
        FROM dbo.TipoCama AS tc WITH (NOLOCK)
        WHERE tc.CampamentoId = @CampamentoId AND tc.IsActive = 1
        ORDER BY tc.Nombre;
END
GO
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_habitacion_id_por_nombre
    @CampamentoId int,
    @Nombre       nvarchar(100)
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-20
    --  description: Obtiene Id de habitación por nombre en el campamento (carga masiva).
    --======================================================
    SET NOCOUNT ON;

    SELECT TOP (1) h.Id
    FROM dbo.Habitaciones AS h WITH (NOLOCK)
    INNER JOIN dbo.Modulos AS m WITH (NOLOCK) ON m.Id = h.ModuloId
    INNER JOIN dbo.Pabellones AS p WITH (NOLOCK) ON p.Id = m.PabellonId
    WHERE p.CampamentoId = @CampamentoId
      AND LTRIM(RTRIM(h.Nombre)) = LTRIM(RTRIM(@Nombre));
END
GO
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_habitacion_listar
    @EmpresaMandanteId int,
    @CampamentoId int,
    @PabellonId int = 0,
    @ModuloId int = 0,
    @TipoInstalacionId int = 0,
    @Estado varchar(10) = NULL,
    @SoloActivas int = 1,
    @SoloReservables bit = NULL,
    @HabitacionId int = 0
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-20
    --  description: Listado de habitaciones con baño y flags de uso CU-HAB.
    --======================================================
    SET NOCOUNT ON;

    SELECT
        h.Id,
        h.Nombre,
        h.Sexo,
        h.Estado,
        ISNULL((SELECT COUNT(*) FROM dbo.Camas AS c WITH (NOLOCK) WHERE c.HabitacionId = h.Id AND c.IsActive = 1), h.CantidadCamas) AS CantidadCamas,
        ISNULL((SELECT COUNT(*) FROM dbo.Camas AS c WITH (NOLOCK) WHERE c.HabitacionId = h.Id AND c.IsActive = 1 AND c.Habilitada = 1),
               CASE WHEN h.IsActive = 1 THEN h.CantidadCamas ELSE 0 END) AS CamasHabilitadas,
        CAST(ISNULL(h.IsActive, 0) AS bit) AS IsActive,
        CAST(ISNULL(h.IsReservable, 0) AS bit) AS IsReservable,
        m.Id AS ModuloId,
        m.Nombre AS ModuloNombre,
        p.Id AS PabellonId,
        p.Nombre AS PabellonNombre,
        h.BanoId,
        b.CodigoNombre AS BanoNombre,
        CAST(ISNULL(h.PermiteUsoPorTurnos, CASE WHEN h.MinutosMin > 0 OR h.MinutosMax > 0 THEN 1 ELSE 0 END) AS bit) AS PermiteUsoPorTurnos,
        CAST(ISNULL(h.PermiteUsoExclusivo, CASE WHEN h.PersonasCantidadMax >= h.CantidadCamas AND h.CantidadCamas > 0 THEN 1 ELSE 0 END) AS bit) AS PermiteUsoExclusivo
    FROM dbo.Habitaciones AS h WITH (NOLOCK)
    INNER JOIN dbo.Modulos AS m WITH (NOLOCK) ON m.Id = h.ModuloId
    INNER JOIN dbo.Pabellones AS p WITH (NOLOCK) ON p.Id = m.PabellonId
    LEFT JOIN dbo.Banos AS b WITH (NOLOCK) ON b.Id = h.BanoId
    WHERE p.CampamentoId = @CampamentoId
      AND (@PabellonId = 0 OR p.Id = @PabellonId)
      AND (@ModuloId = 0 OR m.Id = @ModuloId)
      AND (@TipoInstalacionId = 0 OR h.TipoInstalacionId = @TipoInstalacionId)
      AND (@Estado IS NULL OR @Estado = '' OR h.Estado = @Estado)
      AND (@SoloActivas = 0 OR h.IsActive = 1)
      AND (@SoloReservables IS NULL OR h.IsReservable = @SoloReservables)
      AND (@HabitacionId = 0 OR h.Id = @HabitacionId)
    ORDER BY p.Nombre, m.Nombre, h.Nombre;
END
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_habitacion_obtener
    @Id int,
    @CampamentoId int
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-20
    --  description: Detalle de habitación para edición.
    --======================================================
    SET NOCOUNT ON;

    SELECT
        h.Id,
        h.Nombre,
        h.ModuloId,
        h.Sexo,
        h.Estado,
        ISNULL((SELECT COUNT(*) FROM dbo.Camas AS c WHERE c.HabitacionId = h.Id AND c.IsActive = 1), h.CantidadCamas) AS CantidadCamas,
        CAST(ISNULL(h.IsActive, 0) AS bit) AS IsActive,
        CAST(ISNULL(h.IsReservable, 0) AS bit) AS IsReservable,
        h.TipoInstalacionId,
        h.StandardHabitacionId,
        h.ObservacionBloqueo,
        h.M2,
        h.BanoId,
        ISNULL(h.PersonasCantidadMin, 0) AS PersonasCantidadMin,
        ISNULL(h.PersonasCantidadMax, 0) AS PersonasCantidadMax,
        ISNULL(h.MinutosMin, 0) AS MinutosMin,
        ISNULL(h.MinutosMax, 0) AS MinutosMax,
        ISNULL(h.TiempoHigienizacionMin, h.MinutosMin) AS TiempoHigienizacionMin,
        CAST(ISNULL(h.TieneServiciosAlimentacion, 0) AS bit) AS TieneServiciosAlimentacion,
        CAST(ISNULL(h.PermiteUsoPorTurnos, CASE WHEN h.MinutosMin > 0 OR h.MinutosMax > 0 THEN 1 ELSE 0 END) AS bit) AS PermiteUsoPorTurnos,
        CAST(ISNULL(h.PermiteUsoExclusivo, CASE WHEN h.PersonasCantidadMax >= h.CantidadCamas AND h.CantidadCamas > 0 THEN 1 ELSE 0 END) AS bit) AS PermiteUsoExclusivo
    FROM dbo.Habitaciones AS h WITH (NOLOCK)
    INNER JOIN dbo.Modulos AS m WITH (NOLOCK) ON m.Id = h.ModuloId
    INNER JOIN dbo.Pabellones AS p WITH (NOLOCK) ON p.Id = m.PabellonId
    WHERE h.Id = @Id
      AND p.CampamentoId = @CampamentoId;
END
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_habitacion_catalogo
    @CampamentoId int,
    @MineraId int
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-24
    --  description: Catálogos escritorio habitaciones (incluye tipos de cama).
    --======================================================
    SET NOCOUNT ON;

    SELECT p.Id, p.Nombre AS Etiqueta, 0 AS PadreId
    FROM dbo.Pabellones AS p WITH (NOLOCK)
    WHERE p.IsActive = 1 AND p.CampamentoId = @CampamentoId
    ORDER BY p.Nombre;

    SELECT m.Id, m.Nombre AS Etiqueta, m.PabellonId AS PadreId
    FROM dbo.Modulos AS m WITH (NOLOCK)
    INNER JOIN dbo.Pabellones AS p WITH (NOLOCK) ON p.Id = m.PabellonId
    WHERE m.IsActive = 1 AND p.CampamentoId = @CampamentoId
    ORDER BY m.Nombre;

    SELECT l.Valor1 AS Id, l.Descripcion AS Etiqueta, 0 AS PadreId
    FROM dbo.Listas AS l WITH (NOLOCK)
    WHERE l.IdTabla = 11 AND l.Tipo = 'Detalle' AND l.Valor1 <> '0'
    ORDER BY l.Descripcion;

    SELECT l.Valor1 AS Id, l.Descripcion AS Etiqueta, 0 AS PadreId
    FROM dbo.Listas AS l WITH (NOLOCK)
    WHERE l.IdTabla = 8 AND l.Tipo = 'Detalle' AND l.Valor1 <> '0'
    ORDER BY l.Descripcion;

    SELECT t.Id, t.Nombre AS Etiqueta, 0 AS PadreId
    FROM dbo.TiposInstalacion AS t WITH (NOLOCK)
    WHERE t.IsActive = 1 AND (@MineraId = 0 OR t.EmpresaMandanteId = @MineraId)
    ORDER BY t.Nombre;

    SELECT s.Id, s.Nombre AS Etiqueta, 0 AS PadreId
    FROM dbo.StandardsHabitacion AS s WITH (NOLOCK)
    WHERE s.IsActive = 1
    ORDER BY s.Nombre;

    SELECT b.Id, b.CodigoNombre + N' (' + b.Ubicacion + N')' AS Etiqueta, 0 AS PadreId
    FROM dbo.Banos AS b WITH (NOLOCK)
    WHERE b.CampamentoId = @CampamentoId
      AND (b.IsActive = 1 OR b.Estado = N'ACTIVO')
      AND b.Estado <> N'INACTIVO'
    ORDER BY b.Ubicacion, b.CodigoNombre;

    IF OBJECT_ID(N'dbo.TipoCama', N'U') IS NOT NULL
        SELECT tc.Id,
               tc.Nombre + N' (' + CAST(tc.AnchoCm AS nvarchar(10)) + N'×' + CAST(tc.LargoCm AS nvarchar(10)) + N' cm)' AS Etiqueta,
               0 AS PadreId
        FROM dbo.TipoCama AS tc WITH (NOLOCK)
        WHERE tc.CampamentoId = @CampamentoId AND tc.IsActive = 1
        ORDER BY tc.Nombre;
END
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_habitacion_guardar
    @Id int,
    @ModuloId int,
    @Nombre varchar(100),
    @IsActive int,
    @CantidadCamas int,
    @Sexo varchar(20),
    @UsuarioId int,
    @TipoInstalacionId int,
    @StandardHabitacionId int,
    @Estado varchar(10),
    @ObservacionBloqueo varchar(500) = NULL,
    @M2 decimal(10, 2) = NULL,
    @IsReservable bit = 1,
    @PersonasCantidadMin int = 0,
    @PersonasCantidadMax int = 0,
    @MinutosMin int = 0,
    @MinutosMax int = 0,
    @TieneServiciosAlimentacion int = 0,
    @BanoId int = NULL,
    @PermiteUsoExclusivo bit = 0,
    @PermiteUsoPorTurnos bit = 0,
    @TiempoHigienizacionMin int = 0,
    @CampamentoId int,
    @IdResultado int OUTPUT,
    @Mensaje nvarchar(500) OUTPUT
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-20
    --  description: Alta y edición de habitación; legado HAB_* o guardado nativo.
    --======================================================
    SET NOCOUNT ON;
    SET @Mensaje = NULL;
    SET @IdResultado = 0;

    IF @ModuloId > 0 AND NOT EXISTS (
        SELECT 1
        FROM dbo.Modulos AS m WITH (NOLOCK)
        INNER JOIN dbo.Pabellones AS p WITH (NOLOCK) ON p.Id = m.PabellonId
        WHERE m.Id = @ModuloId AND p.CampamentoId = @CampamentoId)
    BEGIN
        SET @Mensaje = N'El módulo no pertenece al campamento de la sesión.';
        RETURN;
    END

    IF @BanoId IS NOT NULL AND @BanoId > 0
    BEGIN
        IF NOT EXISTS (
            SELECT 1 FROM dbo.Banos WITH (NOLOCK)
            WHERE Id = @BanoId AND CampamentoId = @CampamentoId
              AND (IsActive = 1 OR Estado = N'ACTIVO'))
        BEGIN
            SET @Mensaje = N'El baño seleccionado no es válido para el campamento.';
            RETURN;
        END
        IF EXISTS (
            SELECT 1 FROM dbo.Banos AS b WITH (NOLOCK)
            WHERE b.Id = @BanoId
              AND NOT (
                    b.TipoSexo IN ('MIXTO', 'M', 'F')
                    OR (b.TipoSexo IN ('HOMBRE', 'M') AND @Sexo IN ('M', 'MIXTO', 'HOMBRE'))
                    OR (b.TipoSexo IN ('MUJER', 'F') AND @Sexo IN ('F', 'MIXTO', 'MUJER'))
                  ))
        BEGIN
            SET @Mensaje = N'RN-02: El sexo de la habitación no es compatible con el baño.';
            RETURN;
        END
    END

    IF @ModuloId > 0 AND @Id > 0 AND EXISTS (
        SELECT 1 FROM dbo.Habitaciones AS h WITH (NOLOCK)
        INNER JOIN dbo.Modulos AS m WITH (NOLOCK) ON m.Id = h.ModuloId
        INNER JOIN dbo.Pabellones AS p WITH (NOLOCK) ON p.Id = m.PabellonId
        WHERE h.Id = @Id AND p.CampamentoId <> @CampamentoId)
    BEGIN
        SET @Mensaje = N'La habitación no pertenece al campamento de la sesión.';
        RETURN;
    END

    IF @Id > 0 AND (@PersonasCantidadMax <= 0 OR @PersonasCantidadMin <= 0)
    BEGIN
        SELECT
            @PersonasCantidadMin = CASE
                WHEN @PersonasCantidadMin > 0 THEN @PersonasCantidadMin
                ELSE ISNULL(NULLIF(h.PersonasCantidadMin, 0), 1) END,
            @PersonasCantidadMax = CASE
                WHEN @PersonasCantidadMax > 0 THEN @PersonasCantidadMax
                ELSE ISNULL(NULLIF(h.PersonasCantidadMax, 0), @CantidadCamas) END
        FROM dbo.Habitaciones AS h WITH (NOLOCK)
        WHERE h.Id = @Id;
    END

    IF @PersonasCantidadMin <= 0 SET @PersonasCantidadMin = 1;
    IF @PersonasCantidadMax <= 0 SET @PersonasCantidadMax = @CantidadCamas;

    IF @CantidadCamas < 1
    BEGIN
        SET @Mensaje = N'La habitación debe tener al menos 1 cama.';
        RETURN;
    END

    IF @Id > 0
       AND @IsReservable = 0
       AND EXISTS (
           SELECT 1 FROM dbo.Habitaciones WITH (NOLOCK)
           WHERE Id = @Id AND IsActive = 1 AND IsReservable = 1)
       AND EXISTS (
           SELECT 1 FROM dbo.ReservasInstalacion WITH (NOLOCK)
           WHERE ubicacionId = @Id
             AND fecHorInicio >= DATEADD(hour, DATEDIFF(hour, 0, SYSDATETIME()), 0))
    BEGIN
        SET @Mensaje = N'Ubicacion se encuentra con reservas activas';
        RETURN;
    END

    DECLARE @UsarNativo bit = 1;
    DECLARE @GuardadoLegado bit = 0;
    DECLARE @ret int;
    DECLARE @ErrLegado nvarchar(500);

    IF OBJECT_ID(N'dbo.HAB_GuardaHabitacion', N'P') IS NULL
        SET @UsarNativo = 1;

    IF @UsarNativo = 0 AND EXISTS (
        SELECT 1
        FROM sys.synonyms AS s
        WHERE s.name = N'HabitacionFiles'
          AND SCHEMA_NAME(s.schema_id) = N'files'
          AND OBJECT_ID(s.base_object_name) IS NULL)
        SET @UsarNativo = 1;

    IF @UsarNativo = 0
    BEGIN
        BEGIN TRY
            EXEC dbo.HAB_ValidaHabitacion
                @id = @Id,
                @nombre = @Nombre,
                @isActive = @IsActive,
                @cantidadCamas = @CantidadCamas,
                @sexo = @Sexo,
                @usuario = @UsuarioId,
                @tipoInstalacion = @TipoInstalacionId,
                @standarHabitacion = @StandardHabitacionId,
                @estado = @Estado,
                @observacionBloqueo = @ObservacionBloqueo,
                @m2 = @M2,
                @isReservable = @IsReservable,
                @PersonasCantidadMin = @PersonasCantidadMin,
                @PersonasCantidadMax = @PersonasCantidadMax,
                @MinutosMin = @MinutosMin,
                @MinutosMax = @MinutosMax,
                @TieneServiciosAlimentacion = @TieneServiciosAlimentacion,
                @FechaReservaDesde = NULL,
                @FechaReservaHasta = NULL,
                @ReservaDiasAnticipacion = 0,
                @ReservaDiasCancelacion = 0,
                @ReservaTotalEnMes = 0,
                @FileId = 0,
                @FileName = NULL,
                @ContentType = NULL,
                @XMLSemana = NULL,
                @PlantillaUbicacionId = @ModuloId,
                @IsExistReservaConfirm = 0,
                @ImageId = 0,
                @ImageName = NULL,
                @ImageContentType = NULL;

            EXEC dbo.HAB_GuardaHabitacion
                @id = @Id,
                @nombre = @Nombre,
                @isActive = @IsActive,
                @cantidadCamas = @CantidadCamas,
                @sexo = @Sexo,
                @usuario = @UsuarioId,
                @tipoInstalacion = @TipoInstalacionId,
                @standarHabitacion = @StandardHabitacionId,
                @estado = @Estado,
                @observacionBloqueo = @ObservacionBloqueo,
                @m2 = @M2,
                @isReservable = @IsReservable,
                @PersonasCantidadMin = @PersonasCantidadMin,
                @PersonasCantidadMax = @PersonasCantidadMax,
                @MinutosMin = @MinutosMin,
                @MinutosMax = @MinutosMax,
                @TieneServiciosAlimentacion = @TieneServiciosAlimentacion,
                @FechaReservaDesde = NULL,
                @FechaReservaHasta = NULL,
                @ReservaDiasAnticipacion = 0,
                @ReservaDiasCancelacion = 0,
                @ReservaTotalEnMes = 0,
                @FileId = 0,
                @FileName = NULL,
                @ContentType = NULL,
                @Archivo = NULL,
                @ImageId = 0,
                @ImageName = NULL,
                @ImageContentType = NULL,
                @Image = NULL,
                @XMLSemana = NULL,
                @PlantillaUbicacionId = @ModuloId,
                @IsExistReservaConfirm = 0,
                @ret = @ret OUTPUT;

            IF ISNULL(@ret, 0) > 0
            BEGIN
                SET @IdResultado = @ret;
                SET @GuardadoLegado = 1;
            END
        END TRY
        BEGIN CATCH
            SET @ErrLegado = LEFT(ERROR_MESSAGE(), 500);
        END CATCH

        WHILE @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;
    END

    IF @GuardadoLegado = 0
    BEGIN
        SET @UsarNativo = 1;

        DECLARE @EstadoTabla int = 8;
        DECLARE @SexoTabla int = 11;
        DECLARE @SexoLista varchar(1);

        IF NOT EXISTS (
            SELECT 1 FROM dbo.Listas WITH (NOLOCK)
            WHERE IdTabla = @EstadoTabla AND Tipo = N'Detalle' AND Valor1 = @Estado)
        BEGIN
            SET @Mensaje = N'El estado no existe en dbo.Listas (IdTabla 8).';
            RETURN;
        END

        DECLARE @SexoNorm varchar(10) = UPPER(LTRIM(RTRIM(ISNULL(@Sexo, N''))));
        IF @SexoNorm IN (N'HOMBRE', N'MASCULINO')
            SET @SexoNorm = N'M';
        IF @SexoNorm IN (N'MUJER', N'FEMENINO')
            SET @SexoNorm = N'F';

        IF LEN(@SexoNorm) = 1 AND @SexoNorm IN (N'M', N'F', N'O')
            SET @SexoLista = @SexoNorm;
        ELSE IF @SexoNorm = N'MIXTO'
        BEGIN
            SELECT TOP 1 @SexoLista = CAST(l.Valor1 AS varchar(1))
            FROM dbo.Listas AS l WITH (NOLOCK)
            WHERE l.IdTabla = @SexoTabla AND l.Tipo = N'Detalle' AND l.Valor1 IN (N'O', N'M', N'F', N'MIXTO')
            ORDER BY CASE l.Valor1 WHEN N'O' THEN 0 WHEN N'MIXTO' THEN 1 ELSE 2 END;
        END
        ELSE
            SET @SexoLista = LEFT(@SexoNorm, 1);

        IF @SexoLista IS NULL OR NOT EXISTS (
            SELECT 1 FROM dbo.Listas WITH (NOLOCK)
            WHERE IdTabla = @SexoTabla AND Tipo = N'Detalle' AND Valor1 = @SexoLista)
        BEGIN
            SET @Mensaje = N'El sexo no existe en dbo.Listas (IdTabla 11).';
            RETURN;
        END

        SET @MinutosMin = CASE
            WHEN @PermiteUsoPorTurnos = 1 AND @TiempoHigienizacionMin > 0 THEN @TiempoHigienizacionMin
            ELSE @MinutosMin END;
        SET @PersonasCantidadMax = CASE
            WHEN @PermiteUsoExclusivo = 1 THEN @CantidadCamas
            ELSE @PersonasCantidadMax END;

        BEGIN TRY
            BEGIN TRANSACTION;

            IF @Id > 0
            BEGIN
                UPDATE dbo.Habitaciones
                SET ModuloId = CASE WHEN @ModuloId > 0 THEN @ModuloId ELSE ModuloId END,
                    Nombre = @Nombre,
                    IsActive = @IsActive,
                    CantidadCamas = @CantidadCamas,
                    SexoTabla = @SexoTabla,
                    Sexo = @SexoLista,
                    TipoInstalacionId = @TipoInstalacionId,
                    StandardHabitacionId = NULLIF(@StandardHabitacionId, 0),
                    Estado = @Estado,
                    ObservacionBloqueo = @ObservacionBloqueo,
                    M2 = @M2,
                    IsReservable = @IsReservable,
                    PersonasCantidadMin = @PersonasCantidadMin,
                    PersonasCantidadMax = @PersonasCantidadMax,
                    MinutosMin = @MinutosMin,
                    MinutosMax = @MinutosMax,
                    TieneServiciosAlimentacion = @TieneServiciosAlimentacion,
                    BanoId = @BanoId,
                    PermiteUsoExclusivo = @PermiteUsoExclusivo,
                    PermiteUsoPorTurnos = @PermiteUsoPorTurnos,
                    TiempoHigienizacionMin = NULLIF(@TiempoHigienizacionMin, 0),
                    FechaActualizacion = SYSUTCDATETIME(),
                    UsuarioActualizacionId = @UsuarioId
                WHERE Id = @Id;

                IF @@ROWCOUNT = 0
                BEGIN
                    ROLLBACK TRANSACTION;
                    SET @Mensaje = N'La habitación no existe.';
                    RETURN;
                END

                SET @IdResultado = @Id;
            END
            ELSE
            BEGIN
                IF @ModuloId <= 0
                BEGIN
                    ROLLBACK TRANSACTION;
                    SET @Mensaje = N'Seleccione un módulo.';
                    RETURN;
                END

                INSERT INTO dbo.Habitaciones (
                    ModuloId, Nombre, IsActive, CantidadCamas, SexoTabla, Sexo,
                    TipoInstalacionId, StandardHabitacionId, EstadoTabla, Estado,
                    ObservacionBloqueo, M2, IsReservable,
                    PersonasCantidadMin, PersonasCantidadMax,
                    MinutosMin, MinutosMax, TieneServiciosAlimentacion,
                    BanoId, PermiteUsoExclusivo, PermiteUsoPorTurnos, TiempoHigienizacionMin,
                    FechaCreacion, UsuarioCreacionId)
                VALUES (
                    @ModuloId, @Nombre, @IsActive, @CantidadCamas, @SexoTabla, @SexoLista,
                    @TipoInstalacionId, NULLIF(@StandardHabitacionId, 0), @EstadoTabla, @Estado,
                    @ObservacionBloqueo, @M2, @IsReservable,
                    @PersonasCantidadMin, @PersonasCantidadMax,
                    @MinutosMin, @MinutosMax, @TieneServiciosAlimentacion,
                    @BanoId, @PermiteUsoExclusivo, @PermiteUsoPorTurnos, NULLIF(@TiempoHigienizacionMin, 0),
                    SYSUTCDATETIME(), @UsuarioId);

                SET @IdResultado = SCOPE_IDENTITY();
            END

            COMMIT TRANSACTION;
        END TRY
        BEGIN CATCH
            WHILE @@TRANCOUNT > 0
                ROLLBACK TRANSACTION;

            SET @Mensaje = LEFT(
                COALESCE(@ErrLegado + N' ', N'') + ERROR_MESSAGE(),
                500);
            RETURN;
        END CATCH
    END
    ELSE
    BEGIN
        UPDATE dbo.Habitaciones
        SET ModuloId = CASE WHEN @ModuloId > 0 THEN @ModuloId ELSE ModuloId END,
            BanoId = @BanoId,
            PermiteUsoExclusivo = @PermiteUsoExclusivo,
            PermiteUsoPorTurnos = @PermiteUsoPorTurnos,
            TiempoHigienizacionMin = NULLIF(@TiempoHigienizacionMin, 0),
            MinutosMin = CASE WHEN @PermiteUsoPorTurnos = 1 AND @TiempoHigienizacionMin > 0 THEN @TiempoHigienizacionMin ELSE MinutosMin END,
            PersonasCantidadMax = CASE WHEN @PermiteUsoExclusivo = 1 THEN @CantidadCamas ELSE PersonasCantidadMax END
        WHERE Id = @IdResultado;
    END

    IF @IdResultado <= 0
    BEGIN
        SET @Mensaje = COALESCE(@ErrLegado, N'No se pudo guardar la habitación.');
        RETURN;
    END

    BEGIN TRY
        EXEC dbo.he_sp_habitacion_sincronizar_camas
            @HabitacionId = @IdResultado,
            @CantidadObjetivo = @CantidadCamas,
            @CampamentoId = @CampamentoId,
            @UsuarioId = @UsuarioId;
    END TRY
    BEGIN CATCH
        SET @Mensaje = LEFT(ERROR_MESSAGE(), 500);
        RETURN;
    END CATCH
END
GO
GO

UPDATE dbo.Banos
SET IsActive = 1
WHERE Estado = N'ACTIVO'
  AND IsActive = 0;
GO
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_solicitud_buscar
    @EmpresaMandanteId int,
    @CampamentoId int,
    @Desde date = NULL,
    @Hasta date = NULL,
    @GrupoId int,
    @SolicitanteId int,
    @Estado varchar(1),
    @Numero int,
    @MaxFilas int = 5000
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-20
    --  description: Listado de solicitudes con rango 30 días y TOP @MaxFilas por defecto.
    --======================================================
    SET NOCOUNT ON;

    IF @Desde IS NULL AND @Hasta IS NULL
    BEGIN
        SET @Hasta = CAST(GETDATE() AS date);
        SET @Desde = DATEADD(day, -30, @Hasta);
    END
    ELSE IF @Desde IS NULL
        SET @Desde = DATEADD(day, -30, @Hasta);
    ELSE IF @Hasta IS NULL
        SET @Hasta = CAST(GETDATE() AS date);

    SELECT TOP (@MaxFilas) s.Id AS Numero, s.FechaSolicitud AS Fecha,
           a.Nombre + ' - ' + e.Nombre AS Empresa,
           u.Nombre + ' ' + u.Apellidos AS Solicitante,
           l.Descripcion AS Estado,
           s.Id AS SolicitudId,
           s.Estado AS EstadoCodigo,
           s.EstadoTabla,
           s.CampamentoId,
           s.EmpresaMandanteId,
           s.AreaEmpresaSolicitanteId,
           s.UsuarioSolicitanteId,
           a.EmpresaId AS EmpresaContratistaId,
           s.FechaCheckIn,
           s.FechaCheckOut,
           s.TurnoId,
           s.ConSistemaTurno,
           (SELECT TOP (1) r.Id 
           FROM dbo.Reservas AS r WITH (NOLOCK)
           WHERE r.SolicitudAlojamientoId = s.Id 
           ORDER BY r.Id) 
           AS PrimeraReservaGeneradaId
    FROM dbo.SolicitudesAlojamiento AS s WITH (NOLOCK)
    INNER JOIN dbo.AreasEmpresa AS a WITH (NOLOCK) ON a.Id = s.AreaEmpresaSolicitanteId
    INNER JOIN dbo.Empresas AS e WITH (NOLOCK) ON e.Id = a.EmpresaId
    LEFT JOIN dbo.Usuarios AS u WITH (NOLOCK) ON u.Id = s.UsuarioSolicitanteId
    LEFT JOIN dbo.Listas AS l WITH (NOLOCK) ON l.IdTabla = s.EstadoTabla AND l.Valor1 = s.Estado AND l.Tipo = 'Detalle'
    WHERE s.EmpresaMandanteId = @EmpresaMandanteId
      AND s.CampamentoId = @CampamentoId
      AND s.FechaSolicitud >= @Desde AND s.FechaSolicitud < DATEADD(day, 1, @Hasta)
      AND (@GrupoId = 0 OR s.AreaEmpresaSolicitanteId = @GrupoId)
      AND (@SolicitanteId = 0 OR s.UsuarioSolicitanteId = @SolicitanteId)
      AND (@Estado = '0' OR s.Estado = @Estado)
      AND (@Numero = 0 OR s.Id = @Numero)
    ORDER BY s.FechaSolicitud, s.Id;
END
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_solicitud_obtener_primera_reserva
    @Id int,
    @EmpresaMandanteId int,
    @CampamentoId int
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-20
    --  description: Id de la primera reserva generada para una solicitud.
    --======================================================
    SET NOCOUNT ON;
    SELECT TOP (1) r.Id
    FROM dbo.Reservas r WITH (NOLOCK)
    INNER JOIN dbo.SolicitudesAlojamiento s WITH (NOLOCK) ON s.Id = r.SolicitudAlojamientoId
    WHERE s.Id = @Id AND s.EmpresaMandanteId = @EmpresaMandanteId AND s.CampamentoId = @CampamentoId
    ORDER BY r.Id;
END
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_solicitud_listar_catalogo
    @EmpresaMandanteId int
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-20
    --  description: Catálogos para filtros y formulario de solicitud.
    --======================================================
    SET NOCOUNT ON;
    SELECT a.Id, e.Nombre + ' - ' + a.Nombre AS Nombre, a.TurnoId, e.UnidadNegocioId, e.Contrato
    FROM dbo.EmpresasMandanteAreasEmpresaContratista AS rel
    INNER JOIN dbo.AreasEmpresa AS a WITH (NOLOCK) ON a.Id = rel.AreaEmpresaContratistaId
    INNER JOIN dbo.Empresas AS e WITH (NOLOCK) ON e.Id = a.EmpresaId
    WHERE rel.EmpresaMandanteId = @EmpresaMandanteId
    ORDER BY Nombre;

    SELECT Valor1 AS Id, Descripcion AS Nombre
    FROM dbo.Listas WITH (NOLOCK) WHERE IdTabla = 1 AND Tipo = 'Detalle'
    ORDER BY Orden, Descripcion;

    SELECT Id, Nombre, DiasTrabajados, DiasLibres, TipoTurno
    FROM dbo.Turnos WITH (NOLOCK)
    WHERE EmpresaMandanteId = @EmpresaMandanteId
    ORDER BY Nombre;
END
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_solicitud_contacto_correo
    @EmpresaMandanteId int,
    @CampamentoId int
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-23
    --  description: Obtiene los correos de contacto de la empresa y el campamento.
    --======================================================
    SET NOCOUNT ON;
    SELECT NULLIF(LTRIM(RTRIM(e.Email)), '') AS EmailEmpresa
    FROM dbo.Empresas AS e WITH (NOLOCK)
    WHERE e.Id = @EmpresaMandanteId;
    SELECT NULLIF(LTRIM(RTRIM(c.Email)), '') AS EmailCampamento
    FROM dbo.Campamentos AS c WITH (NOLOCK)
    WHERE c.Id = @CampamentoId;
END
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_solicitud_listar_organizacion
    @EmpresaMandanteId int,
    @UnidadId int,
    @DivisionId int
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-20
    --  description: Áreas y solicitantes para el campamento.
    --======================================================
    SET NOCOUNT ON;
    DECLARE @MineraId int;
    SELECT @MineraId = MineraId 
    FROM dbo.Empresas WITH (NOLOCK)
    WHERE Id = @EmpresaMandanteId;
    
    IF @MineraId IS NULL
        THROW 51037, 'La empresa mandante no tiene una minera configurada.', 1;
    
    IF @UnidadId <> 0 AND NOT EXISTS (
        SELECT 1 FROM dbo.UnidadesNegocio WITH (NOLOCK) WHERE Id = @UnidadId AND MineraId = @MineraId)
        THROW 51038, 'La unidad de negocio no corresponde a la empresa de la sesión.', 1;
    
    IF @DivisionId <> 0 AND NOT EXISTS (
        SELECT 1 FROM dbo.Divisiones WITH (NOLOCK) WHERE Id = @DivisionId AND UnidadNegocioId = @UnidadId)
        THROW 51039, 'La división no corresponde a la unidad de negocio seleccionada.', 1;

    EXEC dbo.UNG_ObtieneUnidadesNegocio @Minera = @MineraId, @IsActive = NULL, @Nombre = NULL;
    EXEC dbo.DIV_ObtieneDivisiones @UnidadNegocio = @UnidadId;
    EXEC dbo.DEP_ObtieneDepartamentos @Division = @DivisionId;
END
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_solicitud_guardar
    @Id int,
    @EmpresaMandanteId int,
    @CampamentoId int,
    @UsuarioId int,
    @FechaSolicitud datetime,
    @FechaCheckIn datetime = NULL,
    @FechaCheckOut datetime = NULL,
    @GrupoId int,
    @SolicitanteId int = NULL,
    @ConSistemaTurno int,
    @TurnoId int = NULL,
    @TurnoRotacionId int = NULL,
    @Observacion varchar(200) = NULL,
    @Adc varchar(100) = NULL,
    @Email varchar(100) = NULL,
    @Telefono varchar(20) = NULL,
    @UnidadNegocioId int = NULL,
    @DivisionId int = NULL,
    @DepartamentoId int = NULL,
    @NumeroContrato varchar(100) = NULL,
    @ReservaVisita int,
    @Ret int OUTPUT
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-23
    --  description: Guarda o actualiza una solicitud de alojamiento.
    --======================================================
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY
        BEGIN TRANSACTION;
        IF @Id <> 0 AND NOT EXISTS (
            SELECT 1 FROM dbo.SolicitudesAlojamiento WITH (UPDLOCK, HOLDLOCK)
            WHERE Id = @Id AND EmpresaMandanteId = @EmpresaMandanteId AND CampamentoId = @CampamentoId)
            THROW 51030, 'La solicitud no existe en el campamento de la sesión.', 1;

        IF @Id = 0 AND NOT EXISTS (
            SELECT 1 FROM dbo.EmpresasMandanteAreasEmpresaContratista
            WHERE EmpresaMandanteId = @EmpresaMandanteId AND AreaEmpresaContratistaId = @GrupoId)
            THROW 51031, 'El grupo no corresponde a la empresa de la sesión.', 1;

        IF @Id = 0 AND NOT EXISTS (
            SELECT 1 FROM dbo.AreasEmpresa WHERE Id = @GrupoId AND TurnoId IS NOT NULL)
            THROW 51033, 'El grupo seleccionado no tiene un turno por defecto configurado.', 1;

        IF @Id = 0
        BEGIN
            IF NOT EXISTS (SELECT 1 FROM dbo.Turnos WHERE Id = @TurnoId AND EmpresaMandanteId = @EmpresaMandanteId)
                THROW 51040, 'El turno principal no corresponde a la empresa de la sesión.', 1;
            IF @TurnoRotacionId IS NOT NULL AND NOT EXISTS (
                SELECT 1 FROM dbo.Turnos WHERE Id = @TurnoRotacionId AND EmpresaMandanteId = @EmpresaMandanteId)
                THROW 51040, 'El turno de rotación no corresponde a la empresa de la sesión.', 1;

            DECLARE @UnidadGrupo int;
            SELECT @UnidadGrupo = e.UnidadNegocioId
            FROM dbo.AreasEmpresa AS a WITH (NOLOCK)
            INNER JOIN dbo.Empresas AS e WITH (NOLOCK) ON e.Id = a.EmpresaId
            WHERE a.Id = @GrupoId;

            IF @UnidadGrupo > 0 AND ISNULL(@UnidadNegocioId, 0) <> @UnidadGrupo
                THROW 51034, 'La unidad de negocio debe corresponder al grupo seleccionado.', 1;
            IF @UnidadGrupo > 0 AND ISNULL(@DivisionId, 0) = 0
               AND EXISTS (SELECT 1 FROM dbo.Divisiones WHERE UnidadNegocioId = @UnidadGrupo)
                THROW 51035, 'Seleccione una división para la unidad de negocio del grupo.', 1;
            IF @UnidadGrupo > 0 AND ISNULL(@DivisionId, 0) > 0 AND ISNULL(@DepartamentoId, 0) = 0
               AND EXISTS (SELECT 1 FROM dbo.Departamentos WHERE DivisionId = @DivisionId)
                THROW 51036, 'Seleccione un departamento para la división.', 1;
        END

        IF @UnidadNegocioId IS NOT NULL AND NOT EXISTS (
            SELECT 1 
            FROM dbo.UnidadesNegocio u WITH (NOLOCK) 
            INNER JOIN dbo.Empresas e WITH (NOLOCK) 
                ON e.MineraId = u.MineraId
            WHERE u.Id = @UnidadNegocioId AND e.Id = @EmpresaMandanteId)
            
            THROW 51038, 'La unidad de negocio no corresponde a la empresa de la sesión.', 1;
        
        IF @DivisionId IS NOT NULL AND NOT EXISTS (
            SELECT 1 FROM dbo.Divisiones WITH (NOLOCK) WHERE Id = @DivisionId AND UnidadNegocioId = @UnidadNegocioId)
            THROW 51039, 'La división no corresponde a la unidad de negocio seleccionada.', 1;
        IF @DepartamentoId IS NOT NULL AND NOT EXISTS (
            SELECT 1 FROM dbo.Departamentos WITH (NOLOCK) WHERE Id = @DepartamentoId AND DivisionId = @DivisionId)
            THROW 51041, 'El departamento no corresponde a la división seleccionada.', 1;

        EXEC dbo.SOL_GuardaSolicitudAlojamiento
            @id = @Id, @fecha = @FechaSolicitud, @fechaCheckIn = @FechaCheckIn,
            @fechaCheckOut = @FechaCheckOut, @observacion = @Observacion,
            @grupo = @GrupoId, @usuarioSolicitante = @SolicitanteId,
            @empresaMandante = @EmpresaMandanteId, @campamento = @CampamentoId,
            @estado = '', @turno = @TurnoId, @turnoRotacion = @TurnoRotacionId,
            @conSistemaTurno = @ConSistemaTurno, @usuario = @UsuarioId, @adc = @Adc,
            @emailContactoCampamento = @Email, @numeroContactoCampamento = @Telefono,
            @unidadNegocio = @UnidadNegocioId, @division = @DivisionId,
            @departamento = @DepartamentoId, @numeroContrato = @NumeroContrato,
            @reservaVisita = @ReservaVisita, @ret = @Ret OUTPUT;

        IF @Ret <= 0
            THROW 51032, 'No se pudo guardar la solicitud.', 1;

        DECLARE @SolicitudId int = CASE WHEN @Id = 0 THEN @Ret ELSE @Id END;
        EXEC dbo.he_sp_solicitud_asegurar_periodo
            @SolicitudId = @SolicitudId,
            @EmpresaMandanteId = @EmpresaMandanteId,
            @CampamentoId = @CampamentoId,
            @UsuarioId = @UsuarioId;

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_solicitud_anular
    @Id int,
    @EmpresaMandanteId int,
    @CampamentoId int,
    @UsuarioId int
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-20
    --  description: Anula solicitud en estado permitido.
    --======================================================
    SET NOCOUNT ON;
    UPDATE dbo.SolicitudesAlojamiento
    SET Estado = 'A', UsuarioActualizacionId = @UsuarioId, FechaActualizacion = GETDATE()
    WHERE Id = @Id AND EmpresaMandanteId = @EmpresaMandanteId AND CampamentoId = @CampamentoId;

    IF @@ROWCOUNT = 0
        THROW 51030, 'La solicitud no existe en el campamento de la sesión.', 1;
END
GO
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_solicitud_listar_pasajeros
    @SolicitudId int,
    @EmpresaMandanteId int,
    @CampamentoId int
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-20
    --  description: Pasajeros vinculados a la solicitud.
    --======================================================
    SET NOCOUNT ON;

    IF NOT EXISTS (
        SELECT 1 FROM dbo.SolicitudesAlojamiento WITH (NOLOCK)
        WHERE Id = @SolicitudId AND EmpresaMandanteId = @EmpresaMandanteId AND CampamentoId = @CampamentoId)
        THROW 51030, 'La solicitud no existe en el campamento de la sesión.', 1;

    EXEC dbo.SOL_ObtienePasajerosSolicitudAlojamiento @solicitud = @SolicitudId;
END
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_solicitud_reservas_por_pasajero
    @SolicitudId int
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-23
    --  description: Obtiene las reservas asociadas a un pasajero en una solicitud.
    --======================================================
    SET NOCOUNT ON;
    SELECT p.Id AS PasajeroSolicitudId, MIN(r.Id) AS NumeroReserva
    FROM dbo.PasajerosSolicitudAlojamiento AS p WITH (NOLOCK)
    LEFT JOIN dbo.Reservas AS r WITH (NOLOCK)
        ON r.SolicitudAlojamientoId = p.SolicitudAlojamientoId AND r.PasajeroId = p.UsuarioPasajeroId
    WHERE p.SolicitudAlojamientoId = @SolicitudId
    GROUP BY p.Id;
END
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_solicitud_agregar_cupos
    @SolicitudId int,
    @EmpresaMandanteId int,
    @CampamentoId int,
    @UsuarioId int,
    @Cantidad int
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-20
    --  description: Aumenta cupos de pasajeros en la solicitud.
    --======================================================
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF @Cantidad NOT BETWEEN 1 AND 999
        THROW 51042, 'La cantidad de cupos debe estar entre 1 y 999.', 1;

    BEGIN TRY
        BEGIN TRANSACTION;
        DECLARE @Estado nvarchar(450), @Desde datetime, @Hasta datetime, @Ret int;
        SELECT @Estado = Estado, @Desde = FechaCheckIn, @Hasta = FechaCheckOut
        FROM dbo.SolicitudesAlojamiento WITH (UPDLOCK, HOLDLOCK)
        WHERE Id = @SolicitudId AND EmpresaMandanteId = @EmpresaMandanteId AND CampamentoId = @CampamentoId;

        IF @Estado IS NULL
            THROW 51030, 'La solicitud no existe en el campamento de la sesión.', 1;
        IF @Estado IN ('R', 'A')
            THROW 51043, 'No se pueden modificar los pasajeros de una solicitud reservada o anulada.', 1;

        EXEC dbo.SOL_GuardaPasajeroSolicitudAlojamiento
            @id = 0, @solicitudId = @SolicitudId, @pasajero = 0,
            @fechaCheckin = @Desde, @fechaCheckout = @Hasta, @usuario = @UsuarioId,
            @porCantidad = 1, @cantidad = @Cantidad, @ret = @Ret OUTPUT;
        IF ISNULL(@Ret, 0) <= 0
            THROW 51044, 'No se pudieron agregar los cupos.', 1;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_solicitud_eliminar_pasajero
    @SolicitudId int,
    @PasajeroId int,
    @EmpresaMandanteId int,
    @CampamentoId int
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-20
    --  description: Quita pasajero de la solicitud.
    --======================================================
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        DECLARE @Estado nvarchar(450);
        SELECT @Estado = Estado
        FROM dbo.SolicitudesAlojamiento WITH (UPDLOCK, HOLDLOCK)
        WHERE Id = @SolicitudId AND EmpresaMandanteId = @EmpresaMandanteId AND CampamentoId = @CampamentoId;
        IF @Estado IS NULL
            THROW 51030, 'La solicitud no existe en el campamento de la sesión.', 1;
        IF @Estado IN ('R', 'A')
            THROW 51043, 'No se pueden modificar los pasajeros de una solicitud reservada o anulada.', 1;

        DELETE FROM dbo.PasajerosSolicitudAlojamiento
        WHERE Id = @PasajeroId AND SolicitudAlojamientoId = @SolicitudId;
        IF @@ROWCOUNT <> 1
            THROW 51045, 'El pasajero no pertenece a la solicitud.', 1;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END
GO
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_solicitud_guardar_pasajero
    @SolicitudId int,
    @PasajeroId int,
    @UsuarioPasajeroId int,
    @EmpresaMandanteId int,
    @CampamentoId int,
    @UsuarioId int,
    @FechaCheckIn datetime,
    @FechaCheckOut datetime = NULL,
    @Ret int OUTPUT
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-20
    --  description: Alta o edición de pasajero en detalle.
    --======================================================
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY
        BEGIN TRANSACTION;
        DECLARE @Estado nvarchar(450), @GrupoId int;
        SELECT @Estado = Estado, @GrupoId = AreaEmpresaSolicitanteId
        FROM dbo.SolicitudesAlojamiento WITH (UPDLOCK, HOLDLOCK)
        WHERE Id = @SolicitudId AND EmpresaMandanteId = @EmpresaMandanteId AND CampamentoId = @CampamentoId;

        IF @Estado IS NULL
            THROW 51030, 'La solicitud no existe en el campamento de la sesión.', 1;
        IF @Estado IN ('R', 'A')
            THROW 51043, 'No se pueden modificar los pasajeros de una solicitud reservada o anulada.', 1;
        IF @PasajeroId <> 0 AND NOT EXISTS (
            SELECT 1 FROM dbo.PasajerosSolicitudAlojamiento WITH (UPDLOCK, HOLDLOCK)
            WHERE Id = @PasajeroId AND SolicitudAlojamientoId = @SolicitudId)
            THROW 51045, 'El pasajero no pertenece a la solicitud.', 1;
        IF NOT EXISTS (
            SELECT 1 FROM dbo.Usuarios u
            WHERE u.Id = @UsuarioPasajeroId AND u.EmpresaMandanteId = @EmpresaMandanteId
              AND u.AreaEmpresaContratistaId = @GrupoId AND u.IsActive = 1
              AND (u.PerfilId = 2 OR EXISTS (
                  SELECT 1 FROM dbo.PerfilesUsuario pu
                  WHERE pu.UsuarioId = u.Id AND pu.EmpresaMandanteId = u.EmpresaMandanteId AND pu.PerfilId = 2))
              AND TRIM(u.Rut) <> '')
            THROW 51046, 'El pasajero no pertenece al catálogo activo del grupo.', 1;
        IF EXISTS (
            SELECT 1 FROM dbo.PasajerosSolicitudAlojamiento
            WHERE SolicitudAlojamientoId = @SolicitudId AND UsuarioPasajeroId = @UsuarioPasajeroId AND Id <> @PasajeroId)
            THROW 51047, 'El pasajero ya se encuentra en la solicitud.', 1;

        DECLARE @Resultado TABLE (resultado int, mensaje varchar(1000));
        INSERT INTO @Resultado
        EXEC dbo.SOL_GuardaPasajeroSolicitudAlojamiento
            @id = @PasajeroId, @solicitudId = @SolicitudId, @pasajero = @UsuarioPasajeroId,
            @fechaCheckin = @FechaCheckIn, @fechaCheckout = @FechaCheckOut,
            @usuario = @UsuarioId, @ret = @Ret OUTPUT;
        IF ISNULL(@Ret, 0) <= 0
        BEGIN
            DECLARE @Mensaje nvarchar(2048) = (SELECT TOP (1) mensaje FROM @Resultado);
            IF @Mensaje IS NULL OR @Mensaje = ''
                SET @Mensaje = 'El procedimiento legado no pudo guardar el pasajero.';
            THROW 51048, @Mensaje, 1;
        END
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END
GO
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_solicitud_habitaciones_disponibles
    @SolicitudId int,
    @EmpresaMandanteId int,
    @CampamentoId int
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-23
    --  description: Lista habitaciones disponibles para una solicitud de alojamiento.
    --======================================================
    SET NOCOUNT ON;
    DECLARE @Grupo int, @Empresa int, @Desde datetime, @Hasta datetime;
    SELECT @Grupo = s.AreaEmpresaSolicitanteId, @Empresa = a.EmpresaId,
           @Desde = s.FechaCheckIn, @Hasta = s.FechaCheckOut
    FROM dbo.SolicitudesAlojamiento s WITH (NOLOCK)
    INNER JOIN dbo.AreasEmpresa a WITH (NOLOCK) ON a.Id = s.AreaEmpresaSolicitanteId
    WHERE s.Id = @SolicitudId AND s.EmpresaMandanteId = @EmpresaMandanteId AND s.CampamentoId = @CampamentoId;
    IF @Grupo IS NULL
        THROW 51030, 'La solicitud no existe en el campamento de la sesión.', 1;
    EXEC dbo.HAB_ObtieneHabitacionesDisponiblesV2
        @grupoEmpresa = @Grupo, @empresaContratista = @Empresa, @modulo = 0, @piso = 0,
        @habitacion = 0, @fechaLlegada = @Desde, @fechaSalida = @Hasta,
        @EmpresaMandante = @EmpresaMandanteId, @Campamento = @CampamentoId;
END
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_solicitud_asignar_habitacion
    @SolicitudId int,
    @PasajeroId int,
    @HabitacionId int,
    @EmpresaMandanteId int,
    @CampamentoId int,
    @UsuarioId int
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-23
    --  description: Asigna una habitación a un pasajero en una solicitud de alojamiento.
    --======================================================
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        DECLARE @Estado nvarchar(450), @HabitacionActual int, @Bloqueo int;
        DECLARE @Recurso nvarchar(255) = CONCAT('SGH_Solicitud_Habitacion_', @CampamentoId);
        EXEC @Bloqueo = sys.sp_getapplock @Resource = @Recurso, @LockMode = 'Exclusive',
            @LockOwner = 'Transaction', @LockTimeout = 10000;
        IF @Bloqueo < 0
            THROW 51055, 'No se pudo bloquear la asignación de habitaciones. Intente nuevamente.', 1;
        SELECT @Estado = Estado
        FROM dbo.SolicitudesAlojamiento WITH (UPDLOCK, HOLDLOCK)
        WHERE Id = @SolicitudId AND EmpresaMandanteId = @EmpresaMandanteId AND CampamentoId = @CampamentoId;
        IF @Estado IS NULL
            THROW 51030, 'La solicitud no existe en el campamento de la sesión.', 1;
        IF @Estado IN ('R', 'A')
            THROW 51043, 'No se pueden modificar los pasajeros de una solicitud reservada o anulada.', 1;
        IF NOT EXISTS (
            SELECT 1 FROM dbo.PasajerosSolicitudAlojamiento WITH (UPDLOCK, HOLDLOCK)
            WHERE Id = @PasajeroId AND SolicitudAlojamientoId = @SolicitudId)
            THROW 51045, 'El pasajero no pertenece a la solicitud.', 1;
        SELECT @HabitacionActual = HabitacionId FROM dbo.PasajerosSolicitudAlojamiento WHERE Id = @PasajeroId;

        IF @HabitacionActual IS NULL OR @HabitacionActual <> @HabitacionId
        BEGIN
            DECLARE @Disponibles TABLE (
                pabellonId int, pabellonName nvarchar(100), moduloId int, moduloName nvarchar(100),
                habitacionId int, habitacionName nvarchar(100), totalCamas int, sexo nvarchar(100),
                tipoInstalacion nvarchar(100), StandardHabitacion nvarchar(100),
                areaEmpresaContratista int, cantidadCamasAsignadas int, cantidadCamasDisponibles int);
            INSERT INTO @Disponibles
            EXEC dbo.he_sp_solicitud_habitaciones_disponibles @SolicitudId, @EmpresaMandanteId, @CampamentoId;
            IF NOT EXISTS (
                SELECT 1 FROM @Disponibles d
                WHERE d.habitacionId = @HabitacionId
                  AND d.cantidadCamasDisponibles > (
                      SELECT COUNT(*) FROM dbo.PasajerosSolicitudAlojamiento p
                      WHERE p.SolicitudAlojamientoId = @SolicitudId AND p.HabitacionId = @HabitacionId))
                THROW 51056, 'La habitación no está disponible para esta solicitud o no tiene camas disponibles.', 1;

            DECLARE @Ret int;
            EXEC dbo.SOL_AsignaHabitacionPasajeroSolicitudEmpresa
                @id = @PasajeroId, @habitacion = @HabitacionId, @usuario = @UsuarioId,
                @origen = 'solicitud', @ret = @Ret OUTPUT;
            IF ISNULL(@Ret, 0) <> @PasajeroId
                THROW 51057, 'El procedimiento legado no pudo asignar la habitación.', 1;
        END
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_solicitud_desasignar_habitacion
    @SolicitudId int,
    @PasajeroId int,
    @EmpresaMandanteId int,
    @CampamentoId int,
    @UsuarioId int
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-23
    --  description: Desasigna la habitación de un pasajero en una solicitud de alojamiento.
    --======================================================
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        DECLARE @Estado nvarchar(450), @Bloqueo int;
        DECLARE @Recurso nvarchar(255) = CONCAT('SGH_Solicitud_Habitacion_', @CampamentoId);
        EXEC @Bloqueo = sys.sp_getapplock @Resource = @Recurso, @LockMode = 'Exclusive',
            @LockOwner = 'Transaction', @LockTimeout = 10000;
        IF @Bloqueo < 0
            THROW 51055, 'No se pudo bloquear la asignación de habitaciones. Intente nuevamente.', 1;
        SELECT @Estado = Estado
        FROM dbo.SolicitudesAlojamiento WITH (UPDLOCK, HOLDLOCK)
        WHERE Id = @SolicitudId AND EmpresaMandanteId = @EmpresaMandanteId AND CampamentoId = @CampamentoId;
        IF @Estado IS NULL
            THROW 51030, 'La solicitud no existe en el campamento de la sesión.', 1;
        IF @Estado IN ('R', 'A')
            THROW 51043, 'No se pueden modificar los pasajeros de una solicitud reservada o anulada.', 1;
        IF NOT EXISTS (
            SELECT 1 FROM dbo.PasajerosSolicitudAlojamiento WITH (UPDLOCK, HOLDLOCK)
            WHERE Id = @PasajeroId AND SolicitudAlojamientoId = @SolicitudId)
            THROW 51045, 'El pasajero no pertenece a la solicitud.', 1;
        IF NOT EXISTS (
            SELECT 1 FROM dbo.PasajerosSolicitudAlojamiento WITH (NOLOCK)
            WHERE Id = @PasajeroId AND SolicitudAlojamientoId = @SolicitudId AND HabitacionId IS NOT NULL)
            THROW 51058, 'El pasajero no tiene habitación asignada.', 1;

        DECLARE @Ret int;
        EXEC dbo.SOL_AsignaHabitacionPasajeroSolicitudEmpresa
            @id = @PasajeroId, @habitacion = NULL, @usuario = @UsuarioId,
            @origen = 'solicitud', @ret = @Ret OUTPUT;
        IF ISNULL(@Ret, 0) <> @PasajeroId
            THROW 51057, 'El procedimiento legado no pudo quitar la habitación.', 1;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END
GO
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_solicitud_generar_reservas
    @SolicitudId int,
    @EmpresaMandanteId int,
    @CampamentoId int,
    @UsuarioId int,
    @PrimeraReservaId int OUTPUT
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-23
    --  description: Genera las reservas para una solicitud de alojamiento.
    --======================================================
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        DECLARE @Bloqueo int;
        DECLARE @Recurso nvarchar(255) = CONCAT('SGH_Solicitud_Habitacion_', @CampamentoId);
        EXEC @Bloqueo = sys.sp_getapplock @Resource = @Recurso, @LockMode = 'Exclusive',
            @LockOwner = 'Transaction', @LockTimeout = 10000;
        IF @Bloqueo < 0
            THROW 51055, 'No se pudo bloquear la generación de reservas. Intente nuevamente.', 1;
        DECLARE @Estado nvarchar(450), @ConTurno bit, @TurnoId int;
        SELECT @Estado = Estado, @ConTurno = ConSistemaTurno, @TurnoId = TurnoId
        FROM dbo.SolicitudesAlojamiento WITH (UPDLOCK, HOLDLOCK)
        WHERE Id = @SolicitudId AND EmpresaMandanteId = @EmpresaMandanteId AND CampamentoId = @CampamentoId;
        IF @Estado IS NULL
            THROW 51030, 'La solicitud no existe en el campamento de la sesión.', 1;
        IF @Estado <> 'P'
            THROW 51049, 'Solo se pueden generar reservas de una solicitud pendiente.', 1;
        IF NOT EXISTS (SELECT 1 FROM dbo.PasajerosSolicitudAlojamiento WHERE SolicitudAlojamientoId = @SolicitudId)
            THROW 51050, 'Agregue al menos un pasajero o cupo antes de generar reservas.', 1;
        IF EXISTS (SELECT 1 FROM dbo.PasajerosSolicitudAlojamiento WHERE SolicitudAlojamientoId = @SolicitudId AND HabitacionId IS NULL)
            THROW 51051, 'Asigne una habitación a todos los pasajeros antes de generar reservas.', 1;
        IF @ConTurno = 1 AND NOT EXISTS (
            SELECT 1 FROM dbo.Turnos WHERE Id = @TurnoId AND DiasTrabajados > 0 AND DiasLibres >= 0)
            THROW 51052, 'El turno de la solicitud no tiene una duración válida.', 1;

        EXEC dbo.he_sp_solicitud_asegurar_periodo
            @SolicitudId = @SolicitudId,
            @EmpresaMandanteId = @EmpresaMandanteId,
            @CampamentoId = @CampamentoId,
            @UsuarioId = @UsuarioId;

        DECLARE @Disponibles TABLE (
            pabellonId int, pabellonName nvarchar(100), moduloId int, moduloName nvarchar(100),
            habitacionId int, habitacionName nvarchar(100), totalCamas int, sexo nvarchar(100),
            tipoInstalacion nvarchar(100), StandardHabitacion nvarchar(100),
            areaEmpresaContratista int, cantidadCamasAsignadas int, cantidadCamasDisponibles int);
        INSERT INTO @Disponibles
        EXEC dbo.he_sp_solicitud_habitaciones_disponibles @SolicitudId, @EmpresaMandanteId, @CampamentoId;
        IF EXISTS (
            SELECT 1
            FROM dbo.PasajerosSolicitudAlojamiento p WITH (NOLOCK)
            LEFT JOIN @Disponibles d ON d.habitacionId = p.HabitacionId
            WHERE p.SolicitudAlojamientoId = @SolicitudId
            GROUP BY p.HabitacionId, d.habitacionId, d.cantidadCamasDisponibles
            HAVING d.habitacionId IS NULL OR COUNT(*) > d.cantidadCamasDisponibles)
            THROW 51056, 'La disponibilidad de las habitaciones cambió. Revise las asignaciones antes de generar reservas.', 1;

        UPDATE r
        SET r.FechaSalida = COALESCE(r.FechaSalida, r.CheckOut),
            r.Estado = 'F',
            r.FechaActualizacion = GETDATE(),
            r.UsuarioActualizacionId = @UsuarioId
        FROM dbo.Reservas AS r
        INNER JOIN dbo.PasajerosSolicitudAlojamiento AS p WITH (NOLOCK) ON p.UsuarioPasajeroId = r.PasajeroId
        INNER JOIN dbo.Campamentos AS camp WITH (NOLOCK) ON camp.Id = r.CampamentoId
        INNER JOIN dbo.Empresas AS emprCamp WITH (NOLOCK) ON emprCamp.Id = camp.EmpresaMandanteId
        INNER JOIN dbo.Empresas AS e WITH (NOLOCK) ON e.Id = @EmpresaMandanteId AND emprCamp.MineraId = e.MineraId
        WHERE p.SolicitudAlojamientoId = @SolicitudId
          AND r.CheckOut IS NOT NULL
          AND r.Estado = 'A';

        DECLARE @Conflictos TABLE (PasajeroId int, PasajeroNombre varchar(1000), ReservaId int, Tipo int);
        INSERT INTO @Conflictos
        EXEC dbo.HAB_ValidaCreacionReserva_Solicitud @SolicitudId = @SolicitudId;
        IF EXISTS (SELECT 1 FROM @Conflictos)
        BEGIN
            DECLARE @Mensaje nvarchar(2048);
            SELECT TOP (1) @Mensaje = CASE WHEN Tipo = 1
                THEN CONCAT(N'El pasajero ', PasajeroNombre, N' ya tiene una reserva para el periodo solicitado. Reserva N', NCHAR(176), N' ', ReservaId, N'.')
                ELSE PasajeroNombre END
            FROM @Conflictos;
            IF @Mensaje IS NULL OR @Mensaje = ''
                SET @Mensaje = 'La validación legada detectó un conflicto de reserva.';
            THROW 51053, @Mensaje, 1;
        END

        EXEC dbo.RES_CreaReserva @solicitudId = @SolicitudId, @usuarioCreacionId = @UsuarioId,
            @ret = @PrimeraReservaId OUTPUT;
        IF ISNULL(@PrimeraReservaId, 0) <= 0 OR NOT EXISTS (
            SELECT 1 FROM dbo.Reservas WITH (NOLOCK)
            WHERE Id = @PrimeraReservaId 
            AND SolicitudAlojamientoId = @SolicitudId)
            THROW 51054, 'El procedimiento legado no devolvió una reserva válida.', 1;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END
GO
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_solicitud_asegurar_periodo
    @SolicitudId int,
    @EmpresaMandanteId int,
    @CampamentoId int,
    @UsuarioId int = NULL
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-20
    --  description: Alinea fechas de solicitud para importación masiva.
    --======================================================
    SET NOCOUNT ON;

    DECLARE @FechaCheckIn datetime, @FechaCheckOut datetime, @ConTurno bit, @TurnoId int;

    SELECT @FechaCheckIn = FechaCheckIn, @FechaCheckOut = FechaCheckOut,
           @ConTurno = ConSistemaTurno, @TurnoId = TurnoId
    FROM dbo.SolicitudesAlojamiento WITH (NOLOCK)
    WHERE Id = @SolicitudId
      AND EmpresaMandanteId = @EmpresaMandanteId
      AND CampamentoId = @CampamentoId;

    IF @FechaCheckIn IS NULL OR @FechaCheckOut IS NOT NULL
        RETURN;

    DECLARE @Dias int = NULL;
    IF @ConTurno = 1 AND @TurnoId IS NOT NULL
        SELECT @Dias = DiasTrabajados FROM dbo.Turnos WHERE Id = @TurnoId;

    SET @FechaCheckOut = DATEADD(
        day,
        CASE WHEN @Dias IS NOT NULL AND @Dias > 0 THEN @Dias - 1 ELSE 0 END,
        CAST(CAST(@FechaCheckIn AS date) AS datetime));

    UPDATE dbo.SolicitudesAlojamiento
    SET FechaCheckOut = @FechaCheckOut,
        FechaActualizacion = GETDATE(),
        UsuarioActualizacionId = COALESCE(@UsuarioId, UsuarioActualizacionId)
    WHERE Id = @SolicitudId
      AND EmpresaMandanteId = @EmpresaMandanteId
      AND CampamentoId = @CampamentoId
      AND FechaCheckOut IS NULL;
END
GO
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_reserva_finalizar_checkout
    @ReservaId int = NULL,
    @EmpresaMandanteId int = NULL,
    @IdentificadorRut varchar(25) = NULL,
    @UsuarioId int = NULL
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-20
    --  description: Checkout y cierre de reserva tras importación u operación O.
    --======================================================
    SET NOCOUNT ON;

    DECLARE @RutNorm varchar(25) = NULL;
    IF @IdentificadorRut IS NOT NULL
        SET @RutNorm = REPLACE(REPLACE(REPLACE(UPPER(RTRIM(@IdentificadorRut)), '.', ''), '-', ''), ' ', '');

    UPDATE r
    SET r.FechaSalida = COALESCE(r.FechaSalida, r.CheckOut),
        r.Estado = 'F',
        r.FechaActualizacion = GETDATE(),
        r.UsuarioActualizacionId = COALESCE(@UsuarioId, r.UsuarioActualizacionId)
    FROM dbo.Reservas AS r WITH (NOLOCK)
    INNER JOIN dbo.Campamentos AS camp WITH (NOLOCK)
        ON camp.Id = r.CampamentoId
    INNER JOIN dbo.Empresas AS emprCamp WITH (NOLOCK) 
        ON emprCamp.Id = camp.EmpresaMandanteId
    INNER JOIN dbo.Empresas AS emprSesion WITH (NOLOCK) 
        ON emprSesion.Id = @EmpresaMandanteId
    WHERE r.CheckOut IS NOT NULL
      AND r.Estado = 'A'
      AND (@ReservaId IS NULL OR r.Id = @ReservaId)
      AND emprCamp.MineraId = emprSesion.MineraId
      AND (@RutNorm IS NULL OR EXISTS (
            SELECT 1
            FROM dbo.Usuarios AS u WITH (NOLOCK)
            WHERE u.Id = r.PasajeroId
              AND REPLACE(REPLACE(REPLACE(UPPER(RTRIM(ISNULL(u.Rut, ''))), '.', ''), '-', ''), ' ', '') = @RutNorm
      ));
END
GO
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_solicitud_cargar_pasajero
    @SolicitudId int,
    @EmpresaMandanteId int,
    @CampamentoId int,
    @UsuarioId int,
    @Identificador varchar(25),
    @TipoIdentificador varchar(10),
    @Nombres varchar(100),
    @Apellidos varchar(100),
    @Genero varchar(10),
    @Ret int OUTPUT,
    @Mensaje varchar(1000) OUTPUT
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-20
    --  description: Carga masiva de pasajeros (SOL_GuardaPasajero masivo).
    --======================================================
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @Estado nvarchar(450);
    SELECT @Estado = Estado
    FROM dbo.SolicitudesAlojamiento WITH (NOLOCK)
    WHERE Id = @SolicitudId AND EmpresaMandanteId = @EmpresaMandanteId AND CampamentoId = @CampamentoId;
    IF @Estado IS NULL
        THROW 51030, 'La solicitud no existe en el campamento de la sesión.', 1;
    IF @Estado IN ('R', 'A')
        THROW 51043, 'No se pueden modificar los pasajeros de una solicitud reservada o anulada.', 1;

    EXEC dbo.he_sp_solicitud_asegurar_periodo
        @SolicitudId = @SolicitudId,
        @EmpresaMandanteId = @EmpresaMandanteId,
        @CampamentoId = @CampamentoId,
        @UsuarioId = @UsuarioId;

    EXEC dbo.he_sp_reserva_finalizar_checkout
        @EmpresaMandanteId = @EmpresaMandanteId,
        @IdentificadorRut = @Identificador,
        @UsuarioId = @UsuarioId;

    BEGIN TRY
        BEGIN TRANSACTION;
        DECLARE @Resultado TABLE (resultado int, mensaje varchar(1000));
        INSERT INTO @Resultado
        EXEC dbo.SOL_GuardaPasajeroSolicitudAlojamientoMasivo
            @rut = @Identificador, @tipoIdentificador = @TipoIdentificador,
            @nombres = @Nombres, @apellidos = @Apellidos, @solicitud = @SolicitudId,
            @usuario = @UsuarioId, @genero = @Genero, @ret = @Ret OUTPUT;
        SELECT TOP (1) @Mensaje = mensaje FROM @Resultado;
        IF @Ret IS NULL
            THROW 51048, 'El procedimiento legado no devolvió un resultado válido.', 1;
        IF @Ret <= 0
        BEGIN
            ROLLBACK TRANSACTION;
            RETURN;
        END
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END
GO
GO

CREATE OR ALTER PROCEDURE dbo.he_sp_solicitud_buscar
    @EmpresaMandanteId int,
    @CampamentoId int,
    @Desde date = NULL,
    @Hasta date = NULL,
    @GrupoId int,
    @SolicitanteId int,
    @Estado varchar(1),
    @Numero int,
    @MaxFilas int = 5000
AS
BEGIN
    --======================================================
    --  author: Nestor Carvacho
    --  date: 2026-11-20
    --  description: Listado de solicitudes con rango 30 días y TOP @MaxFilas por defecto.
    --======================================================
    SET NOCOUNT ON;

    IF @Desde IS NULL AND @Hasta IS NULL
    BEGIN
        SET @Hasta = CAST(GETDATE() AS date);
        SET @Desde = DATEADD(day, -30, @Hasta);
    END
    ELSE IF @Desde IS NULL
        SET @Desde = DATEADD(day, -30, @Hasta);
    ELSE IF @Hasta IS NULL
        SET @Hasta = CAST(GETDATE() AS date);

    SELECT TOP (@MaxFilas) s.Id AS Numero, s.FechaSolicitud AS Fecha,
           a.Nombre + ' - ' + e.Nombre AS Empresa,
           u.Nombre + ' ' + u.Apellidos AS Solicitante,
           l.Descripcion AS Estado,
           s.Id AS SolicitudId,
           s.Estado AS EstadoCodigo,
           s.EstadoTabla,
           s.CampamentoId,
           s.EmpresaMandanteId,
           s.AreaEmpresaSolicitanteId,
           s.UsuarioSolicitanteId,
           a.EmpresaId AS EmpresaContratistaId,
           s.FechaCheckIn,
           s.FechaCheckOut,
           s.TurnoId,
           s.ConSistemaTurno,
           (SELECT TOP (1) r.Id FROM dbo.Reservas AS r WHERE r.SolicitudAlojamientoId = s.Id ORDER BY r.Id) AS PrimeraReservaGeneradaId
    FROM dbo.SolicitudesAlojamiento AS s WITH (NOLOCK)
    INNER JOIN dbo.AreasEmpresa AS a WITH (NOLOCK) ON a.Id = s.AreaEmpresaSolicitanteId
    INNER JOIN dbo.Empresas AS e WITH (NOLOCK) ON e.Id = a.EmpresaId
    LEFT JOIN dbo.Usuarios AS u WITH (NOLOCK) ON u.Id = s.UsuarioSolicitanteId
    LEFT JOIN dbo.Listas AS l WITH (NOLOCK) ON l.IdTabla = s.EstadoTabla AND l.Valor1 = s.Estado AND l.Tipo = 'Detalle'
    WHERE s.EmpresaMandanteId = @EmpresaMandanteId
      AND s.CampamentoId = @CampamentoId
      AND s.FechaSolicitud >= @Desde AND s.FechaSolicitud < DATEADD(day, 1, @Hasta)
      AND (@GrupoId = 0 OR s.AreaEmpresaSolicitanteId = @GrupoId)
      AND (@SolicitanteId = 0 OR s.UsuarioSolicitanteId = @SolicitanteId)
      AND (@Estado = '0' OR s.Estado = @Estado)
      AND (@Numero = 0 OR s.Id = @Numero)
    ORDER BY s.FechaSolicitud, s.Id;
END
GO
GO

DECLARE @PadreConfig int;
SELECT TOP (1) @PadreConfig = m.Id
FROM dbo.Menus AS m WITH (NOLOCK)
WHERE m.IsActive = 1
  AND m.Ubicacion = N'nav'
  AND (m.Link LIKE N'%/config%' OR m.Nombre LIKE N'%Configur%')
ORDER BY m.Id;

IF @PadreConfig IS NULL
    SET @PadreConfig = 4; /* convención legado Perfil 1 */

DECLARE @Ahora datetime2 = SYSUTCDATETIME();
DECLARE @Usuario int = 1;

IF NOT EXISTS (SELECT 1
               FROM dbo.Menus WITH (NOLOCK)
               WHERE Link = N'/app/config/habitaciones'
                      AND IsActive = 1)
    BEGIN
        DECLARE @IdHab AS INT = (SELECT ISNULL(MAX(Id), 0) + 1
                                 FROM   dbo.Menus);
        INSERT  INTO dbo.Menus (
            Id,
            Nombre,
            Link,
            PadreId,
            Ubicacion,
            Orden,
            Icono,
            IsActive,
            FechaCreacion,
            UsuarioCreacionId
        )
        VALUES (@IdHab, N'Habitaciones', N'/app/config/habitaciones', @PadreConfig, N'side', 7, NULL, 1, @Ahora, @Usuario);
    END

IF NOT EXISTS (SELECT 1 FROM dbo.Menus WHERE Link = N'/app/config/banos' AND IsActive = 1)
BEGIN
    DECLARE @IdBano int = (SELECT ISNULL(MAX(Id), 0) + 1 FROM dbo.Menus);
    INSERT INTO dbo.Menus (Id, Nombre, Link, PadreId, Ubicacion, Orden, Icono, IsActive, FechaCreacion, UsuarioCreacionId)
    VALUES (@IdBano, N'Baños', N'/app/config/banos', @PadreConfig, N'side', 8, NULL, 1, @Ahora, @Usuario);
END

DECLARE @MenuHab int = (SELECT TOP 1 Id FROM dbo.Menus WITH (NOLOCK) WHERE Link = N'/app/config/habitaciones' AND IsActive = 1);
DECLARE @MenuBano int = (SELECT TOP 1 Id FROM dbo.Menus WITH (NOLOCK) WHERE Link = N'/app/config/banos' AND IsActive = 1);

IF @MenuHab IS NOT NULL
   AND NOT EXISTS (SELECT 1 FROM dbo.MenusPerfil WITH (NOLOCK)
    WHERE PerfilId = 1 AND MenuId = @MenuHab)
    INSERT INTO dbo.MenusPerfil (PerfilId, MenuId, FechaCreacion, UsuarioCreacionId)
    VALUES (1, @MenuHab, @Ahora, @Usuario);

IF @MenuBano IS NOT NULL
   AND NOT EXISTS (SELECT 1 FROM dbo.MenusPerfil WITH (NOLOCK) WHERE PerfilId = 1 AND MenuId = @MenuBano)
    INSERT INTO dbo.MenusPerfil (PerfilId, MenuId, FechaCreacion, UsuarioCreacionId)
    VALUES (1, @MenuBano, @Ahora, @Usuario);
GO
GO

SET NOCOUNT ON;
DECLARE @PerfilId int = 68;
DECLARE @Ahora datetime2 = SYSUTCDATETIME();
DECLARE @Usuario int = 1;

DECLARE @MenuHab AS INT = (SELECT TOP 1 Id
                           FROM   dbo.Menus WITH (NOLOCK)
                           WHERE  Link = N'/app/config/habitaciones'
                                  AND IsActive = 1);

DECLARE @MenuBano AS INT = (SELECT TOP 1 Id
                            FROM   dbo.Menus WITH (NOLOCK)
                            WHERE  Link = N'/app/config/banos'
                                   AND IsActive = 1);

IF @MenuHab IS NULL OR @MenuBano IS NULL

BEGIN
    RAISERROR(N'Faltan menús Habitaciones/Baños. Ejecute primero 002_menu_config_habitacion_bano.sql.', 16, 1);
    RETURN;
END

DECLARE @PadreConfig int;
SELECT TOP (1) @PadreConfig = p.Id
FROM dbo.Menus AS p WITH (NOLOCK)
WHERE p.IsActive = 1
  AND p.Ubicacion = N'nav'
  AND EXISTS (
        SELECT 1
        FROM dbo.Menus AS h WITH (NOLOCK)
        WHERE h.PadreId = p.Id
          AND h.IsActive = 1
          AND h.Link IN (N'/app/config/habitaciones', N'/app/config/banos')
      );

IF @PadreConfig IS NULL
    SELECT TOP (1) @PadreConfig = m.Id
    FROM dbo.Menus AS m WITH (NOLOCK)
    WHERE m.IsActive = 1
      AND m.Ubicacion = N'nav'
      AND (m.Link LIKE N'%/config%' OR m.Nombre LIKE N'%Configur%')
    ORDER BY m.Id;

IF @PadreConfig IS NOT NULL
   AND NOT EXISTS (SELECT 1
                   FROM   dbo.MenusPerfil WITH (NOLOCK)
                   WHERE  PerfilId = @PerfilId
                          AND MenuId = @PadreConfig)
    INSERT  INTO dbo.MenusPerfil (
        PerfilId,
        MenuId,
        FechaCreacion,
        UsuarioCreacionId
    )
    VALUES (@PerfilId, @PadreConfig, @Ahora, @Usuario);

IF NOT EXISTS (SELECT 1
               FROM   dbo.MenusPerfil WITH (NOLOCK)
               WHERE  PerfilId = @PerfilId
                      AND MenuId = @MenuHab)
    INSERT  INTO dbo.MenusPerfil (
        PerfilId,
        MenuId,
        FechaCreacion,
        UsuarioCreacionId
    )
    VALUES (@PerfilId, @MenuHab, @Ahora, @Usuario);

IF NOT EXISTS (SELECT 1
               FROM   dbo.MenusPerfil WITH (NOLOCK)
               WHERE  PerfilId = @PerfilId
                      AND MenuId = @MenuBano)
    INSERT  INTO dbo.MenusPerfil (
        PerfilId,
        MenuId,
        FechaCreacion,
        UsuarioCreacionId
    )
    VALUES (@PerfilId, @MenuBano, @Ahora, @Usuario);

SELECT @PerfilId AS PerfilId,
       @PadreConfig AS PadreConfigId,
       @MenuHab AS MenuHabitacionesId,
       @MenuBano AS MenuBanosId;

DECLARE @PadreConfig AS INT;

SELECT TOP (1) @PadreConfig = m.Id
FROM dbo.Menus AS m WITH (NOLOCK)
WHERE m.IsActive = 1
    AND m.Ubicacion = N'nav'
    AND (m.Link LIKE N'%/config%'
        OR m.Nombre LIKE N'%Configur%')
ORDER BY m.Id;

IF @PadreConfig IS NULL
    SET @PadreConfig = 4; /* convención legado Perfil 1 */

DECLARE @Ahora datetime2 = SYSUTCDATETIME();
DECLARE @Usuario int = 1;

IF NOT EXISTS (SELECT 1
               FROM   dbo.Menus WITH (NOLOCK)
               WHERE  Link = N'/app/config/tiposcama'
                      AND IsActive = 1)
    BEGIN
        DECLARE @IdTipo AS INT = (SELECT ISNULL(MAX(Id), 0) + 1
                                  FROM   dbo.Menus);
        INSERT  INTO dbo.Menus (
            Id,
            Nombre,
            Link,
            PadreId,
            Ubicacion,
            Orden,
            Icono,
            IsActive,
            FechaCreacion,
            UsuarioCreacionId
        )
        VALUES (@IdTipo, N'Tipos de cama', N'/app/config/tiposcama', @PadreConfig, N'side', 9, NULL, 1, @Ahora, @Usuario);
    END

DECLARE @MenuTipo int = (SELECT TOP 1 Id FROM dbo.Menus WHERE Link = N'/app/config/tiposcama' AND IsActive = 1);

IF @MenuTipo IS NOT NULL
   AND NOT EXISTS (SELECT 1
                   FROM   dbo.MenusPerfil WITH (NOLOCK)
                   WHERE  PerfilId = 1
                          AND MenuId = @MenuTipo)
    INSERT  INTO dbo.MenusPerfil (
        PerfilId,
        MenuId,
        FechaCreacion,
        UsuarioCreacionId
    )
    VALUES                       (1, @MenuTipo, @Ahora, @Usuario);
GO

SET NOCOUNT ON;

DECLARE @PerfilId int = 68;
DECLARE @Ahora datetime2 = SYSUTCDATETIME();
DECLARE @Usuario int = 1;

DECLARE @MenuTipo AS INT = (SELECT TOP 1 Id
                            FROM   dbo.Menus WITH (NOLOCK)
                            WHERE  Link = N'/app/config/tiposcama'
                                   AND IsActive = 1);
IF @MenuTipo IS NULL
BEGIN
    RAISERROR(N'Falta menú Tipos de cama. Ejecute primero 004_menu_config_tipos_cama.sql.', 16, 1);
    RETURN;
END

DECLARE @PadreConfig int;
SELECT TOP (1) @PadreConfig = p.Id
FROM dbo.Menus AS p WITH (NOLOCK)
WHERE p.IsActive = 1
  AND p.Ubicacion = N'nav'
  AND EXISTS (
        SELECT 1
        FROM dbo.Menus AS h WITH (NOLOCK)
        WHERE h.PadreId = p.Id
          AND h.IsActive = 1
          AND h.Link = N'/app/config/tiposcama'
      );

IF @PadreConfig IS NULL
    SELECT TOP (1) @PadreConfig = m.Id
    FROM dbo.Menus AS m WITH (NOLOCK)
    WHERE m.IsActive = 1
      AND m.Ubicacion = N'nav'
      AND (m.Link LIKE N'%/config%' OR m.Nombre LIKE N'%Configur%')
    ORDER BY m.Id;

IF @PadreConfig IS NOT NULL
   AND NOT EXISTS (SELECT 1
                   FROM   dbo.MenusPerfil WITH (NOLOCK)
                   WHERE  PerfilId = @PerfilId
                          AND MenuId = @PadreConfig)
    INSERT  INTO dbo.MenusPerfil (
        PerfilId,
        MenuId,
        FechaCreacion,
        UsuarioCreacionId
    )
    VALUES                       (@PerfilId, @PadreConfig, @Ahora, @Usuario);

IF NOT EXISTS (SELECT 1
               FROM   dbo.MenusPerfil WITH (NOLOCK)
               WHERE  PerfilId = @PerfilId
                      AND MenuId = @MenuTipo)
    INSERT  INTO dbo.MenusPerfil (
        PerfilId,
        MenuId,
        FechaCreacion,
        UsuarioCreacionId
    )
    VALUES                       (@PerfilId, @MenuTipo, @Ahora, @Usuario);

SELECT @PerfilId AS PerfilId, @PadreConfig AS PadreConfigId, @MenuTipo AS MenuTiposCamaId;
GO
GO
