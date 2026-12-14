# Proposal: ADR-0007 §1/§3 — native CPU racers: route tables on `CourseRuntime`, and `RaceSim.configure_bots`

Status: proposed (story 054; coordinator decision 2026-12-14 "Option A, follow the ADR", for owner review). Amends ADR-0007 §3
(race flow calls) and, through ADR-0007 §1, the packed course schema (`CourseData.pack_native()`, `NATIVE_SCHEMA_VERSION`).
Nothing here is implemented yet.

## Why

ADR-0007 §1 puts CPU-racer route following and decisions in native code, and §3 says a bot slot is "a body stepped from native
bot decisions". As built, two inputs that decision code needs do not reach native code:

1. **Route tables.** `CourseRuntime` holds the gate tables only. `CourseData.pack_native()` says "Routes join this dictionary,
   with a schema version bump, in the stories that move them to CourseRuntime", and ADR-0007 §1 lists `route_sample`,
   `spans_ahead` and `RouteCursor` as native. No story has moved them yet. A bot needs, per route: `pos`, `tangent`,
   `spacing`, `length`, `closed`, `fork_route`, `fork_along`, `merge_route`, `merge_along`, `min_speed`, `min_boost`, and the
   span rows `span_kind`, `span_from`, `span_to`, `span_value`, `span_ref`.
2. **Bot tuning and personality.** §3 lists the race-flow calls; `configure_respawn` and `configure_laps` were each added by
   amendment. Bot tuning (`BotTuning`, `assets/data/core/bot_tuning.tres`) and the per-bot `BotPersonality` values have no
   call. §2 allows Resources "only to setup and configure calls, and only as their packed form".

## Proposed text

### A. Routes join the packed course (ADR-0007 §1 "Course runtime" row, no text change; `CourseData` schema 2 -> 3)

`CourseData.pack_native()` gains the route keys below and `NATIVE_SCHEMA_VERSION` (native `COURSE_SCHEMA_VERSION`) goes from 2
to 3. `CourseRuntime.create` copies them into `CourseTables` (plain structs, sized at load) and checks every key and type, as
it does for the gate keys. Per route `r` in `CourseData.routes` order (mirrored when the race is):
`route_closed` (PackedInt32Array, 0/1), `route_length`, `route_spacing`, `route_fork_along`, `route_merge_along`,
`route_min_speed`, `route_min_boost` (PackedFloat64Array), `route_fork`, `route_merge` (PackedInt32Array, -1 = none),
`route_sample_start` (PackedInt32Array, size routes + 1) with `route_pos`, `route_tangent` (PackedVector3Array, all routes
concatenated), and `route_span_start` (size routes + 1) with `span_kind`, `span_ref` (PackedInt32Array), `span_from`,
`span_to`, `span_value` (PackedFloat64Array). `main_route` (int). `branch_type` stays in GDScript (it is resolved into a
factor at pack time, below).

Rejected: a private route copy inside `configure_bots` (no course schema change, but a second native route representation
next to the `CourseRuntime.route_sample` that §1 already names: §1 "one route-sampling implementation").

### B. New race-flow call (ADR-0007 §3, after the `configure_laps` bullet)

> - **`configure_bots(packed: Dictionary) -> String`** (amended, story 054). Bot tuning and the per-bot personality values
>   reach `RaceSim` through this bound call, made after `create()` and before the first tick, like `configure_respawn`.
>   - The packed form comes from `BotTuning.pack_native(routes, personalities_per_slot)` (`src/ai/bot_tuning.gd`,
>     `assets/data/core/bot_tuning.tres`): a fixed-key Dictionary with its own `schema_version`; every key and type checked,
>     a refusal names the key. Keys: the gains (`look_ahead_m`, `steer_gain`, `slow_angle`, `slow_speed`, `brake_look_m`,
>     `turn_angle`, `locate_window_m`, float); `route_factor` (PackedFloat64Array, one per route: `branch_factor[branch_type]`,
>     1.0 when absent, resolved here so no string reaches native code); per slot (`slot_count` entries, 0 for non-bot slots)
>     `shortcut_chance`, `start_press_before_go`, `start_press_spread` (PackedFloat64Array); `go_tick` (int, the tick the
>     composition root releases the countdown hold).
>   - The setup schema is unchanged: `SETUP_SCHEMA_VERSION` stays 1.
>   - A race with bot slots and no `configure_bots` keeps today's behaviour: a bot slot's row is all zeros (parked). So every
>     existing scripted run, determinism trace and golden is unchanged until a caller configures bots.
>   - Stage 3 per bot slot, in slot order: the bot fills its own driver row from its route cursor (same `DriverRow` layout as a
>     local row), then the row takes the local path unchanged: held -> start logic (`hook_start_logic`); first unheld tick
>     -> `track_start_input` + `decide_start`; `finish_tick >= 0` -> the all-zero row; else `hook_drive`.
>   - Randomness (§4): the bot draws only from its slot's `bot` consumer stream (`KartRegistry.SYSTEMS[0]`, consumer index
>     slot x SYSTEM_COUNT + 0). At `configure_bots`: one draw for the start press (legacy `start_press_before_go` +/-
>     `start_press_spread`). At GO and at each new lap of its cursor: one draw per branch route in route order (the plan,
>     `draw < shortcut_chance x route_factor`). Fixed draw counts, slot order, no per-tick allocation.
>   - A MOVER span refuses entry until Track Hazards gives native mover timing (no timing function exists yet).
>   - Rationale: bot tuning is race configuration read in stage 3. A separate configure call keeps it out of the setup schema.
>   - Rejected: new keys in the `create()` setup dictionary (a `SETUP_SCHEMA_VERSION` bump); a GDScript row seam
>     `set_bot_rows(rows)` (contradicts §1: CPU-racer per-tick code is native).

## Effects

- Course packed-schema pins move from 2 to 3: `tests/unit/course/course_progress_test.gd`, `tests/unit/course/course_laps_respawn_test.gd`
  (and any test that builds a `CourseRuntime` from a hand-made dictionary).
- `tests/unit/race/race_sim_factory_test.gd` `SIGNATURES` gains `configure_bots`.
- The GDScript `src/ai/bot_driver.gd` (story 054 unit layer) rolls its plan with `hash([slot, seed, lap, branch, salt])`; to stay
  an oracle of the native bot it would switch to `KartRegistry.rng(slot, bot)` with the draw order above.
