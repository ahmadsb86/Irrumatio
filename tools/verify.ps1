# One command that checks the project without opening the editor:
#   1. every script compiles (untyped code is an error, see check_scripts_compile.gd)
#   2. gdlint + gdformat --check (config: gdlintrc)
#   3. headless unit tests (tests/test_runner.gd)
#   4. host + client smoke run (tools/run_host_client.ps1 -Smoke)
#   5. host + client play a whole match (tools/run_host_client.ps1 -Match)
# Usage:  powershell -ExecutionPolicy Bypass -File tools\verify.ps1 [-SkipSmoke]
# Exit code 0 = all passed.

param([switch]$SkipSmoke)

$ErrorActionPreference = "Continue"
$project = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot "find_engine.ps1")
. (Join-Path $PSScriptRoot "run_logs.ps1")
$godot = Find-Engine
if (-not $godot -or -not (Test-Path $godot)) {
    Write-Host "Engine not found. Set `$env:GODOT to Summer.exe or godot.exe." -ForegroundColor Red
    exit 2
}

$failed = @()
$log = Join-Path (New-LogDir "verify") "engine.log"
function Invoke-Step($name, [scriptblock]$body) {
    Write-Host "== $name" -ForegroundColor Cyan
    & $body
    if ($LASTEXITCODE -ne 0) { $script:failed += $name; Write-Host "FAILED: $name" -ForegroundColor Red }
    else { Write-Host "ok" -ForegroundColor Green }
}

# Summer.exe / godot.exe are GUI-subsystem programs: PowerShell's & does not wait
# for them, so run through Start-Process -Wait and read the real exit code.
function Invoke-Godot([string[]]$godotArgs, [string]$showPattern, [string]$program = $godot) {
    $p = Start-Process $program -ArgumentList $godotArgs -Wait -PassThru -NoNewWindow `
        -RedirectStandardOutput $log -RedirectStandardError "$log.err"
    if ($showPattern) {
        Get-Content $log, "$log.err" -ErrorAction SilentlyContinue |
            Select-String -Pattern $showPattern | ForEach-Object { $_.Line }
    }
    $global:LASTEXITCODE = $p.ExitCode
}

Push-Location $project
try {
    $gdFiles = git ls-files --cached --others --exclude-standard "*.gd" | Where-Object { $_ -notlike "addons/*" -and $_ -notlike "agent-skills/*" }

    Invoke-Step "Import" { Invoke-Godot @("--headless", "--path", ".", "--import") "" (Find-Exporter); $global:LASTEXITCODE = 0 }
    Invoke-Step "Compile check (typed)" {
        Invoke-Godot @("--headless", "--path", ".", "--script", "res://tools/check_scripts_compile.gd") `
            "BROKEN|Parse Error|scripts checked"
        # The engine sometimes crashes while quitting after this, so go by what the check said.
        $said = Get-Content $log | Select-String "scripts checked: \d+, broken: 0$"
        $global:LASTEXITCODE = if ($said) { 0 } else { 1 }
    }
    Invoke-Step "gdlint" { python -m gdtoolkit.linter . }
    Invoke-Step "gdformat --check" { python -m gdtoolkit.formatter --check --line-length 120 $gdFiles }
    Invoke-Step "Unit tests" {
        Invoke-Godot @("--headless", "--path", ".", "--script", "res://tests/test_runner.gd") `
            "FAIL|SCRIPT ERROR|Results"
    }
    if (-not $SkipSmoke) {
        Invoke-Step "Host + client smoke run" { & (Join-Path $PSScriptRoot "run_host_client.ps1") -Smoke }
        Invoke-Step "Host + client match" { & (Join-Path $PSScriptRoot "run_host_client.ps1") -Match }
    }
}
finally { Pop-Location }

if ($failed.Count -gt 0) {
    Write-Host "`nFailed: $($failed -join ', ')" -ForegroundColor Red
    exit 1
}
Write-Host "`nAll checks passed." -ForegroundColor Green
exit 0
