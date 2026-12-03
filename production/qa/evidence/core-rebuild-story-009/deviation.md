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

## Review round (LP concerns and engine advisories)

- Probe points: cart 4 and bike 2 are each derived from that vehicle's own wheel placement (`wheel_offset_x`, `wheel_front_z`, `wheel_rear_z`). The test reads those from the FROZEN `assets/data/vehicles/` files, so the expectation does not move when a fork is edited. No other independent source exists: the GDD states only the counts (4 and 2). The bike's visual z values happen to equal the cart's (-0.7 and 0.75).
- `start_boost_times` must have exactly 4 entries (GDD Driving and Drift 3.2 and 3.1.9: no boost, then levels 1 to 3). `hit_slowdown_profiles` must have exactly 3 (light, medium, heavy), with duration >= 0, min_speed_frac in [0, 1] and decel_frac >= 0 (GDD section 7 Tuning Knobs); all values finite. Pinned as `HIT_PROFILE_COUNT` (3) and `START_BOOST_COUNT` (4) on both sides.
- Unknown-key check accepts only String keys.
- New core_greps rule: no autoload script names a native class, `KartDataLoader` or `kart_data_loader.gd` (the project has no `[autoload]` section today, so it passes with 0 scripts); negative plants in `tools/native_negative_checks.sh`.
- Still open for the owner: the snapshot row has no `surface_id` and no event bits.

- 2026-12-03: the snapshot gap in lines 9 and 20 (no `surface_id`, no event bits) was closed by 286f62b and b57d8dd (SNAP_SURFACE and SNAP_EVENTS).
