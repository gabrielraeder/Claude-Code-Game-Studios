extends SceneTree
## Core-rebuild story 070 AC2 (driven-tick exposure): MEASUREMENT RUNNER, not a gdUnit suite. Drives RaceMain on Castle
## Circuit (package), Dungeon Depths (story-034 generator bake) and the test track (package) with the story 051 autopilot
## (tests/integration/race/race_autopilot.gd) and, every tick, reads each slot's ground rays through the debug-DLL seam
## `RaceSim.debug_probe_rays(slot)` (the exact origins KartBody::cast_rays cast) and compares the kart's own single-ray
## result with the five-cast reference of ADR-0005 I16 (`diff_rays` of tools/probe_edge_sweep.gd). It lives under tests/
## because it names a debug_ seam (tools/core_greps.sh: debug_ seams are named only under tests/ and native/).
## Observations only: it prints what it saw, never a verdict.
##
## Runs, in this order, per track: war_bike and armored_cart alone (slot 0 local, 1 slot), then a 12-slot race of each
## vehicle with every slot autopiloted (bots produce no driving until story 054: RaceSim's bot hook is empty, so the
## 12-kart race is the 12-slot autopilot race). Each run drives until every slot reaches lap LAPS + 1 (LAPS laps after
## the start-line crossing) or MAX_TICKS. Dungeon Depths has no package (story 061) and no autopilot PROFILES entry: it
## is built from the generator bake into a LoadedTrack here, and driven on test_track's gains (a stand-in, reported).
##
## Run (debug DLL; the Castle package built):
##   godot --headless --path . -s res://tests/integration/collision/ground_probe_drive_record.gd -- --out=PATH.txt
##       [--tracks=castle_circuit,dungeon_depths,test_track] [--record=0]
## --record=0 drives the same runs without the recorder's casts (the SIMHASH lines must equal the recorded run's: the
## recorder does not change the simulation). Output lines: INFO, HIT (each differing probe, capped at LINE_CAP per run; the
## counts are complete), RESPAWN (each respawn, with the slot's last MISS tick), RUN (per run counts), SIMHASH (sha256 of
## every tick's snapshots), FIRST_CHANGED (the first MISS or DIFF), FIRST_TAKEOFF (the first one on a tick the slot left
## the ground), END. Without the recorder (--record=0) only RUN, SIMHASH and RESPAWN carry data.

const _Sweep = preload("res://tools/probe_edge_sweep.gd")
const _Autopilot = preload("res://tests/integration/race/race_autopilot.gd")
const _Bake = preload("res://tools/legacy_test_bake.gd")
const _Limits = preload("res://src/pipeline/track_import_limits.gd")

const DEFAULT_TRACKS: PackedStringArray = ["castle_circuit", "dungeon_depths", "test_track"]
const SEED: int = 70
const LAPS: int = 3
## Tick bound of one run (about 8.3 min of race time at 60 Hz).
const MAX_TICKS: int = 30000
## Grid of the race runs; the launch stagger (ticks) between slots so 12 karts do not all turn in side by side.
const GRID: int = 12
const LAUNCH_STAGGER: int = 30
## DIFF threshold (m): ten times the I16 offset, above the reference's own lift on any slope below 84 degrees.
const DIFF_EPS: float = 0.01
## Differing-probe lines printed per run (counts stay complete).
const LINE_CAP: int = 100
const DUNGEON_DOC: String = "res://build/legacy_tracks/dungeon_depths.json"
const NET_PATH: String = "res://assets/data/core/net_config.tres"
## Respawn count's index in debug_respawn_state (state, out_ticks, immunity_ticks, air_ticks, wrapped, respawn_count, repeat).
const RESPAWN_COUNT: int = 5

var _lines: PackedStringArray = PackedStringArray()


func _say(s: String) -> void:
	_lines.append(s)
	print(s)


