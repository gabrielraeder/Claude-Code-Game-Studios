extends Node3D
## Debug drive scene, core-rebuild story 027 (checkpoint A1: the owner's drift and feel sign-off; Driving & Drift AC-X1,
## Kart Physics AC-X1, Track Collision AC-X1; ADR-0003, ADR-0002). DEBUG TOOL, not shipping: the shipping chase camera and
## the kart visuals are stories 058-059. Every number below is a named tool constant (tuning-values.md allows that in
## tools/); every gameplay value comes from the core data (VehicleStats, KartPhysicsConfig, SurfaceSet, WallAttrSet).
##
## What the owner drives is what parity measured: the native RaceSim (KartBody + DriveState per LOCAL slot, ADR-0003 /
## ADR-0007) over the generator-baked test mesh of tools/legacy_test_bake.gd, built the way
## tests/integration/parity/new_kart_adapter.gd builds it (Bake.load_doc + Bake.bake_doc, CollisionBootCheck.checked_query,
## KartDataLoader, RaceSim.create, the eight RaceSim stages in order). Two LOCAL slots: slot 0 is the player, slot 1 a
## scripted kart that follows the main road at BOT_THROTTLE (something to bump). The scene reads only RaceSim's published
## snapshot rows: the RaceSim test seams are forbidden in tools/ (tools/core_greps.sh, story 068), so unlike the parity
## adapter it injects nothing. RaceSim's start-logic and pad-test hooks are still stubs (stories 016-020, 031-032): no
## countdown (the karts start released) and boost pads do not boost yet. The snapshot has no drift state yet (TD-024), so
## the HUD shows how long drift is held and the boost seconds; the drift_t3 capture proves tier 3 from the release boost
## (SNAP_BOOST against VehicleStats.drift_boost_times). Moving colliders collide but are not drawn.
##
## Needs build/legacy_tracks/<track>.json (tools/legacy_track_export.gd). Launch (windowed):
##   godot --path . --windowed --resolution 1280x720 res://tools/drive_test/drive_test.tscn -- --track=castle_circuit --vehicle=cart
## Package mode (core-rebuild story 041): a pipeline track baked by --import (ADR-0005), loaded through TrackLoader
## (src/pipeline/track_loader.gd) instead of the extractor JSON; its main route is the CourseData main route:
##   ... -- --package=test_track [--vehicle=<vehicle>] [--capture=<shot> --out=<dir>]
## Capture mode (one screenshot, then quit; windowed, never headless):
##   ... -- --capture=<shot> --track=<track> --vehicle=<vehicle> [--out=<dir>]
##   shots: drift_t3, wall_impact, landing, drive (DRIVE_CAPTURE_TICKS of main-road following at full throttle),
##   surface:<kind> (a SurfaceSet kind: road, grass, boost_pad, ...). Every capture prints a TRACE line every
##   TRACE_EVERY_TICKS ticks.
## Controls: see CONTROLS_HELP (also drawn on screen).

const Bake := preload("res://tools/legacy_test_bake.gd")
const Adapter := preload("res://tests/integration/parity/new_kart_adapter.gd")
const PackageLoader := preload("res://src/pipeline/track_loader.gd")
const PackageTrack := preload("res://src/pipeline/loaded_track.gd")

## Extractor JSON folder (the same one the parity adapter reads).
const TRACK_DIR: String = "res://build/legacy_tracks"
## Tracks and vehicles this scene drives (the --track / --vehicle names).
const TRACKS: PackedStringArray = ["castle_circuit", "dungeon_depths"]
const VEHICLES: PackedStringArray = ["cart", "bike"]
## Capture shots (besides surface:<kind>).
const SHOTS: PackedStringArray = ["drift_t3", "wall_impact", "landing", "drive"]
const SURFACE_SHOT_PREFIX: String = "surface:"
## Default screenshot folder (story 027 evidence).
const DEFAULT_OUT: String = "res://production/qa/evidence/core-rebuild-story-027"
## Slot indexes and count: the player and the scripted kart.
const PLAYER: int = 0
const BOT: int = 1
const SLOT_COUNT: int = 2
## RaceSim seeds and event capacity (tool values; no system draws random numbers in these stages yet).
const SEEDS: PackedInt64Array = [27, 28]
const EVENT_CAPACITY: int = 16
## Spawn: distance along the main road (m), height over the road centre line (m), the scripted kart's lead (m).
const SPAWN_S: float = 0.0
const SPAWN_LIFT: float = 0.3
const BOT_AHEAD_M: float = 10.0
## In capture mode the scripted kart starts this far behind the player (m), out of the shot's way.
const BOT_CAPTURE_BEHIND_M: float = 40.0
## Scripted kart throttle and the pursuit lookahead (m) of every scripted driver.
const BOT_THROTTLE: float = 0.75
const LOOKAHEAD_M: float = 9.0
## Segments searched each side of the last nearest segment along a road (a full search when unknown).
const NEAREST_WINDOW: int = 24
## Follow camera: distance behind and height over the kart (m), look-at height (m), follow rate (1/s), field of view.
const CAM_DISTANCE: float = 6.5
const CAM_HEIGHT: float = 2.6
const CAM_LOOK_HEIGHT: float = 0.8
const CAM_FOLLOW_RATE: float = 6.0
const CAM_FOV: float = 70.0
## Surface shots stand the kart still, often beside a wall: the camera sits this high and this far back (m) to see over it.
const CAM_SURFACE_HEIGHT: float = 6.0
const CAM_SURFACE_DISTANCE: float = 5.0
## Placeholder kart boxes (m): body sizes, how far the box centre sits over the kart origin, and the nose marker.
const KART_SIZE_CART: Vector3 = Vector3(1.4, 0.7, 2.2)
const KART_SIZE_BIKE: Vector3 = Vector3(0.7, 0.9, 2.0)
const KART_MESH_LIFT: float = 0.45
const NOSE_SIZE: Vector3 = Vector3(0.35, 0.3, 0.5)
## Colours of the placeholder karts, the nose, the walls, the sky and the ambient light.
const PLAYER_COLOR: Color = Color(0.85, 0.2, 0.15)
const BOT_COLOR: Color = Color(0.2, 0.35, 0.9)
const NOSE_COLOR: Color = Color(1.0, 0.9, 0.2)
const WALL_COLOR: Color = Color(0.55, 0.5, 0.47)
const SKY_COLOR: Color = Color(0.55, 0.7, 0.9)
const AMBIENT_COLOR: Color = Color(0.6, 0.6, 0.65)
const AMBIENT_ENERGY: float = 0.35
## Debug colour of each ground surface kind (the core SurfaceSet carries no distinct colours; WALL_COLOR for an unknown id).
const KIND_COLORS: Dictionary = {
	&"road": Color(0.42, 0.4, 0.38), &"grass": Color(0.3, 0.62, 0.25), &"sand": Color(0.86, 0.76, 0.48),
	&"mud": Color(0.4, 0.27, 0.15), &"rubble": Color(0.33, 0.31, 0.36), &"shallows": Color(0.25, 0.5, 0.85),
	&"slick": Color(0.7, 0.9, 0.95), &"boost_pad": Color(1.0, 0.5, 0.05), &"trick_ramp": Color(0.6, 0.3, 0.75),
}
## Sun direction (degrees, pitch and yaw).
const SUN_ROTATION_DEG: Vector3 = Vector3(-55.0, -35.0, 0.0)
## Seconds an event (wall impact, landing, bump) stays on the HUD.
const EVENT_SHOW_S: float = 1.0
## HUD font size (px).
const HUD_FONT_SIZE: int = 18
## Capture scripts: ticks of road following before the shot's manoeuvre, the give-up tick, ticks between the trigger and
## the picture, the wall run's steer, the ramp run-up (m), the smallest airtime that counts as a landing (s), ticks a
## surface shot settles, the drift entry speed (share of max_speed), the bend that starts a drift (rad), the drift
## lookahead (m), the drop height when a track has no ramp (m) and the largest triangle a surface shot stands on (m2).
const CAPTURE_ACCEL_TICKS: int = 120
const CAPTURE_MAX_TICKS: int = 3600
## The drive shot (story 041): ticks of main-road following at full throttle before the picture (10 s at 60 Hz).
const DRIVE_CAPTURE_TICKS: int = 600
## Every capture prints a TRACE line (tick, speed, distance along the main road, position, surface) this often.
const TRACE_EVERY_TICKS: int = 60
const CAPTURE_DELAY_TICKS: int = 2
const WALL_STEER: float = 1.0
const RAMP_RUNUP_M: float = 45.0
const MIN_LAND_AIRTIME: float = 0.25
const SURFACE_SETTLE_TICKS: int = 30
const DRIFT_MIN_SPEED_FRAC: float = 0.6
const DRIFT_TURN_MIN: float = 0.12
const DRIFT_LOOKAHEAD_M: float = 22.0
const DROP_HEIGHT: float = 3.0
## Ticks the drift is held past the last tier time before the picture, and ticks after the release the boost is awaited.
const DRIFT_HOLD_MARGIN_TICKS: int = 20
const DRIFT_BOOST_WAIT_TICKS: int = 3
const MAX_PICK_AREA: float = 50.0
## Smallest |normal.y| of a triangle a surface shot stands on (a ramp's side and lip faces are trick_ramp too).
const MIN_PICK_UP: float = 0.7
## The most candidate triangles a surface shot looks at.
const PICK_CANDIDATES: int = 2000
## Exit codes of capture mode: bad arguments, shot not possible on this track, timed out, image not written.
const EXIT_ARGS: int = 2
const EXIT_NO_SHOT: int = 3
const EXIT_TIMEOUT: int = 4
const EXIT_SAVE: int = 5

