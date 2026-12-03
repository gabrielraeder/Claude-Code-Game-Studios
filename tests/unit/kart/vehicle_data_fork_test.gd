extends "res://tests/unit/race/race_suite_base.gd"
## Core-rebuild story 009, criteria "Fork", "Additive fields" and "Loader validation" (ADR-0003 Migration Plan step 1,
## ADR-0001 section 9, Driving and Drift AC-23). The core vehicle files must equal the frozen ones field by field for
## every existing field, the new fields are additive with defaults and doc comments, bot_push_mult is forked into
## kart_physics.tres, and the loader rejects bad drift data on both sides (GDScript layout_error and native KartDataCheck).

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")

const FROZEN_CART: String = "res://assets/data/vehicles/armored_cart.tres"
const FROZEN_BIKE: String = "res://assets/data/vehicles/war_bike.tres"
const FROZEN_NET: String = "res://assets/data/net/net_config.tres"

## The fields story 009 adds to VehicleStats (ADR-0003 section 10). Every other stored property must fork unchanged.
const NEW_FIELDS: Array[String] = ["ground_probe_points", "probe_lift", "ride_snap_margin", "sweep_center_height",
		"up_smoothing", "air_up_smoothing", "hop_speed"]


func before() -> void:
	assert_str(_GUARD.problem()).is_empty()


## First difference between two values, "" when equal. Resources compare by stored properties (recursively), arrays by element.
func _diff(a: Variant, b: Variant, path: String) -> String:
	if a is Resource and b is Resource:
		var ra: Resource = a
		var rb: Resource = b
		if ra.get_script() != rb.get_script():
			return "%s: different scripts" % path
		for prop: Dictionary in ra.get_property_list():
			if not (int(prop["usage"]) & PROPERTY_USAGE_STORAGE):
				continue
			var name: String = prop["name"]
			if name == "resource_path" or name == "resource_name" or name == "resource_local_to_scene" or name == "script":
				continue
			if path == "" and NEW_FIELDS.has(name):
				continue
			var d: String = _diff(ra.get(name), rb.get(name), path + "." + name)
			if not d.is_empty():
				return d
		return ""
	if a is Array and b is Array:
		var aa: Array = a
		var ab: Array = b
		if aa.size() != ab.size():
			return "%s: size %d vs %d" % [path, aa.size(), ab.size()]
		for i in aa.size():
			var d2: String = _diff(aa[i], ab[i], "%s[%d]" % [path, i])
			if not d2.is_empty():
				return d2
		return ""
	if typeof(a) != typeof(b):
		return "%s: type %d vs %d" % [path, typeof(a), typeof(b)]
	if a != b:
		return "%s: %s vs %s" % [path, a, b]
	return ""


func test_cart_fork_equals_frozen_field_by_field() -> void:
	# Arrange / Act
	var diff: String = _diff(load("res://assets/data/core/vehicles/armored_cart.tres"), load(FROZEN_CART), "")
	# Assert
	assert_str(diff).override_failure_message("cart fork differs: %s" % diff).is_empty()


func test_bike_fork_equals_frozen_field_by_field() -> void:
	var diff: String = _diff(load("res://assets/data/core/vehicles/war_bike.tres"), load(FROZEN_BIKE), "")
	assert_str(diff).override_failure_message("bike fork differs: %s" % diff).is_empty()


func test_equality_check_is_not_vacuous() -> void:
	# Arrange: a fork with one changed existing field and one changed nested field must be reported.
	var fork: VehicleStats = (load("res://assets/data/core/vehicles/armored_cart.tres") as VehicleStats).duplicate(true)
	var frozen: VehicleStats = load(FROZEN_CART)
	# Act / Assert
	fork.bump_cooldown += 0.1
	assert_str(_diff(fork, frozen, "")).contains("bump_cooldown")
	fork.bump_cooldown = frozen.bump_cooldown
	# Nested resources are replaced by copies before they are changed, so the cached files are never edited.
	fork.visual = fork.visual.duplicate()
	fork.visual.camera_distance += 1.0
	assert_str(_diff(fork, frozen, "")).contains("camera_distance")
	fork.visual.camera_distance = frozen.visual.camera_distance
	var profiles: Array[HitSlowdownProfile] = _copied_profiles(fork)
	profiles[2].decel_frac += 0.1
	fork.hit_slowdown_profiles = profiles
	assert_str(_diff(fork, frozen, "")).contains("decel_frac")


