#!/usr/bin/env bash
# Prueba check-proyectos-mutacion-unico.sh contra repos falsos: tiene que sacar las librerías buenas y fallar,
# por su motivo, en cada caso malo.
set -uo pipefail
script="$(cd "$(dirname "$0")" && pwd)/check-proyectos-mutacion-unico.sh"
fallos=0
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

repo() {
  local d="$tmp/$1"; rm -rf "$d"; mkdir -p "$d/.github"; git -C "$d" init -q
  shift
  for f in "$@"; do mkdir -p "$d/$(dirname "$f")"; echo '<Project />' > "$d/$f"; done
  echo "$d"
}
refs() { # repo tests.csproj librerías...
  local d=$1 t=$2; shift 2
  { echo '<Project><ItemGroup>'; for l in "$@"; do echo "<ProjectReference Include=\"\$(KitpymesRoot)$l\\$l.csproj\" />"; done; echo '</ItemGroup></Project>'; } > "$d/$t"
}
add() { git -C "$1" add -A > /dev/null; }

bien() { # nombre esperado repo tests
  local salida; salida=$(bash "$script" "$3" "$4" 2>&1); local rc=$?
  if [ $rc -eq 0 ] && [ "$salida" = "$2" ]; then echo "bien: $1"; else echo "MAL: $1 (rc=$rc, salida: $salida)"; fallos=$((fallos + 1)); fi
}
mal() { # nombre motivo repo tests
  local salida; salida=$(bash "$script" "$3" "$4" 2>&1); local rc=$?
  if [ $rc -ne 0 ] && grep -F -- "$2" <<< "$salida" > /dev/null; then echo "bien: $1 falla por su motivo"; else echo "MAL: $1 (rc=$rc, salida: $salida)"; fallos=$((fallos + 1)); fi
}

# Tres librerías probadas desde un solo proyecto (Logger), con un proyecto en tests/ que no cuenta.
d=$(repo logger A.X/A.X.csproj A.Y/A.Y.csproj A.Z/A.Z.csproj A.Z.Tests/A.Z.Tests.csproj tests/Otra.Api.Tests/Otra.Api.Tests.csproj)
refs "$d" A.Z.Tests/A.Z.Tests.csproj A.X A.Y A.Z; add "$d"
bien "tres librerías y un proyecto de tests" $'A.X\nA.Y\nA.Z' "$d" A.Z.Tests/A.Z.Tests.csproj

# Una librería y otro proyecto de tests en tests/, más benchmarks (Mapper).
d=$(repo mapper M/M.csproj M.Tests/M.Tests.csproj tests/M.Tests.Ef/M.Tests.Ef.csproj benchmarks/M.Benchmarks/M.Benchmarks.csproj)
refs "$d" M.Tests/M.Tests.csproj M; add "$d"
bien "una librería con benchmarks y tests aparte" "M" "$d" M.Tests/M.Tests.csproj

# Librería nueva que el proyecto de tests no referencia.
d=$(repo nueva A.X/A.X.csproj A.Nueva/A.Nueva.csproj A.X.Tests/A.X.Tests.csproj)
refs "$d" A.X.Tests/A.X.Tests.csproj A.X; add "$d"
mal "librería sin referencia" "no referencia A.Nueva" "$d" A.X.Tests/A.X.Tests.csproj

# La misma, excluida de forma explícita: pasa.
echo "A.Nueva" > "$d/.github/mutacion-sin-tests.txt"; add "$d"
bien "librería sin referencia excluida" "A.X" "$d" A.X.Tests/A.X.Tests.csproj

# Exclusión de un proyecto que no existe.
echo "A.NoExiste" > "$d/.github/mutacion-sin-tests.txt"; add "$d"
mal "exclusión obsoleta" "nombra A.NoExiste" "$d" A.X.Tests/A.X.Tests.csproj

# Referencia por un nombre que sólo contiene el de la librería (A.XY no es A.X).
d=$(repo parecido A.X/A.X.csproj A.XY/A.XY.csproj A.T.Tests/A.T.Tests.csproj)
refs "$d" A.T.Tests/A.T.Tests.csproj A.XY; add "$d"
mal "referencia a otro proyecto de nombre parecido" "no referencia A.X:" "$d" A.T.Tests/A.T.Tests.csproj

# Sin ninguna librería.
d=$(repo vacio A.Tests/A.Tests.csproj)
refs "$d" A.Tests/A.Tests.csproj; add "$d"
mal "sin librerías" "No hay ninguna librería" "$d" A.Tests/A.Tests.csproj

# Proyecto de tests que no existe.
mal "proyecto de tests inexistente" "No existe el proyecto de tests" "$d" No.Tests/No.Tests.csproj

[ "$fallos" -eq 0 ] || { echo "::error::$fallos casos de check-proyectos-mutacion-unico.sh mal."; exit 1; }
