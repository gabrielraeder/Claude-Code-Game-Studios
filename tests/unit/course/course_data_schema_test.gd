extends GdUnitTestSuite
## Core-rebuild story 028: the Course Data schema (CourseData, CourseRoute, RouteSample, RouteLocation,
## CourseGate, CourseTuning, CourseBuildSettings), the two shipped data instances, and CourseData.mirrored().
## Fixture courses are built in code (course_fixtures.gd); no randomness, no time-dependent assertion. The only
## file reads are the two AC 2 tests, which load the shipped .tres files (the criterion is about those files),
## and the doc-comment test, which reads the course scripts' source through Script.source_code.
##
## Story acceptance criteria -> source -> tests:
##   AC 1  Schema          (ADR-0004 Summary, section 2, Key Interfaces)
##         test_course_scripts_are_tool_scripts_with_the_adr_base_classes,
##         test_course_data_stores_every_adr_field_with_its_type,
##         test_course_route_stores_every_adr_field_with_its_type,
##         test_out_objects_have_the_named_fields,
##         test_every_field_of_the_course_scripts_has_a_doc_comment,
##         test_accessors_read_gates_routes_boxes_and_twelve_grid_poses,
##         test_main_route_picks_the_lowest_index_main_and_skips_null,
##         test_checkpoint_into_reads_csr_fork_links_and_fixture_values,
##         test_accessors_refuse_out_of_range_and_leave_out_unchanged
##   AC 2  Data instances  (ADR-0004 sections 2 and 14)
##         test_course_tuning_tres_loads_with_the_named_fields,
##         test_course_build_settings_tres_loads_with_the_named_fields,
##         test_validate_names_a_bad_tuning_field, test_validate_names_a_bad_settings_field,
##         test_validate_boundaries_zero_tolerance_and_one_tick_are_valid,
##         test_validate_names_infinite_and_zero_values,
##         test_shipped_values_lie_inside_the_gdd_safe_ranges
##   AC 3  Mirror          (ADR-0004 section 11 and Validation Criteria; GDD AC16, E16)
##         test_mirrored_maps_every_course_data_field,
##         test_mirrored_maps_every_course_route_field,
##         test_mirrored_edge_flags_swap_nibbles_and_keep_high_bits,
##         test_mirrored_hint_flags_swap_only_lane_holds,
##         test_mirror_pose_equals_m_b_m_and_stays_a_rotation,
##         test_mirrored_leaves_source_untouched,
##         test_mirrored_builds_new_route_objects,
##         test_mirrored_twice_equals_the_original,
##         test_mirror_lanes_handles_partial_groups_and_zero_lanes,
##         test_mirrored_keeps_a_null_route_slot
##   AC 4  Grep            (ADR-0004 Validation Criteria "Grep"): tools/core_greps.sh rules, proved permanently by the
##         greps_course_* / greps_*ai_* / greps_no_course_dir_fails cases of tools/native_negative_checks.sh
##         (a shell gate run by tools/regression.sh, not a gdUnit4 test).

const Fixtures = preload("res://tests/unit/course/course_fixtures.gd")
const CourseDataScript = preload("res://src/core/course/course_data.gd")
const CourseRouteScript = preload("res://src/core/course/course_route.gd")

## Course scripts and the base class ADR-0004 Key Interfaces gives each.
const SCRIPT_BASES: Dictionary = {
	"res://src/core/course/course_data.gd": &"Resource",
	"res://src/core/course/course_route.gd": &"Resource",
	"res://src/core/course/course_tuning.gd": &"Resource",
	"res://src/core/course/course_build_settings.gd": &"Resource",
	"res://src/core/course/route_sample.gd": &"RefCounted",
	"res://src/core/course/route_location.gd": &"RefCounted",
	"res://src/core/course/course_gate.gd": &"RefCounted",
}

