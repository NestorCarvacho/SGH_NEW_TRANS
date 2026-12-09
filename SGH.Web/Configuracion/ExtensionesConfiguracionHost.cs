using Microsoft.Extensions.Configuration.Json;

namespace SGH.Web.Configuracion;

public static class ExtensionesConfiguracionHost
{
    /// <summary>
    /// Una sola configuración versionada/publicable: <c>appsettings.json</c>.
    /// No carga <c>appsettings.Development.json</c> ni <c>appsettings.Production.json</c>.
    /// Variables de entorno (p. ej. <c>ConnectionStrings__Hoteldb</c>) siguen disponibles.
    /// </summary>
    public static WebApplicationBuilder UsarSoloAppsettingsPrincipal(this WebApplicationBuilder builder)
    {
        for (var i = builder.Configuration.Sources.Count - 1; i >= 0; i--)
        {
            if (builder.Configuration.Sources[i] is JsonConfigurationSource { Path: { } path }
                && path.StartsWith("appsettings.", StringComparison.OrdinalIgnoreCase)
                && !path.Equals("appsettings.json", StringComparison.OrdinalIgnoreCase))
            {
                builder.Configuration.Sources.RemoveAt(i);
            }
        }

        return builder;
    }
}