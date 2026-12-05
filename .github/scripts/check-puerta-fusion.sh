#!/usr/bin/env bash
# La puerta de fusión no puede ver código de la rama, ni el código de la rama ver el token (Sebastián, 27/11):
# 1. ningún workflow salvo auto-merge.yml y ci.yml nombra secretos, de ninguna forma (secrets.X, secrets[...],
#    toJSON(secrets), secrets: inherit): GitHub sólo borra de la memoria del runner los que el workflow no nombra.
#    ci.yml sólo nombra secrets.MARCAS_PATRON, y sólo en el job marcas (Sebastián, 05/12: el patrón de marcas no
#    se escribe en el repo; no es una credencial);
# 2. auto-merge.yml sólo nombra AUTOMERGE_TOKEN, y sólo en un job con "environment: automerge" (el entorno
#    restringido a master donde vive el secreto), y MARCAS_PATRON, sólo en los jobs decidir y fusionar;
# 3. auto-merge.yml no usa acciones (ningún uses:) ni descarga o ejecuta código: ni git, ni curl, ni
#    intérpretes, ni gh run / gh pr checkout / gh repo / gh workflow / gh release;
# 4. siguen en auto-merge.yml las líneas que hacen de puerta (ficheros sensibles, lista completa, versión
#    mayor, SHA, rebase), y ci.yml tiene bloque permissions.
# 5. en ci.yml, sólo publish y comprobar-nuget piden id-token o usan el entorno nuget (restringido a master: la
#    política de nuget.org lo exige), los dos con "environment: nuget" y sin checkout; nada de id-token ni
#    write-all a nivel del fichero; y ningún checkout deja credenciales (persist-credentials: false).
# ci.yml sí pide escritura en publish, que sólo corre en master. Lo que impide que una rama lo cambie y se
# fusione sola es que .github/** no se fusiona solo; y aunque lo cambie, sin el entorno nuget.org no da clave.
# Es una lista negra: protege contra descuidos, no es una garantía.
# Las líneas de comentario no cuentan. Uso: check-puerta-fusion.sh <carpeta de workflows>. Sale con 1 si algo falla.
set -uo pipefail
dir="${1:?carpeta de workflows}"
am="$dir/auto-merge.yml"; ci="$dir/ci.yml"
mal=0
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
lineas="$tmp/lineas"
falla() { echo "::error::Puerta de fusión: $1"; mal=1; }
# Copia sin las líneas de comentario. Se busca en el fichero y no en una tubería: con pipefail,
# "grep -q" cierra la tubería al encontrar y la tubería sale en error aunque haya coincidencia.
codigo() { local c="$tmp/$(basename "$1").codigo"; grep -vE '^[[:space:]]*#' "$1" > "$c"; echo "$c"; }

[ -f "$am" ] && [ -f "$ci" ] || { echo "::error::Faltan auto-merge.yml o ci.yml en $dir."; exit 2; }

