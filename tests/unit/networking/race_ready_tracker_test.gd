extends GdUnitTestSuite
## Tech debt TD-027: the host's race_ready wait moved out of NetLink (core-rebuild story 049; ADR-0006 sections 6 and 7,
## Validation 8). Pending set, deadline, the reply verdict, exclusion and the reason wording, without sockets: times are
## injected microseconds. The over-ENet behaviour stays covered by tests/integration/networking/net_coexistence_test.gd.

const PEER_A: int = 2
const PEER_B: int = 3
const PEER_C: int = 4
const NOW_USEC: int = 5000000
## A timeout inside NetConfig.race_ready_timeout's 3..60 s range.
const TIMEOUT_S: float = 10.0
const RTT_A: float = 0.125
const RTT_B: float = 0.25
const TRACK: String = "castle_circuit"
## 64 lowercase hex characters: the host's bake_key, and another one.
const KEY_HOST: String = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
const KEY_OTHER: String = "fedcba9876543210fedcba9876543210fedcba9876543210fedcba9876543210"
## A code outside RaceConfig.ReadyCode.
const BAD_CODE: int = 9


func _tracker() -> RaceReadyTracker:
	var t := RaceReadyTracker.new()
	t.open(PackedInt32Array([PEER_A, PEER_B]), NOW_USEC, TIMEOUT_S)
	return t


func _config() -> RaceConfig:
	var rc := RaceConfig.new()
	rc.track_key = TRACK
	rc.bake_key = KEY_HOST
	return rc


func _deadline() -> int:
	return NOW_USEC + int(TIMEOUT_S * RaceReadyTracker.USEC_PER_SEC)


# --- Pending set ------------------------------------------------------------------------------------------------------

func test_open_waits_for_exactly_the_peers_it_was_given() -> void:
	# Arrange / Act
	var t: RaceReadyTracker = _tracker()
	# Assert
	assert_bool(t.is_open()).is_true()
	assert_bool(t.is_waiting_for(PEER_A)).is_true()
	assert_bool(t.is_waiting_for(PEER_B)).is_true()
	assert_bool(t.is_waiting_for(PEER_C)).is_false()
	assert_array(Array(t.pending_peers())).is_equal([PEER_A, PEER_B])


func test_a_new_race_forgets_the_last_races_pending_ready_and_round_trip() -> void:
	# Arrange: race 1, A ready, B silent
	var t: RaceReadyTracker = _tracker()
	t.mark_ready(PEER_A, RTT_B)
	# Act: race 2 with C only
	t.open(PackedInt32Array([PEER_C]), NOW_USEC, TIMEOUT_S)
	# Assert
	assert_array(Array(t.pending_peers())).is_equal([PEER_C])
	assert_bool(t.is_waiting_for(PEER_B)).is_false()
	assert_int(t.ready_peers().size()).is_equal(0)
	assert_float(t.rtt_max()).is_equal(0.0)


func test_ready_peers_keep_reply_order_and_the_largest_round_trip() -> void:
	# Arrange
	var t: RaceReadyTracker = _tracker()
	# Act: B replies first with the larger round trip
	var counted_b: float = t.mark_ready(PEER_B, RTT_B)
	var counted_a: float = t.mark_ready(PEER_A, RTT_A)
	# Assert
	assert_array(Array(t.ready_peers())).is_equal([PEER_B, PEER_A])
	assert_float(counted_b).is_equal(RTT_B)
	assert_float(counted_a).is_equal(RTT_A)
	assert_float(t.rtt_max()).is_equal(RTT_B)
	assert_bool(t.is_waiting_for(PEER_A)).is_false()


func test_a_non_finite_or_negative_round_trip_counts_as_none() -> void:
	# Arrange
	var t: RaceReadyTracker = _tracker()
	# Act
	var nan_rtt: float = t.mark_ready(PEER_A, NAN)
	var neg_rtt: float = t.mark_ready(PEER_B, -RTT_A)
	# Assert
	assert_float(nan_rtt).is_equal(0.0)
	assert_float(neg_rtt).is_equal(0.0)
	assert_float(t.rtt_max()).is_equal(0.0)


# --- Deadline ---------------------------------------------------------------------------------------------------------

func test_the_wait_is_due_at_the_deadline_and_not_one_microsecond_before() -> void:
	# Arrange
	var t: RaceReadyTracker = _tracker()
	# Act / Assert
	assert_bool(t.is_due(_deadline() - 1)).is_false()
	assert_bool(t.is_due(_deadline())).is_true()


func test_the_wait_is_due_before_the_deadline_once_every_client_replied() -> void:
	# Arrange
	var t: RaceReadyTracker = _tracker()
	t.mark_ready(PEER_A, RTT_A)
	assert_bool(t.is_due(NOW_USEC)).is_false()
	# Act
	t.mark_ready(PEER_B, RTT_A)
	# Assert
	assert_bool(t.is_due(NOW_USEC)).is_true()


func test_a_finished_or_cleared_wait_is_never_due() -> void:
	# Arrange
	var finished: RaceReadyTracker = _tracker()
	var cleared: RaceReadyTracker = _tracker()
	# Act
	finished.finish()
	cleared.clear()
	# Assert
	assert_bool(finished.is_due(_deadline())).is_false()
	assert_bool(finished.is_waiting_for(PEER_A)).is_false()
	assert_bool(cleared.is_due(_deadline())).is_false()
	assert_int(finished.pending_peers().size()).is_equal(0)


