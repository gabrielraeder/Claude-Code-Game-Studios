extends GdUnitTestSuite
## Core-rebuild story 069 AC1 (waiver file and schema) and AC2 (first-corner waiver applied after
## build_settings_from): src/pipeline/legacy_track_waivers.gd, its shipped instance
## assets/data/core/legacy_track_waivers.tres, and TrackBaker.with_waivers / bake_key.
##
## Story criteria -> tests:
##   AC1 FAIL fixtures  test_bad_entries_each_refuse_with_a_line_naming_the_entry,
##                      test_bad_waiver_file_refuses_the_import_with_an_i2_line
##   AC1 PASS           test_shipped_file_loads_with_five_usable_entries, test_castle_key_text_holds_its_pairs_sorted,
##                      test_bake_key_changes_only_for_the_waived_track, test_waiver_key_text_crlf_and_lf_agree
##   AC2                test_first_corner_waiver_applies_only_that_field_to_its_track
##   D9 I18 (a) row     test_sector_outside_row_refuses_a_lowering_a_wrong_rounding_a_mesh_and_a_non_legacy_id,
##                      test_sector_outside_row_applies_to_its_track_only_through_track_limit,
##                      test_i18_outside_limit_reads_the_waiver_of_the_baked_track

const TF = preload("res://tests/unit/pipeline/track_scene_fixtures.gd")
const Waivers = preload("res://src/pipeline/legacy_track_waivers.gd")
const Waiver = preload("res://src/pipeline/legacy_track_waiver.gd")
const Baker = preload("res://src/pipeline/track_baker.gd")
const Bake = preload("res://src/pipeline/track_checks_bake.gd")
const Checks = preload("res://src/pipeline/track_checks.gd")
const Limits = preload("res://src/pipeline/track_import_limits.gd")
const BuildSettings = preload("res://src/core/course/course_build_settings.gd")

const CASTLE: StringName = &"castle_circuit"
const DUNGEON: StringName = &"dungeon_depths"
const REASON: String = "story 069 fixture"
## The shipped values (ADR-0004 section 14 v3.5; ADR-0005 I9 v3.4): the point of these tests.
const CASTLE_CORNER: float = 35.0
const CASTLE_CORNER_MEASURED: float = 35.015
const DUNGEON_CORNER: float = 21.2
const CASTLE_WALL: float = 70.6
const CASTLE_WALL_MEASURED: float = 70.511
const WIDE_MESH: StringName = &"walls_standard_wide"
## The I18 (a) rows (ADR-0004 section 14 v3.6, story 069 D9).
const CASTLE_OUTSIDE: float = 10.5
const CASTLE_OUTSIDE_MEASURED: float = 10.478
const DUNGEON_OUTSIDE: float = 5.1
const GLB: String = "glb bytes"
const BF = preload("res://tests/unit/course/course_builder_fixtures.gd")
## Story 066 hash guard: this suite builds a native CollisionQuery.
const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")
## AC2 failing fixture: the ring scaled in x and z so its first corner (gate 1, 45 deg, 4 chords out) sits here (m).
const SHORT_CORNER_M: float = 30.0
## A track id with no waiver entry (AC2 failing fixture).
const UNLISTED: StringName = &"fixture_track"
## The shared first_corner_min_m the unlisted track keeps (ADR-0004 section 14, GDD 3.5.5 rule 2).
const SHARED_CORNER: float = 60.0
## Story 034's oracle copy of the first-corner waivers (read by tools/legacy_test_bake.gd).
const ORACLE_PATH: String = "res://tools/parity/course_equivalence.json"


func before() -> void:
	assert_str(_GUARD.problem()).is_empty()


func _shipped() -> Waivers:
	return load(Waivers.CORE_PATH) as Waivers


func _settings() -> BuildSettings:
	return load(BuildSettings.CORE_PATH) as BuildSettings


func _limits() -> Limits:
	return load(Limits.CORE_PATH) as Limits


