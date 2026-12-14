class_name RaceReadyTracker
extends RefCounted
## The host's race_ready wait (ADR-0006 sections 6 and 7, Validation 8; core-rebuild story 049, moved out of
## [NetLink] for tech debt TD-027): the clients the host still waits for, the deadline, the clients that replied OK with
## the host's bake_key (in reply order), the largest round trip they reported, the excluded clients whose connection is
## still closing, and the host's wording of each exclusion. It sends, logs and emits nothing; [NetLink] does that from
## what it answers. Times are microseconds the caller passes in, so it is unit-tested without sockets or a clock.
##
## A reply is judged by [method verdict]: the host compares the bake_key itself and does not take the client's OK on
## trust. The wait is due ([method is_due]) once no client is pending or the deadline has passed; the caller then
## excludes each [method pending_peers] and calls [method finish]. [method clear] (on close) and [method open] (a new
## race) keep the ready list and round trip of the last race, as [method NetLink.race_rtt_max] has always reported them.
##
## Usage:
## [codeblock]
## var ready := RaceReadyTracker.new()
## ready.open(link.peers(), now_usec, cfg.race_ready_timeout)
## var why: int = RaceReadyTracker.verdict(code, bake_key, race_config.bake_key)
## if why == RaceConfig.ReadyCode.OK:
##     ready.mark_ready(peer, rtt_max)
## else:
##     ready.exclude(peer)       # and log / send RaceReadyTracker.reason(why, code, bake_key, race_config)
## if ready.is_due(now_usec):
##     for p: int in ready.pending_peers(): ...   # exclude them with no_reply_reason()
##     ready.finish()
## [/codeblock]

## Exclusion code of a client that sent no race_ready within NetConfig.race_ready_timeout (outside
## [enum RaceConfig.ReadyCode], whose codes only clients send).
const EXCLUDED_NO_REPLY: int = -1
## Exclusion code of a client whose race_ready carried a code outside [enum RaceConfig.ReadyCode].
const EXCLUDED_BAD_CODE: int = -2
## Lowercase hex digits: the only characters an exclusion message shows of a bake_key.
const HEX_DIGITS: String = "0123456789abcdef"
## Hex characters of a bake_key shown in an exclusion message (display only).
const BAKE_KEY_SHOWN: int = 12
## Microseconds per second (unit conversion).
const USEC_PER_SEC: float = 1000000.0

var _open: bool = false
## Clients whose race_ready the host still waits for.
var _pending: Dictionary[int, bool] = {}
## Clients that replied OK with the host's bake_key, in reply order.
var _ok: PackedInt32Array = PackedInt32Array()
## When the wait ends, microseconds.
var _deadline_usec: int = 0
## The largest round trip a ready client reported this race, seconds.
var _rtt_max: float = 0.0
## Excluded clients whose connection is still closing; their records and events are dropped.
var _excluded: Dictionary[int, bool] = {}


## Opens the wait for peers (the clients the race config was sent to), ending timeout_s after now_usec. Forgets the
## previous race's pending set, ready list and round trip; excluded clients stay excluded until they disconnect.
## [codeblock]
## ready.open(link.peers(), now_usec, cfg.race_ready_timeout)
## [/codeblock]
func open(peers: PackedInt32Array, now_usec: int, timeout_s: float) -> void:
	_pending.clear()
	_ok = PackedInt32Array()
	_rtt_max = 0.0
	for p: int in peers:
		_pending[p] = true
	_deadline_usec = now_usec + int(timeout_s * USEC_PER_SEC)
	_open = true


## True while the wait is open ([method open] until [method finish] or [method clear]).
func is_open() -> bool:
	return _open


## True while the wait is open and peer has not replied yet (a reply from anyone else is unexpected).
func is_waiting_for(peer: int) -> bool:
	return _open and _pending.has(peer)


## True when the open wait should end at now_usec: every client replied (or was excluded), or the deadline passed.
## [codeblock]
## if ready.is_due(now_usec): finish_wait()
## [/codeblock]
func is_due(now_usec: int) -> bool:
	return _open and (_pending.is_empty() or now_usec >= _deadline_usec)


## The clients still pending, in the order they were added (at the end of the wait: the silent ones).
func pending_peers() -> PackedInt32Array:
	return PackedInt32Array(_pending.keys())


## Closes the wait; any client still pending is forgotten (the caller excluded them first).
func finish() -> void:
	_pending.clear()
	_open = false


