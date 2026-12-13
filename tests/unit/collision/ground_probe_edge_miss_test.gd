extends GdUnitTestSuite
## Core-rebuild story 070: the run-time ground probe sweep and driven-tick recorder (tools/probe_edge_sweep.gd) on
## code-built fixtures (no file I/O beyond the core registries). AC1: a flat single-triangle fixture gives 0 misses, a
## planted miss is found at its origin, two sweeps give identical reports. AC2: the recorder reports a planted miss at its
## tick, slot and probe, and 0 on a clean drive; the ray recorder (diff_rays) on seam-shaped records. AC4: the bench quantile. The Castle known point (package) is
## tests/integration/collision/ground_probe_edge_miss_castle_test.gd.

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")
const Sweep = preload("res://tools/probe_edge_sweep.gd")

## The flat fixture: one triangle at y = 0 covering x, z in [-FLAT_HALF, ...] (front face +Y).
const FLAT_HALF: float = 100.0
## Route of the fixture sweeps: along -z through the origin, ROUTE_SAMPLES samples 1 m apart.
const ROUTE_SAMPLES: int = 21
## ADR-0005 I16 offset and max_step_up of the fixture runs (the core values' order of size; boundary values here).
const OFF: float = 0.001
const STEP: float = 0.5
## The planted miss: route sample, lateral index, vehicle (0 bike) and probe of the stand-in query's missing origin.
const PLANT_SAMPLE: int = 7
const PLANT_LATERAL: int = 2
const PLANT_PROBE: int = 1

var _queries: Array = []


## A query whose cast_ground misses at one origin (and only while armed), else forwards to a real query.
class PlantedQuery extends RefCounted:
	var real: CollisionQuery
	var miss_origin: Vector3
	var armed: bool = true

	func cast_ground(cursor: QueryCursor, origin: Vector3, dir: Vector3, max_dist: float, t: float, hit: GroundHit) -> bool:
		if armed and origin == miss_origin:
			return false
		return real.cast_ground(cursor, origin, dir, max_dist, t, hit)


func before() -> void:
	assert_str(_GUARD.problem()).is_empty()


func after_test() -> void:
	for q: CollisionQuery in _queries:
		q.dispose()
	_queries.clear()


func _flat_query() -> CollisionQuery:
	var surfaces: SurfaceSet = SurfaceSet.load_checked(SurfaceSet.CORE_PATH)
	var walls: WallAttrSet = WallAttrSet.load_checked(WallAttrSet.CORE_PATH)
	var data := TrackCollisionData.new()
	# Godot-front winding (collision_fixtures.gd): (c - a) x (b - a) is +Y.
	data.ground_faces = PackedVector3Array([Vector3(-FLAT_HALF, 0, -FLAT_HALF), Vector3(3 * FLAT_HALF, 0, -FLAT_HALF), Vector3(-FLAT_HALF, 0, 3 * FLAT_HALF)])
	data.surface_of_face = PackedInt32Array([surfaces.types[0].id])
	var checked: CollisionBootCheck.CheckedQuery = CollisionBootCheck.checked_query(data, surfaces, walls, 4.0)
	assert_object(checked.query).is_not_null()
	_queries.append(checked.query)
	return checked.query


static func _route() -> PackedVector3Array:
	var r := PackedVector3Array()
	for i in ROUTE_SAMPLES:
		r.append(Vector3(0.0, 0.0, 10.0 - i))
	return r


static func _specs() -> Array:
	return [Sweep.vehicle_spec("war_bike", KartDataLoader.load_vehicle(KartDataLoader.BIKE_PATH)),
			Sweep.vehicle_spec("armored_cart", KartDataLoader.load_vehicle(KartDataLoader.CART_PATH))]


## The origin the sweep casts for the planted position (sample, lateral, bike, probe; sub 0).
static func _plant_origin(specs: Array) -> Vector3:
	var at: Vector3 = _route()[PLANT_SAMPLE] + Vector3.FORWARD.cross(Vector3.UP) * Sweep.LATERALS[PLANT_LATERAL]
	return Sweep.probe_origins(at, Vector3.FORWARD, Vector3.UP, specs[0])[PLANT_PROBE]


static func _report(res: Dictionary) -> String:
	var lines := PackedStringArray(["casts=%d no_ground=%d misses=%d" % [res["casts"], res["no_ground"], res["misses"].size()]])
	for m: Dictionary in res["misses"]:
		lines.append("%d %d %d %s %s %d %s %s %s" % [m["route"], m["sample"], m["sub"], m["lateral"], m["vehicle"], m["probe"],
				Sweep.fmt(m["origin"]), Sweep.fmt_h(m["single"]), Sweep.fmt_h(m["top"])])
	return "\n".join(lines)


