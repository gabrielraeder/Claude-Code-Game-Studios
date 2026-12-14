extends GdUnitTestSuite
## Core-rebuild story 009, criterion "Types" as deviated by ADR-0007 (see production/qa/evidence/core-rebuild-story-009/):
## KartIntent is an internal native struct (its field list is pinned through KartDataCheck.intent_field_names()), the kart
## snapshot is the RaceLayout row (pose, speed and flag bits exist there; no second type), and VehicleStats / KartPhysicsConfig
## reach native code only through pack_native(), pinned here by keys, order, types and the native validation by key.

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")

const CONFIG_KEYS: Array[String] = ["schema_version", "slide_max_sweeps", "wall_skin", "max_depenetration_per_tick",
		"broadphase_margin", "bot_push_mult", "ground_ray_retry_offset_m"]
const ARRAY_KEYS: Array[String] = ["drift_tier_times", "drift_boost_times", "start_boost_times", "hit_slowdown_profiles",
		"ground_probe_points"]
## Float properties of VehicleStats that are deliberately not packed.
const NOT_PACKED: Array[String] = []


func before() -> void:
	assert_str(_GUARD.problem()).is_empty()


func _cart() -> VehicleStats:
	return load("res://assets/data/core/vehicles/armored_cart.tres")


func test_kart_intent_is_a_native_struct_with_the_adr_fields() -> void:
	# Assert: ADR-0003 section 3 fields, in order; and no GDScript KartIntent / KartSnapshot type exists beside the native row.
	assert_array(KartDataCheck.intent_field_names()).is_equal(PackedStringArray(
			["yaw_rate", "target_speed", "grip", "hop", "steer", "throttle"]))
	assert_bool(FileAccess.file_exists("res://src/core/kart/kart_intent.gd")).is_false()
	assert_bool(FileAccess.file_exists("res://src/core/kart/kart_snapshot.gd")).is_false()
	assert_bool(FileAccess.file_exists("res://native/src/kart/kart_intent.h")).is_true()


func test_snapshot_layout_constants_are_the_story_068_row_plus_the_amended_fields() -> void:
	# Assert: the story 068 row (pose, velocity, speed, flags, tick) is unchanged; the 2026-11-24 amendment appended surface and
	# events, and TD-024 (2026-12-04) appended the eight record fields after them (pinned in tests/unit/race/race_layout_test.gd).
	assert_int(RaceLayout.SNAP_STRIDE).is_equal(30)
	assert_int(RaceLayout.SNAP_GROUNDED).is_equal(22)
	assert_int(RaceLayout.SNAP_TICK).is_equal(19)
	assert_int(RaceLayout.SNAP_SURFACE).is_equal(20)
	assert_int(RaceLayout.SNAP_EVENTS).is_equal(21)
	assert_int(RaceLayout.SNAP_POS).is_equal(0)
	assert_int(RaceLayout.SNAP_BASIS).is_equal(3)
	assert_int(RaceLayout.SNAP_SPEED).is_equal(15)
	assert_int(RaceLayout.SNAP_FLAGS).is_equal(16)


func test_kart_intent_header_documents_every_field_and_holds_no_engine_type() -> void:
	# Arrange
	var lines: PackedStringArray = FileAccess.get_file_as_string("res://native/src/kart/kart_intent.h").split("\n")
	var code: String = ""
	for line in lines:
		if not line.strip_edges().begins_with("//"):
			code += line + "\n"
	# Assert: no Dictionary, Variant, String or Array outside comments (a plain-data struct).
	for forbidden in ["Dictionary", "Variant", "String", "Array", "std::vector", "memnew"]:
		assert_bool(code.contains(forbidden)).override_failure_message("kart_intent.h code names %s" % forbidden).is_false()
	# Every field declaration has a /// line directly above it.
	for field in KartDataCheck.intent_field_names():
		var declaration: RegEx = RegEx.new()
		declaration.compile("^\\t(double|bool) %s = " % field)
		var hits: int = 0
		for i in lines.size():
			if declaration.search(lines[i]) != null:
				hits += 1
				assert_bool(lines[i - 1].strip_edges().begins_with("/// ")).override_failure_message("field %s has no /// comment above it" % field).is_true()
		assert_int(hits).override_failure_message("field %s: expected one declaration" % field).is_equal(1)


func test_null_hit_profile_packs_to_nan_and_native_names_the_key() -> void:
	# Arrange
	var stats: VehicleStats = _cart().duplicate(true)
	var profiles: Array[HitSlowdownProfile] = []
	for profile: HitSlowdownProfile in stats.hit_slowdown_profiles:
		profiles.append(profile.duplicate())
	profiles[1] = null
	stats.hit_slowdown_profiles = profiles
	# Act
	var packed: Dictionary = stats.pack_native()
	# Assert
	var rows: PackedFloat32Array = packed["hit_slowdown_profiles"]
	assert_int(rows.size()).is_equal(VehicleStats.HIT_PROFILE_STRIDE * 3)
	assert_bool(is_nan(rows[3])).is_true()
	assert_str(KartDataCheck.validate_vehicle(packed)).contains("hit_slowdown_profiles")


