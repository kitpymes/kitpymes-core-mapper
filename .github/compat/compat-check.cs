// Comprueba que cada ensamblado Kitpymes.* de una carpeta funciona con los demás Kitpymes.* de esa carpeta. Los carga y
// deja que sea .NET quien resuelva cada tipo y cada miembro que usan de los otros, con sus mismas reglas: lo que aquí
// no se resuelve es un MissingMethodException, MissingFieldException, MethodAccessException o TypeLoadException al
// ejecutar. No ejecuta código de las librerías.
// No ve: cambios de comportamiento o del valor de una constante, una interfaz que un tipo deja de implementar, un tipo
// que deja de cumplir la restricción de un genérico que no es de otra librería Kitpymes, ni la propiedad de un atributo.
// Tampoco un miembro que pasa a protegido si quien lo usa no hereda y otra clase de su mismo ensamblado, sí.
// La monta comun.sh en una carpeta temporal. Uso: compat-check <carpeta> [prefijo]. Sale con 1 si falta algo, con 2 si no hay nada que comprobar.
using System.Reflection;
using System.Reflection.Emit;
using System.Reflection.Metadata;
using System.Reflection.Metadata.Ecma335;
using System.Reflection.PortableExecutable;
using System.Runtime.CompilerServices;
using System.Runtime.Loader;

var dir = Path.GetFullPath(args.Length > 0 ? args[0] : throw new ArgumentException("Falta la carpeta."));
var prefix = args.Length > 1 ? args[1] : "Kitpymes.";
const BindingFlags Todo = BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Static | BindingFlags.Instance | BindingFlags.DeclaredOnly;

var ficheros = Directory.GetFiles(dir, prefix + "*.dll").OrderBy(x => x, StringComparer.Ordinal).ToList();
if (ficheros.Count < 2) { Console.Error.WriteLine($"Sólo {ficheros.Count} ensamblados {prefix}* en {dir}: no hay nada que comprobar."); return 2; }

// Lo que no está en el framework se busca en la carpeta, sin mirar la versión pedida (como con una redirección).
AssemblyLoadContext.Default.Resolving += (ctx, n) =>
{
    var f = Path.Combine(dir, n.Name + ".dll");
    return File.Exists(f) ? ctx.LoadFromAssemblyPath(f) : null;
};

var unByte = new Dictionary<byte, OpCode>();
var dosBytes = new Dictionary<byte, OpCode>();
foreach (var f in typeof(OpCodes).GetFields(BindingFlags.Public | BindingFlags.Static))
{
    var op = (OpCode)f.GetValue(null)!;
    if (op.Size == 1) unByte[(byte)op.Value] = op; else dosBytes[(byte)(op.Value & 0xFF)] = op;
}

