#!/usr/bin/env bash
# Story 016 mutation sanity: scratch mutations of native/src/drive/drive_state.cpp, one at a time, each built and run against
# the drift suite (gdUnit --continue), then restored with git checkout. Clean diff confirmed, rebuilt, --check.
# Run while the caller holds the shared lock.
#  M1: the start steer gate compared at double precision (float32 casts removed): steer 0.30 starts a drift.
#  M2: the start speed gate is >= instead of >: speed 12.0 starts a drift.
#  M3: the charge ignores steering into the drift (charge rate always 1).
#  M4: the drift yaw clamps the raw steer, not steer x drift_dir (a right drift steers the wrong way).
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-016
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
F=native/src/drive/drive_state.cpp
: > "$E/mutation_codes.txt"
: > "$E/mutation_applied.txt"
run_mutation() {
  local name="$1"
  git diff -U1 "$F" >> "$E/mutation_applied.txt"
  echo "${name}_diff_lines $(git diff -- "$F" | grep -c '^[-+][^-+]')" >> "$E/mutation_codes.txt"
  bash tools/build_native.sh > "$E/mutation_${name}_build.txt" 2>&1; echo "${name}_build $?" >> "$E/mutation_codes.txt"
  "$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit/drive/drive_drift_test.gd --ignoreHeadlessMode --continue > "$E/mutation_${name}_unit.txt" 2>&1; echo "${name}_unit $?" >> "$E/mutation_codes.txt"
  sed 's/\x1b\[[0-9;]*m//g' "$E/mutation_${name}_unit.txt" | grep -E ' FAILED|Overall Summary' | sed "s/^/${name} /" >> "$E/mutation_codes.txt"
  git checkout -- "$F"; echo "${name}_restore $?" >> "$E/mutation_codes.txt"
}
perl -pi -e 's|std::fabs\(\(float\)steer\) > \(float\)vehicle.drift_start_steer|std::fabs(steer) > vehicle.drift_start_steer /* MUTATION M1 */|' "$F"
run_mutation M1
perl -pi -e 's|snapshot.speed > vehicle.drift_min_speed\)|snapshot.speed >= vehicle.drift_min_speed /* MUTATION M2 */)|' "$F"
run_mutation M2
perl -pi -e 's|\(into > 0.0 \? into : 0.0\)|0.0 /* MUTATION M3 */|' "$F"
run_mutation M3
perl -pi -e 's|clamp_d\(steer \* dir, -1.0, 1.0\)|clamp_d(steer /* MUTATION M4 */, -1.0, 1.0)|' "$F"
run_mutation M4
echo "diff_after_restore_lines $(git diff -- native/ | wc -l)" >> "$E/mutation_codes.txt"
bash tools/build_native.sh > "$E/mutation_rebuild.txt" 2>&1; echo "rebuild $?" >> "$E/mutation_codes.txt"
bash tools/build_native.sh --check > "$E/mutation_recheck.txt" 2>&1; echo "recheck $?" >> "$E/mutation_codes.txt"
echo finished >> "$E/mutation_codes.txt"