func _copied_profiles(stats: VehicleStats) -> Array[HitSlowdownProfile]:
	var copies: Array[HitSlowdownProfile] = []
	for profile: HitSlowdownProfile in stats.hit_slowdown_profiles:
		copies.append(profile.duplicate())
	return copies


func test_fork_files_name_no_frozen_vehicle_file() -> void:
	# Assert: the forks hold no reference into the frozen folder (ADR-0001 section 9: the new core never reads it).
	for path in ["res://assets/data/core/vehicles/armored_cart.tres", "res://assets/data/core/vehicles/war_bike.tres", KartDataLoader.CONFIG_PATH]:
		assert_bool(FileAccess.get_file_as_string(path).contains("res://assets/data/vehicles/")).override_failure_message("%s names a frozen vehicle file" % path).is_false()


func test_fork_files_are_separate_files_and_frozen_files_hold_no_new_field() -> void:
	# Arrange / Act
	var frozen_text: String = FileAccess.get_file_as_string(FROZEN_CART) + FileAccess.get_file_as_string(FROZEN_BIKE)
	# Assert: the frozen .tres never name the new fields (they load with the defaults), the forks do.
	for name in NEW_FIELDS:
		assert_bool(frozen_text.contains("\n%s = " % name)).override_failure_message("frozen file names %s" % name).is_false()
		for path in ["res://assets/data/core/vehicles/armored_cart.tres", "res://assets/data/core/vehicles/war_bike.tres"]:
			assert_bool(FileAccess.get_file_as_string(path).contains("\n%s = " % name)).override_failure_message("%s lacks %s" % [path, name]).is_true()


func test_new_fields_hold_the_gdd_values_per_vehicle() -> void:
	# Arrange
	var cart: VehicleStats = load("res://assets/data/core/vehicles/armored_cart.tres")
	var bike: VehicleStats = load("res://assets/data/core/vehicles/war_bike.tres")
	# Assert: Kart Physics GDD 3.2: cart 4 wheel points, bike 2; sweep_center_height = radius; the rest are the shared values.
	assert_int(cart.ground_probe_points.size()).is_equal(4)
	assert_int(bike.ground_probe_points.size()).is_equal(2)
	assert_float(cart.sweep_center_height).is_equal(cart.radius)
	assert_float(bike.sweep_center_height).is_equal(bike.radius)
	for v: VehicleStats in [cart, bike]:
		assert_float(v.probe_lift).is_equal(0.5)
		assert_float(v.ride_snap_margin).is_equal(0.3)
		assert_float(v.up_smoothing).is_equal(14.0)
		assert_float(v.air_up_smoothing).is_equal(5.0)
		assert_float(v.hop_speed).is_equal(0.0)
	# The probe points are each vehicle's own wheel points. The source is the FROZEN file's visual stats, not the
	# fork's, so editing the fork cannot move the expectation. No other independent source exists: the GDD gives only
	# the counts (4 and 2), and a bike with wheel_offset_x 0 has one wheel per axle.
	var frozen_cart: VehicleStats = load(FROZEN_CART)
	var frozen_bike: VehicleStats = load(FROZEN_BIKE)
	assert_array(_wheel_points(frozen_cart)).is_equal(Array(cart.ground_probe_points))
	assert_array(_wheel_points(frozen_bike)).is_equal(Array(bike.ground_probe_points))
	assert_float(frozen_bike.visual.wheel_offset_x).is_equal(0.0)


## The ground probe points a vehicle's own visual stats imply: one point per wheel at (+-wheel_offset_x, 0, front/rear z);
## a single point per axle on the centre line when wheel_offset_x is 0.
func _wheel_points(stats: VehicleStats) -> Array:
	var x: float = stats.visual.wheel_offset_x
	var front: float = stats.visual.wheel_front_z
	var rear: float = stats.visual.wheel_rear_z
	if x == 0.0:
		return [Vector3(0.0, 0.0, front), Vector3(0.0, 0.0, rear)]
	return [Vector3(-x, 0.0, front), Vector3(x, 0.0, front), Vector3(-x, 0.0, rear), Vector3(x, 0.0, rear)]


