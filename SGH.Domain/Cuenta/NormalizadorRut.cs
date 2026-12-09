namespace SGH.Domain.Cuenta;

public static class NormalizadorRut
{
    /// <summary>
    /// Igual que el login legado respecto del guion (solo se quita el primero) y además
    /// se eliminan puntos, porque en HOTELDB el RUT suele guardarse como <c>188516319</c>.
    /// </summary>
    public static string Normalizar(string? valor)
    {
        if (string.IsNullOrWhiteSpace(valor))
            return string.Empty;

        var texto = valor.Trim();
        var guion = texto.IndexOf('-');
        if (guion >= 0)
            texto = texto.Remove(guion, 1);

        return texto.Replace(".", string.Empty, StringComparison.Ordinal);
    }
}