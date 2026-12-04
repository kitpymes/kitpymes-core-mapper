#!/usr/bin/env bash
# Ninguna marca de herramientas en los textos de un PR (Sebastián, 04/12): ni en el título, ni en la descripción, ni en
# los mensajes de commit, ni en sus autores. Lee el texto de la entrada estándar; el argumento dice de dónde viene.
# Sale con 1 si encuentra una marca, y dice en qué línea (sin repetir la línea).
# Estricta a propósito (Sebastián, 04/12: la herramienta no aparece en ningún sitio): cualquier aparición, también dentro
# de otra palabra o de una ruta como una carpeta oculta con su nombre. Si bloquea un PR legítimo, se reescribe el texto.
# La misma expresión está en auto-merge.yml (la puerta no ejecuta scripts); check-puerta-fusion.sh comprueba que coinciden.
set -uo pipefail
MARCAS='(claude|anthropic)'
origen="${1:-entrada}"
texto=$(mktemp); trap 'rm -f "$texto"' EXIT
cat > "$texto"
lineas=$(grep -niE "$MARCAS" "$texto" | cut -d: -f1 | tr '\n' ' ')
if [ -n "$lineas" ]; then
  echo "::error::Marca de herramientas en $origen (líneas $lineas). Quítala: ni commits ni PR pueden llevarla."
  exit 1
fi
echo "Sin marcas en $origen."
