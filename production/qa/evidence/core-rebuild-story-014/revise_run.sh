#!/usr/bin/env bash
# Story 014 revision gates under the shared lock: a 4-mutation scratch build (rebound clamp, E-24 table check, E-24 vehicle
# check, wall_impact_max_angle > 0), restored and rebuilt, then the final gates. Results in revise_codes.txt.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-014
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
KB=native/src/kart/kart_body.cpp
VP=native/src/kart/vehicle_params.cpp
GDU="res://addons/gdUnit4/bin/GdUnitCmdTool.gd"
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
: > "$E/revise_codes.txt"
# Mutations (scratch build only).
sed -i 's/return std::max(dk::REBOUND_FACTOR_MIN, std::min(dk::REBOUND_FACTOR_MAX, rebound));/return rebound;/' "$KB"
sed -i 's/if (!(scrape < dk::WALL_SCRAPE_DRAG_MULT_LIMIT)) {/if (false) {/' "$KB"
sed -i 's/scrape >= (double)DogworksCore::SIM_HZ) {/scrape >= (double)DogworksCore::SIM_HZ * 1e9) {/' "$KB"
sed -i 's/if (!(out.wall_impact_max_angle > 0.0)) {/if (false) {/' "$VP"
{ echo "M1 clamp removed: $(grep -c 'return rebound;' $KB)"; echo "M2 E-24 table check off: $(grep -c 'if (false) {' $KB)";
  echo "M3 E-24 vehicle check off: $(grep -c 'SIM_HZ \* 1e9' $KB)"; echo "M4 max angle > 0 off: $(grep -c 'if (false) {' $VP)"; } > "$E/revise_mutation_applied.txt"
bash tools/build_native.sh > "$E/revise_mutation_build.txt" 2>&1; echo "mutation_build $?" >> "$E/revise_codes.txt"
for t in tests/unit/kart/kart_body_wall_response_test.gd tests/unit/kart/vehicle_data_fork_test.gd tests/unit/collision/surface_and_wall_registries_test.gd; do
  n=$(basename $t .gd)
  "$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 $GDU -a res://$t --ignoreHeadlessMode --continue > "$E/revise_mutation_$n.txt" 2>&1; echo "mutation_$n $?" >> "$E/revise_codes.txt"
done
git checkout -- "$KB" "$VP"
git diff --quiet -- "$KB" "$VP"; echo "restored_clean $?" >> "$E/revise_codes.txt"
# Final gates on the committed source.
bash tools/build_native.sh > "$E/revise_build.txt" 2>&1; echo "build $?" >> "$E/revise_codes.txt"
bash tools/build_native.sh --check > "$E/revise_check.txt" 2>&1; echo "check $?" >> "$E/revise_codes.txt"
bash tools/core_greps.sh > "$E/revise_core_greps.txt" 2>&1; echo "core_greps $?" >> "$E/revise_codes.txt"
bash tools/native_exit_safety.sh "$E/revise_exit_safety" > "$E/revise_exit_safety.txt" 2>&1; echo "exit_safety $?" >> "$E/revise_codes.txt"
"$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 $GDU -a res://tests/unit --ignoreHeadlessMode > "$E/revise_unit.txt" 2>&1; echo "unit $?" >> "$E/revise_codes.txt"
PORT=24690 bash tools/regression.sh "$E/revise_regression" > "$E/revise_regression.txt" 2>&1; echo "regression $?" >> "$E/revise_codes.txt"
rmdir "$LOCK"
echo finished >> "$E/revise_codes.txt"
