class_name RaceMain
extends Node3D
## The new-core race composition root (core-rebuild story 050; ADR-0001 section 5, ADR-0003 v4 tick order, ADR-0007 section 3).
## Not yet `run/main_scene` (story 063). It loads a track package through TrackLoader (the track is a parameter: the committed
## test track today, Castle Circuit once story 042 imports), builds the native RaceSim with bodies and the course, places the
## karts on the 12 CourseData grid poses, holds them through the countdown and runs one race tick per RaceClock tick:
##   inbox events -> snapshot -> drive() -> step() -> snapshot -> progress -> remote sample -> contact -> end-of-tick snapshot -> send
## which maps onto the eight RaceSim stages as STAGE_LABELS below (the "snapshot" before drive is DriveState.set_snapshot inside
## step_drive; the post-step snapshot and the CourseProgress update run per slot inside step_bodies; the end-of-tick snapshot is
## end_tick). Laps and respawn are story 051, the network story 056: the inbox, remote rows and the send are seams here.
## Single-thread: every call on the main thread, from `_physics_process` or a test.
## Example:
##     var race := RaceMain.new()
##     var problem: String = race.setup_race(&"test_track", false, roles, race_seed)
##     race.time_source = func() -> float: return synced_race_time()   # else _physics_process does nothing
##     add_child(race)

const _Loaded = preload("res://src/pipeline/loaded_track.gd")
const _BootCheck = preload("res://src/core/collision/collision_boot_check.gd")

## Event rows per tick (buffer size of the native event pair; not tuning).
const EVENT_CAPACITY: int = 64
## The default race seed when none is given (a stand-in for the host's seed until story 056).
const DEFAULT_SEED: int = 50
## Labels of the ADR-0003 v4 tick order, in the order `run_tick` records them.
const STAGE_LABELS: PackedStringArray = ["inbox", "snapshot+drive", "step+snapshot+progress", "remote_sample", "contact",
	"items_hazards", "end_of_tick_snapshot", "send"]

## Track package id under res://assets/tracks/core (story 050 decision D1: test_track until Castle imports).
@export var track_id: StringName = &"test_track"
## Mirror mode (ADR-0001 section 7): the track loads reflected and the rubble wobble sign flips.
@export var mirrored: bool = false
## The course path crosses itself (a figure eight). Shipped contact tests every pair on every course (ADR-0003 v6), so
## this affects only the debug contact cull. No course authoring field carries it yet (story 029), so the composition
## root takes it as a parameter.
@export var self_crossing: bool = false

## Synced race time source for `_physics_process` (seconds since race time 0). Unset: the root does not tick by itself.
var time_source: Callable = Callable()
## Driver input: `func(tick: int, rows: PackedFloat32Array) -> void` fills one DRIVER_STRIDE row per local slot in slot
## order (the array is pre-sized and reused). Unset: zero rows.
var input_source: Callable = Callable()
## Send seam (story 056): `func(tick: int, sim: RaceSim) -> void`, called after end_tick.
var send_sink: Callable = Callable()
## Remote karts (story 050 seam; story 056 creates it and pushes the received records). When set, the remote sample stage
## samples it for the SIM consumer at the tick time minus `remote_view_delay` and passes the rows, the contact-eligible mask
## and the teleported mask to `RaceSim.set_remote`; RaceSim keys each eligible remote from its own CourseProgress on the
## drawn pose (deviation D4). Its slots must be the registry's ROLE_REMOTE slots, or the sample is refused and no remote
## takes part. Unset: zero rows, nothing eligible.
## Example: `race.remotes = RemoteKartSet.new(race.registry.slots_with_role(RaceLayout.ROLE_REMOTE), ...)`
var remotes: RemoteKartSet = null
## Seconds the remote sample runs behind the tick time (the ADR-0006 view delay; story 056 adapts it).
var remote_view_delay: float = 0.0
## Tests: record the stage labels of every tick into `stage_log`, and each tick's snapshot and event bytes into `trace`.
var record_stages: bool = false
var record_trace: bool = false
var stage_log: PackedStringArray = PackedStringArray()
var trace: Array[PackedByteArray] = []

var sim: RaceSim = null
var registry: KartRegistry = null
var clock: RaceClock = null
var course_runtime: CourseRuntime = null
var loaded: _Loaded = null
## The tick at which the hold is released (GO); start_countdown_time of slot 0's vehicle after tick 0.
var go_tick: int = 0
## Laps of this race from the race setup (solo menu, lobby); 0 = RaceRules.default_lap_count. Set before setup_race
## (Lap & Position 3.1; story 051 part 2).
var lap_count: int = 0

