# Proposal: ADR-0007 §1/§3 — native items: `RaceSim.configure_items`, the item stage, box tables on `CourseRuntime`

Status: proposed (story 053, 2026-12-14, for owner review). Amends ADR-0007 §3 (race flow calls, stages 2, 3 and 7) and,
through ADR-0007 §1, the packed course schema (`CourseData.pack_native()`, `NATIVE_SCHEMA_VERSION`), in the **same single
bump 2 -> 3** that `adr-0007-s3-native-bots.md` (story 054) proposes. Touches ADR-0006 §1/§4 (protocol VERSION, kinds 5-7).
Nothing here is implemented yet.

## Why

ADR-0007 §1 "Items, the split" (owner, 2026-11-22): native code owns item use, the effects on `DriveState`, items in flight
(motion, hit tests, boxes) and bot item decisions; GDScript keeps the `ItemSet` data (packed), the odds roll at pickup (sent
to native as a `pickup` event), the network hit confirmation and the UI. Story 053 pass 1 (commit 33b6c518) built the
GDScript half: `NetEventCodec` kinds 5 ITEM_USE (30 B), 6 BOX_TAKE (9 B), 7 BOX_TAKEN (9 B) and `ItemPickupRoll`. The
native half cannot start because four inputs are missing:

1. **No call carries item tuning.** §3 lists the race-flow calls; `configure_respawn` and `configure_laps` were each added
   by amendment. `ItemSet` / `ItemDef` (`src/data/`) have no `pack_native()` and no `RaceSim` call. §2 allows Resources
   "only to setup and configure calls, and only as their packed form".
2. **Boxes never reach `CourseData`.** `src/pipeline/track_baker.gd` fills `CourseAuthoring.item_boxes`, but
   `CourseBuilder` (`src/core/course/course_builder.gd`, output assembly near line 2277) writes respawns, routes and grid
   and never writes `box_pose`, `box_route` or `box_along`. A baked Castle has **zero boxes** today, not only unbaked
   `box_route`/`box_along` as the story says. And `pack_native()` carries no box key, so native code cannot see them.
3. **Item routes do not reach native code.** ADR-0004 §8: homing projectiles follow a route of kind `item` (falling back to
   `main`). Story 054's proposal moves the route tables to `CourseRuntime` but carries no route kind.
4. **The wire is ahead of the version.** ADR-0006 §4: "Adding a kind bumps VERSION". Kinds 5-7 exist; `SnapshotCodec.VERSION`
   is still 10. `HostAggregator.route_event` sends kinds 5-7 through its default branch: `ROUTE_ALL` with no tick-skew
   check, so a client's BOX_TAKE would be forwarded to every client.

## Proposed text

### A. Boxes and item routes join the packed course (shared bump `NATIVE_SCHEMA_VERSION` 2 -> 3)

**One bump, two stories.** The owner approves one course schema change. Version 3 is the union of the keys below; whichever
of story 053 or story 054 implements first lands the **whole** version-3 pack (both stories' keys, plus the
`CourseRuntime.create` checks), and the second story only reads keys that already exist. No version 4 for either story.

| Story | Keys added to `CourseData.pack_native()` at version 3 |
|---|---|
| 054 (bots proposal Part A) | The full per-route pack: every ADR-0004 §2 `CourseRoute` field except `id`, `kind`, `branch_type`, CSR over routes, floats as PackedFloat64Array. Per route: `route_closed`, `route_length`, `route_spacing`, `route_fork`, `route_merge`, `route_fork_along`, `route_merge_along`, `route_min_speed`, `route_min_boost`, `route_lane_count`. Per sample (`route_sample_start`): `route_pos`, `route_tangent`, `route_up`, `route_half_left`, `route_half_right`, `route_clear_left`, `route_clear_right`, `route_edge_flags`, `route_s_main`, `route_span_next`. Lanes: `route_lane_start`, `route_lane_offset`. CPU hints: `route_hint_start`, `route_hint_flags`, `route_cap_start`, `route_speed_cap`. Per span (`route_span_start`): `span_from`, `span_to`, `span_lat_lo`, `span_lat_hi`, `span_value`, `span_kind`, `span_ref`, `span_side`. No `main_route` (dropped as redundant with `route_kind`) and no route kind: `kind` is packed only by 053 below, so the two sets do not overlap |
| 053 (this proposal) | `route_kind` (PackedInt32Array, one per route: 0 main, 1 branch, 2 cpu, 3 item, 4 cut; the codes are `CourseRoute` consts resolved at pack time, so no `StringName` reaches native code; the single owner of the route kind, and `CourseRuntime.create` takes the main index from it); `box_origin`, `box_x`, `box_y`, `box_z` (PackedVector3Array, `box_pose` origin and basis columns as stored, the respawn layout); `box_route` (PackedInt32Array); `box_along` (PackedFloat32Array, as stored, like `gate_s`) |

