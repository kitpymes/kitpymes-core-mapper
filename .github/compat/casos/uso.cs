// Quien usa la librería, compilado contra v1.cs. Un método por caso.
using L;

public static class Uso
{
    public static void M01() => M01MetodoQuitado.M();
    public static void M02() => M02MetodoInterno.M();
    public static void M03() => M03TipoInterno.M();
    public static void M04() => new M04SetAInit().P = 1;
    public static void M05() => M05StaticAInstancia.M();
    public static void M06() => M06Usa.M(null);
    public static void M07() => new Implementa07().M();
    public static void M08() => _ = new Hereda08();
    public static void M09() => _ = new M09Excepcion("x");
    public static void M10() => new M10MetodoEnExcepcion().M();
    public static void M11() => _ = new M11ConstructorDeLaBase("x");
    public static void M12() => _ = new Hereda12();
    public static void M13() => M13Restriccion.M<string>();
    public static void M14() => new M14CampoQuitado().C = 1;
    public static void M15() => De15("x");
    public static void M16() => M16MetodoGenerico.M("x");
    public static void M17() => M17MetodoProtegido.M();
    public static void M18() => _ = new M18CtorProtegido();
    public static void M19() => M19Anidado.N.M();
    public static void M20() => _ = new M20Abstracta();
    public static void B01() => new B01SubidoABaseGenerica().M(1);
    public static void B02() => new Implementa02().M();
    public static void B03() => new Hereda03().Llama();
    public static void B04() => De04("x");
    public static void B05() => _ = new Hereda05();
    public static void B06() => ((IExtiende06)new Implementa06()).Llama();
    static void De15<T>(T x) => new M15Generico<T>().M(x);
    static void De04<T>(T x) { var a = new B04Generico<T> { P = x }; a.M(x, 1); }
}

class Implementa07 : IM07InterfazCrece { public void M() { } }
class Hereda08 : M08AbstractoNuevo { }
class Hereda05 : B05AbstractaHeredada { }
class Hereda12 : M12Sellada { }
interface IExtiende06 : IB06Protegida { void Llama() => M(); }
class Implementa06 : IExtiende06 { }
class Implementa02 : IB02ConImplementacion { public void M() { } }
class Hereda03 : B03Protegido { public void Llama() => M(); }

public static class Programa
{
    // Con un nombre de caso, lo ejecuta y escribe la excepción que da .NET.
    public static void Main(string[] a)
    {
        try { typeof(Uso).GetMethod(a[0])!.CreateDelegate<System.Action>()(); System.Console.WriteLine("ok"); }
        catch (System.Exception e) { System.Console.WriteLine(e.GetType().Name); }
    }
}