func _entry(track: StringName, field: StringName, value: float, measured: float, reason: String = REASON, mesh: StringName = &"") -> Waiver:
	var w: Waiver = Waiver.new()
	w.track_id = track
	w.field = field
	w.value = value
	w.measured = measured
	w.reason = reason
	w.mesh = mesh
	return w


## The shipped waivers without the rows of [param field].
func _shipped_without(field: StringName) -> Waivers:
	var out: Waivers = Waivers.new()
	for e: Waiver in _shipped().entries:
		if e.field != field:
			out.entries.append(e)
	return out


func _with(entries: Array) -> Waivers:
	var out: Waivers = Waivers.new()
	for e: Waiver in entries:
		out.entries.append(e)
	return out


func _problems(entry: Waiver) -> PackedStringArray:
	return _with([entry]).problems(_settings(), _limits())


func test_shipped_file_loads_with_five_usable_entries() -> void:
	var w: Waivers = _shipped()
	assert_object(w).is_not_null()
	assert_int(w.entries.size()).is_equal(5)
	assert_array(Array(w.problems(_settings(), _limits()))).is_empty()
	assert_float(w.limit_for(CASTLE, &"wall_route_max_dist_m", WIDE_MESH, _limits().wall_route_max_dist_m)).is_equal_approx(CASTLE_WALL, 1e-6)
	assert_float(w.limit_for(CASTLE, &"wall_route_max_dist_m", &"walls_standard", _limits().wall_route_max_dist_m)).is_equal(_limits().wall_route_max_dist_m)
	assert_float(w.limit_for(DUNGEON, &"wall_route_max_dist_m", WIDE_MESH, _limits().wall_route_max_dist_m)).is_equal(_limits().wall_route_max_dist_m)


func test_bad_entries_each_refuse_with_a_line_naming_the_entry() -> void:
	var cases: Array = [
		[_entry(&"test_track", &"first_corner_min_m", CASTLE_CORNER, CASTLE_CORNER_MEASURED), "not a legacy track"],
		[_entry(CASTLE, &"sample_spacing_m", 0.9, 0.95), "not on the allow-list"],
		[_entry(CASTLE, &"first_corner_min_m", 36.0, CASTLE_CORNER_MEASURED), "rounded down"],
		[_entry(CASTLE, &"wall_route_max_dist_m", 20.0, 20.0, REASON, WIDE_MESH), "lowers"],
		[_entry(CASTLE, &"first_corner_min_m", CASTLE_CORNER, CASTLE_CORNER_MEASURED, ""), "reason is empty"],
		[_entry(CASTLE, &"first_corner_min_m", CASTLE_CORNER, CASTLE_CORNER_MEASURED, REASON, WIDE_MESH), "not a per-mesh field"],
		[_entry(CASTLE, &"wall_route_max_dist_m", 70.5, CASTLE_WALL_MEASURED, REASON, WIDE_MESH), "rounded up"],
		[_entry(CASTLE, &"wall_route_max_dist_m", CASTLE_WALL, CASTLE_WALL_MEASURED), "name the one wall mesh"],
	]
	for c: Array in cases:
		var p: PackedStringArray = _problems(c[0])
		assert_int(p.size()).override_failure_message("%s: %s" % [c[1], p]).is_greater(0)
		assert_str("\n".join(p)).contains("legacy_track_waivers entry 0 (").contains(c[1])