func test_native_refuses_a_string_name_key() -> void:
	# Arrange: only String keys are accepted; a StringName key is a foreign key.
	var packed: Dictionary = _cart().pack_native()
	var value: Variant = packed["max_speed"]
	packed.erase("max_speed")
	packed[&"max_speed"] = value
	# Act / Assert
	assert_str(KartDataCheck.validate_vehicle(packed)).is_not_empty()


func test_vehicle_pack_native_pins_keys_order_and_types() -> void:
	# Arrange
	var stats: VehicleStats = _cart()
	# Act
	var packed: Dictionary = stats.pack_native()
	# Assert: schema_version, then every float key in list order, then the arrays.
	var expected: Array = ["schema_version"]
	expected.append_array(VehicleStats.NATIVE_FLOAT_KEYS)
	expected.append_array(ARRAY_KEYS)
	assert_array(packed.keys()).is_equal(expected)
	assert_int(typeof(packed["schema_version"])).is_equal(TYPE_INT)
	assert_int(packed["schema_version"]).is_equal(VehicleStats.NATIVE_SCHEMA_VERSION)
	for key: String in VehicleStats.NATIVE_FLOAT_KEYS:
		assert_int(typeof(packed[key])).override_failure_message(key).is_equal(TYPE_FLOAT)
		assert_float(packed[key]).override_failure_message(key).is_equal(stats.get(key))
	assert_int(typeof(packed["drift_tier_times"])).is_equal(TYPE_PACKED_FLOAT32_ARRAY)
	assert_int(typeof(packed["drift_boost_times"])).is_equal(TYPE_PACKED_FLOAT32_ARRAY)
	assert_int(typeof(packed["start_boost_times"])).is_equal(TYPE_PACKED_FLOAT32_ARRAY)
	assert_int(typeof(packed["hit_slowdown_profiles"])).is_equal(TYPE_PACKED_FLOAT32_ARRAY)
	assert_int(typeof(packed["ground_probe_points"])).is_equal(TYPE_PACKED_VECTOR3_ARRAY)
	# Units: seconds and meters pass through unchanged; a profile row is duration, min_speed_frac, decel_frac.
	var rows: PackedFloat32Array = packed["hit_slowdown_profiles"]
	assert_int(rows.size()).is_equal(VehicleStats.HIT_PROFILE_STRIDE * stats.hit_slowdown_profiles.size())
	assert_float(rows[VehicleStats.HIT_PROFILE_STRIDE * 2 + 2]).is_equal_approx(stats.hit_slowdown_profiles[2].decel_frac, 0.000001)
	assert_array(packed["drift_boost_times"]).is_equal(stats.drift_boost_times)
	assert_array(packed["ground_probe_points"]).is_equal(stats.ground_probe_points)


func test_native_float_key_list_covers_every_float_property_and_matches_native() -> void:
	# Arrange: every stored float property of VehicleStats.
	var floats: Array[String] = []
	for prop: Dictionary in VehicleStats.new().get_property_list():
		if int(prop["usage"]) & PROPERTY_USAGE_STORAGE and int(prop["type"]) == TYPE_FLOAT and not NOT_PACKED.has(prop["name"]):
			floats.append(prop["name"])
	# Assert: same set as the GDScript list (so a new float field cannot be forgotten) and the same list, in order, as native.
	var listed: Array[String] = VehicleStats.NATIVE_FLOAT_KEYS.duplicate()
	floats.sort()
	listed.sort()
	assert_array(listed).is_equal(floats)
	assert_array(Array(KartDataCheck.vehicle_float_keys())).is_equal(VehicleStats.NATIVE_FLOAT_KEYS)


func test_schema_constants_match_native() -> void:
	assert_int(VehicleStats.NATIVE_SCHEMA_VERSION).is_equal(KartDataCheck.VEHICLE_SCHEMA_VERSION)
	assert_int(KartPhysicsConfig.NATIVE_SCHEMA_VERSION).is_equal(KartDataCheck.CONFIG_SCHEMA_VERSION)
	assert_int(VehicleStats.MIN_PROBE_POINTS).is_equal(KartDataCheck.MIN_PROBE_POINTS)
	assert_int(VehicleStats.MAX_PROBE_POINTS).is_equal(KartDataCheck.MAX_PROBE_POINTS)
	assert_int(VehicleStats.HIT_PROFILE_STRIDE).is_equal(KartDataCheck.HIT_PROFILE_STRIDE)
	assert_int(KartPhysicsConfig.MAX_SLIDE_SWEEPS).is_equal(KartDataCheck.MAX_SLIDE_SWEEPS)


