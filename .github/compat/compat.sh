#!/usr/bin/env bash
# Compatibilidad entre librerías Kitpymes (11/12). Junta los paquetes de esta rama con los publicados de las demás, al
# día y con las dependencias mínimas, y comprueba con compat-check que ninguna DLL Kitpymes usa un tipo o un miembro
# que no exista: lo que falte es un MissingMethodException o un TypeLoadException al ejecutar, que
# compilar no ve (Shared 3.0.0 quitó ToIsNullOrAny y EntityFramework 2.3.0 y Security 2.7.0 dejaron de funcionar).
# No ve cambios de comportamiento ni de valor de una constante, ni lo que dice la cabecera de compat-check.cs. Los
# paquetes de las demás librerías los prueba uno a uno; los de este repo, siempre juntos: no ve que falle subir sólo uno.
set -euo pipefail

# Los 16 paquetes publicados, una librería por línea (los de una línea se publican y se suben juntos). Uno nuevo hay
# que añadirlo aquí: si este repo publica uno que no está, falla.
LIBRERIAS="Kitpymes.Core.Shared
Kitpymes.Core.Results
Kitpymes.Core.Repositories
Kitpymes.Core.Entities
Kitpymes.Core.Logger Kitpymes.Core.Logger.Abstractions Kitpymes.Core.Logger.Serilog
Kitpymes.Core.Validations Kitpymes.Core.Validations.Abstractions Kitpymes.Core.Validations.FluentValidation
Kitpymes.Core.EntityFramework
Kitpymes.Core.Api
Kitpymes.Core.Security
Kitpymes.Core.Mediator Kitpymes.Core.Mediator.Abstractions
Kitpymes.Core.Mapper"
TODOS=$(xargs <<< "$LIBRERIAS")

raiz=$(git rev-parse --show-toplevel)
# shellcheck source=/dev/null
. "$raiz/.github/compat/comun.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# 1. Los paquetes de este repo, los mismos ids que publica (PAQUETES de ci.yml), con una versión que sólo existe aquí:
#    la de la rama con un cuarto número (3.0.0 -> 3.0.0.9999), mayor que la publicada y menor que la siguiente. Una
#    versión previa (3.0.0-preview.1) se prueba como la definitiva: la del ensamblado no lleva el sufijo.
paquetes=$(grep -m1 -oP '^\s*PAQUETES:\s*\K[^#]*' "$raiz/.github/workflows/ci.yml" | xargs || true)
[ -n "$paquetes" ] || falla "No encuentro PAQUETES en ci.yml."
for id in $paquetes; do
  grep -qxF "$id" <(xargs -n1 <<< "$TODOS") || falla "$id no está en la lista de .github/compat/compat.sh: añádelo."
done

primero=${paquetes%% *}
proyecto=$(cd "$raiz" && git ls-files "*/$primero.csproj" "$primero.csproj" | head -1)
[ -n "$proyecto" ] || falla "No encuentro el proyecto de $primero."
base=$(cd "$raiz" && dotnet msbuild "$proyecto" -getProperty:Version -p:Configuration=Release -p:SolutionDir="$raiz/" | tail -1 | tr -d '\r')
[[ "$base" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$ ]] || falla "Versión de $primero no reconocida: '$base'."
version="${base%%-*}.9999"

