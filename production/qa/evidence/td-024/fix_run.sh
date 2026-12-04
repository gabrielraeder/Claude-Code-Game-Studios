#!/usr/bin/env bash
# TD-024 fix run under the shared lock: --check (native unchanged since impl_run), parse the changed .gd files, then the new suite.
# (--continue). Codes in fix_codes.txt.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/td-024
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
: > "$E/fix_codes.txt"
: > "$E/fix_parse.txt"
# build skipped: native unchanged since impl_run
bash tools/build_native.sh --check > "$E/fix_check.txt" 2>&1; echo "check $?" >> "$E/fix_codes.txt"
for f in src/core/race_layout.gd tests/unit/race/race_layout_test.gd tests/unit/kart/kart_types_and_pack_native_test.gd tests/unit/race/race_sim_snapshot_fields_test.gd; do
  "$G" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- "res://$f" >> "$E/fix_parse.txt" 2>&1; echo "parse $f $?" >> "$E/fix_codes.txt"
done
"$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit/race/race_sim_snapshot_fields_test.gd --ignoreHeadlessMode --continue > "$E/fix_unit.txt" 2>&1; echo "unit $?" >> "$E/fix_codes.txt"
sed 's/\x1b\[[0-9;]*m//g' "$E/fix_unit.txt" | grep -E 'Overall Summary| FAILED |golden' >> "$E/fix_codes.txt"
rmdir "$LOCK"
echo finished >> "$E/fix_codes.txt"
