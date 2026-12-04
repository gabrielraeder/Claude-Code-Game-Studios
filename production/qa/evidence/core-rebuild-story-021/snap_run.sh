#!/usr/bin/env bash
# Story 021 follow-up (owner decision 2026-12-04): knock snaps to exactly zero below KNOCK_SNAP_SPEED. Run while holding
# godot.lock (taken by the caller; released here at the end). Builds the fix and runs the kart suites; then 2 mutants from
# snap_mutants.pl.txt (name|intended killer|perl -0 expr) applied to the uncommitted fix, each restored from a copy (the fix
# is not committed yet, so not git checkout) and compared with cmp; rebuild, --check; then the gates in the brief's order
# (parse, build, --check, core_greps, native_exit_safety, full tests/unit, regression on port 24690; item_net re-run alone
# on failure, TD-014).
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-021
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
F=native/src/kart/kart_body.cpp
KEEP="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/kart_body.cpp.snapfix"
: > "$E/snap_impl_codes.txt"
bash tools/build_native.sh > "$E/snap_impl_build.txt" 2>&1; echo "build $?" >> "$E/snap_impl_codes.txt"
bash tools/build_native.sh --check > "$E/snap_impl_check.txt" 2>&1; echo "check $?" >> "$E/snap_impl_codes.txt"
"$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit/kart --ignoreHeadlessMode --continue > "$E/snap_impl_unit.txt" 2>&1 < /dev/null; echo "unit_kart $?" >> "$E/snap_impl_codes.txt"
sed 's/\x1b\[[0-9;]*m//g' "$E/snap_impl_unit.txt" | grep -E 'Overall Summary| FAILED|knock_decays_to_exactly_zero.*(PASSED|FAILED)' >> "$E/snap_impl_codes.txt"
echo finished >> "$E/snap_impl_codes.txt"
cp "$F" "$KEEP"
: > "$E/snap_mutation_codes.txt"
: > "$E/snap_mutation_applied.txt"
while IFS='|' read -r name killer expr; do
  perl -0pi -e "$expr" "$F"
  diff -U1 "$KEEP" "$F" >> "$E/snap_mutation_applied.txt"
  echo "${name}_diff_lines $(diff "$KEEP" "$F" | grep -c '^[<>]')" >> "$E/snap_mutation_codes.txt"
  bash tools/build_native.sh > "$E/snap_mutation_${name}_build.txt" 2>&1; echo "${name}_build $?" >> "$E/snap_mutation_codes.txt"
  "$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit/kart --ignoreHeadlessMode --continue > "$E/snap_mutation_${name}_unit.txt" 2>&1 < /dev/null; echo "${name}_unit $?" >> "$E/snap_mutation_codes.txt"
  sed 's/\x1b\[[0-9;]*m//g' "$E/snap_mutation_${name}_unit.txt" | grep -E ' FAILED' | sed "s/^/${name} /" >> "$E/snap_mutation_codes.txt"
  if sed 's/\x1b\[[0-9;]*m//g' "$E/snap_mutation_${name}_unit.txt" | grep -q "${killer} FAILED"; then echo "${name} KILLED_BY_INTENDED ${killer}" >> "$E/snap_mutation_codes.txt"; else echo "${name} NOT_KILLED_BY_INTENDED ${killer}" >> "$E/snap_mutation_codes.txt"; fi
  cp "$KEEP" "$F"; echo "${name}_restore $?" >> "$E/snap_mutation_codes.txt"
done < "$E/snap_mutants.pl.txt"
cmp -s "$KEEP" "$F"; echo "restored_equals_fix $? (0 = identical)" >> "$E/snap_mutation_codes.txt"
bash tools/build_native.sh > "$E/snap_mutation_rebuild.txt" 2>&1; echo "rebuild $?" >> "$E/snap_mutation_codes.txt"
bash tools/build_native.sh --check > "$E/snap_mutation_recheck.txt" 2>&1; echo "recheck $?" >> "$E/snap_mutation_codes.txt"
echo finished >> "$E/snap_mutation_codes.txt"
: > "$E/snap_final_codes.txt"
: > "$E/snap_final_parse.txt"
echo "head $(git rev-parse --short HEAD) native_diff_lines $(git diff -- native/ | wc -l)" >> "$E/snap_final_codes.txt"
for f in tests/unit/kart/kart_body_platform_test.gd tests/unit/kart/kart_body_air_test.gd tests/unit/kart/kart_body_ground_test.gd; do
  "$G" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- "res://$f" >> "$E/snap_final_parse.txt" 2>&1; echo "parse $f $?" >> "$E/snap_final_codes.txt"
done
bash tools/build_native.sh > "$E/snap_final_build.txt" 2>&1; echo "build $?" >> "$E/snap_final_codes.txt"
bash tools/build_native.sh --check > "$E/snap_final_check.txt" 2>&1; echo "check $?" >> "$E/snap_final_codes.txt"
bash tools/core_greps.sh > "$E/snap_final_core_greps.txt" 2>&1; echo "core_greps $?" >> "$E/snap_final_codes.txt"
bash tools/native_exit_safety.sh "$E/snap_final_exit_safety" > "$E/snap_final_exit_safety.txt" 2>&1; echo "exit_safety $?" >> "$E/snap_final_codes.txt"
"$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit --ignoreHeadlessMode > "$E/snap_final_unit.txt" 2>&1 < /dev/null; echo "unit $?" >> "$E/snap_final_codes.txt"
sed 's/\x1b\[[0-9;]*m//g' "$E/snap_final_unit.txt" | grep -iE 'Overall Summary| FAILED |golden.* (PASSED|FAILED)' >> "$E/snap_final_codes.txt"
PORT=24690 bash tools/regression.sh "$E/snap_final_regression" > "$E/snap_final_regression.txt" 2>&1; echo "regression $?" >> "$E/snap_final_codes.txt"
grep -E "^(PASS|FAIL|NOT RUN|RESULT)" "$E/snap_final_regression.txt" >> "$E/snap_final_codes.txt"
if grep -qE "^FAIL item_net" "$E/snap_final_regression.txt"; then
  PORT=24690 CHECKS=item_net bash tools/regression.sh "$E/snap_rerun_item_net" > "$E/snap_rerun_item_net.txt" 2>&1; echo "item_net rerun $?" >> "$E/snap_final_codes.txt"
  grep -E "^(PASS|FAIL|NOT RUN|RESULT)" "$E/snap_rerun_item_net.txt" >> "$E/snap_final_codes.txt"
fi
rmdir "$LOCK"; echo "lock_released $?" >> "$E/snap_final_codes.txt"
echo finished >> "$E/snap_final_codes.txt"
