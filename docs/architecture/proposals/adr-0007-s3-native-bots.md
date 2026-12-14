# Proposal: ADR-0007 §1/§3 — native CPU racers: Part A, route tables on `CourseRuntime`; Part B, `RaceSim.configure_bots`

Status: ACCEPTED by the owner 2026-12-14 (all open decisions answered as recommended; branch_factor: copy the frozen map). Was: proposed (story 054; coordinator decision 2026-12-14 "Option A, follow the ADR"; TD-ADR review 2026-12-14 CONCERNS,
findings 1-8 applied, see Review), for owner review. Two parts, two commits:

- **Part A** carries out ADR-0007 §1 ("Course runtime" row): the route tables join the packed course (`CourseData.pack_native()`,
  `NATIVE_SCHEMA_VERSION` 2 -> 3, the single bump shared with story 053). **No ADR text change.** Its own commit, with its
  schema tests, before Part B.
- **Part B** amends ADR-0007 §3 (race flow calls): `RaceSim.configure_bots` and the native bot in stage 3.

Nothing here is implemented yet.

## Why

ADR-0007 §1 puts CPU-racer route following and decisions in native code, and §3 says a bot slot is "a body stepped from native
bot decisions". As built, two inputs that decision code needs do not reach native code:

1. **Route tables.** `CourseRuntime` holds the gate, respawn and grid tables only. `CourseData.pack_native()` says "Routes join
   this dictionary, with a schema version bump, in the stories that move them to CourseRuntime", and ADR-0007 §1 lists
   `route_sample`, `spans_ahead` and `RouteCursor` as native. No story has moved them yet. Bots read only part of a route, but
   camera, HUD, items and tools read the rest through the same `CourseRuntime` (ADR-0004 Key Interfaces: "route sampling has a
   single implementation, in native code"), so the whole route goes over in one bump (TD finding 1).
2. **Bot tuning and personality.** §3 lists the race-flow calls; `configure_respawn` and `configure_laps` were each added by
   amendment. Bot tuning (`BotTuning`, `assets/data/core/bot_tuning.tres`) and the per-bot `BotPersonality` values have no
   call. §2 allows Resources "only to setup and configure calls, and only as their packed form".

## Part A — routes on `CourseRuntime` (carries out ADR-0007 §1; no ADR text change; course schema 2 -> 3)

`CourseData.pack_native()` gains **every per-route field of the ADR-0004 §2 `CourseRoute` table except `id`, `kind` and
`branch_type`**, and `NATIVE_SCHEMA_VERSION` (native `COURSE_SCHEMA_VERSION`) goes from 2 to 3. Rules:

- Routes in `CourseData.routes` order; the pack reads the mirrored course when the race is mirrored, as for gates.
- Every float (`float`, `PackedFloat32Array`) is widened to double: `PackedFloat64Array`. Vectors are `PackedVector3Array` as
  stored. Ints and bools are `PackedInt32Array` (bool as 0/1).
- Variable-length tables are in CSR form over routes: a `*_start` array of size routes + 1, `start[0] == 0`, non-decreasing,
  last entry == the data array's size; route `r` owns `data[start[r] .. start[r + 1])`.
- Index values are kept as stored: `route_fork`, `route_merge` and a `JUNCTION` span's `span_ref` are route indices (-1 none);
  `route_span_next` is a span index local to its route (0 .. that route's span count).

| Key | `CourseRoute` field | Type | Size |
|---|---|---|---|
| `route_closed` | `closed` | PackedInt32Array (0/1) | routes |
| `route_length`, `route_spacing` | `length`, `spacing` | PackedFloat64Array | routes |
| `route_fork`, `route_merge` | `fork_route`, `merge_route` | PackedInt32Array (-1 none) | routes |
| `route_fork_along`, `route_merge_along` | `fork_along`, `merge_along` | PackedFloat64Array (-1.0 none) | routes |
| `route_min_speed`, `route_min_boost` | `min_speed`, `min_boost` | PackedFloat64Array | routes |
| `route_lane_count` | `lane_count` | PackedInt32Array | routes |
| `route_sample_start` | (CSR over samples) | PackedInt32Array | routes + 1 |
| `route_pos`, `route_tangent`, `route_up` | `pos`, `tangent`, `up` | PackedVector3Array | samples (all routes) |
| `route_half_left`, `route_half_right` | `half_left`, `half_right` | PackedFloat64Array | samples |
| `route_clear_left`, `route_clear_right` | `clear_left`, `clear_right` | PackedFloat64Array | samples |
| `route_edge_flags` | `edge_flags` | PackedInt32Array | samples |
| `route_s_main` | `s_main` | PackedFloat64Array | samples |
| `route_span_next` | `span_next` | PackedInt32Array | samples |
| `route_lane_start`, `route_lane_offset` | `lane_offset` (sample-major, left to right) | PackedInt32Array, PackedFloat64Array | routes + 1; sum of `lane_count x samples` |
| `route_hint_start`, `route_hint_flags` | `hint_flags` (empty or one per sample) | PackedInt32Array ×2 | routes + 1; hint entries |
| `route_cap_start`, `route_speed_cap` | `speed_cap` (empty or one per sample) | PackedInt32Array, PackedFloat64Array | routes + 1; cap entries |
| `route_span_start` | (CSR over spans) | PackedInt32Array | routes + 1 |
| `span_from`, `span_to`, `span_lat_lo`, `span_lat_hi`, `span_value` | same names | PackedFloat64Array | spans (all routes) |
| `span_kind`, `span_ref`, `span_side` | same names | PackedInt32Array | spans |

- **Not packed here.** `id` stays in GDScript (logs, tools). `branch_type` is resolved into a factor in Part B
  (`route_factor`), so no `StringName` reaches native code. `kind` is packed **once**, as story 053's `route_kind`
  (`adr-0007-s3-native-items.md` §A; codes 0 main, 1 branch, 2 cpu, 3 item, 4 cut): one owner, no overlap with this table.
  The earlier `main_route` key is **dropped** as redundant with `route_kind`: `CourseRuntime.create` finds the main index as the
  one route with `route_kind == 0` (ADR-0004 §2: exactly one) and refuses the pack otherwise.
- **Not the progress fork lanes.** ADR-0004 v3.5 progress fork lanes (`CourseTables.fork_*`, `lane_*`, story 034) are a
  separate, gate-derived table. Route lanes are `lane_count`/`lane_offset` of a route, packed under the `route_lane_*` keys so
  the names cannot be confused. Bot route choice does not touch the fork lanes.
- **Checks.** `CourseRuntime.create` copies the keys into `CourseTables` (plain structs, sized at load) and checks every key,
  type and length, as it does for the gate keys; a refusal names the key. Per route: the CSR rules above;
  `route_lane_start[r + 1] - route_lane_start[r] == route_lane_count[r] x samples(r)`; hint and cap entries 0 or `samples(r)`;
  `route_fork`/`route_merge` -1 or a route index, with the along -1.0 or in `[0, length]` of that route; `route_span_next`
  in `0 .. spans(r)`; a `JUNCTION` `span_ref` a route index.
- **Route queries take a route index**, never a `CourseRoute` (ADR-0007 §2: no Resource crosses a per-tick call). The ADR-0004
  Key Interfaces "Superseded 2026-11-22" block already lists `CourseRuntime.route_sample`, `lane_offset`, `spans_ahead` and
  `along_for_s` with `r: int`; its `RouteCursor.locate(r, position, out)` line still reads as a `CourseRoute`. That one line is
  an **ADR-0004 Key Interfaces change** (route index), for the owner's next ADR-0004 amendment; Part A does not edit the ADR.
- **Tests (Part A commit).** The schema pin 2 -> 3; the corrupt-key refusal case lists
  (`tests/unit/course/course_progress_test.gd:371`, `tests/unit/course/course_laps_respawn_test.gd:216`) gain a case per new
  key; a pack round trip (every route field read back through `CourseRuntime` equals the stored value, widened); a mirrored
  pack. Goldens: the pack changes no gate, respawn or grid value, so `tools/regression.sh` must match golden
  `49451054b9eb8ce1e683984bdd8916f4ef2b5f54fb8022c187bc5cf16ee39226`; a moved hash stops the story.
- **Rejected:** a private route copy inside `configure_bots` (a second native route representation next to the
  `CourseRuntime.route_sample` §1 names: "one route-sampling implementation"); a partial pack of the fields bots read today
  (camera, HUD, items and tools would each force another bump for `up`, the widths, `edge_flags`, `s_main` and the lanes).

## Part B — `configure_bots` (ADR-0007 §3, after the `configure_laps` bullet)

> - **`configure_bots(packed: Dictionary) -> String`** (amended, story 054). Bot tuning and the per-bot personality values
>   reach `RaceSim` through this bound call.
>   - **When.** Callable **once**, after `create()` and after the course is wired, before the first `begin_tick`. A second
>     call is refused and changes nothing.
>   - **Refusals** (the message names the key or the reason): `!has_course()`; any key missing or of the wrong type;
>     `route_factor.size()` != the course's route count; any per-slot array size != `slot_count`.
>   - **Packed form.** From `BotTuning.pack_native(routes, personalities_per_slot)` (`src/ai/bot_tuning.gd`,
>     `assets/data/core/bot_tuning.tres`): a fixed-key Dictionary with its own `schema_version`. Keys: the gains
>     (`look_ahead_m`, `steer_gain`, `slow_angle`, `slow_speed`, `brake_look_m`, `turn_angle`, `locate_window_m`, float);
>     `route_factor` (PackedFloat64Array, one per route: `branch_factor[branch_type]`, 1.0 when absent, resolved here so no
>     string reaches native code); per slot (`slot_count` entries, 0 for non-bot slots) `shortcut_chance`,
>     `start_press_before_go`, `start_press_spread` (PackedFloat64Array). No `go_tick`.
>   - The setup schema is unchanged: `SETUP_SCHEMA_VERSION` stays 1.
>   - **Parked by default.** A race with bot slots and no `configure_bots` keeps today's behaviour: a bot slot's row is all
>     zeros. Unit tests rely on it, and every existing scripted run, determinism trace and golden is unchanged until a caller
>     configures bots. The composition root calls `configure_bots` for every race with a bot slot; a test pins that check.
>   - **What a bot reads.** The previous tick's published snapshot (positions, speeds, progress) and the course tables;
>     never state stepped earlier in the same tick, so slot order does not change what a bot sees.
>   - **Stage 3** per bot slot, in slot order: the bot fills its own driver row from its route cursor (same `DriverRow`
>     layout as a local row), then the row takes the local path unchanged: held -> start logic (`hook_start_logic`); first
>     unheld tick -> `track_start_input` + `decide_start`; `finish_tick >= 0` -> the all-zero row; else `hook_drive`.
>   - **Start press.** At GO (the first unheld tick) the bot computes
>     `press_tick = GO - round(press_s x SIM_HZ)` from its drawn `press_s` (rounding half away from zero, pinned by a test)
>     and feeds it to `track_start_input` / `decide_start` as a local slot's press. A drawn `press_s <= 0` (a press at or
>     after GO) gives start level 0; it is never clamped to GO. A level-3 start at GO follows the same rule as a local slot.
>   - **Randomness (§4).** The bot draws only from its slot's `bot` stream: `KartRegistry.rng(slot, KartRegistry.SYSTEMS.find(&"bot"))`
>     (system 0, consumer slot x SYSTEM_COUNT + 0). Fixed draw order:
>     1. At `configure_bots`, one draw: `press_s = start_press_before_go + rng.randf_range(-start_press_spread, start_press_spread)`.
>     2. The plan: a **branch route** is a route with `fork_route >= 0` and `merge_route >= 0` (cut routes included; open
>        cpu and item routes are not). At GO, and each time the slot's native `max_lap` increments (not when the cursor
>        wraps), one `rng.randf()` per branch route in route index order; the bot takes branch `b` on that lap when
>        `draw < shortcut_chance x route_factor[b]`.
>   - **Respawn.** After a stage-7 respawn or a `place()`, the bot's cursor is invalidated; its next stage 3 runs a full
>     locate over every route (not the `locate_window_m` window), then the windowed locate resumes.
>   - **MOVER.** A `MOVER` span refuses entry until Track Hazards gives native mover timing (no timing function exists yet).
>     Until then bots never take Castle's mover branches.
>   - **Allocation.** Cursors, plan bits (slot x route) and the branch-route list are sized in `configure_bots`; stage 3
>     allocates nothing.
>   - **Budget.** 11 bots <= 0.8 ms per tick (`architecture.md` Performance Budgets), measured in story 055.
>   - Rationale: bot tuning is race configuration read in stage 3. A separate configure call keeps it out of the setup schema.
>   - Rejected: new keys in the `create()` setup dictionary (a `SETUP_SCHEMA_VERSION` bump); a GDScript row seam
>     `set_bot_rows(rows)` (contradicts §1: CPU-racer per-tick code is native); a `go_tick` key (a second source for GO,
>     which the sim already knows as the first unheld tick).

