using System.Text.Json;
using SGH.Application.Censo.DTOs;
using SGH.Application.Censo.Interfaces;
using SGH.Application.Sesion;
using SGH.Domain.Censo;
using SGH.Domain.Consulta;

namespace SGH.Application.Mid;

public sealed class MidCenso(
    IBuscarCensos buscar,
    IBuscarMisCensos buscarMios,
    IObtenerCatalogoCenso catalogo,
    IObtenerHabitacionCensoQr habitacionQr,
    IGuardarCensos guardar)
{
    public const string Ruta = "Mid/MidCenso.cs";

    public static readonly IReadOnlyList<AccionApi> Opciones =
    [
        Accion("listar", "Listar", "he_sp_censo_buscar", "Devuelve el censo del campamento."),
        Accion("listarrango", "Listar rango", "he_sp_censo_buscar", "Devuelve el censo para cada día del período en una sola petición."),
        Accion("miscensos", "Mis censos", "he_sp_censo_buscar_por_usuario", "Devuelve los censos del usuario."),
        Accion("miscensosrango", "Mis censos rango", "he_sp_censo_buscar_por_usuario", "Mis censos por período en una sola petición."),
        Accion("catalogo", "Catálogo", "he_sp_censo_listar_catalogo", "Devuelve módulos, pisos, tipos de instalación y habitaciones."),
        Accion("obtenerhabitacionqr", "Habitación QR", "he_sp_censo_obtener_habitacion_qr", "Detalle de habitación para censo QR."),
        Accion("guardar", "Guardar", "he_sp_censo_guardar", "Guarda las filas del censo."),
        Accion("guardarqr", "Guardar QR", "he_sp_censo_guardar", "Guarda el censo leído desde un código QR.")
    ];

    public async Task<EjecucionMid> EjecutarAsync(FiltroPeticion filtro, DatosSesion sesion, CancellationToken cancellationToken)
    {
        var bloqueo = AlcanceMid.BloquearSiSinAlcance(sesion);
        if (bloqueo is not null)
            return bloqueo;

        return filtro.Opcion switch
        {
            "listar" => await ListarAsync(filtro, sesion, cancellationToken),
            "listarrango" => await ListarRangoAsync(filtro, sesion, cancellationToken),
            "miscensos" => await MiosAsync(filtro, sesion, cancellationToken),
            "miscensosrango" => await MiosRangoAsync(filtro, sesion, cancellationToken),
            "catalogo" => await CatalogoAsync(sesion, cancellationToken),
            "obtenerhabitacionqr" => await HabitacionQrAsync(filtro, sesion, cancellationToken),
            "guardar" => await GuardarAsync(filtro, sesion, cancellationToken),
            "guardarqr" => await GuardarQrAsync(filtro, sesion, cancellationToken),
            _ => EjecucionMid.Fallo(400, $"La opción '{filtro.Opcion}' no está implementada en el Mid.")
        };
    }

    /// <summary>
    /// Lista los censos según los filtros proporcionados.
    /// </summary>
    /// <param name="filtro">El filtro con los parámetros de la solicitud.</param>
    /// <param name="sesion">Los datos de la sesión del usuario.</param>
    /// <param name="cancellationToken">El token de cancelación.</param>
    /// <returns>El resultado de la operación de listado de censos.</returns>
    private async Task<EjecucionMid> ListarAsync(FiltroPeticion filtro, DatosSesion sesion, CancellationToken cancellationToken)
    {
        var resultado = await buscar.EjecutarAsync(new SolicitudBuscarCensos(
            sesion.EmpresaMandanteId,
            sesion.CampamentoId,
            LecturaPeticion.Entero(filtro, "moduloId"),
            LecturaPeticion.Entero(filtro, "pisoId"),
            LecturaPeticion.Entero(filtro, "habitacionId"),
            LecturaPeticion.Fecha(LecturaPeticion.Texto(filtro, "fecha"))?.Date,
            LecturaPeticion.Texto(filtro, "turno")), cancellationToken);

        return resultado switch
        {
            ResultadoBusquedaCenso.Lista lista => EjecucionMid.Ok(new { filas = lista.Filas }),
            ResultadoBusquedaCenso.Rechazada rechazada => EjecucionMid.Fallo(400, rechazada.Mensaje),
            _ => EjecucionMid.Fallo(400, "No se pudo consultar el censo.")
        };
    }

    /// <summary>
    /// Lista los censos en un rango de fechas según los filtros proporcionados.
    /// </summary>
    /// <param name="filtro">El filtro con los parámetros de la solicitud.</param>
    /// <param name="sesion">Los datos de la sesión del usuario.</param>
    /// <param name="cancellationToken">El token de cancelación.</param>
    /// <returns>El resultado de la operación de listado de censos en rango.</returns>
    private async Task<EjecucionMid> ListarRangoAsync(FiltroPeticion filtro, DatosSesion sesion, CancellationToken cancellationToken)
    {
        var desde = LecturaPeticion.FechaOpcional(filtro, "desde");
        var hasta = LecturaPeticion.FechaOpcional(filtro, "hasta");
        var rango = ReglasConsultaListado.NormalizarRango(desde, hasta);
        var turno = LecturaPeticion.Texto(filtro, "turno") ?? ReglasCenso.TurnoDia;

        var mensajeTurno = ReglasCenso.ValidarBusqueda(rango.Desde, turno);
        if (mensajeTurno is not null)
            return EjecucionMid.Fallo(400, mensajeTurno);

        var moduloId = LecturaPeticion.Entero(filtro, "moduloId");
        if (moduloId == 0)
            moduloId = LecturaPeticion.Entero(filtro, "modulo");
        var pisoId = LecturaPeticion.Entero(filtro, "pisoId");
        if (pisoId == 0)
            pisoId = LecturaPeticion.Entero(filtro, "piso");
        var habitacionId = LecturaPeticion.Entero(filtro, "habitacionId");
        if (habitacionId == 0)
            habitacionId = LecturaPeticion.Entero(filtro, "habitacion");

        var acumulado = new List<CensoFilaDto>();
        for (var dia = rango.Desde.Date; dia <= rango.Hasta.Date; dia = dia.AddDays(1))
        {
            cancellationToken.ThrowIfCancellationRequested();
            var resultado = await buscar.EjecutarAsync(new SolicitudBuscarCensos(
                sesion.EmpresaMandanteId,
                sesion.CampamentoId,
                moduloId,
                pisoId,
                habitacionId,
                dia,
                turno), cancellationToken);

            switch (resultado)
            {
                case ResultadoBusquedaCenso.Lista lista:
                    acumulado.AddRange(lista.Filas);
                    break;
                case ResultadoBusquedaCenso.Rechazada rechazada:
                    return EjecucionMid.Fallo(400, rechazada.Mensaje);
                default:
                    return EjecucionMid.Fallo(400, "No se pudo consultar el censo.");
            }

            if (acumulado.Count > ReglasConsultaListado.MaxFilas)
                break;
        }

        var (filas, truncado) = ReglasConsultaListado.AplicarTopeFilas(acumulado);
        return EjecucionMid.Ok(new { filas, truncado, maxFilas = ReglasConsultaListado.MaxFilas });
    }
    /// <summary>
    /// Lista mis censos en un rango de fechas según los filtros proporcionados.
    /// </summary>
    /// <param name="filtro">El filtro con los parámetros de la solicitud.</param>
    /// <param name="sesion">Los datos de la sesión del usuario.</param>
    /// <param name="cancellationToken">El token de cancelación.</param>
    /// <returns>El resultado de la operación de listado de mis censos en rango.</returns>
    private async Task<EjecucionMid> MiosRangoAsync(FiltroPeticion filtro, DatosSesion sesion, CancellationToken cancellationToken)
    {
        var desde = LecturaPeticion.FechaOpcional(filtro, "desde");
        var hasta = LecturaPeticion.FechaOpcional(filtro, "hasta");
        var rango = ReglasConsultaListado.NormalizarRango(desde, hasta);

        var acumulado = new List<CensoUsuarioFilaDto>();
        for (var dia = rango.Desde.Date; dia <= rango.Hasta.Date; dia = dia.AddDays(1))
        {
            cancellationToken.ThrowIfCancellationRequested();
            var resultado = await buscarMios.EjecutarAsync(new SolicitudBuscarMisCensos(
                sesion.EmpresaMandanteId, sesion.CampamentoId, dia, sesion.UsuarioId), cancellationToken);

            switch (resultado)
            {
                case ResultadoBusquedaMisCensos.Lista lista:
                    acumulado.AddRange(lista.Filas);
                    break;
                case ResultadoBusquedaMisCensos.Rechazada rechazada:
                    return EjecucionMid.Fallo(400, rechazada.Mensaje);
                default:
                    return EjecucionMid.Fallo(400, "No se pudieron consultar mis censos.");
            }

            if (acumulado.Count > ReglasConsultaListado.MaxFilas)
                break;
        }

        var (filas, truncado) = ReglasConsultaListado.AplicarTopeFilas(acumulado);
        return EjecucionMid.Ok(new { filas, truncado, maxFilas = ReglasConsultaListado.MaxFilas });
    }

    /// <summary>
    /// Lista mis censos para una fecha específica según los filtros proporcionados.
    /// </summary>
    /// <param name="filtro">El filtro con los parámetros de la solicitud.</param>
    /// <param name="sesion">Los datos de la sesión del usuario.</param>
    /// <param name="cancellationToken">El token de cancelación.</param>
    /// <returns>El resultado de la operación de listado de mis censos para la fecha.</returns>
    private async Task<EjecucionMid> MiosAsync(FiltroPeticion filtro, DatosSesion sesion, CancellationToken cancellationToken)
    {
        var fecha = LecturaPeticion.Fecha(LecturaPeticion.Texto(filtro, "fecha"));
        if (fecha is null)
            return EjecucionMid.Fallo(400, "Debe ingresar la fecha de censo.");

        var resultado = await buscarMios.EjecutarAsync(new SolicitudBuscarMisCensos(
            sesion.EmpresaMandanteId, sesion.CampamentoId, fecha.Value.Date, sesion.UsuarioId), cancellationToken);

        return resultado switch
        {
            ResultadoBusquedaMisCensos.Lista lista => EjecucionMid.Ok(new { filas = lista.Filas }),
            ResultadoBusquedaMisCensos.Rechazada rechazada => EjecucionMid.Fallo(400, rechazada.Mensaje),
            _ => EjecucionMid.Fallo(400, "No se pudieron consultar mis censos.")
        };
    }

    /// <summary>
    /// Obtiene el catálogo de censos para el campamento y empresa mandante de la sesión.
    /// </summary>
    /// <param name="sesion">Los datos de la sesión del usuario.</param>
    /// <param name="cancellationToken">El token de cancelación.</param>
    /// <returns>El resultado de la operación de obtención del catálogo de censos.</returns>
    private async Task<EjecucionMid> CatalogoAsync(DatosSesion sesion, CancellationToken cancellationToken)
    {
        var resultado = await catalogo.EjecutarAsync(sesion.EmpresaMandanteId, sesion.CampamentoId, cancellationToken);
        return resultado switch
        {
            ResultadoCatalogoCenso.Listo listo => EjecucionMid.Ok(listo.Catalogo),
            ResultadoCatalogoCenso.Rechazado rechazado => EjecucionMid.Fallo(400, rechazado.Mensaje),
            _ => EjecucionMid.Fallo(400, "No se pudo consultar el catálogo.")
        };
    }

    /// <summary>
    /// Guarda los censos proporcionados para una fecha específica.
    /// </summary>
    /// <param name="filtro">El filtro con los parámetros de la solicitud.</param>
    /// <param name="sesion">Los datos de la sesión del usuario.</param>
    /// <param name="cancellationToken">El token de cancelación.</param>
    /// <returns>El resultado de la operación de guardado de censos.</returns>
    private async Task<EjecucionMid> GuardarAsync(FiltroPeticion filtro, DatosSesion sesion, CancellationToken cancellationToken)
    {
        var fecha = LecturaPeticion.Fecha(LecturaPeticion.Texto(filtro, "fecha"));
        if (fecha is null)
            return EjecucionMid.Fallo(400, "Debe ingresar la fecha de censo.");

        var filas = LeerFilas(filtro);
        var resultado = await guardar.EjecutarAsync(
            new SolicitudGuardarCensos(sesion.UsuarioId, sesion.EmpresaMandanteId, sesion.CampamentoId, fecha.Value, filas), cancellationToken);

        return resultado switch
        {
            ResultadoGuardadoCenso.Guardado => EjecucionMid.Ok(new { listo = true }),
            ResultadoGuardadoCenso.Rechazado rechazado => EjecucionMid.Fallo(400, rechazado.Mensaje),
            _ => EjecucionMid.Fallo(400, "No se pudo guardar el censo.")
        };
    }

    /// <summary>
    /// Obtiene la información de una habitación a partir de su código QR.
    /// </summary>
    /// <param name="filtro">El filtro con los parámetros de la solicitud.</param>
    /// <param name="sesion">Los datos de la sesión del usuario.</param>
    /// <param name="cancellationToken">El token de cancelación.</param>
    /// <returns>El resultado de la operación de obtención de la habitación.</returns>
    private async Task<EjecucionMid> HabitacionQrAsync(FiltroPeticion filtro, DatosSesion sesion, CancellationToken cancellationToken)
    {
        var habitacion = LecturaPeticion.Entero(filtro, "habitacionId");
        if (habitacion <= 0)
            return EjecucionMid.Fallo(400, "El código QR no contiene una habitación válida.");

        var resultado = await habitacionQr.EjecutarAsync(sesion.CampamentoId, habitacion, cancellationToken);
        return resultado switch
        {
            ResultadoHabitacionCensoQr.Listo listo => EjecucionMid.Ok(listo.Detalle),
            ResultadoHabitacionCensoQr.NoEncontrada => EjecucionMid.Fallo(404, ReglasCenso.HabitacionAjena),
            ResultadoHabitacionCensoQr.Rechazado rechazado => EjecucionMid.Fallo(400, rechazado.Mensaje),
            _ => EjecucionMid.Fallo(400, "No se pudo consultar la habitación.")
        };
    }

    /// <summary>
    /// Guarda la información de censos a partir de un código QR de habitación.
    /// </summary>
    /// <param name="filtro">El filtro con los parámetros de la solicitud.</param>
    /// <param name="sesion">Los datos de la sesión del usuario.</param>
    /// <param name="cancellationToken">El token de cancelación.</param>
    /// <returns>El resultado de la operación de guardado de censos por QR.</returns>
    private async Task<EjecucionMid> GuardarQrAsync(FiltroPeticion filtro, DatosSesion sesion, CancellationToken cancellationToken)
    {
        var habitacion = LecturaPeticion.Texto(filtro, "habitacionId");
        var cantidad = LecturaPeticion.Texto(filtro, "cantidad");
        var turno = LecturaPeticion.Texto(filtro, "turno");
        if (!int.TryParse(habitacion, out var habitacionId) || habitacionId <= 0)
            return EjecucionMid.Fallo(400, "El código QR no contiene una habitación válida.");
        if (!int.TryParse(cantidad, out var camas) || camas < 0)
            return EjecucionMid.Fallo(400, "La cantidad de camas no es válida.");
        if (turno is not ("D" or "N" or "A"))
            return EjecucionMid.Fallo(400, "Seleccione un turno válido.");

        var noche = LecturaPeticion.Texto(filtro, "cantidadNoche");
        var cantidadNoche = 0;
        if (turno == "A" && (!int.TryParse(noche, out cantidadNoche) || cantidadNoche < 0))
            return EjecucionMid.Fallo(400, "La cantidad de camas nocturnas no es válida.");

        var capacidadHabitacion = LecturaPeticion.Entero(filtro, "capacidadHabitacion");
        var detalle = await habitacionQr.EjecutarAsync(sesion.CampamentoId, habitacionId, cancellationToken);
        if (detalle is ResultadoHabitacionCensoQr.Listo listo && listo.Detalle.Capacidad > 0)
            capacidadHabitacion = listo.Detalle.Capacidad;
        else if (capacidadHabitacion <= 0)
            capacidadHabitacion = ReglasCenso.MaxCamasAbsoluto;

        var camasDia = turno == "N" ? 0 : camas;
        var camasNoche = turno == "D" ? 0 : (turno == "N" ? camas : cantidadNoche);
        var mensajeCapacidad = ReglasCenso.ValidarOcupacionCamas(capacidadHabitacion, turno, camasDia, camasNoche);
        if (mensajeCapacidad is not null)
            return EjecucionMid.Fallo(400, mensajeCapacidad);

        var filas = new List<FilaGuardarCensoDto>
        {
            new(string.Empty, habitacionId, camas.ToString(), turno == "A" ? "D" : turno)
        };
        if (turno == "A")
            filas.Add(new FilaGuardarCensoDto(string.Empty, habitacionId, cantidadNoche.ToString(), "N"));

        var fecha = LecturaPeticion.Fecha(LecturaPeticion.Texto(filtro, "fecha"));
        if (fecha is null)
            return EjecucionMid.Fallo(400, "Debe ingresar la fecha de censo.");

        return await GuardarListaAsync(sesion, fecha.Value, filas, cancellationToken);
    }

    private async Task<EjecucionMid> GuardarListaAsync(DatosSesion sesion, DateTime fecha, IReadOnlyList<FilaGuardarCensoDto> filas, CancellationToken cancellationToken)
    {
        var resultado = await guardar.EjecutarAsync(
            new SolicitudGuardarCensos(sesion.UsuarioId, sesion.EmpresaMandanteId, sesion.CampamentoId, fecha, filas), cancellationToken);
        return resultado switch
        {
            ResultadoGuardadoCenso.Guardado => EjecucionMid.Ok(new { listo = true }),
            ResultadoGuardadoCenso.Rechazado rechazado => EjecucionMid.Fallo(400, rechazado.Mensaje),
            _ => EjecucionMid.Fallo(400, "No se pudo guardar el censo.")
        };
    }
    /// <summary>
    /// Lee las filas de censos desde el filtro de la solicitud.
    /// </summary>
    /// <param name="filtro">El filtro con los parámetros de la solicitud.</param>
    /// <returns>La lista de filas de censos leídas del filtro.</returns>
    private static List<FilaGuardarCensoDto> LeerFilas(FiltroPeticion filtro)
    {
        var lista = LecturaPeticion.Lista(filtro, "filas");
        if (lista is null)
            return new List<FilaGuardarCensoDto>();

        var filas = new List<FilaGuardarCensoDto>();
        foreach (var item in lista.Value.EnumerateArray())
        {
            filas.Add(new FilaGuardarCensoDto(
                Texto(item, "id"),
                Entero(item, "habitacionId"),
                Texto(item, "cantidad"),
                Texto(item, "turno")));
        }

        return filas;
    }

    private static string? Texto(JsonElement item, string nombre)
    {
        if (!item.TryGetProperty(nombre, out var valor) || valor.ValueKind is JsonValueKind.Null or JsonValueKind.Undefined)
            return null;

        return valor.ValueKind == JsonValueKind.String ? valor.GetString() : valor.ToString();
    }

    private static int Entero(JsonElement item, string nombre) =>
        item.TryGetProperty(nombre, out var valor) && valor.TryGetInt32(out var numero) ? numero : 0;

    private static AccionApi Accion(string opcion, string etiqueta, string procedimiento, string descripcion) => new()
    {
        Id = opcion,
        Opcion = opcion,
        Etiqueta = etiqueta,
        Mid = Ruta,
        Procedimiento = procedimiento,
        Descripcion = descripcion
    };
}
