extends GdUnitTestSuite
## Core-rebuild story 054 Part A: course schema 3, every route table, route_kind and the item-box tables on CourseRuntime
## (ADR-0007 v2.3 section 1 "Course runtime"; docs/architecture/proposals/adr-0007-s3-native-bots.md Part A and
## adr-0007-s3-native-items.md section A). The ring course of story 031 carries the five fixture routes and three boxes of
## route_pack_fixtures.gd. Covers: the round trip (every route field read back through CourseRuntime equals the stored value,
## widened), the mirrored pack, the route_kind codes and the exactly-one-main rule, the CSR, lane, hint, cap, span, junction
## and box refusals (each names its key), zero boxes, and the refusals of the new bound methods.

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")
const _P = preload("res://tests/unit/course/course_progress_test.gd")
const RP = preload("res://tests/unit/course/route_pack_fixtures.gd")

## Packed route key -> [CourseRoute field, how it is packed]: "int" a per-route int, "bool" a per-route bool as 0/1, "float"
## a per-route float, "f32" a PackedFloat32Array widened to PackedFloat64Array, "i32" a PackedInt32Array, "vec" a
## PackedVector3Array. route_kind is checked on its own (a code, not a field copy).
const ROUTE_FIELDS: Dictionary = {
	"route_closed": ["closed", "bool"], "route_length": ["length", "float"], "route_spacing": ["spacing", "float"],
	"route_fork": ["fork_route", "int"], "route_merge": ["merge_route", "int"], "route_fork_along": ["fork_along", "float"],
	"route_merge_along": ["merge_along", "float"], "route_min_speed": ["min_speed", "float"],
	"route_min_boost": ["min_boost", "float"], "route_lane_count": ["lane_count", "int"], "route_pos": ["pos", "vec"],
	"route_tangent": ["tangent", "vec"], "route_up": ["up", "vec"], "route_half_left": ["half_left", "f32"],
	"route_half_right": ["half_right", "f32"], "route_clear_left": ["clear_left", "f32"],
	"route_clear_right": ["clear_right", "f32"], "route_edge_flags": ["edge_flags", "i32"], "route_s_main": ["s_main", "f32"],
	"route_span_next": ["span_next", "i32"], "route_lane_offset": ["lane_offset", "f32"],
	"route_hint_flags": ["hint_flags", "i32"], "route_speed_cap": ["speed_cap", "f32"], "span_from": ["span_from", "f32"],
	"span_to": ["span_to", "f32"], "span_lat_lo": ["span_lat_lo", "f32"], "span_lat_hi": ["span_lat_hi", "f32"],
	"span_value": ["span_value", "f32"], "span_kind": ["span_kind", "i32"], "span_ref": ["span_ref", "i32"],
	"span_side": ["span_side", "i32"],
}
## The box keys of schema 3, in packing order.
const BOX_KEYS: Array[String] = ["box_origin", "box_x", "box_y", "box_z", "box_route", "box_along"]

var _runtimes: Array[CourseRuntime] = []


func before() -> void:
	assert_str(_GUARD.problem()).is_empty()


func after_test() -> void:
	for rt in _runtimes:
		rt.dispose()
	_runtimes.clear()


func runtime(c: CourseData) -> CourseRuntime:
	var rt: CourseRuntime = CourseRuntime.create(c.pack_native())
	assert_object(rt).is_not_null()
	if rt != null:
		_runtimes.append(rt)
	return rt


## The stored value of [param key]'s field on [param r], in the form CourseRuntime.route_field returns it.
static func stored(r: CourseRoute, key: String) -> Variant:
	var spec: Array = ROUTE_FIELDS[key]
	var v: Variant = r.get(spec[0])
	match spec[1]:
		"bool":
			return 1 if v else 0
		"f32":
			return CourseData.widened(v)
	return v


