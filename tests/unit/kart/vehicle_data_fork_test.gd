extends GdUnitTestSuite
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
	fork.visual.camera_distance += 1.0
	assert_str(_diff(fork, frozen, "")).contains("camera_distance")
	fork.visual.camera_distance = frozen.visual.camera_distance
	fork.hit_slowdown_profiles[2].decel_frac += 0.1
	assert_str(_diff(fork, frozen, "")).contains("decel_frac")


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
	# The cart's probe points are the visual wheel points (same numbers as VehicleVisualStats).
	for p in cart.ground_probe_points:
		assert_float(absf(p.x)).is_equal(cart.visual.wheel_offset_x)
		assert_bool(is_equal_approx(p.z, cart.visual.wheel_front_z) or is_equal_approx(p.z, cart.visual.wheel_rear_z)).is_true()


func test_new_fields_have_defaults_and_doc_comments() -> void:
	# Arrange
	var fresh: VehicleStats = VehicleStats.new()
	var source: PackedStringArray = FileAccess.get_file_as_string("res://src/data/vehicle_stats.gd").split("\n")
	# Assert: a fresh resource is usable (defaults), and each new field has a ## line right above it.
	assert_str(fresh.layout_error()).is_empty()
	assert_int(fresh.ground_probe_points.size()).is_equal(4)
	for name in NEW_FIELDS:
		var found: int = -1
		for i in source.size():
			if source[i].begins_with("@export var %s:" % name):
				found = i
		assert_int(found).override_failure_message("no @export var %s" % name).is_greater(0)
		assert_bool(source[found - 1].strip_edges().begins_with("##")).override_failure_message("%s has no ## comment above it" % name).is_true()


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
	s.max_speed = NAN
	cases.append(["non-finite float", s, "max_speed"])
	s = _cart()
	s.ground_probe_points = PackedVector3Array([Vector3.ZERO])
	cases.append(["one probe point", s, "ground_probe_points"])
	s = _cart()
	s.ground_probe_points = PackedVector3Array([Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO])
	cases.append(["five probe points", s, "ground_probe_points"])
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
