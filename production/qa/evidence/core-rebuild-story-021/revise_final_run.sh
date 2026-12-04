#!/usr/bin/env bash
# Story 021 revise: 13 mutants of native/src/kart/kart_body.cpp from revise_mutants.pl.txt (name|intended killer|perl -0 expr),
# one at a time: built, run against the kart suites with gdUnit --continue, the log grepped for "<killer> FAILED", restored
# with git checkout. Then clean-diff check, rebuild, --check, and the final gates in the brief's order (parse, build, --check,
# core_greps, native_exit_safety, full tests/unit, regression on port 24690; item_net re-run alone on failure, TD-014).
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-021
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
F=native/src/kart/kart_body.cpp
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
: > "$E/revise_mutation_codes.txt"
: > "$E/revise_mutation_applied.txt"
while IFS='|' read -r name killer expr; do
  perl -0pi -e "$expr" "$F"
  git diff -U1 "$F" >> "$E/revise_mutation_applied.txt"
  echo "${name}_diff_lines $(git diff -- "$F" | grep -c '^[-+][^-+]')" >> "$E/revise_mutation_codes.txt"
  bash tools/build_native.sh > "$E/revise_mutation_${name}_build.txt" 2>&1; echo "${name}_build $?" >> "$E/revise_mutation_codes.txt"
  "$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit/kart --ignoreHeadlessMode --continue > "$E/revise_mutation_${name}_unit.txt" 2>&1 < /dev/null; echo "${name}_unit $?" >> "$E/revise_mutation_codes.txt"
  sed 's/\x1b\[[0-9;]*m//g' "$E/revise_mutation_${name}_unit.txt" | grep -E ' FAILED' | sed "s/^/${name} /" >> "$E/revise_mutation_codes.txt"
  if sed 's/\x1b\[[0-9;]*m//g' "$E/revise_mutation_${name}_unit.txt" | grep -q "${killer} FAILED"; then echo "${name} KILLED_BY_INTENDED ${killer}" >> "$E/revise_mutation_codes.txt"; else echo "${name} NOT_KILLED_BY_INTENDED ${killer}" >> "$E/revise_mutation_codes.txt"; fi
  git checkout -- "$F"; echo "${name}_restore $?" >> "$E/revise_mutation_codes.txt"
done < "$E/revise_mutants.pl.txt"
echo "diff_after_restore_lines $(git diff -- native/ | wc -l)" >> "$E/revise_mutation_codes.txt"
bash tools/build_native.sh > "$E/revise_mutation_rebuild.txt" 2>&1; echo "rebuild $?" >> "$E/revise_mutation_codes.txt"
bash tools/build_native.sh --check > "$E/revise_mutation_recheck.txt" 2>&1; echo "recheck $?" >> "$E/revise_mutation_codes.txt"
echo finished >> "$E/revise_mutation_codes.txt"
: > "$E/revise_final_codes.txt"
: > "$E/revise_final_parse.txt"
echo "head $(git rev-parse --short HEAD) native_kart_tests_diff_lines $(git diff -- native/ tests/unit/kart/ | wc -l)" >> "$E/revise_final_codes.txt"
for f in tests/unit/kart/kart_body_platform_test.gd tests/unit/kart/kart_body_air_test.gd tests/unit/kart/kart_body_ground_test.gd; do
  "$G" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- "res://$f" >> "$E/revise_final_parse.txt" 2>&1; echo "parse $f $?" >> "$E/revise_final_codes.txt"
done
bash tools/build_native.sh > "$E/revise_final_build.txt" 2>&1; echo "build $?" >> "$E/revise_final_codes.txt"
bash tools/build_native.sh --check > "$E/revise_final_check.txt" 2>&1; echo "check $?" >> "$E/revise_final_codes.txt"
bash tools/core_greps.sh > "$E/revise_final_core_greps.txt" 2>&1; echo "core_greps $?" >> "$E/revise_final_codes.txt"
bash tools/native_exit_safety.sh "$E/revise_final_exit_safety" > "$E/revise_final_exit_safety.txt" 2>&1; echo "exit_safety $?" >> "$E/revise_final_codes.txt"
"$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit --ignoreHeadlessMode > "$E/revise_final_unit.txt" 2>&1; echo "unit $?" >> "$E/revise_final_codes.txt"
sed 's/\x1b\[[0-9;]*m//g' "$E/revise_final_unit.txt" | grep -iE 'Overall Summary| FAILED |golden.* (PASSED|FAILED)' >> "$E/revise_final_codes.txt"
PORT=24690 bash tools/regression.sh "$E/revise_final_regression" > "$E/revise_final_regression.txt" 2>&1; echo "regression $?" >> "$E/revise_final_codes.txt"
grep -E "^(PASS|FAIL|NOT RUN|RESULT)" "$E/revise_final_regression.txt" >> "$E/revise_final_codes.txt"
if grep -qE "^FAIL item_net" "$E/revise_final_regression.txt"; then
  PORT=24690 CHECKS=item_net bash tools/regression.sh "$E/revise_rerun_item_net" > "$E/revise_rerun_item_net.txt" 2>&1; echo "item_net rerun $?" >> "$E/revise_final_codes.txt"
  grep -E "^(PASS|FAIL|NOT RUN|RESULT)" "$E/revise_rerun_item_net.txt" >> "$E/revise_final_codes.txt"
fi
rmdir "$LOCK"
echo finished >> "$E/revise_final_codes.txt"