int fallos = 0, refs = 0;
// La base de cada tipo que no se puede cargar, por ensamblado: ya está avisado y no se repite como falta de acceso.
var basesRotas = new HashSet<(string Ensamblado, string Base)>();
var cargados = ficheros.Select(f => AssemblyLoadContext.Default.LoadFromAssemblyPath(f)).ToList();
foreach (var asm in cargados)
{
    var nombre = asm.GetName().Name!;
    var modulo = asm.ManifestModule;
    using var pe = new PEReader(File.OpenRead(asm.Location));
    var r = pe.GetMetadataReader();
    var vistos = new HashSet<string>();
    void Falta(string s) { if (vistos.Add(s)) { fallos++; Console.WriteLine($"::error::{nombre}: {s}"); } }

    var tiposRotos = new HashSet<TypeDefinitionHandle>();
    // 1. Los tipos propios se pueden cargar: base sellada, miembro abstracto o de interfaz sin implementar.
    foreach (var h in r.TypeDefinitions)
    {
        if (MetadataTokens.GetRowNumber(h) == 1) continue; // <Module>
        try { _ = modulo.ResolveType(MetadataTokens.GetToken(h)).GetMembers(Todo); }
        catch (Exception e) when (EsDeCarga(e)) { tiposRotos.Add(h); basesRotas.Add((nombre, Nombres.Padre(r, r.GetTypeDefinition(h).BaseType).Tipo)); Falta($"no se puede cargar el tipo {Nombres.Tipo(r, h)}: {Causa(e)}"); }
    }

    // 2. Los tipos que usa de los otros existen y se ven desde aquí.
    var tiposMalos = new HashSet<EntityHandle>();
    foreach (var h in r.TypeReferences)
    {
        var (destino, tipo) = Nombres.TipoReferido(r, h);
        if (!EsNuestro(destino)) continue;
        refs++;
        try
        {
            if (!SeVe(modulo.ResolveType(MetadataTokens.GetToken(h)), asm)) { tiposMalos.Add(h); Falta($"el tipo {tipo} ya no es accesible en {Version(destino!)}"); }
        }
        catch (FileNotFoundException) { tiposMalos.Add(h); Falta($"falta el ensamblado {destino} (tipo {tipo})"); }
        catch (Exception e) when (EsDeCarga(e)) { tiposMalos.Add(h); Falta($"falta el tipo {tipo} en {Version(destino!)}"); }
    }

    // 3. Los miembros. Un miembro de un genérico se resuelve en el contexto del método que lo usa: se lee su IL.
    var usos = new Dictionary<int, (Type[]? T, Type[]? M)>();
    var creados = new HashSet<int>(); // constructores llamados con new
    foreach (var h in r.MethodDefinitions)
    {
        if (tiposRotos.Contains(r.GetMethodDefinition(h).GetDeclaringType())) continue; // ya avisado como tipo
        MethodBase m;
        try { m = modulo.ResolveMethod(MetadataTokens.GetToken(h))!; }
        catch (Exception e) when (EsDeCarga(e)) { Falta($"no se puede cargar un método de {Nombres.Tipo(r, r.GetMethodDefinition(h).GetDeclaringType())}: {Causa(e)}"); continue; }
        var rva = r.GetMethodDefinition(h).RelativeVirtualAddress;
        if (rva == 0) continue;
        var ctx = (m.DeclaringType!.IsGenericType ? m.DeclaringType.GetGenericArguments() : null, m.IsGenericMethod ? m.GetGenericArguments() : null);
        foreach (var (op, token) in Tokens(pe.GetMethodBody(rva).GetILBytes()!))
        {
            usos.TryAdd(token, ctx);
            if (op == OpCodes.Newobj) creados.Add(token);
        }
    }
    var miembrosMalos = new HashSet<EntityHandle>();
    // Primero lo que se llama con argumentos genéricos (MethodSpec): da contexto a su método y comprueba las restricciones.
    foreach (var (token, ctx) in usos.Where(u => u.Key >> 24 == 0x2B).ToList())
        usos.TryAdd(MetadataTokens.GetToken(r.GetMethodSpecification((MethodSpecificationHandle)MetadataTokens.EntityHandle(token)).Method), ctx);
    foreach (var h in r.MemberReferences)
    {
        var mr = r.GetMemberReference(h);
        var (destino, tipo) = Nombres.Padre(r, mr.Parent);
        if (!EsNuestro(destino)) continue;
        refs++;
        if (tiposMalos.Contains(Nombres.TipoDelPadre(r, mr.Parent))) { miembrosMalos.Add(h); continue; } // ya avisado como tipo
        var clase = mr.GetKind() == MemberReferenceKind.Method ? "el método" : "el campo";
        var texto = $"{clase} {tipo}.{r.GetString(mr.Name)} {Nombres.Firma(mr)}";
        var token = MetadataTokens.GetToken(h);
        var (t, m) = usos.GetValueOrDefault(token);
        try
        {
            var miembro = modulo.ResolveMember(token, t, m)!;
            if (!MiembroSeVe(miembro, asm)) { miembrosMalos.Add(h); Falta($"ya no es accesible {texto} en {Version(destino!)}"); }
            else if (creados.Contains(token) && miembro.DeclaringType!.IsAbstract) Falta($"ya no se puede crear {tipo}, que es abstracta en {Version(destino!)}");
        }
        catch (Exception e) when (EsDeCarga(e) || e is ArgumentException or BadImageFormatException) { miembrosMalos.Add(h); Falta($"falta {texto} en {Version(destino!)}{(e is MissingMemberException ? "" : " (" + Causa(e) + ")")}"); }
    }
    foreach (var (token, (t, m)) in usos.Where(u => u.Key >> 24 == 0x2B))
    {
        var metodo = r.GetMethodSpecification((MethodSpecificationHandle)MetadataTokens.EntityHandle(token)).Method;
        if (metodo.Kind != HandleKind.MemberReference || miembrosMalos.Contains(metodo)) continue;
        var mr = r.GetMemberReference((MemberReferenceHandle)metodo);
        var (destino, tipo) = Nombres.Padre(r, mr.Parent);
        if (!EsNuestro(destino)) continue;
        try { _ = modulo.ResolveMethod(token, t, m); }
        catch (Exception e) when (EsDeCarga(e) || e is ArgumentException or System.Security.VerificationException) { Falta($"{tipo}.{r.GetString(mr.Name)} ya no admite esos argumentos genéricos en {Version(destino!)}: {Causa(e)}"); }
    }
}
Console.WriteLine($"{cargados.Count} ensamblados, {refs} referencias entre ellos, {fallos} que no existen.");
foreach (var a in cargados) Console.WriteLine($"  {a.GetName().Name} {a.GetName().Version}");
if (refs == 0 && fallos == 0) { Console.Error.WriteLine("Ninguna referencia entre ensamblados: no se ha comprobado nada."); return 2; }
return fallos == 0 ? 0 : 1;

