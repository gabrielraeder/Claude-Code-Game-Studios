extends GdUnitTestSuite
## Core-rebuild story 024 (Kart Physics AC-26; ADR-0003 Validation Criteria "determinism"; ADR-0007 section 4): two runs with the
## same inputs give bit-identical KartSnapshot streams on one machine, for the three input kinds the criterion names:
##   offline     test_offline_runs_are_bit_identical (12 local karts, every feature: contact, surfaces, walls, air, a platform)
##   host-bot    test_host_with_bots_runs_are_bit_identical (1 local kart driving into 11 parked bots)
##   remote      test_host_with_a_remote_kart_runs_are_bit_identical (the host emits KNOCK rows for its remote victim) and
##               test_client_replaying_recorded_remote_events_is_bit_identical (those KNOCK rows and the host's kart pose,
##               recorded, replayed at their ticks on a client whose local kart is the victim)
## and the checks that keep the comparison honest: test_offline_run_exercises_every_feature (the stream is not trivial),
## test_offline_run_rides_the_platform_and_drifts (the disc carries a kart and drift engages; it reads the debug_ seams, so it is
## SKIPPED on the release DLL and only a debug-DLL run proves it), test_replayed_events_change_the_client_stream (the replayed rows
## act), test_a_run_in_between_does_not_change_a_rerun (no state leaks from one RaceSim into the next).
## The stream of a run is, per tick, the bytes of snapshots() then the event rows of that tick (headers and payload); "bit
## identical" compares the bytes (PackedFloat32Array == would call -0.0 and 0.0 equal and NaN unequal), and every snapshot float
## of every recorded tick must be finite (two runs that both go NaN the same way are identical and still wrong).
## test_offline_runs_are_bit_identical prints OFFLINE_STREAM_SHA256 so two separate Godot launches can be compared (evidence).
## Every run builds its own CollisionQuery from the same track data. The track is the story 007 bench mesh
## (tools/bench_track_fixture.gd: banked figure eight, grass and sand strips, walls, the trick ramp) with one spinning platform
## disc (story 024's add_platform_discs).
## Bots have no decisions before story 054: the host-bot rows drive one local kart into parked bots. Once bots decide, this suite
## gains bot-driven rows (story 054's note).

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")
const Fixture = preload("res://tools/bench_track_fixture.gd")

## Karts in every race here (the AC-28 count).
const KARTS: int = 12
## Ticks per run (6 s at 60 Hz): enough for the middle lanes to reach the ramp and land.
const RUN_TICKS: int = 360
## Start arc (m): 60 m before the ramp (Fixture.RAMP_S 960), so the middle lanes take off and land inside the run.
const START_S: float = 900.0
## Kart i starts on lane LANE_FIRST + LANE_STEP x i (m): neighbours 1.5 m apart are inside the cart's contact reach (1.7 m), and
## |lane| > 7 m is on the grass / sand strips.
const LANE_FIRST: float = -8.25
const LANE_STEP: float = 1.5
## The platform disc sits at START_S, DISC_LATERAL m off the centre line (under lanes 1 to 4).
const DISC_LATERAL: float = -4.5
## Steering: kart i reads STEER_PATTERN[(tick / STEER_HOLD + i) % size]; karts with i % STRAIGHT_EVERY == STRAIGHT_PHASE drive straight.
const STEER_PATTERN: PackedFloat32Array = [0.0, 0.4, -0.4, 0.8, -0.8]
const STEER_HOLD: int = 20
const STRAIGHT_EVERY: int = 3
const STRAIGHT_PHASE: int = 1
## Throttle for THROTTLE_TICKS of every THROTTLE_PERIOD ticks, then coast; odd karts brake on the coast.
const THROTTLE_PERIOD: int = 120
const THROTTLE_TICKS: int = 100
const COAST_BRAKE: float = 0.3
## Karts with i % DRIFT_EVERY == 0 hold drift on every other DRIFT_HOLD-tick window.
const DRIFT_EVERY: int = 4
const DRIFT_HOLD: int = 30
## Host-bot: the local kart starts BOT_GAP m behind bot 1, on bot 1's lane.
const BOT_GAP: float = 20.0
## Remote: the remote kart stands REMOTE_AHEAD m ahead of local kart 0 on its lane, facing it, moving towards it at REMOTE_SPEED m/s.
const REMOTE_AHEAD: float = 25.0
const REMOTE_SPEED: float = 4.0
## Client: the remote kart's pose a client draws at tick T is the host's snapshot of tick T - REMOTE_DELAY_TICKS (one tick of
## latency; with none the client's own contact would see the host kart a tick early and the max-merge would swallow every replayed row).
const REMOTE_DELAY_TICKS: int = 1
## Race setup: seed and event capacity (KNOCK rows of one tick fit with room).
const SEED: int = 24
const EVENT_CAPACITY: int = 64
## Load-probe drop of the query check (m), as the bench.
const PROBE_MAX_DROP: float = 5.0
## How many non-finite snapshot floats a failure message names.
const MAX_NON_FINITE_NOTES: int = 8


