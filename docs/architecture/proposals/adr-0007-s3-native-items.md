# Proposal: ADR-0007 §1/§3 — native items: `RaceSim.configure_items`, the item stage, box tables on `CourseRuntime`

Status: ACCEPTED by the owner 2026-12-14 (all open decisions answered as recommended; branch_factor: copy the frozen map). Was: proposed (story 053, 2026-12-14; TD-ADR review 2026-12-14 CONCERNS, findings 1-10 applied, see Review), for owner
review. Amends ADR-0007 §3 (race flow calls, stages 2, 3 and 7) and, through ADR-0007 §1, the packed course schema
(`CourseData.pack_native()`, `NATIVE_SCHEMA_VERSION`), in the **same single bump 2 -> 3** that `adr-0007-s3-native-bots.md`
(story 054) proposes. The protocol side (VERSION 10 -> 11 for kinds 5-7, `HostAggregator` routing) is a separate proposal,
`adr-0006-s4-item-kinds-version.md` (TD finding 10). Nothing here is implemented yet.

## Why

ADR-0007 §1 "Items, the split" (owner, 2026-11-22): native code owns item use, the effects on `DriveState`, items in flight
(motion, hit tests, boxes) and bot item decisions; GDScript keeps the `ItemSet` data (packed), the odds roll at pickup (sent
to native as a `pickup` event), the network hit confirmation and the UI. Story 053 pass 1 (commit 33b6c518) built the
GDScript half: `NetEventCodec` kinds 5 ITEM_USE (30 B), 6 BOX_TAKE (9 B), 7 BOX_TAKEN (9 B) and `ItemPickupRoll`. The
native half cannot start because three inputs are missing:

1. **No call carries item tuning.** §3 lists the race-flow calls; `configure_respawn` and `configure_laps` were each added
   by amendment. `ItemSet` / `ItemDef` (`src/data/`) have no `pack_native()` and no `RaceSim` call. §2 allows Resources
   "only to setup and configure calls, and only as their packed form".
2. **Boxes never reach `CourseData`.** `src/pipeline/track_baker.gd` fills `CourseAuthoring.item_boxes`, but
   `CourseBuilder` (`src/core/course/course_builder.gd`, output assembly near line 2277) writes respawns, routes and grid
   and never writes `box_pose`, `box_route` or `box_along`. A baked Castle has **zero boxes** today, not only unbaked
   `box_route`/`box_along` as the story says. And `pack_native()` carries no box key, so native code cannot see them.
3. **The route kind does not reach native code.** ADR-0004 §8: homing projectiles follow a route of kind `item` (falling
   back to `main`). Story 054's proposal (Part A) moves every route field to `CourseRuntime` except the kind, which this
   proposal packs.

The wire is also ahead of the version (kinds 5-7 exist, `SnapshotCodec.VERSION` is still 10, and `HostAggregator` forwards
BOX_TAKE to every client); that is `adr-0006-s4-item-kinds-version.md`, which does not wait for this proposal.

## Proposed text

### A. Boxes and item routes join the packed course (shared bump `NATIVE_SCHEMA_VERSION` 2 -> 3)

**One bump, two stories.** The owner approves one course schema change. Version 3 is the union of the keys below; whichever
of story 053 or story 054 implements first lands the **whole** version-3 pack (both stories' keys, plus the
`CourseRuntime.create` checks), and the second story only reads keys that already exist. No version 4 for either story.

