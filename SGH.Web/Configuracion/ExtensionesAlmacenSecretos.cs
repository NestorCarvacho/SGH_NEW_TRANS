using Microsoft.Data.SqlClient;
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

        app.Logger.LogInformation(
            "Ambiente ASP.NET Core: {Ambiente} (archivo esperado: appsettings.{Ambiente}.json)",
            entorno.EnvironmentName,
            entorno.EnvironmentName);

        var cadena = app.Configuration.GetConnectionString("Hoteldb");
        if (string.IsNullOrWhiteSpace(cadena))
        {
            var mensaje =
                $"Falta ConnectionStrings:Hoteldb para ambiente '{entorno.EnvironmentName}'. " +
                $"Edite appsettings.{entorno.EnvironmentName}.json en el sitio (copie desde appsettings.{entorno.EnvironmentName}.example.json) " +
                $"o defina {CatalogoSecretos.VariableEntornoCadenaHoteldb}.";

            if (entorno.IsProduction() || entorno.IsStaging())
                throw new InvalidOperationException(mensaje);

            app.Logger.LogWarning(mensaje);
            return;
        }

        var resumen = ResumirCadenaConexion(cadena);
        app.Logger.LogInformation(
            "Cadena HOTELDB cargada — {Resumen}",
            EnmascaramientoSecretos.EnmascararCadenaConexion(resumen));
    }

    private static string ResumirCadenaConexion(string cadena)
    {
        try
        {
            var builder = new SqlConnectionStringBuilder(cadena);
            return $"DataSource={builder.DataSource};InitialCatalog={builder.InitialCatalog};IntegratedSecurity={builder.IntegratedSecurity}";
        }
        catch
        {
            return cadena;
        }
    }
}