## One KNOCK row the host emitted: its tick, the victim slot and the EVENT_PAYLOAD_KNOCK payload floats.
class KnockRow:
	var tick: int = 0
	var slot: int = 0
	var payload: PackedFloat32Array = PackedFloat32Array()

	func _init(row_tick: int, row_slot: int, row_payload: PackedFloat32Array) -> void:
		tick = row_tick
		slot = row_slot
		payload = row_payload


## A host-with-a-remote-kart run: its stream, the KNOCK rows it emitted, and slot 0's first REMOTE_STRIDE snapshot floats per tick
## (the record a client replays).
class HostRecord:
	var stream: PackedByteArray = PackedByteArray()
	var events: Array[KnockRow] = []
	var kart0: PackedFloat32Array = PackedFloat32Array()


## A client replay: its stream, the rows replayed, the tick of the first replayed row (-1 when none), slot 1's SNAP_KNOCK at the
## first recorded event's tick, and slot 1's ticks with SNAP_FLAG_BUMPED.
class ClientRun:
	var stream: PackedByteArray = PackedByteArray()
	var rows: int = 0
	var first: int = -1
	var knock: float = 0.0
	var bumped: int = 0


## Debug-DLL probe of an offline run: kart-ticks carried by the platform disc (support id = the disc's mover id) and kart-ticks a
## drift-holding kart is drifting (DriveState.is_drifting()).
class FeatureProbe:
	var disc_id: int = 0
	var drift_every: int = 1
	var on_disc: int = 0
	var drifting: int = 0

	func read(sim: RaceSim, karts: int) -> void:
		for i in karts:
			on_disc += 1 if sim.debug_body(i).get_support_id() == disc_id else 0
			if i % drift_every == 0:
				drifting += 1 if sim.debug_drive(i).is_drifting() else 0

var _fixture: Fixture = null
## Mover id of the platform disc (add_platform_discs).
var _disc_id: int = 0
## Non-finite snapshot floats seen by _record in the current test ("tick T slot S field F"), first MAX_NON_FINITE_NOTES kept.
var _non_finite: PackedStringArray = PackedStringArray()
var _non_finite_count: int = 0
var _surfaces: SurfaceSet = null
var _walls: WallAttrSet = null
var _vehicle: Dictionary = {}
var _sims: Array[RaceSim] = []
var _queries: Array[CollisionQuery] = []
var _frame: PackedVector3Array = PackedVector3Array()
var _frame2: PackedVector3Array = PackedVector3Array()


func before() -> void:
	assert_str(_GUARD.problem()).is_empty()
	_fixture = Fixture.new()
	_fixture.build()
	_disc_id = _fixture.add_platform_discs(PackedFloat32Array([START_S]), DISC_LATERAL)[0]
	_surfaces = SurfaceSet.load_checked(SurfaceSet.CORE_PATH)
	_walls = WallAttrSet.load_checked(WallAttrSet.CORE_PATH)
	_vehicle = KartDataLoader.load_vehicle(KartDataLoader.CART_PATH).pack_native()
	_frame.resize(4)
	_frame2.resize(4)


func after() -> void:
	_fixture = null
	_surfaces = null
	_walls = null


func before_test() -> void:
	_non_finite.clear()
	_non_finite_count = 0


func after_test() -> void:
	for sim: RaceSim in _sims:
		sim.dispose()
	_sims.clear()
	for query: CollisionQuery in _queries:
		query.dispose()
	_queries.clear()


# --- helpers ----------------------------------------------------------------------------------------------------------

## A new checked CollisionQuery over the shared track data (one per run).
func _query() -> CollisionQuery:
	var checked: CollisionBootCheck.CheckedQuery = CollisionBootCheck.checked_query(_fixture.data, _surfaces, _walls, PROBE_MAX_DROP)
	assert_str(checked.problem).is_empty()
	_queries.append(checked.query)
	return checked.query