## Runtime input actions (the project has no InputMap section): name -> keys, joypad buttons, joypad axis [axis, sign].
const ACTIONS: Dictionary = {
	&"dt_steer_left": {"keys": [KEY_LEFT, KEY_A], "buttons": [JOY_BUTTON_DPAD_LEFT], "axis": [JOY_AXIS_LEFT_X, -1.0]},
	&"dt_steer_right": {"keys": [KEY_RIGHT, KEY_D], "buttons": [JOY_BUTTON_DPAD_RIGHT], "axis": [JOY_AXIS_LEFT_X, 1.0]},
	&"dt_throttle": {"keys": [KEY_UP, KEY_W], "buttons": [JOY_BUTTON_A], "axis": [JOY_AXIS_TRIGGER_RIGHT, 1.0]},
	&"dt_brake": {"keys": [KEY_DOWN, KEY_S], "buttons": [JOY_BUTTON_B], "axis": [JOY_AXIS_TRIGGER_LEFT, 1.0]},
	&"dt_drift": {"keys": [KEY_SPACE, KEY_SHIFT], "buttons": [JOY_BUTTON_RIGHT_SHOULDER, JOY_BUTTON_LEFT_SHOULDER], "axis": []},
	&"dt_switch_vehicle": {"keys": [KEY_V], "buttons": [JOY_BUTTON_Y], "axis": []},
	&"dt_switch_track": {"keys": [KEY_T], "buttons": [JOY_BUTTON_BACK], "axis": []},
	&"dt_reset": {"keys": [KEY_R], "buttons": [JOY_BUTTON_X], "axis": []},
	&"dt_quit": {"keys": [KEY_ESCAPE], "buttons": [], "axis": []},
}
## Joypad axis deadzone of the runtime actions.
const AXIS_DEADZONE: float = 0.2
## On-screen controls line.
const CONTROLS_HELP: String = "W/Up or A/RT throttle | S/Down or B/LT brake | A/D, arrows or stick steer | Space/Shift or RB/LB drift | V or Y vehicle | T or Back track | R or X reset | Esc quit"

## When false, _ready does not read the command line or build a track (tests build it with start()).
var autostart: bool = true
## When true, _physics_process does not tick (tests call step_tick()).
var manual_step: bool = false
## When true (tests), the player kart follows the main road at full throttle instead of reading the input.
var autopilot: bool = false

var _track: String = ""
var _vehicle: String = ""
var _doc: Dictionary = {}
## Package mode (story 041): the loaded pipeline track (it owns _query), or null in the legacy-JSON mode.
var _loaded: PackageTrack = null
## True after start_package (package mode), false after start; set_vehicle rebuilds in the same mode.
var _package_mode: bool = false
var _surfaces: SurfaceSet
var _walls: WallAttrSet
var _baked_data: TrackCollisionData
var _query: CollisionQuery
var _sim: RaceSim
var _config: KartPhysicsConfig
var _stats: VehicleStats
var _main: RoadPath
var _paths: Dictionary = {}
var _kind_of_id: Dictionary = {}
var _air_ticks: PackedInt32Array = [0, 0]
var _last_air: PackedFloat32Array = [0.0, 0.0]
var _boost: PackedFloat32Array = [0.0, 0.0]
var _drift_held_ticks: int = 0
var _tick: int = 0
var _pos: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _basis: Array[Basis] = [Basis.IDENTITY, Basis.IDENTITY]
var _speed: PackedFloat32Array = [0.0, 0.0]
var _surface: PackedInt32Array = [0, 0]
var _events: PackedInt32Array = [0, 0]
var _flags: PackedInt32Array = [0, 0]
var _grounded: Array[bool] = [true, true]
var _hint: PackedInt32Array = [-1, -1]
var _track_node: Node3D
var _karts: Array[Node3D] = []
var _camera: Camera3D
var _hud: Label
var _event_text: String = ""
var _event_left: float = 0.0
# Capture state.
var _shot: String = ""
var _out_dir: String = DEFAULT_OUT
var _cap_path: RoadPath
var _cap_tick: int = 0
var _cap_trigger_tick: int = -1
var _cap_note: String = ""
var _drift_dir: float = 0.0
var _drift_release_tick: int = -1
var _held_image: Image
var _capturing: bool = false