## Asserts every route field and box value [param rt] reads back equals [param c]'s stored value, widened.
func assert_round_trip(rt: CourseRuntime, c: CourseData) -> void:
	assert_int(rt.route_count()).is_equal(c.routes.size())
	for ri in c.routes.size():
		var r: CourseRoute = c.routes[ri]
		assert_int(rt.route_field(ri, "route_kind")).is_equal(CourseRoute.kind_code_of(r.kind))
		for key: String in ROUTE_FIELDS:
			var got: Variant = rt.route_field(ri, key)
			var want: Variant = stored(r, key)
			assert_int(typeof(got)).override_failure_message("route %d %s type" % [ri, key]).is_equal(typeof(want))
			assert_bool(got == want).override_failure_message("route %d %s: native %s, stored %s" % [ri, key, got, want]).is_true()
	assert_int(rt.box_count()).is_equal(c.box_pose.size())
	for b in c.box_pose.size():
		assert_vector(rt.box_field(b, "box_origin")).is_equal(c.box_pose[b].origin)
		assert_vector(rt.box_field(b, "box_x")).is_equal(c.box_pose[b].basis.x)
		assert_vector(rt.box_field(b, "box_y")).is_equal(c.box_pose[b].basis.y)
		assert_vector(rt.box_field(b, "box_z")).is_equal(c.box_pose[b].basis.z)
		assert_int(rt.box_field(b, "box_route")).is_equal(c.box_route[b])
		assert_float(rt.box_field(b, "box_along")).is_equal(float(c.box_along[b]))


# --- round trip -----------------------------------------------------------------------------------------------------------

func test_every_route_field_reads_back_through_course_runtime_widened() -> void:
	# Arrange: the ring with five routes (one of each kind) and three boxes.
	var c: CourseData = _P.ring_course()
	# Act
	var rt: CourseRuntime = runtime(c)
	# Assert: every field of every route and every box value equals the stored one (floats widened, exact).
	assert_int(rt.main_route()).is_equal(RP.MAIN)
	assert_round_trip(rt, c)
	# The fixture exercises every table: lanes, hints, caps, spans and junctions are not empty.
	assert_int((rt.route_field(RP.MAIN, "route_lane_offset") as PackedFloat64Array).size()).is_equal(RP.MAIN_LANES * RP.SAMPLES[RP.MAIN])
	assert_int((rt.route_field(RP.BRANCH, "route_hint_flags") as PackedInt32Array).size()).is_equal(RP.SAMPLES[RP.BRANCH])
	assert_int((rt.route_field(RP.CPU, "route_speed_cap") as PackedFloat64Array).size()).is_equal(RP.SAMPLES[RP.CPU])
	assert_int((rt.route_field(RP.ITEM, "span_from") as PackedFloat64Array).size()).is_equal(0)
	assert_array(rt.route_field(RP.CUT, "route_span_next")).is_equal(PackedInt32Array([0, 0, 1]))


func test_pack_lays_routes_out_in_csr_form_with_floats_widened() -> void:
	# Arrange
	var c: CourseData = _P.ring_course()
	# Act
	var packed: Dictionary = c.pack_native()
	# Assert: CSR starts over the five routes, in routes order; float tables are PackedFloat64Array.
	var expect_samples: PackedInt32Array = PackedInt32Array([0])
	var expect_spans: PackedInt32Array = PackedInt32Array([0])
	for r: CourseRoute in c.routes:
		expect_samples.append(expect_samples[-1] + r.sample_count())
		expect_spans.append(expect_spans[-1] + r.span_count())
	assert_array(packed["route_sample_start"]).is_equal(expect_samples)
	assert_array(packed["route_span_start"]).is_equal(expect_spans)
	assert_array(packed["route_lane_start"]).is_equal(PackedInt32Array([0, 10, 10, 10, 10, 10]))
	assert_array(packed["route_hint_start"]).is_equal(PackedInt32Array([0, 0, 4, 7, 7, 7]))
	assert_array(packed["route_cap_start"]).is_equal(PackedInt32Array([0, 0, 4, 7, 9, 9]))
	assert_array(packed["route_kind"]).is_equal(PackedInt32Array([0, 1, 2, 3, 4]))
	assert_int(typeof(packed["route_half_left"])).is_equal(TYPE_PACKED_FLOAT64_ARRAY)
	assert_int(typeof(packed["box_along"])).is_equal(TYPE_PACKED_FLOAT64_ARRAY)
	assert_bool(packed.has("main_route")).is_false()


