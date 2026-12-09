<#
.SYNOPSIS
  Levanta y gestiona Odoo + PostgreSQL en local para la versión que toque.

.EXAMPLE
  # Desde la carpeta de un repositorio (detecta la versión con los __manifest__.py)
  C:\ruta\OdooDockerTemplate\odoo.ps1 up

.EXAMPLE
  .\odoo.ps1 up -Version 17 -Addons C:\GitRepos\mi-repo
  .\odoo.ps1 update -Version 17 -Database pruebas -Module mi_modulo

.EXAMPLE
  # Repositorio que es un único módulo (__manifest__.py en la raíz)
  .\odoo.ps1 up -Version 18 -ModuleName school
  .\odoo.ps1 install -Version 18 -ModuleName school -Database pruebas
#>
param(
    [Parameter(Position = 0)]
    [ValidateSet('up', 'down', 'stop', 'restart', 'logs', 'ps', 'shell', 'install', 'update', 'psql', 'destroy', 'help')]
    [string]$Command = 'help',

    [ValidateSet('15', '16', '17', '18', '19', '20')]
    [string]$Version,

    [string]$Addons,
    [string]$Database,
    [string]$Module,

    # Nombre técnico del módulo cuando la carpeta de addons ES un módulo.
    # Si no se indica, se usa el nombre de la carpeta.
    [string]$ModuleName
)

$ErrorActionPreference = 'Stop'
$Root = $PSScriptRoot

function Show-Help {
    Get-Help $PSCommandPath -Detailed | Out-Host
    Write-Host @'
Comandos:
  up        Crea/arranca los contenedores
  down      Para y borra los contenedores (los datos se conservan)
  stop      Para los contenedores
  restart   Reinicia Odoo
  logs      Muestra el log de Odoo en directo
  ps        Estado de los contenedores
  shell     Abre "odoo shell" (-Database)
  install   Instala módulos (-Database -Module a,b)
  update    Actualiza módulos (-Database -Module a,b)
  psql      Abre psql (-Database opcional)
  destroy   Borra contenedores Y DATOS (bases de datos y filestore) de esa versión

Repositorio que es un único módulo (__manifest__.py en la raíz):
  -ModuleName <nombre>  nombre técnico con el que se monta (por defecto, el de la carpeta).
                        install/update lo usan si no se indica -Module.
'@
}

function Find-OdooVersion([string]$Path) {
    $manifests = Get-ChildItem -Path $Path -Filter '__manifest__.py' -Recurse -Depth 2 -ErrorAction SilentlyContinue
    foreach ($m in $manifests) {
        $match = Select-String -Path $m.FullName -Pattern '[''"]version[''"]\s*:\s*[''"](\d{2})\.0\.' | Select-Object -First 1
        if ($match) { return $match.Matches[0].Groups[1].Value }
    }
    return $null
}

if ($Command -eq 'help') { Show-Help; return }

# Carpeta de addons: la indicada, la actual (si no es la plantilla) o ./addons
if (-not $Addons) {
    $current = (Get-Location).Path
    if ($current -eq $Root) { $Addons = Join-Path $Root 'addons' } else { $Addons = $current }
}
$Addons = (Resolve-Path $Addons).Path

if (-not $Version) {
    $Version = Find-OdooVersion $Addons
    if (-not $Version) { throw "No he podido detectar la versión de Odoo en '$Addons'. Indícala con -Version." }
    Write-Host "Versión detectada: $Version.0" -ForegroundColor Cyan
}

$envFile = Join-Path $Root "versions\$Version.env"
if (-not (Test-Path $envFile)) { throw "No existe $envFile" }

$env:ADDONS_PATH = $Addons

# Destino del montaje dentro del contenedor (lo usa docker-compose.yml):
#   - $Addons contiene módulos               -> /mnt/extra-addons
#   - $Addons ES un módulo (__manifest__.py) -> /mnt/extra-addons/<nombre técnico>
# Odoo solo ve módulos en subcarpetas de addons_path, y el nombre técnico es el de la
# carpeta (lo usan los ids XML: school.xxx). Ver "Repositorios que son un único módulo" en el README.
if (Test-Path (Join-Path $Addons '__manifest__.py')) {
    if (-not $ModuleName) {
        $ModuleName = Split-Path $Addons -Leaf
        Write-Host "La carpeta es un módulo: se monta como '$ModuleName' (cámbialo con -ModuleName)." -ForegroundColor Yellow
    }
    $env:ADDONS_TARGET = "/mnt/extra-addons/$ModuleName"
    if (-not $Module) { $Module = $ModuleName }
} else {
    $env:ADDONS_TARGET = '/mnt/extra-addons'
}
$compose = @('compose', '--project-directory', $Root, '-f', (Join-Path $Root 'docker-compose.yml'),
             '--env-file', $envFile, '-p', "odoo$Version")

function Invoke-Compose([string[]]$Arguments) {
    & docker @compose @Arguments
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}

function Assert-Param([string]$Value, [string]$Name) {
    if (-not $Value) { throw "Este comando necesita -$Name" }
}

$port = (Select-String -Path $envFile -Pattern '^ODOO_PORT=(\d+)').Matches[0].Groups[1].Value
$pgPort = (Select-String -Path $envFile -Pattern '^PG_PORT=(\d+)').Matches[0].Groups[1].Value

switch ($Command) {
    'up' {
        Invoke-Compose @('up', '-d')
        Write-Host ""
        Write-Host "Odoo $Version.0 -> http://localhost:$port   (addons: $Addons -> $env:ADDONS_TARGET)" -ForegroundColor Green
        Write-Host "PostgreSQL     -> localhost:$pgPort  usuario/clave: odoo/odoo" -ForegroundColor Green
    }
    'down'    { Invoke-Compose @('down') }
    'stop'    { Invoke-Compose @('stop') }
    'restart' { Invoke-Compose @('restart', 'odoo') }
    'logs'    { Invoke-Compose @('logs', '-f', '--tail', '200', 'odoo') }
    'ps'      { Invoke-Compose @('ps') }
    'shell' {
        Assert-Param $Database 'Database'
        Invoke-Compose @('exec', 'odoo', 'odoo', 'shell', '-d', $Database, '--no-http')
    }
    'install' {
        Assert-Param $Database 'Database'; Assert-Param $Module 'Module'
        Invoke-Compose @('exec', 'odoo', 'odoo', '-d', $Database, '-i', $Module, '--stop-after-init', '--no-http')
    }
    'update' {
        Assert-Param $Database 'Database'; Assert-Param $Module 'Module'
        Invoke-Compose @('exec', 'odoo', 'odoo', '-d', $Database, '-u', $Module, '--stop-after-init', '--no-http')
    }
    'psql' {
        $dbName = if ($Database) { $Database } else { 'postgres' }
        Invoke-Compose @('exec', 'db', 'psql', '-U', 'odoo', '-d', $dbName)
    }
    'destroy' {
        $answer = Read-Host "Se borrarán TODAS las bases de datos y el filestore de Odoo $Version. Escribe '$Version' para confirmar"
        if ($answer -eq $Version) { Invoke-Compose @('down', '-v') } else { Write-Host 'Cancelado.' }
    }
}
