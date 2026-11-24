# Proposed snapshot layout amendment (story 010) - APPLIED 2026-11-24 <COMMIT_SHA> (owner approved 2026-11-24; keep SNAP_FLAGS as approved, SNAP_EVENTS carries the full event set)

The owner-approved `snapshots()` row (ADR-0003 story-068 amendment, `native/src/race/race_layout.h`, `src/core/race_layout.gd`) is
20 floats and has no `surface_id` and no event bits. Story 010 did not change it. `KartBody` keeps both as native per-body
state, readable through `KartBody.get_surface_id()`, `KartBody.get_events()` and `KartBody.get_support_id()`.

Driving (story 011) needs `surface_id` from the snapshot (ADR-0003 section 3: `drive()` looks the surface up by id), and the
controller needs the took-off and landed bits (section 4 step 13). Both must reach GDScript or the drive stage through the row.

## Proposal: append two fields, stride 20 -> 22

| Offset | Name | Meaning |
|---|---|---|
| 0-19 | unchanged | as approved |
| 20 | `SNAP_SURFACE` | `surface_id` of the body (majority of the ground hits, kept while airborne, starts at 0). A float is exact for ids below 2^24 (`MAX_ID` is far below) |
| 21 | `SNAP_EVENTS` | event bits as a float, exact below 2^24. Bits 0 to 6 are the ADR-0003 section 8 wire bits (`EV_TOOK_OFF` 0, `EV_LANDED` 1, `EV_WALL_TOUCH` 2, `EV_WALL_IMPACT` 3, `EV_BUMPED` 4, `EV_TELEPORTED` 5, `EV_HOP_AIRBORNE` 6); bit 7 reserved 0; bits 8 to 11 local (`EV_DEPENETRATED`, `EV_DEPEN_GUARD`, `EV_DEPEN_MOVER`, `EV_UNSWEPT_OVERLAP`) |

Consequences if approved:
- `race_layout.h`: `SNAP_STRIDE = 22`, `SNAP_SURFACE = 20`, `SNAP_EVENTS = 21`; the `static_assert` that `SNAP_TICK + 1 == SNAP_STRIDE` must change to
  `SNAP_EVENTS + 1 == SNAP_STRIDE`, and `SNAP_TICK` stays 19 (so the tick is no longer the last field).
- `race_layout.gd` mirror and `tests/unit/race/race_layout_test.gd` pins change with it; `REMOTE_STRIDE` (16) is unaffected.
- `SNAP_FLAGS` bits `SNAP_FLAG_TELEPORTED` (1) and `SNAP_FLAG_BUMPED` (2) duplicate `EV_TELEPORTED` and `EV_BUMPED`. Either keep both
  (flags stay as approved, events carry the full set) or drop the two flag bits in favour of `SNAP_EVENTS`; this is the owner's call.
- Land payload (`land_airtime`, `land_impact`), `wall_angle` and `bump_strength` are not proposed here: stories 014, 015 and 022 add
  them when they exist (a further append, `SNAP_LAND_AIRTIME` and so on, or the event stream).
- Wire encoding stays ADR-0006's: the low 8 bits of `SNAP_EVENTS` are the wire bits; this row is the in-process snapshot.

Story 010 writes neither field into `write_row()` until this is approved; `KartBody.write_row` writes the 20 approved fields only.
