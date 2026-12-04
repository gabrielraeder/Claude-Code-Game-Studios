#!/usr/bin/env bash
# Story 021: mutation pass (10 mutants of native/src/kart/kart_body.cpp, one at a time, built and run against the kart suites
# with gdUnit --continue, each restored with git checkout), clean-diff check, rebuild, --check; then the final gates on the
# committed source in the brief's order: parse, build, --check, core_greps, native_exit_safety, full tests/unit, regression
# (port 24690, never 24680; item_net re-run alone on failure, TD-014). All under the shared lock. Codes in final_codes.txt.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-021
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
F=native/src/kart/kart_body.cpp
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
: > "$E/mutation_codes.txt"
: > "$E/mutation_applied.txt"
run_mutation() {
  local name="$1" killer="$2"
  git diff -U1 "$F" >> "$E/mutation_applied.txt"
  echo "${name}_diff_lines $(git diff -- "$F" | grep -c '^[-+][^-+]')" >> "$E/mutation_codes.txt"
  bash tools/build_native.sh > "$E/mutation_${name}_build.txt" 2>&1; echo "${name}_build $?" >> "$E/mutation_codes.txt"
  "$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit/kart --ignoreHeadlessMode --continue > "$E/mutation_${name}_unit.txt" 2>&1; echo "${name}_unit $?" >> "$E/mutation_codes.txt"
  sed 's/\x1b\[[0-9;]*m//g' "$E/mutation_${name}_unit.txt" | grep -E ' FAILED' | sed "s/^/${name} /" >> "$E/mutation_codes.txt"
  if sed 's/\x1b\[[0-9;]*m//g' "$E/mutation_${name}_unit.txt" | grep -q "${killer} FAILED"; then echo "${name} KILLED_BY_INTENDED ${killer}" >> "$E/mutation_codes.txt"; else echo "${name} NOT_KILLED_BY_INTENDED ${killer}" >> "$E/mutation_codes.txt"; fi
  git checkout -- "$F"; echo "${name}_restore $?" >> "$E/mutation_codes.txt"
}
perl -pi -e 's/^\t\tcarry_on_platform\(query, p_t, start_heading\);/\t\t\/\/ MUTATION M1: no platform carry/' "$F"
run_mutation M1 test_parked_on_a_disc_turning_1_rad_s_keeps_radius_and_turns_with_it
perl -pi -e 's/^\tr_heading = to_f\(mul_d\(d\.rot, to_d\(r_heading\)\)\);/\t\/\/ MUTATION M2: heading not turned by D/' "$F"
run_mutation M2 test_parked_on_a_disc_turning_1_rad_s_keeps_radius_and_turns_with_it
perl -pi -e 's/^\tvelocity = to_f\(mul_d\(d\.rot, to_d\(velocity\)\)\);/\t\/\/ MUTATION M3: velocity not turned by D/' "$F"
run_mutation M3 test_kart_driving_on_a_turning_disc_keeps_its_velocity_relative_to_the_disc
perl -pi -e 's/^\t\tprev_contact_point = to_f\(delta_point\(d, to_d\(prev_contact_point\)\)\);/\t\t\/\/ MUTATION M4: contact point not carried/' "$F"
run_mutation M4 test_parked_on_a_translating_platform_has_zero_relative_drift
perl -pi -e 's/^\t\tvelocity \+= support_velocity;/\t\t\/\/ MUTATION M5: no fold at takeoff/' "$F"
run_mutation M5 test_takeoff_from_a_platform_folds_its_velocity_in_once
perl -pi -e 's/^\t\tvelocity -= support_velocity - new_up \* support_velocity\.dot\(new_up\);/\t\t\/\/ MUTATION M6: no landing subtraction/' "$F"
run_mutation M6 test_hop_off_a_translating_platform_and_landing_back_keeps_the_relative_speed
perl -pi -e 's/^\t\t\tadd_knock\(p_c\.n_h \* \(real_t\)shove\);/\t\t\tvelocity += p_c.n_h * (real_t)shove; \/\/ MUTATION M7/' "$F"
run_mutation M7 test_mover_moving_into_a_parked_kart_starts_inside_and_shoves_knock_not_velocity
perl -pi -e 's/^\t\tknock \*= \(real_t\)\(vehicle\.bump_knock_max \/ len\);/\t\t\/\/ MUTATION M8: no knock cap/' "$F"
run_mutation M8 test_fast_mover_shove_is_capped_at_bump_knock_max_for_cart_and_bike
perl -pi -e 's/^\t\tmotion \+= knock \* \(real_t\)dt;/\t\t\/\/ MUTATION M9: knock not in the motion/' "$F"
run_mutation M9 test_knock_moves_the_kart_and_decays_after_the_shove
perl -pi -e 's/^\t\tknock \*= \(real_t\)std::exp\(-vehicle\.bump_knock_decay \* dt\);/\t\t\/\/ MUTATION M10: no knock decay/' "$F"
run_mutation M10 test_knock_moves_the_kart_and_decays_after_the_shove
echo "diff_after_restore_lines $(git diff -- native/ | wc -l)" >> "$E/mutation_codes.txt"
bash tools/build_native.sh > "$E/mutation_rebuild.txt" 2>&1; echo "rebuild $?" >> "$E/mutation_codes.txt"
bash tools/build_native.sh --check > "$E/mutation_recheck.txt" 2>&1; echo "recheck $?" >> "$E/mutation_codes.txt"
echo finished >> "$E/mutation_codes.txt"
# Final gates.
: > "$E/final_codes.txt"
: > "$E/final_parse.txt"
echo "head $(git rev-parse --short HEAD) native_kart_tests_diff_lines $(git diff -- native/ tests/unit/kart/ | wc -l)" >> "$E/final_codes.txt"
for f in tests/unit/kart/kart_body_platform_test.gd tests/unit/kart/kart_body_air_test.gd tests/unit/kart/kart_body_ground_test.gd; do
  "$G" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- "res://$f" >> "$E/final_parse.txt" 2>&1; echo "parse $f $?" >> "$E/final_codes.txt"