# --- Exclusion --------------------------------------------------------------------------------------------------------

func test_an_excluded_client_is_no_longer_waited_for_and_stays_excluded_until_it_leaves() -> void:
	# Arrange
	var t: RaceReadyTracker = _tracker()
	# Act
	t.exclude(PEER_A)
	# Assert
	assert_bool(t.is_waiting_for(PEER_A)).is_false()
	assert_bool(t.is_excluded(PEER_A)).is_true()
	assert_bool(t.is_excluded(PEER_B)).is_false()
	t.open(PackedInt32Array([PEER_B]), NOW_USEC, TIMEOUT_S)
	assert_bool(t.is_excluded(PEER_A)).is_true()
	t.forget(PEER_A)
	assert_bool(t.is_excluded(PEER_A)).is_false()


func test_forget_and_clear_drop_pending_and_excluded_but_keep_the_last_round_trip() -> void:
	# Arrange
	var t: RaceReadyTracker = _tracker()
	t.mark_ready(PEER_A, RTT_B)
	t.exclude(PEER_C)
	# Act
	t.forget(PEER_B)
	# Assert
	assert_bool(t.is_waiting_for(PEER_B)).is_false()
	t.clear()
	assert_bool(t.is_open()).is_false()
	assert_bool(t.is_excluded(PEER_C)).is_false()
	assert_float(t.rtt_max()).is_equal(RTT_B)
	assert_array(Array(t.ready_peers())).is_equal([PEER_A])


# --- Verdict and reasons ----------------------------------------------------------------------------------------------

func test_verdict_is_ok_only_for_ok_with_the_hosts_bake_key() -> void:
	assert_int(RaceReadyTracker.verdict(RaceConfig.ReadyCode.OK, KEY_HOST, KEY_HOST)).is_equal(RaceConfig.ReadyCode.OK)
	assert_int(RaceReadyTracker.verdict(RaceConfig.ReadyCode.OK, KEY_OTHER, KEY_HOST)) \
			.is_equal(RaceConfig.ReadyCode.BAKE_MISMATCH)


func test_verdict_keeps_a_client_code_and_flags_codes_outside_the_enum() -> void:
	assert_int(RaceReadyTracker.verdict(RaceConfig.ReadyCode.TRACK_MISSING, KEY_HOST, KEY_HOST)) \
			.is_equal(RaceConfig.ReadyCode.TRACK_MISSING)
	assert_int(RaceReadyTracker.verdict(RaceConfig.ReadyCode.LOAD_FAILED, "", KEY_HOST)) \
			.is_equal(RaceConfig.ReadyCode.LOAD_FAILED)
	assert_int(RaceReadyTracker.verdict(BAD_CODE, KEY_HOST, KEY_HOST)).is_equal(RaceReadyTracker.EXCLUDED_BAD_CODE)
	assert_int(RaceReadyTracker.verdict(-1, KEY_HOST, KEY_HOST)).is_equal(RaceReadyTracker.EXCLUDED_BAD_CODE)


func test_reasons_use_the_hosts_wording_per_code() -> void:
	# Arrange
	var rc: RaceConfig = _config()
	var missing: int = RaceConfig.ReadyCode.TRACK_MISSING
	var source: int = RaceConfig.ReadyCode.SOURCE_MISMATCH
	var bake: int = RaceConfig.ReadyCode.BAKE_MISMATCH
	var clock: int = RaceConfig.ReadyCode.CLOCK_NOT_SYNCED
	var load: int = RaceConfig.ReadyCode.LOAD_FAILED
	# Act / Assert
	assert_str(RaceReadyTracker.reason(missing, missing, "", rc)).is_equal("no track package " + TRACK)
	assert_str(RaceReadyTracker.reason(source, source, "", rc)) \
			.is_equal("a different track file for %s (source_sha256 differs)" % TRACK)
	assert_str(RaceReadyTracker.reason(bake, RaceConfig.ReadyCode.OK, KEY_OTHER, rc)).is_equal(
			"track package %s baked differently (bake_key fedcba987654..., the host's 0123456789ab...)" % TRACK)
	assert_str(RaceReadyTracker.reason(clock, clock, "", rc)).is_equal("clock not synced with the host")
	assert_str(RaceReadyTracker.reason(load, load, "", rc)).is_equal("track package %s failed to load" % TRACK)
	assert_str(RaceReadyTracker.no_reply_reason(TIMEOUT_S)).is_equal("no race_ready reply within 10.0 s")


func test_a_bad_code_reason_names_the_code_the_client_sent() -> void:
	assert_str(RaceReadyTracker.reason(RaceReadyTracker.EXCLUDED_BAD_CODE, BAD_CODE, KEY_HOST, _config())) \
			.is_equal("unknown race_ready code %d" % BAD_CODE)


func test_a_client_bake_key_is_shown_short_and_only_as_lowercase_hex() -> void:
	assert_str(RaceReadyTracker.short_key("")).is_equal("none")
	assert_str(RaceReadyTracker.short_key("abc123")).is_equal("abc123")
	assert_str(RaceReadyTracker.short_key(KEY_HOST)).is_equal("0123456789ab...")
	assert_str(RaceReadyTracker.short_key("ABC123")).is_equal("invalid")
	assert_str(RaceReadyTracker.short_key("[b]x[/b]")).is_equal("invalid")