func test_flat_single_triangle_fixture_sweep_has_zero_misses() -> void:
	var specs: Array = _specs()
	var res: Dictionary = Sweep.sweep_routes(_flat_query(), [_route()], [false], specs, OFF, STEP)
	var probes: int = 0
	for s: Dictionary in specs:
		probes += (s["points"] as PackedVector3Array).size()
	assert_int(res["casts"]).is_equal((ROUTE_SAMPLES - 1) * Sweep.SUBSTEPS * Sweep.LATERALS.size() * probes)
	assert_int(res["no_ground"]).is_equal(0)
	assert_int(res["misses"].size()).is_equal(0)


func test_sweep_finds_a_planted_miss_at_its_origin() -> void:
	var specs: Array = _specs()
	var q := PlantedQuery.new()
	q.real = _flat_query()
	q.miss_origin = _plant_origin(specs)
	var res: Dictionary = Sweep.sweep_routes(q, [_route()], [false], specs, OFF, STEP)
	assert_int(res["misses"].size()).is_equal(1)
	var m: Dictionary = res["misses"][0]
	assert_int(m["sample"]).is_equal(PLANT_SAMPLE)
	assert_str(m["vehicle"]).is_equal("war_bike")
	assert_int(m["probe"]).is_equal(PLANT_PROBE)
	assert_vector(m["origin"]).is_equal(q.miss_origin)
	assert_bool(is_nan(m["single"])).is_true()
	assert_float(m["top"]).is_equal_approx(0.0, 1e-6)


func test_two_sweeps_give_identical_reports() -> void:
	var specs: Array = _specs()
	var q := PlantedQuery.new()
	q.real = _flat_query()
	q.miss_origin = _plant_origin(specs)
	var a: String = _report(Sweep.sweep_routes(q, [_route()], [false], specs, OFF, STEP))
	var b: String = _report(Sweep.sweep_routes(q, [_route()], [false], specs, OFF, STEP))
	assert_str(a).is_equal(b)
	assert_str(a).contains("war_bike")


func test_classify_counts_a_low_hit_as_a_miss_and_no_reference_as_no_ground() -> void:
	var q: CollisionQuery = _flat_query()
	var cursor := QueryCursor.new()
	var hit := GroundHit.new()
	# Off the deck (beyond the triangle): the reference finds nothing either.
	var off_deck: PackedFloat64Array = Sweep.classify(q, cursor, hit, Vector3(-FLAT_HALF - 5.0, 0.5, 0.0), Vector3.DOWN, 1.25, OFF, STEP)
	assert_int(int(off_deck[2])).is_equal(Sweep.NO_GROUND)
	var on_deck: PackedFloat64Array = Sweep.classify(q, cursor, hit, Vector3(0.0, 0.5, 0.0), Vector3.DOWN, 1.25, OFF, STEP)
	assert_int(int(on_deck[2])).is_equal(Sweep.AGREE)
	assert_float(on_deck[0]).is_equal_approx(0.0, 1e-6)


func test_driven_recorder_reports_the_planted_tick_slot_and_probe() -> void:
	var specs: Array = _specs()
	var q := PlantedQuery.new()
	q.real = _flat_query()
	var cursor := QueryCursor.new()
	var hit := GroundHit.new()
	var out: Array = []
	# Three ticks, two slots (cart, bike); the planted miss is slot 1's probe 1 on tick 2 only.
	for tick in range(1, 4):
		for slot in 2:
			var spec: Dictionary = specs[1 - slot]
			var origins: PackedVector3Array = Sweep.probe_origins(Vector3(slot * 4.0, 0.0, -tick), Vector3.FORWARD, Vector3.UP, spec)
			q.miss_origin = origins[PLANT_PROBE] if (tick == 2 and slot == 1) else Vector3(INF, INF, INF)
			Sweep.diff_probes(q, cursor, hit, tick, slot, origins, Vector3.DOWN, spec["max_dist"], OFF, STEP, out)
	assert_int(out.size()).is_equal(1)
	assert_int(out[0]["tick"]).is_equal(2)
	assert_int(out[0]["slot"]).is_equal(1)
	assert_int(out[0]["probe"]).is_equal(PLANT_PROBE)


func test_driven_recorder_reports_nothing_on_a_clean_drive() -> void:
	var specs: Array = _specs()
	var q: CollisionQuery = _flat_query()
	var cursor := QueryCursor.new()
	var hit := GroundHit.new()
	var out: Array = []
	for tick in range(1, 31):
		for spec: Dictionary in specs:
			Sweep.diff_probes(q, cursor, hit, tick, 0, Sweep.probe_origins(Vector3(0.0, 0.0, -tick * 0.5), Vector3.FORWARD, Vector3.UP, spec),
					Vector3.DOWN, spec["max_dist"], OFF, STEP, out)
	assert_int(out.size()).is_equal(0)



