using SGH.Domain.Solicitud;

namespace SGH.Tests.Solicitud;

public sealed class ReglasSolicitudHabitacionTests
{
    [Theory]
    [InlineData("M", "M", true)]
    [InlineData("F", "F", true)]
    [InlineData("M", "F", false)]
    [InlineData("F", "M", false)]
    [InlineData("M", "MIXTO", true)]
    [InlineData("F", "MIXTO", true)]
    [InlineData("O", "MIXTO", true)]
    [InlineData("O", "M", false)]
    [InlineData(null, "M", false)]
    [InlineData("", "MIXTO", false)]
    public void SexoCompatiblePasajero(string? genero, string sexoHabitacion, bool esperado) =>
        Assert.Equal(esperado, ReglasSolicitudHabitacion.SexoCompatiblePasajero(genero, sexoHabitacion));
}