#!/usr/bin/env bash
# Story 046 review revise final gates, clean re-run after a duplicate background chain (see clean_final_note in the report) (RemoteKartView, RemoteKartSet) on the committed source, under the shared lock. Results in final_codes.txt.
# Adapted from core-rebuild-story-045/final_run.sh. GDScript-only story (src/networking/remote_kart_view.gd, remote_kart_set.gd,
# tests/unit/networking/remote_kart_view_test.gd): no native build; build_native.sh --check still runs so the unit run is known
# to use a DLL matching the sources. Port 24690 for the regression (never 24680). If item_net fails, it is re-run alone
# (TD-014 flake) and both results are recorded.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-046
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
: > "$E/clean_final_codes.txt"
: > "$E/clean_final_parse.txt"
echo "head $(git rev-parse --short HEAD) story_files_diff_lines $(git diff HEAD -- src/networking/remote_kart_view.gd src/networking/remote_kart_set.gd tests/unit/networking/remote_kart_view_test.gd | wc -l)" >> "$E/clean_final_codes.txt"
for f in src/networking/remote_kart_view.gd src/networking/remote_kart_set.gd tests/unit/networking/remote_kart_view_test.gd; do
  "$G" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- "res://$f" >> "$E/clean_final_parse.txt" 2>&1; echo "parse $f $?" >> "$E/clean_final_codes.txt"
done
bash tools/build_native.sh --check > "$E/clean_final_check.txt" 2>&1; echo "check $?" >> "$E/clean_final_codes.txt"
bash tools/core_greps.sh > "$E/clean_final_core_greps.txt" 2>&1; echo "core_greps $?" >> "$E/clean_final_codes.txt"
"$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit --ignoreHeadlessMode > "$E/clean_final_unit.txt" 2>&1; echo "unit $?" >> "$E/clean_final_codes.txt"
sed 's/\x1b\[[0-9;]*m//g' "$E/clean_final_unit.txt" | grep -E 'Overall Summary|golden_hash.* (PASSED|FAILED)|remote_kart_view_test.gd > .* (PASSED|FAILED)|> .* FAILED' >> "$E/clean_final_codes.txt"
PORT=24690 bash tools/regression.sh "$E/clean_final_regression" > "$E/clean_final_regression.txt" 2>&1; echo "regression $?" >> "$E/clean_final_codes.txt"
grep -E '^(PASS|FAIL|WARN|RESULT)' "$E/clean_final_regression.txt" >> "$E/clean_final_codes.txt"
if grep -q '^FAIL item_net' "$E/clean_final_regression.txt"; then
  PORT=24690 CHECKS=item_net bash tools/regression.sh "$E/clean_rerun_item_net" > "$E/clean_rerun_item_net.txt" 2>&1; echo "rerun_item_net $?" >> "$E/clean_final_codes.txt"
  grep -E '^(PASS|FAIL|RESULT)' "$E/clean_rerun_item_net.txt" >> "$E/clean_final_codes.txt"
fi
rmdir "$LOCK"
echo finished >> "$E/clean_final_codes.txt"
