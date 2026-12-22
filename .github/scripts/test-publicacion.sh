#!/usr/bin/env bash
# Ejecuta el paso "Comprobar los paquetes" del job publish de ci.yml (el de la rama, tal cual) contra paquetes
# falsos: un gh falso devuelve el Pack.Build.props de cada caso. Los buenos tienen que pasar y los malos fallar,
# y por su motivo. Al final rompe la comprobación en una copia y exige que la prueba lo cace.
# Uso: test-publicacion.sh <carpeta de workflows>. Sale con 1 si algo falla.
set -uo pipefail
dir="${1:?carpeta de workflows}"
ci="$dir/ci.yml"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
mal=0
command -v python3 > /dev/null && command -v unzip > /dev/null || { echo "::error::Faltan python3 o unzip."; exit 2; }

awk '
  /^      - name: Comprobar los paquetes[[:space:]]*$/ { paso = 1; next }
  paso && /^        run: \|/ { dentro = 1; next }
  dentro && /^      - / { exit }
  dentro && /^  [A-Za-z]/ { exit }
  dentro { sub(/^          /, ""); print }' "$ci" > "$tmp/comprobar.sh"
[ -s "$tmp/comprobar.sh" ] || { echo "::error::No encuentro el paso 'Comprobar los paquetes' en ci.yml."; exit 2; }

mkdir -p "$tmp/bin"
cat > "$tmp/bin/gh" << 'FALSO'
#!/usr/bin/env bash
case "$*" in
  *"/contents/docs/props/Pack.Build.props?ref="*) base64 -w0 "$DATOS/Pack.Build.props" ;;
  *) echo "gh falso: no sé hacer '$*'" >&2; exit 99 ;;
esac
FALSO
chmod +x "$tmp/bin/gh"

# paquete <carpeta> <nombre del fichero> <id> <version> [nuspecs]: un .nupkg falso con su .nuspec.
paquete() {
  python3 - "$1/$2" "$3" "$4" "${5:-1}" << 'PY'
import sys, zipfile
ruta, ident, version, n = sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4])
with zipfile.ZipFile(ruta, 'w') as z:
    for i in range(n):
        nombre = f'{ident}.nuspec' if i == 0 else f'Otro{i}.nuspec'
        z.writestr(nombre, f'<?xml version="1.0"?>\n<package><metadata>\n    <id>{ident}</id>\n    <version>{version}</version>\n'
                           f'    <dependencies><dependency id="Otro.Paquete" version="9.9.9" /></dependencies>\n</metadata></package>\n')
    z.writestr('lib/net10.0/x.dll', 'x')
PY
}

n=0
nuevo() {   # carpeta de datos de un caso bueno: Pack.Build.props 2.1.0 y dos paquetes 2.1.0
  n=$((n + 1)); d="$tmp/caso$n"; mkdir -p "$d/paquetes" "$d/temp"
  printf '<Project>\n  <PropertyGroup>\n    <Version>2.1.0</Version>\n  </PropertyGroup>\n</Project>\n' > "$d/Pack.Build.props"
  paquete "$d/paquetes" Kitpymes.Core.Prueba.2.1.0.nupkg Kitpymes.Core.Prueba 2.1.0
  paquete "$d/paquetes" Kitpymes.Core.Prueba.Abstractions.2.1.0.nupkg Kitpymes.Core.Prueba.Abstractions 2.1.0
  echo 'Notas.' > "$d/paquetes/notas.md"
  version=2.1.0
  paquetes_caso=''
}
caso() {   # caso <nombre> <pasa: si|no> [texto del error]
  ( cd "$d" && DATOS="$d" PATH="$tmp/bin:$PATH" VERSION="$version" PAQUETES="${paquetes_caso:-Kitpymes.Core.Prueba Kitpymes.Core.Prueba.Abstractions}" GITHUB_REPOSITORY=kitpymes/prueba GITHUB_SHA=abc RUNNER_TEMP="$d/temp" \
      bash "$tmp/comprobar.sh" ) > "$d/salida.txt" 2>&1
  local codigo=$?
  if [ "$2" = si ] && [ "$codigo" != 0 ]; then
    cat "$d/salida.txt"; echo "::error::Caso '$1': falla y tenía que pasar."; mal=1
  elif [ "$2" = no ] && [ "$codigo" = 0 ]; then
    cat "$d/salida.txt"; echo "::error::Caso '$1': pasa y tenía que fallar."; mal=1
  elif [ "$2" = no ] && ! grep -qF -- "$3" "$d/salida.txt"; then
    cat "$d/salida.txt"; echo "::error::Caso '$1': falla, pero no por '$3'."; mal=1
  else
    echo "Caso '$1': $([ "$2" = si ] && echo pasa || echo "falla por '$3'")."
  fi
}

nuevo; caso 'paquetes buenos' si
nuevo; printf '<Project>\n  <PropertyGroup>\n    <Version>2.1.0</Version>\r\n  </PropertyGroup>\n</Project>\n' > "$d/Pack.Build.props"
       caso 'props con CRLF' si
