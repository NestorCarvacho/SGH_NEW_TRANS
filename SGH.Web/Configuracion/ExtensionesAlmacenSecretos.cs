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
        if (!CadenaHoteldbLista(cadena))
        {
            var mensaje =
                "Configure ConnectionStrings:Hoteldb con servidor, base y autenticación (Trusted_Connection o Password/Pwd) " +
                $"en appsettings.json local sin commitear la clave, o la variable {CatalogoSecretos.VariableEntornoCadenaHoteldb} con la cadena completa.";

            throw new InvalidOperationException(mensaje);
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

    private static bool CadenaHoteldbLista(string? cadena)
    {
        if (string.IsNullOrWhiteSpace(cadena))
            return false;

        if (cadena.Contains("SERVIDOR_QA", StringComparison.OrdinalIgnoreCase)
            || cadena.Contains("USUARIO", StringComparison.OrdinalIgnoreCase)
            || cadena.Contains("USUARIO_SQL", StringComparison.OrdinalIgnoreCase))
            return false;

        if (UsaAutenticacionIntegrada(cadena))
            return true;

        return TienePasswordSqlConfigurado(cadena);
    }

    private static bool UsaAutenticacionIntegrada(string cadena)
    {
        foreach (var parte in cadena.Split(';', StringSplitOptions.RemoveEmptyEntries))
        {
            var kv = parte.Split('=', 2);
            if (kv.Length != 2)
                continue;
            var clave = kv[0].Trim();
            var valor = kv[1].Trim();
            if (clave.Equals("Trusted_Connection", StringComparison.OrdinalIgnoreCase)
                && valor.Equals("True", StringComparison.OrdinalIgnoreCase))
                return true;
            if (clave.Equals("Integrated Security", StringComparison.OrdinalIgnoreCase)
                && (valor.Equals("True", StringComparison.OrdinalIgnoreCase)
                    || valor.Equals("SSPI", StringComparison.OrdinalIgnoreCase)))
                return true;
        }

        return false;
    }

    private static bool TienePasswordSqlConfigurado(string cadena)
    {
        foreach (var parte in cadena.Split(';', StringSplitOptions.RemoveEmptyEntries))
        {
            var kv = parte.Split('=', 2);
            if (kv.Length != 2)
                continue;
            var clave = kv[0].Trim();
            if (!clave.Equals("Password", StringComparison.OrdinalIgnoreCase)
                && !clave.Equals("Pwd", StringComparison.OrdinalIgnoreCase))
                continue;

            var valor = kv[1].Trim();
            if (string.IsNullOrEmpty(valor) || valor.Equals("CLAVE", StringComparison.Ordinal))
                return false;

            return true;
        }

        return false;
    }
}