## One road of the extractor document (x, z points, heights, cumulative distance), for spawning and scripted driving.
class RoadPath extends RefCounted:
	## Centre-line points (x, z), their heights and cumulative distance (m).
	var pts: PackedVector2Array = PackedVector2Array()
	var ys: PackedFloat64Array = PackedFloat64Array()
	var cum: PackedFloat64Array = PackedFloat64Array()
	## True for a loop; length is the loop length (m).
	var closed: bool = false
	var length: float = 0.0

	## The road of a pipeline track's CourseRoute (package mode, story 041): its samples, distances along them.
	static func from_route(route: CourseRoute) -> RoadPath:
		var r := RoadPath.new()
		var d: float = 0.0
		for i in route.pos.size():
			if i > 0:
				d += route.pos[i].distance_to(route.pos[i - 1])
			r.pts.append(Vector2(route.pos[i].x, route.pos[i].z))
			r.ys.append(route.pos[i].y)
			r.cum.append(d)
		r.closed = route.closed
		r.length = d + (route.pos[route.pos.size() - 1].distance_to(route.pos[0]) if route.closed and route.pos.size() > 1 else 0.0)
		return r

	## The road of one "paths" entry of the extractor JSON.
	static func from_doc(p: Dictionary) -> RoadPath:
		var r := RoadPath.new()
		var flat: Array = p["points"]
		for i in range(0, flat.size() - 1, 2):
			r.pts.append(Vector2(float(flat[i]), float(flat[i + 1])))
		r.ys = PackedFloat64Array(p["y"])
		r.cum = PackedFloat64Array(p["cumulative"])
		r.closed = bool(p["closed"])
		r.length = float(p["length"])
		return r

	func _seg_count() -> int:
		return pts.size() if closed else pts.size() - 1

	func _seg_end(i: int) -> float:
		return cum[i + 1] if i + 1 < cum.size() else length

	## Nearest centre-line point to [param pos] (3D distance, so stacked roads stay apart): x = distance along (m),
	## y = segment index. [param hint] >= 0 searches NEAREST_WINDOW segments around it, else every segment.
	func nearest(pos: Vector3, hint: int) -> Vector2:
		var n: int = _seg_count()
		var from: int = 0
		var count: int = n
		if hint >= 0 and n > 2 * NEAREST_WINDOW:
			from = hint - NEAREST_WINDOW
			count = 2 * NEAREST_WINDOW + 1
		var p2 := Vector2(pos.x, pos.z)
		var best: float = INF
		var best_s: float = 0.0
		var best_i: int = 0
		for k in count:
			var i: int = posmod(from + k, n) if closed else clampi(from + k, 0, n - 1)
			var j: int = (i + 1) % pts.size()
			var ab: Vector2 = pts[j] - pts[i]
			var l2: float = ab.length_squared()
			var t: float = 0.0 if l2 <= 0.0 else clampf((p2 - pts[i]).dot(ab) / l2, 0.0, 1.0)
			var dy: float = pos.y - lerpf(ys[i], ys[j], t)
			var d: float = p2.distance_squared_to(pts[i] + ab * t) + dy * dy
			if d < best:
				best = d
				best_s = cum[i] + t * (_seg_end(i) - cum[i])
				best_i = i
		return Vector2(best_s, best_i)

	## Centre-line point (x, height, z) at distance [param s] (wrapped on a loop, clamped otherwise).
	func point_at(s: float) -> Vector3:
		var i: int = _index_at(s)
		var j: int = (i + 1) % pts.size()
		var span: float = _seg_end(i) - cum[i]
		var t: float = 0.0 if span <= 0.0 else clampf((_wrap(s) - cum[i]) / span, 0.0, 1.0)
		var p: Vector2 = pts[i].lerp(pts[j], t)
		return Vector3(p.x, lerpf(ys[i], ys[j], t), p.y)

	## Unit direction (x, z) of travel at distance [param s].
	func dir_at(s: float) -> Vector2:
		var i: int = _index_at(s)
		return (pts[(i + 1) % pts.size()] - pts[i]).normalized()

	func _wrap(s: float) -> float:
		return fposmod(s, length) if closed and length > 0.0 else clampf(s, 0.0, length)

	func _index_at(s: float) -> int:
		return clampi(cum.bsearch(_wrap(s), true) - 1, 0, _seg_count() - 1)


## Parses the user arguments (after --). Returns {track, vehicle, shot, out, package, problem}; problem is "" when
## valid. An unknown argument, track, vehicle or shot is a problem, and so are an empty --package= and --package with
## --track (package mode ignores the legacy track, so the pair is ambiguous). The surface kind of surface:<kind> is
## checked against the SurfaceSet here and against the track at capture time.
static func parse_args(args: PackedStringArray) -> Dictionary:
	var out: Dictionary = {"track": TRACKS[0], "vehicle": VEHICLES[0], "shot": "", "out": DEFAULT_OUT, "package": "", "problem": ""}
	var track_given: bool = false
	var package_given: bool = false
	for a in args:
		if a.begins_with("--track="):
			out["track"] = a.substr("--track=".length())
			track_given = true
		elif a.begins_with("--vehicle="):
			out["vehicle"] = a.substr("--vehicle=".length())
		elif a.begins_with("--capture="):
			out["shot"] = a.substr("--capture=".length())
		elif a.begins_with("--package="):
			out["package"] = a.substr("--package=".length())
			package_given = true
		elif a.begins_with("--out="):
			out["out"] = a.substr("--out=".length())
		else:
			out["problem"] = "unknown argument %s" % a
			return out
	if package_given and out["package"] == "":
		out["problem"] = "package: --package= needs a track id"
		return out
	if package_given and track_given:
		out["problem"] = "--package and --track are exclusive (package mode loads a pipeline track, --track a legacy one)"
		return out
	if out["package"] != "":
		var id_problem: String = PackageLoader.track_id_problem(StringName(out["package"]))
		if not id_problem.is_empty():
			out["problem"] = "package: %s" % id_problem
			return out
	if not TRACKS.has(out["track"]):
		out["problem"] = "unknown track %s (one of %s)" % [out["track"], ", ".join(TRACKS)]
	elif not VEHICLES.has(out["vehicle"]):
		out["problem"] = "unknown vehicle %s (one of %s)" % [out["vehicle"], ", ".join(VEHICLES)]
	elif out["shot"] != "" and not is_known_shot(out["shot"]):
		out["problem"] = "unknown shot %s (one of %s, %s<kind>)" % [out["shot"], ", ".join(SHOTS), SURFACE_SHOT_PREFIX]
	return out