func test_mirrored_pack_reads_back_the_mirrored_routes() -> void:
	# Arrange
	var c: CourseData = _P.ring_course()
	var m: CourseData = c.mirrored()
	# Act
	var rt: CourseRuntime = runtime(m)
	# Assert: the runtime holds the mirrored tables (left and right swapped, x negated), not the source's.
	assert_round_trip(rt, m)
	var main: CourseRoute = c.routes[RP.MAIN]
	assert_bool(rt.route_field(RP.MAIN, "route_half_left") == CourseData.widened(main.half_right)).is_true()
	assert_bool(rt.route_field(RP.MAIN, "route_half_left") == CourseData.widened(main.half_left)).is_false()
	var pos: PackedVector3Array = rt.route_field(RP.MAIN, "route_pos")
	assert_float(pos[1].x).is_equal(-main.pos[1].x)
	assert_vector(rt.box_field(0, "box_origin")).is_equal(CourseData.mirror_pose(c.box_pose[0]).origin)


func test_zero_boxes_pack_empty_tables_and_load() -> void:
	# Arrange: today's built courses carry no boxes (story 053 fills box_pose).
	var c: CourseData = _P.ring_course()
	c.box_pose = []
	c.box_route = PackedInt32Array()
	c.box_along = PackedFloat32Array()
	# Act
	var packed: Dictionary = c.pack_native()
	var rt: CourseRuntime = runtime(c)
	# Assert
	for key: String in BOX_KEYS:
		assert_int(packed[key].size()).override_failure_message(key).is_equal(0)
	assert_int(rt.box_count()).is_equal(0)


# --- route_kind -----------------------------------------------------------------------------------------------------------

func test_route_kind_codes_agree_on_both_sides() -> void:
	# Arrange / Act / Assert
	assert_int(CourseRoute.KIND_CODE_MAIN).is_equal(CourseRuntime.ROUTE_KIND_MAIN)
	assert_int(CourseRoute.KIND_CODE_CUT + 1).is_equal(CourseRuntime.ROUTE_KIND_COUNT)
	assert_int(CourseRoute.kind_code_of(CourseRoute.KIND_MAIN)).is_equal(0)
	assert_int(CourseRoute.kind_code_of(CourseRoute.KIND_BRANCH)).is_equal(1)
	assert_int(CourseRoute.kind_code_of(CourseRoute.KIND_CPU)).is_equal(2)
	assert_int(CourseRoute.kind_code_of(CourseRoute.KIND_ITEM)).is_equal(3)
	assert_int(CourseRoute.kind_code_of(CourseRoute.KIND_CUT)).is_equal(4)
	assert_int(CourseRoute.kind_code_of(&"deck")).is_equal(CourseRoute.KIND_CODE_UNKNOWN)


func test_main_index_is_the_one_route_of_kind_main() -> void:
	# Arrange: the main route moved to index 2 (kinds swapped with the cpu route; refs follow the kind, not the index).
	var c: CourseData = _P.ring_course()
	var packed: Dictionary = c.pack_native()
	packed["route_kind"] = PackedInt32Array([2, 1, 0, 3, 4])
	# Act
	var rt: CourseRuntime = CourseRuntime.create(packed)
	_runtimes.append(rt)
	# Assert
	assert_int(rt.main_route()).is_equal(2)