## A RaceSim with bodies for [param roles]: the cart for every slot (a remote slot's entry is its contact shape).
func _make(roles: PackedInt32Array) -> RaceSim:
	var vehicles: Array = []
	for _role: int in roles:
		vehicles.append(_vehicle)
	var sim: RaceSim = RaceSim.create({
		"schema_version": RaceLayout.SETUP_SCHEMA_VERSION, "slot_count": roles.size(), "slot_roles": roles,
		"seeds": PackedInt64Array([SEED]), "event_capacity": EVENT_CAPACITY,
		"slot_vehicles": vehicles, "config": KartDataLoader.load_config().pack_native(), "surfaces": _surfaces.pack_native(),
		"walls": _walls.pack_native(), "query": _query(),
	})
	assert_object(sim).is_not_null()
	_sims.append(sim)
	return sim


## PLACE_STRIDE floats (position, basis columns) of a kart on the road at arc [param s], lane [param lateral], heading along +s
## ([param reverse] false) or -s, lifted onto the platform disc when it stands over it.
func _pose(s: float, lateral: float, reverse: bool) -> PackedFloat32Array:
	_fixture.frame_at(s, lateral, _frame)
	_fixture.frame_at(s + 1.0, lateral, _frame2)
	var up: Vector3 = _frame[2]
	var chord: Vector3 = _frame2[0] - _frame[0]
	var heading: Vector3 = (chord - up * chord.dot(up)).normalized() * (-1.0 if reverse else 1.0)
	var basis: Basis = Basis(up.cross(-heading), up, -heading)
	var p: Vector3 = _frame[0]
	if is_equal_approx(s, START_S) and absf(lateral - DISC_LATERAL) < Fixture.DISC_RADIUS:
		p += up * Fixture.DISC_LIFT
	return PackedFloat32Array([p.x, p.y, p.z, basis.x.x, basis.x.y, basis.x.z, basis.y.x, basis.y.y, basis.y.z, basis.z.x, basis.z.y, basis.z.z])


func _lane(slot: int) -> float:
	return LANE_FIRST + LANE_STEP * float(slot)


## The scripted driver row values of kart [param slot] at [param tick] written at [param base] of [param rows].
func _write_row(rows: PackedFloat32Array, base: int, slot: int, tick: int) -> void:
	@warning_ignore("integer_division")
	var steer_index: int = (tick / STEER_HOLD + slot) % STEER_PATTERN.size()
	rows[base + RaceLayout.DRIVER_STEER] = 0.0 if slot % STRAIGHT_EVERY == STRAIGHT_PHASE else STEER_PATTERN[steer_index]
	var pushing: bool = tick % THROTTLE_PERIOD < THROTTLE_TICKS
	rows[base + RaceLayout.DRIVER_THROTTLE] = 1.0 if pushing else 0.0
	rows[base + RaceLayout.DRIVER_BRAKE] = COAST_BRAKE if (not pushing and slot % 2 == 1) else 0.0
	@warning_ignore("integer_division")
	rows[base + RaceLayout.DRIVER_DRIFT] = 1.0 if (slot % DRIFT_EVERY == 0 and (tick / DRIFT_HOLD) % 2 == 1) else 0.0


## Driver rows of every LOCAL slot in slot order; slots in [param idle] get an all-zero row.
func _rows(sim: RaceSim, tick: int, idle: Array[int] = []) -> PackedFloat32Array:
	var roles: PackedInt32Array = sim.slot_roles()
	var rows: PackedFloat32Array = PackedFloat32Array()
	rows.resize(sim.local_slot_count() * RaceLayout.DRIVER_STRIDE)
	rows.fill(0.0)
	var next: int = 0
	for slot in roles.size():
		if roles[slot] != RaceLayout.ROLE_LOCAL:
			continue
		if not idle.has(slot):
			_write_row(rows, next * RaceLayout.DRIVER_STRIDE, slot, tick)
		next += 1
	return rows