func test_new_fields_have_defaults_and_doc_comments() -> void:
	# Arrange
	var fresh: VehicleStats = VehicleStats.new()
	var source: PackedStringArray = FileAccess.get_file_as_string("res://src/data/vehicle_stats.gd").split("\n")
	# Assert: a fresh resource is usable (defaults), and each new field has a ## line right above it.
	assert_float(fresh.probe_lift).is_equal(0.5)
	assert_float(fresh.hop_speed).is_equal(0.0)
	assert_int(fresh.ground_probe_points.size()).is_equal(4)
	var declaration: RegEx = RegEx.new()
	for name in NEW_FIELDS:
		# Exactly one declaration line: "@export var name: " or "@export_range(...) var name: ".
		declaration.compile("^@export(_range\\(.*\\))? var %s: " % name)
		var found: Array[int] = []
		for i in source.size():
			if declaration.search(source[i]) != null:
				found.append(i)
		assert_int(found.size()).override_failure_message("%s: expected one declaration, found %d" % [name, found.size()]).is_equal(1)
		# The line above is a ## comment with text (not a bare ##, not a group line, not blank).
		var above: String = source[found[0] - 1].strip_edges()
		assert_bool(above.begins_with("## ") and above.length() > 10).override_failure_message("%s has no ## comment above it" % name).is_true()


func test_bot_push_mult_is_forked_into_kart_physics() -> void:
	# Arrange
	var config: KartPhysicsConfig = load("res://assets/data/core/kart_physics.tres")
	var frozen_net: Resource = load(FROZEN_NET)
	# Assert
	assert_object(config).is_not_null()
	assert_float(config.bot_push_mult).is_equal(frozen_net.get("bot_push_mult"))
	assert_float(config.bot_push_mult).is_equal(0.35)
	assert_int(config.slide_max_sweeps).is_equal(3)
	assert_float(config.wall_skin).is_equal(0.02)
	assert_float(config.max_depenetration_per_tick).is_equal(0.25)
	assert_float(config.broadphase_margin).is_equal(2.0)
	assert_str(config.layout_error()).is_empty()


func test_loader_reads_only_core_files_and_accepts_them() -> void:
	# Assert: no path of the loader names the frozen folder; the three real files load.
	for path in [KartDataLoader.CART_PATH, KartDataLoader.BIKE_PATH, KartDataLoader.CONFIG_PATH]:
		assert_bool(path.begins_with("res://assets/data/core/")).is_true()
	assert_object(KartDataLoader.load_vehicle(KartDataLoader.CART_PATH)).is_not_null()
	assert_object(KartDataLoader.load_vehicle(KartDataLoader.BIKE_PATH)).is_not_null()
	assert_object(KartDataLoader.load_config()).is_not_null()
	assert_str(KartDataLoader.vehicle_problem(null)).is_not_empty()
	assert_str(KartDataLoader.config_problem(null)).is_not_empty()


func _cart() -> VehicleStats:
	return (load("res://assets/data/core/vehicles/armored_cart.tres") as VehicleStats).duplicate(true)