## ADR-0004 section 2 top-level table: field -> Variant type.
const COURSE_DATA_FIELDS: Dictionary = {
	"format_version": TYPE_INT, "lap_length": TYPE_FLOAT,
	"gate_xform": TYPE_ARRAY, "gate_half": TYPE_PACKED_VECTOR2_ARRAY, "gate_group": TYPE_PACKED_INT32_ARRAY,
	"gate_s": TYPE_PACKED_FLOAT32_ARRAY, "gate_next_start": TYPE_PACKED_INT32_ARRAY, "gate_next": TYPE_PACKED_INT32_ARRAY,
	"gate_prev_start": TYPE_PACKED_INT32_ARRAY, "gate_prev": TYPE_PACKED_INT32_ARRAY,
	"gate_respawn": TYPE_PACKED_INT32_ARRAY, "gate_key": TYPE_PACKED_INT32_ARRAY, "key_groups": TYPE_PACKED_INT32_ARRAY,
	"routes": TYPE_ARRAY,
	"box_pose": TYPE_ARRAY, "box_route": TYPE_PACKED_INT32_ARRAY, "box_along": TYPE_PACKED_FLOAT32_ARRAY,
	"respawn_pose": TYPE_ARRAY, "respawn_sector_gate": TYPE_PACKED_INT32_ARRAY,
	"respawn_sector_link": TYPE_PACKED_INT32_ARRAY, "respawn_fallback": TYPE_PACKED_INT32_ARRAY,
	"grid_pose": TYPE_ARRAY, "grid_sector_gate": TYPE_PACKED_INT32_ARRAY, "grid_sector_link": TYPE_PACKED_INT32_ARRAY,
	"area_xform": TYPE_ARRAY, "area_half": TYPE_PACKED_VECTOR3_ARRAY, "area_kind": TYPE_PACKED_INT32_ARRAY,
	"area_param": TYPE_PACKED_FLOAT32_ARRAY, "area_ref": TYPE_PACKED_INT32_ARRAY,
	"cannon_target_pose": TYPE_ARRAY,
}
## CourseData fields that hold poses (Array[Transform3D]); mirrored by M.B.M and x -> -x.
const POSE_FIELDS: Array[String] = ["gate_xform", "box_pose", "respawn_pose", "grid_pose", "area_xform", "cannon_target_pose"]

## ADR-0004 section 2 CourseRoute table: field -> Variant type.
const COURSE_ROUTE_FIELDS: Dictionary = {
	"id": TYPE_STRING_NAME, "kind": TYPE_STRING_NAME, "branch_type": TYPE_STRING_NAME, "closed": TYPE_BOOL,
	"length": TYPE_FLOAT, "spacing": TYPE_FLOAT,
	"fork_route": TYPE_INT, "fork_along": TYPE_FLOAT, "merge_route": TYPE_INT, "merge_along": TYPE_FLOAT,
	"min_speed": TYPE_FLOAT, "min_boost": TYPE_FLOAT,
	"hint_flags": TYPE_PACKED_INT32_ARRAY, "speed_cap": TYPE_PACKED_FLOAT32_ARRAY,
	"pos": TYPE_PACKED_VECTOR3_ARRAY, "tangent": TYPE_PACKED_VECTOR3_ARRAY, "up": TYPE_PACKED_VECTOR3_ARRAY,
	"half_left": TYPE_PACKED_FLOAT32_ARRAY, "half_right": TYPE_PACKED_FLOAT32_ARRAY,
	"clear_left": TYPE_PACKED_FLOAT32_ARRAY, "clear_right": TYPE_PACKED_FLOAT32_ARRAY,
	"edge_flags": TYPE_PACKED_INT32_ARRAY, "s_main": TYPE_PACKED_FLOAT32_ARRAY,
	"lane_count": TYPE_INT, "lane_offset": TYPE_PACKED_FLOAT32_ARRAY,
	"span_next": TYPE_PACKED_INT32_ARRAY, "span_from": TYPE_PACKED_FLOAT32_ARRAY, "span_to": TYPE_PACKED_FLOAT32_ARRAY,
	"span_lat_lo": TYPE_PACKED_FLOAT32_ARRAY, "span_lat_hi": TYPE_PACKED_FLOAT32_ARRAY,
	"span_value": TYPE_PACKED_FLOAT32_ARRAY, "span_kind": TYPE_PACKED_INT32_ARRAY,
	"span_ref": TYPE_PACKED_INT32_ARRAY, "span_side": TYPE_PACKED_INT32_ARRAY,
}
## CourseRoute left/right pairs that mirrored() swaps.
const SWAPPED_PAIRS: Dictionary = {"half_left": "half_right", "half_right": "half_left", "clear_left": "clear_right", "clear_right": "clear_left"}
## CourseRoute vector fields whose x component mirrored() negates.
const X_NEGATED: Array[String] = ["pos", "tangent", "up"]
## CourseRoute fields with their own mirror rule, checked one by one below.
const SPECIAL: Array[String] = ["edge_flags", "hint_flags", "lane_offset", "span_lat_lo", "span_lat_hi", "span_side"]


