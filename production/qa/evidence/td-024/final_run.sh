#!/usr/bin/env bash
# TD-024 final gates, in the brief's order, under the shared lock: parse every changed .gd, build, --check, core_greps,
# native_exit_safety, full tests/unit, regression (port 24690, never 24680; item_net re-run alone on failure, TD-014).
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/td-024
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
: > "$E/final_codes.txt"
: > "$E/final_parse.txt"
for f in src/core/race_layout.gd tests/unit/race/race_layout_test.gd tests/unit/kart/kart_types_and_pack_native_test.gd tests/unit/race/race_sim_snapshot_fields_test.gd; do
  "$G" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- "res://$f" >> "$E/final_parse.txt" 2>&1; echo "parse $f $?" >> "$E/final_codes.txt"
done
bash tools/build_native.sh > "$E/final_build.txt" 2>&1; echo "build $?" >> "$E/final_codes.txt"
bash tools/build_native.sh --check > "$E/final_check.txt" 2>&1; echo "check $?" >> "$E/final_codes.txt"
bash tools/core_greps.sh > "$E/final_core_greps.txt" 2>&1; echo "core_greps $?" >> "$E/final_codes.txt"
bash tools/native_exit_safety.sh "$E/final_exit_safety" > "$E/final_exit_safety.txt" 2>&1; echo "exit_safety $?" >> "$E/final_codes.txt"
"$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit --ignoreHeadlessMode --continue > "$E/final_unit.txt" 2>&1; echo "unit $?" >> "$E/final_codes.txt"
sed 's/\x1b\[[0-9;]*m//g' "$E/final_unit.txt" | grep -E 'Overall Summary| FAILED |golden hash changed' >> "$E/final_codes.txt"
PORT=24690 bash tools/regression.sh "$E/final_regression" > "$E/final_regression.txt" 2>&1; echo "regression $?" >> "$E/final_codes.txt"
grep -E "^(PASS|FAIL|NOT RUN|RESULT)" "$E/final_regression.txt" >> "$E/final_codes.txt"
if grep -qE "^FAIL item_net" "$E/final_regression.txt"; then
  PORT=24690 CHECKS=item_net bash tools/regression.sh "$E/final_rerun_item_net" > "$E/final_rerun_item_net.txt" 2>&1; echo "item_net rerun $?" >> "$E/final_codes.txt"
  grep -E "^(PASS|FAIL|NOT RUN|RESULT)" "$E/final_rerun_item_net.txt" >> "$E/final_codes.txt"
fi
rmdir "$LOCK"
echo finished >> "$E/final_codes.txt"
