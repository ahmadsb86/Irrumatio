# Dot-source this, then call New-LogDir: a log folder no other run writes to, since
# several copies of the project are often checked at the same time. Folders of
# earlier runs are thrown away after a day.
function New-LogDir([string]$kind) {
    $all = Join-Path $env:TEMP "irrumatio-runs"
    Get-ChildItem $all -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-1) } |
        Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
    $name = "{0}-{1:yyyyMMdd-HHmmss}-{2}" -f $kind, (Get-Date), [guid]::NewGuid().ToString("N").Substring(0, 8)
    return (New-Item -ItemType Directory -Force (Join-Path $all $name)).FullName
}
