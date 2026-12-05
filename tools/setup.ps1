$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$root = Split-Path $PSScriptRoot -Parent
$ver = '4.7.2-stable'
$archiveSha256 = '731980f9608d61333e5baf54a2ef17210acc7a538446c0cb9969f002aca1e953'
$dir = Join-Path $PSScriptRoot 'godot'
$exe = Join-Path $dir "Godot_v${ver}_win64_console.exe"
if (-not (Test-Path $exe)) {
    New-Item -ItemType Directory -Force $dir | Out-Null
    $zip = Join-Path $dir 'godot.zip'
    $url = "https://github.com/godotengine/godot/releases/download/$ver/Godot_v${ver}_win64.exe.zip"
    Write-Host "Downloading Godot $ver (86 MB)..."
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    Invoke-WebRequest $url -OutFile $zip -UseBasicParsing
    if ((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ne $archiveSha256) {
        throw "The downloaded Godot archive does not match the SHA-256 for $ver"
    }
    Expand-Archive $zip $dir -Force
    Remove-Item $zip
}
Write-Host 'Importing the project...'
# Twice: the first pass registers script classes, the second imports everything that needs them.
foreach ($i in 1, 2) {
    $p = Start-Process $exe -ArgumentList '--headless', '--path', "`"$root`"", '--import' -Wait -NoNewWindow -PassThru
    # The first pass may stop early while script classes are still missing; the second must succeed.
    if ($i -eq 2 -and $p.ExitCode -ne 0) { throw "Godot import failed with exit code $($p.ExitCode)" }
}
if (-not (Test-Path (Join-Path $root '.godot\global_script_class_cache.cfg'))) { throw 'Import did not finish' }
