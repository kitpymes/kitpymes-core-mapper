#!/usr/bin/env bash
# Prueba check-umbral-mutacion.sh en un repo de git temporal: tiene que fallar sin fichero, con un
# valor que no es un entero de 1 a 100, si la rama base no existe y si el umbral baja respecto a ella; y pasar si se
# queda igual, si sube o si la rama base aún no tiene el fichero.
set -u
script="$(cd "$(dirname "$0")" && pwd)/check-umbral-mutacion.sh"
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
cd "$dir" || exit 1
git init -q -b principal
git -c user.name=prueba -c user.email=prueba@localhost commit -q --allow-empty -m inicio
git branch sin-fichero
echo 50 > umbral.txt
git add umbral.txt
git -c user.name=prueba -c user.email=prueba@localhost commit -q -m umbral

fallos=0
espera() { # codigo esperado, contenido (o "-" para borrar el fichero), ref
  local esperado=$1 contenido=$2 ref=$3
  if [ "$contenido" = "-" ]; then rm -f umbral.txt; else printf '%s' "$contenido" > umbral.txt; fi
  bash "$script" umbral.txt "$ref" > /dev/null 2>&1; local real=$?
  [ "$real" -ne 0 ] && real=1
  if [ "$real" -ne "$esperado" ]; then echo "MAL: '$contenido' contra $ref dio $real y se esperaba $esperado"; fallos=1; else echo "bien: '$contenido' contra $ref -> $real"; fi
}

espera 1 - principal
espera 1 "" principal
espera 1 abc principal
espera 1 0 principal
espera 1 101 principal
espera 1 -5 principal
espera 1 "8 0" principal
espera 1 49 principal
espera 0 50 principal
espera 0 $'50\r\n' principal
espera 0 80 principal
espera 0 16 sin-fichero
espera 1 50 no-existe
espera 1 080 principal

# Lo que escribe es el valor, sin espacios.
printf '72\n' > umbral.txt
[ "$(bash "$script" umbral.txt principal)" = "72" ] || { echo "MAL: no escribe el valor"; fallos=1; }

exit $fallos
