extends RefCounted
## CPU racers on routes for the new core (core-rebuild story 054; ADR-0004 sections 6-7; Course Data 3.3.6 and AC17).
## Fills one RaceLayout driver row per bot slot from the published RaceSim snapshot rows and the course's CourseRoute
## tables only (pos, tangent, fork and merge headers, min_speed, min_boost, HAZARD and MOVER spans). It never reads
## CollisionQuery (tools/core_greps.sh rule "no CollisionQuery under src/ai").
## Per bot: a route cursor (route index, nearest sample, windowed search), a per-lap shortcut plan rolled from the race
## seed, and the entry rule that decides a branch at its fork. Deterministic: no clock, no unseeded random.
## Preloaded by path (no class_name: the frozen game's BotDriver owns that name; BotTuning is preloaded too, so no class cache
## refresh is needed).
## Example:
##     const CoreBotDriver = preload("res://src/ai/bot_driver.gd")
##     var bots := CoreBotDriver.new(routes, main_index, BotTuning.new(), bot_slots, personalities, race_seed)
##     bots.fill_rows(sim.snapshots(), rows)   # rows: bot_slots.size() x RaceLayout.DRIVER_STRIDE floats

const BotTuning = preload("res://src/ai/bot_tuning.gd")

## Hash salt of the per-lap shortcut plan (not tuning: keeps the plan rolls apart from any other seeded draw).
const PLAN_SALT: int = 54
## Plan roll resolution (not tuning): a roll is hash % PLAN_SCALE against chance x PLAN_SCALE.
const PLAN_SCALE: int = 1000
## Squared length below which a flattened direction counts as degenerate (a float guard, not tuning).
const EPSILON_SQ: float = 1e-6
## entries[i]["verdict"]: the bot entered the branch (planned and every entry rule held).
const ENTERED: StringName = &"entered"
## entries[i]["verdict"]: the plan did not pick the branch this lap.
const SKIPPED: StringName = &"skipped"
## entries[i]["verdict"]: planned, but an entry rule failed (speed, boost or a mover with no timing).
const REFUSED: StringName = &"refused"

## Track Hazards timing seam (ADR-0004 section 7): `func(mover_id: int, along: float) -> bool`, true when the mover lets a
## kart through now. Unset: a branch with a MOVER span is refused (no timing function exists on the new core yet).
var mover_open: Callable = Callable()
## Decision log, one Dictionary per fork a bot reached: slot, route (branch index), lap, verdict (ENTERED/SKIPPED/REFUSED).
var entries: Array[Dictionary] = []

var _routes: Array
var _main: int
var _tuning: BotTuning
var _slots: PackedInt32Array
var _personas: Array
var _seed: int
var _route: PackedInt32Array
var _sample: PackedInt32Array
var _lap: PackedInt32Array
var _branches_of: Array[PackedInt32Array] = []


## [param routes]: the course's CourseRoute list (CourseData.routes order; mirrored when the race is). [param main_index]:
## the main route's index. [param bot_slots]: RaceSim bot slots in slot order. [param personalities]: one BotPersonality
## per bot slot. [param race_seed]: the race seed the shortcut plans are rolled from.
func _init(routes: Array, main_index: int, tuning: BotTuning, bot_slots: PackedInt32Array, personalities: Array,
		race_seed: int) -> void:
	assert(personalities.size() == bot_slots.size(), "BotDriver: one BotPersonality per bot slot")
	_routes = routes
	_main = main_index
	_tuning = tuning
	_slots = bot_slots
	_personas = personalities
	_seed = race_seed
	_route = PackedInt32Array()
	_route.resize(bot_slots.size())
	_route.fill(main_index)
	_sample = PackedInt32Array()
	_sample.resize(bot_slots.size())
	_sample.fill(-1)
	_lap = PackedInt32Array()
	_lap.resize(bot_slots.size())
	_lap.fill(0)
	for r in routes.size():
		var forks := PackedInt32Array()
		for b in routes.size():
			var br: CourseRoute = routes[b]
			if b != r and br.fork_route == r and br.merge_route >= 0:
				forks.append(b)
		_branches_of.append(forks)


