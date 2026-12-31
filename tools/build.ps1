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

    New-Item -ItemType Directory -Force -Path (Join-Path $addon 'bin') | Out-Null
    New-Item -ItemType Directory -Force -Path (Join-Path $demoAddon 'bin') | Out-Null
    Copy-Item -LiteralPath $source -Destination (Join-Path $addon 'bin/kokoro_godot.dll') -Force
    Copy-Item -LiteralPath (Join-Path $addon 'kokoro.gdextension') -Destination $demoAddon -Force
    Copy-Item -LiteralPath (Join-Path $addon 'audio_manager.gd') -Destination $demoAddon -Force
    Copy-Item -LiteralPath (Join-Path $addon 'THIRD_PARTY_NOTICES.txt') -Destination $demoAddon -Force
    foreach ($uid in @('kokoro.gdextension.uid', 'audio_manager.gd.uid')) {
        $sourceUid = Join-Path $addon $uid
        if (Test-Path -LiteralPath $sourceUid) {
            Copy-Item -LiteralPath $sourceUid -Destination $demoAddon -Force
        }
    }
    Copy-Item -LiteralPath $source -Destination (Join-Path $demoAddon 'bin/kokoro_godot.dll') -Force

    $list = Join-Path $root 'demo/.godot/extension_list.cfg'
    $extension = 'res://addons/kokoro/kokoro.gdextension'
    $needsWrite = !(Test-Path -LiteralPath $list) -or (Get-Item -LiteralPath $list).Length -eq 0
    if (!$needsWrite) {
        $needsWrite = -not (Select-String -LiteralPath $list -SimpleMatch -Pattern $extension -Quiet)
    }
    if ($needsWrite) {
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $list) | Out-Null
        Set-Content -LiteralPath $list -Value $extension -Encoding ascii
    }
} finally {
    Pop-Location
}

Write-Host "Godot addon staged in $addon and synced to $demoAddon."
Write-Host "Open $root/demo/project.godot in Godot 4.5+."
