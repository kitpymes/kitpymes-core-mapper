#!/usr/bin/env bash
# Ninguna marca de herramientas en los textos de un PR ni en el repo (Sebastián, 04/12 y 05/12): ni en el título, ni
# en la descripción, ni en los mensajes de commit ni sus autores, ni en los ficheros del repo ni en sus nombres.
# El patrón no está escrito en ningún repo público (Sebastián, 05/12): llega en el secreto MARCAS_PATRON, y aquí sólo
# está su SHA-256, para saber que el secreto es el bueno sin escribirlo. Sin secreto, con otro distinto o con una
# expresión regular que no compila, falla: nunca da verde sin haber mirado.
# Estricta a propósito: cualquier aparición, también dentro de otra palabra. Si bloquea algo legítimo, se reescribe.
# Nunca imprime el texto ni el patrón: sólo números de línea o nombres de fichero.
# Uso: check-marcas.sh <origen>   lee el texto de la entrada estándar;
#      check-marcas.sh --repo      mira los ficheros del repo de la carpeta actual (git ls-files), nombres y contenido.
# Sale con 1 si encuentra una marca o si no puede comprobarlo.
set -uo pipefail
MARCAS_SHA256="${MARCAS_SHA256:-5191ac416f703f3bdcf1ec1b9c6f9d84af3c6062a671b94edd8d6edb92ab62a2}"
falla() { echo "::error::$1"; exit 1; }

[ -n "${MARCAS_PATRON:-}" ] || falla "Falta el secreto MARCAS_PATRON: sin patrón no se comprueba nada."
[ "$(printf '%s' "$MARCAS_PATRON" | sha256sum | cut -d' ' -f1)" = "$MARCAS_SHA256" ] \
  || falla "El secreto MARCAS_PATRON no es el esperado (su SHA-256 no coincide)."
rc=0; grep -E -- "$MARCAS_PATRON" < /dev/null > /dev/null 2>&1 || rc=$?
[ "$rc" = 1 ] || falla "MARCAS_PATRON no es una expresión regular válida."

if [ "${1:-}" = "--repo" ]; then
  encontrados=""; n=0
  while IFS= read -r -d '' f; do
    n=$((n + 1))
    rc=0; printf '%s\n' "$f" | grep -qiE -- "$MARCAS_PATRON" || rc=$?
    [ "$rc" -le 1 ] || falla "No se pudo comprobar el nombre del fichero número $n."
    if [ "$rc" = 0 ]; then encontrados+=" (nombre del fichero número $n)"; continue; fi
    # Un enlace simbólico guarda en git su destino: se mira el destino, no lo que apunta.
    if [ -L "$f" ]; then
      destino=$(readlink -- "$f") || falla "No se pudo leer el enlace número $n."
      rc=0; printf '%s\n' "$destino" | grep -qiE -- "$MARCAS_PATRON" || rc=$?
      [ "$rc" -le 1 ] || falla "No se pudo comprobar el enlace número $n."
      [ "$rc" = 0 ] && encontrados+=" (destino del enlace número $n)"
      continue
    fi
    [ -f "$f" ] || continue
    rc=0; grep -qaiE -- "$MARCAS_PATRON" "$f" || rc=$?
    [ "$rc" -le 1 ] || falla "No se pudo leer $f."
    [ "$rc" = 0 ] && encontrados+=" $f"
  done < <(git ls-files -z)
  [ "$n" -gt 0 ] || falla "git ls-files no da ningún fichero: no se ha mirado nada."
  [ -z "$encontrados" ] || falla "Marca de herramientas en el repo:$encontrados. Quítala."
  echo "Sin marcas en los $n ficheros del repo."
  exit 0
fi

origen="${1:-entrada}"
texto=$(mktemp); trap 'rm -f "$texto"' EXIT
cat > "$texto"
rc=0; lineas=$(grep -naiE -- "$MARCAS_PATRON" "$texto" | cut -d: -f1 | tr '\n' ' ') || rc=$?
# Con pipefail, rc es el de la última orden que falla de la tubería: grep (2) si no pudo leer.
[ "$rc" -le 1 ] || falla "No se pudo comprobar $origen."
[ -z "$lineas" ] || falla "Marca de herramientas en $origen (líneas $lineas). Quítala: ni commits ni PR pueden llevarla."
echo "Sin marcas en $origen."
