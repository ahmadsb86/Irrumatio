# Runs the farm (every simulated game) without cooking the PC. Start it once, for everybody:
#   powershell -ExecutionPolicy Bypass -File tools\guard.ps1
# Temperature decides the speed: it starts on 4 cores, adds one while the CPU is cooler
# than $Target and takes cores away at once when it is hotter. At $KillAt, or if the
# sensor is lost, the farm is stopped; it starts again only once the CPU is cool.
# Requests survive a restart. Create the file runs\stop to end it.
$Target = 78; $KillAt = 88; $StartCores = 4; $MaxCores = $(if ($env:FARM_CORES) { [int]$env:FARM_CORES } else { 12 }) # capped after the PC shut off on 2026-12-25
$Order = (16..23) + (0, 2, 4, 6, 8, 10, 12, 14) + (1, 3, 5, 7) # i7-13700K; four are always left free

function Get-Mask($cores) {
  $mask = [long]0
  foreach ($c in $Order[0..($cores - 1)]) { $mask = $mask -bor ([long]1 -shl $c) }
  return [IntPtr]$mask
}

function Read-Sensor {
  try {
    $map = [IO.MemoryMappedFiles.MemoryMappedFile]::OpenExisting('MAHMSharedMemory', [IO.MemoryMappedFiles.MemoryMappedFileRights]::Read)
    $view = $map.CreateViewAccessor(0, 0, [IO.MemoryMappedFiles.MemoryMappedFileAccess]::Read)
    $head = $view.ReadUInt32(8); $count = $view.ReadUInt32(12); $size = $view.ReadUInt32(16); $out = @{}
    for ($i = 0; $i -lt $count; $i++) {
      $raw = New-Object byte[] 260
      [void]$view.ReadArray($head + $i * $size, $raw, 0, 260)
      $name = [Text.Encoding]::ASCII.GetString($raw).Split([char]0)[0]
      if ($name -in 'CPU temperature', 'CPU usage', 'CPU power') { $out[$name] = $view.ReadSingle($head + $i * $size + 1300) }
    }
    $view.Dispose(); $map.Dispose()
    if ($out['CPU temperature'] -gt 0) { return $out }
  } catch { }
  return $null
}

$mutex = New-Object Threading.Mutex($false, 'BuildGameFarm')
if (-not $mutex.WaitOne(0)) { Write-Output 'The farm is already running.'; exit 1 }
$here = Split-Path $PSScriptRoot
$stop = Join-Path $here 'runs\stop'; $log = Join-Path $here 'runs\heat.csv'; $alive = Join-Path $here 'runs\guard-alive'
Remove-Item $stop -ErrorAction SilentlyContinue
$env:BUILD_GUARDED = '1'
$run = $null; $cores = $StartCores; $tick = 0; $lost = 0; $recent = @()
try {
  while (-not (Test-Path $stop)) {
    $now = Read-Sensor
    if (-not $now) {
      $lost++
      if ($lost -ge 3 -and $run) { $run.Kill(); $run = $null; Write-Output 'Lost the temperature reading. Paused.' }
      Start-Sleep 1; continue
    }
    [IO.File]::WriteAllText($alive, 'x') # the farm quits by itself if this goes stale
    $lost = 0; $c = $now['CPU temperature']; $tick++
    if ($run -and $run.HasExited) { Write-Output "Farm ended by itself (code $($run.ExitCode)). Restarting."; $run = $null }
    if (-not $run) {
      if ($c -lt 65) {
        $cores = $StartCores
        $run = Start-Process node -ArgumentList ('"' + (Join-Path $PSScriptRoot 'farm.js') + '"') -NoNewWindow -PassThru
        $null = $run.Handle
        $run.ProcessorAffinity = Get-Mask $cores; $run.PriorityClass = 'Idle'
      }
      Start-Sleep 1; continue
    }
    if ($c -ge $KillAt) { $run.Kill(); $run = $null; Write-Output "Reached $c C. Stopped until it cools."; Start-Sleep 5; continue }
    # Speed follows the last few seconds, so a blip from some other program doesn't halve it. The stop above is instant.
    $recent = @($recent + $c | Select-Object -Last 4); $c = ($recent | Measure-Object -Average).Average
    $want = $cores
    if ($c -ge $Target + 5) { $want = [Math]::Max(2, [int][Math]::Floor($cores / 2)) }
    elseif ($c -gt $Target + 1) { $want = [Math]::Max(2, $cores - 2) }
    # Only grow under real load, or an idle spell would let the next burst start on every core.
    elseif ($now['CPU usage'] -lt 10) { $want = $StartCores }
    elseif ($c -lt $Target - 3 -and $tick % 4 -eq 0) { $want = [Math]::Min($MaxCores, $cores + 1) }
    if ($want -ne $cores) { $cores = $want; try { $run.ProcessorAffinity = Get-Mask $cores } catch { } }
    if ($tick % 5 -eq 0) { "$([DateTime]::Now.ToString('HH:mm:ss')),$([Math]::Round($c)),$([Math]::Round($now['CPU usage'])),$cores" | Out-File $log -Append -Encoding ascii }
    Start-Sleep 1
  }
} finally { if ($run -and -not $run.HasExited) { $run.Kill() }; $mutex.ReleaseMutex() }
Write-Output 'Farm stopped.'
