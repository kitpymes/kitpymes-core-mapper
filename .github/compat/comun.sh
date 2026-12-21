#!/usr/bin/env bash
# Lo que comparten compat.sh y test-compat.sh.
falla() { echo "::error::$*" >&2; exit 1; }

# montar_herramienta <raíz del repo> <carpeta>: el proyecto de compat-check se crea fuera del repo. Dentro, las demás
# comprobaciones de la ci (versión, analizadores, mutación, empaquetado) lo tomarían por una librería más.
montar_herramienta() {
  mkdir -p "$2"
  cp "$1/.github/compat/compat-check.cs" "$2/Program.cs"
  cat > "$2/compat-check.csproj" <<'CSPROJ'
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup><OutputType>Exe</OutputType><TargetFramework>net10.0</TargetFramework><Nullable>enable</Nullable><ImplicitUsings>enable</ImplicitUsings></PropertyGroup>
  <!-- Las librerías se cargan en el proceso de la herramienta: necesita el mismo framework que ellas. -->
  <ItemGroup><FrameworkReference Include="Microsoft.AspNetCore.App" /></ItemGroup>
</Project>
CSPROJ
}

# cabecera_app: lo común de la aplicación que junta los paquetes.
cabecera_app() {
  echo '<Project Sdk="Microsoft.NET.Sdk">'
  echo '  <PropertyGroup><TargetFramework>net10.0</TargetFramework><CopyLocalLockFileAssemblies>true</CopyLocalLockFileAssemblies><NuGetAudit>false</NuGetAudit><NoWarn>$(NoWarn);NU1603;NU1608;NU1701</NoWarn></PropertyGroup>'
  echo '  <ItemGroup><FrameworkReference Include="Microsoft.AspNetCore.App" /></ItemGroup>'
}

# compilar_herramienta <raíz del repo> <carpeta>: deja compat-check compilado una vez; se usa con comprobar.
compilar_herramienta() {
  montar_herramienta "$1" "$2"
  dotnet build "$2/compat-check.csproj" -c Release -o "$2/bin" -nologo -v q || falla "No compila compat-check."
}

# comprobar <carpeta de la herramienta> <carpeta con las DLL> <fichero de salida>: devuelve el código de compat-check.
comprobar() {
  local rc=0
  dotnet "$1/bin/compat-check.dll" "$2" > "$3" 2>&1 < /dev/null || rc=$?
  return "$rc"
}

# montar_app <carpeta con su nuget.config> <nombre> <carpeta de salida> <id=versión>...: una aplicación con sólo esos
# paquetes; lo demás entra en la versión mínima que cada uno pide, como en un proyecto que no lo referencia.
montar_app() {
  local carpeta=$1 nombre=$2 salida=$3 ref
  shift 3
  mkdir -p "$carpeta/$nombre"
  {
    cabecera_app
    echo '  <ItemGroup>'
    for ref in "$@"; do echo "    <PackageReference Include=\"${ref%%=*}\" Version=\"${ref#*=}\" />"; done
    echo '  </ItemGroup>'
    echo '</Project>'
  } > "$carpeta/$nombre/$nombre.csproj"
  dotnet build "$carpeta/$nombre/$nombre.csproj" -c Release -o "$salida" -nologo -v q < /dev/null
}
