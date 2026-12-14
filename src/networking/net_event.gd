class_name NetEvent
extends RefCounted
## One decoded reliable gameplay event, protocol VERSION 10 (ADR-0006 section 4; core-rebuild story 044).
## [method NetEventCodec.decode] fills it. Plain data: no method, no signal.
##
## One record type for every kind: [member kind] says which fields are meaningful. A decode writes [member kind] and
## that kind's fields only; the fields of other kinds keep whatever they held before. The ADR's Key Interfaces decode a
## BUMP into a `KartEvent`; no `KartEvent` type exists in the new core (ADR-0007 moves events to
## `RaceSim.apply_events(headers, payload)`), so the fields sit here flat, as [NetKartRecord] does for snapshots.
##
## Preallocate one and reuse it:
## [codeblock]
## var ev: NetEvent = NetEvent.new()                 # once, at setup
## if NetEventCodec.decode(bytes, ev) and ev.kind == NetEventCodec.Kind.BUMP:
##     queue_bump(ev.to_slot, ev.from_slot, ev.tick, ev.impulse, ev.strength)
## [/codeblock]

## [enum NetEventCodec.Kind] value of the last successful decode; 0 before any.
var kind: int = 0

## BUMP: the slot that was hit (the event goes to its owner).
var to_slot: int = 0
## BUMP: the slot that hit; the host checks its owner (ADR-0006 section 4).
var from_slot: int = 0
## BUMP, ITEM_HIT, HAZARD_HIT, ITEM_USE, BOX_TAKE, BOX_TAKEN: sim tick, 0 to 2^32 - 1. For BUMP, the pose tick on the victim's timeline.
var tick: int = 0
## BUMP: impulse in the world frame of the loaded (possibly mirrored) track, f16 per axis on the wire.
var impulse: Vector3 = Vector3.ZERO
## BUMP: bump strength, f16 on the wire.
var strength: float = 0.0

## ITEM_HIT, ITEM_USE: item sequence number, 0 to 2^32 - 1 (Items owns its meaning; an ITEM_HIT names the seq of
## the ITEM_USE that fired the item).
var seq: int = 0
## ITEM_HIT: the slot that was hit; the host checks its owner (victim-confirmed).
var victim: int = 0
## ITEM_HIT: true when the hit was blocked.
var blocked: bool = false
## ITEM_HIT, ITEM_USE, BOX_TAKEN: item kind, 0-255 (Items owns the numbering: the `ItemSet.items` index;
## BOX_TAKEN [constant NetEventCodec.ITEM_NONE] for none).
var item_kind: int = 0

## HAZARD_HIT, FINISH, BOX_TAKE, BOX_TAKEN: the kart's slot; the host checks its owner (BOX_TAKEN: the taker, sent
## by the host only).
var slot: int = 0
## HAZARD_HIT: collider id of the hazard, 0 to 2^32 - 1.
var collider_id: int = 0
## HAZARD_HIT: outcome code, 0-255 (Hazards owns the numbering).
var outcome: int = 0

## FINISH: finish time in race seconds, f64 on the wire.
var finish_time: float = 0.0

## ITEM_USE (story 053): the firer's slot; the host checks its owner.
var owner: int = 0
## ITEM_USE: the target slot of a homing item, or [constant NetEventCodec.NO_TARGET].
var target: int = 0
## ITEM_USE: where the item appears, world frame of the loaded (possibly mirrored) track, f32 per axis on the wire.
var position: Vector3 = Vector3.ZERO
## ITEM_USE: the item's launch direction, world frame, f16 per axis on the wire.
var direction: Vector3 = Vector3.ZERO

## BOX_TAKE, BOX_TAKEN (story 053): item box index (`CourseData.box_pose`), 0-65535.
var box: int = 0
## BOX_TAKE: true when the taker holds no item and wants one; false breaks the box for nothing.
var wants_item: bool = false
