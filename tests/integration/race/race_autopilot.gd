extends RefCounted
## Scripted autopilot for RaceMain driver rows (core-rebuild story 051; Course Data AC10 and AC16 "an autopilot driving the
## main line"). DEBUG TOOL for tests and benches, not a CPU racer: it steers each local slot at a point LOOK_AHEAD samples
## ahead on the course's main route (`CourseRoute.pos`, the baked centre line) and eases off the throttle in sharp turns.
## It reads the published snapshot only (one `snapshots()` per tick), never CollisionQuery. Its gains are per track
## (PROFILES, story 051 revise LP7): a track with no entry has no tuned autopilot, and its tests fail on that by name.
## Example:
##     var pilot := RaceAutopilot.new(race.loaded.course, race.registry.slots_with_role(RaceLayout.ROLE_LOCAL),
##             RaceAutopilot.profile(&"test_track"))
##     race.input_source = pilot.fill.bind(race)
## (preloaded by path: `const RaceAutopilot = preload("res://tests/integration/race/race_autopilot.gd")`)

## Samples searched forward of the last nearest sample each tick (and 2 behind).
const SEARCH_AHEAD: int = 40
const SEARCH_BEHIND: int = 2

## Per-track profile of the tests and benches that drive this autopilot, keyed by the track package id (tool values, not
## game data). Each entry:
## - look_ahead: route samples ahead of the nearest one that the kart steers at (about 1 m each on a 1 m sample spacing)
## - steer_gain: steer per radian of heading error, clamped to [-1, 1]; steer > 0 is left (Driving & Drift 3.1)
## - slow_angle, slow_speed: above this heading error (rad) and speed (m/s) the pilot lifts and brakes
## - turn_ticks: ticks after GO by which the pilot is past the first turn (test_track: the opening straight runs along
##   x = 0 for about 100 m; the probe of 2026-12-10 had the kart at x = 20 m 420 ticks after GO)
## - race_laps: the race length the lap tests drive (a test setting: no lap count on the new core yet)
## castle_circuit (story 069 D10 B1, tests/integration/race/castle_circuit_laps_test.gd): its package imports since story
## 069; the gains are test_track's (the first Castle run, 2026-12-11, completed 2 laps on them, unmirrored and mirrored,
## 26 m/s throughout). turn_ticks is test_track's value, not measured on Castle (that suite does not read it).
const PROFILES: Dictionary = {
	&"test_track": {"look_ahead": 10, "steer_gain": 2.5, "slow_angle": 0.45, "slow_speed": 14.0, "turn_ticks": 420,
			"race_laps": 3},
	&"castle_circuit": {"look_ahead": 10, "steer_gain": 2.5, "slow_angle": 0.45, "slow_speed": 14.0, "turn_ticks": 420,
			"race_laps": 2},
}
## The keys every PROFILES entry has.
const PROFILE_KEYS: PackedStringArray = ["look_ahead", "steer_gain", "slow_angle", "slow_speed", "turn_ticks", "race_laps"]

var _look_ahead: int
var _steer_gain: float
var _slow_angle: float
var _slow_speed: float

var _pos: PackedVector3Array
var _closed: bool = true
var _slots: PackedInt32Array
var _nearest: PackedInt32Array
## Ticks before which each listed slot gives no throttle (tests stagger the launch; default 0).
var launch_tick: PackedInt32Array
## Optional speed cap (m/s) per sample of the steered line, 0 = none; empty = no cap. Above it the pilot lifts (no brake).
## Story 051 Castle: the secret passage's 4 m wide mouth is not driven at full speed on look-ahead 5 (probe 2026-12-13).
var speed_cap: PackedFloat32Array = PackedFloat32Array()


## The PROFILES entry of [param track], or an empty Dictionary when the track has none (no tuned autopilot).
static func profile(track: StringName) -> Dictionary:
	var p: Dictionary = PROFILES.get(track, {})
	return p if p.has_all(Array(PROFILE_KEYS)) else {}


## [param course]: the CourseData the race was built on (mirrored when the race is). [param local_slots]: the RaceMain local
## slots in slot order (one driver row each). [param gains]: a non-empty `profile(track)`. [param line]: a scripted line
## to steer along instead of the main route (story 051 Castle: shortcut, cut and drive-off lines; see `line_through`);
## empty = the main route. [param closed]: whether the look-ahead wraps from the line's end to its start (an open line
## holds its last point, so the kart drives at it).
func _init(course: CourseData, local_slots: PackedInt32Array, gains: Dictionary, line: PackedVector3Array = PackedVector3Array(),
		closed: bool = true) -> void:
	assert(gains.has_all(Array(PROFILE_KEYS)), "RaceAutopilot: gains must be a PROFILES entry (profile(track))")
	_look_ahead = gains["look_ahead"]
	_steer_gain = gains["steer_gain"]
	_slow_angle = gains["slow_angle"]
	_slow_speed = gains["slow_speed"]
	_pos = course.main_route().pos if line.is_empty() else line
	_closed = closed
	_slots = local_slots
	_nearest = PackedInt32Array()
	_nearest.resize(local_slots.size())
	_nearest.fill(-1)
	launch_tick = PackedInt32Array()
	launch_tick.resize(local_slots.size())
	launch_tick.fill(0)


