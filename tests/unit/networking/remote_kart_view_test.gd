extends GdUnitTestSuite
## Core-rebuild story 046, RemoteKartView and RemoteKartSet (ADR-0006 section 8, Validation Criteria 4; ADR-0003 v4
## contact_eligible; ADR-0007 set_remote rows). One block per acceptance criterion: interpolate and cap, teleport epoch,
## events once, ordering; then the set. Times are injected; nothing reads a clock, a file or a random number.
##
## Fixture choice: TICK_DT is 1/64 s, a dyadic stand-in for SIM_DT (1/60), and positions and velocities are small dyadic
## numbers, so every lerp and extrapolation result below is exact in float32 and float64. Rotations are compared with
## is_equal_approx (slerp is not exact).

## ADR-0006 "Sync parameters" values (NetConfig fields; contact_extrapolation_max since story 047), passed to the
## constructor.
const BUFFER_SIZE: int = 40
const MAX_EXTRAPOLATION: float = 0.25
const CONTACT_EXTRAPOLATION_MAX: float = 0.1
## Dyadic stand-in for SIM_DT (see the header).
const TICK_DT: float = 0.015625
## A ring small enough to overflow in a test.
const SMALL_BUFFER: int = 4
## 2^-10 s: a step either side of a time boundary, exact in binary.
const MARGIN: float = 0.0009765625

const SLOT: int = 3
const OTHER_SLOT: int = 9
const SIM: int = RemoteKartView.Consumer.SIM
const PRES: int = RemoteKartView.Consumer.PRESENTATION

## Interpolation pair a (tick 64) and b (tick 66), and the exact midpoint values at tick 65.
const POS_A: Vector3 = Vector3(0.0, 0.0, 0.0)
const POS_B: Vector3 = Vector3(4.0, 2.0, -8.0)
const POS_MID: Vector3 = Vector3(2.0, 1.0, -4.0)
const VEL_A: Vector3 = Vector3(2.0, 0.0, 0.0)
const VEL_B: Vector3 = Vector3(6.0, 0.0, 4.0)
const VEL_MID: Vector3 = Vector3(4.0, 0.0, 2.0)
const SPEED_A: float = 2.0
const SPEED_B: float = 6.0
const SPEED_MID: float = 4.0
const DIST_A: float = 10.0
const DIST_B: float = 14.0
const DIST_MID: float = 12.0
const STEER_A: float = -0.5
const STEER_B: float = 0.5
const STEER_MID: float = 0.0
const THROTTLE_A: float = 0.5
const THROTTLE_B: float = 1.0
const THROTTLE_MID: float = 0.75
## Yaw of b; the midpoint slerp is half of it.
const YAW_B: float = PI / 2.0
## Discrete fields of a and b: the sample takes a's.
const LAP_A: int = 1
const LAP_B: int = 2
const DRIFT_A: int = 3
const DRIFT_B: int = 5
const SURFACE_A: int = 4
const SURFACE_B: int = 7
const BOOST_A: float = 1.5
const BOOST_B: float = 0.5
const SPIN_A: float = 0.75
const SPIN_B: float = 0.25

## Quarter-point pair (gap 1): T64 POS_A to T68 POS_B, sampled at tick 65 (w = 0.25).
const POS_QUARTER: Vector3 = Vector3(1.0, 0.5, -2.0)
## Wrapped ring (gap 2): a record per 4 ticks from 64 to 84, x = tick - 64; tick 78 is between 76 and 80 across the seam.
const SEAM_FIRST_TICK: int = 64
const SEAM_STEP: int = 4
const SEAM_RECORDS: int = 6
const POS_SEAM_MID: Vector3 = Vector3(14.0, 0.0, 0.0)
const POS_SEAM_OLDEST: Vector3 = Vector3(8.0, 0.0, 0.0)
const POS_SEAM_EXTRAP: Vector3 = Vector3(21.0, 0.0, -0.5)
## A rotation that is not unit length, and one that is not finite (push refusals).
const ROT_NOT_UNIT: Quaternion = Quaternion(0.0, 0.0, 0.0, 2.0)
## Sentinel written into buffers before a refused call (nothing may overwrite it), and into out.events before EMPTY.
const FILL: float = 7.0
const EVENTS_FILL: int = 0xFF

## Extrapolation: from POS_A along VEL_X; 0.125 s is inside the cap, 0.75 s and 2 s past it.
const VEL_X: Vector3 = Vector3(8.0, 0.0, -4.0)
const EXTRAP_SHORT: float = 0.125
const EXTRAP_LONG: float = 0.75
const EXTRAP_VERY_LONG: float = 2.0
const POS_AT_SHORT: Vector3 = Vector3(1.0, 0.0, -0.5)
const POS_AT_CAP: Vector3 = Vector3(2.0, 0.0, -1.0)

## Teleport fixtures: a far position (the jump) and a second one after it.
const POS_A2: Vector3 = Vector3(1.0, 0.0, 0.0)
const POS_FAR: Vector3 = Vector3(100.0, 4.0, 60.0)
const POS_FAR2: Vector3 = Vector3(102.0, 4.0, 60.0)
const POS_FAR_MID: Vector3 = Vector3(101.0, 4.0, 60.0)

## Event bits (any 8-bit values; distinct bits so an OR is visible).
const EV_1: int = 1
const EV_2: int = 2
const EV_4: int = 4
const EV_8: int = 8

## Record ticks (two sim ticks apart, as at send_hz 30).
const T64: int = 64
const T66: int = 66
const T68: int = 68
const T70: int = 70
const T72: int = 72


func _view(size: int = BUFFER_SIZE) -> RemoteKartView:
	return RemoteKartView.new(SLOT, size, MAX_EXTRAPOLATION, CONTACT_EXTRAPOLATION_MAX, TICK_DT)


func _rec(tick: int, epoch: int, pos: Vector3, vel: Vector3, events: int = 0, slot: int = SLOT) -> NetKartRecord:
	var r := NetKartRecord.new()
	r.slot = slot
	r.tick = tick
	r.teleport_epoch = epoch
	r.position = pos
	r.velocity = vel
	r.events = events
	return r


func _t(tick: int) -> float:
	return float(tick) * TICK_DT


# --- AC 1: interpolate and cap -------------------------------------------------------------------------------------

