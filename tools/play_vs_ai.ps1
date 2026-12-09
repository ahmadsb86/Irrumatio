# Play against the trained bot (ai/policy.json, from python -m rl.export).
#   powershell -ExecutionPolicy Bypass -File tools\play_vs_ai.ps1
# Starts the game windowed as the host (you), then a headless second game that
# joins it and lets the bot play that player. Close your window to end; the
# bot's game quits when the host goes away.
#   -NoHost       you already host in the editor or a game: only start the bot
#   -Port N       port to host / join on (default 9999, the menu's default)
#   -Policy PATH  another exported policy (res:// or absolute path)

param(
    [switch]$NoHost,
    [int]$Port = 9999,
    [string]$Policy = "res://ai/policy.json"
)

$project = Split-Path -Parent $PSScriptRoot
$godot = $env:GODOT
if (-not $godot) {
    $install = Join-Path $env:USERPROFILE ".summer\engine-install.json"
    if (Test-Path $install) { $godot = (Get-Content $install -Raw | ConvertFrom-Json).binary }
}
if (-not $godot -or -not (Test-Path $godot)) {
    Write-Host "Engine not found. Set `$env:GODOT to Summer.exe or godot.exe." -ForegroundColor Red
    exit 2
}

if (-not $NoHost) {
    $hostProc = Start-Process $godot -ArgumentList @("--path", "`"$project`"", "--", "--host", "--port=$Port") -PassThru
    Start-Sleep -Seconds 3
}
$log = Join-Path $env:TEMP "irrumatio-ai.log"
$bot = Start-Process $godot -ArgumentList @("--headless", "--path", "`"$project`"", "--", "--join", "--port=$Port", "--ai=$Policy") `
    -RedirectStandardOutput $log -RedirectStandardError "$log.err" -PassThru -NoNewWindow
Write-Host "Bot joining on port $Port (log: $log)."
if (-not $NoHost) {
    $hostProc.WaitForExit()
    if (-not $bot.HasExited) { $bot.Kill() }
    Write-Host "Game closed; bot stopped."
}
