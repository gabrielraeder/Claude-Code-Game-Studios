extends GdUnitTestSuite
## Core-rebuild story 024 (Kart Physics AC-26; ADR-0003 Validation Criteria "determinism"; ADR-0007 section 4): two runs with the
## same inputs give bit-identical KartSnapshot streams on one machine, for the three input kinds the criterion names:
##   offline     test_offline_runs_are_bit_identical (12 local karts, every feature: contact, surfaces, walls, air, a platform)
##   host-bot    test_host_with_bots_runs_are_bit_identical (1 local kart driving into 11 parked bots)
##   remote      test_host_with_a_remote_kart_runs_are_bit_identical (the host emits KNOCK rows for its remote victim) and
##               test_client_replaying_recorded_remote_events_is_bit_identical (those KNOCK rows and the host's kart pose,
##               recorded, replayed at their ticks on a client whose local kart is the victim)
## and the checks that keep the comparison honest: test_offline_run_exercises_every_feature (the stream is not trivial),
## test_replayed_events_change_the_client_stream (the replayed rows act), test_a_run_in_between_does_not_change_a_rerun
## (no state leaks from one RaceSim into the next).
## The stream of a run is, per tick, the bytes of snapshots() then the event rows of that tick (headers and payload); "bit
## identical" compares the bytes (PackedFloat32Array == would call -0.0 and 0.0 equal and NaN unequal). Every run builds its own
## CollisionQuery from the same track data. The track is the story 007 bench mesh (tools/bench_track_fixture.gd: banked figure
## eight, grass and sand strips, walls, the trick ramp) with one spinning platform disc (story 024's add_platform_discs).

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

var _fixture: RefCounted = null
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
	_fixture.add_platform_discs(PackedFloat32Array([START_S]), DISC_LATERAL)
	_surfaces = SurfaceSet.load_checked(SurfaceSet.CORE_PATH)
	_walls = WallAttrSet.load_checked(WallAttrSet.CORE_PATH)
	_vehicle = KartDataLoader.load_vehicle(KartDataLoader.CART_PATH).pack_native()
	_frame.resize(4)
	_frame2.resize(4)


func after() -> void:
	_fixture = null
	_surfaces = null
	_walls = null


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


## Appends the published snapshot bytes and this tick's event rows to [param stream].
func _record(sim: RaceSim, stream: PackedByteArray) -> void:
	stream.append_array(sim.snapshots().to_byte_array())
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
## the disc, the middle lanes over the ramp). Returns the stream.
func _run_offline() -> PackedByteArray:
	var roles: PackedInt32Array = PackedInt32Array()
	for i in KARTS:
		roles.append(RaceLayout.ROLE_LOCAL)
	var sim: RaceSim = _make(roles)
	for i in KARTS:
		sim.place(i, _pose(START_S, _lane(i), false))
	var stream: PackedByteArray = PackedByteArray()
	for tick in RUN_TICKS:
		_tick(sim, tick, _rows(sim, tick), PackedInt32Array(), PackedFloat32Array(), PackedFloat32Array(), 0)
		_record(sim, stream)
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
		_record(sim, stream)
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
## Returns { "stream", "events" (Array of [tick, slot, payload]), "kart0" (PackedFloat32Array, REMOTE_STRIDE floats of slot 0's
## snapshot per tick) }: the record a client replays.
func _run_host_remote() -> Dictionary:
	var roles: PackedInt32Array = PackedInt32Array()
	for i in KARTS:
		roles.append(RaceLayout.ROLE_REMOTE if i == 1 else RaceLayout.ROLE_LOCAL)
	var sim: RaceSim = _make(roles)
	for i in KARTS:
		if i != 1:
			sim.place(i, _pose(START_S, _lane(i), false))
	var remote: PackedFloat32Array = _remote_row()
	var stream: PackedByteArray = PackedByteArray()
	var events: Array = []
	var kart0: PackedFloat32Array = PackedFloat32Array()
	for tick in RUN_TICKS:
		_tick(sim, tick, _rows(sim, tick), PackedInt32Array(), PackedFloat32Array(), remote, 1 << 1)
		_record(sim, stream)
		var heads: PackedInt32Array = sim.event_headers()
		var payload: PackedFloat32Array = sim.event_payload()
		for row in sim.event_count():
			var h: int = row * RaceLayout.EVENT_HEADER_STRIDE
			if heads[h + RaceLayout.EVENT_KIND] == RaceLayout.EVENT_KIND_KNOCK:
				var off: int = heads[h + RaceLayout.EVENT_PAYLOAD_OFFSET]
				events.append([tick, heads[h + RaceLayout.EVENT_SLOT], payload.slice(off, off + RaceLayout.EVENT_PAYLOAD_KNOCK)])
		kart0.append_array(sim.snapshots().slice(0, RaceLayout.REMOTE_STRIDE))
	return {"stream": stream, "events": events, "kart0": kart0}


