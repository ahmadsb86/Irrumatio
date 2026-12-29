# What does a frame cost, and what does each part of the picture add to it?
# Runs the exported game (tools\export.ps1) and takes one thing away at a time
# (tests/cost_test.gd). Close other games first.
# Usage:  powershell -ExecutionPolicy Bypass -File tools\cost_test.ps1 [-Parts] [-GpuIndex 1]
#   -Parts  every part on its own, not just the whole frame
#   -Exe    another build to measure, to compare two versions

param([switch]$Parts, [string]$GpuIndex = "", [int]$Port = 9873, [string]$Resolution = "1920x1080", [string]$Exe = "")

. (Join-Path $PSScriptRoot "run_logs.ps1")
$project = Split-Path -Parent $PSScriptRoot
if (-not $Exe) { $Exe = Join-Path $project "build\Irrumatio\Irrumatio.exe" }
if (-not (Test-Path $Exe)) { Write-Host "Run tools\export.ps1 first." -ForegroundColor Red; exit 2 }
$gameArgs = @("--position", "0,0", "--resolution", $Resolution)
if ($GpuIndex) { $gameArgs += @("--gpu-index", $GpuIndex) }
$gameArgs += @("--", "--host", "--port=$Port", "--hitch-test", "--cost-test")
if ($Parts) { $gameArgs += "--cost-parts" }
$log = Join-Path (New-LogDir "cost") "log.txt"
$p = Start-Process $Exe -ArgumentList $gameArgs -PassThru -RedirectStandardOutput $log -RedirectStandardError "$log.err"
if (-not $p.WaitForExit(900000)) { $p.Kill() }
Get-Content $log, "$log.err" | Select-String "^\[cost\]|SCRIPT ERROR|Vulkan" | ForEach-Object { $_.Line }
