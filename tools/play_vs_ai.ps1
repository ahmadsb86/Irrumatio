# Play against the trained AI.
#   powershell -ExecutionPolicy Bypass -File tools\play_vs_ai.ps1
#   powershell -ExecutionPolicy Bypass -File tools\play_vs_ai.ps1 -Genome training\runs\night1\champions\gen_0100.json
# You host in a normal window; the AI joins as the other player from a hidden
# (headless) copy of the game, through the normal --host / --join networking.
# The AI quits by itself when you close your window.

param(
    [string]$Genome = "training\best.json",
    [int]$Port = 9877
)

$project = Split-Path -Parent $PSScriptRoot
$godot = $env:GODOT
if (-not $godot) {
    $install = Join-Path $env:USERPROFILE ".summer\engine-install.json"
    if (Test-Path $install) { $godot = (Get-Content $install -Raw | ConvertFrom-Json).binary }
}
# Fallbacks: the Summer launcher's usual install folder (this user, then any
# user on this PC), then that folder inside a Store-packaged app's private
# AppData, then Summer.exe on PATH. Summer installed from the Claude desktop
# app lands in Packages\Claude_<id>\LocalCache\Local\SummerEngine: apps see it
# at the usual path, but a normal terminal only sees the Packages one.
$candidates = @(Join-Path $env:LOCALAPPDATA "SummerEngine\current\Summer.exe")
$candidates += @(Get-ChildItem "C:\Users\*\AppData\Local\SummerEngine\current\Summer.exe" -ErrorAction SilentlyContinue |
    ForEach-Object { $_.FullName })
$candidates += @(Get-ChildItem "C:\Users\*\AppData\Local\Packages\*\LocalCache\Local\SummerEngine\current\Summer.exe" -ErrorAction SilentlyContinue |
    ForEach-Object { $_.FullName })
$onPath = Get-Command Summer.exe -ErrorAction SilentlyContinue
if ($onPath) { $candidates += $onPath.Source }
foreach ($c in $candidates) {
    if ((-not $godot -or -not (Test-Path $godot)) -and $c -and (Test-Path $c)) { $godot = $c }
}
if (-not $godot -or -not (Test-Path $godot)) {
    Write-Host "Engine not found. Set `$env:GODOT to Summer.exe or godot.exe." -ForegroundColor Red
    exit 2
}
$genomePath = if ([System.IO.Path]::IsPathRooted($Genome)) { $Genome } else { Join-Path $project $Genome }
if (-not (Test-Path $genomePath)) {
    Write-Host "No AI genome at $genomePath. Train one first: python training\train.py" -ForegroundColor Red
    exit 2
}

Start-Process $godot -ArgumentList @("--path", "`"$project`"", "--", "--host", "--port=$Port")
Start-Sleep -Seconds 3
Start-Process $godot -WindowStyle Hidden -ArgumentList @(
    "--headless", "--path", "`"$project`"", "--", "--join", "--port=$Port", "--ai=`"$genomePath`"", "--ai-wait=0"
)
Write-Host "You are hosting on port $Port; the AI ($Genome) is joining."
