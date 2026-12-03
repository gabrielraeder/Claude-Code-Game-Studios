#!/usr/bin/env bash
# One build + kart suites cycle under the shared lock. Usage: run_cycle.sh TAG [suite paths...]
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-013
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
TAG="$1"; shift
SUITES=("$@")
[ ${#SUITES[@]} -eq 0 ] && SUITES=(res://tests/unit/kart res://tests/unit/race)
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
while tasklist 2>/dev/null | grep -qi "Godot_v4\|scons"; do sleep 5; done
bash tools/build_native.sh > "$E/$TAG.build.txt" 2>&1; echo "build $?" > "$E/$TAG.codes.txt"
ARGS=(); for s in "${SUITES[@]}"; do ARGS+=(-a "$s"); done
"$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd "${ARGS[@]}" --ignoreHeadlessMode > "$E/$TAG.suites.txt" 2>&1
echo "suites $?" >> "$E/$TAG.codes.txt"
rmdir "$LOCK"
echo done >> "$E/$TAG.codes.txt"
