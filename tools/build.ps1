# Build the Windows GDExtension, stage the addon and sync the demo project.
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
    $source = Join-Path $target "$profileName/kokoro_godot.dll"
    $addon = Join-Path $root 'addons/kokoro'
    $demoAddon = Join-Path $root 'demo/addons/kokoro'

    # Check the packaged credits before replacing either copy of the library.
    $notice = Join-Path $addon 'THIRD_PARTY_NOTICES.txt'
    $credits = Get-Content -LiteralPath $notice -Raw -Encoding UTF8
    if (!$credits -or !$credits.Contains('10.5281/zenodo.4160401') -or
        !$credits.Contains('https://creativecommons.org/licenses/by/4.0/')) {
        throw "Missing Viking v2 dataset credit or CC BY 4.0 link in $notice"
    }
    New-Item -ItemType Directory -Force -Path (Join-Path $addon 'bin') | Out-Null
    New-Item -ItemType Directory -Force -Path (Join-Path $demoAddon 'bin') | Out-Null
    Copy-Item -LiteralPath $notice -Destination $demoAddon -Force
    Copy-Item -LiteralPath $source -Destination (Join-Path $addon 'bin/kokoro_godot.dll') -Force
    Copy-Item -LiteralPath (Join-Path $addon 'kokoro.gdextension') -Destination $demoAddon -Force
    Copy-Item -LiteralPath (Join-Path $addon 'audio_manager.gd') -Destination $demoAddon -Force
    foreach ($uid in @('kokoro.gdextension.uid', 'audio_manager.gd.uid')) {
        $sourceUid = Join-Path $addon $uid
        if (Test-Path -LiteralPath $sourceUid) {
            Copy-Item -LiteralPath $sourceUid -Destination $demoAddon -Force
        }
    }
    Copy-Item -LiteralPath $source -Destination (Join-Path $demoAddon 'bin/kokoro_godot.dll') -Force

    $list = Join-Path $root 'demo/.godot/extension_list.cfg'
    $extension = 'res://addons/kokoro/kokoro.gdextension'
    $contents = if (Test-Path -LiteralPath $list) { [IO.File]::ReadAllText($list) } else { '' }
    if (($contents -split '\r?\n') -cnotcontains $extension) {
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $list) | Out-Null
        $line = $extension + [Environment]::NewLine
        if ($contents.Length -gt 0 -and !$contents.EndsWith("`n")) {
            $line = [Environment]::NewLine + $line
        }
        [IO.File]::AppendAllText($list, $line, [Text.UTF8Encoding]::new($false))
    }
} finally {
    Pop-Location
}

Write-Host "Godot addon staged in $addon and synced to $demoAddon."
Write-Host "Include THIRD_PARTY_NOTICES.txt in your product credits (Viking v2 T, CC BY 4.0)."
Write-Host "Open $root/demo/project.godot in Godot 4.5+."