func test_refuses_no_main_two_mains_and_an_unknown_kind() -> void:
	# Arrange
	var none: Dictionary = _P.ring_course().pack_native()
	none["route_kind"] = PackedInt32Array([1, 1, 2, 3, 4])
	var two: Dictionary = _P.ring_course().pack_native()
	two["route_kind"] = PackedInt32Array([0, 0, 2, 3, 4])
	var unknown: Dictionary = _P.ring_course().pack_native()
	unknown["route_kind"] = PackedInt32Array([0, 1, 2, 3, 5])
	var null_route: CourseData = _P.ring_course()
	null_route.routes[RP.ITEM] = null
	var no_routes: CourseData = _P.ring_course()
	no_routes.routes = []
	no_routes.box_pose = []
	no_routes.box_route = PackedInt32Array()
	no_routes.box_along = PackedFloat32Array()
	# Act / Assert
	assert_str(CourseRuntime.validate_packed(none)).contains("'route_kind' has 0 routes of kind 0")
	assert_str(CourseRuntime.validate_packed(two)).contains("'route_kind' has 2 routes of kind 0")
	assert_str(CourseRuntime.validate_packed(unknown)).contains("'route_kind'[4]")
	assert_str(CourseRuntime.validate_packed(null_route.pack_native())).contains("'route_kind'[3]")
	assert_str(CourseRuntime.validate_packed(no_routes.pack_native())).contains("'route_kind' has 0 routes of kind 0")
	assert_object(CourseRuntime.create(two)).is_null()


# --- refusals -------------------------------------------------------------------------------------------------------------