## The host's judgement of a race_ready: [enum RaceConfig.ReadyCode].OK when code is OK and bake_key equals
## host_bake_key, else the exclusion code. An OK with another bake_key is BAKE_MISMATCH; a code outside
## [enum RaceConfig.ReadyCode] is [constant EXCLUDED_BAD_CODE]; any other code is itself.
## [codeblock]
## var why: int = RaceReadyTracker.verdict(code, bake_key, rc.bake_key)
## [/codeblock]
static func verdict(code: int, bake_key: String, host_bake_key: String) -> int:
	if code == RaceConfig.ReadyCode.OK and bake_key == host_bake_key:
		return RaceConfig.ReadyCode.OK
	if code == RaceConfig.ReadyCode.OK:
		return RaceConfig.ReadyCode.BAKE_MISMATCH
	if code < RaceConfig.ReadyCode.OK or code > RaceConfig.ReadyCode.LOAD_FAILED:
		return EXCLUDED_BAD_CODE
	return code


## Records peer as ready with its reported round trip (seconds; a non-finite or negative one counts as none) and
## returns the round trip it counted.
## [codeblock]
## var rtt: float = ready.mark_ready(peer, rtt_max)
## [/codeblock]
func mark_ready(peer: int, rtt_max: float) -> float:
	_pending.erase(peer)
	_ok.append(peer)
	var rtt: float = rtt_max if is_finite(rtt_max) and rtt_max >= 0.0 else 0.0
	_rtt_max = maxf(_rtt_max, rtt)
	return rtt


## Stops waiting for peer and marks it excluded until it disconnects ([method forget]).
func exclude(peer: int) -> void:
	_pending.erase(peer)
	_excluded[peer] = true


## True when peer was excluded and its connection is still closing.
func is_excluded(peer: int) -> bool:
	return _excluded.has(peer)


## peer disconnected: no longer pending nor excluded.
func forget(peer: int) -> void:
	_pending.erase(peer)
	_excluded.erase(peer)


## The connection closed: closes the wait and forgets every pending and excluded peer. The last race's ready list and
## round trip are kept.
func clear() -> void:
	_open = false
	_pending.clear()
	_excluded.clear()


## Copy of the clients that replied OK with the host's bake_key this race, in reply order.
func ready_peers() -> PackedInt32Array:
	return _ok.duplicate()


## The largest round trip, seconds, a ready client reported this race (0 before any).
func rtt_max() -> float:
	return _rtt_max


## The host's message for exclusion code why (a [enum RaceConfig.ReadyCode] or [constant EXCLUDED_BAD_CODE]; code is
## the code the client sent, appended for a bad one). The host's own wording: the client's text is never shown, and
## its bake_key only through [method short_key].
## [codeblock]
## var reason: String = RaceReadyTracker.reason(why, code, bake_key, rc)
## [/codeblock]
static func reason(why: int, code: int, bake_key: String, rc: RaceConfig) -> String:
	var text: String = "unknown race_ready code"
	if why == RaceConfig.ReadyCode.TRACK_MISSING:
		text = "no track package %s" % rc.track_key
	elif why == RaceConfig.ReadyCode.SOURCE_MISMATCH:
		text = "a different track file for %s (source_sha256 differs)" % rc.track_key
	elif why == RaceConfig.ReadyCode.BAKE_MISMATCH:
		text = "track package %s baked differently (bake_key %s, the host's %s)" % [rc.track_key,
				short_key(bake_key), short_key(rc.bake_key)]
	elif why == RaceConfig.ReadyCode.CLOCK_NOT_SYNCED:
		text = "clock not synced with the host"
	elif why == RaceConfig.ReadyCode.LOAD_FAILED:
		text = "track package %s failed to load" % rc.track_key
	if why == EXCLUDED_BAD_CODE:
		text += " %d" % code
	return text


## The message for a client that sent no race_ready within timeout_s seconds.
static func no_reply_reason(timeout_s: float) -> String:
	return "no race_ready reply within %.1f s" % timeout_s


## A bake_key as shown in a message: "none", "invalid" when it holds anything but lowercase hex (it came from a
## client), else its first [constant BAKE_KEY_SHOWN] characters.
static func short_key(key: String) -> String:
	if key.is_empty():
		return "none"
	for i: int in key.length():
		if not HEX_DIGITS.contains(key[i]):
			return "invalid"
	return key.left(BAKE_KEY_SHOWN) + "..." if key.length() > BAKE_KEY_SHOWN else key
