#!/usr/bin/env bash
# Story 017 mutation sanity under the shared lock. One mutation of drive_state.cpp at a time: rebuild, run the new suite with
# gdUnit --continue (a non-zero unit code means the mutation was caught), restore with git checkout. After the last one the
# clean diff is confirmed, the clean source rebuilt and --check run before the lock is released.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-017
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
F=native/src/drive/drive_state.cpp
SUITE=res://tests/unit/drive/drive_drift_end_test.gd
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
: > "$E/mutation_codes.txt"
mutate() {
  local name="$1" expr="$2"
  sed -i "$expr" "$F"
  echo "$name changed_lines $(git diff -U0 -- "$F" | grep -c '^+[^+]')" >> "$E/mutation_codes.txt"
  bash tools/build_native.sh > "$E/mutation_${name}_build.txt" 2>&1; echo "${name}_build $?" >> "$E/mutation_codes.txt"
  "$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a "$SUITE" --ignoreHeadlessMode --continue > "$E/mutation_${name}_unit.txt" 2>&1; echo "${name}_unit $?" >> "$E/mutation_codes.txt"
  sed 's/\x1b\[[0-9;]*m//g' "$E/mutation_${name}_unit.txt" | grep -E ' FAILED [0-9]+ms|Overall Summary' | sed "s/^/  $name: /" >> "$E/mutation_codes.txt"
  git checkout -- "$F"
}
mutate surface_end_pays 's/\t\tend_drift(false);/\t\tend_drift(true);/'
mutate merge_adds 's/boost_time = seconds > boost_time ? seconds : boost_time;/boost_time = boost_time + seconds;/'
mutate end_speed_le 's/snapshot.speed < vehicle.drift_min_speed/snapshot.speed <= vehicle.drift_min_speed/'
mutate air_drift_uses_drift_yaw '/^double DriveState::step_yaw/,/^}/ s/if (!snapshot.grounded) {/if (!snapshot.grounded \&\& !drifting) {/'
mutate no_surface_counter 's/\t\tsurface_drift_ends++;//'
mutate no_takeoff_seed 's/\tif (was_grounded) {/\tif (!was_grounded \&\& was_grounded) {/'
echo "clean_diff_lines $(git diff -- native/ | wc -l)" >> "$E/mutation_codes.txt"
bash tools/build_native.sh > "$E/mutation_restore_build.txt" 2>&1; echo "restore_build $?" >> "$E/mutation_codes.txt"
bash tools/build_native.sh --check > "$E/mutation_restore_check.txt" 2>&1; echo "restore_check $?" >> "$E/mutation_codes.txt"
rmdir "$LOCK"
echo finished >> "$E/mutation_codes.txt"