func test_interpolation_midpoint_lerps_position_velocity_and_slerps_rotation() -> void:
	# Arrange
	var v := _view()
	var a := _rec(T64, 0, POS_A, VEL_A)
	a.speed = SPEED_A
	a.distance = DIST_A
	a.steer = STEER_A
	a.throttle = THROTTLE_A
	a.lap = LAP_A
	a.drift_state = DRIFT_A
	a.surface_id = SURFACE_A
	a.boost = BOOST_A
	a.spin = SPIN_A
	a.grounded = true
	a.sinking = true
	a.hop_airborne = true
	a.position_clamped = true
	var b := _rec(T66, 0, POS_B, VEL_B)
	b.rotation = Quaternion(Vector3.UP, YAW_B)
	b.speed = SPEED_B
	b.distance = DIST_B
	b.steer = STEER_B
	b.throttle = THROTTLE_B
	b.lap = LAP_B
	b.drift_state = DRIFT_B
	b.surface_id = SURFACE_B
	b.boost = BOOST_B
	b.spin = SPIN_B
	v.push(a)
	v.push(b)
	var out := NetKartRecord.new()
	# Act
	var state: int = v.sample(_t(T64 + 1), SIM, out)
	# Assert
	assert_int(state).is_equal(RemoteKartView.SampleState.INTERPOLATED)
	assert_vector(out.position).is_equal(POS_MID)
	assert_vector(out.velocity).is_equal(VEL_MID)
	assert_float(out.speed).is_equal(SPEED_MID)
	assert_float(out.distance).is_equal(DIST_MID)
	assert_float(out.steer).is_equal(STEER_MID)
	assert_float(out.throttle).is_equal(THROTTLE_MID)
	var half := Quaternion(Vector3.UP, YAW_B / 2.0)
	assert_bool(out.rotation.is_equal_approx(half)).is_true()
	assert_bool(out.basis.is_equal_approx(Basis(half))).is_true()
	assert_int(out.lap).is_equal(LAP_A)
	assert_int(out.drift_state).is_equal(DRIFT_A)
	assert_int(out.surface_id).is_equal(SURFACE_A)
	assert_float(out.boost).is_equal(BOOST_A)
	assert_float(out.spin).is_equal(SPIN_A)
	assert_bool(out.grounded).is_true()
	assert_bool(out.sinking).is_true()
	assert_bool(out.hop_airborne).is_true()
	assert_bool(out.position_clamped).is_true()
	assert_float(v.extrapolated_for).is_equal(0.0)
	assert_bool(v.contact_eligible(state)).is_true()
	assert_int(v.lap_at(_t(T64 + 1))).is_equal(LAP_A)
	assert_int(v.lap_at(_t(T66))).is_equal(LAP_B)


func test_extrapolation_runs_along_velocity_then_stops_at_max_extrapolation() -> void:
	# Arrange
	var v := _view()
	var r := _rec(T64, 0, POS_A, VEL_X)
	r.rotation = Quaternion(Vector3.UP, YAW_B)
	v.push(r)
	var out := NetKartRecord.new()
	# Act / Assert: inside the cap
	var state: int = v.sample(_t(T64) + EXTRAP_SHORT, SIM, out)
	assert_int(state).is_equal(RemoteKartView.SampleState.EXTRAPOLATED)
	assert_vector(out.position).is_equal(POS_AT_SHORT)
	assert_float(v.extrapolated_for).is_equal(EXTRAP_SHORT)
	# past the cap: the position stops at POS_A + VEL_X x MAX_EXTRAPOLATION, extrapolated_for is uncapped
	state = v.sample(_t(T64) + EXTRAP_LONG, SIM, out)
	assert_int(state).is_equal(RemoteKartView.SampleState.EXTRAPOLATED)
	assert_vector(out.position).is_equal(POS_AT_CAP)
	assert_float(v.extrapolated_for).is_equal(EXTRAP_LONG)
	v.sample(_t(T64) + EXTRAP_VERY_LONG, SIM, out)
	assert_vector(out.position).is_equal(POS_AT_CAP)
	# orientation and velocity are held
	assert_bool(out.rotation.is_equal_approx(r.rotation)).is_true()
	assert_vector(out.velocity).is_equal(VEL_X)


func test_contact_eligibility_drops_past_contact_extrapolation_max() -> void:
	# Arrange
	var v := _view()
	v.push(_rec(T64, 0, POS_A, VEL_X))
	var out := NetKartRecord.new()
	# Act / Assert
	var state: int = v.sample(_t(T64), SIM, out)
	assert_bool(v.contact_eligible(state)).is_true()
	state = v.sample(_t(T64) + CONTACT_EXTRAPOLATION_MAX - MARGIN, SIM, out)
	assert_int(state).is_equal(RemoteKartView.SampleState.EXTRAPOLATED)
	assert_bool(v.contact_eligible(state)).is_true()
	state = v.sample(_t(T64) + CONTACT_EXTRAPOLATION_MAX + MARGIN, SIM, out)
	assert_int(state).is_equal(RemoteKartView.SampleState.EXTRAPOLATED)
	assert_bool(v.contact_eligible(state)).is_false()


func test_stale_view_reports_stale_is_ineligible_and_stops_at_the_cap() -> void:
	# Arrange
	var v := _view()
	v.push(_rec(T64, 0, POS_A, VEL_X))
	var out := NetKartRecord.new()
	# Act
	v.mark_stale()
	var state: int = v.sample(_t(T64) + MARGIN, SIM, out)
	# Assert: ineligible even inside the contact window
	assert_int(state).is_equal(RemoteKartView.SampleState.STALE)
	assert_bool(v.contact_eligible(state)).is_false()
	state = v.sample(_t(T64) + EXTRAP_LONG, SIM, out)
	assert_int(state).is_equal(RemoteKartView.SampleState.STALE)
	assert_vector(out.position).is_equal(POS_AT_CAP)
	assert_bool(v.push(_rec(T66, 0, POS_B, VEL_B))).is_false()
	assert_bool(v.is_stale()).is_true()


func test_empty_view_reports_empty_and_is_ineligible() -> void:
	# Arrange
	var v := _view()
	var out := NetKartRecord.new()
	# Act
	var state: int = v.sample(_t(T64), SIM, out)
	# Assert
	assert_int(state).is_equal(RemoteKartView.SampleState.EMPTY)
	assert_bool(v.contact_eligible(state)).is_false()
	assert_int(out.events).is_equal(0)
	assert_int(v.lap_at(_t(T64))).is_equal(-1)