# --- AC 1: schema ---------------------------------------------------------------------------------------

func test_course_scripts_are_tool_scripts_with_the_adr_base_classes() -> void:
	for path: String in SCRIPT_BASES:
		# Arrange
		var script: Script = load(path) as Script
		# Assert
		assert_object(script).override_failure_message("%s did not load" % path).is_not_null()
		assert_bool(script.is_tool()).override_failure_message("%s is not @tool" % path).is_true()
		assert_str(String(script.get_instance_base_type())).override_failure_message(path).is_equal(String(SCRIPT_BASES[path]))


func test_course_data_stores_every_adr_field_with_its_type() -> void:
	# Arrange
	var course: CourseData = Fixtures.course()
	var expected: Array = COURSE_DATA_FIELDS.keys()
	expected.sort()
	# Act / Assert: exactly the ADR fields are stored (a plain var would not be), each with its type.
	assert_array(Fixtures.stored_fields(course)).is_equal(expected)
	for field: String in COURSE_DATA_FIELDS:
		assert_int(typeof(course.get(field))).override_failure_message(field).is_equal(COURSE_DATA_FIELDS[field])
	for field: String in POSE_FIELDS:
		var poses: Array = course.get(field)
		assert_int(poses.get_typed_builtin()).override_failure_message(field).is_equal(TYPE_TRANSFORM3D)
	assert_object(course.routes.get_typed_script()).is_same(CourseRouteScript)
	assert_int(course.format_version).is_equal(CourseData.FORMAT_VERSION)


func test_course_route_stores_every_adr_field_with_its_type() -> void:
	# Arrange
	var r: CourseRoute = Fixtures.course().routes[1]
	var expected: Array = COURSE_ROUTE_FIELDS.keys()
	expected.sort()
	# Assert
	assert_array(Fixtures.stored_fields(r)).is_equal(expected)
	for field: String in COURSE_ROUTE_FIELDS:
		assert_int(typeof(r.get(field))).override_failure_message(field).is_equal(COURSE_ROUTE_FIELDS[field])


func test_out_objects_have_the_named_fields() -> void:
	# Arrange
	var sample: RouteSample = RouteSample.new()
	var where: RouteLocation = RouteLocation.new()
	var gate: CourseGate = CourseGate.new()
	# Assert: the field lists of ADR-0004 Key Interfaces.
	for f in ["position", "tangent", "up", "right", "half_left", "half_right", "clear_left", "clear_right", "edge_flags", "s_main"]:
		assert_bool(f in sample).override_failure_message("RouteSample." + f).is_true()
	for f in ["along", "lateral", "vertical", "outside", "sample"]:
		assert_bool(f in where).override_failure_message("RouteLocation." + f).is_true()
	for f in ["xform", "half", "group", "s", "next"]:
		assert_bool(f in gate).override_failure_message("CourseGate." + f).is_true()


func test_every_field_of_the_course_scripts_has_a_doc_comment() -> void:
	for path: String in SCRIPT_BASES:
		# Arrange
		var lines: PackedStringArray = (load(path) as Script).source_code.split("\n")
		var fields: int = 0
		# Assert: every top-level var / @export var / const / func / static func has a ## line right above it.
		for i in lines.size():
			var line: String = lines[i]
			if line.begins_with("var ") or line.begins_with("@export var ") or line.begins_with("const ") \
					or line.begins_with("func ") or line.begins_with("static func "):
				fields += 1
				assert_bool(i > 0 and lines[i - 1].begins_with("##")).override_failure_message("%s:%d has no ## comment: %s" % [path, i + 1, line]).is_true()
		assert_int(fields).override_failure_message(path).is_greater(0)


