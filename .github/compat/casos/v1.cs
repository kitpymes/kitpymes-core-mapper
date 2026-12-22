// La librería como era. En v2.cs, cada tipo M* cambia algo que rompe al ejecutar a quien se compiló con ésta (uso.cs),
// y cada tipo B* cambia algo que no rompe.
namespace L;

public class M01MetodoQuitado { public static void M() { } }
public class M02MetodoInterno { public static void M() { } }
public class M03TipoInterno { public static void M() { } }
public class M04SetAInit { public int P { get; set; } }
public class M05StaticAInstancia { public static void M() { } }
public class M06ClaseAStruct { }
public static class M06Usa { public static void M(M06ClaseAStruct? a) { } }
public interface IM07InterfazCrece { void M(); }
public abstract class M08AbstractoNuevo { }
public class M09Excepcion : System.Exception { public M09Excepcion(string s) { } public M09Excepcion(int i) { } }
public class M10MetodoEnExcepcion : System.Exception { public void M() { } }
public class M11Base { public M11Base(string s) { } }
public class M11ConstructorDeLaBase : M11Base { public M11ConstructorDeLaBase(string s) : base(s) { } }
public class M12Sellada { }
public class M13Restriccion { public static void M<X>() { } }
public class M14CampoQuitado { public int C; }
public class M15Generico<X> { public void M(X x) { } }
public class M16MetodoGenerico { public static void M<X>(X x) { } }
public class M17MetodoProtegido { public static void M() { } }
public class M18CtorProtegido { }
public class M19Anidado { public class N { public static void M() { } } }
public class M20Abstracta { }

public class B01Base<X> { }
public class B01SubidoABaseGenerica : B01Base<int> { public void M(int i) { } }
public interface IB02ConImplementacion { void M(); }
public class B03Protegido { protected void M() { } }
public class B05AbstractaHeredada { }
public class B04Generico<X> { public X? P { get; set; } public void M<Y>(X x, Y y) { } }
public interface IB06Protegida { protected int M() => 1; }
