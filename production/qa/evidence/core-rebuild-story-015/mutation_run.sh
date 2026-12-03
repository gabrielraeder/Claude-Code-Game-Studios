#!/usr/bin/env bash
# Story 015 mutation sanity: three scratch mutations of native/src/kart/kart_body.cpp, one at a time, each built and run against
# the air suite (gdUnit --continue), then restored with git checkout. Clean diff confirmed, rebuilt, --check. Under the shared lock.
#  M1: the landing keeps the velocity component along the new up (the along-up removal skipped).
#  M2: the landing does not take the landing contact (surface, normal, support stay those of the last ground).
#  M3: the hop applies the ride_max_gap ceiling on its own tick (the clamp is not bypassed).
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-015
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
F=native/src/kart/kart_body.cpp
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
: > "$E/mutation_codes.txt"
: > "$E/mutation_applied.txt"
run_mutation() {
  local name="$1"
  git diff -U1 "$F" >> "$E/mutation_applied.txt"
  echo "${name}_diff_lines $(git diff -- "$F" | grep -c '^[-+][^-+]')" >> "$E/mutation_codes.txt"
  bash tools/build_native.sh > "$E/mutation_${name}_build.txt" 2>&1; echo "${name}_build $?" >> "$E/mutation_codes.txt"
  "$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit/kart/kart_body_air_test.gd --ignoreHeadlessMode --continue > "$E/mutation_${name}_unit.txt" 2>&1; echo "${name}_unit $?" >> "$E/mutation_codes.txt"
  sed 's/\x1b\[[0-9;]*m//g' "$E/mutation_${name}_unit.txt" | grep -E ' FAILED' | sed "s/^/${name} /" >> "$E/mutation_codes.txt"
  git checkout -- "$F"; echo "${name}_restore $?" >> "$E/mutation_codes.txt"
}
sed -i 's|^\tvelocity -= new_up \* velocity.dot(new_up);|\t// MUTATION M1: along-up removal skipped|' "$F"
run_mutation M1
perl -0pi -e 's|\t\t\tcommit_contact\(contact\);\n(\t\t\ttarget_up = ground_normal;\n\t\t\tland\(contact\);)|\t\t\t// MUTATION M2: landing contact not taken\n$1|' "$F"
run_mutation M2
sed -i 's|const double offset = std::max(0.0, p_c.gap + ride_velocity \* p_dt);|const double offset = std::min(vehicle.ride_max_gap, std::max(0.0, p_c.gap + ride_velocity * p_dt)); // MUTATION M3|' "$F"
run_mutation M3
echo "diff_after_restore_lines $(git diff -- native/ | wc -l)" >> "$E/mutation_codes.txt"
bash tools/build_native.sh > "$E/mutation_rebuild.txt" 2>&1; echo "rebuild $?" >> "$E/mutation_codes.txt"
bash tools/build_native.sh --check > "$E/mutation_recheck.txt" 2>&1; echo "recheck $?" >> "$E/mutation_codes.txt"
rmdir "$LOCK"
echo finished >> "$E/mutation_codes.txt"