bool EsNuestro(string? ensamblado) => ensamblado is not null && ensamblado.StartsWith(prefix, StringComparison.OrdinalIgnoreCase);

string Version(string ensamblado) => cargados.FirstOrDefault(a => a.GetName().Name == ensamblado)?.GetName() is { } n ? $"{n.Name} {n.Version}" : ensamblado;

static bool EsDeCarga(Exception e) => e is TypeLoadException or MissingMemberException or FileNotFoundException or FileLoadException;

static string Causa(Exception e) => $"{e.GetType().Name}, {e.Message.ReplaceLineEndings(" ")}";

bool SeVe(Type t, Assembly desde)
{
    if (t.HasElementType) return SeVe(t.GetElementType()!, desde);
    if (t.IsGenericParameter || t.Assembly == desde) return true;
    var amigo = EsAmigo(t.Assembly, desde);
    for (var x = t; x is not null; x = x.DeclaringType)
        if (!(x.IsPublic || x.IsNestedPublic || amigo || ((x.IsNestedFamily || x.IsNestedFamORAssem) && Hereda(desde, x.DeclaringType!)))) return false;
    return true;
}

bool MiembroSeVe(MemberInfo m, Assembly desde)
{
    if (m.Module.Assembly == desde || EsAmigo(m.Module.Assembly, desde)) return true;
    return m switch
    {
        MethodBase b => b.IsPublic || ((b.IsFamily || b.IsFamilyOrAssembly) && Hereda(desde, b.DeclaringType!)),
        FieldInfo f => f.IsPublic || ((f.IsFamily || f.IsFamilyOrAssembly) && Hereda(desde, f.DeclaringType!)),
        _ => true,
    };
}

// Lo protegido sólo lo ve quien hereda: algún tipo del ensamblado que lo usa tiene que heredar del que lo declara.
bool Hereda(Assembly desde, Type declara)
{
    var d = declara.IsGenericType ? declara.GetGenericTypeDefinition() : declara;
    if (basesRotas.Contains((desde.GetName().Name!, d.FullName!))) return true;
    Type?[] tipos;
    try { tipos = desde.GetTypes(); } catch (ReflectionTypeLoadException e) { tipos = e.Types; }
    foreach (var t in tipos)
        for (var b = t?.BaseType; b is not null; b = b.BaseType)
            if ((b.IsGenericType ? b.GetGenericTypeDefinition() : b) == d) return true;
    // Lo protegido de una interfaz lo ven las interfaces que la extienden.
    if (d.IsInterface)
        foreach (var t in tipos)
            if (t?.GetInterfaces().Any(i => (i.IsGenericType ? i.GetGenericTypeDefinition() : i) == d) == true) return true;
    return false;
}

static bool EsAmigo(Assembly de, Assembly desde) => de.GetCustomAttributes<InternalsVisibleToAttribute>()
    .Any(a => string.Equals(a.AssemblyName.Split(',')[0].Trim(), desde.GetName().Name, StringComparison.OrdinalIgnoreCase));

IEnumerable<(OpCode Op, int Token)> Tokens(byte[] il)
{
    for (var i = 0; i < il.Length;)
    {
        var op = il[i] == 0xFE ? dosBytes[il[i + 1]] : unByte[il[i]];
        i += op.Size;
        switch (op.OperandType)
        {
            case OperandType.InlineNone: break;
            case OperandType.ShortInlineBrTarget or OperandType.ShortInlineI or OperandType.ShortInlineVar: i += 1; break;
            case OperandType.InlineVar: i += 2; break;
            case OperandType.InlineI8 or OperandType.InlineR: i += 8; break;
            case OperandType.InlineSwitch: i += 4 + (4 * BitConverter.ToInt32(il, i)); break;
            case OperandType.InlineMethod or OperandType.InlineField or OperandType.InlineType or OperandType.InlineTok:
                yield return (op, BitConverter.ToInt32(il, i));
                i += 4;
                break;
            default: i += 4; break;
        }
    }
}

