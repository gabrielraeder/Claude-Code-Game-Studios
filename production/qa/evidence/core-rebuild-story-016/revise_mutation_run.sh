#!/usr/bin/env bash
# Story 016 revise mutation sanity (the caller holds the shared lock). One mutation at a time, run with gdUnit --continue,
# restored with git checkout; clean diff confirmed, rebuilt, --check. Results in revise_mutation_codes.txt.
#  R1: steering drops the high-speed damp term (native steer_yaw).
#  R2: the native load check no longer refuses drift_yaw_range >= drift_yaw_base.
#  R3: the GDScript load check refuses only drift_yaw_range > drift_yaw_base (equal accepted).
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-016
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
: > "$E/revise_mutation_codes.txt"
: > "$E/revise_mutation_applied.txt"
run_mutation() {
  local name="$1" file="$2" build="$3" suite="$4"
  git diff -U1 "$file" >> "$E/revise_mutation_applied.txt"
  echo "${name}_diff_lines $(git diff -- "$file" | grep -c '^[-+][^-+]')" >> "$E/revise_mutation_codes.txt"
  if [ "$build" = 1 ]; then bash tools/build_native.sh > "$E/revise_mutation_${name}_build.txt" 2>&1; echo "${name}_build $?" >> "$E/revise_mutation_codes.txt"; fi
  "$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a "$suite" --ignoreHeadlessMode --continue > "$E/revise_mutation_${name}_unit.txt" 2>&1; echo "${name}_unit $?" >> "$E/revise_mutation_codes.txt"
  sed 's/\x1b\[[0-9;]*m//g' "$E/revise_mutation_${name}_unit.txt" | grep -E ' FAILED|Overall Summary' | sed "s/^/${name} /" >> "$E/revise_mutation_codes.txt"
  git checkout -- "$file"; echo "${name}_restore $?" >> "$E/revise_mutation_codes.txt"
}
perl -pi -e 's|return p_steer \* vehicle.turn_rate \* low_speed \* damp \* sign|return p_steer * vehicle.turn_rate * low_speed /* MUTATION R1 */ * sign|' native/src/drive/drive_state.cpp
run_mutation R1 native/src/drive/drive_state.cpp 1 res://tests/unit/drive/drive_steer_test.gd
perl -pi -e 's|if \(!\(out.drift_yaw_range < out.drift_yaw_base\)\)|if (false /* MUTATION R2 */ \&\& !(out.drift_yaw_range < out.drift_yaw_base))|' native/src/kart/vehicle_params.cpp
run_mutation R2 native/src/kart/vehicle_params.cpp 1 res://tests/unit/kart/vehicle_data_fork_test.gd
perl -pi -e 's|if not \(drift_yaw_range < drift_yaw_base\):|if not (drift_yaw_range <= drift_yaw_base):  # MUTATION R3|' src/data/vehicle_stats.gd
run_mutation R3 src/data/vehicle_stats.gd 0 res://tests/unit/kart/vehicle_data_fork_test.gd
echo "diff_after_restore_lines $(git diff -- native/ src/ tests/ | wc -l)" >> "$E/revise_mutation_codes.txt"
bash tools/build_native.sh > "$E/revise_mutation_rebuild.txt" 2>&1; echo "rebuild $?" >> "$E/revise_mutation_codes.txt"
bash tools/build_native.sh --check > "$E/revise_mutation_recheck.txt" 2>&1; echo "recheck $?" >> "$E/revise_mutation_codes.txt"
echo finished >> "$E/revise_mutation_codes.txt"
