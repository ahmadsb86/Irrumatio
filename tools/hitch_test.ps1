# How long does the game stop when something shows up for the first time?
# Runs the exported game (tools\export.ps1) the way a friend's first launch goes: a new
# copy of the exe (the graphics driver keeps its own cache for each), an empty user
# folder, so no shaders kept from before. Prints the worst frame for each thing
# (tests/hitch_test.gd). Numbers in a window; close other games first.
# Usage:  powershell -ExecutionPolicy Bypass -File tools\hitch_test.ps1 [-Again] [-Renderer gl_compatibility] [-Fast | -Middle]
#   -Again  a second launch with the first one's shaders still there, to compare
#   -Fast, -Middle   with those graphics picked in the settings

param([switch]$Again, [switch]$Fast, [switch]$Middle, [string]$Renderer = "", [int]$Port = 9871, [string]$Resolution = "1920x1080", [string]$GpuIndex = "")

$project = Split-Path -Parent $PSScriptRoot
$exe = Join-Path $project "build\Irrumatio\Irrumatio.exe"
if (-not (Test-Path $exe)) { Write-Host "Run tools\export.ps1 first." -ForegroundColor Red; exit 2 }
$folder = Join-Path $env:TEMP "irrumatio-hitch"
$name = "Irrumatio-" + [guid]::NewGuid().ToString("N").Substring(0, 8) + ".exe"
if (Test-Path $folder) { Remove-Item $folder -Recurse -Force }
New-Item -ItemType Directory -Force (Join-Path $folder "appdata") | Out-Null
if ($Fast -or $Middle) {
    $look = if ($Fast) { 2 } else { 1 }
    # What Settings.next_look writes.
    $user = Join-Path $folder "appdata\Godot\app_userdata\Irrumatio"
    New-Item -ItemType Directory -Force $user | Out-Null
    [IO.File]::WriteAllText("$user\settings.cfg", "[game]`n`nlook=$look`nvsync=false`n")
    [IO.File]::WriteAllText("$user\renderer.cfg", "[rendering]`n`nrenderer/rendering_method=`"mobile`"`nrendering_device/driver.windows=`"d3d12`"`n")
}
$copy = Join-Path $folder $name
Copy-Item $exe $copy

$gameArgs = @("--position", "0,0", "--resolution", $Resolution)
if ($Renderer) { $gameArgs += @("--rendering-method", $Renderer) }
if ($GpuIndex) { $gameArgs += @("--gpu-index", $GpuIndex) }
$gameArgs += @("--", "--host", "--port=$Port", "--hitch-test")
$appdata = $env:APPDATA
$env:APPDATA = Join-Path $folder "appdata"
try {
    foreach ($run in $(if ($Again) { @("first launch", "second launch") } else { @("first launch") })) {
        $log = Join-Path $folder "log.txt"
        Write-Host "== $run" -ForegroundColor Cyan
        $p = Start-Process $copy -ArgumentList $gameArgs -PassThru -RedirectStandardOutput $log -RedirectStandardError "$log.err"
        if (-not $p.WaitForExit(180000)) { $p.Kill() }
        Get-Content $log, "$log.err" | Select-String "^\[hitch\]|SCRIPT ERROR|^ERROR|Vulkan|OpenGL|D3D12" | ForEach-Object { $_.Line }
    }
}
finally { $env:APPDATA = $appdata }
