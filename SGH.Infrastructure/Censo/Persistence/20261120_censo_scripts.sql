/*
    Censo. La búsqueda envuelve HAB_ObtieneCensos.
    Módulo de la pantalla es @modulo (pabellón) y Piso es @piso (módulo físico).
    El guardado envuelve CSO_GuardaCenso y conserva resultado y mensaje de cada fila.
*/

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
        FROM dbo.Pabellones WITH (NOLOCK)
        WHERE Id = @ModuloId
          AND CampamentoId = @CampamentoId
          AND IsActive = 1)
        RETURN;

    IF @PisoId > 0 AND NOT EXISTS (
        SELECT 1
        FROM dbo.Modulos AS m WITH (NOLOCK)
        INNER JOIN dbo.Pabellones AS p WITH (NOLOCK) ON p.Id = m.PabellonId
        WHERE m.Id = @PisoId
          AND p.CampamentoId = @CampamentoId
          AND m.IsActive = 1)
        RETURN;

    IF @HabitacionId > 0 AND NOT EXISTS (
        SELECT 1
        FROM dbo.Habitaciones AS h WITH (NOLOCK)
        INNER JOIN dbo.Modulos AS m WITH (NOLOCK) ON m.Id = h.ModuloId
        INNER JOIN dbo.Pabellones AS p WITH (NOLOCK) ON p.Id = m.PabellonId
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
    --  date: 2026-11-19
    --  description: Lista los pabellones, módulos y habitaciones de un campamento específico.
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
    --  description: Verifica si un elemento pertenece a un campamento específico.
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
--  date: 2026-11-19
--  description: Guarda o actualiza un cama en el sistema.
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

    IF @TipoCamaId IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM dbo.TipoCama
        WHERE Id = @TipoCamaId AND CampamentoId = @CampamentoId AND IsActive = 1)
    BEGIN
        SET @Mensaje = N'El tipo de cama no es válido para el campamento.';
        RETURN;
    END

    IF @Id > 0
    BEGIN
        DECLARE @HabitacionRegistrada int;
        SELECT @HabitacionRegistrada = c.HabitacionId
        FROM dbo.Camas AS c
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
        FROM dbo.Camas AS c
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

    UPDATE dbo.Habitaciones
    SET CantidadCamas = CASE WHEN @fisicas > 0 THEN @fisicas ELSE CantidadCamas END
    WHERE Id = @HabitacionId;
END
GO

