class_name FakeNetQueue
extends RefCounted
## The fake-network send queue of [NetLink], ported from the frozen session (core-rebuild story 048; ADR-0006 Migration
## Plan step 2): fake lag, jitter and loss applied to every outgoing message, so a single PC can rehearse the OQ-7 design
## point (150 ms RTT / 30 ms jitter / 5% loss). Pure: the caller passes the time (milliseconds) and the RNG is seeded, so a
## test gets the same drops and due times on every run.
##
## Rules (as the frozen queue):
## - loss applies only to droppable messages (snapshots); a roll of `loss_pct` percent drops one;
## - each message is due at `now + lag_ms + U(0, jitter_ms)`;
## - a reliable message is never due before the previous reliable message on the same channel, so reliable order holds
##   per channel (ENet orders reliable delivery per channel, ADR-0006 section 4). The frozen queue kept one order for all
##   reliable messages; one per channel keeps channel 2 independent of channel 0, as V2 measured on the real link;
## - due messages leave in the order they were pushed.
##
## Usage:
## [codeblock]
## var q := FakeNetQueue.new()
## q.configure(75.0, 30.0, 5.0, 1)
## if q.admit(droppable):
##     q.push(now_ms, &"rpc_event", 1, bytes, bytes.size(), 2, true)
## while q.pop_due(now_ms):
##     send(q.popped_method, q.popped_to, q.popped_payload, q.popped_size)
## [/codeblock]

## Channels a reliable order is kept for (0 control, 1 snapshots, 2 events; ADR-0006 section 4).
const CHANNELS: int = 3
## Percent scale of loss_pct.
const PERCENT: float = 100.0

## Fixed delay added to every message, milliseconds.
var lag_ms: float = 0.0
## Extra random delay, uniform in [0, jitter_ms), milliseconds.
var jitter_ms: float = 0.0
## Chance, percent, that a droppable message is lost.
var loss_pct: float = 0.0
## RPC method of the message the last successful [method pop_due] removed.
var popped_method: StringName = &""
## Destination peer of that message.
var popped_to: int = 0
## Payload of that message (as pushed).
var popped_payload: Variant = null
## Payload bytes of that message, for byte counting.
var popped_size: int = 0

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _last_reliable_at: PackedInt64Array = PackedInt64Array()
var _at: PackedInt64Array = PackedInt64Array()
var _method: Array[StringName] = []
var _to: PackedInt32Array = PackedInt32Array()
var _payload: Array = []
var _size: PackedInt32Array = PackedInt32Array()


func _init() -> void:
	_last_reliable_at.resize(CHANNELS)


## Sets the fake link and reseeds the RNG; drops anything queued.
## [codeblock]
## q.configure(lag, jitter, loss, seed)
## [/codeblock]
func configure(lag: float, jitter: float, loss: float, rng_seed: int) -> void:
	lag_ms = maxf(lag, 0.0)
	jitter_ms = maxf(jitter, 0.0)
	loss_pct = clampf(loss, 0.0, PERCENT)
	_rng.seed = rng_seed
	clear()


## True when messages must wait (lag or jitter set); with only loss set they go out at once.
func has_delay() -> bool:
	return lag_ms > 0.0 or jitter_ms > 0.0


## Rolls the loss for one message: false = lost. Non-droppable messages are never lost and roll nothing.
func admit(droppable: bool) -> bool:
	if not droppable or loss_pct <= 0.0:
		return true
	return _rng.randf() * PERCENT >= loss_pct


## Queues one message sent at now_ms and returns the time it is due, milliseconds. channel: 0 to CHANNELS - 1; reliable:
## keep the order on that channel.
func push(now_ms: int, method: StringName, to_peer: int, payload: Variant, size: int, channel: int,
		reliable: bool) -> int:
	var delay: float = lag_ms + (_rng.randf() * jitter_ms if jitter_ms > 0.0 else 0.0)
	var at: int = now_ms + int(delay)
	if reliable and channel >= 0 and channel < CHANNELS:
		at = maxi(at, _last_reliable_at[channel])
		_last_reliable_at[channel] = at
	_at.append(at)
	_method.append(method)
	_to.append(to_peer)
	_payload.append(payload)
	_size.append(size)
	return at


## Removes the first queued message due at now_ms into the popped_* members; false when none is due.
func pop_due(now_ms: int) -> bool:
	for i: int in _at.size():
		if _at[i] <= now_ms:
			popped_method = _method[i]
			popped_to = _to[i]
			popped_payload = _payload[i]
			popped_size = _size[i]
			_at.remove_at(i)
			_method.remove_at(i)
			_to.remove_at(i)
			_payload.remove_at(i)
			_size.remove_at(i)
			return true
	return false


## Messages waiting.
func pending() -> int:
	return _at.size()


## Drops every queued message and the per-channel reliable order.
func clear() -> void:
	_at.clear()
	_method.clear()
	_to.clear()
	_payload.clear()
	_size.clear()
	for c: int in CHANNELS:
		_last_reliable_at[c] = 0
	popped_payload = null
