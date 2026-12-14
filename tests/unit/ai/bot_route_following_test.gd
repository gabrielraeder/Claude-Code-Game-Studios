extends GdUnitTestSuite
## Core-rebuild story 054: CoreBotDriver route following, braking and the shortcut entry rule (Course Data AC17 entry part),
## on hand-built CourseRoute fixtures (no track, no native sim). Steer > 0 is left (Driving & Drift 3.1).

const CoreBotDriver = preload("res://src/ai/bot_driver.gd")
const BotTuning = preload("res://src/ai/bot_tuning.gd")

## Fixture sizes (boundary values of the fixtures, not tuning).
const STRAIGHT_SAMPLES: int = 200
const TURN_AT: int = 30
const FORK_ALONG: float = 50.0
const MERGE_ALONG: float = 100.0
const BRANCH_OFFSET_X: float = 5.0
const FAST: float = 25.0
const SLOW: float = 10.0


## A route along -Z from the origin, 1 m spacing; with [param turn_at] > 0 it turns 90 degrees right (+X) there.
static func _route(samples: int, turn_at: int = 0, closed: bool = true, offset_x: float = 0.0) -> CourseRoute:
	var rt := CourseRoute.new()
	rt.kind = CourseRoute.KIND_MAIN if closed else CourseRoute.KIND_BRANCH
	rt.closed = closed
	rt.spacing = 1.0
	rt.length = float(samples - 1)
	for i in samples:
		if turn_at > 0 and i > turn_at:
			rt.pos.append(Vector3(float(i - turn_at), 0.0, -float(turn_at)))
			rt.tangent.append(Vector3(1.0, 0.0, 0.0))
		else:
			rt.pos.append(Vector3(offset_x, 0.0, -float(i)))
			rt.tangent.append(Vector3(0.0, 0.0, -1.0))
	return rt


## Main straight plus one branch beside it from FORK_ALONG to MERGE_ALONG (route 1).
static func _forked(min_speed: float = 0.0) -> Array:
	var branch: CourseRoute = _route(int(MERGE_ALONG - FORK_ALONG) + 1, 0, false, BRANCH_OFFSET_X)
	for i in branch.pos.size():
		branch.pos[i] = Vector3(BRANCH_OFFSET_X, 0.0, -(FORK_ALONG + float(i)))
	branch.branch_type = &"shortcut"
	branch.fork_route = 0
	branch.fork_along = FORK_ALONG
	branch.merge_route = 0
	branch.merge_along = MERGE_ALONG
	branch.min_speed = min_speed
	return [_route(STRAIGHT_SAMPLES), branch]


## One snapshot row (slot 0) at [param at], facing -Z (identity basis), moving at [param speed].
static func _snap(at: Vector3, speed: float) -> PackedFloat32Array:
	var s := PackedFloat32Array()
	s.resize(RaceLayout.SNAP_STRIDE)
	s[RaceLayout.SNAP_POS] = at.x
	s[RaceLayout.SNAP_POS + 1] = at.y
	s[RaceLayout.SNAP_POS + 2] = at.z
	s[RaceLayout.SNAP_BASIS] = 1.0
	s[RaceLayout.SNAP_BASIS + 4] = 1.0
	s[RaceLayout.SNAP_BASIS + 8] = 1.0
	s[RaceLayout.SNAP_SPEED] = speed
	return s


static func _driver(routes: Array, chance: float) -> CoreBotDriver:
	var persona := BotPersonality.new()
	persona.shortcut_chance = chance
	return CoreBotDriver.new(routes, 0, BotTuning.new(), PackedInt32Array([0]), [persona], 7)


static func _rows() -> PackedFloat32Array:
	var rows := PackedFloat32Array()
	rows.resize(RaceLayout.DRIVER_STRIDE)
	return rows


func test_bot_right_of_the_route_steers_left_with_full_throttle() -> void:
	# Arrange: a straight route, the kart 3 m right (+X) of it, slow.
	var bots: CoreBotDriver = _driver([_route(STRAIGHT_SAMPLES)], 0.0)
	var rows := _rows()
	# Act
	bots.fill_rows(_snap(Vector3(3.0, 0.0, -10.0), SLOW), rows)
	# Assert
	assert_float(rows[RaceLayout.DRIVER_STEER]).is_greater(0.0)
	assert_float(rows[RaceLayout.DRIVER_THROTTLE]).is_equal(1.0)
	assert_float(rows[RaceLayout.DRIVER_BRAKE]).is_equal(0.0)


func test_bot_left_of_the_route_steers_right() -> void:
	var bots: CoreBotDriver = _driver([_route(STRAIGHT_SAMPLES)], 0.0)
	var rows := _rows()
	bots.fill_rows(_snap(Vector3(-3.0, 0.0, -10.0), SLOW), rows)
	assert_float(rows[RaceLayout.DRIVER_STEER]).is_less(0.0)


func test_bot_fast_before_a_sharp_turn_brakes() -> void:
	# Arrange: a 90 degree turn 10 m ahead, inside brake_look_m, above slow_speed.
	var bots: CoreBotDriver = _driver([_route(STRAIGHT_SAMPLES, TURN_AT)], 0.0)
	var rows := _rows()
	# Act
	bots.fill_rows(_snap(Vector3(0.0, 0.0, -20.0), FAST), rows)
	# Assert
	assert_float(rows[RaceLayout.DRIVER_BRAKE]).is_equal(1.0)
	assert_float(rows[RaceLayout.DRIVER_THROTTLE]).is_equal(0.0)


