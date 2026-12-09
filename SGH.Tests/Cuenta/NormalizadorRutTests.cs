using SGH.Domain.Cuenta;

namespace SGH.Tests.Cuenta;

public class NormalizadorRutTests
{
    [Theory]
    [InlineData("12.345.678-9", "123456789")]
    [InlineData("12345678-9", "123456789")]
    [InlineData("18851631-9", "188516319")]
    [InlineData(" 188516319 ", "188516319")]
    [InlineData("12.345.678-9-0", "123456789-0")]
    public void QuitaGuionYPuntosParaCoincidirConHoteldB(string entrada, string esperado)
    {
        Assert.Equal(esperado, NormalizadorRut.Normalizar(entrada));
    }
}