done
bash tools/build_native.sh > "$E/final_build.txt" 2>&1; echo "build $?" >> "$E/final_codes.txt"
bash tools/build_native.sh --check > "$E/final_check.txt" 2>&1; echo "check $?" >> "$E/final_codes.txt"
bash tools/core_greps.sh > "$E/final_core_greps.txt" 2>&1; echo "core_greps $?" >> "$E/final_codes.txt"
bash tools/native_exit_safety.sh "$E/final_exit_safety" > "$E/final_exit_safety.txt" 2>&1; echo "exit_safety $?" >> "$E/final_codes.txt"
"$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit --ignoreHeadlessMode > "$E/final_unit.txt" 2>&1; echo "unit $?" >> "$E/final_codes.txt"
sed 's/\x1b\[[0-9;]*m//g' "$E/final_unit.txt" | grep -iE 'Overall Summary| FAILED |golden.* (PASSED|FAILED)' >> "$E/final_codes.txt"
PORT=24690 bash tools/regression.sh "$E/final_regression" > "$E/final_regression.txt" 2>&1; echo "regression $?" >> "$E/final_codes.txt"
grep -E "^(PASS|FAIL|NOT RUN|RESULT)" "$E/final_regression.txt" >> "$E/final_codes.txt"
if grep -qE "^FAIL item_net" "$E/final_regression.txt"; then
  PORT=24690 CHECKS=item_net bash tools/regression.sh "$E/final_rerun_item_net" > "$E/final_rerun_item_net.txt" 2>&1; echo "item_net rerun $?" >> "$E/final_codes.txt"
  grep -E "^(PASS|FAIL|NOT RUN|RESULT)" "$E/final_rerun_item_net.txt" >> "$E/final_codes.txt"
fi
rmdir "$LOCK"
echo finished >> "$E/final_codes.txt"