| Story | Keys added to `CourseData.pack_native()` at version 3 |
|---|---|
| 054 (bots proposal Part A) | The full per-route pack: every ADR-0004 §2 `CourseRoute` field except `id`, `kind` and `branch_type`, per the revised bots proposal Part A; CSR over routes, floats as PackedFloat64Array. Per route: `route_closed`, `route_length`, `route_spacing`, `route_fork`, `route_merge`, `route_fork_along`, `route_merge_along`, `route_min_speed`, `route_min_boost`, `route_lane_count`. Per sample (`route_sample_start`): `route_pos`, `route_tangent`, `route_up`, `route_half_left`, `route_half_right`, `route_clear_left`, `route_clear_right`, `route_edge_flags`, `route_s_main`, `route_span_next`. Lanes: `route_lane_start`, `route_lane_offset`. CPU hints: `route_hint_start`, `route_hint_flags`, `route_cap_start`, `route_speed_cap`. Per span (`route_span_start`): `span_from`, `span_to`, `span_lat_lo`, `span_lat_hi`, `span_value`, `span_kind`, `span_ref`, `span_side`. No `main_route` (dropped as redundant with `route_kind`) and no route kind: `kind` is packed only by 053 below, so the two sets do not overlap |
| 053 (this proposal) | `route_kind` (PackedInt32Array, one per route: 0 main, 1 branch, 2 cpu, 3 item, 4 cut; the codes are `CourseRoute` consts resolved at pack time, so no `StringName` reaches native code; the single owner of the route kind, and `CourseRuntime.create` takes the main index from it); `box_origin`, `box_x`, `box_y`, `box_z` (PackedVector3Array, `box_pose` origin and basis columns as stored, the respawn layout); `box_route` (PackedInt32Array); `box_along` (**PackedFloat64Array**: stored as float32, widened to double like every route float in Part A, because it is an along on a route and is compared with `route_length` and `along_for_s`; the widening is exact. Changed from the earlier draft's PackedFloat32Array; `gate_s` keeps its schema-2 form) |

`CourseRuntime.create` copies them into `CourseTables` (sized at load) and checks every key, type and length, a refusal
naming the key: `route_kind` one per route, each in 0..4, and **exactly one route has `route_kind` 0** (ADR-0004 §2); that
route is the main index (there is no `main_route` key to agree with); `box_*` all of one length; `box_route` in
0..routes - 1. Homing items read `route_up` and the road widths of Part A, so 053 needs the full pack, not a partial one.
Mirror: `CourseData.mirrored()` already mirrors `box_pose` and copies `box_route`/`box_along`; the pack reads the mirrored
course, as for gates.

**`CourseBuilder` change (story 053, re-bakes the courses).** `CourseBuilder` copies `item_boxes` into `box_pose` in
`kk_index` order, and bakes `box_route`/`box_along` by locating each box origin with the route locate of ADR-0004 §6: `main`
first, then the other routes in index order; the first with `outside == 0` wins. A box no route holds is a FAIL check line
naming the box. `BUILDER_VERSION` goes up, so Castle Circuit and Dungeon Depths re-bake (ADR-0005 bake key). This carries
out ADR-0004 (the §2 box fields, the §14 builder) and the owner decision of 2026-12-04; the only new ADR text is the
"`main` first" bake rule, for the owner's next ADR-0004 amendment.

### B. New race-flow call (ADR-0007 §3, after the `configure_laps` bullet)

> - **`configure_items(packed: Dictionary) -> String`** (amended, story 053). Item tuning reaches `RaceSim` through this
>   bound call, made after `create()` and after the course is wired, before the first tick, like `configure_respawn`.
>   - The packed form comes from `ItemSet.pack_native()` (`src/data/item_set.gd`, `assets/data/items/item_set.tres`): a
>     fixed-key Dictionary with its own `schema_version` (1); every key and type checked, a refusal names the key.
>     - Per item (`item_count` entries, `ItemSet.items` order, which is the wire `item_kind`): `item_behaviour`
>       (PackedInt32Array: 0 boost, 1 straight shot, 2 dropped hazard, 3 homing, 4 shield, resolved from `ItemDef.id` at
>       pack time); `item_duration`, `item_speed`, `item_radius`, `item_lifetime`, `item_arm_time`, `item_spawn_offset`,
>       `item_turn_rate`, `item_lose_range`, `item_pass_miss` (PackedFloat64Array); `item_max_bounces` (PackedInt32Array).
>     - Scalars: `box_respawn`, `roulette_time`, `box_pickup_radius`, `box_height_tolerance`, `kart_hit_radius`,
>       `hit_height_tolerance`, `max_catchup` (float, s or m); `hit_slowdown_profile`, `max_active_items` (int).
>     - Not packed: `odds` (the GDScript roll), `roulette_tick` (HUD), `box_ask_retry` (the client's GDScript resend),
>       `color`, `accent`, `display_name` (presentation).
>     - Times become ticks at configure (`round(s x SIM_HZ)`), as `configure_respawn` does.
>   - **Refusals** (each names the key or rule; a refused call leaves the race without items): no course wired, or a course
>     pack below schema 3; `hit_slowdown_profile` outside 0..`HIT_PROFILE_COUNT` - 1; `item_count` outside 1..254 (255 is
>     the wire's "none"); more than 65535 boxes (the wire's u16 box); a nonzero time that rounds to 0 ticks; an `ItemDef.id`
>     with no behaviour; `event_capacity < slot_count x 3 + max_active_items`; a call after tick 0. `ItemSet.items` order is
>     part of the protocol (it is the wire `item_kind`); the handshake does not check it yet (story 056).
>   - The setup schema is unchanged: `SETUP_SCHEMA_VERSION` stays 1.
>   - A race with no `configure_items` keeps today's behaviour: no boxes are tested, the item column is ignored, item events
>     in `apply_events` are refused with a counter. So every existing scripted run, determinism trace and golden is unchanged
>     until a caller configures items.
>   - **State** (native, `native/src/items/`, owned by `RaceSim`, sized at configure, no growth): per slot `held`, `granted`
>     and its ready tick, `shield_until`, the previous item-button value, a use counter; per box `free_at_tick`; an item pool
>     of `max_active_items` entries (`seq`, item, owner, target, position, direction, up, route, along, lateral, age, bounces);
>     on the host a box-request queue of `slot_count` entries.
>   - **Item identity.** `seq` = owner slot x 65536 + that slot's use counter; a use past 65535 is refused; the pool is keyed
>     by `seq`. (The event payload is float32, exact only to 2^24; the largest `seq`, 11 x 65536 + 65535, is inside it. ITEM_HIT
>     carries `seq` but no owner, so the owner is read from `seq`.)
>   - **Stage 2** (`hook_apply_event`): `pickup` (slot, box, item) sets `granted` with ready tick `tick + roulette_ticks`
>     when the slot holds nothing, and marks the box taken until `tick + box_respawn_ticks`; `box_taken` (a client: the
>     host's grant) marks the box; `item_use` from another PC spawns the item and steps it `clamp(tick - use_tick, 0,
>     max_catchup_ticks)` times, and a remote ITEM_USE that finds the pool full is dropped and counted; `item_hit` from
>     another PC ends that `seq` and drops the victim's shield when `blocked`, and an ITEM_HIT for an unknown or ended `seq`
>     only drops the shield. On the host, `box_request` (slot, box, wants), the host's row for a client's BOX_TAKE, joins the
>     box-request queue in arrival order; a second request from one slot in one tick, or a `box_request` on a client, is
>     refused and counted.
>   - **Stage 3** (`step_drive`), per owned slot (local; bot when the bot stage fills the column), in slot order: a rising
>     edge on the driver row's item column with `held >= 0` uses it. Boost: `DriveState` boost max-merged to `duration`.
>     Shield: `shield_until`. Shot, hazard and homing: a pool entry, keyed by the new `seq`, at `spawn_offset` ahead of
>     (behind, for the hazard) the kart along its ground-projected forward; homing targets the slot one place ahead in last
>     tick's ranking. Emits `item_use` into the event pair. A full pool refuses the use, keeps the item and counts it.
>   - **Stage 7** (`step_progress_items_hazards`), after respawn: (a) items in flight step in pool order: lifetime; the shot
>     follows the ground with `CollisionQuery.cast_ground` and reflects off `sweep_walls` normals, ending after
>     `max_bounces`; the homing item follows its item route (the first `item` route holding it at spawn, else `main`) by
>     along and lateral, the target's along from `along_for_s`. (b) Hit tests, owned victims only (the victim's PC decides,
>     ADR-0006 §4), in pool then slot order: reach `radius + kart_hit_radius`, separation along the item's up within
>     `hit_height_tolerance`, the frozen exclusions (owner until the hazard is armed, homing hits only its target, a
>     spinning, immune or sinking kart). A shield blocks and drops; otherwise `DriveState.hit()`, the hit slowdown profile
>     and hit immunity apply **the same tick**. Emits `item_hit`. (c) Box touch. Local touches first: owned slots not
>     finished or sinking, in slot order, free boxes in box order: in the box's ground plane within `box_pickup_radius`,
>     along its Y within `box_height_tolerance`. On the host, then the box-request queue in arrival order: a request for a
>     box still free wins it, otherwise it is refused and counted. On the host every winner marks the box taken at once and
>     emits `box_touch` (slot, box, wants: holds nothing and nothing granted for a local touch, the request's `wants` for a
>     request). On a client a local touch emits `box_touch` and the box stays up until BOX_TAKEN.
>   - **Event rows.** `configure_items` refuses when `event_capacity < slot_count x 3 + max_active_items`. Stage 7 emits
>     `item_hit` before `box_touch`.
>   - **Items in flight across PCs.** Items in flight need not agree across PCs. The copy on the victim's PC decides hits on
>     that victim. An ITEM_HIT for an unknown or ended `seq` only drops the shield. A remote ITEM_USE that finds the pool
>     full is dropped and counted.
>   - **After `end_tick` (GDScript):** host: GDScript rolls only for `box_touch` rows: each -> `ItemPickupRoll.roll` when
>     `wants`, BOX_TAKEN to all, and a `pickup` into the taker's next tick's `apply_events` (the §1 one-tick pickup latency;
>     on the taker's PC, the host for its own karts and bots). Client: a `box_touch` -> BOX_TAKE to the host (no roll),
>     resent after `box_ask_retry`; a received BOX_TAKE on the host -> a `box_request` row. `item_use` -> ITEM_USE,
>     `item_hit` -> ITEM_HIT.
>   - **Randomness (§4):** the item stage draws nothing; homing targets come from ranking. Any later native item draw (bot
>     item decisions) uses only its slot's `items` stream (`KartRegistry.SYSTEMS[1]`, consumer slot x SYSTEM_COUNT + 1), so
>     the `bot` stream's fixed draw order in the bots proposal is untouched. The odds roll stays GDScript (`hash([race_seed,
>     box, take])`, host only; the result travels on the wire).
>   - **Allocation:** none per tick; pool, box arrays, the box-request queue and event rows are sized at configure and course
>     wire.
>   - **Budget:** items <= 0.15 ms p95 per tick, 12 karts (`architecture.md`). `stage_usec()` keeps one element per stage,
>     so the bench measures the items-on minus items-off delta of stages 2 + 3 + 7 on Castle with a full pool, and reports
>     the worst single catch-up tick separately: stage 2 can step a remote item up to `max_catchup` x `SIM_HZ` = 180 times
>     (3 s), each step a ground cast and a wall sweep.
>   - Rejected: keys in the `create()` setup dictionary (a `SETUP_SCHEMA_VERSION` bump); a GDScript `ItemManager` stepping per
>     tick (contradicts §1; the story's planned `src/gameplay/items/item_manager.gd` is withdrawn); hits applied the next tick
>     through `apply_events` (one tick later than the frozen game's `_victim_hit`, and §3 stage 7 already names same-tick
>     local effects); a free-running u32 `seq` (not exact in the float32 payload, and ITEM_HIT has no owner); the host
>     granting a client's box take in GDScript (the sim would not order it against the host's own touches).

### C. Protocol (moved)

VERSION 10 -> 11 for kinds 5-7 and the `HostAggregator` routing are in `adr-0006-s4-item-kinds-version.md` (TD finding 10).

## Consequences

- **Schema pins.** Course pack 2 -> 3 (shared with 054): `tests/unit/course/course_progress_test.gd`,
  `tests/unit/course/course_laps_respawn_test.gd` and any test building a `CourseRuntime` from a hand-made dictionary; a
  refusal case for zero and for two `route_kind` 0 routes. New `tests/unit/items/item_set_pack_test.gd` pins
  `ItemSet.pack_native()`. `tests/unit/race/race_sim_factory_test.gd` `SIGNATURES` gains `configure_items`; one refusal case
  per `configure_items` refusal. `tests/unit/course/course_data_schema_test.gd` is unchanged (the box fields exist).
- **Builder.** New builder tests for box copy and `box_route`/`box_along`; `BUILDER_VERSION` up; Castle and Dungeon `.res`
  re-bake; `tools/regression.sh` track checks re-run, and after the re-bake they show only the expected Castle `mesh.slope`
  FAIL.
- **Golden and pinned traces.** Expected unchanged: no trace harness calls `configure_items`, and the version-3 pack changes
  no gate, respawn or grid value. This must be shown by a `tools/regression.sh` trace compare against golden
  `49451054b9eb8ce1e683984bdd8916f4ef2b5f54fb8022c187bc5cf16ee39226`; a moved hash stops the story, and the golden is not
  touched or re-captured. New: a same-machine items-on determinism pair (two runs of one items-on race give equal traces,
  and debug == release).
- **Stays GDScript:** `ItemSet`/`ItemDef` data and `pack_native()`; the odds roll at pickup on the host (`ItemPickupRoll`);
  BOX_TAKE resend; the network hit confirmation and routing (`NetEventCodec`, `HostAggregator`); roulette HUD
  (`roulette_tick`), item visuals and sounds (story 057 HUD).
- **Story 053 files then:** `native/src/items/` (item stage), `native/src/race/race_sim.*` (configure call, stage hooks),
  `src/data/item_set.gd` (`pack_native`, two new fields), `src/core/course/course_data.gd` and `course_builder.gd`,
  `tests/integration/items/castle_items_test.gd`. The protocol files are listed in `adr-0006-s4-item-kinds-version.md`.

## Review

- **TD-ADR 2026-12-14: CONCERNS, findings 1-10 applied.** The TD agrees with the same-tick hit in stage 7 (§3 stage 7
  "same-tick local effects", the HAZARD_HIT precedent, immunity before the next pool item; `end_tick` writes snapshots).
  1. HIGH, `seq` identity: owner slot x 65536 + use counter, a use past 65535 refused, pool keyed by `seq` (B, Item identity).
  2. HIGH, client box take: decided by the host's sim from `box_request` rows, local touches first; GDScript rolls only for
     `box_touch` rows (B, stages 2 and 7(c), After `end_tick`).
  3. MED, shared bump table: 054 row per the revised bots Part A; `CourseRuntime.create` checks exactly one `route_kind` 0;
     `box_along` widened to double (A).
  4. MED, bench: stages 2 + 3 + 7 delta, worst catch-up tick reported separately (B, Budget).
  5. MED, event buffer: the `event_capacity` refusal; `item_hit` before `box_touch` (B, Event rows).
  6. MED, PC disagreement: the TD's four sentences (B, Items in flight across PCs; stage 2).
  7. LOW, `configure_items` refusals listed; `ItemSet.items` order is protocol, handshake check in 056 (B, Refusals).
  8. LOW, story 053 AC1 contradicts §1: suggested wording in owner decision 8 (the story is not edited here).
  9. LOW, traces: only the expected Castle `mesh.slope` FAIL after the re-bake; items-on determinism pair; golden untouched
     (Consequences).
  10. LOW, split: protocol parts C and D moved to `adr-0006-s4-item-kinds-version.md`; the builder change is marked as
      carrying out ADR-0004 and the owner decision of 2026-12-04, with only the "`main` first" rule new (A).

## Open decisions for the owner

1. **Approve the native item stage and `configure_items(ItemSet.pack_native())` as written in B, with TD findings 1 and 4-7
   (`seq` identity, catch-up bench, event-buffer refusal, PCs may disagree on items in flight, refusals)?** Recommended: yes;
   it is the §1 split with the `configure_respawn` pattern.
2. **Item hit on the victim's PC: the same tick in stage 7 (frozen behaviour), or the next tick through `apply_events`?**
   Recommended: the same tick (the TD agrees); ITEM_HIT in `apply_events` then only ends the item and drops shields on the
   other PCs.
3. **One course schema bump 2 -> 3 = the full route pack (054 Part A) + `route_kind` + `box_*` (053), landed whole by
   whichever story goes first?** Recommended: yes, so there is one bump and one set of pin changes.
4. **May story 053 change `CourseBuilder`: copy `box_pose` (missing today), bake `box_route`/`box_along` `main` first, and
   re-bake Castle and Dungeon?** Recommended: yes; without it the course has no boxes.
5. **A client's box take: decided natively by the host's sim from `box_request` rows (local touches first, then requests in
   arrival order), or in GDScript?** Recommended: natively.
6. **Protocol VERSION 11 and `HostAggregator` routing:** decided in `adr-0006-s4-item-kinds-version.md` (recommended: both in
   story 053).
7. **Two new `ItemSet` fields: `max_active_items` (pool size, 64) and `max_catchup` (s, the frozen literal `MAX_CATCHUP`
   3.0), with the catch-up spike benched?** Recommended: yes; both are limits the tuning rule puts in data.
8. **Bot item decisions in story 055 (in 053 bots take boxes and hold the item but do not fire), and story 053 AC1 reworded
   to "Items run natively (`native/src/items/`, ADR-0007 §1) on CourseData box poses and item routes;
   `src/gameplay/items/` keeps only the pickup roll."?** Recommended: yes to both. The AC1 rewording is a scope change; the
   story file is not edited by this proposal.

## Out of scope

- **ItemDef and ItemSet fields from the 2D era need a 3D review** (a game-designer pass; values kept as they are until then):
  - `ItemDef.spawn_offset`: metres ahead or behind on a flat plane; in 3D, along the kart's ground-projected forward, and
    whether it may start inside a wall.
  - `ItemDef.speed`: planar speed; in 3D, along the ground tangent on slopes and in the air.
  - `ItemDef.radius` and `ItemSet.kart_hit_radius`: 2D circle contact; in 3D, sphere or capsule.
  - `ItemDef.max_bounces`: bounces off the 2D road edge (`wall_offset`); in 3D, off `sweep_walls` normals, including steep
    slopes and ramps.
  - `ItemDef.turn_rate`: sideways m/s on the 2D track's lateral; in 3D, lateral on the item route.
  - `ItemDef.lose_range`, `ItemDef.pass_miss`: along the 2D track `s`; in 3D, along the item route via `along_for_s`,
    across forks and wraps.
  - `ItemSet.box_pickup_radius`: "on the ground plane"; `ItemSet.box_height_tolerance` and `ItemSet.hit_height_tolerance`:
    world Y; in 3D, along the box or item up axis on banked and inverted-slope road.
  - Missing: the box hover height (ADR-0004 §8 makes it `ItemSet` tuning; the frozen game used `theme.item_box_size`) and
    the item draw height (frozen literal `ITEM_Y` 0.6). Presentation only, not packed.
- Item HUD (story 057). Bot item decisions (open decision 8). The networked race wiring (story 056), including a handshake
  check of `ItemSet.items` order.
