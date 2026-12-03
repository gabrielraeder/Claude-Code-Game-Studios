extends SceneTree
## Exit-safety probe of a body-built RaceSim (core-rebuild story 012, ADR-0007 section 4 "RID ownership and teardown"):
## a built CollisionQuery and a RaceSim that owns twelve KartBody (each with a QueryCursor) and DriveState objects are kept in
## static variables, ticked a few times, and the process quits WITHOUT dispose(). Run with --verbose: the exit must be 0 with no
## ERROR line and no "RID allocations ... leaked" / "ObjectDB instances ... leaked" line (tools/native_exit_safety.sh checks all
## three). Prints the sentinel "PROBE_RAN" at the end.
##   godot --headless --verbose --path . -s res://tools/race_sim_exit_probe.gd

const Fixtures = preload("res://tests/unit/kart/kart_fixtures.gd")
const DriveFixtures = preload("res://tests/unit/drive/drive_fixtures.gd")

## Slots of the probe race (all local) and ticks it runs.
const SLOTS: int = 12
const TICKS: int = 5

static var _held_query: CollisionQuery = null
static var _held_sim: RaceSim = null


func _init() -> void:
	var checked: CollisionBootCheck.CheckedQuery = Fixtures.checked(Fixtures.flat_ground())
	_held_query = checked.query
	var packed: Dictionary = DriveFixtures.packed(KartDataLoader.CART_PATH)
	var roles: PackedInt32Array = PackedInt32Array()
	var vehicles: Array = []
	for i in SLOTS:
		roles.append(RaceLayout.ROLE_LOCAL)
		vehicles.append(packed["vehicle"])
	_held_sim = RaceSim.create({
		"schema_version": RaceLayout.SETUP_SCHEMA_VERSION, "slot_count": SLOTS, "slot_roles": roles, "seeds": PackedInt64Array([1]),
		"event_capacity": 4, "slot_vehicles": vehicles, "config": KartDataLoader.load_config().pack_native(),
		"surfaces": packed["surfaces"], "walls": WallAttrSet.load_checked(WallAttrSet.CORE_PATH).pack_native(), "query": _held_query,
	})
	var rows: PackedFloat32Array = PackedFloat32Array()
	rows.resize(SLOTS * RaceLayout.DRIVER_STRIDE)
	rows.fill(0.0)
	for i in TICKS:
		_held_sim.begin_tick(i)
		_held_sim.apply_events(PackedInt32Array(), PackedFloat32Array())
		_held_sim.step_drive(rows)
		_held_sim.step_bodies()
		_held_sim.set_remote(PackedFloat32Array(), 0)
		_held_sim.step_contact()
		_held_sim.step_progress_items_hazards()
		_held_sim.end_tick()
	print("PROBE_RAN built=%s bodies=%s query_built=%s ticks=%d" % [_held_sim.is_built(), _held_sim.has_bodies(), _held_query.is_built(), _held_sim.tick() + 1])
	quit(0)