var _driver_rows: PackedFloat32Array = PackedFloat32Array()
var _remote_rows: PackedFloat32Array = PackedFloat32Array()
var _remote_states: PackedByteArray = PackedByteArray()
var _inbox_headers: PackedInt32Array = PackedInt32Array()
var _inbox_payload: PackedFloat32Array = PackedFloat32Array()
var _released: bool = false


## Builds the race: boot settings, track, course runtime, RaceSim, grid placement and the countdown hold. "" on success, else
## the reason (and nothing is left built). `roles`: one RaceLayout.ROLE_* per slot; a full grid is 12 slots. `vehicle_path`:
## the VehicleStats every slot drives (per-racer choice arrives with the menus).
func setup_race(track: StringName, mirror: bool, roles: PackedInt32Array, race_seed: int = DEFAULT_SEED,
		vehicle_path: String = KartDataLoader.CART_PATH, net_config_path: String = "res://assets/data/core/net_config.tres") -> String:
	dispose_race()
	var boot: String = _BootCheck.assert_boot_settings()
	if not boot.is_empty():
		return "RaceMain: boot settings: " + boot
	track_id = track
	mirrored = mirror
	registry = KartRegistry.new(roles, race_seed)
	if not registry.problem().is_empty():
		return registry.problem()
	loaded = _Loaded.new()
	var err: Error = TrackLoader.new().load_track(track, mirror, loaded)
	if err != OK:
		var why: String = loaded.problem
		dispose_race()
		return "RaceMain: track %s: %s" % [track, why]
	if roles.size() > loaded.course.grid_pose.size():
		dispose_race()
		return "RaceMain: %d slots but the course has %d grid poses" % [roles.size(), loaded.course.grid_pose.size()]
	var problem: String = _load_course_runtime()
	if problem.is_empty():
		problem = _create_sim(roles, mirror, vehicle_path, net_config_path)
	if not problem.is_empty():
		dispose_race()
		return problem
	_place_grid()
	return ""


## setup_race step (story 050 LP5 split): the course runtime of the loaded track with the core course tuning; "" or a problem.
func _load_course_runtime() -> String:
	course_runtime = CourseRuntime.create(loaded.course.pack_native())
	var tuning: CourseTuning = load(CourseTuning.CORE_PATH) as CourseTuning
	if course_runtime == null or tuning == null or not course_runtime.reload_config(tuning.pack_native()).is_empty():
		return "RaceMain: the course runtime could not be built"
	return ""


## setup_race step: loads the vehicle, kart config and net config, builds the RaceSim setup, creates the sim and the clock,
## and sizes the per-tick rows; "" or a problem.
func _create_sim(roles: PackedInt32Array, mirror: bool, vehicle_path: String, net_config_path: String) -> String:
	var vehicle: VehicleStats = KartDataLoader.load_vehicle(vehicle_path)
	var config: KartPhysicsConfig = KartDataLoader.load_config()
	var net: NetConfig = load(net_config_path) as NetConfig
	if vehicle == null or config == null or net == null:
		return "RaceMain: vehicle, kart config or net config missing"
	var vehicles: Array = []
	for slot in roles.size():
		vehicles.append(vehicle.pack_native())
	var setup: Dictionary = {
		"schema_version": RaceLayout.SETUP_SCHEMA_VERSION, "slot_count": roles.size(), "slot_roles": registry.roles(),
		"seeds": registry.seeds(), "event_capacity": EVENT_CAPACITY, "slot_vehicles": vehicles,
		"config": config.pack_native(), "surfaces": SurfaceSet.load_checked(SurfaceSet.CORE_PATH).pack_native(),
		"walls": WallAttrSet.load_checked(WallAttrSet.CORE_PATH).pack_native(), "query": loaded.query,
		"mirror": mirror, "course": course_runtime, "self_crossing": self_crossing,
	}
	var problem: String = RaceSim.validate_packed(setup)
	if not problem.is_empty():
		return "RaceMain: " + problem
	sim = RaceSim.create(setup)
	problem = _configure_race_flow()
	if not problem.is_empty():
		return problem
	clock = RaceClock.from_config(net)
	clock.start(0)
	_driver_rows.resize(registry.slots_with_role(RaceLayout.ROLE_LOCAL).size() * RaceLayout.DRIVER_STRIDE)
	_driver_rows.fill(0.0)
	_remote_rows.resize(registry.slots_with_role(RaceLayout.ROLE_REMOTE).size() * RaceLayout.REMOTE_STRIDE)
	_remote_rows.fill(0.0)
	_remote_states.resize(registry.slots_with_role(RaceLayout.ROLE_REMOTE).size())
	go_tick = int(round(vehicle.start_countdown_time / RaceClock.SIM_DT))
	return ""