func test_before_oldest_holds_oldest_and_bad_calls_are_refused() -> void:
	# Arrange
	var v := _view()
	v.push(_rec(T64, 0, POS_A, VEL_A))
	v.push(_rec(T66, 0, POS_B, VEL_B))
	var out := NetKartRecord.new()
	# Act
	var state: int = v.sample(_t(T64) - EXTRAP_SHORT, SIM, out)
	# Assert: held 0.125 s before the oldest, past the 0.1 s cap on HELD (owner decision 2026-12-04), so ineligible
	assert_int(state).is_equal(RemoteKartView.SampleState.HELD)
	assert_vector(out.position).is_equal(POS_A)
	assert_float(v.held_for).is_equal(EXTRAP_SHORT)
	assert_bool(v.contact_eligible(state)).is_false()
	assert_int(v.sample(NAN, SIM, out)).is_equal(RemoteKartView.REFUSED)
	assert_int(v.sample(_t(T64), RemoteKartView.CONSUMER_COUNT, out)).is_equal(RemoteKartView.REFUSED)
	assert_bool(v.contact_eligible(RemoteKartView.REFUSED)).is_false()


# --- AC 2: teleport epoch ------------------------------------------------------------------------------------------

func test_epoch_change_holds_then_snaps() -> void:
	# Arrange
	var v := _view()
	v.push(_rec(T64, 0, POS_A, VEL_A))
	v.push(_rec(T68, 1, POS_FAR, VEL_A))
	var out := NetKartRecord.new()
	v.sample(_t(T64), SIM, out)
	# Act / Assert: held at a until b.t, never lerped toward the jump
	var state: int = v.sample(_t(T66), SIM, out)
	assert_int(state).is_equal(RemoteKartView.SampleState.HELD)
	assert_vector(out.position).is_equal(POS_A)
	assert_bool(v.teleported).is_false()
	v.sample(_t(T68) - MARGIN, SIM, out)
	assert_vector(out.position).is_equal(POS_A)
	# snaps at b.t and reports the teleport once
	state = v.sample(_t(T68), SIM, out)
	assert_int(state).is_equal(RemoteKartView.SampleState.INTERPOLATED)
	assert_vector(out.position).is_equal(POS_FAR)
	assert_bool(v.teleported).is_true()
	v.sample(_t(T68 + 1), SIM, out)
	assert_bool(v.teleported).is_false()


func test_epoch_change_snaps_when_the_flagged_record_was_dropped() -> void:
	# Arrange: epoch 2 -> 3 happened at tick 68, whose record was lost; 70 already carries epoch 3
	var v := _view()
	v.push(_rec(T64, 2, POS_A, VEL_A))
	v.push(_rec(T66, 2, POS_A2, VEL_A))
	v.push(_rec(T70, 3, POS_FAR, VEL_A))
	v.push(_rec(T72, 3, POS_FAR2, VEL_A))
	var out := NetKartRecord.new()
	v.sample(_t(T64), SIM, out)
	# Act / Assert: hold the last pre-jump record, no streak toward POS_FAR
	var state: int = v.sample(_t(T68), SIM, out)
	assert_int(state).is_equal(RemoteKartView.SampleState.HELD)
	assert_vector(out.position).is_equal(POS_A2)
	assert_bool(v.teleported).is_false()
	v.sample(_t(T70), SIM, out)
	assert_vector(out.position).is_equal(POS_FAR)
	assert_bool(v.teleported).is_true()
	state = v.sample(_t(T70 + 1), SIM, out)
	assert_int(state).is_equal(RemoteKartView.SampleState.INTERPOLATED)
	assert_vector(out.position).is_equal(POS_FAR_MID)
	assert_bool(v.teleported).is_false()


func test_first_record_is_a_teleport() -> void:
	# Arrange: epoch 0, the same value as an unset baseline
	var v := _view()
	v.push(_rec(T64, 0, POS_A, VEL_A))
	var out := NetKartRecord.new()
	# Act / Assert: once per consumer
	v.sample(_t(T64), SIM, out)
	assert_bool(v.teleported).is_true()
	v.sample(_t(T64), SIM, out)
	assert_bool(v.teleported).is_false()
	v.sample(_t(T64), PRES, out)
	assert_bool(v.teleported).is_true()
	# a following record with the same epoch is not a teleport
	v.push(_rec(T66, 0, POS_A2, VEL_A))
	v.sample(_t(T66), SIM, out)
	assert_bool(v.teleported).is_false()


func test_clear_resets_the_epoch_baselines() -> void:
	# Arrange
	var v := _view()
	v.push(_rec(T64, 5, POS_A, VEL_A))
	v.push(_rec(T66, 5, POS_A2, VEL_A))
	var out := NetKartRecord.new()
	v.sample(_t(T66), SIM, out)
	v.mark_stale()
	# Act
	v.clear()
	# Assert: empty, not stale, and the next record (same epoch, older tick, same events) is a fresh first record
	assert_int(v.buffered_count()).is_equal(0)
	assert_int(v.sample(_t(T66), SIM, out)).is_equal(RemoteKartView.SampleState.EMPTY)
	assert_bool(v.is_stale()).is_false()
	assert_bool(v.push(_rec(T64 - 1, 5, POS_B, VEL_A, EV_4))).is_true()
	v.sample(_t(T64), SIM, out)
	assert_bool(v.teleported).is_true()
	assert_int(out.events).is_equal(EV_4)


# --- AC 3: events once ---------------------------------------------------------------------------------------------

func test_events_are_reported_once_to_each_consumer() -> void:
	# Arrange
	var v := _view()
	v.push(_rec(T64, 0, POS_A, VEL_A, EV_1))
	v.push(_rec(T66, 0, POS_A2, VEL_A, EV_2))
	var out := NetKartRecord.new()
	# Act / Assert
	v.sample(_t(T64), SIM, out)
	assert_int(out.events).is_equal(EV_1)
	v.sample(_t(T64), SIM, out)
	assert_int(out.events).is_equal(0)
	v.sample(_t(T64 + 1), SIM, out)
	assert_int(out.events).is_equal(0)
	v.sample(_t(T64 + 1), PRES, out)
	assert_int(out.events).is_equal(EV_1)
	v.sample(_t(T66), SIM, out)
	assert_int(out.events).is_equal(EV_2)
	v.sample(_t(T66), PRES, out)
	assert_int(out.events).is_equal(EV_2)
	v.sample(_t(T70), PRES, out)
	assert_int(out.events).is_equal(0)
	v.sample(_t(T70), SIM, out)
	assert_int(out.events).is_equal(0)


