extends GdUnitTestSuite
## Core-rebuild story 069 AC1 (waiver file and schema) and AC2 (first-corner waiver applied after
## build_settings_from): src/pipeline/legacy_track_waivers.gd, its shipped instance
## assets/data/core/legacy_track_waivers.tres, and TrackBaker.with_waivers / bake_key.
##
## Story criteria -> tests:
##   AC1 FAIL fixtures  test_bad_entries_each_refuse_with_a_line_naming_the_entry,
##                      test_bad_waiver_file_refuses_the_import_with_an_i2_line
##   AC1 PASS           test_shipped_file_loads_with_three_usable_entries, test_castle_key_text_holds_its_pairs_sorted,
##                      test_bake_key_changes_only_for_the_waived_track, test_waiver_key_text_crlf_and_lf_agree
##   AC2                test_first_corner_waiver_applies_only_that_field_to_its_track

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
const GLB: String = "glb bytes"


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


func _with(entries: Array) -> Waivers:
	var out: Waivers = Waivers.new()
	for e: Waiver in entries:
		out.entries.append(e)
	return out


func _problems(entry: Waiver) -> PackedStringArray:
	return _with([entry]).problems(_settings(), _limits())


func test_shipped_file_loads_with_three_usable_entries() -> void:
	var w: Waivers = _shipped()
	assert_object(w).is_not_null()
	assert_int(w.entries.size()).is_equal(3)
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
	var shipped: Dictionary = TF.ctx()
	shipped[Bake.CTX_WAIVERS] = _shipped()
	assert_bool(TF.baker().bake(auto_free(TF.good_scene()), shipped)["refused"]).is_false()


func test_castle_key_text_holds_its_pairs_sorted() -> void:
	var w: Waivers = _shipped()
	assert_str(w.key_text(CASTLE)).is_equal("first_corner_min_m=%s\nwall_route_max_dist_m@walls_standard_wide=%s" % [CASTLE_CORNER, CASTLE_WALL])
	assert_str(w.key_text(DUNGEON)).is_equal("first_corner_min_m=%s" % DUNGEON_CORNER)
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