## Client: slot 0 is REMOTE (the host's kart 0, fed from the host's recorded snapshot row of tick T - REMOTE_DELAY_TICKS), slot 1 is the client's own local kart
## standing where the host drew the remote kart, the other slots local as on the host. With [param replay] true the recorded
## KNOCK rows are applied at their ticks through apply_events. Returns { "stream", "rows" (replayed rows), "first" (tick of the
## first replayed row, -1 when none), "knock" (slot 1's SNAP_KNOCK after the first recorded event's tick), "bumped" (slot 1 ticks
## with SNAP_FLAG_BUMPED) }.
func _run_client(record: Dictionary, replay: bool) -> Dictionary:
	var roles: PackedInt32Array = PackedInt32Array()
	for i in KARTS:
		roles.append(RaceLayout.ROLE_REMOTE if i == 0 else RaceLayout.ROLE_LOCAL)
	var sim: RaceSim = _make(roles)
	sim.place(1, _pose(START_S + REMOTE_AHEAD, _lane(0), true))
	for i in range(2, KARTS):
		sim.place(i, _pose(START_S, _lane(i), false))
	var by_tick: Dictionary = {}
	for e: Array in record["events"]:
		if not by_tick.has(e[0]):
			by_tick[e[0]] = []
		by_tick[e[0]].append(e)
	var kart0: PackedFloat32Array = record["kart0"]
	var idle: Array[int] = [1]
	var stream: PackedByteArray = PackedByteArray()
	var replayed: int = 0
	var first: int = -1
	var knock: float = 0.0
	var bumped: int = 0
	var events: Array = record["events"]
	var first_event_tick: int = -1 if events.is_empty() else events[0][0]
	for tick in RUN_TICKS:
		var heads: PackedInt32Array = PackedInt32Array()
		var payload: PackedFloat32Array = PackedFloat32Array()
		if replay and by_tick.has(tick):
			for e: Array in by_tick[tick]:
				heads.append_array(PackedInt32Array([e[1], RaceLayout.EVENT_KIND_KNOCK, payload.size()]))
				payload.append_array(e[2])
				replayed += 1
				first = tick if first < 0 else first
		var seen: int = maxi(tick - REMOTE_DELAY_TICKS, 0)
		var remote: PackedFloat32Array = kart0.slice(seen * RaceLayout.REMOTE_STRIDE, (seen + 1) * RaceLayout.REMOTE_STRIDE)
		_tick(sim, tick, _rows(sim, tick, idle), heads, payload, remote, 1 << 0)
		_record(sim, stream)
		if tick == first_event_tick:
			knock = sim.snapshots()[RaceLayout.SNAP_STRIDE + RaceLayout.SNAP_KNOCK]
		bumped += 1 if (sim.snapshot_flags(1) & RaceLayout.SNAP_FLAG_BUMPED) != 0 else 0
	return {"stream": stream, "rows": replayed, "first": first, "knock": knock, "bumped": bumped}


func _sha(bytes: PackedByteArray) -> String:
	var ctx: HashingContext = HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(bytes)
	return ctx.finish().hex_encode()


## Asserts two streams are bit-identical, naming the first differing byte's tick and slot.
func _assert_identical(first: PackedByteArray, second: PackedByteArray, what: String) -> void:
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
	# Assert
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
	assert_int(bumped).override_failure_message("no bump in the offline run").is_greater(0)
	assert_int(airborne).override_failure_message("no airborne tick in the offline run").is_greater(0)
	assert_int(landed).override_failure_message("no landing in the offline run").is_greater(0)
	assert_int(wall).override_failure_message("no wall contact in the offline run").is_greater(0)
	assert_int(offroad).override_failure_message("no off-road tick in the offline run").is_greater(0)
	assert_int(moving).is_greater(RUN_TICKS)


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
	# Assert: identical, and the local kart reached the pack (some kart was bumped).
	_assert_identical(first, second, "host-bot")
	var last: PackedFloat32Array = first.slice(first.size() - KARTS * RaceLayout.SNAP_STRIDE * 4).to_float32_array()
	assert_float(last[RaceLayout.SNAP_SPEED]).is_not_equal(0.0)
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
	var first: Dictionary = _run_host_remote()
	var second: Dictionary = _run_host_remote()
	# Assert: identical streams (events included), and the host emitted KNOCK rows for its remote victim.
	_assert_identical(first["stream"], second["stream"], "host with a remote kart")
	assert_int((first["events"] as Array).size()).override_failure_message("the host emitted no KNOCK row").is_greater(0)
	for e: Array in first["events"]:
		assert_int(e[1]).is_equal(1)


func test_client_replaying_recorded_remote_events_is_bit_identical() -> void:
	# Arrange: one host run is the recording (its KNOCK rows and kart 0's pose per tick).
	var record: Dictionary = _run_host_remote()
	assert_int((record["events"] as Array).size()).is_greater(0)
	# Act: the client replays the recording twice.
	var first: Dictionary = _run_client(record, true)
	var second: Dictionary = _run_client(record, true)
	# Assert: every recorded row was replayed, and the two replays are identical.
	assert_int(first["rows"]).is_equal((record["events"] as Array).size())
	_assert_identical(first["stream"], second["stream"], "client replaying recorded remote events")


func test_replayed_events_change_the_client_stream() -> void:
	# Arrange
	var record: Dictionary = _run_host_remote()
	# Act: the same client with and without the recorded KNOCK rows.
	var with_events: Dictionary = _run_client(record, true)
	var without: Dictionary = _run_client(record, false)
	# Assert: the replayed rows act on the stream (the replay test compares a stream the events shaped): the victim carries a
	# different knock at the first recorded event's tick than it does without the rows.
	var facts: String = "rows %d first tick %d knock with %f without %f bumped ticks with %d without %d" % [with_events["rows"],
			with_events["first"], with_events["knock"], without["knock"], with_events["bumped"], without["bumped"]]
	assert_int(with_events["rows"]).override_failure_message(facts).is_greater(0)
	assert_float(with_events["knock"]).override_failure_message(facts).is_not_equal(without["knock"])
	assert_bool(with_events["stream"] == without["stream"]).override_failure_message("the recorded KNOCK rows changed nothing: " + facts).is_false()