func test_one_sample_passing_three_records_reports_their_or_once() -> void:
	# Arrange: 68 changes the epoch
	var v := _view()
	v.push(_rec(T64, 0, POS_A, VEL_A, EV_1))
	v.push(_rec(T66, 0, POS_A2, VEL_A, EV_2))
	v.push(_rec(T68, 1, POS_FAR, VEL_A, EV_4))
	v.push(_rec(T70, 1, POS_FAR2, VEL_A, EV_8))
	var out := NetKartRecord.new()
	# Act / Assert: before the oldest nothing is passed
	v.sample(_t(T64 - 1), SIM, out)
	assert_int(out.events).is_equal(0)
	assert_bool(v.teleported).is_false()
	v.sample(_t(T68), SIM, out)
	assert_int(out.events).is_equal(EV_1 | EV_2 | EV_4)
	assert_bool(v.teleported).is_true()
	v.sample(_t(T68 + 1), SIM, out)
	assert_int(out.events).is_equal(0)
	assert_bool(v.teleported).is_false()
	v.sample(_t(T70), SIM, out)
	assert_int(out.events).is_equal(EV_8)
	assert_bool(v.teleported).is_false()
	# the other consumer passes all four in one sample
	v.sample(_t(T70), PRES, out)
	assert_int(out.events).is_equal(EV_1 | EV_2 | EV_4 | EV_8)
	assert_bool(v.teleported).is_true()
	v.sample(_t(T70), PRES, out)
	assert_int(out.events).is_equal(0)


func test_sample_time_going_back_reports_nothing_twice() -> void:
	# Arrange
	var v := _view()
	v.push(_rec(T64, 0, POS_A, VEL_A, EV_1))
	v.push(_rec(T66, 0, POS_A2, VEL_A, EV_2))
	var out := NetKartRecord.new()
	# Act / Assert
	v.sample(_t(T66), SIM, out)
	assert_int(out.events).is_equal(EV_1 | EV_2)
	v.sample(_t(T64), SIM, out)
	assert_int(out.events).is_equal(0)
	v.sample(_t(T66), SIM, out)
	assert_int(out.events).is_equal(0)


func test_record_arriving_after_its_time_is_reported_at_the_next_sample() -> void:
	# Arrange
	var v := _view()
	v.push(_rec(T64, 0, POS_A, VEL_A, EV_1))
	var out := NetKartRecord.new()
	v.sample(_t(T70), SIM, out)
	assert_int(out.events).is_equal(EV_1)
	# Act: 66 arrives late (still newer than 64, so buffered)
	assert_bool(v.push(_rec(T66, 0, POS_A2, VEL_A, EV_2))).is_true()
	v.sample(_t(T70 + 1), SIM, out)
	# Assert
	assert_int(out.events).is_equal(EV_2)


func test_records_overwritten_before_sampling_are_still_reported_once() -> void:
	# Arrange: 7 records into a ring of 4; the first three are overwritten before any sample
	var v := _view(SMALL_BUFFER)
	var all_events: int = 0
	var last_tick: int = T64
	for k: int in 7:
		last_tick = T64 + 2 * k
		v.push(_rec(last_tick, 0, POS_A, VEL_A, EV_1 << k))
		all_events |= EV_1 << k
	var out := NetKartRecord.new()
	assert_int(v.buffered_count()).is_equal(SMALL_BUFFER)
	# Act / Assert
	v.sample(_t(last_tick), SIM, out)
	assert_int(out.events).is_equal(all_events)
	assert_bool(v.teleported).is_true()
	v.sample(_t(last_tick), SIM, out)
	assert_int(out.events).is_equal(0)
	v.sample(_t(last_tick), PRES, out)
	assert_int(out.events).is_equal(all_events)


# --- AC 4: ordering ------------------------------------------------------------------------------------------------

func test_duplicate_tick_is_ignored() -> void:
	# Arrange
	var v := _view()
	assert_bool(v.push(_rec(T64, 0, POS_A, VEL_A, EV_1))).is_true()
	# Act
	var accepted: bool = v.push(_rec(T64, 1, POS_FAR, VEL_A, EV_2))
	# Assert: refused, nothing of it is sampled or reported
	assert_bool(accepted).is_false()
	assert_int(v.buffered_count()).is_equal(1)
	var out := NetKartRecord.new()
	v.sample(_t(T64), SIM, out)
	assert_vector(out.position).is_equal(POS_A)
	assert_int(out.events).is_equal(EV_1)


func test_older_tick_is_ignored_and_leaves_the_epoch_baseline() -> void:
	# Arrange
	var v := _view()
	v.push(_rec(T66, 0, POS_A2, VEL_A, EV_1))
	# Act
	var accepted: bool = v.push(_rec(T64, 3, POS_FAR, VEL_A, EV_2))
	# Assert
	assert_bool(accepted).is_false()
	var out := NetKartRecord.new()
	var state: int = v.sample(_t(T64), SIM, out)
	assert_int(state).is_equal(RemoteKartView.SampleState.HELD)
	assert_vector(out.position).is_equal(POS_A2)
	v.sample(_t(T66), SIM, out)
	assert_int(out.events).is_equal(EV_1)
	# the refused epoch 3 did not become the baseline: 68 at epoch 0 is no teleport
	v.push(_rec(T68, 0, POS_A2, VEL_A))
	v.sample(_t(T68), SIM, out)
	assert_bool(v.teleported).is_false()


func test_record_for_another_slot_is_refused() -> void:
	var v := _view()
	assert_bool(v.push(_rec(T64, 0, POS_A, VEL_A, 0, OTHER_SLOT))).is_false()
	assert_int(v.buffered_count()).is_equal(0)


# --- RemoteKartSet -------------------------------------------------------------------------------------------------

const SET_SLOTS: Array[int] = [0, 2, 5, 7]


func _make_set(slots: Array[int] = SET_SLOTS) -> RemoteKartSet:
	return RemoteKartSet.new(PackedInt32Array(slots), BUFFER_SIZE, MAX_EXTRAPOLATION, CONTACT_EXTRAPOLATION_MAX, TICK_DT)


func _rows(s: RemoteKartSet) -> PackedFloat32Array:
	var rows := PackedFloat32Array()
	rows.resize(s.remote_count() * RaceLayout.REMOTE_STRIDE)
	return rows


func _states(s: RemoteKartSet) -> PackedByteArray:
	var states := PackedByteArray()
	states.resize(s.remote_count())
	return states


func _row_vec(rows: PackedFloat32Array, at: int) -> Vector3:
	return Vector3(rows[at], rows[at + 1], rows[at + 2])