func test_accessors_read_gates_routes_boxes_and_twelve_grid_poses() -> void:
	# Arrange
	var course: CourseData = Fixtures.course()
	var gate: CourseGate = CourseGate.new()
	# Act
	course.checkpoint_into(Fixtures.GATE_COUNT - 1, gate)
	# Assert
	assert_int(course.gate_count()).is_equal(Fixtures.GATE_COUNT)
	assert_int(gate.group).is_equal(Fixtures.GATE_COUNT - 1)
	assert_array(Array(gate.next)).is_equal([0])
	assert_bool(gate.xform.is_equal_approx(Fixtures.pose(Fixtures.GATE_COUNT - 1))).is_true()
	assert_str(String(course.main_route().kind)).is_equal(String(CourseRoute.KIND_MAIN))
	assert_int(course.route_count()).is_equal(2)
	assert_str(String(course.route_at(1).kind)).is_equal(String(CourseRoute.KIND_BRANCH))
	assert_int(course.item_box_count()).is_equal(2)
	assert_bool(course.item_box_pose(1).is_equal_approx(Fixtures.pose(11))).is_true()
	assert_int(course.grid_pose.size()).is_equal(CourseData.GRID_SLOTS)
	assert_bool(course.grid_pose_at(CourseData.GRID_SLOTS - 1).is_equal_approx(Fixtures.pose(30 + CourseData.GRID_SLOTS - 1))).is_true()


# --- AC 2: data instances --------------------------------------------------------------------------------

func test_course_tuning_tres_loads_with_the_named_fields() -> void:
	# Act
	var tuning: CourseTuning = load(CourseTuning.CORE_PATH) as CourseTuning
	# Assert
	assert_object(tuning).is_not_null()
	assert_float(tuning.progress_rate_cap).is_equal_approx(Fixtures.ADR_PROGRESS_RATE_CAP, 1e-6)
	assert_float(tuning.progress_slack).is_equal_approx(Fixtures.ADR_PROGRESS_SLACK, 1e-6)
	for f in ["offcourse_search_interval_ticks", "wrong_way_distance", "wrong_way_clear", "lost_distance", "locate_window_m"]:
		assert_bool(f in tuning).override_failure_message(f).is_true()
	assert_str(", ".join(tuning.validate())).is_empty()


func test_course_build_settings_tres_loads_with_the_named_fields() -> void:
	# Act
	var settings: CourseBuildSettings = load(CourseBuildSettings.CORE_PATH) as CourseBuildSettings
	# Assert
	assert_object(settings).is_not_null()
	assert_float(settings.sample_spacing_m).is_equal_approx(Fixtures.ADR_SAMPLE_SPACING_M, 1e-6)
	for f in ["fork_merge_tolerance_m", "lateral_scan_range_m", "ground_cast_up_m", "ground_cast_down_m", "gate_sector_tolerance_m"]:
		assert_bool(f in settings).override_failure_message(f).is_true()
	assert_str(", ".join(settings.validate())).is_empty()


func test_validate_names_a_bad_tuning_field() -> void:
	# Arrange
	var tuning: CourseTuning = CourseTuning.new()
	tuning.lost_distance = -1.0
	tuning.offcourse_search_interval_ticks = 0
	# Act
	var problems: String = "\n".join(tuning.validate())
	# Assert
	assert_str(problems).contains("lost_distance").contains("offcourse_search_interval_ticks")
	assert_str(", ".join(CourseTuning.new().validate())).is_empty()


func test_validate_names_a_bad_settings_field() -> void:
	# Arrange
	var settings: CourseBuildSettings = CourseBuildSettings.new()
	settings.sample_spacing_m = 0.0
	settings.gate_sector_tolerance_m = NAN
	# Act
	var problems: String = "\n".join(settings.validate())
	# Assert
	assert_str(problems).contains("sample_spacing_m").contains("gate_sector_tolerance_m")
	assert_str(", ".join(CourseBuildSettings.new().validate())).is_empty()


# --- AC 3: mirror ----------------------------------------------------------------------------------------

func test_mirrored_maps_every_course_data_field() -> void:
	# Arrange
	var src: CourseData = Fixtures.course()
	# Act
	var m: CourseData = src.mirrored()
	# Assert: every stored field has a rule here (a new field fails until it gets one).
	for field: String in Fixtures.stored_fields(src):
		if field == "routes":
			assert_int(m.routes.size()).is_equal(src.routes.size())
		elif field in POSE_FIELDS:
			var a: Array = src.get(field)
			var b: Array = m.get(field)
			assert_int(b.size()).override_failure_message(field).is_equal(a.size())
			assert_int(a.size()).override_failure_message(field + " is empty in the fixture").is_greater(0)
			for i in a.size():
				assert_bool((b[i] as Transform3D).is_equal_approx(Fixtures.reference_mirror(a[i]))).override_failure_message("%s[%d]" % [field, i]).is_true()
		else:
			assert_str(var_to_str(m.get(field))).override_failure_message(field).is_equal(var_to_str(src.get(field)))


