#!/usr/bin/env bash
# Builds the Godot GDExtension and copies the dynamic library into bin/.
set -euo pipefail

demo="$(cd "$(dirname "$0")" && pwd)"
cd "$demo/.."

case "$(uname -s)" in
  Darwin) lib=libkokoro_godot.dylib ;;
  Linux) lib=libkokoro_godot.so ;;
  MINGW*|MSYS*|CYGWIN*) lib=kokoro_godot.dll ;;
  *) echo "Unsupported platform: $(uname -s)" >&2; exit 1 ;;
esac

cargo build --release -p kokoro-godot --locked
cp "${CARGO_TARGET_DIR:-target}/release/$lib" "$demo/bin/$lib"

# Load the extension before the editor's first scan, including on a clean
# headless import. Leave Godot's existing extension list intact.
list="$demo/.godot/extension_list.cfg"
if [[ ! -s "$list" ]]; then
  mkdir -p "$(dirname "$list")"
  printf '%s\n' 'res://kokoro.gdextension' > "$list"
fi

echo "Godot library copied to $demo/bin/. Open $demo/project.godot in Godot 4.5+."
