# Runs a bot test without cooking the PC. Always start arena scripts through this:
#   powershell -ExecutionPolicy Bypass -File tools\gentle.ps1 tools\depth.js 20
# Temperature decides the speed. It starts on 4 cores and adds one while the CPU is
# cooler than $Target, and takes cores away at once when it is hotter. The cooler
# efficiency cores are used first. Above $KillAt the run is killed.
$Target = 78; $KillAt = 92; $StartCores = 4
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

$before = Read-Sensor
if (-not $before) { Write-Output 'Cannot read the CPU temperature (is MSI Afterburner running?). Not starting.'; exit 1 }
Write-Output ("before: {0:n0} C, load {1:n0}%" -f $before['CPU temperature'], $before['CPU usage'])
if ($before['CPU temperature'] -ge $Target) { Write-Output 'Already hot. Not starting.'; exit 1 }

$env:GRID_GUARDED = '1'
$quoted = $args | ForEach-Object { '"' + ($_ -replace '"', '\"') + '"' }
$run = Start-Process node -ArgumentList $quoted -NoNewWindow -PassThru
$null = $run.Handle
$cores = $StartCores
$run.ProcessorAffinity = Get-Mask $cores
$run.PriorityClass = 'Idle'
$temps = @(); $loads = @(); $used = @()
while (-not $run.WaitForExit(1000)) {
  $now = Read-Sensor
  if (-not $now) { $run.Kill(); Write-Output 'Lost the temperature reading. Stopped.'; break }
  $c = $now['CPU temperature']
  $temps += $c; $loads += $now['CPU usage']; $used += $cores
  if ($c -ge $KillAt) { $run.Kill(); Write-Output "Reached $KillAt C. Stopped."; break }
  $want = $cores
  if ($c -ge $Target + 7) { $want = [Math]::Max(2, [Math]::Floor($cores / 2)) }
  elseif ($c -gt $Target + 2) { $want = [Math]::Max(2, $cores - 2) }
  elseif ($c -lt $Target - 2 -and $temps.Count % 2 -eq 0) { $want = [Math]::Min($Order.Count, $cores + 1) }
  if ($want -ne $cores) { $cores = $want; try { $run.ProcessorAffinity = Get-Mask $cores } catch { } }
}
if ($temps) {
  $t = $temps | Measure-Object -Average -Maximum; $l = $loads | Measure-Object -Average; $u = $used | Measure-Object -Average -Maximum
  Write-Output ("during: average {0:n0} C, highest {1:n0} C, average load {2:n0}%, cores {3:n0} on average, {4} at most" -f $t.Average, $t.Maximum, $l.Average, $u.Average, $u.Maximum)
}