func test_mirrored_maps_every_course_route_field() -> void:
	# Arrange
	var course: CourseData = Fixtures.course()
	for ri in course.routes.size():
		var src: CourseRoute = course.routes[ri]
		# Act
		var m: CourseRoute = course.mirrored().routes[ri]
		# Assert: left/right pairs swap.
		for field: String in SWAPPED_PAIRS:
			assert_str(var_to_str(m.get(field))).override_failure_message(field).is_equal(var_to_str(src.get(SWAPPED_PAIRS[field])))
		# Positions and directions: x negated.
		for field: String in X_NEGATED:
			var a: PackedVector3Array = src.get(field)
			var b: PackedVector3Array = m.get(field)
			for i in a.size():
				assert_vector(b[i]).override_failure_message("%s[%d]" % [field, i]).is_equal(Vector3(-a[i].x, a[i].y, a[i].z))
		# Spans: [lo, hi] -> [-hi, -lo], side negated.
		for k in src.span_count():
			assert_float(m.span_lat_lo[k]).is_equal(-src.span_lat_hi[k])
			assert_float(m.span_lat_hi[k]).is_equal(-src.span_lat_lo[k])
			assert_int(m.span_side[k]).is_equal(-src.span_side[k])
		# Lanes: each sample's lanes reversed and negated, still left to right.
		for i in src.sample_count() if src.lane_count > 0 else 0:
			for k in src.lane_count:
				assert_float(m.lane_offset[i * src.lane_count + k]).is_equal(-src.lane_offset[i * src.lane_count + src.lane_count - 1 - k])
			for k in src.lane_count - 1:
				assert_float(m.lane_offset[i * src.lane_count + k]).is_less(m.lane_offset[i * src.lane_count + k + 1])
		assert_int(m.edge_flags.size()).is_equal(src.edge_flags.size())
		assert_int(m.hint_flags.size()).is_equal(src.hint_flags.size())
		# Everything else unchanged.
		for field: String in Fixtures.stored_fields(src):
			if field in SWAPPED_PAIRS or field in X_NEGATED or field in SPECIAL:
				continue
			assert_str(var_to_str(m.get(field))).override_failure_message(field).is_equal(var_to_str(src.get(field)))
	assert_int(course.main_route().lane_count).is_equal(Fixtures.LANE_COUNT)


func test_mirrored_edge_flags_swap_nibbles_and_keep_high_bits() -> void:
	# Arrange
	var src: CourseRoute = Fixtures.course().routes[0]
	var sh: int = CourseRoute.EDGE_RIGHT_SHIFT
	# Act
	var m: CourseRoute = src.mirrored()
	# Assert: the fixture's three samples, spelled out.
	assert_int(m.edge_flags[0]).is_equal((CourseRoute.EDGE_WALL << sh) | CourseRoute.EDGE_DROP)
	assert_int(m.edge_flags[1]).is_equal((CourseRoute.EDGE_OFFROAD << sh) | CourseRoute.EDGE_ROUTE | Fixtures.EDGE_HIGH_BIT)
	assert_int(m.edge_flags[2]).is_equal((CourseRoute.EDGE_WALL | CourseRoute.EDGE_DROP) << sh)


func test_mirrored_hint_flags_swap_only_lane_holds() -> void:
	# Arrange
	var src: CourseRoute = Fixtures.course().routes[1]
	# Act
	var m: CourseRoute = src.mirrored()
	# Assert
	assert_int(m.hint_flags[0]).is_equal(CourseRoute.HINT_LANE_HOLD_RIGHT | CourseRoute.HINT_NO_DRIFT)
	assert_int(m.hint_flags[1]).is_equal(CourseRoute.HINT_LANE_HOLD_LEFT | CourseRoute.HINT_ITEM_HOLD)
	assert_int(m.hint_flags[2]).is_equal(CourseRoute.HINT_LANE_HOLD_LEFT | CourseRoute.HINT_LANE_HOLD_RIGHT)
	assert_str(var_to_str(m.speed_cap)).is_equal(var_to_str(src.speed_cap))


func test_mirror_pose_equals_m_b_m_and_stays_a_rotation() -> void:
	for i in Fixtures.GATE_COUNT:
		# Arrange
		var t: Transform3D = Fixtures.pose(i)
		# Act
		var m: Transform3D = CourseData.mirror_pose(t)
		# Assert
		assert_bool(m.is_equal_approx(Fixtures.reference_mirror(t))).is_true()
		assert_float(m.basis.determinant()).is_equal_approx(1.0, 1e-5)
		# Right stays right of the mirrored travel direction: right = travel x up holds after the mirror.
		assert_bool((-m.basis.z).cross(m.basis.y).is_equal_approx(m.basis.x)).is_true()