## Appends the published snapshot bytes and this tick's event rows to [param stream], and notes every non-finite snapshot float
## of tick [param tick] (see _assert_finite).
func _record(sim: RaceSim, stream: PackedByteArray, tick: int) -> void:
	var snaps: PackedFloat32Array = sim.snapshots()
	for k in snaps.size():
		if not is_finite(snaps[k]):
			_non_finite_count += 1
			if _non_finite.size() < MAX_NON_FINITE_NOTES:
				@warning_ignore("integer_division")
				var slot: int = k / RaceLayout.SNAP_STRIDE
				_non_finite.append("tick %d slot %d field %d = %f" % [tick, slot, k % RaceLayout.SNAP_STRIDE, snaps[k]])
	stream.append_array(snaps.to_byte_array())
	var count: int = sim.event_count()
	var heads: PackedInt32Array = sim.event_headers().slice(0, count * RaceLayout.EVENT_HEADER_STRIDE)
	stream.append_array(heads.to_byte_array())
	var payload: PackedFloat32Array = sim.event_payload()
	for row in count:
		var off: int = heads[row * RaceLayout.EVENT_HEADER_STRIDE + RaceLayout.EVENT_PAYLOAD_OFFSET]
		var n: int = RaceLayout.payload_floats(heads[row * RaceLayout.EVENT_HEADER_STRIDE + RaceLayout.EVENT_KIND])
		stream.append_array(payload.slice(off, off + n).to_byte_array())


## One full tick.
func _tick(sim: RaceSim, tick: int, rows: PackedFloat32Array, heads: PackedInt32Array, payload: PackedFloat32Array,
		remote: PackedFloat32Array, mask: int) -> void:
	sim.begin_tick(tick)
	sim.apply_events(heads, payload)
	sim.step_drive(rows)
	sim.step_bodies()
	sim.set_remote(remote, mask)
	sim.step_contact()
	sim.step_progress_items_hazards()
	sim.end_tick()


## Offline: 12 local karts side by side at START_S (contact from the first tick, outer lanes off-road, kart 1 to 4 near or on
## the disc, the middle lanes over the ramp). Returns the stream. [param probe] (debug DLL only) reads every tick's bodies and drives.
func _run_offline(probe: FeatureProbe = null) -> PackedByteArray:
	var roles: PackedInt32Array = PackedInt32Array()
	for i in KARTS:
		roles.append(RaceLayout.ROLE_LOCAL)
	var sim: RaceSim = _make(roles)
	for i in KARTS:
		sim.place(i, _pose(START_S, _lane(i), false))
	var stream: PackedByteArray = PackedByteArray()
	for tick in RUN_TICKS:
		_tick(sim, tick, _rows(sim, tick), PackedInt32Array(), PackedFloat32Array(), PackedFloat32Array(), 0)
		_record(sim, stream, tick)
		if probe != null:
			probe.read(sim, KARTS)
	return stream


## Host-bot: slot 0 local, slots 1-11 bots parked on their lanes (bots have no decisions before story 054); the local kart
## starts BOT_GAP m behind bot 1 on its lane and drives into the pack.
func _run_host_bots() -> PackedByteArray:
	var roles: PackedInt32Array = PackedInt32Array([RaceLayout.ROLE_LOCAL])
	for i in KARTS - 1:
		roles.append(RaceLayout.ROLE_BOT)
	var sim: RaceSim = _make(roles)
	sim.place(0, _pose(START_S - BOT_GAP, _lane(1), false))
	for i in range(1, KARTS):
		sim.place(i, _pose(START_S, _lane(i), false))
	var stream: PackedByteArray = PackedByteArray()
	for tick in RUN_TICKS:
		_tick(sim, tick, _rows(sim, tick), PackedInt32Array(), PackedFloat32Array(), PackedFloat32Array(), 0)
		_record(sim, stream, tick)
	return stream


## The remote kart's set_remote row: REMOTE_AHEAD m ahead of kart 0 on its lane, facing back, moving towards it.
func _remote_row() -> PackedFloat32Array:
	var pose: PackedFloat32Array = _pose(START_S + REMOTE_AHEAD, _lane(0), true)
	var heading: Vector3 = -Vector3(pose[9], pose[10], pose[11])
	var v: Vector3 = heading * REMOTE_SPEED
	var row: PackedFloat32Array = pose.duplicate()
	row.append_array(PackedFloat32Array([v.x, v.y, v.z, REMOTE_SPEED]))
	return row


