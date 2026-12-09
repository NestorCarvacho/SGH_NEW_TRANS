using SGH.Application.Configuracion;

namespace SGH.Web.Configuracion;

public static class ExtensionesAlmacenSecretos
{
    public static void ValidarSecretosObligatorios(this WebApplication app)
    {
        var entorno = app.Environment;
        if (entorno.IsEnvironment("Testing"))
            return;

        var cadena = app.Configuration.GetConnectionString("Hoteldb");
        if (string.IsNullOrWhiteSpace(cadena)
            || cadena.Contains("SERVIDOR_QA", StringComparison.OrdinalIgnoreCase)
            || cadena.Contains("USUARIO", StringComparison.OrdinalIgnoreCase)
            || cadena.Contains("CLAVE", StringComparison.Ordinal))
        {
            var mensaje =
                "Configure ConnectionStrings:Hoteldb en SGH.Web/appsettings.json con el servidor real de HOTELDB " +
                $"antes de publicar (o {CatalogoSecretos.VariableEntornoCadenaHoteldb} en el servidor).";

            if (entorno.IsProduction() || entorno.IsStaging())
                throw new InvalidOperationException(mensaje);

            app.Logger.LogWarning(mensaje);
            return;
        }

        app.Logger.LogInformation(
            "Cadena HOTELDB cargada — {Resumen}",
            EnmascaramientoSecretos.EnmascararCadenaConexion(ResumirCadenaConexion(cadena)));
    }

    private static string ResumirCadenaConexion(string cadena)
    {
        string? servidor = null;
        string? baseDatos = null;
        foreach (var parte in cadena.Split(';', StringSplitOptions.RemoveEmptyEntries))
        {
            var kv = parte.Split('=', 2);
            if (kv.Length != 2)
                continue;
            var clave = kv[0].Trim();
            var valor = kv[1].Trim();
            if (clave.Equals("Server", StringComparison.OrdinalIgnoreCase)
                || clave.Equals("Data Source", StringComparison.OrdinalIgnoreCase))
                servidor = valor;
            if (clave.Equals("Database", StringComparison.OrdinalIgnoreCase)
                || clave.Equals("Initial Catalog", StringComparison.OrdinalIgnoreCase))
                baseDatos = valor;
        }

        return $"DataSource={servidor ?? "?"};InitialCatalog={baseDatos ?? "?"}";
    }
}