## The route index bot [param i] (index into bot_slots) follows now.
func route_of(i: int) -> int:
	return _route[i]


## Fills [param rows] (bot_slots.size() x DRIVER_STRIDE) from [param snaps] (RaceSim.snapshots(), SNAP_STRIDE per slot).
func fill_rows(snaps: PackedFloat32Array, rows: PackedFloat32Array) -> void:
	for i in _slots.size():
		var base: int = _slots[i] * RaceLayout.SNAP_STRIDE
		var at := Vector3(snaps[base + RaceLayout.SNAP_POS], snaps[base + RaceLayout.SNAP_POS + 1],
				snaps[base + RaceLayout.SNAP_POS + 2])
		var b: int = base + RaceLayout.SNAP_BASIS
		var forward := -Vector3(snaps[b + 6], snaps[b + 7], snaps[b + 8])
		var speed: float = snaps[base + RaceLayout.SNAP_SPEED]
		_advance_cursor(i, at, speed, snaps[base + RaceLayout.SNAP_BOOST])
		var rt: CourseRoute = _routes[_route[i]]
		var along: float = _sample[i] * rt.spacing
		var target: Vector3 = _point_ahead(_route[i], along, _tuning.look_ahead_m)
		var err: float = _heading_error(forward, target - at)
		var throttle: float = 1.0
		var brake: float = 0.0
		var turn: float = _turn_ahead(_route[i], along, _tuning.brake_look_m)
		if speed > _tuning.slow_speed and (absf(err) > _tuning.slow_angle or turn > _tuning.turn_angle):
			throttle = 0.0
			brake = 1.0
		var row: int = i * RaceLayout.DRIVER_STRIDE
		for k in RaceLayout.DRIVER_STRIDE:
			rows[row + k] = 0.0
		rows[row + RaceLayout.DRIVER_STEER] = clampf(_tuning.steer_gain * err, -1.0, 1.0)
		rows[row + RaceLayout.DRIVER_THROTTLE] = throttle
		rows[row + RaceLayout.DRIVER_BRAKE] = brake


## True when [param branch]'s entry rules hold for a kart at [param speed] (m/s) with [param boost] (s) left: the route
## header's min_speed and min_boost, every speed-gated HAZARD span's minimum crossing speed, and every MOVER span open
## through `mover_open` (refused while it is unset).
func entry_allowed(branch: int, speed: float, boost: float) -> bool:
	var rt: CourseRoute = _routes[branch]
	if speed < rt.min_speed or boost < rt.min_boost:
		return false
	for s in rt.span_count():
		if rt.span_kind[s] == CourseRoute.SPAN_HAZARD and speed < rt.span_value[s]:
			return false
		if rt.span_kind[s] == CourseRoute.SPAN_MOVER and not (mover_open.is_valid() and mover_open.call(rt.span_ref[s], rt.span_from[s])):
			return false
	return true


## True when bot [param i]'s plan takes [param branch] on plan lap [param lap] (seeded roll x branch_factor).
func planned(i: int, branch: int, lap: int) -> bool:
	var rt: CourseRoute = _routes[branch]
	var persona: BotPersonality = _personas[i]
	var factor: float = float(_tuning.branch_factor.get(rt.branch_type, 1.0))
	var roll: int = absi(hash([_slots[i], _seed, lap, branch, PLAN_SALT])) % PLAN_SCALE
	return roll < int(persona.shortcut_chance * factor * PLAN_SCALE)