## True for a shot this scene can capture: one of SHOTS, or surface:<kind> with a kind of the core SurfaceSet.
static func is_known_shot(shot: String) -> bool:
	if SHOTS.has(shot):
		return true
	if not shot.begins_with(SURFACE_SHOT_PREFIX):
		return false
	var surfaces: SurfaceSet = SurfaceSet.load_checked(SurfaceSet.CORE_PATH)
	return surfaces != null and surfaces.type_of(StringName(shot.substr(SURFACE_SHOT_PREFIX.length()))) != null


func _ready() -> void:
	_ensure_actions()
	_build_scene_nodes()
	if not autostart:
		return
	var args: Dictionary = parse_args(OS.get_cmdline_user_args())
	if not String(args["problem"]).is_empty():
		_fail(EXIT_ARGS, args["problem"])
		return
	var problem: String = start(args["track"], args["vehicle"]) if args["package"] == "" else start_package(args["package"], args["vehicle"])
	if problem.is_empty() and args["shot"] != "":
		_out_dir = args["out"]
		problem = begin_capture(args["shot"])
		if not problem.is_empty():
			_fail(EXIT_NO_SHOT, problem)
			return
	if not problem.is_empty():
		_fail(EXIT_ARGS, problem)


## Loads [param track] (baked once per track) and builds the race for [param vehicle]: "" or the problem.
func start(track: String, vehicle: String) -> String:
	if not TRACKS.has(track):
		return "unknown track %s" % track
	if Adapter.vehicle_path(vehicle) == "":
		return "unknown vehicle %s" % vehicle
	if track != _track or _query == null or _package_mode:
		_package_mode = false
		var problem: String = _load_track(track)
		if not problem.is_empty():
			return problem
	return _build_sim(vehicle)


## Loads the pipeline track [param track_id] through TrackLoader (package mode, story 041) and builds the race for
## [param vehicle]: "" or the problem.
func start_package(track_id: String, vehicle: String) -> String:
	if Adapter.vehicle_path(vehicle) == "":
		return "unknown vehicle %s" % vehicle
	if track_id != _track or _loaded == null or not _package_mode:
		_package_mode = true
		var problem: String = _load_package(track_id)
		if not problem.is_empty():
			return problem
	return _build_sim(vehicle)


## Rebuilds the race with [param vehicle] on the loaded track: "" or the problem.
func set_vehicle(vehicle: String) -> String:
	return start_package(_track, vehicle) if _package_mode else start(_track, vehicle)


## The loaded track and vehicle names, the tick count and a slot's position (for tests and the HUD).
func track_name() -> String:
	return _track


func vehicle_name() -> String:
	return _vehicle


func tick_count() -> int:
	return _tick


func kart_position(slot: int) -> Vector3:
	return _pos[slot]


## A slot's speed (m/s, from the last snapshot) and its distance along the main road (m, nearest centre-line point).
func kart_speed(slot: int) -> float:
	return _speed[slot]


func route_distance(slot: int) -> float:
	return _main.nearest(_pos[slot], -1).x if _main != null else 0.0


## The main road's length (m; the lap length on a loop), 0 before a track is loaded.
func route_length() -> float:
	return _main.length if _main != null else 0.0


## True while a pipeline track (package mode) is loaded.
func package_loaded() -> bool:
	return _loaded != null


## Surface kinds the loaded track's ground uses (SurfaceSet kinds, sorted).
func track_surface_kinds() -> PackedStringArray:
	var seen: Dictionary = {}
	for id in _baked_data.surface_of_face:
		seen[String(_kind_of_id.get(id, "id%d" % id))] = true
	var kinds := PackedStringArray(seen.keys())
	kinds.sort()
	return kinds


func _load_track(track: String) -> String:
	if Engine.physics_ticks_per_second != DogworksCore.sim_hz():
		return "physics_ticks_per_second %d is not the native SIM_HZ %d" % [Engine.physics_ticks_per_second, DogworksCore.sim_hz()]
	var settings: String = CollisionBootCheck.assert_boot_settings()
	if not settings.is_empty():
		return "boot settings: %s" % settings
	_dispose()
	_surfaces = SurfaceSet.load_checked(SurfaceSet.CORE_PATH)
	_walls = WallAttrSet.load_checked(WallAttrSet.CORE_PATH)
	if _surfaces == null or _walls == null:
		return "cannot load the core SurfaceSet or WallAttrSet"
	_doc = Bake.load_doc(TRACK_DIR.path_join(track + ".json"))
	_loaded = null
	if _doc.is_empty():
		return "no extractor JSON for %s in %s (run tools/legacy_track_export.gd)" % [track, TRACK_DIR]
	var baked: Variant = Bake.bake_doc(_doc, _surfaces, _walls)
	if not baked.problem.is_empty():
		return "bake: %s" % baked.problem
	var checked: CollisionBootCheck.CheckedQuery = CollisionBootCheck.checked_query(baked.data, _surfaces, _walls, Bake.PROBE_MAX_DROP)
	if not checked.problem.is_empty():
		return "load check: %s" % checked.problem
	_query = checked.query
	_baked_data = baked.data
	_track = track
	_kind_of_id.clear()
	for t: SurfaceType in _surfaces.types:
		_kind_of_id[t.id] = t.kind
	_paths.clear()
	_main = null
	for p: Dictionary in _doc["paths"]:
		var road: RoadPath = RoadPath.from_doc(p)
		_paths[int(p["index"])] = road
		if int(p["index"]) < 0:
			_main = road
	if _main == null:
		return "the extractor JSON of %s has no main path" % track
	_build_track_visuals()
	return ""