func _initialize() -> void:
	var out_path: String = ""
	var tracks: PackedStringArray = DEFAULT_TRACKS
	var record: bool = true
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_path = a.substr(6)
		elif a.begins_with("--tracks="):
			tracks = a.substr(9).split(",")
		elif a == "--record=0":
			record = false
	var problems: int = 0
	if not ClassDB.class_has_method(&"RaceSim", &"debug_probe_rays"):
		_say("END problems=1 (this DLL binds no RaceSim.debug_probe_rays: run on the debug DLL)")
		problems = 1
	else:
		var limits: _Limits = load(_Limits.CORE_PATH) as _Limits
		var bike: VehicleStats = KartDataLoader.load_vehicle(KartDataLoader.BIKE_PATH)
		var cart: VehicleStats = KartDataLoader.load_vehicle(KartDataLoader.CART_PATH)
		var off: float = limits.i16_cast_offset_m
		var step: float = minf(bike.probe_lift, cart.probe_lift)
		_say("INFO runner=ground_probe_drive_record record=%s seed=%d laps=%d max_ticks=%d grid=%d launch_stagger=%d i16_cast_offset_m=%s max_step_up=%s diff_eps=%s" % [
				record, SEED, LAPS, MAX_TICKS, GRID, LAUNCH_STAGGER, off, step, DIFF_EPS])
		for track in tracks:
			for vehicle: Array in [["war_bike", KartDataLoader.BIKE_PATH], ["armored_cart", KartDataLoader.CART_PATH]]:
				for slots in [1, GRID]:
					problems += _run(StringName(track), vehicle[0], vehicle[1], slots, record, off, step)
		_say("END problems=%d" % problems)
	if not out_path.is_empty():
		var f := FileAccess.open(out_path, FileAccess.WRITE)
		f.store_string("\n".join(_lines) + "\n")
		f.close()
	quit(1 if problems > 0 else 0)


## Builds the race on [param track]: the package through RaceMain.setup_race, or Dungeon Depths from the generator bake
## through RaceMain's own setup steps. "" or the problem.
func _setup(race: RaceMain, track: StringName, roles: PackedInt32Array, vpath: String) -> String:
	if track != &"dungeon_depths":
		return race.setup_race(track, false, roles, SEED, vpath)
	var surfaces: SurfaceSet = SurfaceSet.load_checked(SurfaceSet.CORE_PATH)
	var walls: WallAttrSet = WallAttrSet.load_checked(WallAttrSet.CORE_PATH)
	var doc: Dictionary = _Bake.load_doc(DUNGEON_DOC)
	if doc.is_empty():
		return "generator doc %s missing" % DUNGEON_DOC
	var baked: _Bake.BakeResult = _Bake.bake_doc(doc, surfaces, walls)
	var checked: CollisionBootCheck.CheckedQuery = CollisionBootCheck.checked_query(baked.data, surfaces, walls, _Bake.PROBE_MAX_DROP)
	if checked.query == null:
		return "bake query: %s" % checked.problem
	var cb: _Bake.CourseBuild = _Bake.build_course(doc, baked, checked.query, surfaces, null, String(track))
	if cb.result == null or not cb.result.ok():
		checked.query.dispose()
		return "bake course: %s" % cb.problem
	var lt := LoadedTrack.new()
	lt.track_id = track
	lt.query = checked.query
	lt.collision = baked.data
	lt.course = cb.result.course
	race.track_id = track
	race.mirrored = false
	race.registry = KartRegistry.new(roles, SEED)
	race.loaded = lt
	if roles.size() > lt.course.grid_pose.size():
		return "%d slots but the bake course has %d grid poses" % [roles.size(), lt.course.grid_pose.size()]
	var problem: String = race._load_course_runtime()
	if problem.is_empty():
		problem = race._create_sim(roles, false, vpath, NET_PATH)
	if problem.is_empty():
		race._place_grid()
	return problem


