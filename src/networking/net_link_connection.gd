class_name NetLinkConnection
extends RefCounted
## The version handshake and connection-event bookkeeping of [NetLink] (ADR-0006 sections 1 and 10; core-rebuild story
## 048, moved out of [NetLink] for tech debt TD-027): which peers sent a version and whether it was accepted, when each
## connecting peer's check began, the live-peer list the send paths use, and whether this client's handshake failed.
## [NetLink] wires SceneMultiplayer's authentication and connection signals here, then calls send_auth / complete_auth,
## logs and emits from what this answers; so everything but [method refuse] is unit-tested without sockets.
##
## Handshake (ADR-0006 section 1): before any RPC the client sends [method HandshakeCodec.encode] of its version through
## SceneMultiplayer authentication. The host answers with its own version once per peer ([method answer]) and completes
## the handshake only on an exact match; on a mismatch it answers, logs the refusal, emits [signal NetLink.peer_refused]
## and drops the peer once the answer is delivered ([method refuse]). A client whose host answers another version fails
## its handshake once ([method fail]). A peer that never sends a handshake is dropped by the engine after
## NetConfig.auth_timeout ([method auth_failed] words the log line).
##
## Usage:
## [codeblock]
## var conn := NetLinkConnection.new()
## conn.begin_check(id, now_usec)                          # host, peer_authenticating
## match conn.answer(id, theirs, advertised_version):      # host, auth data
##     NetLinkConnection.Answer.ACCEPT: mp.complete_auth(id)
##     NetLinkConnection.Answer.REFUSE: NetLinkConnection.refuse(mp.multiplayer_peer, id)
## conn.connected(id, true)                                # peer_connected
## var was_accepted: bool = conn.disconnected(id)          # peer_disconnected
## [/codeblock]

## The host's answer to a peer's version: NONE (the peer was answered before; one answer per peer), ACCEPT or REFUSE.
enum Answer { NONE, ACCEPT, REFUSE }

## Microseconds per second (unit conversion).
const USEC_PER_SEC: float = 1000000.0

## Host: peers that sent a handshake; true when accepted.
var _answered: Dictionary[int, bool] = {}
## Host: when each connecting peer's version check began, microseconds (for the drop message).
var _auth_started: Dictionary[int, int] = {}
## Peers that passed the handshake (on a client: the host), kept from the connect / disconnect signals so the send
## paths need no get_peers() array.
var _live: PackedInt32Array = PackedInt32Array()
var _handshake_failed: bool = false


## Forgets every peer and the failed handshake (the connection closed).
func clear() -> void:
	_answered.clear()
	_live.clear()
	_auth_started.clear()
	_handshake_failed = false


## A new connection opens: forgets the answers and the failed handshake (the live list was cleared on close).
func reset_handshake() -> void:
	_handshake_failed = false
	_answered.clear()


## Peers that passed the handshake (on a client: [1] once accepted).
func live_peers() -> PackedInt32Array:
	return _live


## True when peer passed the handshake and is still connected (and not excluded).
func has_live(peer: int) -> bool:
	return _live.has(peer)


## Removes peer from the live list (an excluded client: nothing more is sent to it).
func remove_live(peer: int) -> void:
	var at: int = _live.find(peer)
	if at >= 0:
		_live.remove_at(at)


## Host: peer id began its version check at now_usec.
func begin_check(id: int, now_usec: int) -> void:
	_auth_started[id] = now_usec


## Host: records and returns the answer to peer id's version theirs, against mine. NONE when id was answered before.
## [codeblock]
## var a: NetLinkConnection.Answer = conn.answer(id, HandshakeCodec.decode(data), advertised_version)
## [/codeblock]
func answer(id: int, theirs: int, mine: int) -> Answer:
	if _answered.has(id):
		return Answer.NONE
	var accepted: bool = theirs == mine
	_answered[id] = accepted
	return Answer.ACCEPT if accepted else Answer.REFUSE


## True on a client whose handshake failed (the host refused or answered another version).
func handshake_failed() -> bool:
	return _handshake_failed


## Client: marks the handshake failed. True only for the call that failed it (one failure per connection).
func fail() -> bool:
	if _handshake_failed:
		return false
	_handshake_failed = true
	return true


## Host: the engine gave up authenticating id at now_usec (auth_timeout_s is NetConfig.auth_timeout). Forgets id's
## check and returns the log line: a drop for a peer that never sent a version within the timeout, a left-early line
## for one that went before it; "" for a peer that had sent one.
## [codeblock]
## var line: String = conn.auth_failed(id, now_usec, cfg.auth_timeout)
## [/codeblock]
func auth_failed(id: int, now_usec: int, auth_timeout_s: float) -> String:
	var line: String = ""
	if not _answered.has(id):
		var waited: float = float(now_usec - int(_auth_started.get(id, now_usec))) / USEC_PER_SEC
		if waited >= auth_timeout_s:
			line = "[net] dropped peer %d: no version check within %.1f s" % [id, auth_timeout_s]
		else:
			line = "[net] peer %d left during the version check, %.1f s in, before sending one" % [id, waited]
	_answered.erase(id)
	_auth_started.erase(id)
	return line


## id passed the handshake (SceneMultiplayer peer_connected): it joins the live list once; on the host its check ends.
func connected(id: int, as_host: bool) -> void:
	if not _live.has(id):
		_live.append(id)
	if as_host:
		_auth_started.erase(id)


## id disconnected: forgets it everywhere. Returns true when the host had accepted its version (so it was a racer whose
## leaving is announced).
func disconnected(id: int) -> bool:
	var was_accepted: bool = _answered.get(id, false)
	_answered.erase(id)
	_auth_started.erase(id)
	remove_live(id)
	return was_accepted


## Host: drops id through mp once the answer sent just before has been delivered (ENet's disconnect_later), or at once
## on another peer type. Needs a live connection, so it is covered by the integration tests.
static func refuse(mp: MultiplayerPeer, id: int) -> void:
	var ep: ENetMultiplayerPeer = mp as ENetMultiplayerPeer
	var pp: ENetPacketPeer = ep.get_peer(id) if ep != null else null
	if pp != null:
		pp.peer_disconnect_later()
	elif mp != null:
		mp.disconnect_peer(id)
