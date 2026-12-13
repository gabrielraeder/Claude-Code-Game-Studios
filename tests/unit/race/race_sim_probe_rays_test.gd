extends "res://tests/unit/race/race_suite_base.gd"
## Core-rebuild story 070 (AC2; owner scope change 2026-12-13): the debug-DLL seam `RaceSim.debug_probe_rays(slot)`, a
## read-only record of the ground rays KartBody::cast_rays cast in the slot's last step, and the driven-tick recorder
## `diff_rays` of tools/probe_edge_sweep.gd that reads it. Code-built ground only (kart_fixtures.gd), no file I/O beyond the
## core registries. The seam is bound only in the debug DLL: every case skips itself on a DLL without it.

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")
const Fixtures = preload("res://tests/unit/kart/kart_fixtures.gd")
const DriveFixtures = preload("res://tests/unit/drive/drive_fixtures.gd")
const Sweep = preload("res://tools/probe_edge_sweep.gd")

## Ticks of the driven cases (1.5 s at full throttle).
const TICKS: int = 90
## The slope of the second driven fixture (degrees; up is not +Y there, so the ray direction is not straight down).
const SLOPE_DEG: float = 10.0
## Reference offset, max_step_up and the DIFF threshold of the recorder runs (the core values' order of size).
const OFF: float = 0.001
const STEP: float = 0.5
const DIFF_EPS: float = 0.01
## How far (m) tick 0's cast origins may sit from the placed pose's probe origins (the kart settles by the ride spring
## alone on its first step; a lost probe_lift is 0.5 m off).
const FIRST_TICK_TOL: float = 0.01
const SKIP_REASON: String = "this DLL binds no RaceSim.debug_probe_rays (the release DLL)"

var _sims: Array[RaceSim] = []
var _queries: Array[CollisionQuery] = []


func before() -> void:
	assert_str(_GUARD.problem()).is_empty()


func after_test() -> void:
	for sim: RaceSim in _sims:
		sim.dispose()
	_sims.clear()
	for query: CollisionQuery in _queries:
		query.dispose()
	_queries.clear()


static func _absent() -> bool:
	return not ClassDB.class_has_method(&"RaceSim", &"debug_probe_rays")


func _query(data: TrackCollisionData) -> CollisionQuery:
	var checked: CollisionBootCheck.CheckedQuery = CollisionBootCheck.checked_query(data, SurfaceSet.load_checked(SurfaceSet.CORE_PATH),
			WallAttrSet.load_checked(WallAttrSet.CORE_PATH), Fixtures.PROBE_MAX_DROP)
	assert_str(checked.problem).is_empty()
	_queries.append(checked.query)
	return checked.query


## One local slot driving [param vehicle_path] on [param query], placed at the origin heading -Z.
func _sim(query: CollisionQuery, vehicle_path: String) -> RaceSim:
	var packed: Dictionary = DriveFixtures.packed(vehicle_path)
	var setup: Dictionary = setup_for(PackedInt32Array([0]))
	setup["slot_vehicles"] = [packed["vehicle"]]
	setup["config"] = KartDataLoader.load_config().pack_native()
	setup["surfaces"] = packed["surfaces"]
	setup["walls"] = WallAttrSet.load_checked(WallAttrSet.CORE_PATH).pack_native()
	setup["query"] = query
	var sim: RaceSim = RaceSim.create(setup)
	assert_object(sim).is_not_null()
	_sims.append(sim)
	var b: Basis = Fixtures.pose_basis(Vector3.UP, Vector3.FORWARD)
	sim.place(0, PackedFloat32Array([0, 0, 0, b.x.x, b.x.y, b.x.z, b.y.x, b.y.y, b.y.z, b.z.x, b.z.y, b.z.z]))
	return sim


static func _tick(sim: RaceSim, tick: int, rows: PackedFloat32Array, remote: PackedFloat32Array) -> void:
	sim.begin_tick(tick)
	sim.apply_events(PackedInt32Array(), PackedFloat32Array())
	sim.step_drive(rows)
	sim.step_bodies()
	sim.set_remote(remote, 0)
	sim.step_contact()
	sim.step_progress_items_hazards()
	sim.end_tick()