## Rejection cases: [label, mutation of a cart copy, text the message must contain].
func _bad_vehicles() -> Array[Array]:
	var cases: Array[Array] = []
	var s: VehicleStats = _cart()
	s.drift_tier_times = PackedFloat32Array([0.9, 0.5, 3.0])
	cases.append(["descending tiers", s, "drift_tier_times"])
	s = _cart()
	s.drift_tier_times = PackedFloat32Array([0.9, 0.9, 3.0])
	cases.append(["equal tiers", s, "drift_tier_times"])
	s = _cart()
	s.drift_tier_times = PackedFloat32Array([0.0, 1.9, 3.0])
	cases.append(["first tier not above 0", s, "drift_tier_times"])
	s = _cart()
	s.drift_tier_times = PackedFloat32Array()
	cases.append(["no tiers", s, "drift_tier_times"])
	s = _cart()
	s.drift_boost_times = PackedFloat32Array([0.0, 0.7, 1.1])
	cases.append(["boost times one short", s, "drift_boost_times"])
	s = _cart()
	s.drift_boost_times = PackedFloat32Array([0.0, 0.7, 1.1, 1.6, 2.0])
	cases.append(["boost times one long", s, "drift_boost_times"])
	s = _cart()
	s.drift_tier_times = PackedFloat32Array([0.9, 1.9])
	cases.append(["tiers shortened, boost times not", s, "drift_boost_times"])
	s = _cart()
	s.drift_tier_times[0] = 2.5
	cases.append(["tier 0 raised above tier 1 (element write)", s, "drift_tier_times"])
	s = _cart()
	s.drift_boost_times[2] = NAN
	cases.append(["NaN drift boost entry", s, "drift_boost_times"])
	s = _cart()
	s.start_boost_times[1] = NAN
	cases.append(["NaN start boost entry", s, "start_boost_times"])
	s = _cart()
	s.start_boost_times = PackedFloat32Array([0.0, 1.4, 1.7])
	cases.append(["start boost times one short", s, "start_boost_times"])
	s = _cart()
	var p: Array[HitSlowdownProfile] = _copied_profiles(s)
	p[1].decel_frac = NAN
	s.hit_slowdown_profiles = p
	cases.append(["NaN hit decel_frac", s, "hit_slowdown_profiles"])
	s = _cart()
	p = _copied_profiles(s)
	p[0].duration = -0.1
	s.hit_slowdown_profiles = p
	cases.append(["negative hit duration", s, "hit_slowdown_profiles"])
	s = _cart()
	p = _copied_profiles(s)
	p[2].min_speed_frac = 1.5
	s.hit_slowdown_profiles = p
	cases.append(["hit min_speed_frac above 1", s, "hit_slowdown_profiles"])
	s = _cart()
	p = _copied_profiles(s)
	p[2].decel_frac = -1.0
	s.hit_slowdown_profiles = p
	cases.append(["negative hit decel_frac", s, "hit_slowdown_profiles"])
	s = _cart()
	p = _copied_profiles(s)
	p.pop_back()
	s.hit_slowdown_profiles = p
	cases.append(["two hit profiles", s, "hit_slowdown_profiles"])
	s = _cart()
	p = _copied_profiles(s)
	p.append(p[0].duplicate())
	s.hit_slowdown_profiles = p
	cases.append(["four hit profiles", s, "hit_slowdown_profiles"])
	s = _cart()
	p = _copied_profiles(s)
	p[1] = null
	s.hit_slowdown_profiles = p
	cases.append(["null hit profile (pack_native must not crash)", s, "hit_slowdown_profiles"])
	s = _cart()
	s.max_speed = NAN
	cases.append(["non-finite float", s, "max_speed"])
	s = _cart()
	s.ground_probe_points = PackedVector3Array([Vector3.ZERO])
	cases.append(["one probe point", s, "ground_probe_points"])
	s = _cart()
	s.ground_probe_points = PackedVector3Array([Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO])
	cases.append(["five probe points", s, "ground_probe_points"])
	# Story 009 load-check fixes (owner-approved 2026-12-03).
	s = _cart()
	s.drift_tier_times = PackedFloat32Array([0.9, 1.9, 3.0, 4.0])
	s.drift_boost_times = PackedFloat32Array([0.0, 0.7, 1.1, 1.6, 2.0])
	cases.append(["four drift tiers, boost times consistent", s, "drift_tier_times"])
	s = _cart()
	s.drift_tier_times = PackedFloat32Array([0.9, 1.9])
	s.drift_boost_times = PackedFloat32Array([0.0, 0.7, 1.1])
	cases.append(["two drift tiers, boost times consistent", s, "drift_tier_times"])
	s = _cart()
	s.drift_boost_times = PackedFloat32Array([0.1, 0.7, 1.1, 1.6])
	cases.append(["boost index 0 not 0.0 (E-23)", s, "drift_boost_times"])
	s = _cart()
	s.drift_boost_times = PackedFloat32Array([0.0, 0.7, 0.5, 1.6])
	cases.append(["decreasing boost times (E-23)", s, "drift_boost_times"])
	s = _cart()
	s.drift_boost_times = PackedFloat32Array([0.0, -0.1, 1.1, 1.6])
	cases.append(["negative boost time", s, "drift_boost_times"])
	s = _cart()
	s.radius = 0.0
	cases.append(["radius 0", s, "radius"])
	s = _cart()
	s.sweep_center_height = 0.0
	cases.append(["sweep_center_height 0", s, "sweep_center_height"])
	s = _cart()
	s.probe_lift = -0.1
	cases.append(["negative probe_lift", s, "probe_lift"])
	s = _cart()
	s.ride_snap_margin = -0.1
	cases.append(["negative ride_snap_margin", s, "ride_snap_margin"])
	s = _cart()
	s.up_smoothing = 0.0
	cases.append(["up_smoothing 0", s, "up_smoothing"])
	s = _cart()
	s.air_up_smoothing = 0.0
	cases.append(["air_up_smoothing 0", s, "air_up_smoothing"])
	s = _cart()
	s.ride_max_gap = s.air_takeoff_gap
	cases.append(["ride_max_gap equal to air_takeoff_gap", s, "ride_max_gap"])
	s = _cart()
	s.ride_max_gap = 0.0
	cases.append(["ride_max_gap 0 (GDD section 7 range is (0, air_takeoff_gap))", s, "ride_max_gap"])
	# Story 014 revision (owner 2026-12-03): the wall angle orderings of Kart Physics GDD section 7.
	s = _cart()
	s.wall_impact_min_angle = s.wall_impact_max_angle
	cases.append(["impact min angle equal to max", s, "wall_impact_min_angle"])
	s = _cart()
	s.wall_impact_min_angle = -10.0
	s.wall_impact_max_angle = 0.0
	cases.append(["impact max angle 0 with min below it (turnback divides by max)", s, "wall_impact_max_angle"])
	s = _cart()
	s.wall_impact_max_angle = 91.0
	cases.append(["impact max angle above 90", s, "wall_impact_max_angle"])
	s = _cart()
	s.wall_scrape_max_angle = s.wall_impact_threshold_angle
	cases.append(["scrape max angle equal to the threshold (fade divides by the difference)", s, "wall_scrape_max_angle"])
	s = _cart()
	s.wall_scrape_max_angle = 91.0
	cases.append(["scrape max angle above 90", s, "wall_scrape_max_angle"])
	s = _cart()
	s.wall_scrape_min_angle = -1.0
	cases.append(["negative scrape min angle", s, "wall_scrape_min_angle"])
	s = _cart()
	s.wall_scrape_min_angle = s.wall_impact_threshold_angle + 1.0
	cases.append(["scrape min angle above the threshold", s, "wall_scrape_min_angle"])
	# Story 016 (Driving and Drift E-4): drift_yaw_range must stay below drift_yaw_base, so a drift never turns the other way.
	s = _cart()
	s.drift_yaw_range = s.drift_yaw_base
	cases.append(["drift yaw range equal to the base (a straight drift)", s, "drift_yaw_range"])
	s = _cart()
	s.drift_yaw_range = s.drift_yaw_base + 0.5
	cases.append(["drift yaw range above the base (a reversed drift)", s, "drift_yaw_range"])
	return cases


