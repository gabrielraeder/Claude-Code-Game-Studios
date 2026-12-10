extends RefCounted
## Scripted autopilot for RaceMain driver rows (core-rebuild story 051; Course Data AC10 and AC16 "an autopilot driving the
## main line"). DEBUG TOOL for tests and benches, not a CPU racer: it steers each local slot at a point LOOK_AHEAD samples
## ahead on the course's main route (`CourseRoute.pos`, the baked centre line) and eases off the throttle in sharp turns.
## It reads the published snapshot only (one `snapshots()` per tick), never CollisionQuery. Values are named tool constants.
## Example:
##     var pilot := RaceAutopilot.new(race.loaded.course, race.registry.slots_with_role(RaceLayout.ROLE_LOCAL))
##     race.input_source = pilot.fill.bind(race)
## (preloaded by path: `const RaceAutopilot = preload("res://tests/integration/race/race_autopilot.gd")`)

## Route samples ahead of the nearest one that the kart steers at (about 1 m each on a 1 m sample spacing).
const LOOK_AHEAD: int = 10
## Samples searched forward of the last nearest sample each tick (and 2 behind).
const SEARCH_AHEAD: int = 40
const SEARCH_BEHIND: int = 2
## Steer per radian of heading error, clamped to [-1, 1]. Steer > 0 is left (Driving & Drift 3.1).
const STEER_GAIN: float = 2.5
## Above this heading error (rad) and speed (m/s) the pilot lifts and brakes.
const SLOW_ANGLE: float = 0.45
const SLOW_SPEED: float = 14.0

var _pos: PackedVector3Array
var _slots: PackedInt32Array
var _nearest: PackedInt32Array
## Ticks before which each listed slot gives no throttle (tests stagger the launch; default 0).
var launch_tick: PackedInt32Array


## [param course]: the CourseData the race was built on (mirrored when the race is). [param local_slots]: the RaceMain local
## slots in slot order (one driver row each).
func _init(course: CourseData, local_slots: PackedInt32Array) -> void:
	_pos = course.main_route().pos
	_slots = local_slots
	_nearest = PackedInt32Array()
	_nearest.resize(local_slots.size())
	_nearest.fill(-1)
	launch_tick = PackedInt32Array()
	launch_tick.resize(local_slots.size())
	launch_tick.fill(0)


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
		steer = clampf(STEER_GAIN * angle, -1.0, 1.0)
		if absf(angle) > SLOW_ANGLE and snaps[base + RaceLayout.SNAP_SPEED] > SLOW_SPEED:
			throttle = 0.0
			brake = 1.0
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
			var i: int = posmod(from + k, n)
			if _pos[i].distance_squared_to(at) < _pos[best].distance_squared_to(at):
				best = i
	_nearest[r] = best
	var to: Vector3 = _pos[(best + LOOK_AHEAD) % n] - at
	to.y = 0.0
	var f := Vector3(forward.x, 0.0, forward.z)
	if to.length_squared() < 1e-6 or f.length_squared() < 1e-6:
		return 0.0
	return atan2(f.cross(to).y, f.dot(to))