# Package mode (story 041): the TrackLoader load of [param track_id] in place of the extractor JSON bake.
func _load_package(track_id: String) -> String:
	if Engine.physics_ticks_per_second != DogworksCore.sim_hz():
		return "physics_ticks_per_second %d is not the native SIM_HZ %d" % [Engine.physics_ticks_per_second, DogworksCore.sim_hz()]
	var settings: String = CollisionBootCheck.assert_boot_settings()
	if not settings.is_empty():
		return "boot settings: %s" % settings
	_dispose()
	# The requested id, also on failure: set_vehicle then retries this package and reports its problem (LP7).
	_track = track_id
	_surfaces = SurfaceSet.load_checked(SurfaceSet.CORE_PATH)
	_walls = WallAttrSet.load_checked(WallAttrSet.CORE_PATH)
	if _surfaces == null or _walls == null:
		return "cannot load the core SurfaceSet or WallAttrSet"
	var loaded: PackageTrack = PackageTrack.new()
	if PackageLoader.new().load_track(StringName(track_id), false, loaded) != OK:
		var problem: String = loaded.problem
		loaded.dispose()  # whatever the loader built before it refused (dispose is safe on an empty LoadedTrack)
		return "package: %s" % problem
	_loaded = loaded
	_query = loaded.query
	_baked_data = loaded.collision
	# A stand-in so the legacy capture code keeps working: package mode has no extractor JSON. Only
	# _first_ramp reads _doc in this mode, and it tolerates the absence (_doc.get("ramps", [])); never read
	# _doc["paths"] or another key with [] on a path package mode can reach.
	_doc = {"ramps": []}
	_kind_of_id.clear()
	for t: SurfaceType in _surfaces.types:
		_kind_of_id[t.id] = t.kind
	_paths.clear()
	_main = null
	for i in loaded.course.routes.size():
		var route: CourseRoute = loaded.course.routes[i]
		var road: RoadPath = RoadPath.from_route(route)
		if route.kind == CourseRoute.KIND_MAIN and _main == null:
			_main = road
			_paths[-1] = road
		else:
			_paths[i] = road
	if _main == null:
		return "the package of %s has no main route" % track_id
	_build_track_visuals()
	return ""


func _build_sim(vehicle: String) -> String:
	if _sim != null:
		_sim.dispose()
		_sim = null
	_config = KartDataLoader.load_config()
	_stats = KartDataLoader.load_vehicle(Adapter.vehicle_path(vehicle), _config)
	if _stats == null or _config == null:
		return "cannot load the vehicle %s or the kart physics config" % vehicle
	var packed_stats: Dictionary = _stats.pack_native()
	_sim = RaceSim.create({
		"schema_version": RaceLayout.SETUP_SCHEMA_VERSION, "slot_count": SLOT_COUNT,
		"slot_roles": PackedInt32Array([RaceLayout.ROLE_LOCAL, RaceLayout.ROLE_LOCAL]), "seeds": SEEDS,
		"event_capacity": EVENT_CAPACITY, "slot_vehicles": [packed_stats, packed_stats], "config": _config.pack_native(),
		"surfaces": _surfaces.pack_native(), "walls": _walls.pack_native(), "query": _query,
	})
	if _sim == null:
		return "RaceSim.create failed"
	_vehicle = vehicle
	_tick = 0
	_place_on(PLAYER, _main, SPAWN_S, SPAWN_LIFT)
	_place_on(BOT, _main, SPAWN_S + BOT_AHEAD_M, SPAWN_LIFT)
	_sim.hold(0)
	# The camera first: _build_karts draws a frame, and a camera still at the origin looking at a kart spawned under it
	# (a route that starts at the origin) gives look_at a target colinear with its up vector.
	_snap_camera()
	_build_karts()
	print("[drive_test] track %s vehicle %s dll %s surfaces %s" % [_track, _vehicle, DogworksCore.build_target(),
			",".join(track_surface_kinds())])
	return ""


# Places [param slot] on [param road] at distance [param s], [param lift] m over the centre line, facing along it.
func _place_on(slot: int, road: RoadPath, s: float, lift: float) -> void:
	var p: Vector3 = road.point_at(s)
	var d: Vector2 = road.dir_at(s)
	_place_at(slot, p + Vector3.UP * lift, atan2(-d.x, -d.y))


# Places [param slot] at [param pos] facing [param yaw] (0 faces -Z, + turns left).
func _place_at(slot: int, pos: Vector3, yaw: float) -> void:
	var b: Basis = Adapter.basis_of_yaw(yaw)
	_sim.place(slot, PackedFloat32Array([pos.x, pos.y, pos.z, b.x.x, b.x.y, b.x.z, b.y.x, b.y.y, b.y.z, b.z.x, b.z.y, b.z.z]))
	_pos[slot] = pos
	_basis[slot] = b
	_speed[slot] = 0.0
	_hint[slot] = -1


## One race tick: commands from the state before the tick, the eight RaceSim stages, the pad entry point, the snapshot.
func step_tick() -> void:
	var rows := PackedFloat32Array()
	rows.resize(RaceLayout.DRIVER_STRIDE * SLOT_COUNT)
	var player: Vector4 = _capture_command() if _shot != "" else (_follow_command(PLAYER, _main, 1.0) if autopilot else _player_command())
	var bot: Vector4 = _follow_command(BOT, _main, BOT_THROTTLE)
	for k in SLOT_COUNT:
		var c: Vector4 = player if k == PLAYER else bot
		var b: int = k * RaceLayout.DRIVER_STRIDE
		rows[b + RaceLayout.DRIVER_STEER] = c.x
		rows[b + RaceLayout.DRIVER_THROTTLE] = c.y
		rows[b + RaceLayout.DRIVER_BRAKE] = c.z
		rows[b + RaceLayout.DRIVER_DRIFT] = c.w
	_sim.begin_tick(_tick)
	_sim.apply_events(PackedInt32Array(), PackedFloat32Array())
	_sim.step_drive(rows)
	_sim.step_bodies()
	_sim.set_remote(PackedFloat32Array(), 0)
	_sim.step_contact()
	_sim.step_progress_items_hazards()
	_sim.end_tick()
	_read_snapshots()
	_drift_held_ticks = _drift_held_ticks + 1 if player.w > 0.0 else 0
	_tick += 1


func _read_snapshots() -> void:
	var snap: PackedFloat32Array = _sim.snapshots()
	for k in SLOT_COUNT:
		var b: int = k * RaceLayout.SNAP_STRIDE
		_pos[k] = Vector3(snap[b + RaceLayout.SNAP_POS], snap[b + RaceLayout.SNAP_POS + 1], snap[b + RaceLayout.SNAP_POS + 2])
		var c: int = b + RaceLayout.SNAP_BASIS
		_basis[k] = Basis(Vector3(snap[c], snap[c + 1], snap[c + 2]), Vector3(snap[c + 3], snap[c + 4], snap[c + 5]),
				Vector3(snap[c + 6], snap[c + 7], snap[c + 8]))
		_speed[k] = snap[b + RaceLayout.SNAP_SPEED]
		_surface[k] = int(snap[b + RaceLayout.SNAP_SURFACE])
		_events[k] = int(snap[b + RaceLayout.SNAP_EVENTS])
		_flags[k] = int(snap[b + RaceLayout.SNAP_FLAGS])
		_grounded[k] = snap[b + RaceLayout.SNAP_GROUNDED] > 0.5
		_boost[k] = snap[b + RaceLayout.SNAP_BOOST]
		if (_events[k] & KartBody.EV_LANDED) != 0:
			_last_air[k] = float(_air_ticks[k]) / float(DogworksCore.sim_hz())
		_air_ticks[k] = 0 if _grounded[k] else _air_ticks[k] + 1


