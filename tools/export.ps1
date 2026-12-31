# Makes the Windows build to send to friends: build\Irrumatio.zip, one exe inside.
# The export's settings are in export_presets.cfg. Run tools\verify.ps1 first.
# Usage:  powershell -ExecutionPolicy Bypass -File tools\export.ps1

$project = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot "find_engine.ps1")
$godot = Find-Exporter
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
# Summer 1.0 downloads the export templates (`summer export build` once), but its own export
# program looks for them one folder deeper.
$templates = Join-Path (Split-Path -Parent $godot) "export_templates"
if (Test-Path (Join-Path $templates "windows_release_x86_64.exe")) {
    $version = ((& $godot --version | Out-String).Trim() -split "\.")[0..4] -join "."
    $wanted = Join-Path $templates $version
    if (-not (Test-Path (Join-Path $wanted "windows_release_x86_64.exe"))) {
        New-Item -ItemType Directory -Force $wanted | Out-Null
        Copy-Item (Join-Path $templates "windows_*.exe") $wanted
    }
}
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
