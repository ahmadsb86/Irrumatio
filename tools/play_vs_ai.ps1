# Play against the trained bot (ai/free_policy.json, from python -m rl.free.fexport).
#   powershell -ExecutionPolicy Bypass -File tools\play_vs_ai.ps1
# Starts the game windowed as the host (you), then a headless second game that
# joins it and lets the bot play that player. Close your window to end; the
# bot's game quits when the host goes away.
#   -NoHost       you already host in the editor or a game: only start the bot
#   -Port N       port to host / join on (default 9999, the menu's default)
#   -Policy PATH  another exported policy (res:// or absolute path), e.g. the old
#                 macro bot: -Policy res://ai/macro_policy.json
#   -Bots N       how many bots join against you (1 to 3; default 1): 1v2, 1v3
#   -Vision       (macro bot only) also open the first bot's view in the browser: a top-down map of
#                 what it knows (python -m rl.viz --live; needs Python)

param(
    [switch]$NoHost,
    [int]$Port = 9999,
    [string]$Policy = "res://ai/free_policy.json",
    [ValidateRange(1, 3)][int]$Bots = 1,
    [switch]$Vision
)

$project = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot "find_engine.ps1")
$godot = Find-Engine
if (-not $godot -or -not (Test-Path $godot)) {
    Write-Host "Engine not found. Set `$env:GODOT to Summer.exe or godot.exe." -ForegroundColor Red
    exit 2
}

if (-not $NoHost) {
    $hostProc = Start-Process $godot -ArgumentList @("--path", "`"$project`"", "--", "--host", "--port=$Port") -PassThru
    Start-Sleep -Seconds 3
}
$botProcs = @()
$visionFile = Join-Path $project "runs\live_vision.json"
if ($Vision) {
    New-Item -ItemType Directory -Force (Split-Path -Parent $visionFile) | Out-Null
    Set-Content -Path $visionFile -Value "{}" -Encoding ascii
    $viewer = Start-Process python -ArgumentList @("-m", "rl.viz", "--live", "--state", "`"$visionFile`"") `
        -WorkingDirectory $project -PassThru
}
for ($i = 1; $i -le $Bots; $i++) {
    $log = Join-Path $env:TEMP ("irrumatio-ai" + $(if ($i -gt 1) { "-$i" } else { "" }) + ".log")
    $botArgs = @("--headless", "--path", "`"$project`"", "--", "--join", "--port=$Port", "--ai=$Policy")
    if ($Vision -and $i -eq 1) { $botArgs += "--ai-vision=`"$visionFile`"" }
    $botProcs += Start-Process $godot -ArgumentList $botArgs `
        -RedirectStandardOutput $log -RedirectStandardError "$log.err" -PassThru -NoNewWindow
    Write-Host "Bot $i joining on port $Port (log: $log)."
    Start-Sleep -Milliseconds 500
}
if (-not $NoHost) {
    $hostProc.WaitForExit()
    foreach ($b in $botProcs) { if (-not $b.HasExited) { $b.Kill() } }
    if ($Vision -and -not $viewer.HasExited) { $viewer.Kill() }
    Write-Host "Game closed; bots stopped."
}
