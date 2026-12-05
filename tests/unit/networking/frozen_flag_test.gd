extends GdUnitTestSuite
## Core-rebuild story 048 (from story 043 / ADR-0006 v2.2): flags bit 4 is `frozen`, the owner's
## `BodyState.mode == FROZEN`. NetKartRecord carries it, SnapshotCodec writes and reads bit 4, and
## RemoteKartView.contact_eligible refuses a frozen sampled record (so RemoteKartSet leaves it out of the mask).

const BIT4: int = 0x10
const SLOT: int = 3
const OTHER_SLOT: int = 4
const TICK_DT: float = 0.015625
const BUFFER_SIZE: int = 40
const MAX_EXTRAPOLATION: float = 0.25
const CONTACT_EXTRAPOLATION_MAX: float = 0.1
const T0: int = 64
const T1: int = 66
const EPOCH: int = 5


func _rec(slot: int, tick: int, frozen: bool) -> NetKartRecord:
	var r := NetKartRecord.new()
	r.slot = slot
	r.tick = tick
	r.frozen = frozen
	r.teleport_epoch = EPOCH
	r.position = Vector3(1.0, 2.0, 3.0)
	return r


func _round_trip(r: NetKartRecord) -> Array:
	var buf := PackedByteArray()
	buf.resize(SnapshotCodec.packet_size(1))
	var at: int = SnapshotCodec.write_header(buf, 1)
	assert_int(SnapshotCodec.write_record(buf, at, r)).is_greater(0)
	var out := NetKartRecord.new()
	out.frozen = not r.frozen
	assert_bool(SnapshotCodec.read_record(buf, at, out)).is_true()
	return [buf[at + SnapshotCodec.OFF_FLAGS], out]


func test_frozen_round_trips_through_flags_bit_4() -> void:
	# Arrange
	var r := _rec(SLOT, T0, true)
	r.grounded = true
	r.sinking = true
	# Act
	var res: Array = _round_trip(r)
	# Assert
	assert_int(int(res[0]) & BIT4).is_equal(BIT4)
	assert_int(SnapshotCodec.FLAG_FROZEN).is_equal(BIT4)
	var out: NetKartRecord = res[1]
	assert_bool(out.frozen).is_true()
	assert_bool(out.grounded).is_true()
	assert_bool(out.sinking).is_true()
	assert_bool(out.hop_airborne).is_false()
	assert_int(out.teleport_epoch).is_equal(EPOCH)


func test_not_frozen_writes_bit_4_as_0_and_reads_false() -> void:
	var res: Array = _round_trip(_rec(SLOT, T0, false))
	assert_int(int(res[0]) & BIT4).is_equal(0)
	assert_bool((res[1] as NetKartRecord).frozen).is_false()


func _view() -> RemoteKartView:
	return RemoteKartView.new(SLOT, BUFFER_SIZE, MAX_EXTRAPOLATION, CONTACT_EXTRAPOLATION_MAX, TICK_DT)


func test_contact_eligible_refuses_a_frozen_sampled_record() -> void:
	# Arrange
	var view := _view()
	assert_bool(view.push(_rec(SLOT, T0, true))).is_true()
	var out := NetKartRecord.new()
	# Act
	var state: int = view.sample(T0 * TICK_DT, RemoteKartView.Consumer.SIM, out)
	# Assert: interpolated (exactly at the record), yet not eligible
	assert_int(state).is_equal(RemoteKartView.SampleState.INTERPOLATED)
	assert_bool(out.frozen).is_true()
	assert_bool(view.sampled_frozen).is_true()
	assert_bool(view.contact_eligible(state)).is_false()


func test_a_kart_that_unfreezes_is_eligible_again() -> void:
	# Arrange
	var view := _view()
	view.push(_rec(SLOT, T0, true))
	view.push(_rec(SLOT, T1, false))
	var out := NetKartRecord.new()
	# Act
	var state: int = view.sample(T1 * TICK_DT, RemoteKartView.Consumer.SIM, out)
	# Assert
	assert_bool(out.frozen).is_false()
	assert_bool(view.contact_eligible(state)).is_true()


func test_clear_resets_sampled_frozen() -> void:
	var view := _view()
	view.push(_rec(SLOT, T0, true))
	view.sample(T0 * TICK_DT, RemoteKartView.Consumer.SIM, NetKartRecord.new())
	view.clear()
	assert_bool(view.sampled_frozen).is_false()


func test_remote_set_mask_leaves_a_frozen_kart_out() -> void:
	# Arrange
	var kart_set := RemoteKartSet.new(PackedInt32Array([SLOT, OTHER_SLOT]), BUFFER_SIZE, MAX_EXTRAPOLATION,
			CONTACT_EXTRAPOLATION_MAX, TICK_DT)
	kart_set.push(_rec(SLOT, T0, true))
	kart_set.push(_rec(OTHER_SLOT, T0, false))
	var snaps := PackedFloat32Array()
	snaps.resize(2 * RaceLayout.REMOTE_STRIDE)
	var states := PackedByteArray()
	states.resize(2)
	# Act
	var mask: int = kart_set.sample_into_packed(T0 * TICK_DT, RemoteKartView.Consumer.SIM, snaps, states)
	# Assert
	assert_int(mask & (1 << SLOT)).is_equal(0)
	assert_int(mask & (1 << OTHER_SLOT)).is_equal(1 << OTHER_SLOT)