func _player_command() -> Vector4:
	return Vector4(Input.get_axis(&"dt_steer_right", &"dt_steer_left"), Input.get_action_strength(&"dt_throttle"),
			Input.get_action_strength(&"dt_brake"), 1.0 if Input.is_action_pressed(&"dt_drift") else 0.0)


# Pure pursuit along [param road]: the yaw rate (rad/s) that reaches the point [param lookahead] m ahead.
func _pursuit_yaw_rate(slot: int, road: RoadPath, lookahead: float) -> float:
	var near: Vector2 = road.nearest(_pos[slot], _hint[slot])
	_hint[slot] = int(near.y)
	var target: Vector3 = road.point_at(near.x + lookahead)
	return 2.0 * maxf(_speed[slot], 1.0) * sin(_angle_to(slot, target)) / lookahead


# Signed angle (rad, + = left) from the kart's heading to [param target].
func _angle_to(slot: int, target: Vector3) -> float:
	var to: Vector3 = target - _pos[slot]
	return wrapf(atan2(-to.x, -to.z) - Adapter.yaw_of(_basis[slot]), -PI, PI)


# Steer that gives yaw rate [param w] when not drifting (DriveState's grounded steering law).
func _steer_for(slot: int, w: float) -> float:
	var rate: float = Adapter.full_steer_yaw_rate(_stats, _speed[slot])
	return signf(w) if rate <= 0.0 else clampf(w / rate, -1.0, 1.0)


# Scripted road following: (steer, throttle, brake, drift).
func _follow_command(slot: int, road: RoadPath, throttle: float) -> Vector4:
	return Vector4(_steer_for(slot, _pursuit_yaw_rate(slot, road, LOOKAHEAD_M)), throttle, 0.0, 0.0)


func _physics_process(delta: float) -> void:
	if _sim == null or manual_step or _capturing:
		return
	step_tick()
	if _shot != "":
		_capture_progress()
	_update_visuals(delta)


func _unhandled_input(event: InputEvent) -> void:
	if _shot != "" or _sim == null:
		return
	var problem: String = ""
	if event.is_action_pressed(&"dt_switch_vehicle"):
		problem = set_vehicle(VEHICLES[(VEHICLES.find(_vehicle) + 1) % VEHICLES.size()])
	elif event.is_action_pressed(&"dt_switch_track"):
		problem = start(TRACKS[(TRACKS.find(_track) + 1) % TRACKS.size()], _vehicle)
	elif event.is_action_pressed(&"dt_reset"):
		var near: Vector2 = _main.nearest(_pos[PLAYER], -1)
		_place_on(PLAYER, _main, near.x, SPAWN_LIFT)
		_snap_camera()
	elif event.is_action_pressed(&"dt_quit"):
		get_tree().quit(0)
	if not problem.is_empty():
		printerr("[drive_test] ERROR: %s" % problem)


# ---- Capture mode ------------------------------------------------------------------------------------------------------

## Sets up the scripted run of [param shot] on the loaded race: "" or the problem (unknown shot, or a surface kind the
## track does not have).
func begin_capture(shot: String) -> String:
	if not is_known_shot(shot):
		return "unknown shot %s" % shot
	_shot = shot
	_cap_tick = 0
	_cap_trigger_tick = -1
	_drift_dir = 0.0
	_drift_release_tick = -1
	_held_image = null
	_cap_path = _main
	if shot == "landing":
		var ramp: Dictionary = _first_ramp()
		if ramp.is_empty():
			_place_on(PLAYER, _main, SPAWN_S, DROP_HEIGHT)
			_cap_note = "no ramp: drop from %.1f m" % DROP_HEIGHT
		else:
			_cap_path = _paths[int(ramp["path"])]
			_place_on(PLAYER, _cap_path, float(ramp["from"]) - RAMP_RUNUP_M, SPAWN_LIFT)
			_cap_note = "ramp at s %.1f" % float(ramp["from"])
	elif shot == "drive":
		_cap_note = "main road at full throttle for %d ticks" % DRIVE_CAPTURE_TICKS
	elif shot.begins_with(SURFACE_SHOT_PREFIX):
		var kind := StringName(shot.substr(SURFACE_SHOT_PREFIX.length()))
		var centroid: Variant = _pick_surface_point(_surfaces.type_of(kind).id)
		if centroid == null:
			_shot = ""
			return "track %s has no %s ground" % [_track, kind]
		var d: Vector2 = _main.dir_at(_main.nearest(centroid, -1).x)
		_place_at(PLAYER, centroid + Vector3.UP * SPAWN_LIFT, atan2(-d.x, -d.y))
	_place_on(BOT, _main, _main.nearest(_pos[PLAYER], -1).x - BOT_CAPTURE_BEHIND_M, SPAWN_LIFT)
	_snap_camera()
	print("[drive_test] capture %s on %s %s %s" % [shot, _track, _vehicle, _cap_note])
	return ""


func _first_ramp() -> Dictionary:
	for r: Dictionary in _doc.get("ramps", []):
		if _paths.has(int(r["path"])):
			return r
	return {}


# Centroid of the largest walkable ground triangle of surface [param id] (at most MAX_PICK_AREA, so not the floor; facing
# up at least MIN_PICK_UP, so not a ramp's side or lip face; at most PICK_CANDIDATES looked at), so the whole kart stands
# on that surface; null when the track has none.
func _pick_surface_point(id: int) -> Variant:
	var faces: PackedVector3Array = _baked_data.ground_faces
	var tris := PackedInt32Array()
	for t in _baked_data.surface_of_face.size():
		if _baked_data.surface_of_face[t] == id:
			tris.append(t)
	var stride: int = maxi(1, tris.size() / PICK_CANDIDATES)
	var best: float = 0.0
	var best_c: Variant = null
	for n in range(0, tris.size(), stride):
		var t: int = tris[n]
		var a: Vector3 = faces[3 * t]
		var cross: Vector3 = (faces[3 * t + 1] - a).cross(faces[3 * t + 2] - a)
		var area: float = cross.length() * 0.5
		if area <= MAX_PICK_AREA and area > best and absf(cross.y) >= MIN_PICK_UP * cross.length():
			best = area
			best_c = (a + faces[3 * t + 1] + faces[3 * t + 2]) / 3.0
	return best_c


func _capture_command() -> Vector4:
	match _shot:
		"drift_t3":
			return _drift_command()
		"wall_impact":
			if _cap_tick < CAPTURE_ACCEL_TICKS:
				return _follow_command(PLAYER, _main, 1.0)
			return Vector4(WALL_STEER, 1.0, 0.0, 0.0)
		"landing":
			return _follow_command(PLAYER, _cap_path, 1.0)
		"drive":
			return _follow_command(PLAYER, _main, 1.0)
	return Vector4.ZERO


