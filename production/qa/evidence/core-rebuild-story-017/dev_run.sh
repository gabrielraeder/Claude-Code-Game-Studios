#!/usr/bin/env bash
# Story 017 dev run under the shared lock: build, --check, import (the new suite's .uid), parse, drive/kart/race suites.
# Run twice: dev_codes_first.txt (4 test failures: slack and step-count errors in the new suite, fixed in the suite only) and
# dev_codes.txt (the second run, build and import skipped because no native source changed between the runs).
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-017
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
: > "$E/dev_codes.txt"; : > "$E/dev_parse.txt"
bash tools/build_native.sh > "$E/dev_build.txt" 2>&1; echo "build $?" >> "$E/dev_codes.txt"
bash tools/build_native.sh --check > "$E/dev_check.txt" 2>&1; echo "check $?" >> "$E/dev_codes.txt"

"$G" --headless --path . --import > "$E/dev_import.txt" 2>&1; echo "import $?" >> "$E/dev_codes.txt"
for f in tests/unit/drive/drive_drift_end_test.gd tests/unit/drive/drive_drift_test.gd tests/unit/drive/drive_steer_test.gd; do
  "$G" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- "res://$f" >> "$E/dev_parse.txt" 2>&1; echo "parse $f $?" >> "$E/dev_codes.txt"
done
"$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit/drive -a res://tests/unit/kart -a res://tests/unit/race --ignoreHeadlessMode --continue > "$E/dev_unit.txt" 2>&1; echo "unit $?" >> "$E/dev_codes.txt"
sed 's/\x1b\[[0-9;]*m//g' "$E/dev_unit.txt" | grep -E 'Overall Summary|FAILED|golden hash changed' | head -40 >> "$E/dev_codes.txt"
rmdir "$LOCK"
echo finished >> "$E/dev_codes.txt"