## A scripted line along [param course]'s routes (story 051 Castle, Course Data AC11/AC12/AC14): the main route's samples
## with each [param branches] route spliced in between its fork and merge (route indices into `course.routes`; a branch's
## main samples between fork_along and merge_along are left out). Closed, from main sample 0, like the main route.
static func line_through(course: CourseData, branches: PackedInt32Array) -> PackedVector3Array:
	var main: CourseRoute = course.main_route()
	var cuts: Array = []
	for b in branches:
		var rt: CourseRoute = course.route_at(b)
		cuts.append([roundi(rt.fork_along / main.spacing), roundi(rt.merge_along / main.spacing), rt.pos])
	cuts.sort_custom(func(a: Array, c: Array) -> bool: return a[0] < c[0])
	var out := PackedVector3Array()
	var i: int = 0
	for cut in cuts:
		while i <= int(cut[0]):
			out.append(main.pos[i])
			i += 1
		out.append_array(cut[2])
		i = int(cut[1]) + 1
	while i < main.pos.size():
		out.append(main.pos[i])
		i += 1
	return out


## RaceMain `input_source` body: fills one driver row per local slot from the last published snapshot of [param race].
func fill(tick: int, rows: PackedFloat32Array, race: RaceMain) -> void:
	var snaps: PackedFloat32Array = race.sim.snapshots()
	for r in _slots.size():
		var base: int = _slots[r] * RaceLayout.SNAP_STRIDE
		var at := Vector3(snaps[base + RaceLayout.SNAP_POS], snaps[base + RaceLayout.SNAP_POS + 1], snaps[base + RaceLayout.SNAP_POS + 2])
		var b: int = base + RaceLayout.SNAP_BASIS
		var forward := -Vector3(snaps[b + 6], snaps[b + 7], snaps[b + 8])
		var steer: float = 0.0
		var throttle: float = 1.0 if tick >= launch_tick[r] else 0.0
		var brake: float = 0.0
		var angle: float = _heading_error(r, at, forward)
		steer = clampf(_steer_gain * angle, -1.0, 1.0)
		if absf(angle) > _slow_angle and snaps[base + RaceLayout.SNAP_SPEED] > _slow_speed:
			throttle = 0.0
			brake = 1.0
		var at_i: int = _nearest[r]
		assert(speed_cap.is_empty() or speed_cap.size() == _pos.size(), "RaceAutopilot: speed_cap needs one entry per line sample")
		if not speed_cap.is_empty() and speed_cap[at_i] > 0.0 and snaps[base + RaceLayout.SNAP_SPEED] > speed_cap[at_i]:
			throttle = 0.0
		var row: int = r * RaceLayout.DRIVER_STRIDE
		rows[row + RaceLayout.DRIVER_STEER] = steer
		rows[row + RaceLayout.DRIVER_THROTTLE] = throttle
		rows[row + RaceLayout.DRIVER_BRAKE] = brake


## Signed angle (rad, + = left about +Y) from [param forward] to the look-ahead point of row [param r].
func _heading_error(r: int, at: Vector3, forward: Vector3) -> float:
	var n: int = _pos.size()
	var best: int = _nearest[r]
	if best < 0:
		best = 0
		for i in n:
			if _pos[i].distance_squared_to(at) < _pos[best].distance_squared_to(at):
				best = i
	else:
		var from: int = best
		for k in range(-SEARCH_BEHIND, SEARCH_AHEAD + 1):
			var i: int = posmod(from + k, n) if _closed else clampi(from + k, 0, n - 1)
			if _pos[i].distance_squared_to(at) < _pos[best].distance_squared_to(at):
				best = i
	_nearest[r] = best
	var to: Vector3 = _pos[(best + _look_ahead) % n if _closed else mini(best + _look_ahead, n - 1)] - at
	to.y = 0.0
	var f := Vector3(forward.x, 0.0, forward.z)
	if to.length_squared() < 1e-6 or f.length_squared() < 1e-6:
		return 0.0
	return atan2(f.cross(to).y, f.dot(to))