## One debug_probe_rays-shaped record (the seam's keys) for [param spec]'s probes at [param pos] heading -Z on the flat
## fixture, each ray cast once on [param q] (every one a hit on the plane), as the kart's step would record it.
static func _rays(q: CollisionQuery, pos: Vector3, spec: Dictionary) -> Dictionary:
	var origins: PackedVector3Array = Sweep.probe_origins(pos, Vector3.FORWARD, Vector3.UP, spec)
	var points := PackedVector3Array()
	var ones := PackedByteArray()
	var cursor := QueryCursor.new()
	var hit := GroundHit.new()
	for o in origins:
		var got: bool = q.cast_ground(cursor, o, Vector3.DOWN, spec["max_dist"], 0.0, hit)
		points.append(hit.point if got else Vector3.ZERO)
		ones.append(1 if got else 0)
	return {"tick": 0, "fresh": true, "dir": Vector3.DOWN, "max_dist": spec["max_dist"], "t": 0.0, "origins": origins,
			"hit": ones, "valid": ones.duplicate(), "points": points}


func test_ray_recorder_reports_the_kart_miss_at_its_tick_slot_and_probe() -> void:
	# Arrange: three ticks, two slots; on tick 2 slot 1's probe PLANT_PROBE got no hit (a stand-in for the kart's own miss).
	var specs: Array = _specs()
	var q: CollisionQuery = _flat_query()
	var cursor := QueryCursor.new()
	var hit := GroundHit.new()
	var out: Array = []
	var checked: int = 0
	# Act
	for tick in range(1, 4):
		for slot in 2:
			var rays: Dictionary = _rays(q, Vector3(slot * 4.0, 0.0, -tick), specs[1 - slot])
			if tick == 2 and slot == 1:
				rays["hit"][PLANT_PROBE] = 0
				rays["valid"][PLANT_PROBE] = 0
				rays["points"][PLANT_PROBE] = Vector3.ZERO
			checked += Sweep.diff_rays(q, cursor, hit, tick, slot, rays, OFF, STEP, 0.01, out)
	# Assert: the MISS (the reference reads the plane) and the RECAST (re-cast here, the ray hits) at that tick, slot, probe.
	assert_int(checked).is_equal(3 * ((specs[0]["points"] as PackedVector3Array).size() + (specs[1]["points"] as PackedVector3Array).size()))
	assert_int(out.size()).is_equal(2)
	var kinds: PackedStringArray = PackedStringArray()
	for e: Dictionary in out:
		assert_int(e["tick"]).is_equal(2)
		assert_int(e["slot"]).is_equal(1)
		assert_int(e["probe"]).is_equal(PLANT_PROBE)
		assert_bool(is_nan(e["kart"])).is_true()
		assert_float(e["top"]).is_equal_approx(0.0, 1e-6)
		kinds.append(e["kind"])
	assert_array(kinds).is_equal(PackedStringArray(["MISS", "RECAST"]))


func test_ray_recorder_counts_a_usable_surface_only_and_a_low_hit_as_diff() -> void:
	# Arrange: probe 0 hit a face with no usable surface (raw hit, not valid): a MISS but not a RECAST. Probe 1 read the
	# ground 0.1 m low: a DIFF (above diff_eps 0.01, below max_step_up) and a RECAST (re-cast reads the plane).
	var spec: Dictionary = _specs()[1]
	var q: CollisionQuery = _flat_query()
	var rays: Dictionary = _rays(q, Vector3.ZERO, spec)
	rays["valid"][0] = 0
	rays["points"][1] = rays["points"][1] - Vector3(0.0, 0.1, 0.0)
	var out: Array = []
	# Act
	Sweep.diff_rays(q, QueryCursor.new(), GroundHit.new(), 7, 0, rays, OFF, STEP, 0.01, out)
	# Assert
	var got: PackedStringArray = PackedStringArray()
	for e: Dictionary in out:
		got.append("%d %s" % [e["probe"], e["kind"]])
	assert_array(got).is_equal(PackedStringArray(["0 MISS", "1 DIFF", "1 RECAST"]))

func test_bench_quantile_is_nearest_rank() -> void:
	var v := PackedInt64Array()
	for i in range(20, 0, -1):
		v.append(i * 10)
	assert_int(Sweep.percentile(v, 0.95)).is_equal(190)
	assert_int(Sweep.percentile(v, 0.5)).is_equal(100)
	assert_int(Sweep.percentile(PackedInt64Array(), 0.95)).is_equal(0)


func test_ulp32_matches_the_story_042_grid_steps() -> void:
	# Story 042 crack grid: x near -20.15 steps 1.9073486e-6, z near 77.94 steps 7.6293945e-6.
	assert_float(Sweep.ulp32(Sweep.KNOWN_CASTLE_P.x)).is_equal(1.9073486328125e-6)
	assert_float(Sweep.ulp32(Sweep.KNOWN_CASTLE_P.z)).is_equal(7.62939453125e-6)