func test_set_writes_set_remote_rows_in_slot_order() -> void:
	# Arrange
	var slots: Array[int] = [SLOT, OTHER_SLOT]
	var s := _make_set(slots)
	var r := _rec(T64, 0, POS_B, VEL_B, EV_2, SLOT)
	r.rotation = Quaternion(Vector3.UP, YAW_B)
	r.speed = SPEED_B
	r.distance = DIST_B
	r.lap = LAP_B
	s.push(r)
	s.push(_rec(T64, 0, POS_A, VEL_X, 0, OTHER_SLOT))
	var rows := _rows(s)
	var states := _states(s)
	# Act
	var mask: int = s.sample_into_packed(_t(T64), SIM, rows, states)
	# Assert
	assert_int(mask).is_equal((1 << SLOT) | (1 << OTHER_SLOT))
	assert_int(states[0]).is_equal(RemoteKartView.SampleState.INTERPOLATED)
	var basis := Basis(Quaternion(Vector3.UP, YAW_B))
	assert_vector(_row_vec(rows, RaceLayout.SNAP_POS)).is_equal(POS_B)
	assert_vector(_row_vec(rows, RaceLayout.SNAP_BASIS)).is_equal_approx(basis.x, Vector3.ONE * MARGIN)
	assert_vector(_row_vec(rows, RaceLayout.SNAP_BASIS + 3)).is_equal_approx(basis.y, Vector3.ONE * MARGIN)
	assert_vector(_row_vec(rows, RaceLayout.SNAP_BASIS + 6)).is_equal_approx(basis.z, Vector3.ONE * MARGIN)
	assert_vector(_row_vec(rows, RaceLayout.SNAP_VEL)).is_equal(VEL_B)
	assert_float(rows[RaceLayout.SNAP_SPEED]).is_equal(SPEED_B)
	assert_vector(_row_vec(rows, RaceLayout.REMOTE_STRIDE + RaceLayout.SNAP_POS)).is_equal(POS_A)
	assert_vector(_row_vec(rows, RaceLayout.REMOTE_STRIDE + RaceLayout.SNAP_VEL)).is_equal(VEL_X)
	# the rest of the sample (broadphase distance, lap, once-only events) is read through sampled()
	assert_float(s.sampled(SLOT).distance).is_equal(DIST_B)
	assert_int(s.sampled(SLOT).lap).is_equal(LAP_B)
	assert_int(s.sampled(SLOT).events).is_equal(EV_2)
	assert_bool(s.view_for_slot(SLOT).teleported).is_true()


func test_set_mask_drops_stale_empty_and_over_extrapolated_karts() -> void:
	# Arrange: slot 0 over-extrapolated, 2 empty, 5 stale (fresh record), 7 held before its oldest (eligible)
	var s := _make_set()
	var t: float = _t(T64) + CONTACT_EXTRAPOLATION_MAX + MARGIN
	s.push(_rec(T64, 0, POS_A, VEL_X, 0, 0))
	s.push(_rec(T70, 0, POS_A, VEL_X, 0, 5))
	s.push(_rec(T72, 0, POS_A, VEL_X, 0, 7))
	assert_bool(s.mark_stale(5)).is_true()
	var rows := _rows(s)
	var states := _states(s)
	# Act
	var mask: int = s.sample_into_packed(t, SIM, rows, states)
	# Assert
	assert_int(mask).is_equal(1 << 7)
	assert_int(states[0]).is_equal(RemoteKartView.SampleState.EXTRAPOLATED)
	assert_int(states[1]).is_equal(RemoteKartView.SampleState.EMPTY)
	assert_int(states[2]).is_equal(RemoteKartView.SampleState.STALE)
	assert_int(states[3]).is_equal(RemoteKartView.SampleState.HELD)
	# the EMPTY row is finite: zero position, identity basis
	var empty_row: int = RaceLayout.REMOTE_STRIDE
	assert_vector(_row_vec(rows, empty_row + RaceLayout.SNAP_POS)).is_equal(Vector3.ZERO)
	assert_vector(_row_vec(rows, empty_row + RaceLayout.SNAP_BASIS)).is_equal(Vector3.RIGHT)
	assert_vector(_row_vec(rows, empty_row + RaceLayout.SNAP_BASIS + 3)).is_equal(Vector3.UP)
	assert_vector(_row_vec(rows, empty_row + RaceLayout.SNAP_BASIS + 6)).is_equal(Vector3.BACK)


func test_set_sim_and_presentation_cursors_are_independent() -> void:
	# Arrange
	var s := _make_set()
	s.push(_rec(T64, 0, POS_A, VEL_A, EV_8, 2))
	var rows := _rows(s)
	var states := _states(s)
	# Act / Assert
	s.sample_into_packed(_t(T64), SIM, rows, states)
	assert_int(s.sampled(2).events).is_equal(EV_8)
	s.sample_into_packed(_t(T64), SIM, rows, states)
	assert_int(s.sampled(2).events).is_equal(0)
	var out := NetKartRecord.new()
	s.view_for_slot(2).sample(_t(T64), PRES, out)
	assert_int(out.events).is_equal(EV_8)


func test_set_refuses_bad_buffers_and_unknown_slots() -> void:
	# Arrange
	var s := _make_set()
	var rows := _rows(s)
	var states := _states(s)
	var short_rows := PackedFloat32Array()
	short_rows.resize(RaceLayout.REMOTE_STRIDE)
	# Act / Assert
	assert_int(s.sample_into_packed(_t(T64), SIM, short_rows, states)).is_equal(RemoteKartSet.REFUSED)
	assert_int(s.sample_into_packed(_t(T64), SIM, rows, PackedByteArray())).is_equal(RemoteKartSet.REFUSED)
	assert_int(s.sample_into_packed(_t(T64), RemoteKartView.CONSUMER_COUNT, rows, states)).is_equal(RemoteKartSet.REFUSED)
	assert_int(s.sample_into_packed(INF, SIM, rows, states)).is_equal(RemoteKartSet.REFUSED)
	assert_bool(s.push(_rec(T64, 0, POS_A, VEL_A, 0, SLOT))).is_false()
	assert_object(s.view_for_slot(SLOT)).is_null()
	assert_object(s.sampled(RaceLayout.MAX_SLOTS)).is_null()
	assert_bool(s.mark_stale(SLOT)).is_false()


func test_set_clear_resets_every_view() -> void:
	# Arrange
	var s := _make_set()
	s.push(_rec(T66, 4, POS_A, VEL_A, 0, 0))
	s.push(_rec(T66, 4, POS_A, VEL_A, 0, 7))
	s.mark_stale(7)
	# Act
	s.clear()
	# Assert: every view empty, not stale, and an older tick at the same epoch is accepted as a new first record
	assert_int(s.view_for_slot(0).buffered_count()).is_equal(0)
	assert_bool(s.view_for_slot(7).is_stale()).is_false()
	assert_bool(s.push(_rec(T64, 4, POS_A, VEL_A, 0, 7))).is_true()
	var out := NetKartRecord.new()
	s.view_for_slot(7).sample(_t(T64), SIM, out)
	assert_bool(s.view_for_slot(7).teleported).is_true()