func test_both_sides_reject_the_same_bad_vehicles() -> void:
	for c in _bad_vehicles():
		var label: String = c[0]
		var stats: VehicleStats = c[1]
		var key: String = c[2]
		var gd: String = stats.layout_error()
		var native: String = KartDataCheck.validate_vehicle(stats.pack_native())
		assert_str(gd).override_failure_message("GDScript accepted: %s" % label).contains(key)
		assert_str(native).override_failure_message("native accepted: %s" % label).contains(key)
		assert_str(KartDataLoader.vehicle_problem(stats)).override_failure_message("loader accepted: %s" % label).is_not_empty()


func test_native_alone_rejects_what_the_packed_data_breaks() -> void:
	# Arrange: the native side must not trust the GDScript check, so it gets packed data that skips layout_error().
	var packed: Dictionary = _cart().pack_native()
	# Act / Assert
	packed["drift_tier_times"] = PackedFloat32Array([0.9, 0.5, 3.0])
	assert_str(KartDataCheck.validate_vehicle(packed)).contains("drift_tier_times")
	packed = _cart().pack_native()
	packed["drift_boost_times"] = PackedFloat32Array([0.0, 0.7])
	assert_str(KartDataCheck.validate_vehicle(packed)).contains("drift_boost_times")


func test_element_write_on_a_copy_does_not_touch_the_cached_file() -> void:
	# Arrange / Act: the bad-case builders write array elements on copies.
	var copy: VehicleStats = _cart()
	copy.drift_tier_times[0] = 2.5
	# Assert: a fresh load of the shipped file is still valid.
	assert_str((load(KartDataLoader.CART_PATH) as VehicleStats).layout_error()).is_empty()
	assert_float((load(KartDataLoader.CART_PATH) as VehicleStats).drift_tier_times[0]).is_equal_approx(0.9, 0.000001)


