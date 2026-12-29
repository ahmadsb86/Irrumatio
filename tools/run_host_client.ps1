# Launch a host and a client of the game together.
#   Windowed (to play both):  powershell -ExecutionPolicy Bypass -File tools\run_host_client.ps1
#   Headless smoke check:     powershell -ExecutionPolicy Bypass -File tools\run_host_client.ps1 -Smoke
#   Headless whole match:     powershell -ExecutionPolicy Bypass -File tools\run_host_client.ps1 -Match
# -Match has both play a scripted match on the real arena (tests/match_smoke.gd) and
# compares what they print; any difference or failed step gives exit code 1.
# Every run takes a free port and a log folder of its own, so any number can run at
# once. -Port N picks the port instead.
# -Smoke runs both headless for a few seconds, then checks that each peer sees
# 2 players and prints any engine errors. Exit code 0 = both peers saw 2 players.
# Errors are printed but don't fail the run yet: some are known, pre-existing
# networking issues (see CLAUDE.md). Uses main.gd's --host / --join dev flags.

param(
    [switch]$Smoke,
    [switch]$Match,
    [int]$Port = 0,
    [int]$Seconds = 20,
    [int]$MatchLimit = 180
)

$project = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot "find_engine.ps1")
. (Join-Path $PSScriptRoot "run_logs.ps1")
$godot = Find-Engine
if (-not $godot -or -not (Test-Path $godot)) {
    Write-Host "Engine not found. Set `$env:GODOT to Summer.exe or godot.exe." -ForegroundColor Red
    exit 2
}

# The game talks over UDP, so ask Windows for a UDP port nobody has.
if ($Port -eq 0) {
    $probe = New-Object System.Net.Sockets.UdpClient 0
    $Port = $probe.Client.LocalEndPoint.Port
    $probe.Close()
}