# --- Review revise (story 046): QL gaps 1-13, LP3, LP8, LP9 ------------------------------------------------------

func test_interpolation_at_quarter_point_uses_elapsed_fraction() -> void:
	# Arrange
	var v := _view()
	v.push(_rec(T64, 0, POS_A, VEL_A))
	v.push(_rec(T68, 0, POS_B, VEL_A))
	var out := NetKartRecord.new()
	# Act
	var state: int = v.sample(_t(T64 + 1), SIM, out)
	# Assert
	assert_int(state).is_equal(RemoteKartView.SampleState.INTERPOLATED)
	assert_vector(out.position).is_equal(POS_QUARTER)


func test_wrapped_ring_interpolates_and_extrapolates_across_the_seam() -> void:
	# Arrange: 6 records into a ring of 4; 72 and 76 sit at the end of the array, 80 and 84 at its start
	var v := _view(SMALL_BUFFER)
	var last_tick: int = SEAM_FIRST_TICK
	for k: int in SEAM_RECORDS:
		last_tick = SEAM_FIRST_TICK + SEAM_STEP * k
		v.push(_rec(last_tick, 0, Vector3(float(last_tick - SEAM_FIRST_TICK), 0.0, 0.0), VEL_X))
	var out := NetKartRecord.new()
	# Act / Assert: between 76 and 80 (across the seam)
	var state: int = v.sample(_t(T64 + 14), SIM, out)
	assert_int(state).is_equal(RemoteKartView.SampleState.INTERPOLATED)
	assert_vector(out.position).is_equal(POS_SEAM_MID)
	# past the newest (84)
	state = v.sample(_t(last_tick) + EXTRAP_SHORT, SIM, out)
	assert_int(state).is_equal(RemoteKartView.SampleState.EXTRAPOLATED)
	assert_vector(out.position).is_equal(POS_SEAM_EXTRAP)
	# before the oldest held (72)
	state = v.sample(_t(T70), PRES, out)
	assert_int(state).is_equal(RemoteKartView.SampleState.HELD)
	assert_vector(out.position).is_equal(POS_SEAM_OLDEST)


func test_contact_eligible_at_exactly_contact_extrapolation_max() -> void:
	# Arrange: a record at tick 0 (one above NO_TICK), so t - newest.t is exactly CONTACT_EXTRAPOLATION_MAX
	var v := _view()
	assert_bool(v.push(_rec(0, 0, POS_A, VEL_X, EV_2))).is_true()
	var out := NetKartRecord.new()
	# Act
	var state: int = v.sample(CONTACT_EXTRAPOLATION_MAX, SIM, out)
	# Assert: "past" the limit is ineligible, at it is not
	assert_int(state).is_equal(RemoteKartView.SampleState.EXTRAPOLATED)
	assert_float(v.extrapolated_for).is_equal(CONTACT_EXTRAPOLATION_MAX)
	assert_bool(v.contact_eligible(state)).is_true()
	assert_int(out.events).is_equal(EV_2)


func test_epoch_wrap_from_seven_to_zero_is_a_teleport() -> void:
	# Arrange
	var v := _view()
	var out := NetKartRecord.new()
	v.push(_rec(T64, 7, POS_A, VEL_A))
	v.sample(_t(T64), SIM, out)
	# Act / Assert: 7 -> 0 wraps
	assert_bool(v.push(_rec(T66, 0, POS_FAR, VEL_A))).is_true()
	assert_bool(v.last_push_teleported).is_true()
	v.sample(_t(T66), SIM, out)
	assert_bool(v.teleported).is_true()
	assert_vector(out.position).is_equal(POS_FAR)
	# 0 -> 1, then 1 -> 3 (the record at epoch 2 was lost): both teleports
	v.push(_rec(T68, 1, POS_A, VEL_A))
	assert_bool(v.last_push_teleported).is_true()
	v.sample(_t(T68), SIM, out)
	assert_bool(v.teleported).is_true()
	v.push(_rec(T70, 3, POS_FAR2, VEL_A))
	assert_bool(v.last_push_teleported).is_true()
	v.sample(_t(T70), SIM, out)
	assert_bool(v.teleported).is_true()
	assert_vector(out.position).is_equal(POS_FAR2)


func test_last_push_teleported_follows_accepted_pushes_only() -> void:
	# Arrange
	var v := _view()
	assert_bool(v.last_push_teleported).is_false()
	# Act / Assert: first record, then same epoch, then a refused duplicate with another epoch, then clear
	v.push(_rec(T64, 2, POS_A, VEL_A))
	assert_bool(v.last_push_teleported).is_true()
	v.push(_rec(T66, 2, POS_A2, VEL_A))
	assert_bool(v.last_push_teleported).is_false()
	assert_bool(v.push(_rec(T66, 5, POS_FAR, VEL_A))).is_false()
	assert_bool(v.last_push_teleported).is_false()
	v.push(_rec(T68, 5, POS_FAR, VEL_A))
	assert_bool(v.last_push_teleported).is_true()
	v.clear()
	assert_bool(v.last_push_teleported).is_false()


func test_pending_or_reports_at_the_newest_overwritten_records_time() -> void:
	# Arrange: ticks 64..76 step 2 into a ring of 4, events 1, 2, 4, ... 64; 64, 66 and 68 are overwritten (pending 7 at 68)
	var v := _view(SMALL_BUFFER)
	for k: int in 7:
		v.push(_rec(T64 + 2 * k, 0, POS_A, VEL_A, EV_1 << k))
	var out := NetKartRecord.new()
	# Act / Assert
	v.sample(_t(T66), SIM, out)
	assert_int(out.events).is_equal(0)
	v.sample(_t(T68), SIM, out)
	assert_int(out.events).is_equal(EV_1 | EV_2 | EV_4)
	v.sample(_t(T64 + 12), SIM, out)
	assert_int(out.events).is_equal(EV_8 | (EV_8 << 1) | (EV_8 << 2) | (EV_8 << 3))


