#!/usr/bin/env bash
# Lee el umbral de mutación del fichero <fichero> y lo escribe en la salida.
# Falla si no existe, si no es un entero de 1 a 100, o si es más bajo que el de <ref> (la rama
# principal): el umbral sólo puede subir. Si <ref> aún no tiene el fichero, vale cualquiera.
# Uso: check-umbral-mutacion.sh <fichero> <ref>
set -euo pipefail
fichero=$1
ref=$2
valido() { [[ "$1" =~ ^[1-9][0-9]*$ ]] && [ "$1" -le 100 ]; }
if [ ! -f "$fichero" ]; then echo "::error::No existe $fichero con el umbral de mutación." >&2; exit 1; fi
actual=$(tr -d '\r' < "$fichero")
if ! valido "$actual"; then echo "::error::$fichero tiene que ser un entero de 1 a 100 y es '$actual'." >&2; exit 1; fi
# Si la rama base no se pudiera leer (un fetch que falla), no se da por buena cualquier cifra.
if ! git rev-parse --verify -q "$ref^{commit}" > /dev/null; then echo "::error::No existe $ref para comparar el umbral." >&2; exit 1; fi
if base=$(git show "$ref:$fichero" 2> /dev/null); then
  base=$(printf '%s' "$base" | tr -d '\r')
  if ! valido "$base"; then echo "::error::El umbral de $ref no es válido: '$base'." >&2; exit 1; fi
  if [ "$actual" -lt "$base" ]; then echo "::error::El umbral de mutación baja de $base a $actual: sólo puede subir." >&2; exit 1; fi
fi
echo "$actual"