func test_mirrored_leaves_source_untouched() -> void:
	# Arrange
	var src: CourseData = Fixtures.course()
	var routes_before: Array[CourseRoute] = src.routes.duplicate()
	var before: Dictionary = Fixtures.dump(src)
	# Act: mirror, then write into the mirror's arrays (any aliasing would reach the source).
	var m: CourseData = src.mirrored()
	m.gate_xform[0] = Transform3D.IDENTITY
	m.gate_half[0] = Vector2.ONE
	m.grid_pose[0] = Transform3D.IDENTITY
	m.routes[0].half_left[0] = -1.0
	m.routes[0].pos[0] = Vector3.ONE
	m.routes[0].edge_flags[0] = -1
	m.routes[0].lane_offset[0] = 1.0
	m.routes[1].hint_flags[0] = -1
	m.routes[0].span_side[0] = 2
	var after: Dictionary = Fixtures.dump(src)
	# Assert
	assert_dict(after).is_equal(before)
	for k in routes_before.size():
		assert_object(src.routes[k]).is_same(routes_before[k])


func test_mirrored_builds_new_route_objects() -> void:
	# Arrange
	var src: CourseData = Fixtures.course()
	# Act
	var m: CourseData = src.mirrored()
	# Assert
	assert_object(m).is_not_same(src)
	for k in src.routes.size():
		assert_object(m.routes[k]).is_not_same(src.routes[k])


func test_mirrored_twice_equals_the_original() -> void:
	# Arrange
	var src: CourseData = Fixtures.course()
	# Act
	var twice: CourseData = src.mirrored().mirrored()
	# Assert: bit-exact, since every mirror step is a sign flip or a swap.
	assert_dict(Fixtures.dump(twice)).is_equal(Fixtures.dump(src))
	assert_dict(Fixtures.dump(src.mirrored())).is_not_equal(Fixtures.dump(src))


# --- review revisions (QL) -------------------------------------------------------------------------------

func _route(kind: StringName) -> CourseRoute:
	var r: CourseRoute = CourseRoute.new()
	r.kind = kind
	return r


func _course_with(rs: Array[CourseRoute]) -> CourseData:
	var c: CourseData = CourseData.new()
	c.routes = rs
	return c


func test_main_route_picks_the_lowest_index_main_and_skips_null() -> void:
	# Arrange
	var branch: CourseRoute = _route(CourseRoute.KIND_BRANCH)
	var main_a: CourseRoute = _route(CourseRoute.KIND_MAIN)
	var main_b: CourseRoute = _route(CourseRoute.KIND_MAIN)
	# Act / Assert
	assert_object(_course_with([branch, main_a]).main_route()).is_same(main_a)
	assert_object(_course_with([branch, main_a, main_b]).main_route()).is_same(main_a)
	assert_object(_course_with([branch]).main_route()).is_null()
	assert_object(_course_with([null, main_a]).main_route()).is_same(main_a)


func test_checkpoint_into_reads_csr_fork_links_and_fixture_values() -> void:
	# Arrange: gate 1 forks to gates 2 and 3, gate 2 joins gate 3.
	var c: CourseData = Fixtures.course()
	c.gate_next_start = PackedInt32Array([0, 1, 3, 4, 5])
	c.gate_next = PackedInt32Array([1, 2, 3, 3, 0])
	var g: CourseGate = CourseGate.new()
	# Act / Assert
	c.checkpoint_into(1, g)
	assert_array(Array(g.next)).is_equal([2, 3])
	c.checkpoint_into(2, g)
	assert_array(Array(g.next)).is_equal([3])
	# The fixture's gate 3, spelled out: half = (HALF_RIGHT_BASE + 3, HALF_LEFT_BASE + 3), s = LAP_LENGTH x 3 / 4.
	Fixtures.course().checkpoint_into(3, g)
	assert_vector(g.half).is_equal(Vector2(8.5, 6.0))
	assert_float(g.s).is_equal(30.0)