## One run; prints RUN and its HIT lines. Returns 1 on a setup problem, else 0.
func _run(track: StringName, vname: String, vpath: String, slots: int, record: bool, off: float, step: float) -> int:
	var tag: String = "track=%s vehicle=%s slots=%d" % [track, vname, slots]
	var roles := PackedInt32Array()
	for i in slots:
		roles.append(RaceLayout.ROLE_LOCAL)
	var race := RaceMain.new()
	var problem: String = _setup(race, track, roles, vpath)
	var gains: Dictionary = _Autopilot.profile(track)
	var gains_from: StringName = track
	if gains.is_empty():
		gains = _Autopilot.profile(&"test_track")
		gains_from = &"test_track"
	if not problem.is_empty():
		_say("RUN %s problem=%s" % [tag, problem])
		race.dispose_race()
		race.free()
		return 1
	var pilot = _Autopilot.new(race.loaded.course, race.registry.slots_with_role(RaceLayout.ROLE_LOCAL), gains)
	for k in slots:
		pilot.launch_tick[k] = race.go_tick + k * LAUNCH_STAGGER
	race.input_source = pilot.fill.bind(race)
	var query: CollisionQuery = race.loaded.query
	var cursor := QueryCursor.new()
	var hit := GroundHit.new()
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	var last_ray_tick := PackedInt64Array()
	var grounded := PackedByteArray()
	var respawns := PackedInt32Array()
	var max_lap := PackedInt32Array()
	for s in slots:
		last_ray_tick.append(-1)
		grounded.append(1)
		respawns.append(0)
		max_lap.append(race.sim.progress_lap(s))
	var counts: Dictionary = {"MISS": 0, "DIFF": 0, "RECAST": 0}
	var checked: int = 0
	var records: int = 0
	var printed: int = 0
	var first: String = ""
	var first_takeoff: String = ""
	var last_miss := PackedInt32Array()
	last_miss.resize(slots)
	last_miss.fill(-1)
	var respawn_lines: int = 0
	var tick: int = 0
	var target: int = LAPS + 1
	while tick < MAX_TICKS:
		race.run_tick(tick)
		ctx.update(race.sim.snapshots().to_byte_array())
		var done: bool = true
		for s in slots:
			var lap: int = race.sim.progress_lap(s)
			max_lap[s] = maxi(max_lap[s], lap)
			done = done and max_lap[s] >= target
			var body: KartBody = race.sim.debug_body(s)
			var now_grounded: int = 1 if body.is_grounded() else 0
			var rs: PackedInt32Array = race.sim.debug_respawn_state(s)
			var now_respawns: int = rs[RESPAWN_COUNT]
			if record:
				var rays: Dictionary = race.sim.debug_probe_rays(s)
				if not rays.is_empty() and bool(rays["fresh"]) and int(rays["tick"]) != last_ray_tick[s]:
					last_ray_tick[s] = rays["tick"]
					records += 1
					var out: Array = []
					checked += _Sweep.diff_rays(query, cursor, hit, tick, s, rays, off, step, DIFF_EPS, out)
					for e: Dictionary in out:
						counts[e["kind"]] += 1
						var line: String = "HIT %s tick=%d slot=%d probe=%d kind=%s origin=%s kart=%s recast=%s top=%s drop=%s grounded=%d->%d took_off=%s respawns=%d->%d ray_hits=%d fr_state=%d lap=%d" % [
								tag, tick, s, e["probe"], e["kind"], _Sweep.fmt(e["origin"]), _Sweep.fmt_h(e["kart"]),
								_Sweep.fmt_h(e["recast"]), _Sweep.fmt_h(e["top"]),
								"nohit" if is_nan(e["kart"]) else "%.5f" % (float(e["top"]) - float(e["kart"])),
								grounded[s], now_grounded, grounded[s] == 1 and now_grounded == 0, respawns[s], now_respawns,
								body.get_ray_hit_count(), rs[0], lap]
						if first.is_empty() and e["kind"] != "RECAST":
							first = line
						if e["kind"] == "MISS":
							last_miss[s] = tick
						if first_takeoff.is_empty() and e["kind"] != "RECAST" and grounded[s] == 1 and now_grounded == 0:
							first_takeoff = line
						if printed < LINE_CAP:
							_say(line)
							printed += 1
			if now_respawns != respawns[s]:
				respawn_lines += 1
				if respawn_lines <= LINE_CAP:
					_say("RESPAWN %s tick=%d slot=%d count=%d last_miss_tick=%d ticks_since_miss=%s" % [tag, tick, s, now_respawns,
							last_miss[s], "none" if last_miss[s] < 0 else str(tick - last_miss[s])])
			grounded[s] = now_grounded
			respawns[s] = now_respawns
		tick += 1
		if done:
			break
	var total_respawns: int = 0
	for s in slots:
		total_respawns += respawns[s]
	_say("RUN %s source=%s gains=%s ticks=%d laps_reached=%s all_laps=%s ray_records=%d probes_checked=%d miss=%d diff=%d recast=%d respawns=%d lines_printed=%d" % [
			tag, "generator bake" if track == &"dungeon_depths" else "package", gains_from, tick, max_lap,
			_all_reached(max_lap, target), records, checked, counts["MISS"], counts["DIFF"], counts["RECAST"], total_respawns, printed])
	_say("SIMHASH %s ticks=%d sha256=%s" % [tag, tick, ctx.finish().hex_encode()])
	_say("FIRST_CHANGED %s %s" % [tag, "none" if first.is_empty() else first])
	_say("FIRST_TAKEOFF %s %s" % [tag, "none" if first_takeoff.is_empty() else first_takeoff])
	race.input_source = Callable()
	race.dispose_race()
	race.free()
	return 0


static func _all_reached(max_lap: PackedInt32Array, target: int) -> bool:
	for l in max_lap:
		if l < target:
			return false
	return true
