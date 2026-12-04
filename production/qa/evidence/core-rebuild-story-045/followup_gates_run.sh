#!/usr/bin/env bash
# Follow-up gates (stories 045, 046, 047; one script, used per part), in order on the committed source under the shared
# lock: parse of the changed scripts, tools/build_native.sh --check, tools/core_greps.sh, full tests/unit, then
# tools/regression.sh (10 checks, port 24690). If item_net fails it is re-run alone (TD-014) and both are recorded.
# Usage: followup_gates_run.sh <evidence dir> <prefix> <res path>...   Results in <dir>/<prefix>_codes.txt.
cd "$(dirname "$0")/../../../.." || exit 2
E="$1"; P="$2"; shift 2
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
C="$E/${P}_codes.txt"
: > "$C"; : > "$E/${P}_parse.txt"
echo "head $(git rev-parse --short HEAD) uncommitted_in_changed_files $(git diff HEAD --name-only -- "${@#res://}" | wc -l)" >> "$C"
for f in "$@"; do
  "$G" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- "$f" >> "$E/${P}_parse.txt" 2>&1; echo "parse $f $?" >> "$C"
done
bash tools/build_native.sh --check > "$E/${P}_native_check.txt" 2>&1; echo "build_native_check $?" >> "$C"
bash tools/core_greps.sh > "$E/${P}_core_greps.txt" 2>&1; echo "core_greps $?" >> "$C"
grep -E '^FAIL' "$E/${P}_core_greps.txt" >> "$C"
"$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit --ignoreHeadlessMode > "$E/${P}_unit.txt" 2>&1; echo "unit $?" >> "$C"
sed 's/\x1b\[[0-9;]*m//g' "$E/${P}_unit.txt" | grep -E 'Overall Summary|golden_hash.* (PASSED|FAILED)|> .* FAILED|clock_sync measured sweep' >> "$C"
echo "golden constant $(grep -c '1714af9cda79222b64eff3edd6a6bb7181f44af823f45ae4c13bfe3e785899fc' tests/unit/race/race_sim_drive_wiring_test.gd)" >> "$C"
PORT=24690 bash tools/regression.sh "$E/${P}_regression" > "$E/${P}_regression.txt" 2>&1; echo "regression $?" >> "$C"
grep -E '^(PASS|FAIL|WARN|RESULT)' "$E/${P}_regression.txt" >> "$C"
if grep -q '^FAIL item_net' "$E/${P}_regression.txt"; then
  PORT=24690 CHECKS=item_net bash tools/regression.sh "$E/${P}_rerun_item_net" > "$E/${P}_rerun_item_net.txt" 2>&1; echo "rerun_item_net $?" >> "$C"
  grep -E '^(PASS|FAIL|RESULT)' "$E/${P}_rerun_item_net.txt" >> "$C"
fi
rmdir "$LOCK"
echo finished >> "$C"
