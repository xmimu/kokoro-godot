#!/usr/bin/env bash
# Run after tools/build.sh and importing demo/. A caught godot-rust panic
# may leave the process exit status at zero, so always inspect the log too.
set -euo pipefail
cd "$(dirname "$0")/.."
log=$(mktemp "${TMPDIR:-/tmp}/kokoro-shutdown.XXXXXX")
echo "Shutdown log: $log"
"${GODOT:-godot}" --headless --audio-driver Dummy --path demo --max-fps 120 \
  --quit-after 2800 --script "$PWD/tools/check_shutdown.gd" >"$log" 2>&1 || {
    tail -40 "$log" >&2
    exit 1
  }
if grep -E 'panic|already bound|SCRIPT ERROR|^ERROR:|ObjectDB.*leaked' "$log" >&2; then
  exit 1
fi
grep -F '[SHUTDOWN] PASS' "$log"
