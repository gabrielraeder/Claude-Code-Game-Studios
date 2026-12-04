# Story 030 revise mutants (review batch 2026-12-04). Each entry: name, file, the exact text replaced (must occur
# once; "\n" in an anchor matches the file's line ending), the replacement, and the intended killer test (in
# tests/unit/course/course_builder_routes_test.gd). The first block re-anchors the story's first mutation pass on the
# refactored builder; the second covers the revise (O1-O3, F4, F7, sweeps_point, the context maxima, validate and
# each new test).
# Usage: python revise_mutants.py list | file <name> | killer <name> | apply <name>
import sys

B = "src/core/course/course_builder.gd"
C = "src/core/course/course_build_context.gd"
S = "src/core/course/course_build_settings.gd"
M = "src/core/collision/mover_def.gd"
MUTANTS = [
	# --- first pass, re-anchored ---
	("sampling_one_short", B, "while i * sp < geo.length - S_EPSILON:", "while i * sp < geo.length - sp:",
		"test_main_is_sampled_every_sample_spacing_m_with_the_last_sample_at_its_length"),
	("branch_s_not_interpolated", B, "return s_fork + (along / length) * (s_merge - s_fork) if length > 0.0 else s_fork",
		"return s_fork", "test_branch_fork_merge_and_s_main_are_interpolated"),
	("closed_route_not_unwrapped", B, "while v < prev - lap * HALF_LAP_FRACTION:", "while false:",
		"test_closed_cpu_route_s_main_is_unwrapped_and_non_decreasing"),
	("pad_from_id_not_kind", B, "if t.kind == KIND_BOOST_PAD and sc.pad_ref[s] < 0:", "if t.id == 7 and sc.pad_ref[s] < 0:",
		"test_pad_span_follows_the_surface_kind_not_the_id"),
	("ramp_lip_along_ramp_normal", B, "sc.out.up[maxi(s - 1, 0)]", "sc.out.up[s]",
		"test_pad_and_ramp_spans_come_from_surface_kinds"),
	("fork_tolerance_doubled", B, "var tol: float = st.settings.fork_merge_tolerance_m",
		"var tol: float = st.settings.fork_merge_tolerance_m * 2.0", "test_routes_fails_when_a_fork_is_beyond_the_tolerance"),
	("reachability_removed", B, "if not off.is_empty():", "if false:", "test_structure_fails_on_an_unreachable_gate"),
	("grid_count_unchecked", B, "if grid.size() != CourseData.GRID_SLOTS:", "if grid.size() > CourseData.GRID_SLOTS:",
		"test_structure_fails_on_each_rule"),
	("progress_never_ahead", B, "if sr <= sg + S_EPSILON:", "if true:",
		"test_respawn_progress_fails_on_a_respawn_ahead_of_its_gate"),
	("across_read_as_ahead", B, "_PAIR_AHEAD if ahead <= lap * HALF_LAP_FRACTION else _PAIR_ACROSS", "_PAIR_AHEAD",
		"test_respawn_line_fails_on_a_respawn_across_the_line"),
	("gate_0_no_wrap_freedom", B,
		"_PAIR_AHEAD if ahead_line > S_EPSILON and ahead_line <= lap * HALF_LAP_FRACTION else _PAIR_OK",
		"_PAIR_AHEAD if ahead_line > S_EPSILON else _PAIR_OK", "test_gate_0_default_wraps_and_passes_progress_and_line"),
	("road_kind_unchecked", B, "if t == null or not t.neutral:", "if t == null:",
		"test_respawn_ground_fails_off_road_off_ground_on_a_pad_and_on_a_ramp"),
	("pad_ramp_allowed", B, "if no_pad_ramp and (t.kind == KIND_BOOST_PAD or t.kind == KIND_TRICK_RAMP):", "if false:",
		"test_respawn_ground_fails_off_road_off_ground_on_a_pad_and_on_a_ramp"),
	("hazard_ignored", B, "if _hazard_holds(st, h, p, st.r_max):", "if false:",
		"test_respawn_clear_fails_in_a_hazard_and_in_a_mover_swept_volume"),
	("mover_ignored", B, "if m.sweeps_point(p, st.r_max):", "if false:",
		"test_respawn_clear_fails_in_a_hazard_and_in_a_mover_swept_volume"),
	("min_speed_ignored", B, "if src.kind != CourseRoute.KIND_BRANCH or not (src.min_speed > 0.0):", "if true:",
		"test_respawn_main_fails_on_a_branch_respawn_in_a_min_speed_run_up"),
	("drop_limit_loose", B, "if d > max_m + S_EPSILON:", "if d > max_m + 1.0:", "test_respawn_drop_limit_boundary"),
	("drop_on_every_route", B, "if r < 0 or not _has_drop(st.routes[route]):", "if r < 0:",
		"test_respawn_drop_fails_beyond_the_limit_on_a_drop_route"),
	("grid_behind_removed", B, "if not (plane < 0.0 and to_line <= st.lap_length * HALF_LAP_FRACTION):", "if false:",
		"test_grid_behind_fails_on_a_pose_past_the_line"),
	("every_gate_a_corner", B, "if turn > limit:", "if turn >= 0.0:", "test_first_corner_boundary_and_angle"),
	("sector_beyond_by_t_sign", B, "outside += maxf(0.0, -da) + maxf(0.0, db)",
		"outside += (-da if (denom > 0.0 and da / denom < 0.0) or denom <= 0.0 else (db if da / denom > 1.0 else 0.0))",
		"test_sectors_and_fallback_are_baked"),
	("bad_radius_accepted", B, 'problems.append("a vehicle entry is null or its radius is not finite and > 0")', "pass",
		"test_input_context_fails_on_an_unusable_vehicle"),
	# --- revise: O1 run-up ---
	("run_up_ignores_the_gap", B, "if st.gate_along[g] >= st.route_gap[route] - S_EPSILON:", "if false:",
		"test_respawn_main_allows_a_branch_respawn_past_the_speed_check"),
	("first_gap_not_recorded", B, "sc.first_gap = a", "pass",
		"test_respawn_main_allows_a_branch_respawn_past_the_speed_check"),
	# --- O2 hazard inflation ---
	("hazard_not_inflated", B, "if _hazard_holds(st, h, p, st.r_max):", "if _hazard_holds(st, h, p, 0.0):",
		"test_hazard_clearance_is_inflated_by_the_kart_radius"),
	("box_not_inflated", B, "var e: Vector3 = a.half_extents + g", "var e: Vector3 = a.half_extents",
		"test_hazard_clearance_is_inflated_by_the_kart_radius"),
	("cylinder_radius_not_inflated", B, "<= a.radius + g.x and", "<= a.radius and",
		"test_hazard_clearance_is_inflated_by_the_kart_radius"),
	("cylinder_base_not_inflated", B, "local.y >= -g.y and", "local.y >= 0.0 and",
		"test_hazard_clearance_is_inflated_by_the_kart_radius"),
	("aabb_not_grown", B, "st.hazard_aabb[h].grow(inflate + S_EPSILON)", "st.hazard_aabb[h].grow(S_EPSILON)",
		"test_hazard_clearance_is_inflated_by_the_kart_radius"),
	# --- O3 grid spacing ---
	("along_without_half_length", B, "var need_along: float = 2.0 * (st.bump_r + st.bump_hl) + margin",
		"var need_along: float = 2.0 * st.bump_r + margin", "test_grid_spacing_uses_the_bump_capsule"),
	("across_by_kart_radius", B, "var need_across: float = 2.0 * st.bump_r + margin",
		"var need_across: float = 2.0 * st.r_max + margin", "test_grid_spacing_uses_the_bump_capsule"),
	("spacing_either_short_fails", B, "if along < need_along - S_EPSILON and across < need_across - S_EPSILON:",
		"if along < need_along - S_EPSILON or across < need_across - S_EPSILON:", "test_grid_spacing_uses_the_bump_capsule"),
	("spacing_margin_dropped", B, "var need_across: float = 2.0 * st.bump_r + margin",
		"var need_across: float = 2.0 * st.bump_r", "test_grid_spacing_margin_boundary"),
	# --- F4 the line at s 0.0 ---
	("wrap_s_no_snap", B, "if s >= lap_length - S_EPSILON or s < S_EPSILON:", "if false:",
		"test_wrap_s_snaps_within_s_epsilon_of_the_lap_to_the_line"),
	("wrap_s_no_low_snap", B, "if s >= lap_length - S_EPSILON or s < S_EPSILON:", "if s >= lap_length - S_EPSILON:",
		"test_gate_0_off_a_vertex_has_s_exactly_zero"),
	("s_of_without_wrap_s", B, "return wrap_s(st.geos[route].s_at(along), 0.0, st.lap_length)",
		"return fposmod(st.geos[route].s_at(along), st.lap_length)", "test_gate_0_off_a_vertex_has_s_exactly_zero"),
	# --- F7 projection warning ---
	("projection_never_warns", B, "if off.length() > half + S_EPSILON:", "if false:",
		"test_routes_warns_when_a_cpu_route_leaves_main_road"),
	# --- structure with an unknown kk_next ---
	("structure_passes_unknown_links", B,
		'return CourseCheckLine.make(CHECK_STRUCTURE, _NA, "the next links are not usable',
		'return CourseCheckLine.make(CHECK_STRUCTURE, _PASS, "the next links are not usable',
		"test_structure_is_not_assessed_with_an_unknown_kk_next"),
	# --- O4 group-0 wrap allowance ---
	("wrap_for_gate_0_only", B, "if st.group_ids[g] == CourseData.LAP_GROUP:", "if g == 0:",
		"test_second_group_0_gate_may_use_a_respawn_behind_the_line"),
	# --- footprint ---
	("footprint_half_radius", B, "var right: Vector3 = pose.basis.x.normalized() * st.r_max",
		"var right: Vector3 = pose.basis.x.normalized() * st.r_max * 0.5", "test_footprint_reaches_the_kart_radius"),
	# --- respawn_drop ---
	("cross_route_distance_zero", B, "d = fposmod(st.gate_s64[g] - st.respawn_s[r], st.lap_length)", "d = 0.0",
		"test_respawn_drop_cross_route_and_open_route"),
	("open_route_wraps", B, "d = fposmod(d, geo.length) if geo.closed else absf(d)", "d = fposmod(d, geo.length)",
		"test_respawn_drop_cross_route_and_open_route"),
	# --- fallback wrap ---
	("fallback_no_wrap", B, "fb = wrap_best", "fb = -1", "test_fallback_wraps_to_the_last_main_respawn"),
	# --- grid_behind clauses ---
	("grid_behind_no_plane", B, "if not (plane < 0.0 and to_line <= st.lap_length * HALF_LAP_FRACTION):",
		"if not (to_line <= st.lap_length * HALF_LAP_FRACTION):", "test_grid_behind_fails_on_each_clause_alone"),
	("grid_behind_no_half_lap", B, "if not (plane < 0.0 and to_line <= st.lap_length * HALF_LAP_FRACTION):",
		"if not (plane < 0.0):", "test_grid_behind_fails_on_each_clause_alone"),
	# --- first corner ---
	("first_corner_one_link_only", B, "for nx in st.links[b]:", "for nx in []:",
		"test_first_corner_two_links_out_and_its_boundary"),
	("first_corner_slack", B, "if st.gate_s64[b] < min_s - S_EPSILON:", "if st.gate_s64[b] < min_s - 1.0:",
		"test_first_corner_two_links_out_and_its_boundary"),
	# --- input_context entries ---
	("null_surface_accepted", B, 'problems.append("a SurfaceSet entry is null")', "pass",
		"test_input_context_fails_on_each_unusable_entry"),
	("bad_mover_accepted", B, 'problems.append("a mover entry is null or its layout is not valid")', "pass",
		"test_input_context_fails_on_each_unusable_entry"),
	("bad_bump_accepted", B,
		'problems.append("a vehicle entry is null, or its bump_radius is not finite and > 0, or its bump_half_length is not finite and >= 0")',
		"pass", "test_input_context_fails_on_each_unusable_entry"),
	# --- CourseBuildContext maxima ---
	("radius_last_not_largest", C, "out = maxf(out, v.radius)", "out = v.radius",
		"test_context_takes_the_largest_vehicle_values"),
	("bump_radius_first_not_largest", C, "out = maxf(out, v.bump_radius)", "return v.bump_radius",
		"test_context_takes_the_largest_vehicle_values"),
	("half_length_last_not_largest", C, "out = maxf(out, v.bump_half_length)", "out = v.bump_half_length",
		"test_context_takes_the_largest_vehicle_values"),
	# --- CourseBuildSettings.validate cross-field ---
	("scan_equal_rejected", S, "lateral_scan_range_m < sample_spacing_m:", "lateral_scan_range_m <= sample_spacing_m:",
		"test_settings_validate_rejects_a_scan_range_under_the_spacing"),
	("scan_quarter_accepted", S, "lateral_scan_range_m < sample_spacing_m:", "lateral_scan_range_m < sample_spacing_m / 4.0:",
		"test_settings_validate_rejects_a_scan_range_under_the_spacing"),
	# --- MoverDef.sweeps_point ---
	("sweep_no_radius_margin", M, "if _shape_distance(local) <= r:", "if _shape_distance(local) <= 0.0:",
		"test_mover_clearance_margin_and_rotation"),
	("sweep_ignores_rotation", M, "Basis(q0.slerp(q1, u)).inverse()", "Basis(q0).inverse()",
		"test_mover_clearance_margin_and_rotation"),
	("sweep_steps_ignore_turn", M, "q0.angle_to(q1) * bound", "0.0", "test_mover_clearance_margin_and_rotation"),
]


def find(name):
	return next((m for m in MUTANTS if m[0] == name), None)


def main() -> int:
	cmd = sys.argv[1]
	if cmd == "list":
		print(" ".join(m[0] for m in MUTANTS))
		return 0
	m = find(sys.argv[2])
	if m is None:
		print("unknown mutant " + sys.argv[2])
		return 2
	if cmd == "file":
		print(m[1])
		return 0
	if cmd == "killer":
		print(m[4])
		return 0
	s = open(m[1], encoding="utf-8", newline="").read()
	eol = "\r\n" if "\r\n" in s else "\n"
	old = m[2].replace("\n", eol)
	new = m[3].replace("\n", eol)
	if s.count(old) != 1:
		print("%s APPLY_FAILED (anchor found %d times)" % (m[0], s.count(old)))
		return 1
	open(m[1], "w", encoding="utf-8", newline="").write(s.replace(old, new))
	return 0


if __name__ == "__main__":
	sys.exit(main())
