extends GdUnitTestSuite
## Tech debt TD-027: NetLink's handshake and connection-event bookkeeping moved to NetLinkConnection (core-rebuild story
## 048; ADR-0006 sections 1 and 10). One answer per peer, accept only an exact version, the auth-failed log wording, the
## live-peer list and the single handshake failure, without sockets. NetLinkConnection.refuse needs an ENet peer and
## stays covered by tests/integration/networking/net_link_handshake_test.gd (the v9 refusal).

const PEER_A: int = 2
const PEER_B: int = 3
const HOST: int = 1
const V_THIS: int = 10
const V_OLD: int = 9
const START_USEC: int = 1000000
## NetConfig.auth_timeout-like value; dyadic so the waited seconds are exact.
const AUTH_TIMEOUT_S: float = 4.0
const USEC: int = 1000000


func test_the_host_answers_each_peer_once_and_accepts_only_its_own_version() -> void:
	# Arrange
	var c := NetLinkConnection.new()
	# Act
	var first_a: NetLinkConnection.Answer = c.answer(PEER_A, V_THIS, V_THIS)
	var again_a: NetLinkConnection.Answer = c.answer(PEER_A, V_THIS, V_THIS)
	var first_b: NetLinkConnection.Answer = c.answer(PEER_B, V_OLD, V_THIS)
	var again_b: NetLinkConnection.Answer = c.answer(PEER_B, V_THIS, V_THIS)
	# Assert
	assert_int(first_a).is_equal(NetLinkConnection.Answer.ACCEPT)
	assert_int(again_a).is_equal(NetLinkConnection.Answer.NONE)
	assert_int(first_b).is_equal(NetLinkConnection.Answer.REFUSE)
	assert_int(again_b).is_equal(NetLinkConnection.Answer.NONE)


func test_only_an_accepted_peer_is_announced_when_it_disconnects() -> void:
	# Arrange
	var c := NetLinkConnection.new()
	c.answer(PEER_A, V_THIS, V_THIS)
	c.connected(PEER_A, true)
	c.answer(PEER_B, V_OLD, V_THIS)
	# Act / Assert
	assert_bool(c.disconnected(PEER_A)).is_true()
	assert_bool(c.disconnected(PEER_B)).is_false()
	assert_bool(c.has_live(PEER_A)).is_false()
	# A second disconnect of the same id is not announced again.
	assert_bool(c.disconnected(PEER_A)).is_false()


func test_a_peer_that_never_sent_a_version_is_dropped_with_the_timeout_line() -> void:
	# Arrange
	var c := NetLinkConnection.new()
	c.begin_check(PEER_A, START_USEC)
	# Act
	var line: String = c.auth_failed(PEER_A, START_USEC + int(AUTH_TIMEOUT_S) * USEC, AUTH_TIMEOUT_S)
	# Assert
	assert_str(line).is_equal("[net] dropped peer %d: no version check within 4.0 s" % PEER_A)


func test_a_peer_that_left_before_the_timeout_gets_the_left_early_line() -> void:
	# Arrange
	var c := NetLinkConnection.new()
	c.begin_check(PEER_A, START_USEC)
	# Act: one microsecond short of the timeout
	var line: String = c.auth_failed(PEER_A, START_USEC + int(AUTH_TIMEOUT_S) * USEC - 1, AUTH_TIMEOUT_S)
	# Assert
	assert_str(line).is_equal("[net] peer %d left during the version check, 4.0 s in, before sending one" % PEER_A)


func test_auth_failed_is_silent_for_an_answered_peer_and_forgets_it() -> void:
	# Arrange
	var c := NetLinkConnection.new()
	c.begin_check(PEER_A, START_USEC)
	c.answer(PEER_A, V_OLD, V_THIS)
	# Act
	var line: String = c.auth_failed(PEER_A, START_USEC, AUTH_TIMEOUT_S)
	# Assert: answered forgotten, so the peer may be answered again on a new attempt
	assert_str(line).is_empty()
	assert_int(c.answer(PEER_A, V_THIS, V_THIS)).is_equal(NetLinkConnection.Answer.ACCEPT)


func test_a_connected_host_ends_the_check_so_a_later_auth_failure_reads_as_left_early() -> void:
	# Arrange: the check began long ago, then the peer connected
	var c := NetLinkConnection.new()
	c.begin_check(PEER_A, START_USEC)
	c.connected(PEER_A, true)
	# Act: no start time left, so no time is counted as waited
	var line: String = c.auth_failed(PEER_A, START_USEC + int(AUTH_TIMEOUT_S) * USEC, AUTH_TIMEOUT_S)
	# Assert
	assert_str(line).is_equal("[net] peer %d left during the version check, 0.0 s in, before sending one" % PEER_A)


func test_the_live_list_holds_each_peer_once_and_loses_removed_ones() -> void:
	# Arrange
	var c := NetLinkConnection.new()
	# Act
	c.connected(HOST, false)
	c.connected(PEER_A, false)
	c.connected(HOST, false)
	c.remove_live(PEER_A)
	c.remove_live(PEER_B)
	# Assert
	assert_array(Array(c.live_peers())).is_equal([HOST])
	assert_bool(c.has_live(PEER_A)).is_false()


func test_a_handshake_fails_once_per_connection() -> void:
	# Arrange
	var c := NetLinkConnection.new()
	# Act / Assert
	assert_bool(c.handshake_failed()).is_false()
	assert_bool(c.fail()).is_true()
	assert_bool(c.fail()).is_false()
	assert_bool(c.handshake_failed()).is_true()
	c.reset_handshake()
	assert_bool(c.handshake_failed()).is_false()
	assert_bool(c.fail()).is_true()


func test_clear_forgets_answers_live_peers_and_the_failure() -> void:
	# Arrange
	var c := NetLinkConnection.new()
	c.answer(PEER_A, V_THIS, V_THIS)
	c.connected(PEER_A, true)
	c.fail()
	# Act
	c.clear()
	# Assert
	assert_int(c.live_peers().size()).is_equal(0)
	assert_bool(c.handshake_failed()).is_false()
	assert_int(c.answer(PEER_A, V_THIS, V_THIS)).is_equal(NetLinkConnection.Answer.ACCEPT)