for f in "$dir"/*.yml "$dir"/*.yaml; do
  [ -f "$f" ] || continue
  [ "$f" = "$am" ] || [ "$f" = "$ci" ] && continue
  grep -qiw 'secrets' "$(codigo "$f")" && falla "$(basename "$f") nombra secretos; sólo pueden auto-merge.yml y ci.yml."
done

amc=$(codigo "$am"); cic=$(codigo "$ci")
todas=$(grep -oiw 'secrets' "$amc" | wc -l)
token=$(grep -o 'secrets\.AUTOMERGE_TOKEN\b' "$amc" | wc -l)
patron=$(grep -o 'secrets\.MARCAS_PATRON\b' "$amc" | wc -l)
[ "$token" -ge 1 ] && [ "$todas" = "$((token + patron))" ] \
  || falla "auto-merge.yml sólo puede nombrar AUTOMERGE_TOKEN y MARCAS_PATRON, como secrets.X ($todas menciones de secrets, $token del token, $patron del patrón)."
todas=$(grep -oiw 'secrets' "$cic" | wc -l)
patron=$(grep -o 'secrets\.MARCAS_PATRON\b' "$cic" | wc -l)
[ "$todas" = "$patron" ] || falla "ci.yml sólo puede nombrar MARCAS_PATRON, como secrets.MARCAS_PATRON ($todas menciones de secrets)."
# El job marcas toma el patrón del secreto en sus dos pasos (commits y ficheros), y la ci no fija el SHA-256: con
# MARCAS_SHA256 en la ci, check-marcas.sh aceptaría cualquier patrón.
[ "$patron" -ge 2 ] || falla "ci.yml no toma MARCAS_PATRON del secreto en los dos pasos del job marcas."
grep -q 'MARCAS_SHA256' "$cic" && falla "ci.yml fija MARCAS_SHA256: el SHA-256 sólo lo fijan check-marcas.sh y auto-merge.yml."
grep -qE '(^|[^A-Za-z0-9_])MARCAS_PATRON=' "$(dirname "$0")/check-marcas.sh" && falla "check-marcas.sh asigna MARCAS_PATRON."

# Sin anclas ni alias de YAML: con ellos, un env del job marcas o de decidir se copiaría a otro job sin nombrar
# el secreto, y las reglas de arriba no lo verían.
grep -nE '(:[[:space:]]+|^[[:space:]]*-[[:space:]]+)[&*][A-Za-z0-9_-]+[[:space:]]*$|<<:' "$amc" "$cic" | sed 's/^/  /' > "$lineas"
[ -s "$lineas" ] && { cat "$lineas"; falla "anclas o alias de YAML en auto-merge.yml o ci.yml (líneas de arriba)."; }

# MARCAS_PATRON, sólo en los jobs que miran marcas: marcas en ci.yml; decidir y fusionar en auto-merge.yml.
enjob() { awk -v permitidos="$2" '
  BEGIN { n = split(permitidos, p, " "); for (i = 1; i <= n; i++) ok[p[i]] = 1 }
  /^jobs:/ { enjobs = 1; next }
  enjobs && /^  [A-Za-z0-9_-]+:[[:space:]]*$/ { job = $1; sub(":", "", job); next }
  /MARCAS_PATRON/ && /secrets/ && !(enjobs && (job in ok)) { print NR": "$0 }' "$1"; }
{ enjob "$cic" "marcas"; enjob "$amc" "decidir fusionar"; } > "$lineas"
[ -s "$lineas" ] && { sed 's/^/  /' "$lineas"; falla "MARCAS_PATRON fuera de los jobs que miran marcas (líneas de arriba)."; }

# Cada job que nombra el token tiene "environment: automerge", y ningún otro job declara entorno.
awk '
  /^jobs:/ { enjobs = 1; next }
  enjobs && /^  [A-Za-z0-9_-]+:[[:space:]]*$/ { job = $1; sub(":", "", job); next }
  enjobs && /^    environment:[[:space:]]*automerge[[:space:]]*$/ { conentorno[job] = 1; next }
  enjobs && /environment:/ { print "el job " job " declara otro entorno o con otra forma: " $0 }
  enjobs && /secrets\.AUTOMERGE_TOKEN/ { contoken[job] = 1 }
  END {
    for (j in contoken) if (!(j in conentorno)) print "el job " j " usa AUTOMERGE_TOKEN sin environment: automerge"
    for (j in conentorno) if (!(j in contoken)) print "el job " j " tiene environment: automerge y no usa el token"
  }' "$amc" > "$lineas"
[ -s "$lineas" ] && { sed 's/^/  /' "$lineas"; falla "auto-merge.yml: el token sólo en el job con environment: automerge (líneas de arriba)."; }

grep -nwE 'uses|git|curl|wget|eval|exec|npm|npx|node|yarn|pnpm|bash|sh|zsh|python|python3|perl|ruby|make|source|docker|dotnet' "$amc" \
  | sed 's/^/  /' > "$lineas"
grep -nE '(^|[[:space:]])\./|(^|[[:space:];&|])\.[[:space:]]+[^[:space:]]|gh[[:space:]]+(run|repo|workflow|release|extension|gist)\b|gh[[:space:]]+pr[[:space:]]+(checkout|diff)\b|/contents/|/tarball|/zipball|/artifacts|/git/|graphql|GITHUB_ENV|GITHUB_PATH|BASH_ENV|\$SHELL|system\(' "$amc" \
  | sed 's/^/  /' >> "$lineas"
[ -s "$lineas" ] && { cat "$lineas"; falla "auto-merge.yml usa acciones o descarga o ejecuta código (líneas de arriba)."; }

# Nada nombra secretos fuera de los jobs (un env: global los daría a todos), y nada se salta un fallo.
awk '/^jobs:/ { exit } /secrets/ { print NR": "$0 }' "$amc" > "$lineas"
[ -s "$lineas" ] && { sed 's/^/  /' "$lineas"; falla "auto-merge.yml nombra el secreto fuera de los jobs (líneas de arriba)."; }
grep -q 'continue-on-error' "$amc" && falla "auto-merge.yml usa continue-on-error: un paso en rojo saldría en verde."

grep -qE '^permissions:' "$cic" || falla "ci.yml no tiene bloque permissions: (cogería los permisos por defecto del repo)."

# Publicación: id-token y el entorno nuget sólo en publish y comprobar-nuget, los dos con el entorno y sin
# checkout; nada de id-token ni write-all a nivel del fichero; checkouts sin credenciales.
awk '
  function nuget(j) { return j == "publish" || j == "comprobar-nuget" }
  /^jobs:/ { enjobs = 1; next }
  !enjobs && /id-token|write-all/ { print "permisos del fichero: " $0 }
  enjobs && /^  [A-Za-z0-9_-]+:[[:space:]]*$/ { job = $1; sub(":", "", job); next }
  enjobs && /write-all/ { print "el job " job " pide write-all" }
  enjobs && /id-token/ && !nuget(job) { print "el job " job " pide id-token" }
  enjobs && /environment:/ && !nuget(job) { print "el job " job " declara un entorno: " $0 }
  enjobs && nuget(job) && /^    environment:[[:space:]]*nuget[[:space:]]*$/ { entorno[job] = 1 }
  enjobs && nuget(job) && /actions\/checkout/ { print "el job " job " hace checkout" }
  enjobs && nuget(job) { visto[job] = 1 }
  /actions\/checkout@/ { pendiente = NR }
  pendiente && /persist-credentials:[[:space:]]*false/ && NR - pendiente <= 3 { pendiente = 0 }
  pendiente && NR - pendiente > 3 { print "checkout sin persist-credentials: false en la línea " pendiente; pendiente = 0 }
  END {
    if (pendiente) print "checkout sin persist-credentials: false en la línea " pendiente
    if (!("publish" in visto)) print "no hay job publish"
    for (j in visto) if (!(j in entorno)) print "el job " j " no tiene environment: nuget"
  }' "$cic" > "$lineas"
[ -s "$lineas" ] && { sed 's/^/  /' "$lineas"; falla "ci.yml: publicación o checkouts fuera de la norma (líneas de arriba)."; }

# Las líneas de auto-merge.yml que hacen de puerta tienen que seguir ahí.
for linea in \
  'merge_method=rebase -f sha="$SHA_CI"' \
  '.changed_files' \
  'any(test("^\\.github/|(^|/)nuget\\.config$"; "i"))' \
  'no "el PR #$numero toca .github/** o nuget.config' \
  'no "no se pudo leer la lista completa de ficheros' \
  'no "el PR #$numero cambia la versión mayor' \
  'no "el PR #$numero cambia MSBuild más allá de la versión' \
  '.status != "modified" or .patch == null' \
  'repos/$REPO/pulls/$numero/files' \
  'props=docs/props/Pack.Build.props'; do
  grep -qF -- "$linea" "$amc" || falla "auto-merge.yml ya no tiene la línea de la puerta: $linea"
done


# 6. auto-merge.yml mira las marcas de herramientas con el mismo patrón que check-marcas.sh (Sebastián, 04/12):
#    al decidir (título, descripción y todos los commits) y otra vez justo antes de fusionar (título y descripción).
#    El patrón llega en el secreto MARCAS_PATRON y no se escribe en el repo (Sebastián, 05/12): los dos fijan su
#    SHA-256, que tiene que ser el mismo, y ninguno lo asigna a mano.
hash=$(grep -E '^MARCAS_SHA256="\$\{MARCAS_SHA256:-[0-9a-f]{64}\}"$' "$(dirname "$0")/check-marcas.sh" | grep -oE '[0-9a-f]{64}')
[ -n "$hash" ] || falla "no encuentro el SHA-256 del patrón en check-marcas.sh."
[ "$(grep -cE "^      MARCAS_SHA256: $hash$" "$amc")" = "2" ] || falla "auto-merge.yml no fija en decidir y fusionar el SHA-256 del patrón de check-marcas.sh."
[ "$(grep -c 'MARCAS_SHA256:' "$amc")" = "2" ] || falla "auto-merge.yml fija el SHA-256 del patrón más de dos veces."
[ "$(grep -cF -- 'marcas="${MARCAS_PATRON:-}"' "$amc")" = "2" ] || falla "auto-merge.yml no toma las marcas del secreto MARCAS_PATRON al decidir y antes de fusionar."
[ "$(grep -c 'marcas=' "$amc")" = "2" ] || falla "auto-merge.yml asigna las marcas de otra forma."
grep -qE "^[[:space:]]*MARCAS=" "$(dirname "$0")/check-marcas.sh" && falla "check-marcas.sh asigna el patrón a mano."
[ "$(grep -c 'El secreto MARCAS_PATRON no es el esperado' "$amc")" = "2" ] || falla "auto-merge.yml no comprueba el SHA-256 del secreto al decidir y antes de fusionar."
grep -qF -- 'no "no se pudo leer la lista completa de commits' "$amc" || falla "auto-merge.yml ya no comprueba que lee todos los commits del PR."
grep -qF -- 'lleva ahora una marca de herramientas' "$amc" || falla "auto-merge.yml ya no vuelve a mirar las marcas antes de fusionar."
grep -qF -- '[ "$rc" = 1 ] || no "el PR #$numero lleva una marca de herramientas' "$amc" || falla "auto-merge.yml ya no rechaza los PR con marcas."
grep -qE '^      JOBS_EN_VERDE:.*\bmarcas\b' "$amc" || falla "auto-merge.yml no exige el job marcas en verde (JOBS_EN_VERDE)."
grep -qE '^  marcas:' "$cic" || falla "ci.yml no tiene el job marcas."

[ "$mal" = 0 ] && echo "Puerta de fusión: separada del código de la rama, con el token en el entorno automerge; publicación sólo con el entorno nuget."
exit "$mal"
