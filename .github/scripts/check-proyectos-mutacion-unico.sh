#!/usr/bin/env bash
# Librerías que se mutan cuando todas se prueban desde un mismo proyecto de tests (Logger, Mapper), que no siguen
# el esquema Kitpymes.X -> Kitpymes.X.Tests de check-proyectos-mutacion.sh.
# Uso: check-proyectos-mutacion-unico.sh <raíz del repo> <proyecto de tests, relativo a la raíz>
# Saca una librería por línea. Falla si:
#  - el proyecto de tests no existe;
#  - una librería (todo .csproj fuera de tests/ y benchmarks/ que no sea de tests) no está en una ProjectReference
#    directa del proyecto de tests (Stryker sólo muta lo que el de tests referencia) ni en .github/mutacion-sin-tests.txt;
#  - .github/mutacion-sin-tests.txt nombra un proyecto que no existe;
#  - no queda ninguna librería que mutar.
set -euo pipefail

raiz="${1:?falta la raíz del repo}"
tests="${2:?falta el proyecto de tests}"
sin="$raiz/.github/mutacion-sin-tests.txt"

[ -f "$raiz/$tests" ] || { echo "::error::No existe el proyecto de tests $tests." >&2; exit 1; }

todos=$(cd "$raiz" && git ls-files '*.csproj')
excluidos=""
if [ -f "$sin" ]; then
  excluidos=$(grep -v '^[[:space:]]*#' "$sin" | tr -d '\r' | sed '/^[[:space:]]*$/d' || true)
  for e in $excluidos; do
    if ! printf '%s\n' "$todos" | grep -E "(^|/)${e//./\\.}\.csproj$" > /dev/null; then
      echo "::error::.github/mutacion-sin-tests.txt nombra $e, que no es un proyecto del repo." >&2; exit 1
    fi
  done
fi

n=0
while IFS= read -r p; do
  [ -n "$p" ] || continue
  case "$p" in tests/*|*/tests/*|benchmarks/*|*/benchmarks/*) continue ;; esac
  nombre=$(basename "$p" .csproj)
  case "$nombre" in *.Tests|*.Tests.*) continue ;; esac
  if printf '%s\n' $excluidos | grep -Fx "$nombre" > /dev/null; then continue; fi
  if ! grep -E "ProjectReference[^>]*[\\\\/]${nombre//./\\.}\.csproj\"" "$raiz/$tests" > /dev/null; then
    echo "::error::$tests no referencia $nombre: Stryker no la mutaría. Añade la referencia o ponla en .github/mutacion-sin-tests.txt." >&2
    exit 1
  fi
  echo "$nombre"
  n=$((n + 1))
done <<< "$todos"

[ "$n" -gt 0 ] || { echo "::error::No hay ninguna librería que mutar." >&2; exit 1; }