`CourseRuntime.create` copies them into `CourseTables` (sized at load) and checks every key, type and length (`box_*` all of
one length; `box_route` in 0..routes - 1). Mirror: `CourseData.mirrored()` already mirrors `box_pose` and copies
`box_route`/`box_along`; the pack reads the mirrored course, as for gates.

**`CourseBuilder` change (story 053, re-bakes the courses).** `CourseBuilder` copies `item_boxes` into `box_pose` in
`kk_index` order, and bakes `box_route`/`box_along` by locating each box origin with the route locate of ADR-0004 §6: `main`
first, then the other routes in index order; the first with `outside == 0` wins. A box no route holds is a FAIL check line
naming the box. `BUILDER_VERSION` goes up, so Castle Circuit and Dungeon Depths re-bake (ADR-0005 bake key).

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
>   - The setup schema is unchanged: `SETUP_SCHEMA_VERSION` stays 1.
>   - A race with no `configure_items` keeps today's behaviour: no boxes are tested, the item column is ignored, item events
>     in `apply_events` are refused with a counter. So every existing scripted run, determinism trace and golden is unchanged
>     until a caller configures items.
>   - **State** (native, `native/src/items/`, owned by `RaceSim`, sized at configure, no growth): per slot `held`, `granted`
>     and its ready tick, `shield_until`, the previous item-button value, a use counter; per box `free_at_tick`; an item pool
>     of `max_active_items` entries (`seq`, item, owner, target, position, direction, up, route, along, lateral, age, bounces).
>   - **Stage 2** (`hook_apply_event`): `pickup` (slot, box, item) sets `granted` with ready tick `tick + roulette_ticks`
>     when the slot holds nothing, and marks the box taken until `tick + box_respawn_ticks`; `box_taken` (a client: the
>     host's grant) marks the box; `item_use` from another PC spawns the item and steps it `clamp(tick - use_tick, 0,
>     max_catchup_ticks)` times; `item_hit` from another PC ends that `seq` and drops the victim's shield when `blocked`.
>   - **Stage 3** (`step_drive`), per owned slot (local; bot when the bot stage fills the column), in slot order: a rising
>     edge on the driver row's item column with `held >= 0` uses it. Boost: `DriveState` boost max-merged to `duration`.
>     Shield: `shield_until`. Shot, hazard and homing: a pool entry at `spawn_offset` ahead of (behind, for the hazard) the
>     kart along its ground-projected forward; homing targets the slot one place ahead in last tick's ranking. Emits
>     `item_use` into the event pair. A full pool refuses the use, keeps the item and counts it.
>   - **Stage 7** (`step_progress_items_hazards`), after respawn: (a) items in flight step in pool order: lifetime; the shot
>     follows the ground with `CollisionQuery.cast_ground` and reflects off `sweep_walls` normals, ending after
>     `max_bounces`; the homing item follows its item route (the first `item` route holding it at spawn, else `main`) by
>     along and lateral, the target's along from `along_for_s`. (b) Hit tests, owned victims only (the victim's PC decides,
>     ADR-0006 §4), in pool then slot order: reach `radius + kart_hit_radius`, separation along the item's up within
>     `hit_height_tolerance`, the frozen exclusions (owner until the hazard is armed, homing hits only its target, a
>     spinning, immune or sinking kart). A shield blocks and drops; otherwise `DriveState.hit()`, the hit slowdown profile
>     and hit immunity apply **the same tick**. Emits `item_hit`. (c) Box touch, owned slots not finished or sinking, free
>     boxes in box order: in the box's ground plane within `box_pickup_radius`, along its Y within `box_height_tolerance`.
>     Emits `box_touch` (slot, box, wants = holds nothing and nothing granted). On the host the first touch in slot order
>     marks the box taken at once; on a client the box stays up until BOX_TAKEN.
>   - **After `end_tick` (GDScript):** host: each `box_touch` -> `ItemPickupRoll.roll` when `wants`, BOX_TAKEN to all, and a
>     `pickup` into the next tick's `apply_events` (the §1 one-tick pickup latency); client: BOX_TAKE to the host, resent
>     after `box_ask_retry`. `item_use` -> ITEM_USE, `item_hit` -> ITEM_HIT.
>   - **Randomness (§4):** the item stage draws nothing; homing targets come from ranking. Any later native item draw (bot
>     item decisions) uses only its slot's `items` stream (`KartRegistry.SYSTEMS[1]`, consumer slot x SYSTEM_COUNT + 1), so
>     the `bot` stream's fixed draw order in the bots proposal is untouched. The odds roll stays GDScript (`hash([race_seed,
>     box, take])`, host only; the result travels on the wire).
>   - **Allocation:** none per tick; pool, box arrays and event rows are sized at configure and course wire.
>   - **Budget:** items <= 0.15 ms p95 per tick, 12 karts (`architecture.md`). `stage_usec()` keeps one element per stage,
>     so the bench measures the items-on minus items-off delta of stages 3 + 7 on Castle with a full pool.
>   - Rejected: keys in the `create()` setup dictionary (a `SETUP_SCHEMA_VERSION` bump); a GDScript `ItemManager` stepping per
>     tick (contradicts §1; the story's planned `src/gameplay/items/item_manager.gd` is withdrawn); hits applied the next tick
>     through `apply_events` (one tick later than the frozen game's `_victim_hit`, and §3 stage 7 already names same-tick
>     local effects).

### C. Protocol VERSION 10 -> 11 (ADR-0006 §1/§4)

Kinds 5-7 already exist in `NetEventCodec`, so ADR-0006 §4 already requires the bump. A VERSION 10 peer would drop them as
unknown kinds and play a different item game, which is exactly what the handshake refusal exists to stop. **Recommended:
bump `SnapshotCodec.VERSION` to 11 in story 053 now**, in its own small commit, not with the first sender. ADR-0006 then
needs a text update (to paste when the owner next amends it): §1 "VERSION 11 (story 053: kinds 5-7)", and three §4 rows:

| Kind | Payload | Size | Route | Ownership field | Receiver rule |
|---|---|---|---|---|---|
| 5 ITEM_USE | seq u32, owner u8, item_kind u8, tick u32, target u8 (255 none), position 3 x f32, direction 3 x f16 | 30 B | firer's PC -> host -> all | **`owner`** | spawned and caught up from `tick` (max `max_catchup`); dropped on tick skew |
| 6 BOX_TAKE | slot u8, box u16, wants_item u8, tick u32 | 9 B | client -> **host only** | **`slot`** | the host grants the first request for a free box; dropped on tick skew |
| 7 BOX_TAKEN | box u16, slot u8, item_kind u8 (255 none), tick u32 | 9 B | host -> all | host only (`OWNER_HOST`, a client-sent one is dropped) | box taken until `tick + box_respawn`; the taker's PC sends `pickup` to its sim |

### D. `HostAggregator` routing (GDScript)

`route_event` gains: BOX_TAKE -> tick-skew drop, then `ROUTE_HOST` (consumed by the host, never forwarded); ITEM_USE ->
tick-skew drop, then `ROUTE_ALL`; BOX_TAKEN stays dropped by the ownership check. **Recommended in story 053**: 053 defines
the kinds and is their first sender, and the current default branch forwards BOX_TAKE to every client. Story 056 (network
switch) then only wires `NetLink` to an already-correct router.

## Consequences

- **Schema pins.** Course pack 2 -> 3 (shared with 054): `tests/unit/course/course_progress_test.gd`,
  `tests/unit/course/course_laps_respawn_test.gd` and any test building a `CourseRuntime` from a hand-made dictionary.
  New `tests/unit/items/item_set_pack_test.gd` pins `ItemSet.pack_native()`. `tests/unit/race/race_sim_factory_test.gd`
  `SIGNATURES` gains `configure_items`. VERSION 11 moves every test pinning VERSION 10 (snapshot and handshake codecs,
  golden packet bytes). `tests/unit/course/course_data_schema_test.gd` is unchanged (the box fields exist).
- **Builder.** New builder tests for box copy and `box_route`/`box_along`; `BUILDER_VERSION` up; Castle and Dungeon `.res`
  re-bake; `tools/regression.sh` track checks re-run.
- **Golden and pinned traces.** Expected unchanged: no trace harness calls `configure_items`, and the version-3 pack changes
  no gate, respawn or grid value. This must be shown by a `tools/regression.sh` trace compare against golden
  `49451054b9eb8ce1e683984bdd8916f4ef2b5f54fb8022c187bc5cf16ee39226`; a moved hash stops the story, it is not re-captured.
- **Stays GDScript:** `ItemSet`/`ItemDef` data and `pack_native()`; the odds roll at pickup on the host (`ItemPickupRoll`);
  BOX_TAKE resend; the network hit confirmation and routing (`NetEventCodec`, `HostAggregator`); roulette HUD
  (`roulette_tick`), item visuals and sounds (story 057 HUD).
- **Story 053 files then:** `native/src/items/` (item stage), `native/src/race/race_sim.*` (configure call, stage hooks),
  `src/data/item_set.gd` (`pack_native`, two new fields), `src/core/course/course_data.gd` and `course_builder.gd`,
  `src/networking/snapshot_codec.gd` and `host_aggregator.gd`, `tests/integration/items/castle_items_test.gd`.

## Open decisions for the owner

1. **Approve the native item stage and `configure_items(ItemSet.pack_native())` as written in B?** Recommended: yes; it is
   the §1 split with the `configure_respawn` pattern.
2. **One course schema bump 2 -> 3 for stories 053 and 054 together, landed whole by whichever goes first?** Recommended:
   yes, so there is one bump and one set of pin changes.
3. **May story 053 change `CourseBuilder` to copy `box_pose` (missing today) and bake `box_route`/`box_along` with the "main
   first, then route order, first holding route" rule, re-baking Castle and Dungeon?** Recommended: yes; without it the
   course has no boxes.
4. **Item hit on the victim's PC: the same tick in stage 7 (frozen behaviour), or the next tick through `apply_events`?**
   Recommended: the same tick; ITEM_HIT in `apply_events` then only ends the item and drops shields on the other PCs.
5. **Bump `SnapshotCodec.VERSION` 10 -> 11 now (story 053), or with the first sender?** Recommended: now; ADR-0006 §4 already
   asks for it since kinds 5-7 exist.
6. **`HostAggregator` routing of BOX_TAKE (host only) and the tick-skew drop for ITEM_USE and BOX_TAKE: story 053 or story
   056?** Recommended: story 053.
7. **Two new `ItemSet` fields: `max_active_items` (pool size, recommended 64) and `max_catchup` (s, the frozen literal
   `MAX_CATCHUP` 3.0)?** Recommended: yes; both are limits the tuning rule puts in data.
8. **Bot item decisions (§1 native): in story 054 or 055, drawing from the slot's `items` stream?** Recommended: story 055;
   in 053 bots take boxes and hold the item (box touch covers every owned slot) but do not fire.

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
- Item HUD (story 057). Bot item decisions (open decision 8). The networked race wiring (story 056).
