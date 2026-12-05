class_name NetKartRecord
extends RefCounted
## One kart's snapshot record as it crosses the wire, protocol VERSION 10 (ADR-0006 section 2; core-rebuild story 043).
## [SnapshotCodec] writes a record from it and decodes a record into it. Plain data: no method, no signal.
##
## It holds exactly the fields of the ADR-0006 section 2 table, flat. The ADR's Key Interfaces nest the snapshot fields
## in a `snap: KartSnapshot`; no `KartSnapshot` type exists in the new core (ADR-0007 section 1 reserves the name for a
## native class, and `RaceSim.snapshots()` is a packed float row), so the fields sit here directly. Filling a record from
## `RaceSim.snapshots()`, `progress()` and the sender's accumulators is the sender's job (story 048).
##
## Fields not on the wire (`support_id`, `air_time`, `moved`, `land_airtime`, `land_impact`, `wall_angle`,
## `bump_strength`) are not here; a consumer that needs them sets them to 0 (`support_id` to -1), ADR-0006 section 2.
##
## Preallocate one per receive slot and reuse it:
## [codeblock]
## var rec: NetKartRecord = NetKartRecord.new()     # once, at setup
## if SnapshotCodec.read_record(packet, offset, rec):
##     view.push(rec.tick, rec.position, rec.rotation)
## [/codeblock]

## RacerRegistry slot, 0-255.
var slot: int = 0
## Sender's sim tick of this snapshot, 0 to 2^32 - 1 (time = tick x SIM_DT race time).
var tick: int = 0
## Flags byte bit 0.
var grounded: bool = false
## Flags byte bit 1.
var sinking: bool = false
## Flags byte bit 2.
var hop_airborne: bool = false
## Flags byte bit 3. Ignored when writing (the codec sets it when the position is outside [-2048, +2048) m); set by
## decoding.
var position_clamped: bool = false
## Flags byte bit 4: the owner's `BodyState.mode == FROZEN` (sinking or falling, ADR-0003 v4 P6; ADR-0006 v2.2). A frozen
## remote kart is never contact-eligible ([method RemoteKartView.contact_eligible]). Core-rebuild story 048.
var frozen: bool = false
## Teleport epoch, 0-7 (flags byte bits 5-7, ADR-0006 section 5). The sender's counter mod 8.
var teleport_epoch: int = 0
## World position, metres.
var position: Vector3 = Vector3.ZERO
## Orientation. Read when writing (orthonormalised by the codec); set by decoding from [member rotation].
var basis: Basis = Basis.IDENTITY
## Orientation as decoded, canonical w >= 0 (ADR-0001 section 8). Ignored when writing; set by decoding.
var rotation: Quaternion = Quaternion.IDENTITY
## Total world velocity, m/s (ADR-0003 section 7).
var velocity: Vector3 = Vector3.ZERO
## Signed forward speed, m/s (negative in reverse).
var speed: float = 0.0
## The DriveState drift int, 0-255. Driving & Drift owns the packing.
var drift_state: int = 0
## Boost seconds remaining (wire: milliseconds, u16, saturates at 65.535 s).
var boost: float = 0.0
## Spin seconds remaining (wire: milliseconds, u16, saturates at 65.535 s).
var spin: float = 0.0
## Steer in [-1, 1] (wire: snorm8).
var steer: float = 0.0
## Throttle minus brake in [-1, 1] (wire: snorm8).
var throttle: float = 0.0
## Surface id, 0-255.
var surface_id: int = 0
## OR of the low 8 event bits since the previous send (ADR-0003 section 8 table). Bits 8 and above are dropped on write.
var events: int = 0
## Completed laps (CourseProgress.lap); clamped to 0-255 on write.
var lap: int = 0
## Signed race distance, metres (ADR-0004 section 5).
var distance: float = 0.0
