#!/usr/bin/env bash
# Builds the Godot GDExtension, stages the distributable addon and syncs the demo project.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

case "$(uname -s)" in
  Darwin) lib=libkokoro_godot.dylib ;;
  Linux) lib=libkokoro_godot.so ;;
  MINGW*|MSYS*|CYGWIN*) lib=kokoro_godot.dll ;;
  *) echo "Unsupported platform: $(uname -s)" >&2; exit 1 ;;
esac

cargo build --release -p kokoro-godot --locked
source="${CARGO_TARGET_DIR:-target}/release/$lib"
addon="$root/addons/kokoro"
demo_addon="$root/demo/addons/kokoro"

# Check the packaged credits before replacing either copy of the library.
notice="$addon/THIRD_PARTY_NOTICES.txt"
if ! grep -Fq '10.5281/zenodo.4160401' "$notice" ||
   ! grep -Fq 'https://creativecommons.org/licenses/by/4.0/' "$notice"; then
  echo "Missing Viking v2 dataset credit or CC BY 4.0 link in $notice" >&2
  exit 1
fi
mkdir -p "$addon/bin" "$demo_addon/bin"
cp "$notice" "$demo_addon/"
cp "$source" "$addon/bin/$lib"
cp "$addon/kokoro.gdextension" "$addon/audio_manager.gd" "$demo_addon/"
if [[ -f "$addon/kokoro.gdextension.uid" ]]; then
  cp "$addon/kokoro.gdextension.uid" "$demo_addon/"
fi
if [[ -f "$addon/audio_manager.gd.uid" ]]; then
  cp "$addon/audio_manager.gd.uid" "$demo_addon/"
fi
cp "$source" "$demo_addon/bin/$lib"

list="$root/demo/.godot/extension_list.cfg"
extension="res://addons/kokoro/kokoro.gdextension"
if [[ ! -s "$list" ]] || ! grep -Fxq -e "$extension" -e "$extension"$'\r' "$list"; then
  mkdir -p "$(dirname "$list")"
  if [[ -s "$list" && -n "$(tail -c 1 "$list")" ]]; then
    printf '\n' >> "$list"
  fi
  printf '%s\n' "$extension" >> "$list"
fi

echo "Godot addon staged in $addon and synced to $demo_addon."
echo "Include THIRD_PARTY_NOTICES.txt in your product credits (Viking v2 T, CC BY 4.0)."
echo "Open $root/demo/project.godot in Godot 4.5+."