func test_bot_slow_before_a_sharp_turn_keeps_the_throttle() -> void:
	var bots: CoreBotDriver = _driver([_route(STRAIGHT_SAMPLES, TURN_AT)], 0.0)
	var rows := _rows()
	bots.fill_rows(_snap(Vector3(0.0, 0.0, -20.0), SLOW), rows)
	assert_float(rows[RaceLayout.DRIVER_THROTTLE]).is_equal(1.0)
	assert_float(rows[RaceLayout.DRIVER_BRAKE]).is_equal(0.0)


func test_bot_with_a_planned_shortcut_enters_it_at_the_fork() -> void:
	# Arrange: shortcut_chance 1 plans every branch.
	var bots: CoreBotDriver = _driver(_forked(), 1.0)
	var rows := _rows()
	# Act: one tick before the fork, one past it.
	bots.fill_rows(_snap(Vector3(0.0, 0.0, -(FORK_ALONG - 2.0)), FAST), rows)
	bots.fill_rows(_snap(Vector3(0.0, 0.0, -(FORK_ALONG + 1.0)), FAST), rows)
	# Assert
	assert_int(bots.route_of(0)).is_equal(1)
	assert_int(bots.entries.size()).is_equal(1)
	assert_str(String(bots.entries[0]["verdict"])).is_equal(String(CoreBotDriver.ENTERED))


func test_bot_without_a_plan_skips_the_shortcut() -> void:
	var bots: CoreBotDriver = _driver(_forked(), 0.0)
	var rows := _rows()
	bots.fill_rows(_snap(Vector3(0.0, 0.0, -(FORK_ALONG - 2.0)), FAST), rows)
	bots.fill_rows(_snap(Vector3(0.0, 0.0, -(FORK_ALONG + 1.0)), FAST), rows)
	assert_int(bots.route_of(0)).is_equal(0)
	assert_str(String(bots.entries[0]["verdict"])).is_equal(String(CoreBotDriver.SKIPPED))


func test_bot_below_the_shortcut_min_speed_is_refused_entry() -> void:
	# Arrange: the branch needs 20 m/s; the kart does 10.
	var bots: CoreBotDriver = _driver(_forked(20.0), 1.0)
	var rows := _rows()
	bots.fill_rows(_snap(Vector3(0.0, 0.0, -(FORK_ALONG - 2.0)), SLOW), rows)
	bots.fill_rows(_snap(Vector3(0.0, 0.0, -(FORK_ALONG + 1.0)), SLOW), rows)
	assert_int(bots.route_of(0)).is_equal(0)
	assert_str(String(bots.entries[0]["verdict"])).is_equal(String(CoreBotDriver.REFUSED))


func test_bot_on_a_branch_with_a_mover_and_no_timing_is_refused_entry() -> void:
	var routes: Array = _forked()
	var br: CourseRoute = routes[1]
	br.span_from = PackedFloat32Array([10.0])
	br.span_to = PackedFloat32Array([20.0])
	br.span_kind = PackedInt32Array([CourseRoute.SPAN_MOVER])
	br.span_ref = PackedInt32Array([0])
	br.span_value = PackedFloat32Array([0.0])
	var bots: CoreBotDriver = _driver(routes, 1.0)
	assert_bool(bots.entry_allowed(1, FAST, 0.0)).is_false()
	bots.mover_open = func(_id: int, _along: float) -> bool: return true
	assert_bool(bots.entry_allowed(1, FAST, 0.0)).is_true()


func test_bot_at_the_end_of_a_branch_rejoins_main_at_the_merge() -> void:
	var bots: CoreBotDriver = _driver(_forked(), 1.0)
	var rows := _rows()
	bots.fill_rows(_snap(Vector3(0.0, 0.0, -(FORK_ALONG - 2.0)), FAST), rows)
	bots.fill_rows(_snap(Vector3(0.0, 0.0, -(FORK_ALONG + 1.0)), FAST), rows)
	bots.fill_rows(_snap(Vector3(BRANCH_OFFSET_X, 0.0, -(MERGE_ALONG - 20.0)), FAST), rows)
	bots.fill_rows(_snap(Vector3(BRANCH_OFFSET_X, 0.0, -MERGE_ALONG), FAST), rows)
	assert_int(bots.route_of(0)).is_equal(0)


func test_same_seed_gives_the_same_plan_and_rows() -> void:
	var a: CoreBotDriver = _driver(_forked(), 0.5)
	var b: CoreBotDriver = _driver(_forked(), 0.5)
	var ra := _rows()
	var rb := _rows()
	for k in 4:
		var at := Vector3(1.0, 0.0, -(FORK_ALONG - 2.0 + 3.0 * k))
		a.fill_rows(_snap(at, FAST), ra)
		b.fill_rows(_snap(at, FAST), rb)
		assert_array(Array(ra)).is_equal(Array(rb))
	for lap in 8:
		assert_bool(a.planned(0, 1, lap)).is_equal(b.planned(0, 1, lap))


func test_different_race_seed_changes_the_shortcut_plan() -> void:
	# Arrange: two drivers that differ only in the race seed.
	var persona := BotPersonality.new()
	persona.shortcut_chance = 0.5
	var a: CoreBotDriver = CoreBotDriver.new(_forked(), 0, BotTuning.new(), PackedInt32Array([0]), [persona], 7)
	var b: CoreBotDriver = CoreBotDriver.new(_forked(), 0, BotTuning.new(), PackedInt32Array([0]), [persona], 8)
	# Act: the plans of 32 laps.
	var differ: int = 0
	for lap in 32:
		differ += 1 if a.planned(0, 1, lap) != b.planned(0, 1, lap) else 0
	# Assert
	assert_int(differ).is_greater(0)
