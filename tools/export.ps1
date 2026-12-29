# Makes the Windows build to send to friends: build\Irrumatio.zip, one exe inside.
# The export's settings are in export_presets.cfg. Run tools\verify.ps1 first.
# Usage:  powershell -ExecutionPolicy Bypass -File tools\export.ps1

$project = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot "find_engine.ps1")
$godot = Find-Engine
if (-not $godot) {
    Write-Host "Engine not found. Set `$env:GODOT to Summer.exe or godot.exe." -ForegroundColor Red
    exit 2
}
$build = Join-Path $project "build"
$folder = Join-Path $build "Irrumatio"
$exe = Join-Path $folder "Irrumatio.exe"
$zip = Join-Path $build "Irrumatio.zip"
New-Item -ItemType Directory -Force $folder | Out-Null
New-Item -ItemType File -Force (Join-Path $build ".gdignore") | Out-Null  # the engine must not import it
if (Test-Path $exe) { Remove-Item $exe }
# A second export on top of the first one's cache leaves out some baked shaders, and the
# first launch takes longer. So it starts without it; the engine makes it again.
$cache = Join-Path $project ".godot\exported"
if (Test-Path $cache) { Remove-Item $cache -Recurse -Force }
$log = Join-Path $env:TEMP "irrumatio-export.log"
Start-Process $godot -ArgumentList @("--path", "`"$project`"", "--export-release", "Windows", "`"$exe`"") `
    -Wait -NoNewWindow -RedirectStandardOutput $log -RedirectStandardError "$log.err"
if (-not (Test-Path $exe)) {
    Write-Host "Export failed. Log: $log.err" -ForegroundColor Red
    exit 1
}
Compress-Archive -Path $folder -DestinationPath $zip -Force
Write-Host "Made $zip" -ForegroundColor Green
exit 0
