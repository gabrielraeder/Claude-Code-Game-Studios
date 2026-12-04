# Story 030 mutants on src/core/course/course_builder.gd. Each entry: name, the exact text replaced (must occur once),
# the replacement, and the intended killer test (in course_builder_routes_test.gd).
# Usage: python mutants.py list | apply <name> | killer <name>
import sys

F = "src/core/course/course_builder.gd"
MUTANTS = [
	# AC 1: routes and spans
	("sampling_one_short", "while i * sp < geo.length - S_EPSILON:", "while i * sp < geo.length - sp:",
		"test_main_is_sampled_every_sample_spacing_m_with_the_last_sample_at_its_length"),
	("branch_s_not_interpolated", "return s_fork + (along / length) * (s_merge - s_fork) if length > 0.0 else s_fork",
		"return s_fork", "test_branch_fork_merge_and_s_main_are_interpolated"),
	# closed_route_not_unwrapped ("offset += lap" -> "offset += 0.0") SURVIVED in the first run: an equivalent mutant
	# (the while loop re-unwraps every sample against prev), replaced by the unwrap loop itself.
	("closed_route_not_unwrapped", "while v < prev - lap / 2.0:", "while false:",
		"test_closed_cpu_route_s_main_is_unwrapped_and_non_decreasing"),
	("pad_from_id_not_kind", "if t.kind == KIND_BOOST_PAD and pad_ref[s] < 0:", "if t.id == 7 and pad_ref[s] < 0:",
		"test_pad_span_follows_the_surface_kind_not_the_id"),
	("ramp_lip_along_ramp_normal", "out.up[maxi(s - 1, 0)]", "out.up[s]", "test_pad_and_ramp_spans_come_from_surface_kinds"),
	("fork_tolerance_doubled", "var tol: float = st.settings.fork_merge_tolerance_m", "var tol: float = st.settings.fork_merge_tolerance_m * 2.0",
		"test_routes_fails_when_a_fork_is_beyond_the_tolerance"),
	# AC 2: structure
	("reachability_removed", "if not off.is_empty():", "if false:", "test_structure_fails_on_an_unreachable_gate"),
	("grid_count_unchecked", "if grid.size() != CourseData.GRID_SLOTS:", "if grid.size() > CourseData.GRID_SLOTS:",
		"test_structure_fails_on_each_rule"),
	# AC 3: respawn invariants
	("progress_never_ahead", "if sr <= sg + S_EPSILON:", "if true:", "test_respawn_progress_fails_on_a_respawn_ahead_of_its_gate"),
	("across_read_as_ahead", "_PAIR_AHEAD if ahead <= behind else _PAIR_ACROSS", "_PAIR_AHEAD",
		"test_respawn_line_fails_on_a_respawn_across_the_line"),
	("gate_0_no_wrap_freedom", "if ahead_line > S_EPSILON and ahead_line <= lap - ahead_line:", "if ahead_line > S_EPSILON:",
		"test_gate_0_default_wraps_and_passes_progress_and_line"),
	("road_kind_unchecked", "if t == null or not t.neutral:", "if t == null:",
		"test_respawn_ground_fails_off_road_off_ground_on_a_pad_and_on_a_ramp"),
	("pad_ramp_allowed", "if no_pad_ramp and (t.kind == KIND_BOOST_PAD or t.kind == KIND_TRICK_RAMP):", "if false:",
		"test_respawn_ground_fails_off_road_off_ground_on_a_pad_and_on_a_ramp"),
	("hazard_ignored", "if _is_hazard(a) and _area_contains(a, p):", "if false:",
		"test_respawn_clear_fails_in_a_hazard_and_in_a_mover_swept_volume"),
	("mover_ignored", "if m.sweeps_point(p, st.r_max):", "if false:",
		"test_respawn_clear_fails_in_a_hazard_and_in_a_mover_swept_volume"),
	("min_speed_ignored", "if src.kind != CourseRoute.KIND_BRANCH or not (src.min_speed > 0.0):", "if true:",
		"test_respawn_main_fails_on_a_branch_respawn_in_a_min_speed_run_up"),
	("drop_limit_loose", "if d > max_m + S_EPSILON:", "if d > max_m + 1.0:", "test_respawn_drop_limit_boundary"),
	("drop_on_every_route", "if r < 0 or not _has_drop(st.routes[route]):", "if r < 0:",
		"test_respawn_drop_fails_beyond_the_limit_on_a_drop_route"),
	# AC 4: grid invariants
	("grid_behind_removed", "if not (plane < 0.0 and to_line <= st.lap_length / 2.0):", "if false:",
		"test_grid_behind_fails_on_a_pose_past_the_line"),
	("spacing_one_radius", "var min_d: float = 2.0 * st.r_max + st.settings.grid_spacing_margin_m",
		"var min_d: float = st.r_max + st.settings.grid_spacing_margin_m", "test_grid_spacing_uses_the_largest_vehicle_radius"),
	("first_corner_slack", "if st.gate_s[b] < min_s - S_EPSILON:", "if st.gate_s[b] < min_s - 1.0:",
		"test_first_corner_boundary_and_angle"),
	("every_gate_a_corner", "if turn > limit:", "if turn >= 0.0:", "test_first_corner_boundary_and_angle"),
	# sectors (ADR-0004 section 3 outside distance)
	("sector_beyond_by_t_sign", "outside += maxf(0.0, -da) + maxf(0.0, db)",
		"outside += (-da if (denom > 0.0 and da / denom < 0.0) or denom <= 0.0 else (db if da / denom > 1.0 else 0.0))",
		"test_sectors_and_fallback_are_baked"),
	("bad_radius_accepted", 'problems.append("a vehicle entry is null or its radius is not finite and > 0")', "pass",
		"test_input_context_fails_on_an_unusable_vehicle"),
]


def main() -> int:
	cmd = sys.argv[1]
	if cmd == "list":
		print(" ".join(m[0] for m in MUTANTS))
		return 0
	m = next((m for m in MUTANTS if m[0] == sys.argv[2]), None)
	if m is None:
		print("unknown mutant " + sys.argv[2])
		return 2
	if cmd == "killer":
		print(m[3])
		return 0
	s = open(F, encoding="utf-8", newline="").read()
	if s.count(m[1]) != 1:
		print("%s APPLY_FAILED (anchor found %d times)" % (m[0], s.count(m[1])))
		return 1
	open(F, "w", encoding="utf-8", newline="").write(s.replace(m[1], m[2]))
	return 0


if __name__ == "__main__":
	sys.exit(main())