func test_bad_waiver_file_refuses_the_import_with_an_i2_line() -> void:
	var ctx: Dictionary = TF.ctx()
	ctx[Bake.CTX_WAIVERS] = _with([_entry(&"test_track", &"first_corner_min_m", CASTLE_CORNER, CASTLE_CORNER_MEASURED)])
	var report: Dictionary = TF.baker().bake(auto_free(TF.good_scene()), ctx)
	assert_bool(report["refused"]).is_true()
	assert_str("\n".join(report["lines"])).contains("TRACK_IMPORT FAIL I2").contains("not a legacy track")
	var missing: Dictionary = TF.ctx()
	missing[Bake.CTX_WAIVERS] = null
	var na: Dictionary = TF.baker().bake(auto_free(TF.good_scene()), missing)
	assert_bool(na["refused"]).is_true()
	assert_str("\n".join(na["lines"])).contains("TRACK_IMPORT NOT_ASSESSED I2").contains("legacy_track_waivers.tres did not load")
	# TF.ctx()'s limits copy widens sector_outside_max_m for the ring fixture (I18_RING_OUTSIDE_M), so the shipped
	# I18 rows would read as lowering it; the shipped file is baked here without them (their direction is judged
	# against the shipped limits in test_shipped_file_loads_with_five_usable_entries).
	var shipped: Dictionary = TF.ctx()
	shipped[Bake.CTX_WAIVERS] = _shipped_without(&"sector_outside_max_m")
	assert_bool(TF.baker().bake(auto_free(TF.good_scene()), shipped)["refused"]).is_false()


func test_castle_key_text_holds_its_pairs_sorted() -> void:
	var w: Waivers = _shipped()
	assert_str(w.key_text(CASTLE)).is_equal("first_corner_min_m=%s\nsector_outside_max_m=%s\nwall_route_max_dist_m@walls_standard_wide=%s" % [
			CASTLE_CORNER, CASTLE_OUTSIDE, CASTLE_WALL])
	assert_str(w.key_text(DUNGEON)).is_equal("first_corner_min_m=%s\nsector_outside_max_m=%s" % [DUNGEON_CORNER, DUNGEON_OUTSIDE])
	assert_str(w.key_text(&"test_track")).is_empty()


func test_bake_key_changes_only_for_the_waived_track() -> void:
	var texts: Dictionary = TF.ctx()[Baker.CTX_KEY_TEXTS]
	var glb: PackedByteArray = GLB.to_utf8_buffer()
	var w: Waivers = _shipped()
	var base: String = Baker.bake_key(glb, texts)
	assert_str(Baker.bake_key(glb, Baker.key_texts_with_waivers(texts, w, &"test_track"))).is_equal(base)
	var castle: String = Baker.bake_key(glb, Baker.key_texts_with_waivers(texts, w, CASTLE))
	var dungeon: String = Baker.bake_key(glb, Baker.key_texts_with_waivers(texts, w, DUNGEON))
	assert_str(castle).is_not_equal(base)
	var changed: Waivers = w.duplicate(true) as Waivers
	changed.entries[0].value = 34.0
	assert_str(Baker.bake_key(glb, Baker.key_texts_with_waivers(texts, changed, CASTLE))).is_not_equal(castle)
	assert_str(Baker.bake_key(glb, Baker.key_texts_with_waivers(texts, changed, DUNGEON))).is_equal(dungeon)


func test_waiver_key_text_crlf_and_lf_agree() -> void:
	var texts: Dictionary = TF.ctx()[Baker.CTX_KEY_TEXTS]
	var glb: PackedByteArray = GLB.to_utf8_buffer()
	var lf: Dictionary = Baker.key_texts_with_waivers(texts, _shipped(), CASTLE)
	var crlf: Dictionary = lf.duplicate()
	crlf[Baker.KEY_WAIVERS] = (lf[Baker.KEY_WAIVERS] as String).replace("\n", "\r\n")
	assert_str(Baker.bake_key(glb, crlf)).is_equal(Baker.bake_key(glb, lf))


