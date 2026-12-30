# How fast is the game in the middle of a match? Runs the exported game (tools\export.ps1)
# through tests/match_bench.gd: a big board, two players, smokes, teleporters, the HUD.
# Usage:  powershell -ExecutionPolicy Bypass -File tools\match_bench.ps1 [-Exe other.exe] [-Runs 3]
#   -Exe    one or more builds to measure; they take turns, so that heat and other
#           programs trouble them alike
#   -Level  a graphics level (0 lowest) instead of the one the game picks
#   -Look   a folder: saves pictures of fixed views there instead, to compare two versions
#   -Cores  which cores may run it, as a mask (0: all); the default is an i7-13700K's fast ones
#   -GameArgs  more of the game's own flags, such as --bench-without=ssao,glow
# Close other games first.

param([string[]]$Exe = @(), [int]$Runs = 1, [string]$Level = "", [string]$Look = "", [string]$GpuIndex = "",
    [int]$Port = 9874, [long]$Cores = 0xFFFF, [string]$Resolution = "1920x1080", [string[]]$EngineArgs = @(), [string[]]$GameArgs = @())

. (Join-Path $PSScriptRoot "run_logs.ps1")
$project = Split-Path -Parent $PSScriptRoot
if (-not $Exe) { $Exe = @(Join-Path $project "build\Irrumatio\Irrumatio.exe") }
$all = @("--position", "0,0", "--resolution", $Resolution) + $EngineArgs
if ($GpuIndex) { $all += @("--gpu-index", $GpuIndex) }
$all += @("--", "--host", "--port=$Port", "--hitch-test", "--match-bench") + @($GameArgs | ForEach-Object { "`"$_`"" })
if ($Level) { $all += "--bench-level=$Level" }
if ($Look) { $all += "`"--bench-look=$Look`"" }
# One benchmark at a time on this PC: two at once would measure each other.
$turn = New-Object System.Threading.Mutex($false, "IrrumatioBench")
try { [void]$turn.WaitOne(1800000) } catch [System.Threading.AbandonedMutexException] { }
foreach ($run in 1..$Runs) {
    foreach ($one in $Exe) {
        if (-not (Test-Path $one)) { Write-Host "No $one. Run tools\export.ps1 first." -ForegroundColor Red; exit 2 }
        $log = Join-Path (New-LogDir "bench") "log.txt"
        if ($Exe.Count -gt 1) { Write-Host "== $one" -ForegroundColor Cyan }
        $p = Start-Process $one -ArgumentList $all -PassThru -RedirectStandardOutput $log -RedirectStandardError "$log.err"
        # A game started from a script is often not in front, and Windows then moves it between
        # the fast and the slow cores of an Intel processor. In front it gets the fast ones.
        if ($Cores) { $p.ProcessorAffinity = [IntPtr]$Cores }
        if (-not $p.WaitForExit(180000)) { $p.Kill(); Write-Host "It hung. Log: $log" -ForegroundColor Red }
        Get-Content $log, "$log.err" | Select-String "^\[bench\]|SCRIPT ERROR|^ERROR" | Select-Object -First 400 |
            ForEach-Object { $_.Line }
    }
}
$turn.ReleaseMutex()