# Road following at full throttle; at speed, where the road bends, a drift into the bend held with steering that keeps
# it on the line (DriveState's drift law: yaw = dir x (base + range x steer x dir)); past the last tier time the picture
# is grabbed, then the drift is released and the release boost tells the tier (_capture_progress).
func _drift_command() -> Vector4:
	var w: float = _pursuit_yaw_rate(PLAYER, _main, LOOKAHEAD_M)
	if _drift_release_tick >= 0:
		return Vector4(_steer_for(PLAYER, w), 1.0, 0.0, 0.0)
	if _drift_dir != 0.0:
		if (_events[PLAYER] & (KartBody.EV_WALL_IMPACT | KartBody.EV_TOOK_OFF)) != 0:
			_drift_dir = 0.0
			return Vector4(_steer_for(PLAYER, w), 1.0, 0.0, 0.0)
		var x: float = clampf((w * _drift_dir - _stats.drift_yaw_base) / _stats.drift_yaw_range, -1.0, 1.0)
		return Vector4(x * _drift_dir, 1.0, 0.0, 1.0)
	var bend: float = _angle_to(PLAYER, _main.point_at(_main.nearest(_pos[PLAYER], _hint[PLAYER]).x + DRIFT_LOOKAHEAD_M))
	if _speed[PLAYER] >= DRIFT_MIN_SPEED_FRAC * _stats.max_speed and absf(bend) >= DRIFT_TURN_MIN and _grounded[PLAYER]:
		_drift_dir = signf(bend)
		return Vector4(_drift_dir, 1.0, 0.0, 1.0)
	return Vector4(_steer_for(PLAYER, w), 1.0, 0.0, 0.0)


# Drift tier (0 = none) a release boost of [param seconds] pays: the nearest VehicleStats.drift_boost_times entry.
func _tier_of_boost(seconds: float) -> int:
	var best: int = 0
	for t in _stats.drift_boost_times.size():
		if absf(seconds - _stats.drift_boost_times[t]) < absf(seconds - _stats.drift_boost_times[best]):
			best = t
	return best


# After a capture tick: the trigger, the picture CAPTURE_DELAY_TICKS later, or the give-up.
func _capture_progress() -> void:
	_cap_tick += 1
	if _cap_tick % TRACE_EVERY_TICKS == 0:
		print("[drive_test] TRACE %s tick %d speed %.2f s %.1f pos (%.1f, %.1f, %.1f) surface %s %s" % [_shot, _cap_tick,
				_speed[PLAYER], route_distance(PLAYER), _pos[PLAYER].x, _pos[PLAYER].y, _pos[PLAYER].z,
				_kind_of_id.get(_surface[PLAYER], "?"), "ground" if _grounded[PLAYER] else "AIR"])
	if _shot == "drift_t3":
		_drift_progress()
		return
	if _cap_trigger_tick < 0 and _triggered():
		_cap_trigger_tick = _cap_tick
	if _cap_trigger_tick >= 0 and _cap_tick >= _cap_trigger_tick + CAPTURE_DELAY_TICKS:
		_update_visuals(0.0)
		_save_capture()
	elif _cap_tick >= CAPTURE_MAX_TICKS:
		_fail(EXIT_TIMEOUT, "capture %s timed out after %d ticks on %s %s" % [_shot, _cap_tick, _track, _vehicle])


# drift_t3: grab the picture once the drift has been held past the last tier time, release, then save it only when the
# release boost is the top tier's; a drift that ends early (wall, jump) is retried until CAPTURE_MAX_TICKS.
func _drift_progress() -> void:
	var dt: float = 1.0 / float(DogworksCore.sim_hz())
	var top: int = _stats.drift_tier_times.size()
	var hold_ticks: int = ceili(_stats.drift_tier_times[top - 1] / dt) + DRIFT_HOLD_MARGIN_TICKS
	if _drift_release_tick < 0 and _drift_dir != 0.0 and _drift_held_ticks >= hold_ticks:
		_capturing = true
		_update_visuals(0.0)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		_held_image = get_viewport().get_texture().get_image()
		_drift_release_tick = _cap_tick
		_capturing = false
	elif _drift_release_tick >= 0 and _cap_tick > _drift_release_tick:
		var tier: int = _tier_of_boost(_boost[PLAYER])
		if tier >= top and _boost[PLAYER] > 0.0:
			_cap_note = "release boost %.2f s = tier %d (drift held %d ticks)" % [_boost[PLAYER], tier, hold_ticks]
			_save_capture()
		elif _cap_tick - _drift_release_tick >= DRIFT_BOOST_WAIT_TICKS:
			print("[drive_test] drift retry: release boost %.2f s = tier %d" % [_boost[PLAYER], tier])
			_drift_release_tick = -1
			_drift_dir = 0.0
			_held_image = null
	if _cap_tick >= CAPTURE_MAX_TICKS:
		_fail(EXIT_TIMEOUT, "capture drift_t3 timed out after %d ticks on %s %s" % [_cap_tick, _track, _vehicle])


func _triggered() -> bool:
	match _shot:
		"wall_impact":
			return (_events[PLAYER] & KartBody.EV_WALL_IMPACT) != 0
		"landing":
			return (_events[PLAYER] & KartBody.EV_LANDED) != 0 and _last_air[PLAYER] >= MIN_LAND_AIRTIME
		"drive":
			return _cap_tick >= DRIVE_CAPTURE_TICKS
	var kind := StringName(_shot.substr(SURFACE_SHOT_PREFIX.length()))
	return _cap_tick >= SURFACE_SETTLE_TICKS and _grounded[PLAYER] and _surface[PLAYER] == _surfaces.type_of(kind).id


func _save_capture() -> void:
	_capturing = true
	var img: Image = _held_image
	if img == null:
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		img = get_viewport().get_texture().get_image()
	var file: String = "%s_%s_%s.png" % [_track, _vehicle, _shot.replace(":", "_")]
	var path: String = ProjectSettings.globalize_path(_out_dir).path_join(file)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("[drive_test] CAPTURE %s -> %s err %d tick %d speed %.2f surface %s air %.2f s %s" % [_shot, path, err,
			_cap_tick, _speed[PLAYER], _kind_of_id.get(_surface[PLAYER], "?"), _last_air[PLAYER], _cap_note])
	get_tree().quit(OK if err == OK else EXIT_SAVE)


func _fail(code: int, problem: String) -> void:
	printerr("[drive_test] ERROR: %s" % problem)
	_capturing = true
	get_tree().quit(code)


# ---- Visuals -----------------------------------------------------------------------------------------------------------