func test_overwritten_record_already_reported_is_not_reported_again() -> void:
	# Arrange: SIM reports 64, then 64 is overwritten; PRESENTATION never saw it
	var v := _view(SMALL_BUFFER)
	var out := NetKartRecord.new()
	v.push(_rec(T64, 0, POS_A, VEL_A, EV_1))
	v.sample(_t(T64), SIM, out)
	assert_int(out.events).is_equal(EV_1)
	for k: int in 4:
		v.push(_rec(T66 + 2 * k, 0, POS_A, VEL_A, EV_2 << k))
	# Act / Assert: 2 | 4 | 8 | 16 = 30 for SIM, 31 for PRESENTATION
	v.sample(_t(T72), SIM, out)
	assert_int(out.events).is_equal(EV_2 | EV_4 | EV_8 | (EV_8 << 1))
	v.sample(_t(T72), PRES, out)
	assert_int(out.events).is_equal(EV_1 | EV_2 | EV_4 | EV_8 | (EV_8 << 1))


func test_contact_eligibility_returns_when_records_resume() -> void:
	# Arrange
	var v := _view()
	var out := NetKartRecord.new()
	v.push(_rec(T64, 0, POS_A, VEL_X))
	var state: int = v.sample(_t(T64) + CONTACT_EXTRAPOLATION_MAX + MARGIN, SIM, out)
	assert_bool(v.contact_eligible(state)).is_false()
	# Act: a newer record arrives
	v.push(_rec(T72, 0, POS_A2, VEL_X))
	state = v.sample(_t(T72), SIM, out)
	# Assert
	assert_int(state).is_equal(RemoteKartView.SampleState.INTERPOLATED)
	assert_float(v.extrapolated_for).is_equal(0.0)
	assert_bool(v.contact_eligible(state)).is_true()


func test_negative_consumer_is_refused_by_view_and_set() -> void:
	# Arrange
	var v := _view()
	v.push(_rec(T64, 0, POS_A, VEL_A))
	var s := _make_set()
	var rows := _rows(s)
	var states := _states(s)
	var out := NetKartRecord.new()
	# Act / Assert
	assert_int(v.sample(_t(T64), -1, out)).is_equal(RemoteKartView.REFUSED)
	assert_int(s.sample_into_packed(_t(T64), -1, rows, states)).is_equal(RemoteKartSet.REFUSED)


func test_set_refuses_oversize_buffers_and_a_refused_call_writes_nothing() -> void:
	# Arrange
	var s := _make_set()
	s.push(_rec(T64, 0, POS_A, VEL_X, 0, 0))
	var big_rows := PackedFloat32Array()
	big_rows.resize(s.remote_count() * RaceLayout.REMOTE_STRIDE + 1)
	big_rows.fill(FILL)
	var big_states := PackedByteArray()
	big_states.resize(s.remote_count() + 1)
	var rows := _rows(s)
	rows.fill(FILL)
	var states := _states(s)
	states.fill(int(FILL))
	# Act / Assert
	assert_int(s.sample_into_packed(_t(T64), SIM, big_rows, states)).is_equal(RemoteKartSet.REFUSED)
	assert_int(s.sample_into_packed(_t(T64), SIM, rows, big_states)).is_equal(RemoteKartSet.REFUSED)
	assert_int(s.sample_into_packed(_t(T64), RemoteKartView.CONSUMER_COUNT, rows, states)).is_equal(RemoteKartSet.REFUSED)
	for f: float in big_rows:
		assert_float(f).is_equal(FILL)
	for f: float in rows:
		assert_float(f).is_equal(FILL)
	for b: int in states:
		assert_int(b).is_equal(int(FILL))
	# the refused calls consumed no event: the record's teleport is still reported once
	s.sample_into_packed(_t(T64), SIM, rows, states)
	assert_bool(s.view_for_slot(0).teleported).is_true()


func test_set_empty_row_after_clear_is_zero() -> void:
	# Arrange
	var slots: Array[int] = [SLOT]
	var s := _make_set(slots)
	var r := _rec(T64, 0, POS_B, VEL_B, 0, SLOT)
	r.rotation = Quaternion(Vector3.UP, YAW_B)
	r.speed = SPEED_B
	s.push(r)
	var rows := _rows(s)
	var states := _states(s)
	s.sample_into_packed(_t(T64), SIM, rows, states)
	assert_vector(_row_vec(rows, RaceLayout.SNAP_POS)).is_equal(POS_B)
	# Act
	s.clear()
	var mask: int = s.sample_into_packed(_t(T64), SIM, rows, states)
	# Assert
	assert_int(mask).is_equal(0)
	assert_int(states[0]).is_equal(RemoteKartView.SampleState.EMPTY)
	assert_vector(_row_vec(rows, RaceLayout.SNAP_POS)).is_equal(Vector3.ZERO)
	assert_vector(_row_vec(rows, RaceLayout.SNAP_BASIS)).is_equal(Vector3.RIGHT)
	assert_vector(_row_vec(rows, RaceLayout.SNAP_BASIS + 3)).is_equal(Vector3.UP)
	assert_vector(_row_vec(rows, RaceLayout.SNAP_BASIS + 6)).is_equal(Vector3.BACK)
	assert_vector(_row_vec(rows, RaceLayout.SNAP_VEL)).is_equal(Vector3.ZERO)
	assert_float(rows[RaceLayout.SNAP_SPEED]).is_equal(0.0)


func test_empty_sample_clears_stale_out_events() -> void:
	# Arrange
	var v := _view()
	var out := NetKartRecord.new()
	out.events = EVENTS_FILL
	# Act
	var state: int = v.sample(_t(T64), SIM, out)
	# Assert
	assert_int(state).is_equal(RemoteKartView.SampleState.EMPTY)
	assert_int(out.events).is_equal(0)


func test_clear_resets_the_pending_or() -> void:
	# Arrange: 6 records into a ring of 4 (60 and 62 overwritten: pending 1 | 2 at tick 62)
	var v := _view(SMALL_BUFFER)
	for k: int in 6:
		v.push(_rec(T64 - 4 + 2 * k, 0, POS_A, VEL_A, EV_1 << k))
	# Act
	v.clear()
	v.push(_rec(T70, 0, POS_A, VEL_A, EV_8))
	var out := NetKartRecord.new()
	v.sample(_t(T70), SIM, out)
	# Assert
	assert_int(out.events).is_equal(EV_8)


func test_stale_view_with_no_records_is_empty_and_ineligible() -> void:
	# Arrange
	var v := _view()
	v.mark_stale()
	var out := NetKartRecord.new()
	# Act
	var state: int = v.sample(_t(T64), SIM, out)
	# Assert
	assert_int(state).is_equal(RemoteKartView.SampleState.EMPTY)
	assert_bool(v.contact_eligible(state)).is_false()


