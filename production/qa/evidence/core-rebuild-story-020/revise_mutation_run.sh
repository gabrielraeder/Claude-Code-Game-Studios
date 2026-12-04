#!/usr/bin/env bash
# Story 020 review-revise mutation pass (the 9 first-pass mutants plus QL M1 to M9), under the shared lock: each mutant of the committed drive_state.cpp is built and the story suite
# runs with gdUnit --continue; the source is restored with git checkout after each, and rebuilt at the end (zero diff).
# Results in revise_mutation_codes.txt.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-020
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
mutate() { # file old new
  python - "$1" "$2" "$3" <<'PY'
import sys
p, old, new = sys.argv[1:4]
s = open(p, encoding='utf-8', newline='').read()
assert s.count(old) == 1, (p, old, s.count(old))
open(p, 'w', encoding='utf-8', newline='').write(s.replace(old, new))
PY
}
run_mutant() { # name file old new
  mutate "$2" "$3" "$4" || { echo "$1 apply_failed" >> "$E/revise_mutation_codes.txt"; return; }
  bash tools/build_native.sh > "$E/revise_mutation_$1_build.txt" 2>&1; echo "$1 build $?" >> "$E/revise_mutation_codes.txt"
  "$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit/drive/drive_surfaces_determinism_test.gd --ignoreHeadlessMode --continue > "$E/revise_mutation_$1_unit.txt" 2>&1
  echo "$1 unit $?" >> "$E/revise_mutation_codes.txt"
  sed 's/\x1b\[[0-9;]*m//g' "$E/revise_mutation_$1_unit.txt" | grep -E ' FAILED' | sed 's/^.*> //' | sort -u | sed "s/^/$1 /" >> "$E/revise_mutation_codes.txt"
  git checkout -- "$2"
}
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
: > "$E/revise_mutation_codes.txt"
echo "head $(git rev-parse --short HEAD) native_diff_lines $(git diff -- native/ | wc -l)" >> "$E/revise_mutation_codes.txt"
D=native/src/drive/drive_state.cpp
run_mutant tail_no_countdown $D "	tail_time = count_down_d(tail_time, p_dt);" "	tail_time = tail_time;"
run_mutant tailless_keeps_tail $D "		tail_row = row.tail_time > 0.0 ? under : dd::NO_SURFACE_ROW;
		tail_time = row.tail_time > 0.0 ? row.tail_time : 0.0;" "		if (row.tail_time > 0.0) { tail_row = under; tail_time = row.tail_time; }"
run_mutant reset_keeps_surface_state $D "	clear_surface_state();
	snapshot = dd::DriveSnapshot();" "	snapshot = dd::DriveSnapshot();"
run_mutant only_road_is_neutral $D "	if (!row.neutral) {" "	if (!row.neutral || p_surface_id != dd::ROAD_SURFACE_ID) {"
run_mutant phase_by_time $D "Math::TAU * p_surface.bump_cycles_per_m * v * p_dt" "Math::TAU * p_surface.bump_cycles_per_m * p_dt"
run_mutant wobble_in_air_seed $D "	return ground_yaw_rate + rubble_wobble(p_speed, p_surface, p_dt);" "	ground_yaw_rate += rubble_wobble(p_speed, p_surface, p_dt);
	return ground_yaw_rate;"
run_mutant no_standing_guard $D " || !(v > dd::WOBBLE_MIN_SPEED)" ""
run_mutant cos_not_sin $D "std::sin(surface_phase)" "std::cos(surface_phase)"
run_mutant shared_phase $D "	surface_phase += Math::TAU * p_surface.bump_cycles_per_m * v * p_dt;" "	static double shared_phase = 0.0;
	shared_phase += Math::TAU * p_surface.bump_cycles_per_m * v * p_dt;
	surface_phase = shared_phase;"
run_mutant ql_m1_tail_check_before_countdown $D "	tail_time = count_down_d(tail_time, p_dt);
	if (tail_time > 0.0 && tail_row != dd::NO_SURFACE_ROW) {" "	const bool tailed = tail_time > 0.0 && tail_row != dd::NO_SURFACE_ROW;
	tail_time = count_down_d(tail_time, p_dt);
	if (tailed) {"
run_mutant ql_m2_skip_first_countdown $D "		tail_time = row.tail_time > 0.0 ? row.tail_time : 0.0;" "		tail_time = row.tail_time > 0.0 ? row.tail_time + p_dt : 0.0;"
run_mutant ql_m3_restart_only_on_entry $D "		tail_row = row.tail_time > 0.0 ? under : dd::NO_SURFACE_ROW;
		tail_time = row.tail_time > 0.0 ? row.tail_time : 0.0;" "		tail_time = row.tail_time > 0.0 ? (tail_row == under ? tail_time : row.tail_time) : 0.0;
		tail_row = row.tail_time > 0.0 ? under : dd::NO_SURFACE_ROW;"
run_mutant ql_m4_keep_first_tailed_row $D "		tail_row = row.tail_time > 0.0 ? under : dd::NO_SURFACE_ROW;" "		tail_row = row.tail_time > 0.0 ? (tail_row != dd::NO_SURFACE_ROW ? tail_row : under) : dd::NO_SURFACE_ROW;"
run_mutant ql_m5_count_down_only_grounded $D "	tail_time = count_down_d(tail_time, p_dt);" "	tail_time = snapshot.grounded ? count_down_d(tail_time, p_dt) : tail_time;"
run_mutant ql_m6_snapshot_speed $D "	const double v = std::fabs(p_speed);" "	const double v = std::fabs(snapshot.speed);"
run_mutant ql_m7_no_fabs $D "	const double v = std::fabs(p_speed);" "	const double v = p_speed;"
run_mutant ql_m8_zero_phase_off_rubble $D "	const double v = std::fabs(p_speed);" "	if (!(p_surface.bump_yaw > 0.0)) {
		surface_phase = 0.0;
	}
	const double v = std::fabs(p_speed);"
run_mutant ql_m9_wobble_only_when_steering $D "	return ground_yaw_rate + rubble_wobble(p_speed, p_surface, p_dt);" "	return ground_yaw_rate + (drifting ? 0.0 : rubble_wobble(p_speed, p_surface, p_dt));"
echo "restored_diff_lines $(git diff -- native/ | wc -l)" >> "$E/revise_mutation_codes.txt"
bash tools/build_native.sh > "$E/revise_mutation_restore_build.txt" 2>&1; echo "restore build $?" >> "$E/revise_mutation_codes.txt"
bash tools/build_native.sh --check > "$E/revise_mutation_restore_check.txt" 2>&1; echo "restore check $?" >> "$E/revise_mutation_codes.txt"
rmdir "$LOCK"
echo finished >> "$E/revise_mutation_codes.txt"
