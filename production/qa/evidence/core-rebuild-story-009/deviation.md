# Story 009: deviation from the story's "Types" criterion (for the owner)

The story text (not edited) was drafted before ADR-0007 was accepted. Mapping used:

| Story criterion text | Implemented as | Why |
|---|---|---|
| `KartIntent` in `src/core/kart/` as a preallocated RefCounted | Native struct `dogworks::kart::KartIntent`, `native/src/kart/kart_intent.h` (plain doubles and one bool, trivially copyable, static_asserted, doc-commented, no Dictionary). Field list pinned by test through `KartDataCheck.intent_field_names()` | ADR-0007 / ADR-0003 amendment: KartIntent is internal to native code |
| `KartSnapshot` in `src/core/kart/` as a preallocated RefCounted | The existing `RaceLayout` snapshot row (story 068, `native/src/race/race_layout.h`, `src/core/race_layout.gd`). No second type | Story 068 fixed the packed row; do not duplicate |
| Fields: pose, speed, `surface_id`, event bits | Row has pose (SNAP_POS, SNAP_BASIS), velocity, speed (SNAP_SPEED), flags (teleported, bumped, held, contact-eligible), knock, drive state id, tick. **It has no `surface_id` and no event bits (took-off, landed, wall hit, depenetrated).** | Not added: the row layout is owner-approved (ADR-0003 amendment 2026-11-22). Story 010 (body) needs them and must amend the layout. OWNER: confirm that is the intended place |
| Resources read by native code | `VehicleStats.pack_native()` and `KartPhysicsConfig.pack_native()` return plain Dictionaries; `KartDataCheck.validate_vehicle / validate_config` (native `parse_vehicle` / `parse_config`) check every key and type | ADR-0007 section 2 |
| Loader validation (AC-23) | Enforced on both sides: GDScript `layout_error()` and native parse; `KartDataLoader` runs both | Story criterion "on both sides" per the brief |
| Files list (`kart_physics_tuning.gd`) | Named `kart_physics_config.gd` / `KartPhysicsConfig` | ADR-0003 section 10 names the class `KartPhysicsConfig` |