func test_probe_rays_are_the_placed_pose_probe_origins_on_the_first_tick(do_skip := _absent(), skip_reason := SKIP_REASON) -> void:
	# Arrange: armored_cart (4 probes) at rest on flat ground, no input.
	var sim: RaceSim = _sim(_query(Fixtures.flat_ground()), KartDataLoader.CART_PATH)
	var stats: VehicleStats = KartDataLoader.load_vehicle(KartDataLoader.CART_PATH)
	var spec: Dictionary = Sweep.vehicle_spec("armored_cart", stats)
	var expected: PackedVector3Array = Sweep.probe_origins(Vector3.ZERO, Vector3.FORWARD, Vector3.UP, spec)
	assert_dict(sim.debug_probe_rays(0)).is_empty()
	# Act
	_tick(sim, 0, driver_rows(1), remote_rows(0))
	# Assert: one ray per probe, cast this step, straight down, the kart's ray length, every ray on the plane.
	var rays: Dictionary = sim.debug_probe_rays(0)
	assert_bool(rays["fresh"]).is_true()
	assert_int(rays["tick"]).is_equal(sim.debug_body(0).get_tick())
	assert_vector(rays["dir"]).is_equal(Vector3.DOWN)
	assert_float(rays["max_dist"]).is_equal_approx(stats.probe_lift + stats.air_takeoff_gap + stats.ride_snap_margin, 1e-9)
	var origins: PackedVector3Array = rays["origins"]
	assert_int(origins.size()).is_equal(expected.size())
	for p in origins.size():
		assert_float(origins[p].distance_to(expected[p])).override_failure_message("probe %d origin %s, placed pose gives %s" % [p, origins[p], expected[p]]).is_less_equal(FIRST_TICK_TOL)
		assert_int(rays["hit"][p]).is_equal(1)
		assert_int(rays["valid"][p]).is_equal(1)
		assert_float((rays["points"][p] as Vector3).y).is_equal_approx(0.0, 1e-6)


func test_recast_from_the_recorded_rays_reproduces_every_kart_hit_while_driving(do_skip := _absent(), skip_reason := SKIP_REASON) -> void:
	# Both vehicles, flat and a 10 degree slope, full throttle with steer: the recorder re-casts each recorded ray (RECAST),
	# and a clean drive gives no MISS and no DIFF.
	for sloped: bool in [false, true]:
		var query: CollisionQuery = _query(Fixtures.slope_ground(SLOPE_DEG) if sloped else Fixtures.flat_ground())
		for path: String in [KartDataLoader.CART_PATH, KartDataLoader.BIKE_PATH]:
			var sim: RaceSim = _sim(query, path)
			var rows: PackedFloat32Array = driver_rows(1, 0.3)
			rows[RaceLayout.DRIVER_THROTTLE] = 1.0
			var cursor := QueryCursor.new()
			var hit := GroundHit.new()
			var out: Array = []
			var checked: int = 0
			var tilted: bool = false
			for tick in TICKS:
				_tick(sim, tick, rows, remote_rows(0))
				var rays: Dictionary = sim.debug_probe_rays(0)
				assert_bool(rays["fresh"]).override_failure_message("tick %d not fresh" % tick).is_true()
				tilted = tilted or (rays["dir"] as Vector3) != Vector3.DOWN
				checked += Sweep.diff_rays(query, cursor, hit, tick, 0, rays, OFF, STEP, DIFF_EPS, out)
			var probes: int = (KartDataLoader.load_vehicle(path).ground_probe_points as PackedVector3Array).size()
			assert_int(checked).is_equal(TICKS * probes)
			assert_array(out).override_failure_message("%s: %s" % [path, out]).is_empty()
			if sloped:
				assert_bool(tilted).override_failure_message("%s on the slope: dir stayed straight down" % path).is_true()


func test_a_frozen_step_leaves_the_record_stale(do_skip := _absent(), skip_reason := SKIP_REASON) -> void:
	var sim: RaceSim = _sim(_query(Fixtures.flat_ground()), KartDataLoader.BIKE_PATH)
	_tick(sim, 0, driver_rows(1), remote_rows(0))
	var first: Dictionary = sim.debug_probe_rays(0)
	sim.debug_set_frozen(0, true)
	_tick(sim, 1, driver_rows(1), remote_rows(0))
	var second: Dictionary = sim.debug_probe_rays(0)
	assert_bool(second["fresh"]).is_false()
	assert_int(second["tick"]).is_equal(first["tick"])
	assert_array(second["origins"]).is_equal(first["origins"])


func test_probe_rays_refuse_a_slot_out_of_range(do_skip := _absent(), skip_reason := SKIP_REASON) -> void:
	var sim: RaceSim = _sim(_query(Fixtures.flat_ground()), KartDataLoader.BIKE_PATH)
	assert_dict(sim.debug_probe_rays(5)).is_empty()
