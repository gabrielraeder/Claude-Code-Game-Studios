#!/bin/bash
# Story 070 AC4 bench: build check + 3 test_track runs + 1 castle run, inside godot.lock.
SP=/c/Users/gabri/AppData/Local/Temp/claude/s/859668000659/scratchpad
LOCK=$SP/godot.lock
GODOT=C:/Godot/Godot_v4.8-beta3_win64_console.exe
BENCH=C:/Users/gabri/AppData/Local/Temp/claude/s/859668000659/scratchpad/s070/bench_probe_budget.gd
OUT=production/qa/evidence/core-rebuild-story-070/bench
cd /c/writechoice/Claude-Code-Game-Studios || exit 2
mkdir -p "$OUT"
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
trap 'rmdir "$LOCK"' EXIT
echo "lock taken $(date -Iseconds)" > $SP/s070/bench.status
{ echo "HEAD $(git rev-parse HEAD)"; echo "date $(date -Iseconds)"; bash tools/build_native.sh --check; echo "exit $?"; } > "$OUT/build_native_check.txt" 2>&1
sha256sum addons/dogworks_core/bin/dogworks_core.windows.template_debug.x86_64.dll > "$OUT/dll_sha256.txt"
grep -F "template_debug" addons/dogworks_core/bin/build_hash.txt >> "$OUT/dll_sha256.txt"
for i in 1 2 3; do
  "$GODOT" --headless --path . -s "$BENCH" -- --track=test_track --out="$OUT/test_track-run$i.txt" --csv="$OUT/test_track-run$i.csv" > "$SP/s070/bench-tt$i.log" 2>&1
  echo "exit $?" >> "$OUT/test_track-run$i.txt"
done
"$GODOT" --headless --path . -s "$BENCH" -- --track=castle_circuit --out="$OUT/castle_circuit-run1.txt" --csv="$OUT/castle_circuit-run1.csv" > "$SP/s070/bench-cc1.log" 2>&1
echo "exit $?" >> "$OUT/castle_circuit-run1.txt"
echo "done $(date -Iseconds)" >> $SP/s070/bench.status