func test_hit_profile_and_start_boost_counts_are_pinned() -> void:
	assert_int(VehicleStats.HIT_PROFILE_COUNT).is_equal(3)
	assert_int(KartDataCheck.HIT_PROFILE_COUNT).is_equal(3)
	assert_int(VehicleStats.START_BOOST_COUNT).is_equal(4)
	assert_int(KartDataCheck.START_BOOST_COUNT).is_equal(4)
	assert_int(VehicleStats.DRIFT_TIER_COUNT).is_equal(3)
	assert_int(KartDataCheck.DRIFT_TIER_COUNT).is_equal(3)
	assert_int(VehicleStats.DRIFT_TIER_COUNT + 1).is_equal(VehicleStats.START_BOOST_COUNT)


func test_pairing_rejects_a_wall_skin_not_below_the_radius_and_accepts_the_shipped_pair() -> void:
	# Arrange
	var config: KartPhysicsConfig = load(KartDataLoader.CONFIG_PATH)
	var stats: VehicleStats = _cart()
	# Act / Assert: shipped data pairs.
	assert_str(KartDataLoader.pair_problem(stats, config)).is_empty()
	assert_object(KartDataLoader.load_vehicle(KartDataLoader.CART_PATH, config)).is_not_null()
	assert_object(KartDataLoader.load_vehicle(KartDataLoader.BIKE_PATH, config)).is_not_null()
	# Skin equal to the radius and above it are refused; each side alone is still valid.
	var wide: KartPhysicsConfig = config.duplicate()
	wide.wall_skin = stats.radius
	assert_str(wide.layout_error()).is_empty()
	assert_str(KartDataLoader.pair_problem(stats, wide)).contains("wall_skin")
	wide.wall_skin = stats.radius + 0.5
	assert_str(KartDataLoader.pair_problem(stats, wide)).contains("wall_skin")
	assert_str(KartDataLoader.pair_problem(null, config)).is_not_empty()
	assert_str(KartDataLoader.pair_problem(stats, null)).is_not_empty()
	# The loader path refuses the pair too (a saved good vehicle, a wide-skin config).
	var path: String = "user://story009_pair_vehicle.tres"
	assert_int(ResourceSaver.save(stats, path)).is_equal(OK)
	var result: Array = [null]
	refuses(func() -> void: result[0] = KartDataLoader.load_vehicle(path, wide), "wall_skin")
	assert_object(result[0]).is_null()
	DirAccess.remove_absolute(path)


func test_bot_push_mult_edges_are_checked_on_both_sides() -> void:
	# Arrange / Act / Assert: -0.1 is refused, the ends 0.0 and 1.0 are accepted, on the GDScript and native sides.
	for c in [[-0.1, false], [0.0, true], [1.0, true]]:
		var config: KartPhysicsConfig = (load(KartDataLoader.CONFIG_PATH) as KartPhysicsConfig).duplicate()
		config.bot_push_mult = c[0]
		var gd: String = config.layout_error()
		var native: String = KartDataCheck.validate_config(config.pack_native())
		assert_bool(gd.is_empty()).override_failure_message("GDScript %s: %s" % [c, gd]).is_equal(c[1])
		assert_bool(native.is_empty()).override_failure_message("native %s: %s" % [c, native]).is_equal(c[1])
		assert_bool(KartDataLoader.config_problem(config).is_empty()).is_equal(c[1])


