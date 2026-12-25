# Build the Windows demo and register the extension before the first editor scan.
param([switch]$Release)

$ErrorActionPreference = 'Stop'
$profileName = if ($Release) { 'release' } else { 'debug' }
$root = Split-Path -Parent $PSScriptRoot
$cargoArgs = @('build', '--locked', '-p', 'kokoro-godot')
if ($Release) { $cargoArgs += '--release' }

Push-Location $root
try {
    & cargo @cargoArgs
    if ($LASTEXITCODE -ne 0) { throw "cargo build failed ($LASTEXITCODE)" }
    $target = if ($env:CARGO_TARGET_DIR) { $env:CARGO_TARGET_DIR } else { 'target' }
    Copy-Item -LiteralPath (Join-Path $target "$profileName/kokoro_godot.dll") `
        -Destination (Join-Path $PSScriptRoot 'bin/kokoro_godot.dll') -Force

    $list = Join-Path $PSScriptRoot '.godot/extension_list.cfg'
    if (!(Test-Path -LiteralPath $list) -or (Get-Item -LiteralPath $list).Length -eq 0) {
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $list) | Out-Null
        Set-Content -LiteralPath $list -Value 'res://kokoro.gdextension' -Encoding ascii
    }
} finally {
    Pop-Location
}