func test_accessors_refuse_out_of_range_and_leave_out_unchanged() -> void:
	# Arrange
	var c: CourseData = Fixtures.course()
	var g: CourseGate = CourseGate.new()
	g.group = 99
	g.next = PackedInt32Array([7])
	var short_start: CourseData = Fixtures.course()
	short_start.gate_next_start.resize(Fixtures.GATE_COUNT - 1)
	var link_beyond: CourseData = Fixtures.course()
	link_beyond.gate_next_start[1] = link_beyond.gate_next.size() + 1
	# Act
	c.checkpoint_into(-1, g)
	c.checkpoint_into(Fixtures.GATE_COUNT, g)
	short_start.checkpoint_into(Fixtures.GATE_COUNT - 2, g)
	link_beyond.checkpoint_into(0, g)
	# Assert
	assert_int(g.group).is_equal(99)
	assert_array(Array(g.next)).is_equal([7])
	assert_object(c.route_at(2)).is_null()
	assert_object(c.route_at(-1)).is_null()
	assert_bool(c.item_box_pose(2) == Transform3D.IDENTITY).is_true()
	assert_bool(c.grid_pose_at(CourseData.GRID_SLOTS) == Transform3D.IDENTITY).is_true()
	assert_bool(c.grid_pose_at(-1) == Transform3D.IDENTITY).is_true()


func test_validate_boundaries_zero_tolerance_and_one_tick_are_valid() -> void:
	# Arrange
	var settings: CourseBuildSettings = CourseBuildSettings.new()
	settings.gate_sector_tolerance_m = 0.0
	var tuning: CourseTuning = CourseTuning.new()
	tuning.offcourse_search_interval_ticks = 1
	# Act / Assert
	assert_str(", ".join(settings.validate())).is_empty()
	assert_str(", ".join(tuning.validate())).is_empty()


func test_validate_names_infinite_and_zero_values() -> void:
	# Arrange
	var settings: CourseBuildSettings = CourseBuildSettings.new()
	settings.lateral_scan_range_m = INF
	var tuning: CourseTuning = CourseTuning.new()
	tuning.progress_slack = 0.0
	tuning.locate_window_m = -INF
	# Act
	var s_problems: String = "\n".join(settings.validate())
	var t_problems: String = "\n".join(tuning.validate())
	# Assert
	assert_str(s_problems).contains("lateral_scan_range_m")
	assert_str(t_problems).contains("progress_slack").contains("locate_window_m")
	assert_int(tuning.validate().size()).is_equal(2)


func test_shipped_values_lie_inside_the_gdd_safe_ranges() -> void:
	# Arrange
	var tuning: CourseTuning = load(CourseTuning.CORE_PATH) as CourseTuning
	var settings: CourseBuildSettings = load(CourseBuildSettings.CORE_PATH) as CourseBuildSettings
	# Assert
	for field: String in Fixtures.GDD_TUNING_SAFE_RANGES:
		var r: Array = Fixtures.GDD_TUNING_SAFE_RANGES[field]
		var v: float = float(tuning.get(field))
		assert_bool(v >= float(r[0]) and v <= float(r[1])).override_failure_message("%s = %s outside %s" % [field, v, r]).is_true()
	for field: String in Fixtures.GDD_SETTINGS_SAFE_RANGES:
		var r: Array = Fixtures.GDD_SETTINGS_SAFE_RANGES[field]
		var v: float = float(settings.get(field))
		assert_bool(v >= float(r[0]) and v <= float(r[1])).override_failure_message("%s = %s outside %s" % [field, v, r]).is_true()


func test_mirror_lanes_handles_partial_groups_and_zero_lanes() -> void:
	# Act / Assert: two lanes per sample plus a trailing partial group; zero lanes negates every entry.
	assert_array(Array(CourseRoute.mirror_lanes(PackedFloat32Array([1, 2, 3, 4, 5]), 2))).is_equal([-2.0, -1.0, -4.0, -3.0, -5.0])
	assert_array(Array(CourseRoute.mirror_lanes(PackedFloat32Array([1, -2]), 0))).is_equal([-1.0, 2.0])


func test_mirrored_keeps_a_null_route_slot() -> void:
	# Arrange
	var main: CourseRoute = _route(CourseRoute.KIND_MAIN)
	var c: CourseData = _course_with([main, null])
	# Act
	var m: CourseData = c.mirrored()
	# Assert
	assert_int(m.routes.size()).is_equal(2)
	assert_object(m.routes[1]).is_null()
	assert_object(m.routes[0]).is_not_same(main)
