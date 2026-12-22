#!/usr/bin/env bash
# Casos malos de compat.sh en cada ejecución (regla: una comprobación de la ci se demuestra fallando por su motivo).
# Primero, cada forma de romper que tiene que ver compat-check (casos/): una librería pequeña en dos versiones y quien la
# usa. Después, tres fallos reales con versiones publicadas y fijas. Cada uno tiene que dar exactamente sus fallos.
set -euo pipefail
raiz=$(git rev-parse --show-toplevel)
# shellcheck source=/dev/null
. "$raiz/.github/compat/comun.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

mkdir -p "$tmp/app"
cat > "$tmp/app/nuget.config" <<'NUGET'
<configuration><packageSources><clear /><add key="nuget.org" value="https://api.nuget.org/v3/index.json" /></packageSources></configuration>
NUGET
compilar_herramienta "$raiz" "$tmp/herramienta"

# Los M* de casos/v2.cs rompen y tienen que salir uno a uno; los B* no rompen y no pueden salir.
casos="$raiz/.github/compat/casos"
P='<TargetFramework>net10.0</TargetFramework><Nullable>enable</Nullable><NuGetAudit>false</NuGetAudit>'
for v in v1 v2 uso; do mkdir -p "$tmp/casos/$v"; cp "$casos/$v.cs" "$tmp/casos/$v/"; done
for v in v1 v2; do
  echo "<Project Sdk=\"Microsoft.NET.Sdk\"><PropertyGroup>$P<AssemblyName>Kitpymes.Lib</AssemblyName></PropertyGroup></Project>" > "$tmp/casos/$v/$v.csproj"
done
echo "<Project Sdk=\"Microsoft.NET.Sdk\"><PropertyGroup>$P<OutputType>Exe</OutputType><AssemblyName>Kitpymes.Uso</AssemblyName></PropertyGroup><ItemGroup><ProjectReference Include=\"../v1/v1.csproj\" /></ItemGroup></Project>" > "$tmp/casos/uso/uso.csproj"
dotnet build "$tmp/casos/uso/uso.csproj" -o "$tmp/casos/antes" -nologo -v q || falla "No compilan los casos."
dotnet build "$tmp/casos/v2/v2.csproj" -o "$tmp/casos/v2dll" -nologo -v q || falla "No compila v2."
cp -r "$tmp/casos/antes" "$tmp/casos/despues"
cp "$tmp/casos/v2dll/Kitpymes.Lib.dll" "$tmp/casos/despues/"
comprobar "$tmp/herramienta" "$tmp/casos/antes" "$tmp/antes.txt" || { cat "$tmp/antes.txt"; falla "Contra la versión con la que se compiló no puede faltar nada."; }
rc=0
comprobar "$tmp/herramienta" "$tmp/casos/despues" "$tmp/despues.txt" || rc=$?
sed 's/::error::/(esperado) /' "$tmp/despues.txt"
[ "$rc" -eq 1 ] || falla "Los casos tenían que salir con 1 y salieron con $rc."
malos=$(grep -oP '^public (abstract )?(class|interface) \KI?M[0-9]{2}' "$casos/v1.cs" | tr -d I | sort -u)
[ "$(wc -l <<< "$malos")" -ge 20 ] || falla "No encuentro los casos M* de v1.cs."
for m in $malos; do
  # El caso se ejecuta de verdad: si .NET no falla, no es un caso malo.
  [ "$(dotnet "$tmp/casos/despues/Kitpymes.Uso.dll" "$m" < /dev/null)" != ok ] || falla "$m no falla al ejecutar: no es un caso malo."
  grep -E "^::error::.*(L\.I?$m|(Implementa|Hereda)${m#M}:)" "$tmp/despues.txt" > /dev/null || falla "compat-check no ve el caso $m."
done
buenos=$(grep -oP 'public static void \KB[0-9]{2}' "$casos/uso.cs")
[ -n "$buenos" ] || falla "No encuentro los casos B* de uso.cs."
for b in $buenos; do
  [ "$(dotnet "$tmp/casos/despues/Kitpymes.Uso.dll" "$b" < /dev/null)" = ok ] || falla "$b falla al ejecutar: no es un caso bueno."
done
n=$(grep -c '^::error::' "$tmp/despues.txt" || true)
[ "$n" -eq "$(wc -l <<< "$malos")" ] || falla "Los casos tenían que dar $(wc -l <<< "$malos") fallos y dieron $n: hay un rojo sin motivo."
echo "bien: compat-check ve los $n casos que rompen y no da por malos los que no."

V=Kitpymes.Core.Shared.Extensions.VerifyExtensions

# malo <nombre> <número de fallos> <id=versión>... -- <texto que tiene que nombrar>...
malo() {
  local nombre=$1 esperados=$2 rc=0 n refs=()
  shift 2
  while [ "$1" != -- ]; do refs+=("$1"); shift; done
  shift
  montar_app "$tmp/app" "$nombre" "$tmp/out-$nombre" "${refs[@]}" || falla "No se puede montar el caso malo $nombre."
  comprobar "$tmp/herramienta" "$tmp/out-$nombre" "$tmp/$nombre.txt" || rc=$?
  sed 's/::error::/(esperado) /' "$tmp/$nombre.txt"
  [ "$rc" -eq 1 ] || falla "El caso malo $nombre tenía que salir con 1 y salió con $rc."
  n=$(grep -c '^::error::' "$tmp/$nombre.txt" || true)
  [ "$n" -eq "$esperados" ] || falla "El caso malo $nombre tenía que dar $esperados fallos y dio $n."
  for texto in "$@"; do
    grep -qF "$texto" "$tmp/$nombre.txt" || falla "El caso malo $nombre no nombra: $texto."
  done
  echo "bien: el caso malo $nombre falla por su motivo."
}

# Con todo al día: EntityFramework 2.3.0 y Security 2.7.0 llaman a lo que Shared 3.0.0 quitó. Results va fija en su
# versión nueva; la que entra sola es el caso siguiente.
malo al-dia 3 "Kitpymes.Core.Shared=[3.0.0]" "Kitpymes.Core.EntityFramework=[2.3.0]" "Kitpymes.Core.Security=[2.7.0]" "Kitpymes.Core.Results=[1.2.2]" -- \
  "Kitpymes.Core.EntityFramework: falta el método $V.ToIsNullOrAny" \
  "Kitpymes.Core.Security: falta el método $V.ToIsNullOrAny" \
  "Kitpymes.Core.Security: falta el método $V.ToThrowIfNullOrAny"

# Con las dependencias mínimas: Api 2.2.0 trae Results 1.0.1, que también llama a ToIsNullOrAny.
malo minimas 1 "Kitpymes.Core.Shared=[3.0.0]" "Kitpymes.Core.Api=[2.2.0]" -- \
  "Kitpymes.Core.Results: falta el método $V.ToIsNullOrAny"

# Un paquete solo: Api 2.3.0 traía Logger 2.1.0 entero, y quien subía sólo Logger.Abstractions perdía los tipos que quitó
# la 3.0.0. Con los tres a la vez no se ve.
malo un-paquete 7 "Kitpymes.Core.Api=[2.3.0]" "Kitpymes.Core.Logger.Abstractions=[3.0.0]" -- \
  "Kitpymes.Core.Logger.Serilog: falta el tipo Kitpymes.Core.Logger.Abstractions.ILogger " \
  "Kitpymes.Core.Logger: falta el tipo Kitpymes.Core.Logger.Abstractions.ILoggerService"