## Host with a remote kart: slot 1 is REMOTE (contact shape, contact-eligible), every other slot local and placed as offline.
## Returns the record a client replays.
func _run_host_remote() -> HostRecord:
	var roles: PackedInt32Array = PackedInt32Array()
	for i in KARTS:
		roles.append(RaceLayout.ROLE_REMOTE if i == 1 else RaceLayout.ROLE_LOCAL)
	var sim: RaceSim = _make(roles)
	for i in KARTS:
		if i != 1:
			sim.place(i, _pose(START_S, _lane(i), false))
	var remote: PackedFloat32Array = _remote_row()
	var record: HostRecord = HostRecord.new()
	for tick in RUN_TICKS:
		_tick(sim, tick, _rows(sim, tick), PackedInt32Array(), PackedFloat32Array(), remote, 1 << 1)
		_record(sim, record.stream, tick)
		var heads: PackedInt32Array = sim.event_headers()
		var payload: PackedFloat32Array = sim.event_payload()
		for row in sim.event_count():
			var h: int = row * RaceLayout.EVENT_HEADER_STRIDE
			if heads[h + RaceLayout.EVENT_KIND] == RaceLayout.EVENT_KIND_KNOCK:
				var off: int = heads[h + RaceLayout.EVENT_PAYLOAD_OFFSET]
				record.events.append(KnockRow.new(tick, heads[h + RaceLayout.EVENT_SLOT], payload.slice(off, off + RaceLayout.EVENT_PAYLOAD_KNOCK)))
		record.kart0.append_array(sim.snapshots().slice(0, RaceLayout.REMOTE_STRIDE))
	return record


## Client: slot 0 is REMOTE (the host's kart 0, fed from the host's recorded snapshot row of tick T - REMOTE_DELAY_TICKS), slot 1 is the client's own local kart
## standing where the host drew the remote kart, the other slots local as on the host. With [param replay] true the recorded
## KNOCK rows are applied at their ticks through apply_events (headers built field by field at the RaceLayout.EVENT_* indices).
func _run_client(record: HostRecord, replay: bool) -> ClientRun:
	var roles: PackedInt32Array = PackedInt32Array()
	for i in KARTS:
		roles.append(RaceLayout.ROLE_REMOTE if i == 0 else RaceLayout.ROLE_LOCAL)
	var sim: RaceSim = _make(roles)
	sim.place(1, _pose(START_S + REMOTE_AHEAD, _lane(0), true))
	for i in range(2, KARTS):
		sim.place(i, _pose(START_S, _lane(i), false))
	var by_tick: Dictionary[int, Array] = {}
	for e: KnockRow in record.events:
		if not by_tick.has(e.tick):
			by_tick[e.tick] = []
		by_tick[e.tick].append(e)
	var idle: Array[int] = [1]
	var run: ClientRun = ClientRun.new()
	var first_event_tick: int = -1 if record.events.is_empty() else record.events[0].tick
	for tick in RUN_TICKS:
		var heads: PackedInt32Array = PackedInt32Array()
		var payload: PackedFloat32Array = PackedFloat32Array()
		if replay and by_tick.has(tick):
			for e: KnockRow in by_tick[tick]:
				var h: int = heads.size()
				heads.resize(h + RaceLayout.EVENT_HEADER_STRIDE)
				heads[h + RaceLayout.EVENT_SLOT] = e.slot
				heads[h + RaceLayout.EVENT_KIND] = RaceLayout.EVENT_KIND_KNOCK
				heads[h + RaceLayout.EVENT_PAYLOAD_OFFSET] = payload.size()
				payload.append_array(e.payload)
				run.rows += 1
				run.first = tick if run.first < 0 else run.first
		var seen: int = maxi(tick - REMOTE_DELAY_TICKS, 0)
		var remote: PackedFloat32Array = record.kart0.slice(seen * RaceLayout.REMOTE_STRIDE, (seen + 1) * RaceLayout.REMOTE_STRIDE)
		_tick(sim, tick, _rows(sim, tick, idle), heads, payload, remote, 1 << 0)
		_record(sim, run.stream, tick)
		if tick == first_event_tick:
			run.knock = sim.snapshots()[RaceLayout.SNAP_STRIDE + RaceLayout.SNAP_KNOCK]
		run.bumped += 1 if (sim.snapshot_flags(1) & RaceLayout.SNAP_FLAG_BUMPED) != 0 else 0
	return run


func _sha(bytes: PackedByteArray) -> String:
	var ctx: HashingContext = HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(bytes)
	return ctx.finish().hex_encode()