nuevo; sed -i 's/2\.1\.0/3.0.0-preview.1/' "$d/Pack.Build.props"; version=3.0.0-preview.1; rm "$d"/paquetes/*.nupkg
       paquete "$d/paquetes" Kitpymes.Core.Prueba.3.0.0-preview.1.nupkg Kitpymes.Core.Prueba 3.0.0-preview.1
       paquete "$d/paquetes" Kitpymes.Core.Prueba.Abstractions.3.0.0-preview.1.nupkg Kitpymes.Core.Prueba.Abstractions 3.0.0-preview.1
       caso 'versión previa' si
nuevo; version=2.2.0; caso 'pack dice otra versión' no 'pack dice 2.2.0 y Pack.Build.props 2.1.0'
nuevo; printf '<Project>\n    <Version Condition="true">3.0.0</Version>\n</Project>\n' > "$d/Pack.Build.props"
       caso 'versión con condición' no 'no tiene exactamente una <Version> legible'
nuevo; printf '<Project>\n    <Version>2.1.0</Version>\n    <Version>3.0.0</Version>\n</Project>\n' > "$d/Pack.Build.props"
       caso 'dos versiones' no 'no tiene exactamente una <Version> legible'
nuevo; rm "$d/paquetes/Kitpymes.Core.Prueba.Abstractions.2.1.0.nupkg"
       paquete "$d/paquetes" Kitpymes.Core.Prueba.Abstractions.3.0.0.nupkg Kitpymes.Core.Prueba.Abstractions 3.0.0
       caso 'un paquete con otra versión' no "versión '3.0.0', se esperaba 2.1.0"
nuevo; paquete "$d/paquetes" Newtonsoft.Json.2.1.0.nupkg Newtonsoft.Json 2.1.0
       caso 'un paquete que no es de Kitpymes' no "el paquete 'Newtonsoft.Json' no es de este repo"
nuevo; paquete "$d/paquetes" Kitpymes.Core.Security.2.1.0.nupkg Kitpymes.Core.Security 2.1.0
       caso 'un paquete de otra librería' no "el paquete 'Kitpymes.Core.Security' no es de este repo"
nuevo; rm "$d/paquetes/Kitpymes.Core.Prueba.Abstractions.2.1.0.nupkg"
       caso 'falta un paquete' no 'El paquete Kitpymes.Core.Prueba.Abstractions no está exactamente una vez'

nuevo; paquete "$d/paquetes" Kitpymes.Core.Falso.2.1.0.nupkg Kitpymes.Core.Prueba 2.1.0
       caso 'nombre que no es el del id' no 'no se llama Kitpymes.Core.Prueba.2.1.0.nupkg'
nuevo; paquete "$d/paquetes" Kitpymes.Core.Doble.2.1.0.nupkg Kitpymes.Core.Doble 2.1.0 2
       caso 'dos nuspec' no 'no tiene un único .nuspec (2)'
nuevo; rm "$d"/paquetes/*.nupkg; caso 'sin paquetes' no 'No hay paquetes que publicar'
nuevo; rm "$d/paquetes/notas.md"; caso 'sin notas' no 'Faltan las notas de la versión'

# La prueba tiene que caer si la comprobación se rompe.
if [ -z "${PRUEBA_DE_LA_PRUEBA:-}" ]; then
  romper() {   # romper <nombre> <sed> <caso que tiene que fallar>
    rm -rf "$tmp/roto"; cp -r "$dir" "$tmp/roto"; sed -i "$2" "$tmp/roto/ci.yml"
    if cmp -s "$ci" "$tmp/roto/ci.yml"; then echo "::error::Romper '$1': el sed no cambió nada."; mal=1; return; fi
    if PRUEBA_DE_LA_PRUEBA=1 bash "$0" "$tmp/roto" > "$tmp/roto.txt" 2>&1; then
      echo "::error::Romper '$1': la prueba sigue en verde."; mal=1
    elif ! grep -qF -- "::error::Caso '$3'" "$tmp/roto.txt"; then
      cat "$tmp/roto.txt"; echo "::error::Romper '$1': la prueba falla, pero no por el caso '$3'."; mal=1
    else
      echo "Romper '$1': la prueba lo caza (caso '$3')."
    fi
  }
  romper 'sin mirar el id' 's#\[\[ " \$PAQUETES " == \*" \$id "\* \]\] ||#true ||#' 'un paquete de otra librería'
  romper 'sin mirar que estén todos' 's#\[ "\$(tr .* = 1 \] \\$#true \\#' 'falta un paquete'
  romper 'sin mirar el nuspec' 's#\[ "\$nuspecs" = 1 \] ||#true ||#' 'dos nuspec'
  romper 'sin mirar la versión del paquete' 's#\[ "\$version" = "\$esperada" \] ||#true ||#' 'un paquete con otra versión'
  romper 'sin comparar con pack' 's#\[ "\$esperada" = "\$VERSION" \] ||#true ||#' 'pack dice otra versión'
fi

exit "$mal"