func _build_scene_nodes() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = SKY_COLOR
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = AMBIENT_COLOR
	e.ambient_light_energy = AMBIENT_ENERGY
	env.environment = e
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = SUN_ROTATION_DEG
	add_child(sun)
	_camera = Camera3D.new()
	_camera.fov = CAM_FOV
	add_child(_camera)
	_camera.make_current()
	var layer := CanvasLayer.new()
	add_child(layer)
	_hud = Label.new()
	_hud.add_theme_font_size_override(&"font_size", HUD_FONT_SIZE)
	_hud.add_theme_color_override(&"font_outline_color", Color.BLACK)
	_hud.add_theme_constant_override(&"outline_size", HUD_FONT_SIZE / 3)
	layer.add_child(_hud)


func _build_track_visuals() -> void:
	if _track_node != null:
		_track_node.queue_free()
	_track_node = Node3D.new()
	add_child(_track_node)
	var faces: PackedVector3Array = _baked_data.ground_faces
	var colors := PackedColorArray()
	colors.resize(faces.size())
	for t in _baked_data.surface_of_face.size():
		var col: Color = KIND_COLORS.get(_kind_of_id.get(_baked_data.surface_of_face[t], &""), WALL_COLOR)
		colors[3 * t] = col
		colors[3 * t + 1] = col
		colors[3 * t + 2] = col
	_track_node.add_child(_mesh_of(faces, colors))
	for wall: PackedVector3Array in _baked_data.wall_faces:
		var wc := PackedColorArray()
		wc.resize(wall.size())
		wc.fill(WALL_COLOR)
		_track_node.add_child(_mesh_of(wall, wc))


# A double-sided vertex-coloured mesh of [param faces] (3 vertices per triangle), flat normals.
static func _mesh_of(faces: PackedVector3Array, colors: PackedColorArray) -> MeshInstance3D:
	var normals := PackedVector3Array()
	normals.resize(faces.size())
	for t in faces.size() / 3:
		var a: Vector3 = faces[3 * t]
		var n: Vector3 = (faces[3 * t + 2] - a).cross(faces[3 * t + 1] - a).normalized()
		normals[3 * t] = n
		normals[3 * t + 1] = n
		normals[3 * t + 2] = n
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = faces
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	var mesh := ArrayMesh.new()
	if not faces.is_empty():
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	return mi


func _build_karts() -> void:
	for k in _karts:
		k.queue_free()
	_karts.clear()
	var size: Vector3 = KART_SIZE_BIKE if _vehicle == "bike" else KART_SIZE_CART
	for slot in SLOT_COUNT:
		var root := Node3D.new()
		root.add_child(_box(size, PLAYER_COLOR if slot == PLAYER else BOT_COLOR, Vector3(0.0, KART_MESH_LIFT, 0.0)))
		root.add_child(_box(NOSE_SIZE, NOSE_COLOR, Vector3(0.0, KART_MESH_LIFT + size.y * 0.5, -size.z * 0.5)))
		add_child(root)
		_karts.append(root)
	_update_visuals(0.0)


static func _box(size: Vector3, color: Color, offset: Vector3) -> MeshInstance3D:
	var box := BoxMesh.new()
	box.size = size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	var mi := MeshInstance3D.new()
	mi.mesh = box
	mi.material_override = mat
	mi.position = offset
	return mi


func _snap_camera() -> void:
	_camera.global_position = _camera_target()
	_camera.look_at(_pos[PLAYER] + Vector3.UP * CAM_LOOK_HEIGHT, Vector3.UP)


func _camera_target() -> Vector3:
	var back: Vector3 = _basis[PLAYER].z
	back.y = 0.0
	back = back.normalized() if back.length_squared() > 0.0 else Vector3.BACK
	if _shot.begins_with(SURFACE_SHOT_PREFIX):
		return _pos[PLAYER] + back * CAM_SURFACE_DISTANCE + Vector3.UP * CAM_SURFACE_HEIGHT
	return _pos[PLAYER] + back * CAM_DISTANCE + Vector3.UP * CAM_HEIGHT


func _update_visuals(delta: float) -> void:
	for k in _karts.size():
		_karts[k].global_transform = Transform3D(_basis[k], _pos[k])
	if delta > 0.0:
		_camera.global_position = _camera.global_position.lerp(_camera_target(), 1.0 - exp(-CAM_FOLLOW_RATE * delta))
	_camera.look_at(_pos[PLAYER] + Vector3.UP * CAM_LOOK_HEIGHT, Vector3.UP)
	var ev: int = _events[PLAYER]
	if (ev & KartBody.EV_WALL_IMPACT) != 0:
		_set_event("WALL IMPACT")
	elif (ev & KartBody.EV_LANDED) != 0:
		_set_event("LANDED (air %.2f s)" % _last_air[PLAYER])
	elif (_flags[PLAYER] & RaceLayout.SNAP_FLAG_BUMPED) != 0:
		_set_event("BUMP")
	elif (ev & KartBody.EV_WALL_TOUCH) != 0:
		_set_event("wall scrape")
	_event_left = maxf(_event_left - delta, 0.0)
	var held: float = float(_drift_held_ticks) / float(DogworksCore.sim_hz())
	var lines: PackedStringArray = [
		"DRIVE TEST (tool, story 027) | %s | %s | tick %d" % [_track, _vehicle, _tick],
		"speed %.1f m/s | surface %s | %s | drift held %.2f s | boost %.2f s | %s" % [_speed[PLAYER],
				_kind_of_id.get(_surface[PLAYER], "?"), "ground" if _grounded[PLAYER] else "AIR", held, _boost[PLAYER],
				_event_text if _event_left > 0.0 or _shot != "" else ""],
	]
	if _shot != "":
		lines.append("CAPTURE %s %s" % [_shot, _cap_note])
	else:
		lines.append(CONTROLS_HELP)
	_hud.text = "\n".join(lines)


func _set_event(text: String) -> void:
	_event_text = text
	_event_left = EVENT_SHOW_S


func _ensure_actions() -> void:
	for action: StringName in ACTIONS:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action, AXIS_DEADZONE)
		var spec: Dictionary = ACTIONS[action]
		for key: int in spec["keys"]:
			var ev := InputEventKey.new()
			ev.physical_keycode = key
			InputMap.action_add_event(action, ev)
		for button: int in spec["buttons"]:
			var jb := InputEventJoypadButton.new()
			jb.button_index = button
			InputMap.action_add_event(action, jb)
		var axis: Array = spec["axis"]
		if not axis.is_empty():
			var jm := InputEventJoypadMotion.new()
			jm.axis = axis[0]
			jm.axis_value = axis[1]
			InputMap.action_add_event(action, jm)


func _dispose() -> void:
	if _sim != null:
		_sim.dispose()
		_sim = null
	if _loaded != null:
		_query = null  # the LoadedTrack owns its query
		_loaded.dispose()
		_loaded = null
	if _query != null:
		_query.dispose()
		_query = null


func _exit_tree() -> void:
	_dispose()
