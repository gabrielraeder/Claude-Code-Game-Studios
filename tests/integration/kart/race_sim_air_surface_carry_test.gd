extends GdUnitTestSuite
## Core-rebuild story 024, carry-over from story 020 (owner-confirmed 2026-12-04; Driving and Drift GDD 3.1.7, Kart Physics GDD
## 3.1.8 "surface id ... kept while airborne"): through RaceSim, a kart that leaves a slick deck keeps passing the slick id to its
## DriveState for the whole jump, so the slick tail is still full when it lands on road and then runs its frozen 35 road ticks.
##   test_slick_tail_survives_a_jump_and_runs_its_road_ticks_after_landing
## The jump lasts longer than the tail (AIR_TICKS_MIN > FROZEN_SLICK_TAIL_TICKS), so a RaceSim that passed the road id (or any
## id other than the last ground one) while airborne would land with the tail already spent.

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")
const Fixtures = preload("res://tests/unit/kart/kart_fixtures.gd")
const DriveFixtures = preload("res://tests/unit/drive/drive_fixtures.gd")

## Deck height (m): a 6 m drop at air_gravity 20 m/s2 lasts about 46 ticks.
const LEDGE_HEIGHT: float = 6.0
## The kart starts this far before the ledge edge (m), on the slick deck, heading +Z at full throttle.
const START_BACK: float = 40.0
## Boundary value (frozen parity pin, story 020): road ticks that keep slick grip after a slick.
const FROZEN_SLICK_TAIL_TICKS: int = 35
## The jump must outlast the tail, or a tail counting down in the air could still be running at the landing.
const AIR_TICKS_MIN: int = FROZEN_SLICK_TAIL_TICKS + 1
## Upper bound on the ticks of the whole scenario.
const MAX_TICKS: int = 600
const SEED: int = 24
const EVENT_CAPACITY: int = 4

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


## One local cart on a LEDGE_HEIGHT m slick deck (z < 0) above road ground (z > 0), core registries.
func _sim() -> RaceSim:
	var slick: int = DriveFixtures.surface_id(&"slick")
	var data: TrackCollisionData = Fixtures.ledge_ground(LEDGE_HEIGHT, slick, DriveFixtures.ROAD_ID)
	var surfaces: SurfaceSet = SurfaceSet.load_checked(SurfaceSet.CORE_PATH)
	var walls: WallAttrSet = WallAttrSet.load_checked(WallAttrSet.CORE_PATH)
	var checked: CollisionBootCheck.CheckedQuery = CollisionBootCheck.checked_query(data, surfaces, walls, Fixtures.PROBE_MAX_DROP)
	assert_str(checked.problem).is_empty()
	_queries.append(checked.query)
	var sim: RaceSim = RaceSim.create({
		"schema_version": RaceLayout.SETUP_SCHEMA_VERSION, "slot_count": 1, "slot_roles": PackedInt32Array([RaceLayout.ROLE_LOCAL]),
		"seeds": PackedInt64Array([SEED]), "event_capacity": EVENT_CAPACITY,
		"slot_vehicles": [KartDataLoader.load_vehicle(KartDataLoader.CART_PATH).pack_native()],
		"config": KartDataLoader.load_config().pack_native(), "surfaces": surfaces.pack_native(), "walls": walls.pack_native(),
		"query": checked.query,
	})
	assert_object(sim).is_not_null()
	_sims.append(sim)
	# Heading +Z (basis column z = -heading).
	sim.place(0, PackedFloat32Array([0.0, LEDGE_HEIGHT, -START_BACK, -1, 0, 0, 0, 1, 0, 0, 0, -1]))
	return sim


func test_slick_tail_survives_a_jump_and_runs_its_road_ticks_after_landing(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_drive"), skip_reason := "this DLL binds no debug_ seams (the release DLL)") -> void:
	# Arrange
	var slick: int = DriveFixtures.surface_id(&"slick")
	var sim: RaceSim = _sim()
	var drive: DriveState = sim.debug_drive(0)
	var rows: PackedFloat32Array = PackedFloat32Array()
	rows.resize(RaceLayout.DRIVER_STRIDE)
	rows.fill(0.0)
	rows[RaceLayout.DRIVER_THROTTLE] = 1.0
	var took_off: int = -1
	var landed: int = -1
	var tail_full: float = -1.0
	var air_surface_ok: bool = true
	var air_tail_ok: bool = true
	var road_ticks_with_tail: int = 0
	var tail_spent_at: int = -1
	# Act: drive off the ledge, fly, land on road, then run until the tail is spent.
	for tick in MAX_TICKS:
		sim.begin_tick(tick)
		sim.apply_events(PackedInt32Array(), PackedFloat32Array())
		sim.step_drive(rows)
		sim.step_bodies()
		sim.set_remote(PackedFloat32Array(), 0)
		sim.step_contact()
		sim.step_progress_items_hazards()
		sim.end_tick()
		var grounded: bool = sim.slot_grounded(0)
		var tail: float = drive.get_surface_tail_time()
		if took_off < 0:
			if grounded:
				tail_full = tail
			else:
				took_off = tick
		if took_off >= 0 and landed < 0:
			if grounded:
				landed = tick
			else:
				# Airborne: the body keeps the last ground surface and the drive stage keeps getting it, so the tail stays full.
				air_surface_ok = air_surface_ok and sim.slot_surface_id(0) == slick
				air_tail_ok = air_tail_ok and tail == tail_full
		elif landed >= 0 and tick > landed:
			if tail > 0.0:
				road_ticks_with_tail += 1
			else:
				tail_spent_at = tick
				break
	# Assert: the scenario happened as designed.
	assert_int(took_off).override_failure_message("the kart never left the deck").is_greater(0)
	assert_int(landed).override_failure_message("the kart never landed").is_greater(took_off)
	assert_float(tail_full).override_failure_message("no slick tail on the deck").is_greater(0.0)
	assert_int(landed - took_off).override_failure_message("the jump (%d ticks) does not outlast the tail" % (landed - took_off)).is_greater_equal(AIR_TICKS_MIN)
	assert_int(sim.slot_surface_id(0)).is_equal(DriveFixtures.ROAD_ID)
	# Assert: slick id and a full tail through the whole jump, then the frozen 35 road ticks of slick grip after the landing.
	assert_bool(air_surface_ok).override_failure_message("the body did not keep the slick id while airborne").is_true()
	assert_bool(air_tail_ok).override_failure_message("the slick tail counted down in the air (RaceSim passed another id)").is_true()
	assert_int(road_ticks_with_tail).is_equal(FROZEN_SLICK_TAIL_TICKS)
	assert_int(tail_spent_at).is_equal(landed + FROZEN_SLICK_TAIL_TICKS + 1)
