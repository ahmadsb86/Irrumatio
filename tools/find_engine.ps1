# Finds Summer.exe for the tools scripts (dot-source it, then call Find-Engine).
# Order: $env:GODOT, the newest engine Summer 1.0 downloaded, the binary named in
# ~\.summer\engine-install.json (0.8), the kept copy of 0.8.8.
# Summer was installed from inside the Claude desktop app, whose AppData is
# virtualized: a path under %LOCALAPPDATA% really lives in
# %LOCALAPPDATA%\Packages\Claude_*\LocalCache\Local\..., so outside Claude the
# recorded path doesn't exist. Each candidate is also tried in that folder.
function Find-Engine {
    if ($env:GODOT -and (Test-Path $env:GODOT)) { return $env:GODOT }
    $candidates = @(Get-ChildItem (Join-Path $env:LOCALAPPDATA "Summer\engines\summerengine-*\summerengine.exe") -ErrorAction SilentlyContinue |
            Sort-Object LastWriteTime -Descending | ForEach-Object { $_.FullName })
    $install = Join-Path $env:USERPROFILE ".summer\engine-install.json"
    if (Test-Path $install) { $candidates += (Get-Content $install -Raw | ConvertFrom-Json).binary }
    $candidates += Join-Path $env:LOCALAPPDATA "SummerEngine\current\Summer.exe"
    $candidates += Join-Path $env:USERPROFILE "Desktop\Summer Engine\engine-0.8.8\Summer.exe"
    foreach ($path in $candidates) {
        if (Test-Path $path) { return $path }
        if ($path.StartsWith($env:LOCALAPPDATA, [StringComparison]::OrdinalIgnoreCase)) {
            $rest = $path.Substring($env:LOCALAPPDATA.Length).TrimStart('\')
            foreach ($pkg in Get-ChildItem (Join-Path $env:LOCALAPPDATA "Packages") -Directory -Filter "Claude_*" -ErrorAction SilentlyContinue) {
                $real = Join-Path $pkg.FullName "LocalCache\Local\$rest"
                if (Test-Path $real) { return $real }
            }
        }
    }
    return $null
}

# Summer 1.0 imports and exports with a program of its own, beside the engine.
function Find-Exporter {
    $engine = Find-Engine
    if (-not $engine) { return $null }
    $exporter = Join-Path (Split-Path -Parent $engine) "summer-export.exe"
    if (Test-Path $exporter) { return $exporter }
    return $engine
}
