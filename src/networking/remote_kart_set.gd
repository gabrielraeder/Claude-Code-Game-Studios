class_name RemoteKartSet
extends RefCounted
## Every remote slot's [RemoteKartView], and the simulation's remote sample (ADR-0006 section 8, Key Interfaces as
## superseded by ADR-0007; ADR-0003 v4 tick order; core-rebuild story 046). What ADR-0003's tick calls `remote_views`.
##
## [method sample_into_packed] fills the rows `RaceSim.set_remote(remote_snaps_packed, contact_eligible_mask)` takes
## (native/src/race/race_layout.h, mirrored by [RaceLayout]): one row of [constant RaceLayout.REMOTE_STRIDE] floats per
## remote slot, in slot order: position (3) at [constant RaceLayout.SNAP_POS], basis columns x, y, z (9) at
## [constant RaceLayout.SNAP_BASIS], velocity (3) at [constant RaceLayout.SNAP_VEL], forward speed at
## [constant RaceLayout.SNAP_SPEED]. The remote row carries no `distance`, and the broadphase does not use the wire one (an
## off-course owner sends a held distance with no off-course bit): RaceSim runs its own CourseProgress on the drawn pose
## (story 050, deviation D4), relocated when [method teleported_mask] names the slot. It returns the contact-eligible mask: bit s set for each remote slot s that is
## contact-eligible ([method RemoteKartView.contact_eligible]). An EMPTY view writes a zero position, the identity basis and
## zero velocity and speed (finite, and ineligible). The sampled `distance`, `lap`, `events` (once-only for the consumer)
## and the rest of each record stay readable through [method sampled]; [member RemoteKartView.teleported] through
## [method view_for_slot]. Bits 0 to [constant RaceLayout.MAX_SLOTS] - 1 only, so the mask is never negative.
##
## Parameters as [RemoteKartView]: from `NetConfig` (`snapshot_buffer_size`, `max_extrapolation`,
## `contact_extrapolation_max`) and SIM_DT; nothing is a literal here.
##
## Allocation: [method push], [method sample_into_packed], [method sampled] and [method view_for_slot] allocate nothing;
## the caller sizes `out_snaps` and `out_state` once. Threads: single-thread only. Logging: never; refusals are return
## values.
##
## Usage (tick n, between step_bodies() and step_contact()):
## [codeblock]
## var remotes := RemoteKartSet.new(remote_slots, cfg.snapshot_buffer_size, cfg.max_extrapolation,
##         cfg.contact_extrapolation_max, NativeBootCheck.SIM_DT)
## var rows := PackedFloat32Array(); rows.resize(remotes.remote_count() * RaceLayout.REMOTE_STRIDE)   # once
## var states := PackedByteArray(); states.resize(remotes.remote_count())                             # once
## # per tick:
## var mask: int = remotes.sample_into_packed(n * SIM_DT - view_delay, RemoteKartView.Consumer.SIM, rows, states)
## if mask >= 0:
##     sim.set_remote(rows, mask, remotes.teleported_mask())
## [/codeblock]

## [method sample_into_packed] return value for a refused call. Never a valid mask.
const REFUSED: int = -1
## Floats in one Vector3 (a basis column): row layout, not tuning.
const VEC3_FLOATS: int = 3

var _slots: PackedInt32Array = PackedInt32Array()
var _views: Array[RemoteKartView] = []
var _samples: Array[NetKartRecord] = []
## Slot to index in `_slots`, -1 when the slot is not remote. Sized RaceLayout.MAX_SLOTS.
var _index_of: PackedInt32Array = PackedInt32Array()
var _valid: bool = true


## remote_slots: the remote slots, ascending, each in [0, RaceLayout.MAX_SLOTS), as in RaceSim's slot roles. The other
## arguments go to every [RemoteKartView]. A slot out of range, repeated or out of order is skipped, the set is not
## valid ([method is_valid]) and one push_error names the problem: a setup bug, reported once here, never per packet.
## [codeblock]
## var remotes := RemoteKartSet.new(PackedInt32Array([1, 4]), cfg.snapshot_buffer_size, cfg.max_extrapolation,
##         cfg.contact_extrapolation_max, NativeBootCheck.SIM_DT)
## [/codeblock]
func _init(remote_slots: PackedInt32Array, buffer_size: int, max_extrapolation: float,
		contact_extrapolation_max: float, tick_dt: float) -> void:
	_index_of.resize(RaceLayout.MAX_SLOTS)
	_index_of.fill(-1)
	var previous: int = -1
	for slot: int in remote_slots:
		if slot <= previous or slot >= RaceLayout.MAX_SLOTS:
			_valid = false
			continue
		previous = slot
		_index_of[slot] = _slots.size()
		_slots.append(slot)
		_views.append(RemoteKartView.new(slot, buffer_size, max_extrapolation, contact_extrapolation_max, tick_dt))
		_samples.append(NetKartRecord.new())
	if not _valid:
		push_error("RemoteKartSet: remote slots must be unique, ascending and in [0, RaceLayout.MAX_SLOTS); got %s"
				% str(remote_slots))


## False when construction skipped a bad, repeated or out-of-order slot. The composition root checks it once at setup.
## [codeblock]
## var remotes := RemoteKartSet.new(remote_slots, ...)
## assert(remotes.is_valid())
## [/codeblock]
func is_valid() -> bool:
	return _valid


