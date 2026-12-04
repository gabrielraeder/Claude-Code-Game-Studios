#!/usr/bin/env bash
# Story 018: the final full tests/unit run failed only in tests/unit/networking/snapshot_codec_test.gd (4 failures, story 043's
# untracked in-flight suite run by a parallel agent; not this story's files). Re-run the full tests/unit later, under the
# shared lock, on the same story 018 source, and record it. Results in rerun_unit_codes.txt.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-018
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
: > "$E/rerun_unit_codes.txt"
echo "head $(git rev-parse --short HEAD) drive_diff_lines $(git diff -- native/src/drive/ tests/unit/drive/ | wc -l) networking_status $(git status --short tests/unit/networking/ | head -1)" >> "$E/rerun_unit_codes.txt"
bash tools/build_native.sh --check > "$E/rerun_unit_check.txt" 2>&1; echo "check $?" >> "$E/rerun_unit_codes.txt"
"$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit --ignoreHeadlessMode > "$E/rerun_unit.txt" 2>&1; echo "unit $?" >> "$E/rerun_unit_codes.txt"
sed 's/\x1b\[[0-9;]*m//g' "$E/rerun_unit.txt" | grep -E 'Overall Summary| FAILED |golden_hash.* (PASSED|FAILED)' >> "$E/rerun_unit_codes.txt"
rmdir "$LOCK"
echo finished >> "$E/rerun_unit_codes.txt"