## Asserts no recorded snapshot float of this test was NaN or infinite.
func _assert_finite(what: String) -> void:
	assert_int(_non_finite_count).override_failure_message("%s: %d non-finite snapshot floats, first: %s" % [what, _non_finite_count, ", ".join(_non_finite)]).is_equal(0)


## Asserts two streams are bit-identical (naming the first differing byte) and every snapshot float recorded so far is finite.
func _assert_identical(first: PackedByteArray, second: PackedByteArray, what: String) -> void:
	_assert_finite(what)
	var at: int = -1
	for k in mini(first.size(), second.size()):
		if first[k] != second[k]:
			at = k
			break
	assert_int(second.size()).override_failure_message("%s: stream sizes differ (%d vs %d)" % [what, first.size(), second.size()]).is_equal(first.size())
	assert_int(at).override_failure_message("%s: first differing byte %d (sha %s vs %s)" % [what, at, _sha(first), _sha(second)]).is_equal(-1)
	assert_str(_sha(second)).is_equal(_sha(first))


# --- AC-26: offline -------------------------------------------------------------------------------------------------------

func test_offline_runs_are_bit_identical() -> void:
	# Arrange / Act: two runs, each with its own RaceSim and CollisionQuery, the same scripted rows.
	var first: PackedByteArray = _run_offline()
	var second: PackedByteArray = _run_offline()
	# Assert (the hash is printed for the two-launch evidence: one Godot process per launch).
	print("OFFLINE_STREAM_SHA256 %s bytes=%d" % [_sha(first), first.size()])
	assert_int(first.size()).is_greater_equal(RUN_TICKS * KARTS * RaceLayout.SNAP_STRIDE * 4)
	_assert_identical(first, second, "offline")


func test_offline_run_exercises_every_feature() -> void:
	# Arrange / Act: one offline run, read back tick by tick.
	var stream: PackedByteArray = _run_offline()
	var tick_bytes: int = KARTS * RaceLayout.SNAP_STRIDE * 4
	var bumped: int = 0
	var airborne: int = 0
	var landed: int = 0
	var wall: int = 0
	var offroad: int = 0
	var moving: int = 0
	var offset: int = 0
	for tick in RUN_TICKS:
		var snaps: PackedFloat32Array = stream.slice(offset, offset + tick_bytes).to_float32_array()
		for i in KARTS:
			var b: int = i * RaceLayout.SNAP_STRIDE
			var ev: int = int(snaps[b + RaceLayout.SNAP_EVENTS])
			bumped += 1 if (int(snaps[b + RaceLayout.SNAP_FLAGS]) & RaceLayout.SNAP_FLAG_BUMPED) != 0 else 0
			airborne += 1 if snaps[b + RaceLayout.SNAP_GROUNDED] == 0.0 else 0
			landed += 1 if (ev & KartBody.EV_LANDED) != 0 else 0
			wall += 1 if (ev & (KartBody.EV_WALL_TOUCH | KartBody.EV_WALL_IMPACT)) != 0 else 0
			var surface: int = int(snaps[b + RaceLayout.SNAP_SURFACE])
			offroad += 1 if surface == Fixture.SURF_GRASS or surface == Fixture.SURF_SAND else 0
			moving += 1 if snaps[b + RaceLayout.SNAP_SPEED] > 1.0 else 0
		offset += tick_bytes
	# Assert: offline runs emit no events (no remote kart), so the stream is exactly the snapshot bytes; contact, air and landing,
	# walls, off-road surfaces and driving all happened, so the equality of the other tests is not vacuous.
	assert_int(offset).is_equal(stream.size())
	_assert_finite("offline features")
	assert_int(bumped).override_failure_message("no bump in the offline run").is_greater(0)
	assert_int(airborne).override_failure_message("no airborne tick in the offline run").is_greater(0)
	assert_int(landed).override_failure_message("no landing in the offline run").is_greater(0)
	assert_int(wall).override_failure_message("no wall contact in the offline run").is_greater(0)
	assert_int(offroad).override_failure_message("no off-road tick in the offline run").is_greater(0)
	assert_int(moving).is_greater(RUN_TICKS)


