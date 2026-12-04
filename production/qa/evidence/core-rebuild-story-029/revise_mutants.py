# Story 029 review mutants on src/core/course/course_builder.gd. Each entry: name, the exact text replaced (must occur
# once), the replacement, and the intended killer test. Usage: python revise_mutants.py list | apply <name> | killer <name>
import sys

F = "src/core/course/course_builder.gd"
MUTANTS = [
	# the six from the first mutation run
	("lift_full_height", "pose.basis.y.normalized() * (height / 2.0)", "pose.basis.y.normalized() * height",
		"test_lifted_pose_raises_a_tilted_gate_half_its_height_along_its_up"),
	("missing_input_is_pass", "const _NA: CourseCheckLine.Verdict = CourseCheckLine.Verdict.NOT_ASSESSED",
		"const _NA: CourseCheckLine.Verdict = CourseCheckLine.Verdict.PASS", "test_null_authoring_is_not_assessed_everywhere"),
	("key_agreement_skipped", "if gates[first].key != gates[i].key:", "if false:", "test_disagreeing_kk_key_in_a_group_fails"),
	("default_next_no_wrap", "var d: int = (i + 1) % n", "var d: int = mini(i + 1, n - 1)",
		"test_default_next_follows_kk_index_and_wraps_last_to_first"),
	("coverage_ignores_gate_key", "str(group[g]) if key[g] == 1 and", "str(group[g]) if true and",
		"test_key_coverage_passes_on_the_legal_shortcut_fixture"),
	("default_respawn_ahead", "if respawn_s[k] <= gate_s64[i] and", "if respawn_s[k] >= gate_s64[i] and",
		"test_default_respawn_is_the_nearest_respawn_behind_the_gate"),
	# the respawn tie (<= to <) and the tie rule
	("respawn_tie_strict", "if respawn_s[k] <= gate_s64[i] and", "if respawn_s[k] < gate_s64[i] and",
		"test_default_respawn_is_the_nearest_respawn_behind_the_gate"),
	("tie_takes_highest_position", "(best < 0 or respawn_s[k] > respawn_s[best])", "(best < 0 or respawn_s[k] >= respawn_s[best])",
		"test_respawn_tie_picks_the_lowest_respawn_position"),
	# gate_s and wrap_s (LP8)
	("wrap_guard_removed", "if s >= lap_length:", "if false:", "test_wrap_s_maps_a_result_rounded_to_lap_length_to_zero"),
	("no_fposmod", "var s: float = fposmod(along - origin_along, lap_length)", "var s: float = along - origin_along",
		"test_gate_s_wraps_when_main_starts_past_the_line"),
	("s_not_relative_to_line", "var origin_along: float = _closed_along(main_points, gates[0].pose.origin)",
		"var origin_along: float = 0.0", "test_gate_s_wraps_when_main_starts_past_the_line"),
	# sector rule
	("sector_front_ignores_tolerance", "if front < -tol:", "if front < 0.0:", "test_gate_sector_tolerance_boundary"),
	("sector_back_ignores_tolerance", "if back > tol:", "if back > 0.0:", "test_gate_sector_tolerance_boundary"),
	("sector_front_check_removed", "if front < -tol:", "if false:", "test_gate_sectors_fails_on_a_reversed_gate"),
	("sector_back_check_removed", "if back > tol:", "if false:", "test_gate_sectors_fails_on_a_reversed_gate"),
	# sorting
	("gate_sort_descending", "return ga.index < gb.index or", "return ga.index > gb.index or",
		"test_permuted_ring_sorts_by_kk_index_and_matches_the_unreversed_build"),
	("respawn_sort_descending", "return ra.index < rb.index or", "return ra.index > rb.index or",
		"test_default_respawn_is_the_nearest_respawn_behind_the_gate"),
	# messages
	("listed_cap_off_by_one", "items.slice(0, MAX_LISTED)", "items.slice(0, MAX_LISTED + 1)", "test_listed_messages_cap_at_max_listed"),
	# group order
	("group_order_no_lap_exception", "if gates[b].group != CourseData.LAP_GROUP and gates[b].group < gates[a].group:",
		"if gates[b].group < gates[a].group:", "test_every_line_is_emitted_once_in_check_order"),
	("group_order_flags_equal_groups", "and gates[b].group < gates[a].group:", "and gates[b].group <= gates[a].group:",
		"test_key_coverage_fails_when_a_path_crosses_a_key_group_twice"),
	# gate_fields (LP4 and the disjuncts)
	("conformal_check_removed", "elif not g.pose.basis.is_conformal():", "elif false:", "test_gate_fields_fails_on_a_non_conformal_basis"),
	("mirrored_check_removed", "elif g.pose.basis.determinant() <= 0.0:", "elif false:", "test_gate_fields_fails_on_a_mirrored_basis"),
	("poses_ok_kept_on_nan", "st.poses_ok = false", "pass", "test_gate_fields_fails_on_each_disjunct"),
	("height_unchecked", " and is_finite(g.height) and g.height > 0.0)", ")", "test_gate_fields_fails_on_each_disjunct"),
	("group_negative_unchecked", "if g.group < 0:", "if false:", "test_gate_fields_fails_on_each_disjunct"),
	("index_negative_unchecked", "if g.index < 0 or seen.has(g.index):", "if seen.has(g.index):", "test_gate_fields_fails_on_each_disjunct"),
	# next links (LP3)
	("default_self_link_unchecked", "if d == i:", "if false:", "test_single_gate_course_fails_next_links"),
	("explicit_self_link_unchecked", "elif target == gates[i].index:", "elif false:", "test_next_links_fails_on_an_unknown_self_or_repeated_next"),
	# key walk (LP2, LP6)
	("cycle_not_recorded", "cycle_gate = nx", "pass", "test_key_coverage_fails_on_a_link_cycle_that_never_reaches_the_line"),
	("walk_cap_removed", "if not out.has(seq) and out.size() <= CourseBuilder.MAX_LISTED:", "if not out.has(seq):",
		"test_key_walk_keeps_at_most_max_listed_plus_one_sequences"),
	("walk_cap_zero", "out.size() <= CourseBuilder.MAX_LISTED:", "out.size() < 0:", "test_key_coverage_passes_on_the_legal_shortcut_fixture"),
	# respawn links and the main route
	("unknown_respawn_accepted", "if rpos_of.has(gates[i].respawn):", "if true:", "test_respawn_links_fails_on_an_unknown_kk_respawn"),
	("respawn_pose_unchecked", "if r == null or r.index < 0 or rpos_of.has(r.index) or not r.pose.is_finite():",
		"if r == null or r.index < 0 or rpos_of.has(r.index):", "test_respawn_links_fails_on_an_unusable_respawn_entry"),
	("main_kind_ignored", "if r != null and r.kind == CourseRoute.KIND_MAIN:", "if r != null:",
		"test_unusable_main_route_is_not_assessed_for_respawn_default"),
	("null_route_not_skipped", "if r != null and r.kind == CourseRoute.KIND_MAIN:", "if r.kind == CourseRoute.KIND_MAIN:",
		"test_unusable_main_route_is_not_assessed_for_respawn_default"),
	("lap_length_finite_unchecked", "is_finite(st.lap_length) and st.lap_length > 0.0", "st.lap_length > 0.0",
		"test_unusable_main_route_is_not_assessed_for_respawn_default"),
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