# Whole match: the peers quit by themselves when done or stuck.
if ($Match) {
    $logDir = New-LogDir "match"
    $procs = @()
    foreach ($role in @("host", "client")) {
        $flag = if ($role -eq "host") { "--host" } else { "--join" }
        $log = Join-Path $logDir "$role.log"
        $p = Start-Process $godot -ArgumentList @("--headless", "--path", "`"$project`"", "--", $flag, "--port=$Port", "--smoke-match") `
            -RedirectStandardOutput $log -RedirectStandardError "$log.err" -PassThru -NoNewWindow
        $null = $p.Handle  # keeps ExitCode readable
        $procs += $p
        if ($role -eq "host") { Start-Sleep -Seconds 2 }
    }
    $deadline = (Get-Date).AddSeconds($MatchLimit)
    foreach ($p in $procs) {
        $left = [math]::Max(1, ($deadline - (Get-Date)).TotalMilliseconds)
        if (-not $p.WaitForExit([int]$left)) { $p.Kill() }
    }
    $ok = $true
    $told = @{}
    foreach ($role in @("host", "client")) {
        $told[$role] = [ordered]@{}
        $log = Join-Path $logDir "$role.log"
        $lines = @(Get-Content $log, "$log.err" -ErrorAction SilentlyContinue)
        foreach ($line in $lines) {
            if ($line -match "^\[match\] ${role}: (\S+) = (.*)$") { $told[$role][$Matches[1]] = $Matches[2].Trim() }
            elseif ($line -match "^\[match\] $role ok: (.*)$") { Write-Host "$role ok: $($Matches[1])" -ForegroundColor Green }
            elseif ($line -match "^\[match\] $role FAIL: (.*)$") { Write-Host "$role FAIL: $($Matches[1])" -ForegroundColor Red; $ok = $false }
        }
        if ($lines -notcontains "[match] $role done") { Write-Host "$role did not finish the match" -ForegroundColor Red; $ok = $false }
        $lines | Where-Object { $_ -match "SCRIPT ERROR|^ERROR:" } | Group-Object | ForEach-Object {
            Write-Host "$role error: $($_.Count)x $($_.Name)" -ForegroundColor Yellow
            if ($_.Name -match "SCRIPT ERROR") { $ok = $false }
        }
    }
    foreach ($key in @($told["host"].Keys) + @($told["client"].Keys) | Select-Object -Unique) {
        $h = $told["host"][$key]; $c = $told["client"][$key]
        if ($h -and $h -ceq $c) { Write-Host "both see ${key}: $h" -ForegroundColor Green }
        else { Write-Host "${key} differs:`n  host   [$h]`n  client [$c]" -ForegroundColor Red; $ok = $false }
    }
    Write-Host "Logs: $logDir"
    if ($ok) { exit 0 } else { exit 1 }
}

if (-not $Smoke) {
    Start-Process $godot -ArgumentList @("--path", "`"$project`"", "--position", "0,40", "--", "--host", "--port=$Port")
    Start-Sleep -Seconds 2
    Start-Process $godot -ArgumentList @("--path", "`"$project`"", "--position", "960,40", "--", "--join", "--port=$Port")
    Write-Host "Host and client started on port $Port."
    exit 0
}

$logDir = New-LogDir "smoke"
$hostLog = Join-Path $logDir "host.log"
$clientLog = Join-Path $logDir "client.log"

$hostArgs = @("--headless", "--path", "`"$project`"", "--", "--host", "--port=$Port", "--smoke-build", "--smoke-hit", "--smoke-seconds=$($Seconds + 3)")
$clientArgs = @("--headless", "--path", "`"$project`"", "--", "--join", "--port=$Port", "--smoke-build", "--smoke-hit", "--smoke-seconds=$Seconds")
$hostProc = Start-Process $godot -ArgumentList $hostArgs -RedirectStandardOutput $hostLog `
    -RedirectStandardError "$hostLog.err" -PassThru -NoNewWindow
Start-Sleep -Seconds 2
$clientProc = Start-Process $godot -ArgumentList $clientArgs -RedirectStandardOutput $clientLog `
    -RedirectStandardError "$clientLog.err" -PassThru -NoNewWindow
$null = $clientProc.WaitForExit(($Seconds + 20) * 1000)
$null = $hostProc.WaitForExit(20000)
foreach ($p in @($hostProc, $clientProc)) { if (-not $p.HasExited) { $p.Kill() } }

$ok = $true
$worlds = @{}
foreach ($role in @("host", "client")) {
    $log = Join-Path $logDir "$role.log"
    $text = (Get-Content $log, "$log.err" -ErrorAction SilentlyContinue) -join "`n"
    $seen = [regex]::Match($text, "\[net\] $role sees (\d+) players")
    if ($seen.Success -and [int]$seen.Groups[1].Value -eq 2) {
        Write-Host "$role sees 2 players" -ForegroundColor Green
    } else {
        Write-Host "$role did not see 2 players" -ForegroundColor Red
        $ok = $false
    }
    $world = [regex]::Match($text, "\[net\] $role world: (.+)")
    if ($world.Success) { $worlds[$role] = $world.Groups[1].Value.Trim() }
    $errors = $text -split "`n" | Where-Object { $_ -match "SCRIPT ERROR|^ERROR:" } | Group-Object | ForEach-Object {
        "  $($_.Count)x $($_.Name)"
    }
    if ($errors) {
        Write-Host "$role errors:" -ForegroundColor Yellow
        $errors | ForEach-Object { Write-Host $_ }
    }
}
if ($worlds["host"] -and $worlds["host"] -eq $worlds["client"]) {
    Write-Host "host and client have the same pieces ($($worlds["host"]))" -ForegroundColor Green
} else {
    Write-Host "build worlds differ: host [$($worlds["host"])], client [$($worlds["client"])]" -ForegroundColor Red
    $ok = $false
}
$clientText = (Get-Content $clientLog, "$clientLog.err" -ErrorAction SilentlyContinue) -join "`n"
if ($clientText -match "client was knocked back") {
    Write-Host "host's bat hit knocked the client back" -ForegroundColor Green
} else {
    Write-Host "host's bat hit did not knock the client back" -ForegroundColor Red
    $ok = $false
}
if ($clientText -match "client health after the hit: (\d+)" -and [int]$Matches[1] -lt 100) {
    Write-Host "the client sees its own health drop to $($Matches[1])" -ForegroundColor Green
} else {
    Write-Host "the client's health did not drop after the hit" -ForegroundColor Red
    $ok = $false
}
$hostText = (Get-Content $hostLog, "$hostLog.err" -ErrorAction SilentlyContinue) -join "`n"
if ($clientText -match "client sees its thrown bat: true, fists: true") {
    Write-Host "the client threw its bat and now has fists" -ForegroundColor Green
} else {
    Write-Host "the client's bat throw did not happen" -ForegroundColor Red
    $ok = $false
}
if ($hostText -match "host saw the client's thrown bat: true" -and $hostText -match "host was hit by the thrown bat, health (\d+)") {
    Write-Host "the host saw the client's bat fly and was hit (health $($Matches[1]))" -ForegroundColor Green
} else {
    Write-Host "the host did not see or feel the client's thrown bat" -ForegroundColor Red
    $ok = $false
}
$hostClouds = [regex]::Match($hostText, "\[net\] host clouds: (.*)")
$clientClouds = [regex]::Match($clientText, "\[net\] client clouds: (.*) \(smokes left (\d+)\)")
if ($clientClouds.Success -and $hostClouds.Success -and $clientClouds.Groups[1].Value -ne "" -and
    ($clientClouds.Groups[1].Value.Split(";").Count -eq 2) -and
    $clientClouds.Groups[1].Value.Trim() -eq $hostClouds.Groups[1].Value.Trim() -and $clientClouds.Groups[2].Value -eq "0") {
    Write-Host "both peers see the client's two smoke clouds in the same cells ($($hostClouds.Groups[1].Value.Trim()))" -ForegroundColor Green
} else {
    Write-Host "smoke clouds differ or are missing: host [$($hostClouds.Groups[1].Value)], client [$($clientClouds.Groups[1].Value)]" -ForegroundColor Red
    $ok = $false
}
$blast = [regex]::Match($hostText, "\[net\] host was blasted by the impulse grenade, health (\d+) -> (\d+)")
if ($blast.Success -and $blast.Groups[1].Value -eq $blast.Groups[2].Value) {
    Write-Host "the client's impulse grenade blasted the host without damage (health $($blast.Groups[2].Value))" -ForegroundColor Green
} else {
    Write-Host "the host was not blasted by the client's impulse grenade, or lost health" -ForegroundColor Red
    $ok = $false
}
Write-Host "Logs: $logDir"
if ($ok) { exit 0 } else { exit 1 }