## setup_race step (story 051 part 2; ADR-0007 v2.2 section 3 "Race flow calls"): the respawn tuning and the lap count reach
## the sim after create() and before the first tick; "" or a problem. Bots stop driving at their finish only once a bot driver
## exists (story 054): RaceSim's bot hook produces no driving yet.
func _configure_race_flow() -> String:
	var respawn: RespawnTuning = load(RespawnTuning.CORE_PATH) as RespawnTuning
	var rules: RaceRules = load(RaceRules.CORE_PATH) as RaceRules
	if sim == null or respawn == null or rules == null:
		return "RaceMain: the sim, the respawn tuning or the race rules are missing"
	var problem: String = sim.configure_respawn(respawn.pack_native())
	if problem.is_empty():
		problem = sim.configure_laps(lap_count if lap_count > 0 else rules.default_lap_count)
	return "" if problem.is_empty() else "RaceMain: " + problem


## setup_race step, start grid (ADR-0004 section 10): slot i on grid pose i, its progress on the same grid slot, every
## simulated slot held until GO.
func _place_grid() -> void:
	for slot in registry.slots_simulated_here():
		var pose: Transform3D = loaded.course.grid_pose[slot]
		sim.place(slot, pose_packed(pose))
		sim.start_progress(slot, slot)
	sim.hold(registry.simulated_mask())
	_released = false


## The RaceSim place() pose of a transform: position, then basis columns x, y, z.
static func pose_packed(pose: Transform3D) -> PackedFloat32Array:
	var b: Basis = pose.basis
	return PackedFloat32Array([pose.origin.x, pose.origin.y, pose.origin.z, b.x.x, b.x.y, b.x.z, b.y.x, b.y.y, b.y.z,
		b.z.x, b.z.y, b.z.z])


## Queues received events (RaceSim event rows) for the next tick's inbox stage (story 056 fills it).
func set_inbox(headers: PackedInt32Array, payload: PackedFloat32Array) -> void:
	_inbox_headers = headers
	_inbox_payload = payload


## Runs the ticks the race clock plans for `synced_race_time`, releases the countdown hold at GO and, after a resync jump,
## marks the karts simulated here teleported (ADR-0001 section 5). Returns the ticks run.
func advance(synced_race_time: float) -> int:
	if sim == null:
		return 0
	var n: int = clock.advance(synced_race_time)
	var first: int = clock.first_tick()
	for i in n:
		run_tick(first + i)
	if clock.resynced():
		sim.mark_resynced(registry.simulated_mask(), clock.local_tick() + 1)
	return n


## One race tick in the ADR-0003 v4 order. Ticks must increase (RaceSim refuses a repeat).
func run_tick(tick: int) -> void:
	if not _released and tick >= go_tick:
		# GO: the hold lifts from this tick's begin_tick; DriveState applies the start level at the first unheld row.
		sim.hold(0)
		_released = true
	sim.begin_tick(tick)
	sim.apply_events(_inbox_headers, _inbox_payload)
	_log("inbox")
	_inbox_headers = PackedInt32Array()
	_inbox_payload = PackedFloat32Array()
	if input_source.is_valid():
		input_source.call(tick, _driver_rows)
	sim.step_drive(_driver_rows)
	_log("snapshot+drive")
	sim.step_bodies()
	_log("step+snapshot+progress")
	var eligible: int = 0
	var teleported: int = 0
	if remotes != null:
		eligible = remotes.sample_into_packed(RaceClock.tick_time(tick) - remote_view_delay, RemoteKartView.Consumer.SIM,
				_remote_rows, _remote_states)
		if eligible == RemoteKartSet.REFUSED:
			eligible = 0
		else:
			teleported = remotes.teleported_mask()
	sim.set_remote(_remote_rows, eligible, teleported)
	_log("remote_sample")
	sim.step_contact()
	_log("contact")
	sim.step_progress_items_hazards()
	_log("items_hazards")
	sim.end_tick()
	_log("end_of_tick_snapshot")
	if send_sink.is_valid():
		send_sink.call(tick, sim)
	_log("send")
	if record_trace:
		var bytes: PackedByteArray = sim.snapshots().to_byte_array()
		bytes.append_array(sim.event_headers().slice(0, sim.event_count() * RaceLayout.EVENT_HEADER_STRIDE).to_byte_array())
		trace.append(bytes)


func _log(label: String) -> void:
	if record_stages:
		stage_log.append(label)


func _physics_process(_delta: float) -> void:
	if sim != null and time_source.is_valid():
		advance(time_source.call())


func _exit_tree() -> void:
	dispose_race()


## Frees the race in dependency order: RaceSim, then the course runtime, then the track (its CollisionQuery). Idempotent.
func dispose_race() -> void:
	if sim != null:
		sim.dispose()
		sim = null
	if course_runtime != null:
		course_runtime.dispose()
		course_runtime = null
	if loaded != null:
		loaded.dispose()
		loaded = null