// Los nombres para los mensajes y para saber a qué ensamblado va cada referencia.
static class Nombres
{
    static readonly Firmas Proveedor = new();

    public static string Firma(MemberReference m)
    {
        if (m.GetKind() == MemberReferenceKind.Field) return m.DecodeFieldSignature(Proveedor, null);
        var s = m.DecodeMethodSignature(Proveedor, null);
        return $"{(s.Header.IsInstance ? "" : "static ")}{s.ReturnType}({string.Join(",", s.ParameterTypes)}){(s.GenericParameterCount > 0 ? "`" + s.GenericParameterCount : "")}";
    }

    public static string Tipo(MetadataReader r, TypeDefinitionHandle h)
    {
        var td = r.GetTypeDefinition(h);
        var n = r.GetString(td.Name);
        if (td.IsNested) return Tipo(r, td.GetDeclaringType()) + "+" + n;
        var ns = r.GetString(td.Namespace);
        return ns.Length > 0 ? ns + "." + n : n;
    }

    public static (string? Ensamblado, string Tipo) TipoReferido(MetadataReader r, TypeReferenceHandle h)
    {
        var tr = r.GetTypeReference(h);
        var n = r.GetString(tr.Name);
        if (tr.ResolutionScope.Kind == HandleKind.TypeReference)
        {
            var (e, fuera) = TipoReferido(r, (TypeReferenceHandle)tr.ResolutionScope);
            return (e, fuera + "+" + n);
        }
        var ns = r.GetString(tr.Namespace);
        var completo = ns.Length > 0 ? ns + "." + n : n;
        return tr.ResolutionScope.Kind == HandleKind.AssemblyReference
            ? (r.GetString(r.GetAssemblyReference((AssemblyReferenceHandle)tr.ResolutionScope).Name), completo)
            : (null, completo);
    }

    // El tipo del que cuelga un miembro; en la instancia de un genérico (Result<T>…), su definición.
    public static EntityHandle TipoDelPadre(MetadataReader r, EntityHandle padre)
    {
        if (padre.Kind != HandleKind.TypeSpecification) return padre;
        var b = r.GetBlobReader(r.GetTypeSpecification((TypeSpecificationHandle)padre).Signature);
        if (b.ReadSignatureTypeCode() != SignatureTypeCode.GenericTypeInstance) return default;
        b.ReadSignatureTypeCode();
        return b.ReadTypeHandle();
    }

    public static (string? Ensamblado, string Tipo) Padre(MetadataReader r, EntityHandle padre)
    {
        var h = TipoDelPadre(r, padre);
        return !h.IsNil && h.Kind == HandleKind.TypeReference ? TipoReferido(r, (TypeReferenceHandle)h) : (null, "");
    }

    sealed class Firmas : ISignatureTypeProvider<string, object?>
    {
        public string GetArrayType(string e, ArrayShape s) => e + "[" + new string(',', s.Rank - 1) + "]";
        public string GetByReferenceType(string e) => e + "&";
        public string GetFunctionPointerType(MethodSignature<string> s) => "fnptr";
        public string GetGenericInstantiation(string g, System.Collections.Immutable.ImmutableArray<string> a) => g + "<" + string.Join(",", a) + ">";
        public string GetGenericMethodParameter(object? c, int i) => "!!" + i;
        public string GetGenericTypeParameter(object? c, int i) => "!" + i;
        public string GetModifiedType(string m, string u, bool req) => req ? $"{u} modreq({m})" : u;
        public string GetPinnedType(string e) => e;
        public string GetPointerType(string e) => e + "*";
        public string GetPrimitiveType(PrimitiveTypeCode c) => "System." + c;
        public string GetSZArrayType(string e) => e + "[]";
        public string GetTypeFromDefinition(MetadataReader r, TypeDefinitionHandle h, byte k) => Tipo(r, h);
        public string GetTypeFromReference(MetadataReader r, TypeReferenceHandle h, byte k) => TipoReferido(r, h).Tipo;
        public string GetTypeFromSpecification(MetadataReader r, object? c, TypeSpecificationHandle h, byte k) => r.GetTypeSpecification(h).DecodeSignature(this, c);
    }
}