func test_native_validation_names_every_missing_wrong_typed_and_unknown_key() -> void:
	# Arrange
	var good: Dictionary = _cart().pack_native()
	assert_str(KartDataCheck.validate_vehicle(good)).is_empty()
	for key: String in good.keys():
		# Act / Assert: missing
		var missing: Dictionary = good.duplicate()
		missing.erase(key)
		assert_str(KartDataCheck.validate_vehicle(missing)).override_failure_message("missing %s" % key).contains(key)
		# wrong type (a String is wrong for every key)
		var wrong: Dictionary = good.duplicate()
		wrong[key] = "x"
		assert_str(KartDataCheck.validate_vehicle(wrong)).override_failure_message("wrong type %s" % key).contains(key)
	var extra: Dictionary = good.duplicate()
	extra["bogus"] = 1.0
	assert_str(KartDataCheck.validate_vehicle(extra)).contains("bogus")
	var old: Dictionary = good.duplicate()
	old["schema_version"] = 99
	assert_str(KartDataCheck.validate_vehicle(old)).contains("schema_version")
	# An int where a float belongs is refused too (no silent widening).
	var as_int: Dictionary = good.duplicate()
	as_int["max_speed"] = 26
	assert_str(KartDataCheck.validate_vehicle(as_int)).contains("max_speed")


func test_config_pack_native_pins_keys_order_and_types() -> void:
	# Arrange
	var config: KartPhysicsConfig = load("res://assets/data/core/kart_physics.tres")
	# Act
	var packed: Dictionary = config.pack_native()
	# Assert
	assert_array(packed.keys()).is_equal(CONFIG_KEYS)
	assert_int(typeof(packed["slide_max_sweeps"])).is_equal(TYPE_INT)
	for key in ["wall_skin", "max_depenetration_per_tick", "broadphase_margin", "bot_push_mult", "ground_ray_retry_offset_m"]:
		assert_int(typeof(packed[key])).override_failure_message(key).is_equal(TYPE_FLOAT)
	assert_float(packed["bot_push_mult"]).is_equal(0.35)
	assert_float(packed["ground_ray_retry_offset_m"]).is_equal(0.001)
	assert_str(KartDataCheck.validate_config(packed)).is_empty()
	for key: String in packed.keys():
		var missing: Dictionary = packed.duplicate()
		missing.erase(key)
		assert_str(KartDataCheck.validate_config(missing)).override_failure_message("missing %s" % key).contains(key)
		var wrong: Dictionary = packed.duplicate()
		wrong[key] = "x"
		assert_str(KartDataCheck.validate_config(wrong)).override_failure_message("wrong type %s" % key).contains(key)
	var extra: Dictionary = packed.duplicate()
	extra["bogus"] = 1
	assert_str(KartDataCheck.validate_config(extra)).contains("bogus")


func test_retry_offset_zero_negative_nan_and_infinite_are_refused_by_gdscript_and_native() -> void:
	# Arrange: the defaults pass both checks, and so does the upper bound itself (owner, story 070 close, 2026-12-14:
	# finite, > 0 and <= 0.01 m). 0.01 is the boundary under test, written out so a changed constant fails here.
	var good := KartPhysicsConfig.new()
	assert_str(good.layout_error()).is_empty()
	assert_str(KartDataCheck.validate_config(good.pack_native())).is_empty()
	assert_float(KartPhysicsConfig.MAX_GROUND_RAY_RETRY_OFFSET_M).is_equal(0.01)
	var at_bound := KartPhysicsConfig.new()
	at_bound.ground_ray_retry_offset_m = 0.01
	assert_str(at_bound.layout_error()).override_failure_message("GDScript layout_error refuses the bound 0.01").is_empty()
	assert_str(KartDataCheck.validate_config(at_bound.pack_native())).override_failure_message("native validate_config refuses the bound 0.01").is_empty()
	for bad: float in [0.0, -0.001, NAN, INF, -INF, 0.0100001, 0.011]:
		var config := KartPhysicsConfig.new()
		# Act
		config.ground_ray_retry_offset_m = bad
		# Assert: KartPhysicsConfig.layout_error and the native parse_config (KartDataCheck.validate_config) both name the key.
		assert_str(config.layout_error()).override_failure_message("GDScript layout_error accepts %s" % bad).contains("ground_ray_retry_offset_m")
		assert_str(KartDataCheck.validate_config(config.pack_native())).override_failure_message("native validate_config accepts %s" % bad).contains("ground_ray_retry_offset_m")
		# Both messages state the full rule.
		assert_str(config.layout_error()).contains("(must be finite, > 0 and <= 0.01)")
		assert_str(KartDataCheck.validate_config(config.pack_native())).contains("(must be finite, > 0 and <= 0.01)")
