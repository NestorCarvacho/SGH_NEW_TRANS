using SGH.Domain.Habitacion;

namespace SGH.Domain.Solicitud;

/// <summary>RN-03: compatibilidad género pasajero ↔ sexo de habitación (asignación manual y automática).</summary>
public static class ReglasSolicitudHabitacion
{
    public const string SinGenero =
        "El pasajero no tiene género registrado. Cárguelo desde la planilla o edite el usuario antes de asignar.";
    public const string PrefijoIncompatible =
        "No hay habitación compatible con el género del pasajero";

    /// <summary>Indica si el pasajero puede ocupar una cama en la habitación según su género.</summary>
    public static bool SexoCompatiblePasajero(string? generoPasajero, string? sexoHabitacion)
    {
        var pasajero = NormalizarGeneroPasajero(generoPasajero);
        if (pasajero is null)
            return false;
        var habitacion = ReglasHabitacion.NormalizarCodigoSexo(sexoHabitacion);
        if (pasajero is "O" or "MIXTO")
            return habitacion == "MIXTO";
        if (habitacion == "MIXTO")
            return pasajero is "M" or "F";
        return habitacion == pasajero;
    }

  public static string? MensajeAsignacionIncompatible(
        string? generoPasajero, string? sexoHabitacion, string? nombreOIdentificadorPasajero)
    {
        if (NormalizarGeneroPasajero(generoPasajero) is null)
            return SinGenero;
        if (SexoCompatiblePasajero(generoPasajero, sexoHabitacion))
            return null;
        var referencia = string.IsNullOrWhiteSpace(nombreOIdentificadorPasajero)
            ? "seleccionado"
            : nombreOIdentificadorPasajero.Trim();
        return $"{PrefijoIncompatible} {referencia}.";
    }

    private static string? NormalizarGeneroPasajero(string? genero)
    {
        if (string.IsNullOrWhiteSpace(genero))
            return null;
        var codigo = ReglasHabitacion.NormalizarCodigoSexo(genero);
        return codigo switch
        {
            "M" or "F" => codigo,
            "O" or "MIXTO" => "O",
            _ => null
        };
    }
}