func test_push_refuses_a_rotation_that_is_not_unit_length() -> void:
	# Arrange
	var v := _view()
	var r := _rec(T64, 0, POS_A, VEL_A)
	r.rotation = ROT_NOT_UNIT
	# Act / Assert
	assert_bool(v.push(r)).is_false()
	assert_int(v.buffered_count()).is_equal(0)


func test_push_refuses_a_rotation_that_is_not_finite() -> void:
	# Arrange
	var v := _view()
	var r := _rec(T64, 0, POS_A, VEL_A)
	r.rotation = Quaternion(NAN, 0.0, 0.0, 1.0)
	# Act / Assert
	assert_bool(v.push(r)).is_false()
	assert_int(v.buffered_count()).is_equal(0)


func test_set_with_a_bad_or_repeated_slot_is_not_valid() -> void:
	# Arrange
	var repeated: Array[int] = [2, 2]
	var out_of_range: Array[int] = [RaceLayout.MAX_SLOTS]
	var unordered: Array[int] = [5, 2]
	var good: Array[int] = [2, 5]
	# Act / Assert: the bad slot is skipped, the good ones stay usable
	var s := _make_set(repeated)
	assert_bool(s.is_valid()).is_false()
	assert_int(s.remote_count()).is_equal(1)
	assert_bool(_make_set(out_of_range).is_valid()).is_false()
	assert_int(_make_set(unordered).remote_count()).is_equal(1)
	assert_bool(_make_set(unordered).is_valid()).is_false()
	assert_bool(_make_set(good).is_valid()).is_true()


# --- Follow-up (owner decision 2026-12-04): HELD contact eligibility capped at contact_extrapolation_max ------------
# Hold age (RemoteKartView.held_for) is the time between t and the held record's time. Records sit at tick 0 (time 0),
# so the age is exactly CONTACT_EXTRAPOLATION_MAX at the boundary sample and CONTACT_EXTRAPOLATION_MAX + 2^-10 past it.

## Tick of a teleported record after a tick-0 record: 0.25 s, later than every hold sample below.
const T_JUMP: int = 16


func test_held_before_oldest_is_eligible_at_exactly_the_cap_and_not_2_pow_minus_10_past_it() -> void:
	# Arrange
	var v := _view()
	assert_bool(v.push(_rec(0, 0, POS_A, VEL_A))).is_true()
	var out := NetKartRecord.new()
	# Act / Assert: exactly at the cap
	var state: int = v.sample(-CONTACT_EXTRAPOLATION_MAX, SIM, out)
	assert_int(state).is_equal(RemoteKartView.SampleState.HELD)
	assert_float(v.held_for).is_equal(CONTACT_EXTRAPOLATION_MAX)
	assert_float(v.extrapolated_for).is_equal(0.0)
	assert_bool(v.contact_eligible(state)).is_true()
	# 2^-10 s past the cap
	state = v.sample(-(CONTACT_EXTRAPOLATION_MAX + MARGIN), SIM, out)
	assert_int(state).is_equal(RemoteKartView.SampleState.HELD)
	assert_float(v.held_for).is_greater(CONTACT_EXTRAPOLATION_MAX)
	assert_bool(v.contact_eligible(state)).is_false()


func test_held_for_a_teleport_is_eligible_at_exactly_the_cap_and_not_2_pow_minus_10_past_it() -> void:
	# Arrange: a at time 0, then a teleported b at 0.25 s; a is held until b.t
	var v := _view()
	assert_bool(v.push(_rec(0, 0, POS_A, VEL_A))).is_true()
	assert_bool(v.push(_rec(T_JUMP, 1, POS_FAR, VEL_A))).is_true()
	var out := NetKartRecord.new()
	# Act / Assert: exactly at the cap
	var state: int = v.sample(CONTACT_EXTRAPOLATION_MAX, SIM, out)
	assert_int(state).is_equal(RemoteKartView.SampleState.HELD)
	assert_vector(out.position).is_equal(POS_A)
	assert_float(v.held_for).is_equal(CONTACT_EXTRAPOLATION_MAX)
	assert_bool(v.contact_eligible(state)).is_true()
	# 2^-10 s past the cap
	state = v.sample(CONTACT_EXTRAPOLATION_MAX + MARGIN, SIM, out)
	assert_int(state).is_equal(RemoteKartView.SampleState.HELD)
	assert_float(v.held_for).is_greater(CONTACT_EXTRAPOLATION_MAX)
	assert_bool(v.contact_eligible(state)).is_false()


func test_contact_eligibility_returns_when_the_hold_ends_and_clear_resets_the_hold_age() -> void:
	# Arrange: held past the cap for a teleport
	var v := _view()
	v.push(_rec(0, 0, POS_A, VEL_A))
	v.push(_rec(T_JUMP, 1, POS_FAR, VEL_A))
	var out := NetKartRecord.new()
	var state: int = v.sample(CONTACT_EXTRAPOLATION_MAX + MARGIN, SIM, out)
	assert_bool(v.contact_eligible(state)).is_false()
	# Act: at b.t the sample is b
	state = v.sample(_t(T_JUMP), SIM, out)
	# Assert
	assert_int(state).is_equal(RemoteKartView.SampleState.INTERPOLATED)
	assert_float(v.held_for).is_equal(0.0)
	assert_bool(v.contact_eligible(state)).is_true()
	# clear() zeroes the hold age too
	v.sample(CONTACT_EXTRAPOLATION_MAX + MARGIN, PRES, out)
	v.clear()
	assert_float(v.held_for).is_equal(0.0)


func test_set_mask_drops_a_kart_held_past_the_cap() -> void:
	# Arrange: slot 2 held exactly at the cap before its oldest record, slot 5 held 2^-10 s past it
	var s := _make_set()
	s.push(_rec(0, 0, POS_A, VEL_A, 0, 2))
	s.push(_rec(0, 0, POS_A, VEL_A, 0, 5))
	var rows := _rows(s)
	var states := _states(s)
	# Act
	var at_cap: int = s.sample_into_packed(-CONTACT_EXTRAPOLATION_MAX, SIM, rows, states)
	var past_cap: int = s.sample_into_packed(-(CONTACT_EXTRAPOLATION_MAX + MARGIN), SIM, rows, states)
	# Assert
	assert_int(states[1]).is_equal(RemoteKartView.SampleState.HELD)
	assert_int(at_cap).is_equal((1 << 2) | (1 << 5))
	assert_int(past_cap).is_equal(0)
