#!/usr/bin/env bash
# Story 020 implementation run, under the shared lock: unpark the .wip native sources, parse the new suite, build, check,
# and run the drive suites plus the RaceSim wiring suite (golden hash). A failed build parks the sources again before the
# lock is released (never modified-but-unbuilt). Results in impl_codes.txt.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-020
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
D=native/src/drive
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
: > "$E/impl_codes.txt"
if [ -f "$D/drive_state.cpp.wip" ]; then mv "$D/drive_state.cpp.wip" "$D/drive_state.cpp"; mv "$D/drive_state.h.wip" "$D/drive_state.h"; fi
echo "head $(git rev-parse --short HEAD) native_diff_lines $(git diff -- native/ | wc -l)" >> "$E/impl_codes.txt"
bash tools/build_native.sh > "$E/impl_build.txt" 2>&1; b=$?; echo "build $b" >> "$E/impl_codes.txt"
if [ $b != 0 ]; then
  cp "$D/drive_state.cpp" "$D/drive_state.cpp.wip"; cp "$D/drive_state.h" "$D/drive_state.h.wip"
  git checkout -- "$D/drive_state.cpp" "$D/drive_state.h"
  bash tools/build_native.sh > "$E/impl_rebuild_head.txt" 2>&1; echo "parked; head rebuild $?" >> "$E/impl_codes.txt"
  rmdir "$LOCK"; echo finished >> "$E/impl_codes.txt"; exit 1
fi
bash tools/build_native.sh --check > "$E/impl_check.txt" 2>&1; echo "check $?" >> "$E/impl_codes.txt"
"$G" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- res://tests/unit/drive/drive_surfaces_determinism_test.gd > "$E/impl_parse.txt" 2>&1; echo "parse $?" >> "$E/impl_codes.txt"
"$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit/drive -a res://tests/unit/race/race_sim_drive_wiring_test.gd --ignoreHeadlessMode --continue > "$E/impl_unit.txt" 2>&1
echo "unit $?" >> "$E/impl_codes.txt"
sed 's/\x1b\[[0-9;]*m//g' "$E/impl_unit.txt" | grep -E 'Overall Summary| FAILED |golden_hash.* (PASSED|FAILED)' >> "$E/impl_codes.txt"
rmdir "$LOCK"
echo finished >> "$E/impl_codes.txt"