## Number of remote slots (rows in [method sample_into_packed]).
## [codeblock]
## rows.resize(remotes.remote_count() * RaceLayout.REMOTE_STRIDE)
## [/codeblock]
func remote_count() -> int:
	return _slots.size()


## Routes rec to its slot's view. False when rec.slot is not remote, or the view refuses it (duplicate, older, STALE).
## [codeblock]
## if SnapshotCodec.read_record(packet, at, rec):
##     remotes.push(rec)
## [/codeblock]
func push(rec: NetKartRecord) -> bool:
	var view: RemoteKartView = view_for_slot(rec.slot)
	if view == null:
		return false
	return view.push(rec)


## Samples every view at t for consumer, writes one [constant RaceLayout.REMOTE_STRIDE]-float row per remote slot into
## out_snaps and the [enum RemoteKartView.SampleState] per row into out_state, and returns the contact-eligible mask.
## Returns [constant REFUSED], writing nothing, when out_snaps is not `remote_count() * REMOTE_STRIDE` long, out_state not
## `remote_count()` long, consumer is unknown or t is not finite.
## [codeblock]
## var mask: int = remotes.sample_into_packed(t, RemoteKartView.Consumer.SIM, rows, states)
## [/codeblock]
func sample_into_packed(t: float, consumer: int, out_snaps: PackedFloat32Array, out_state: PackedByteArray) -> int:
	var n: int = _slots.size()
	if out_snaps.size() != n * RaceLayout.REMOTE_STRIDE or out_state.size() != n:
		return REFUSED
	if consumer < 0 or consumer >= RemoteKartView.CONSUMER_COUNT or not is_finite(t):
		return REFUSED
	var mask: int = 0
	for i: int in n:
		var view: RemoteKartView = _views[i]
		var rec: NetKartRecord = _samples[i]
		var state: int = view.sample(t, consumer, rec)
		out_state[i] = state
		var row: int = i * RaceLayout.REMOTE_STRIDE
		var pos: Vector3 = Vector3.ZERO
		var basis: Basis = Basis.IDENTITY
		var vel: Vector3 = Vector3.ZERO
		var speed: float = 0.0
		if state != RemoteKartView.SampleState.EMPTY:
			pos = rec.position
			basis = rec.basis
			vel = rec.velocity
			speed = rec.speed
		_write_vec(out_snaps, row + RaceLayout.SNAP_POS, pos)
		_write_vec(out_snaps, row + RaceLayout.SNAP_BASIS, basis.x)
		_write_vec(out_snaps, row + RaceLayout.SNAP_BASIS + VEC3_FLOATS, basis.y)
		_write_vec(out_snaps, row + RaceLayout.SNAP_BASIS + VEC3_FLOATS + VEC3_FLOATS, basis.z)
		_write_vec(out_snaps, row + RaceLayout.SNAP_VEL, vel)
		out_snaps[row + RaceLayout.SNAP_SPEED] = speed
		if view.contact_eligible(state):
			mask |= 1 << _slots[i]
	return mask


## Bit s set for each remote slot s whose view's last sample passed a teleported record ([member RemoteKartView.teleported]).
## Call it right after [method sample_into_packed] (a later sample for another consumer overwrites the flags) and pass it to
## `RaceSim.set_remote` as `teleported_mask`: RaceSim relocates that slot's CourseProgress instead of stepping it (story 050).
## Allocates nothing.
## [codeblock]
## var mask: int = remotes.sample_into_packed(t, RemoteKartView.Consumer.SIM, rows, states)
## sim.set_remote(rows, mask, remotes.teleported_mask())
## [/codeblock]
func teleported_mask() -> int:
	var mask: int = 0
	for i: int in _slots.size():
		if _views[i].teleported:
			mask |= 1 << _slots[i]
	return mask


## The record [method sample_into_packed] last sampled for slot (lap, distance, events, discrete fields), or null when the
## slot is not remote. Owned by the set: read it, do not keep it across ticks.
## [codeblock]
## var d: float = remotes.sampled(slot).distance   # broadphase distance at the sample time
## [/codeblock]
func sampled(slot: int) -> NetKartRecord:
	if slot < 0 or slot >= RaceLayout.MAX_SLOTS or _index_of[slot] < 0:
		return null
	return _samples[_index_of[slot]]


## The view of slot, or null when the slot is not remote. Use it for PRESENTATION samples and for
## [member RemoteKartView.teleported].
## [codeblock]
## var view: RemoteKartView = remotes.view_for_slot(slot)
## [/codeblock]
func view_for_slot(slot: int) -> RemoteKartView:
	if slot < 0 or slot >= RaceLayout.MAX_SLOTS or _index_of[slot] < 0:
		return null
	return _views[_index_of[slot]]


## Marks slot's view STALE (the owner left). False when the slot is not remote.
## [codeblock]
## for s: int in left_slots:
##     remotes.mark_stale(s)
## [/codeblock]
func mark_stale(slot: int) -> bool:
	var view: RemoteKartView = view_for_slot(slot)
	if view == null:
		return false
	view.mark_stale()
	return true


## Clears every view ([method RemoteKartView.clear]): call on `race_go`.
## [codeblock]
## remotes.clear()
## [/codeblock]
func clear() -> void:
	for view: RemoteKartView in _views:
		view.clear()


## Writes v's three components at offset.
static func _write_vec(buf: PackedFloat32Array, offset: int, v: Vector3) -> void:
	buf[offset] = v.x
	buf[offset + 1] = v.y
	buf[offset + 2] = v.z   # third float of the Vector3: a layout index, not tuning