func test_first_corner_waiver_applies_only_that_field_to_its_track() -> void:
	var ctx: Dictionary = TF.ctx()
	ctx[Bake.CTX_WAIVERS] = _shipped()
	ctx[Checks.CTX_LIMITS] = _limits()  # the shipped limits judge the shipped rows (TF widens the I18 ones)
	var shared: BuildSettings = ctx[Bake.CTX_BUILD_SETTINGS]
	for track: StringName in [CASTLE, DUNGEON, &"test_track"]:
		var i2: Dictionary = Checks.new_result()
		var got: BuildSettings = Baker.with_waivers(ctx, track, i2)[Bake.CTX_BUILD_SETTINGS]
		assert_array(Array(i2[Checks.FAIL])).is_empty()
		var expect: float = {CASTLE: CASTLE_CORNER, DUNGEON: DUNGEON_CORNER}.get(track, shared.first_corner_min_m)
		assert_float(got.first_corner_min_m).is_equal_approx(expect, 1e-6)
		for prop: Dictionary in shared.get_property_list():
			if (prop["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE) and prop["name"] != "first_corner_min_m":
				assert_that(got.get(prop["name"])).is_equal(shared.get(prop["name"]))
	assert_float(shared.first_corner_min_m).is_equal(_settings().first_corner_min_m)


## AC2 failing fixture: a track with no waiver entry keeps 60 m, so a first corner at 30 m FAILs I15.first_corner.
func test_unlisted_track_with_a_30_m_first_corner_fails_first_corner_at_60_m() -> void:
	# Arrange
	var ctx: Dictionary = TF.ctx()
	ctx[Bake.CTX_WAIVERS] = _shipped()
	ctx[Checks.CTX_LIMITS] = _limits()  # the shipped limits judge the shipped rows (TF widens the I18 ones)
	var i2: Dictionary = Checks.new_result()
	var settings: BuildSettings = Baker.with_waivers(ctx, UNLISTED, i2)[Bake.CTX_BUILD_SETTINGS]
	var chord: float = BF.vertex_point(BF.R_MAIN, 0).distance_to(BF.vertex_point(BF.R_MAIN, 1))
	var a: CourseAuthoring = _flat_scaled(BF._base(1), SHORT_CORNER_M / (chord * 4.0))
	var q: CollisionQuery = CollisionQuery.create(BF.ground().pack_native())
	# Act
	var line: CourseCheckLine = CourseBuilder.new().build(a, q, settings, BF.context()).line(CourseBuilder.CHECK_FIRST_CORNER)
	q.dispose()
	# Assert
	assert_array(Array(i2[Checks.FAIL])).is_empty()
	assert_float(settings.first_corner_min_m).is_equal(SHARED_CORNER)
	assert_object(line).is_not_null()
	assert_int(line.verdict).override_failure_message(line.message).is_equal(CourseCheckLine.Verdict.FAIL)
	assert_str(line.message).contains("gate 1 turns 45.0 deg from gate 0 at s 30.000 m, under 60.000 m after the line")


## Story 034's oracle keeps its own first-corner waivers; they must equal the shipped .tres rows (story 069).
func test_oracle_legacy_waivers_equal_the_shipped_first_corner_rows() -> void:
	# Arrange
	var f: FileAccess = FileAccess.open(ORACLE_PATH, FileAccess.READ)
	assert_object(f).is_not_null()
	var oracle: Dictionary = (JSON.parse_string(f.get_as_text()) as Dictionary)["legacy_waivers"]["first_corner_min_m"]
	var shipped: Dictionary = {}
	for w: Waiver in _shipped().entries:
		if w.field == &"first_corner_min_m":
			shipped[String(w.track_id)] = w.value
	# Assert
	assert_array(oracle.keys()).contains_exactly_in_any_order(shipped.keys())
	for id: String in shipped:
		assert_float(float(oracle[id])).is_equal_approx(float(shipped[id]), 1e-9)


## [param a] with every position moved toward the centre by [param k] in x and z (heights kept, so the ground stays put).
func _flat_scaled(a: CourseAuthoring, k: float) -> CourseAuthoring:
	var scale: Callable = func(o: Vector3) -> Vector3: return Vector3(o.x * k, o.y, o.z * k)
	for g: CourseAuthoring.Gate in a.gates:
		g.pose.origin = scale.call(g.pose.origin)
	for r: CourseAuthoring.Route in a.routes:
		var pts: PackedVector3Array = r.points
		for i: int in pts.size():
			pts[i] = scale.call(pts[i])
		r.points = pts
	for r: CourseAuthoring.Respawn in a.respawns:
		r.pose.origin = scale.call(r.pose.origin)
	for gp: CourseAuthoring.GridPose in a.grid:
		gp.pose.origin = scale.call(gp.pose.origin)
	for b: CourseAuthoring.ItemBox in a.item_boxes:
		b.pose.origin = scale.call(b.pose.origin)
	return a


# --- D9: the I18 (a) row sector_outside_max_m (ADR-0004 section 14 v3.6) -----------------------------------------

func test_sector_outside_row_refuses_a_lowering_a_wrong_rounding_a_mesh_and_a_non_legacy_id() -> void:
	var shared: float = _limits().sector_outside_max_m
	var cases: Array = [
		[_entry(CASTLE, &"sector_outside_max_m", 0.3, 0.3), "lowers"],
		[_entry(CASTLE, &"sector_outside_max_m", 10.4, CASTLE_OUTSIDE_MEASURED), "rounded up"],
		[_entry(CASTLE, &"sector_outside_max_m", 10.6, CASTLE_OUTSIDE_MEASURED), "rounded up"],
		[_entry(CASTLE, &"sector_outside_max_m", CASTLE_OUTSIDE, CASTLE_OUTSIDE_MEASURED, REASON, WIDE_MESH), "not a per-mesh field"],
		[_entry(&"test_track", &"sector_outside_max_m", CASTLE_OUTSIDE, CASTLE_OUTSIDE_MEASURED), "not a legacy track"],
	]
	for c: Array in cases:
		var p: PackedStringArray = _problems(c[0])
		assert_int(p.size()).override_failure_message("%s: %s" % [c[1], p]).is_greater(0)
		assert_str("\n".join(p)).contains("legacy_track_waivers entry 0 (").contains(c[1])
	assert_array(Array(_problems(_entry(CASTLE, &"sector_outside_max_m", CASTLE_OUTSIDE, CASTLE_OUTSIDE_MEASURED)))).is_empty()
	assert_float(shared).is_less(CASTLE_OUTSIDE)


func test_sector_outside_row_applies_to_its_track_only_through_track_limit() -> void:
	var w: Waivers = _shipped()
	var shared: float = _limits().sector_outside_max_m
	assert_float(w.track_limit(CASTLE, &"sector_outside_max_m", shared)).is_equal_approx(CASTLE_OUTSIDE, 1e-6)
	assert_float(w.track_limit(DUNGEON, &"sector_outside_max_m", shared)).is_equal_approx(DUNGEON_OUTSIDE, 1e-6)
	assert_float(w.track_limit(&"test_track", &"sector_outside_max_m", shared)).is_equal(shared)
	# A per-mesh row and a settings row are never whole-track limits.
	assert_float(w.track_limit(CASTLE, &"wall_route_max_dist_m", 30.0)).is_equal(30.0)
	assert_float(w.track_limit(CASTLE, &"first_corner_min_m", 60.0)).is_equal(60.0)
	# The row is not a CourseBuildSettings field: apply_settings leaves the settings as they are but first corner.
	assert_bool("sector_outside_max_m" in _settings()).is_false()


func test_i18_outside_limit_reads_the_waiver_of_the_baked_track() -> void:
	var shared: float = _limits().sector_outside_max_m
	var ctx: Dictionary = {Checks.CTX_LIMITS: _limits(), Bake.CTX_WAIVERS: _shipped(), Bake.CTX_TRACK_ID: String(CASTLE)}
	assert_float(Bake.i18_outside_limit(ctx)).is_equal_approx(CASTLE_OUTSIDE, 1e-6)
	ctx[Bake.CTX_TRACK_ID] = "test_track"
	assert_float(Bake.i18_outside_limit(ctx)).is_equal(shared)
	ctx.erase(Bake.CTX_WAIVERS)
	ctx[Bake.CTX_TRACK_ID] = String(CASTLE)
	assert_float(Bake.i18_outside_limit(ctx)).is_equal(shared)