func test_offline_run_rides_the_platform_and_drifts(do_skip := not ClassDB.class_has_method(&"RaceSim", &"debug_body"), skip_reason := "this DLL binds no debug_ seams (the release DLL)") -> void:
	# Arrange: the snapshot carries no support id and no drift state yet (TD-024), so the debug seams read them per tick.
	var probe: FeatureProbe = FeatureProbe.new()
	probe.disc_id = _disc_id
	probe.drift_every = DRIFT_EVERY
	# Act
	_run_offline(probe)
	# Assert: some kart stood on the spinning disc (its support is the disc mover) and some drift-holding kart drifted.
	var facts: String = "disc id %d: kart-ticks on the disc %d, drifting kart-ticks %d" % [_disc_id, probe.on_disc, probe.drifting]
	assert_int(_disc_id).is_greater(0)
	assert_int(probe.on_disc).override_failure_message("no kart was carried by the platform disc: " + facts).is_greater(0)
	assert_int(probe.drifting).override_failure_message("no drift-holding kart drifted: " + facts).is_greater(0)
	_assert_finite("offline probe")


func test_a_run_in_between_does_not_change_a_rerun() -> void:
	# Arrange / Act: offline, then a host-bot run and a host-remote run, then offline again.
	var first: PackedByteArray = _run_offline()
	_run_host_bots()
	_run_host_remote()
	var again: PackedByteArray = _run_offline()
	# Assert: no state carried from one RaceSim (or query) into the next.
	_assert_identical(first, again, "offline after other runs")


# --- AC-26: host with bots ------------------------------------------------------------------------------------------------

func test_host_with_bots_runs_are_bit_identical() -> void:
	# Arrange / Act
	var first: PackedByteArray = _run_host_bots()
	var second: PackedByteArray = _run_host_bots()
	# Assert: identical, and the local kart reached the pack (some kart was bumped: the bump is the check that the kart drove).
	_assert_identical(first, second, "host-bot")
	var bumped: bool = false
	var tick_bytes: int = KARTS * RaceLayout.SNAP_STRIDE * 4
	for tick in RUN_TICKS:
		var snaps: PackedFloat32Array = first.slice(tick * tick_bytes, (tick + 1) * tick_bytes).to_float32_array()
		for i in KARTS:
			bumped = bumped or (int(snaps[i * RaceLayout.SNAP_STRIDE + RaceLayout.SNAP_FLAGS]) & RaceLayout.SNAP_FLAG_BUMPED) != 0
	assert_bool(bumped).override_failure_message("the local kart never bumped a bot").is_true()


# --- AC-26: remote events -------------------------------------------------------------------------------------------------

func test_host_with_a_remote_kart_runs_are_bit_identical() -> void:
	# Arrange / Act
	var first: HostRecord = _run_host_remote()
	var second: HostRecord = _run_host_remote()
	# Assert: identical streams (events included), and the host emitted KNOCK rows for its remote victim.
	_assert_identical(first.stream, second.stream, "host with a remote kart")
	assert_int(first.events.size()).override_failure_message("the host emitted no KNOCK row").is_greater(0)
	for e: KnockRow in first.events:
		assert_int(e.slot).is_equal(1)


func test_client_replaying_recorded_remote_events_is_bit_identical() -> void:
	# Arrange: one host run is the recording (its KNOCK rows and kart 0's pose per tick).
	var record: HostRecord = _run_host_remote()
	assert_int(record.events.size()).is_greater(0)
	# Act: the client replays the recording twice.
	var first: ClientRun = _run_client(record, true)
	var second: ClientRun = _run_client(record, true)
	# Assert: every recorded row was replayed, and the two replays are identical.
	assert_int(first.rows).is_equal(record.events.size())
	_assert_identical(first.stream, second.stream, "client replaying recorded remote events")


func test_replayed_events_change_the_client_stream() -> void:
	# Arrange
	var record: HostRecord = _run_host_remote()
	# Act: the same client with and without the recorded KNOCK rows.
	var with_events: ClientRun = _run_client(record, true)
	var without: ClientRun = _run_client(record, false)
	# Assert: the replayed rows act on the stream (the replay test compares a stream the events shaped): the victim carries a
	# different knock at the first recorded event's tick than it does without the rows.
	var facts: String = "rows %d first tick %d knock with %f without %f bumped ticks with %d without %d" % [with_events.rows,
			with_events.first, with_events.knock, without.knock, with_events.bumped, without.bumped]
	_assert_finite("client with and without replayed rows")
	assert_int(with_events.rows).override_failure_message(facts).is_greater(0)
	assert_float(with_events.knock).override_failure_message(facts).is_not_equal(without.knock)
	assert_bool(with_events.stream == without.stream).override_failure_message("the recorded KNOCK rows changed nothing: " + facts).is_false()
