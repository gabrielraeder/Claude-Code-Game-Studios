# Story 053: Castle: items

> **Epic**: Core Rebuild (Phase A)
> **Status**: In Progress
> **Layer**: Feature
> **Type**: Integration
> **Estimate**: M
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-14

## Context

**GDD**: `design/gdd/course-data.md` (§8 Acceptance Criteria)
**Requirement**: ADR-0004 Migration Plan step 3 (Items on box poses and item routes); ADR-0006 follow-up (event kinds 5 and up); `architecture.md` Performance Budgets (items 0.15 ms)
**Roadmap step**: `architecture.md` Phase A Sequencing step 6 (roadmap item 025: Castle Circuit rebuilt). Epic story numbers are not roadmap item numbers.

**ADR Governing Implementation**: ADR-0004: Course Data Format (Accepted); ADR-0006: Network Snapshot for 3D (Accepted)
**ADR Decision Summary**:
- ADR-0004: A binary `CourseData` `.res` (checkpoint gates with group ids and next links plus key groups for laps, routes with baked per-sample and span tables, item-box, respawn and 12 grid poses, oriented `areas`) is built by a `@tool` `CourseBuilder` in `src/core/course/` from a neutral `CourseAuthoring` plus a `CollisionQuery`; per-kart `CourseProgress` runs a sector cursor in O(1) amortised time and handles junctions, shortcuts, wrong-way driving and off-course flight; bots read only routes and tables, never `CollisionQuery`; mirror swaps every left/right field.
- ADR-0006: Protocol VERSION 10: a quantised 41-byte per-kart record batched by the host; reliable gameplay events on their own channel with an ownership check per event kind; a race config carrying track identity, mirror flag and seed, refused on a mismatch; an NTP-style clock with a min-RTT filter and slew that sets the target tick; a `RemoteKartView` that interpolates, caps extrapolation by time, snaps on a teleport epoch that survives packet loss and reports events once per consumer. `NetMetrics` leaves teleports out of the prediction error (closes TD-010).

**ADR Version**: ADR-0004 2026-11-22; ADR-0006 2026-11-22

**Engine**: Godot 4.8-beta3 | **Risk**: HIGH
**Engine Notes**: The `.res` round trip and cache identity are VERIFIED by probe (`prototypes/collision-spike/out/probe_adr45_*`). Scripts the baker touches are `@tool` and loaded by `preload("res://...")` path, not `class_name` (ADR-0005 NV-7). ENet through Godot's multiplayer peer; probes V1, V2, V3 and V5 done (`prototypes/collision-spike/out/`), V4 still to run (Validation 8). Check ENet channel and packet APIs against `docs/engine-reference/godot/` before use.

---

## Acceptance Criteria

*Each criterion cites its source (GDD AC id, ADR Validation Criteria, or `architecture.md`).*

- [ ] **Boxes and routes.** Items run natively (`native/src/items/`, ADR-0007 §1, §3 `configure_items` v2.3) on `CourseData` box poses and item routes; `src/gameplay/items/` keeps only the pickup roll; no `src/legacy` reference (ADR-0004 Migration Plan step 3). (Reworded by the owner, 2026-12-14.)
- [x] **Events.** Item event kinds 5 and up are defined with their `owner_slot` rule and round-trip in `NetEventCodec` (ADR-0006 follow-up).
- [ ] **Behaviour kept.** A new-core equivalent of `item_net_test.sh` passes on Castle Circuit, and an item hit calls `DriveState.hit()` (Driving & Drift AC-14).
- [ ] **Budget.** Items <= 0.15 ms p95 per tick, 12 karts (`architecture.md` Performance Budgets).

---

## Implementation Notes

- Read the frozen `item_manager.gd` as reference only; `ItemDef` / `ItemSet` are shared data in `src/data/`.
- Story 030 left `CourseData.box_route` and `box_along` unbaked (empty); this story fills them in `CourseBuilder` (owner decision 2026-12-04).

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 057: item HUD.

---

## Files

*Pass 1 (2026-12-14): the GDScript half of Items (ADR-0007 section 1, "Items, the split"). The native item stage is
pending a coordinator decision; see `production/qa/evidence/core-rebuild-story-053/README.md`.*

- `src/networking/net_event_codec.gd` (kinds 5 ITEM_USE, 6 BOX_TAKE, 7 BOX_TAKEN; owner_slot rule; OWNER_HOST)
- `src/networking/net_event.gd` (item fields)
- `src/gameplay/items/item_pickup_roll.gd` (new: the odds roll at pickup, seeded from the race seed)
- `tests/unit/items/item_events_test.gd`, `tests/unit/items/item_pickup_roll_test.gd` (new)
- `tests/unit/networking/net_event_codec_test.gd` (unknown kind fixture 5 -> 8)

Still planned (native stage): `native/src/items/`, RaceSim item hooks, `CourseBuilder` box_route/box_along baking,
`tests/integration/items/castle_items_test.gd`. The planned `src/gameplay/items/item_manager.gd` is stale against
ADR-0007 section 1 (items per tick are native).

---

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Integration
**Required evidence**: `tests/integration/items/castle_items_test.gd`, `tests/unit/items/item_events_test.gd` — must exist and pass; run outputs and reports retained in `production/qa/evidence/core-rebuild-story-053/`
**Status**: [ ] Partial: `tests/unit/items/item_events_test.gd` passes (AC Events); `tests/integration/items/castle_items_test.gd` not yet created (needs the native item stage)

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-044-net-event-codec-and-race-config.md`, `production/epics/core-rebuild/story-051-castle-laps-ranking-respawn.md`
- Unlocks: `production/epics/core-rebuild/story-055-castle-bot-race-and-budget.md`

## Scope change (owner, 2026-12-14)

The owner accepted `docs/architecture/proposals/adr-0007-s3-native-items.md` and `adr-0006-s4-item-kinds-version.md` (applied as ADR-0007 v2.3 and ADR-0006 v2.5):
- AC1 reworded: items run natively, `src/gameplay/items/` keeps only the pickup roll; the planned GDScript `item_manager.gd` is withdrawn.
- Hits apply the same tick in stage 7; a client's box take is decided by the host's native sim from `box_request` rows.
- This story may change `CourseBuilder` (copy `box_pose`, bake `box_route`/`box_along` main first) and re-bake Castle and Dungeon.
- One course schema bump 2 -> 3 (the full route pack of story 054 Part A, `route_kind`, `box_*`), landed whole by whichever of 053 or 054 goes first.
- `SnapshotCodec.VERSION` 10 -> 11 in its own small commit, and the `HostAggregator` routing (BOX_TAKE host only, tick-skew drop), both in this story.
- New `ItemSet` fields `max_active_items` (64) and `max_catchup` (3.0 s), with the catch-up spike benched.
- Bot item decisions move to story 055: in this story bots take boxes and hold the item but do not fire.