## Moves bot [param i]'s cursor to the nearest sample of its route, decides a fork it passed and leaves a branch at its end.
func _advance_cursor(i: int, at: Vector3, speed: float, boost: float) -> void:
	var r: int = _route[i]
	var rt: CourseRoute = _routes[r]
	var prev: int = _sample[i]
	var now: int = _locate(rt, at, prev)
	_sample[i] = now
	if prev < 0:
		return
	var n: int = rt.sample_count()
	if rt.closed and now < prev - n / 2:
		_lap[i] += 1
	var prev_along: float = prev * rt.spacing
	var along: float = now * rt.spacing
	for b in _branches_of[r]:
		var fork: float = (_routes[b] as CourseRoute).fork_along
		if prev_along < fork and fork <= along:
			var verdict: StringName = SKIPPED
			if planned(i, b, _lap[i]):
				verdict = ENTERED if entry_allowed(b, speed, boost) else REFUSED
			entries.append({"slot": _slots[i], "route": b, "lap": _lap[i], "verdict": verdict})
			if verdict == ENTERED:
				_route[i] = b
				_sample[i] = 0
				return
	if not rt.closed and now >= n - 1 and rt.merge_route >= 0:
		var to: CourseRoute = _routes[rt.merge_route]
		_route[i] = rt.merge_route
		_sample[i] = clampi(roundi(rt.merge_along / to.spacing), 0, to.sample_count() - 1)


## Nearest sample of [param rt] to [param at]: a full search when [param hint] < 0, else a window of locate_window_m.
func _locate(rt: CourseRoute, at: Vector3, hint: int) -> int:
	var n: int = rt.sample_count()
	var best: int = maxi(hint, 0)
	var lo: int = 0
	var hi: int = n - 1
	if hint >= 0:
		var w: int = ceili(_tuning.locate_window_m / rt.spacing)
		lo = hint - w
		hi = hint + w
	for k in range(lo, hi + 1):
		var j: int = posmod(k, n) if rt.closed else clampi(k, 0, n - 1)
		if rt.pos[j].distance_squared_to(at) < rt.pos[best].distance_squared_to(at):
			best = j
	return best


## The route point [param ahead] metres past [param along] on route [param r]; wraps a closed route and continues onto
## an open route's merge route.
func _point_ahead(r: int, along: float, ahead: float) -> Vector3:
	var rt: CourseRoute = _routes[r]
	var a: float = along + ahead
	if not rt.closed and a > rt.length and rt.merge_route >= 0:
		return _point_ahead(rt.merge_route, rt.merge_along, a - rt.length)
	return rt.pos[_index_at(rt, a)]


## Horizontal angle (rad) between the route's travel direction at [param along] and at along + [param ahead].
func _turn_ahead(r: int, along: float, ahead: float) -> float:
	var rt: CourseRoute = _routes[r]
	var t0: Vector3 = rt.tangent[_index_at(rt, along)]
	var t1: Vector3 = rt.tangent[_index_at(rt, along + ahead)]
	var a := Vector3(t0.x, 0.0, t0.z)
	var c := Vector3(t1.x, 0.0, t1.z)
	if a.length_squared() < EPSILON_SQ or c.length_squared() < EPSILON_SQ:
		return 0.0
	return a.angle_to(c)


## Sample index of [param along] on [param rt] (nearest; wrapped when closed, clamped when open).
static func _index_at(rt: CourseRoute, along: float) -> int:
	var k: int = roundi(along / rt.spacing)
	return posmod(k, rt.sample_count()) if rt.closed else clampi(k, 0, rt.sample_count() - 1)


## Signed angle (rad, + = left about +Y) from [param forward] to [param to], both flattened onto the horizontal plane.
static func _heading_error(forward: Vector3, to: Vector3) -> float:
	var f := Vector3(forward.x, 0.0, forward.z)
	var t := Vector3(to.x, 0.0, to.z)
	if f.length_squared() < EPSILON_SQ or t.length_squared() < EPSILON_SQ:
		return 0.0
	return atan2(f.cross(t).y, f.dot(t))