mkdir -p "$tmp/local"
while IFS= read -r p; do
  case "$p" in tests/*|*/tests/*|benchmarks/*|*/benchmarks/*) continue ;; esac
  case "$(basename "$p" .csproj)" in *.Tests|*.Tests.*|*.Benchmarks) continue ;; esac
  (cd "$raiz" && dotnet pack "$p" -c Release -o "$tmp/local" -p:SolutionDir="$raiz/" -p:Version="$version" -nologo -v q) \
    || falla "No se puede empaquetar $p."
done < <(cd "$raiz" && git ls-files '*.csproj')
for id in $paquetes; do
  [ -f "$tmp/local/$id.$version.nupkg" ] || falla "No se ha empaquetado $id $version."
done

mkdir -p "$tmp/app"
cat > "$tmp/app/nuget.config" <<NUGET
<configuration>
  <packageSources>
    <clear />
    <add key="rama" value="$tmp/local" />
    <add key="nuget.org" value="https://api.nuget.org/v3/index.json" />
  </packageSources>
</configuration>
NUGET
compilar_herramienta "$raiz" "$tmp/herramienta"
propios=()
for id in $paquetes; do propios+=("$id=[$version]"); done
es_propio() { [[ " $paquetes " == *" $1 "* ]]; }

# toca_a_la_rama <salida de compat-check>: algún fallo nombra un paquete de este repo. Un tipo que no se puede cargar no
# dice por culpa de quién: cuenta siempre.
toca_a_la_rama() {
  local id
  grep '^::error::' "$1" > "$tmp/errores.txt"
  if grep -qF 'no se puede cargar' "$tmp/errores.txt"; then return 0; fi
  for id in $paquetes; do if grep -qF "$id" "$tmp/errores.txt"; then return 0; fi; done
  return 1
}

# caso <nombre> <texto> <ids que tiene que ver, con espacios> <id=versión>...: monta la aplicación, exige que
# compat-check vea esos ensamblados (y los de la rama, en su versión) y apunta si falta algo. Sigue con los demás.
fallidos=0
caso() {
  local nombre=$1 texto=$2 ids=$3 id rc=0
  shift 3
  montar_app "$tmp/app" "$nombre" "$tmp/out-$nombre" "$@" || falla "No se puede montar: $texto."
  comprobar "$tmp/herramienta" "$tmp/out-$nombre" "$tmp/$nombre.txt" || rc=$?
  for id in $ids; do
    if es_propio "$id"; then
      grep -qxF "  $id $version" "$tmp/$nombre.txt" || { cat "$tmp/$nombre.txt"; falla "$texto: no se ha comprobado $id $version."; }
    else
      grep -q "^  ${id//./\\.} [0-9]" "$tmp/$nombre.txt" || { cat "$tmp/$nombre.txt"; falla "$texto: no se ha comprobado $id."; }
    fi
  done
  case "$rc" in
    0) echo "bien: $texto. $(grep -m1 ' ensamblados, ' "$tmp/$nombre.txt")" ;;
    1) if [ "$nombre" = todas ] && ! toca_a_la_rama "$tmp/$nombre.txt"; then
         # Un fallo entre otras dos ya publicadas no lo arregla este repo: avisa, sin impedir que salga su parche.
         sed 's/^::error::/::warning::/' "$tmp/$nombre.txt"
         echo "aviso: $texto: el fallo es entre otras librerías ya publicadas (arriba, cuáles)."
       else
         echo "MAL: $texto."; cat "$tmp/$nombre.txt"; fallidos=$((fallidos + 1))
       fi ;;
    # 2: ninguna referencia entre ellos (una librería sin dependencias propias, como Repositories). Sus ensamblados
    # están, comprobado arriba: no hay nada que pueda faltar.
    2) grep -q '^Ninguna referencia entre ensamblados' "$tmp/$nombre.txt" || { cat "$tmp/$nombre.txt"; falla "$texto: compat-check no ha podido comprobar."; }
       echo "bien: $texto. No se usan entre ellos." ;;
    *) cat "$tmp/$nombre.txt"; falla "$texto: compat-check ha salido con $rc." ;;
  esac
}

# 2. Quien lo sube todo: los 16, los de este repo en la versión de la rama y los demás en su última publicada.
refs=()
for id in $TODOS; do
  if es_propio "$id"; then refs+=("$id=[$version]"); else refs+=("$id=*"); fi
done
caso todas "las 16 en su última versión, con las de esta rama" "$TODOS" "${refs[@]}"
grep -q "^$(wc -w <<< "$TODOS") ensamblados," "$tmp/todas.txt" || falla "compat-check no ha visto los 16 ensamblados."

# 3. Quien instala sólo una de las de este repo y ya tiene la última Shared: lo demás entra en la versión mínima que
#    pide (Api 2.2.0 traía Results 1.0.1, que con Shared 3.0.0 falla al ejecutar; con las 16 al día no se ve).
for id in $paquetes; do
  if [ "$id" = Kitpymes.Core.Shared ]; then continue; fi
  caso "minimas-$id" "$id de esta rama con sus dependencias mínimas y la última Shared" "$id Kitpymes.Core.Shared" \
    "$id=[$version]" "Kitpymes.Core.Shared=*"
done

# 4. Quien usa un paquete de los demás y sube los de este repo: cada uno de los otros, al día y solo, con sus
#    dependencias mínimas y los paquetes de la rama. Es lo que rompe una mayor de esta librería. Paquete a paquete y no
#    por librería: quien sube sólo Logger.Abstractions también tiene que funcionar. (Shared, en el caso 3.)
for id in $TODOS; do
  if es_propio "$id" || [ "$id" = Kitpymes.Core.Shared ]; then continue; fi
  caso "otras-$id" "$id, publicada, con sus dependencias mínimas y las de esta rama" "$id $paquetes" "$id=*" "${propios[@]}"
done

[ "$fallidos" -eq 0 ] || falla "$fallidos casos usan algo que no existe (arriba, cuáles): MissingMethodException o TypeLoadException al ejecutar."
echo "Compatibles: los paquetes de esta rama ($paquetes $version), con todas al día y con las dependencias mínimas."