func test_bot_push_mult_doc_comment_states_the_range_and_the_fork() -> void:
	# Arrange: the ## lines right above the declaration.
	var source: PackedStringArray = FileAccess.get_file_as_string("res://src/core/kart/kart_physics_config.gd").split("\n")
	var at: int = -1
	for i in source.size():
		if source[i].begins_with("@export var bot_push_mult: "):
			at = i
	assert_int(at).is_greater(1)
	var doc: String = source[at - 2].strip_edges() + " " + source[at - 1].strip_edges()
	# Assert
	assert_bool(source[at - 2].begins_with("## ") and source[at - 1].begins_with("## ")).is_true()
	assert_str(doc).contains("bots push humans less")
	assert_str(doc).contains("In [0, 1]")
	assert_str(doc).contains("Forked from the frozen NetConfig")


func test_loader_returns_null_and_reports_for_a_missing_wrong_typed_or_rejected_file() -> void:
	# Arrange: a rejected file on disk (bad tier times), written to user:// and removed after.
	var bad: VehicleStats = _cart()
	bad.drift_tier_times = PackedFloat32Array([0.9, 0.5, 3.0])
	var path: String = "user://story009_bad_vehicle.tres"
	assert_int(ResourceSaver.save(bad, path)).is_equal(OK)
	# Act / Assert: each refusal returns null and pushes one error that names the problem.
	var result: Array = [null]
	refuses(func() -> void: result[0] = KartDataLoader.load_vehicle(path), "rejected")
	assert_object(result[0]).is_null()
	refuses(func() -> void: result[0] = KartDataLoader.load_vehicle(KartDataLoader.CONFIG_PATH), "is not a VehicleStats")
	assert_object(result[0]).is_null()
	refuses(func() -> void: result[0] = KartDataLoader.load_config(KartDataLoader.CART_PATH), "is not a KartPhysicsConfig")
	assert_object(result[0]).is_null()
	refuses(func() -> void: result[0] = KartDataLoader.load_vehicle("res://assets/data/core/vehicles/no_such_file.tres"), "is not a VehicleStats")
	assert_object(result[0]).is_null()
	DirAccess.remove_absolute(path)


func test_good_vehicles_pass_both_sides() -> void:
	for path in [KartDataLoader.CART_PATH, KartDataLoader.BIKE_PATH]:
		var stats: VehicleStats = load(path)
		assert_str(stats.layout_error()).is_empty()
		assert_str(KartDataCheck.validate_vehicle(stats.pack_native())).is_empty()


func test_loader_rejects_bad_config_on_both_sides() -> void:
	var cases: Array[Array] = [["slide_max_sweeps", 4], ["slide_max_sweeps", 0], ["wall_skin", 0.0],
			["max_depenetration_per_tick", -1.0], ["broadphase_margin", -0.1], ["bot_push_mult", 1.5], ["bot_push_mult", NAN]]
	for c in cases:
		var config: KartPhysicsConfig = (load(KartDataLoader.CONFIG_PATH) as KartPhysicsConfig).duplicate()
		config.set(c[0], c[1])
		assert_str(config.layout_error()).override_failure_message("GDScript accepted %s" % [c]).contains(c[0])
		assert_str(KartDataCheck.validate_config(config.pack_native())).override_failure_message("native accepted %s" % [c]).contains(c[0])
		assert_str(KartDataLoader.config_problem(config)).is_not_empty()


func test_wall_angle_edges_are_accepted_on_both_sides() -> void:
	# Arrange: the inclusive ends of the Kart Physics GDD section 7 wall angle order (90 is the geometric maximum).
	var edges: Array[Callable] = [
		func(s: VehicleStats) -> void: s.wall_impact_max_angle = VehicleStats.WALL_ANGLE_MAX_DEG,
		func(s: VehicleStats) -> void: s.wall_scrape_max_angle = VehicleStats.WALL_ANGLE_MAX_DEG,
		func(s: VehicleStats) -> void: s.wall_scrape_min_angle = s.wall_impact_threshold_angle,
		func(s: VehicleStats) -> void: s.wall_scrape_min_angle = 0.0,
	]
	for i in edges.size():
		var stats: VehicleStats = _cart()
		edges[i].call(stats)
		# Act
		var gd: String = stats.layout_error()
		var native: String = KartDataCheck.validate_vehicle(stats.pack_native())
		# Assert
		assert_str(gd).override_failure_message("GDScript edge %d: %s" % [i, gd]).is_empty()
		assert_str(native).override_failure_message("native edge %d: %s" % [i, native]).is_empty()
