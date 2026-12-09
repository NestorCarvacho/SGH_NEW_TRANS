using SGH.Application.Configuracion;

namespace SGH.Web.Configuracion;

public static class ExtensionesAlmacenSecretos
{
    /// <summary>
    /// Comprueba que HOTELDB esté configurada en <c>appsettings</c> (o variable estándar
    /// <c>ConnectionStrings__Hoteldb</c>). No se cargan User Secrets ni <c>secrets.json</c>.
    /// </summary>
    public static void ValidarSecretosObligatorios(this WebApplication app)
    {
        var entorno = app.Environment;
        if (entorno.IsEnvironment("Testing"))
            return;

        var cadena = app.Configuration.GetConnectionString("Hoteldb");
        if (string.IsNullOrWhiteSpace(cadena))
        {
            var mensaje =
                "Falta ConnectionStrings:Hoteldb. Configúrela en appsettings.json o " +
                $"appsettings.{entorno.EnvironmentName}.json del sitio publicado " +
                $"(o {CatalogoSecretos.VariableEntornoCadenaHoteldb}).";

            if (entorno.IsProduction() || entorno.IsStaging())
                throw new InvalidOperationException(mensaje);

            app.Logger.LogWarning(mensaje);
        }
        else
        {
            app.Logger.LogInformation(
                "Cadena HOTELDB cargada ({Cadena})",
                EnmascaramientoSecretos.EnmascararCadenaConexion(cadena));
        }
    }
}