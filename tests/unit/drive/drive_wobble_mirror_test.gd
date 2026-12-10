extends GdUnitTestSuite
## Core-rebuild story 050 (story 020 owner decision 2026-12-04; Driving & Drift GDD 4.11): on a mirrored course the rubble
## wobble's sign flips (`yaw_rate -= bump_yaw x sin(phase)`), and only the wobble: a mirrored kart steering the mirrored way
## yaws the exact negation of the unmirrored kart, and the unmirrored wobble is still bump_yaw x sin(phase).
## Mutants killed (story 050 Implementation Notes): drop the sign -> test_mirrored_kart_with_mirrored_steer_yaws_the_negation;
## apply it to ground_yaw_rate -> the same test (its steer is not 0); flip it when not mirrored ->
## test_unmirrored_wobble_is_bump_yaw_times_sin_phase.

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")
const Fixtures = preload("res://tests/unit/drive/drive_fixtures.gd")

## Fixed step (ADR-0001 section 5).
const DT: float = 1.0 / 60.0
## Grounded rubble steps per run: the sine passes through both signs.
const TICKS: int = 240
## A steer that turns without starting a drift (the drift input stays 0).
const STEER: float = 0.3
## Speeds (m/s) cycled through a run: inside the Cart's range, not GDD numbers.
const SPEEDS: Array[float] = [15.6, 9.0, 21.0, 4.5]
## Float compare slack for values computed by two different expressions (double precision).
const EPS: float = 1e-12

var _states: Array[DriveState] = []


func before() -> void:
	assert_str(_GUARD.problem()).is_empty()


func after() -> void:
	for state in _states:
		state.dispose()
	_states.clear()


func _make(mirror: bool) -> DriveState:
	var packed: Dictionary = Fixtures.packed(KartDataLoader.CART_PATH)
	if mirror:
		packed["mirror"] = true
	var state: DriveState = DriveState.create(packed)
	assert_object(state).is_not_null()
	_states.append(state)
	return state


func _run(state: DriveState, steer: float) -> PackedFloat64Array:
	var yaws := PackedFloat64Array()
	var rubble: int = Fixtures.surface_id(&"rubble")
	for i in TICKS:
		state.set_snapshot(SPEEDS[i % SPEEDS.size()], true, Vector3.UP)
		state.drive(Fixtures.row(steer, 1.0, 0.0), rubble, DT)
		yaws.append(state.get_yaw_rate())
	return yaws


func test_mirror_key_sets_the_wobble_sign() -> void:
	assert_float(_make(false).get_wobble_sign()).is_equal(1.0)
	assert_float(_make(true).get_wobble_sign()).is_equal(-1.0)


func test_mirrored_wobble_alone_is_the_exact_negation() -> void:
	# Arrange / Act: no steer, so the yaw is the wobble alone.
	var plain: PackedFloat64Array = _run(_make(false), 0.0)
	var mirrored: PackedFloat64Array = _run(_make(true), 0.0)
	# Assert
	var nonzero: int = 0
	for i in TICKS:
		assert_bool(mirrored[i] == -plain[i]).override_failure_message("tick %d: %s vs %s" % [i, mirrored[i], plain[i]]).is_true()
		nonzero += 1 if plain[i] != 0.0 else 0
	assert_int(nonzero).is_greater(0)


func test_mirrored_kart_with_mirrored_steer_yaws_the_negation() -> void:
	# Arrange / Act: the reflection of a steering kart on rubble is the mirrored kart steering the other way.
	var plain: PackedFloat64Array = _run(_make(false), STEER)
	var mirrored: PackedFloat64Array = _run(_make(true), -STEER)
	# Assert
	for i in TICKS:
		assert_float(mirrored[i]).override_failure_message("tick %d" % i).is_equal_approx(-plain[i], EPS)


func test_unmirrored_wobble_is_bump_yaw_times_sin_phase() -> void:
	# Arrange
	var state: DriveState = _make(false)
	var bump_yaw: float = Fixtures.surface_set().type_of(&"rubble").bump_yaw
	assert_float(bump_yaw).is_greater(0.0)
	var rubble: int = Fixtures.surface_id(&"rubble")
	for i in TICKS:
		# Act
		state.set_snapshot(SPEEDS[i % SPEEDS.size()], true, Vector3.UP)
		state.drive(Fixtures.row(0.0, 1.0, 0.0), rubble, DT)
		# Assert: the sign GDD 4.11 gives the unmirrored course.
		assert_float(state.get_yaw_rate()).is_equal_approx(bump_yaw * sin(state.get_surface_phase()), EPS)