**Start level and data (TD finding 3).** Level 3 at GO is consistent with local slots. That most bots get level 3 nearly every
race comes from `assets/data/ai/bot_set.tres`, not from this rule: for example `start_press_before_go` 0.10 ± 0.03 and
0.07 ± 0.03 against a 0.15 s window. That is balance; Part B keeps the legacy data and story 055 tunes it.

**The GDScript bot becomes the oracle (ADR-0007 §5).** `src/ai/bot_driver.gd` (story 054 unit layer, commit add16c1c) moves to
`tests/oracle/ai/bot_driver.gd` **in the same change as Part B**, frozen at port time, so the native bot is the only
implementation under `src/`. In the move it switches from `hash([slot, seed, lap, branch, salt])` to
`KartRegistry.rng(slot, KartRegistry.SYSTEMS.find(&"bot"))` with the native draw order above, so parity tests can compare
plans and rows. `src/ai/bot_tuning.gd` stays (it owns `pack_native`).

## Effects

- **Part A:** course packed-schema pins 2 -> 3 (`tests/unit/course/course_progress_test.gd`,
  `tests/unit/course/course_laps_respawn_test.gd`, any test building a `CourseRuntime` from a hand-made dictionary); a
  corrupt-key refusal case per new key in the lists at `course_progress_test.gd:371` and `course_laps_respawn_test.gd:216`;
  goldens unchanged (shown by `tools/regression.sh`). Shared with story 053: whichever story lands first lands the whole
  version-3 pack (this table plus 053's `route_kind` and box keys).
- **Part B:** `tests/unit/race/race_sim_factory_test.gd` `SIGNATURES` gains `configure_bots`; parked default leaves goldens
  unchanged; once a trace harness configures bots, pin `RACE050_TRACE_SHA256` (printed by
  `tests/integration/race/race_tick_order_test.gd`); a composition-root test that a race with bot slots calls
  `configure_bots`; `src/ai/bot_driver.gd` -> `tests/oracle/ai/` and its tests re-pointed.
- **ADR-0004:** the `RouteCursor.locate` Key Interfaces line takes a route index (Part A above). **ADR-0007:** Part B text only.

## Review

- **TD-ADR 2026-12-14: CONCERNS, findings 1-8 applied.**
  1. HIGH, partial route pack: Part A now packs every per-route `CourseRoute` field except `id`, `kind`, `branch_type`, CSR
     over routes, doubles; fork lanes kept separate.
  2. HIGH, oracle in `src/` breaks §5: `bot_driver.gd` -> `tests/oracle/ai/` in the Part B change, frozen, on `KartRegistry.rng`.
  3. HIGH, `go_tick`: dropped; `press_tick` computed at GO, rounding pinned, `press_s <= 0` -> level 0, never clamped.
  4. MED, RNG: press draw pinned; branch route defined; plan keyed to `max_lap`; `configure_bots` once, second call refused.
  5. MED, respawn: cursor invalidated after respawn or `place()`, full locate next stage 3.
  6. MED, refusals and inputs: three refusals listed; previous tick's snapshot; parked default plus composition-root test.
  7. LOW: sizing, stage-3 allocation-free, 0.8 ms budget, goldens, `RACE050_TRACE_SHA256`, refusal cases, route index
     (ADR-0004 Key Interfaces), MOVER consequence.
  8. Split into Part A and Part B.

## Open decisions for the owner

1. **Full route pack now, in the one 2 -> 3 bump shared with story 053?** Recommended: yes.
2. **Start press computed at GO from the drawn offset, `go_tick` dropped, a press at or after GO gives level 0?** Recommended:
   yes; keep the legacy `bot_set.tres` press data, story 055 tunes it.
3. **`src/ai/bot_driver.gd` -> `tests/oracle/ai/` as a frozen oracle using `KartRegistry.rng`?** Recommended: yes.
4. **Part A (routes on `CourseRuntime`, own commit with schema tests) separate from Part B (`configure_bots`)?** Recommended:
   yes.
5. **Bots parked without `configure_bots`, plus a composition-root check pinned by a test?** Recommended: yes.
6. **`BotTuning.branch_factor`: keep `{}` (every branch weighted 1.0) in `assets/data/core/bot_tuning.tres`, or copy the
   frozen map from `assets/data/ai/bot_set.tres` (`lane_split` 1.0, `drawbridge` 0.8, `secret_passage` 1.0, `mine_rail` 1.0,
   `lava_gap` 0.7)?** Recommended: copy the frozen map, in line with question 2 (keep legacy data, story 055 tunes). A key no
   course's `branch_type` uses is inert; and `drawbridge` has no effect until MOVER timing exists, since bots refuse mover
   branches until then.
