namespace L;

public class M01MetodoQuitado { }
public class M02MetodoInterno { internal static void M() { } }
class M03TipoInterno { public static void M() { } }
public class M04SetAInit { public int P { get; init; } }
public class M05StaticAInstancia { public void M() { } }
public struct M06ClaseAStruct { }
public static class M06Usa { public static void M(M06ClaseAStruct a) { } }
public interface IM07InterfazCrece { void M(); void N(); }
public abstract class M08AbstractoNuevo { public abstract void N(); }
public class M09Excepcion : System.Exception { public M09Excepcion(int i) { } }
public class M10MetodoEnExcepcion : System.Exception { }
public class M11Base { public M11Base(string s) { } }
public class M11ConstructorDeLaBase : M11Base { public M11ConstructorDeLaBase() : base("") { } }
public sealed class M12Sellada { }
public class M13Restriccion { public static void M<X>() where X : struct { } }
public class M14CampoQuitado { }
public class M15Generico<X> { }
public class M16MetodoGenerico { }
public class M17MetodoProtegido { protected static void M() { } }
public class M18CtorProtegido { protected M18CtorProtegido() { } }
public class M19Anidado { protected class N { public static void M() { } } }
public abstract class M20Abstracta { public M20Abstracta() { } }

public class B01Base<X> { public void M(X i) { } }
public class B01SubidoABaseGenerica : B01Base<int> { }
public interface IB02ConImplementacion { void M(); void N() { } }
public abstract class B05AbstractaHeredada { public B05AbstractaHeredada() { } }
public class B03Protegido { protected internal void M() { } }
public class B04Generico<X> { public X? P { get; set; } public void M<Y>(X x, Y y) { } public void Nuevo() { } }
public interface IB06Protegida { protected int M() => 1; void Nuevo() { } }