func test_refuses_bad_csr_lane_hint_cap_span_junction_and_box_tables() -> void:
	# Arrange: one defect per copy; the key is the substring the message must contain.
	var cases: Dictionary = {}
	var p: Dictionary = _P.ring_course().pack_native()
	p["route_sample_start"][0] = 1
	cases["'route_sample_start' does not begin at 0"] = p
	p = _P.ring_course().pack_native()
	p["route_sample_start"][2] = 3  # 0, 5, 3, ...: decreases at route 1
	cases["'route_sample_start' decreases at route 1"] = p
	p = _P.ring_course().pack_native()
	p["route_sample_start"].remove_at(5)
	cases["'route_sample_start' has 5 entries, expected 6"] = p
	p = _P.ring_course().pack_native()
	p["route_sample_start"][5] -= 1
	cases["'route_sample_start' ends at"] = p
	p = _P.ring_course().pack_native()
	p["route_half_right"].remove_at(0)
	cases["'route_half_right' has"] = p
	p = _P.ring_course().pack_native()
	p["route_lane_count"][RP.MAIN] = 3
	cases["'route_lane_start' gives route 0"] = p
	p = _P.ring_course().pack_native()
	p["route_lane_start"][0] = 2
	cases["'route_lane_start' does not begin at 0"] = p
	p = _P.ring_course().pack_native()
	p["route_hint_flags"].remove_at(6)
	p["route_hint_start"][3] = 6
	p["route_hint_start"][4] = 6
	p["route_hint_start"][5] = 6
	cases["'route_hint_start' gives route 2"] = p
	p = _P.ring_course().pack_native()
	p["route_hint_start"][0] = 1
	cases["'route_hint_start' does not begin at 0"] = p
	p = _P.ring_course().pack_native()
	p["route_speed_cap"].remove_at(0)
	for k in range(2, 6):
		p["route_cap_start"][k] -= 1
	cases["'route_cap_start' gives route 1"] = p
	p = _P.ring_course().pack_native()
	p["route_span_start"][1] = 7  # 0, 7, 5, ...: decreases at route 1
	cases["'route_span_start' decreases at route 1"] = p
	p = _P.ring_course().pack_native()
	p["route_span_start"][5] = 5
	cases["'route_span_start' ends at 5"] = p
	p = _P.ring_course().pack_native()
	p["span_side"].append(0)
	cases["'span_side' has"] = p
	p = _P.ring_course().pack_native()
	p["route_span_next"][0] = 4  # main has 3 spans
	cases["'route_span_next'[0] is 4"] = p
	p = _P.ring_course().pack_native()
	p["route_span_next"][1] = -1
	cases["'route_span_next'[1] is -1"] = p
	p = _P.ring_course().pack_native()
	p["span_ref"][1] = 5  # main's JUNCTION span names route 5 (there are 5 routes)
	cases["'span_ref'[1] is 5 on a JUNCTION span"] = p
	p = _P.ring_course().pack_native()
	p["route_fork"][RP.BRANCH] = 7
	cases["'route_fork'[1] is 7"] = p
	p = _P.ring_course().pack_native()
	p["route_merge"][RP.CUT] = -2
	cases["'route_merge'[4] is -2"] = p
	p = _P.ring_course().pack_native()
	p["route_fork_along"][RP.BRANCH] = 8.5  # main is 8 m long
	cases["'route_fork_along'[1] is 8.5"] = p
	p = _P.ring_course().pack_native()
	p["route_merge_along"][RP.CUT] = 6.5  # the branch is 6 m long
	cases["'route_merge_along'[4] is 6.5"] = p
	p = _P.ring_course().pack_native()
	p["route_fork_along"][RP.CPU] = 0.0  # no fork, so the along must be -1.0
	cases["'route_fork_along'[2] is 0"] = p
	p = _P.ring_course().pack_native()
	p["route_lane_count"][RP.ITEM] = -1
	cases["'route_lane_count'[3] is negative"] = p
	p = _P.ring_course().pack_native()
	p["route_length"].append(1.0)
	cases["'route_length' has 6 entries for 5 routes"] = p
	for key: String in BOX_KEYS.slice(1):
		p = _P.ring_course().pack_native()
		p[key].remove_at(0)
		cases["'%s' has 2 entries for 3 boxes" % key] = p
	p = _P.ring_course().pack_native()
	p["box_route"][2] = 5
	cases["'box_route'[2] is 5"] = p
	p = _P.ring_course().pack_native()
	p["box_route"][0] = -1
	cases["'box_route'[0] is -1"] = p
	# Act / Assert: each copy is refused with a message naming its key; create refuses too.
	for expected: String in cases:
		var msg: String = CourseRuntime.validate_packed(cases[expected])
		assert_str(msg).override_failure_message("case %s gave '%s'" % [expected, msg]).contains(expected)
	assert_object(CourseRuntime.create(cases["'box_route'[2] is 5"])).is_null()
	assert_str(CourseRuntime.validate_packed(_P.ring_course().pack_native())).is_empty()


func test_new_bound_methods_refuse_when_unbuilt_out_of_range_or_given_an_unknown_key() -> void:
	# Arrange
	var unbuilt: CourseRuntime = CourseRuntime.new()
	var rt: CourseRuntime = runtime(_P.ring_course())
	# Act / Assert
	assert_int(unbuilt.route_count()).is_equal(-1)
	assert_int(unbuilt.main_route()).is_equal(-1)
	assert_int(unbuilt.box_count()).is_equal(-1)
	assert_that(unbuilt.route_field(0, "route_pos")).is_null()
	assert_that(unbuilt.box_field(0, "box_origin")).is_null()
	assert_that(rt.route_field(-1, "route_pos")).is_null()
	assert_that(rt.route_field(5, "route_pos")).is_null()
	assert_that(rt.route_field(0, "route_sample_start")).is_null()
	assert_that(rt.route_field(0, "route_id")).is_null()
	assert_that(rt.box_field(3, "box_origin")).is_null()
	assert_that(rt.box_field(0, "box_pose")).is_null()
	rt.dispose()
	assert_int(rt.route_count()).is_equal(-1)
