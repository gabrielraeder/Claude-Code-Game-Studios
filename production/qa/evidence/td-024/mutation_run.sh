#!/usr/bin/env bash
# TD-024 mutation pass: 10 mutants of the TD-024 native lines (race_sim.cpp, kart_body.cpp), one at a time, built and run against
# tests/unit/race/race_sim_snapshot_fields_test.gd with gdUnit --continue, each restored from a backup copy taken before the
# pass (the sources are uncommitted, so git checkout would drop the TD-024 change). Then rebuild and --check on the restored tree.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/td-024
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
BK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/td024_backup"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
RS=native/src/race/race_sim.cpp
KB=native/src/kart/kart_body.cpp
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
mkdir -p "$BK"; cp "$RS" "$BK/race_sim.cpp"; cp "$KB" "$BK/kart_body.cpp"
: > "$E/mutation_codes.txt"
: > "$E/mutation_applied.txt"
run_mutation() {
  local name="$1" file="$2" killer="$3"
  diff -U1 "$BK/$(basename "$file")" "$file" >> "$E/mutation_applied.txt"
  echo "${name}_diff_lines $(diff "$BK/$(basename "$file")" "$file" | grep -c '^[<>]')" >> "$E/mutation_codes.txt"
  bash tools/build_native.sh > "$E/mutation_${name}_build.txt" 2>&1; echo "${name}_build $?" >> "$E/mutation_codes.txt"
  "$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit/race/race_sim_snapshot_fields_test.gd --ignoreHeadlessMode --continue > "$E/mutation_${name}_unit.txt" 2>&1; echo "${name}_unit $?" >> "$E/mutation_codes.txt"
  sed 's/\x1b\[[0-9;]*m//g' "$E/mutation_${name}_unit.txt" | grep -E ' FAILED' | sed "s/^/${name} /" >> "$E/mutation_codes.txt"
  if sed 's/\x1b\[[0-9;]*m//g' "$E/mutation_${name}_unit.txt" | grep -q "${killer} FAILED"; then echo "${name} KILLED_BY_INTENDED ${killer}" >> "$E/mutation_codes.txt"; else echo "${name} NOT_KILLED_BY_INTENDED ${killer}" >> "$E/mutation_codes.txt"; fi
  cp "$BK/$(basename "$file")" "$file"; echo "${name}_restore $?" >> "$E/mutation_codes.txt"
}
perl -pi -e 's/^\tp_row\[rl::SNAP_GROUNDED\] = st\.grounded;/\tp_row[rl::SNAP_GROUNDED] = 0.0f; \/\/ MUTATION M1/' "$RS"
run_mutation M1 "$RS" test_grounded_follows_the_body_through_takeoff_and_landing
perl -pi -e 's/^\t\tgrounded \? 1\.0f : 0\.0f, 0\.0f, hop_airborne/\t\t1.0f, 0.0f, hop_airborne/' "$KB"
run_mutation M2 "$KB" test_grounded_follows_the_body_through_takeoff_and_landing
perl -pi -e 's/0\.0f, hop_airborne \? 1\.0f : 0\.0f, 0\.0f/0.0f, 0.0f, 0.0f/' "$KB"
run_mutation M3 "$KB" test_body_row_carries_grounded_and_hop_airborne_of_a_hop
perl -pi -e 's/^\tp_row\[rl::SNAP_HOP_AIRBORNE\] = st\.hop_airborne;/\tp_row[rl::SNAP_HOP_AIRBORNE] = 1.0f - st.grounded; \/\/ MUTATION M4/' "$RS"
run_mutation M4 "$RS" test_hop_airborne_stays_zero_through_a_fall_that_is_not_a_hop
perl -pi -e 's/^\t\tboost = \(float\)drive\.get_boost_time\(\);/\t\tboost = 0.0f; \/\/ MUTATION M5/' "$RS"
run_mutation M5 "$RS" test_boost_after_a_drift_tracks_the_drive_boost_time_and_counts_down
perl -pi -e 's/^\t\tspin = \(float\)drive\.get_spin_time\(\);/\t\tspin = (float)drive.get_boost_time(); \/\/ MUTATION M6/' "$RS"
run_mutation M6 "$RS" test_spin_after_a_hit_tracks_the_drive_spin_time_and_gates_steer_and_throttle
perl -pi -e 's/^\t\tsteer = \(float\)drive\.get_intent\(\)\.steer;/\t\tsteer = (float)drive.get_intent().yaw_rate; \/\/ MUTATION M7/' "$RS"
run_mutation M7 "$RS" test_steer_and_throttle_mirror_the_intent_of_the_tick
perl -pi -e 's/^\t\tthrottle = \(float\)drive\.get_intent\(\)\.throttle;/\t\tthrottle = (float)drive.get_intent().steer; \/\/ MUTATION M8/' "$RS"
run_mutation M8 "$RS" test_steer_and_throttle_mirror_the_intent_of_the_tick
perl -pi -e 's/^\tp_row\[rl::SNAP_SINKING\] = 0\.0f;/\tp_row[rl::SNAP_SINKING] = st.grounded; \/\/ MUTATION M9/' "$RS"
run_mutation M9 "$RS" test_drift_state_and_sinking_stay_zero_during_a_drift
perl -pi -e 's/^\t\t\(float\)surface_id, \(float\)events,/\t\t(float)events, (float)surface_id, \/\/ MUTATION M10/' "$KB"
run_mutation M10 "$KB" test_scripted_run_row_prefix_hashes_to_the_pre_td024_golden
echo "restored_rs_differs $(cmp -s "$BK/race_sim.cpp" "$RS"; echo $?) restored_kb_differs $(cmp -s "$BK/kart_body.cpp" "$KB"; echo $?)" >> "$E/mutation_codes.txt"
bash tools/build_native.sh > "$E/mutation_rebuild.txt" 2>&1; echo "rebuild $?" >> "$E/mutation_codes.txt"
bash tools/build_native.sh --check > "$E/mutation_recheck.txt" 2>&1; echo "recheck $?" >> "$E/mutation_codes.txt"
rmdir "$LOCK"
echo finished >> "$E/mutation_codes.txt"
