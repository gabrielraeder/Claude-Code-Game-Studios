# Lap & Position — Design Document

---
**Status**: Draft (systems-designer, orchestrated run; pending owner review)
**Source**: `src/legacy/test_track/lap_counter.gd` (`update`, `_reached_new_lap` lines 143-152, `lap_times`, `best_lap`, `finish_race_time`); `src/legacy/race/race_ranking.gd` (shown order with debounce); `src/legacy/race/racer.gd` (`is_finished`, `finish_time`, lines 27-37); `src/legacy/main.gd` (`_tick_owned` lines 406-426, `_net_tick` dropped-racer rule lines 434-439, `_rank_key` lines 613-619, `_finish_check` lines 622-644, lap count lines 837, 886, 1313); `src/legacy/ai/bot_driver.gd` (finish lines 440-446, stop line 882); `src/legacy/vehicle/kart_sim.gd:632` (coast drag); `src/legacy/ui/race_hud.gd:249-254`; `assets/data/core/net_config.tres` lines 27-28; `assets/data/ui/ui_theme.tres:47`
**Rebuild contract**: `docs/architecture/adr-0004-course-data-format.md` §4 (per-tick outputs) and §5 (lap rule, `max_lap` ownership, ranking), as amended by `docs/architecture/proposals/adr-0004-s5-lap-key.md` (lap then distance; being accepted 2026-12-10); `native/src/race/race_layout.h` (progress rows); ADR-0007 (per-tick rule native)
**Date**: 2026-12-10
**Verified By**: pending owner review
**Implementation Status**: Partly built on the new core (story 051, test track): `PROG_LAP` (ranking lap) and `PROG_RANK` from `KartRanking` every tick in `RaceSim` stage 7, remote slots ranked on their drawn-pose `CourseProgress`. Not built: lap count, lap times, finish, race end, the new `PROG_FLAG_*` bits, `max_lap` field
**Systems index**: row 11 (Lap & Position Tracking, Gameplay, MVP)
---

> **Provenance.**
> - **Owner decisions 2026-12-10** (settled): 4 laps by default from race setup with the default in a
>   data Resource; finish clears input and the kart coasts; bots stop at finish; race end after
>   `finish_linger` / `finish_timeout`; offline with bots waits for every kart up to the timeout; place
>   fixed by finish tick; a player who leaves after finishing keeps the place.
> - **Coordinator decisions 2026-12-10 (under owner delegation)**: lap and respawn events as new
>   `PROG_FLAG_*` bits (stride and wire unchanged); ranking by finish tick, then lap, then distance
>   (proposal s5); `PROG_LAP` is the ranking lap and `max_lap` gets its own field; remote karts rank on
>   drawn-pose progress. Marked **[coordinator 2026-12-10]** where used.
> - **Rules this document chose** are marked **[own call]** and listed at the end.
> - The lap rule itself (keys, refusals, the wiggle, `max_lap`) is Course Data's and is not restated:
>   ADR-0004 §5 and `course-data.md` §3.3.2 are the source of truth.

---

## 1. Overview

Lap & Position turns each kart's `CourseProgress` into the race: which lap it is on, when it
completed each lap, when it finished, and where it stands against the other karts. It sets the lap
count for the race (4 by default, chosen in the solo menu or lobby), raises per-tick events for the
HUD and audio (a new lap, a refused line crossing, a respawn), detects the finish, takes driving
control away from a kart that has finished so it coasts to a stop, ranks all karts every tick, and
tells Race Flow when the race is over. The per-tick rules (events, finish, ranking) run natively in
`RaceSim` stage 7 after Fall & Respawn; lap times and the race-end decision are read from those
outputs by GDScript.

---

## 3. Detailed Rules

### 3.1 Lap count (owner decision 2026-12-10)

- A race has `lap_count` laps. Race setup chooses it: the solo menu offline, the lobby host online;
  every PC in a race uses the host's value, carried with the race setup.
- The default is **4**, held in a data Resource, never in code: `RaceRules.default_lap_count` in
  `assets/data/core/race_rules.tres` **[own call: file and class name]**. The frozen game's 3 laps
  (`TrackData.lap_count`, `main.gd:1313`) is not used.
- `RaceSim` receives it before the race through a bound call `configure_laps(lap_count)`
  **[own call]**, because the finish rule runs in stage 7 and needs it. No setup-schema change.
- *Rationale:* the frozen game let `--laps` override the track value (`main.gd:837`); the owner moved
  the choice to the race and the default to data. Lap count is not Course Data (course-data §3.3.2).

### 3.2 Laps and the ranking lap

- `CourseProgress` (Course Data) owns `lap`, `max_lap`, `new_lap` and `crossing_rejected`. On the grid
  `lap` = `max_lap` = 0; the first valid forward line crossing gives lap 1 (the race starts behind the
  line). Lap k of the race is being driven while `max_lap` = k.
- `PROG_LAP` in the progress row is the **ranking lap**, `get_lap()`: it drops on a backward line
  crossing. It is not laps completed **[coordinator 2026-12-10]** (`race_layout.h:86-90`).
- `max_lap` gets its own field (§3.8) for the finish and the HUD **[coordinator 2026-12-10]**.
- **HUD lap** = `clamp(max_lap, 1, lap_count)` (F5). *Rationale:* it never steps back when a driver
  reverses over the line. This differs from the frozen HUD, which showed `clamp(lap, 1, lap_target)`
  and so could drop (`race_hud.gd:249`).

### 3.3 Per-tick lap events **[coordinator 2026-12-10]**

Four new bits in `PROG_FLAGS` of the progress row (`race_layout.h`), set for one tick only (edges, not
levels). Stride (4) and wire are unchanged. Bit values are the next free bits **[own call]**:

| Bit | Name | Set when (this tick) |
|---|---|---|
| 8 | `PROG_FLAG_NEW_LAP` | `CourseProgress.was_new_lap()`: a valid forward line crossing raised `max_lap` |
| 16 | `PROG_FLAG_CROSSING_REFUSED` | `crossing_rejected`, and the slot's `wrapped_respawn_pending` is false |
| 32 | `PROG_FLAG_REFUSED_WRAP` | `crossing_rejected`, and `wrapped_respawn_pending` is true |
| 64 | `PROG_FLAG_RESPAWNED` | Fall & Respawn respawned the kart this tick (fall-and-respawn.md §3.6) |

- A refused crossing sets exactly one of bits 16 and 32. **[own call]** *Rationale:* after a respawn
  behind the line the next forward crossing is refused by design and must not look like a cheat
  (story 032 note, kept in story 051 Implementation Notes); the HUD needs to tell the two apart without
  reading Fall & Respawn state.
- Lap events come from these bits, **never by diffing `PROG_LAP`** (it can drop and rise again
  without a new lap).
- **Remote slots:** `PROG_FLAG_NEW_LAP` is set from their drawn-pose `CourseProgress`, the same source as
  their `PROG_LAP`; bits 16, 32 and 64 are never set for a remote slot, because its owner decides
  refusals and respawns. **[own call]**
- HUD use (story 057): `NEW_LAP` drives the lap counter and the final-lap cue; `CROSSING_REFUSED` may
  show a "missed checkpoint" cue; `REFUSED_WRAP` shows nothing. No penalty is applied by Lap & Position.

### 3.4 Finish (owner decision 2026-12-10)

- A kart **finishes** on the tick its `max_lap` reaches `lap_count + 1` (a `NEW_LAP` that completes the
  last lap). Its `finish_tick` is that tick. *Rationale:* the frozen rule, `lap > lap_target`
  (`lap_counter.gd:149`).
- From that tick on `PROG_FLAG_FINISHED` (bit 4, existing) is set every tick, and the finish never
  reverts: reversing over the line afterwards lowers `PROG_LAP` but not the finish.
- **Driving after the finish.** A finished local slot's driver row is treated as all zeros (steer,
  throttle, brake, drift, hop, item) by `step_drive`; a finished bot produces no driving. The kart keeps
  its physics and coasts to a stop under Driving's normal coast drag. *Rationale:* the frozen
  `if r.laps.is_finished: r.input.clear()` (`main.gd:413-414`), coast drag `kart_sim.gd:632`, bots stop
  at finish (`bot_driver.gd:445-446`, `:882`).
- A finished kart stays physical: it still collides, can fall and respawn (fall-and-respawn.md §3.7).
  Whether items target it is Items' rule (the frozen bots skipped finished karts, `bot_driver.gd:569`).
- **Remote karts.** Their owner's finish is authoritative. Until the wire carries a finish tick
  (ADR-0006), a remote slot's finish is detected from its drawn-pose `CourseProgress` like its lap, so
  two PCs can disagree on a close finish order by up to `view_delay`. **[own call]**; see Open
  questions Q1.
- **Ties.** Finish is resolved to the tick (16.7 ms). Two karts finishing on the same tick are ordered
  by slot (ADR-0004 §5). No sub-tick crossing time. **[own call]**

### 3.5 Lap times

Kept per slot in GDScript (not per-tick simulation), from the `NEW_LAP` edges and `lap_start_tick`
(§3.8):

- Lap k's time is the ticks between reaching `max_lap` = k and `max_lap` = k + 1 (F2). Lap 1 starts at
  the first line crossing, not at GO, as in the frozen counter (`lap_counter.gd:143-148`).
- **Race time** = `finish_tick − go_tick` (F2), from GO. *Rationale:* the frozen finish order and the
  results used `finish_race_time`, the race clock from GO (`racer.gd:34-36`, `main.gd:616`).
- **Best lap** = the smallest completed lap time (`lap_counter.gd:94-99`).
- The results and the HUD's final time both show the race time **[own call]**. The frozen HUD showed
  the sum of lap times at the finish (`race_hud.gd:252`), which leaves out the grid run-up and so did
  not match the results.

### 3.6 Ranking **[coordinator 2026-12-10]**

Every tick, in stage 7 after Fall & Respawn, `KartRanking` orders every non-empty slot
(`proposals/adr-0004-s5-lap-key.md`):

1. Finished karts first, by `finish_tick` ascending, then slot ascending.
2. Then the rest by `PROG_LAP` (the ranking lap) descending, then `distance` descending.
3. Ties by `RacerRegistry` slot ascending, the same on every PC.

- Remote karts rank on the lap and distance of their drawn-pose `CourseProgress` (story 051,
  `race_sim.cpp:1254`); an untracked or off-course remote keeps its last values.
- Karts off course (`progress_lost`) or FROZEN rank on their held distance.
- Wrong way plays no part.
- **Disconnected karts (STALE).** One that had finished keeps its finish tick and so its place (owner
  decision 2026-12-10; frozen `main.gd:436-438`). One that had not finished ranks after every connected
  unfinished kart, by slot. **[own call]** (the frozen game removed it from the order, `main.gd:435-439`).
- `PROG_RANK` is 0-based. The rank is exact every tick; any debounce of the *shown* place (the frozen
  `RaceRanking` held a swap for 0.5 s, `race_ranking.gd`) is HUD presentation (story 057), not this
  rule. **[own call]**

### 3.7 Race end (owner decision 2026-12-10)

Race Flow (GDScript) evaluates this every tick from the finish ticks; nothing in `RaceSim` ends the race.

- **Online** (any remote slot in the race): the race ends at
  `min(T_humans + N_linger, T_first + N_timeout)` (F4), where `T_first` is the first finish tick of any
  kart, and `T_humans` is the last finish tick of the connected human karts (local and remote, not
  bots, not STALE), defined once all of them have finished. Values: `finish_linger` 3.0 s,
  `finish_timeout` 30.0 s (`assets/data/core/net_config.tres:27-28`). *Rationale:* the frozen
  `_finish_check` (`main.gd:626-631`), except that the frozen timer started at this PC's own
  player's finish; the owner fixed it to the first finish.
- **Offline** (no remote slot): the race waits for every non-STALE kart, bots included, up to the
  timeout: `min(T_all + N_offline, T_first + N_timeout)`. `N_offline` is the frozen
  `solo_results_delay` 1.5 s (`ui_theme.tres:47`, `main.gd:638`), moved to
  `RaceRules.offline_finish_linger` **[own call]**; the owner's decision does not name this delay.
- A human who disconnects before finishing is not waited for (frozen `not r.dropped`,
  `main.gd:628`).
- At the end, karts that have not finished get no time and are placed after every finished kart in
  their live order on the end tick. Results publishing and the post-race flow belong to Race Flow &
  Lobby (row 17).

### 3.8 Outputs

| Output | Where | Per slot |
|---|---|---|
| `distance`, `PROG_LAP`, `PROG_RANK`, `PROG_FLAGS` | `RaceSim.progress()` (existing, stride 4) | as above |
| `max_lap`, `finish_tick` (−1 while racing), `lap_start_tick` (tick `max_lap` last rose; −1 on the grid) | new `RaceSim.lap_state()`, `PackedInt32Array`, 3 ints per slot, double-buffered like `progress()` **[own call]** | |

*Rationale for a separate buffer:* the coordinator fixed the progress stride, and `max_lap` needs a
field (§3.2). Ticks are ints, so an int buffer keeps them exact. ADR-0003's buffer table records the
layout when it is built.

---

## 4. Formulas

`SIM_DT = 1/60 s` (ADR-0001 §5).

### F1. Finish

```
finished(slot)   = max_lap ≥ lap_count + 1
finish_tick(slot) = the tick on which max_lap became lap_count + 1     (−1 before)
```

| Symbol | Type | Range | Description |
|---|---|---|---|
| `max_lap` | int | 0 – lap_count + 1 | Highest lap reached (Course Data) |
| `lap_count` | int | 1 – 9 (safe range) | Laps in this race; default 4 (owner, `race_rules.tres`) |
| `finish_tick` | int | −1 or ≥ go_tick | Tick of the finishing crossing |

**Output:** `max_lap` cannot exceed `lap_count + 1` in practice: after the finish the kart has no input.
A kart pushed on by another kart could cross again; `max_lap` may then rise further, and nothing
changes (`finish_tick` is set once). **Example:** `lap_count` 4: crossings raise `max_lap` 1, 2, 3, 4, 5;
the kart finishes on the tick it reaches 5.

### F2. Lap time and race time

```
lap_time(k)  = (t_new_lap(k+1) − t_new_lap(k)) × SIM_DT        k = 1 … lap_count
race_time    = (finish_tick − go_tick) × SIM_DT
best_lap     = min over completed k of lap_time(k)
```

| Symbol | Type | Range | Description |
|---|---|---|---|
| `t_new_lap(k)` | int | ≥ go_tick | Tick on which `max_lap` reached k |
| `go_tick` | int | ≥ 0 | Tick of GO (Race Session & Synced Clock) |
| `lap_time`, `race_time` | float | > 0 s | Seconds, exact multiples of 1/60 |

**Output:** positive; resolution 16.7 ms. **Example:** GO at tick 240; `NEW_LAP` at ticks 300, 3900,
7400, 10950, 14460. Lap times 60.00, 58.33, 59.17, 58.50 s; best 58.33 s; race time
(14460 − 240) / 60 = **237.00 s** (the 1.00 s run-up to the line is in the race time, not in any lap).

### F3. Ranking comparator (a ranks ahead of b)

```
if fin_a and fin_b:   a ahead ⇔ (finish_tick_a, slot_a) < (finish_tick_b, slot_b)
if fin_a ≠ fin_b:     a ahead ⇔ fin_a
else:                 a ahead ⇔ (lap_a, distance_a, −slot_a) > (lap_b, distance_b, −slot_b)   (lexicographic)
STALE and unfinished: after every connected unfinished kart, then by slot
```

| Symbol | Type | Range | Description |
|---|---|---|---|
| `fin` | bool | | `finish_tick ≥ 0` |
| `lap` | int | 0 – lap_count + 1 | `PROG_LAP`, the ranking lap (0 on the grid; one less than `max_lap` after a backward line crossing, Course Data E1) |
| `distance` | float | any (m) | `PROG_DISTANCE`, negative on the grid |
| `slot` | int | 0 – 11 | `RacerRegistry` slot (12 karts at most in a course race, `race_sim.cpp:436`) |

**Output:** a strict total order (slots are unique). **Example:** A finished tick 14460, B finished tick
14460 slot 3 vs A slot 5 → B, A. C lap 4, distance 3900.4 and D lap 5, distance 3899.9 (a remote whose
wire values disagree) → D ahead of C on the lap key. E and F both lap 4, distance 4100.2, slots 2 and 7
→ E ahead.

### F4. Race end tick

```
online:   T_end = min(T_humans + N_linger,  T_first + N_timeout)
offline:  T_end = min(T_all    + N_offline, T_first + N_timeout)
N_x = round(x / SIM_DT);  the race ends on the first tick t ≥ T_end
```

| Symbol | Type | Range | Description |
|---|---|---|---|
| `T_first` | int | tick | First finish tick in the race |
| `T_humans` | int or ∞ | tick | Last finish tick of the connected humans; ∞ until all have finished |
| `T_all` | int or ∞ | tick | Last finish tick of all connected karts; ∞ until all have finished |
| `N_linger` | int | 180 at default | `finish_linger` 3.0 s (`net_config.tres:27`) |
| `N_timeout` | int | 1800 at default | `finish_timeout` 30.0 s (`net_config.tres:28`) |
| `N_offline` | int | 90 at default | `offline_finish_linger` 1.5 s (frozen `ui_theme.tres:47`) |

**Output:** bounded: the race always ends by `T_first + N_timeout`; before any finish it does not end.
The frozen test was strict (`_over_time > finish_linger`); the tick form ends one tick earlier at most
**[own call]**. **Example (online):** a bot finishes at 14460; humans at 14600 and 15000.
`T_humans + N_linger` = 15180; `T_first + N_timeout` = 16260; the race ends at tick **15180**.

### F5. HUD lap

```
hud_lap = clamp(max_lap, 1, lap_count)
```

**Output:** 1 … `lap_count`; shows "1/4" on the grid (max_lap 0) and "4/4" after the finish (max_lap 5).
**Example:** reverse over the line on lap 3: `PROG_LAP` drops to 2, `hud_lap` stays 3.

---

## 5. Edge Cases

| # | Situation | What happens | Source |
|---|---|---|---|
| L1 | Kart reverses over the line and drives on | `PROG_LAP` n → n − 1 → n; no `NEW_LAP` on the second crossing; HUD lap unchanged; ranking follows `PROG_LAP` | ADR-0004 §5; course-data E1, AC13 |
| L2 | Kart cuts past a key and reaches the line | `CROSSING_REFUSED`; no lap; no penalty | course-data E2, E21 |
| L3 | Kart respawned behind the line (gate-0 wrapped respawn) crosses the line | `REFUSED_WRAP`, not `CROSSING_REFUSED`; lap unchanged; the HUD shows nothing | story 032 note; fall-and-respawn.md §3.6 step 9 |
| L4 | Two karts finish on the same tick | Ordered by slot on every PC | F3; ADR-0004 §5 |
| L5 | Finished kart reverses over the line | `PROG_LAP` drops; finish tick and place unchanged | §3.4 |
| L6 | Finished kart is pushed over the line again | `max_lap` may rise; `finish_tick` unchanged | F1 |
| L7 | Player leaves after finishing | Keeps finish tick and place in the results | owner 2026-12-10; `main.gd:436-438` |
| L8 | Player leaves before finishing | Ranked after every connected unfinished kart; not waited for at race end | §3.6, §3.7 [own call] |
| L9 | No kart ever finishes (everyone quits or stalls) | The race does not end by this rule; Race Flow's leave and abort handling applies | F4 |
| L10 | Only bots have finished, online | `T_first` is set by the bot; the race ends at `T_first + N_timeout` at the latest | F4 |
| L11 | Solo, no bots | Offline rule: ends `N_offline` (1.5 s) after the player finishes | §3.7 |
| L12 | Remote kart off course or untracked at the line | Its drawn-pose progress is held; `NEW_LAP` for it is late on this PC; its owner's view is authoritative | §3.3; story 051 |
| L13 | Kart frozen (falling) when another kart finishes | Ranks on its held distance; unaffected | §3.6 |
| L14 | `lap_count` set to 1 | First crossing gives lap 1, the next valid crossing finishes the race | F1 |
| L15 | A kart crosses the line during the countdown | Impossible: held karts do not move (ADR-0003 §4 `hold`) | — |

---

## 6. Dependencies

| System | Direction | Interface | Reciprocal mention |
|---|---|---|---|
| Course Data (row 3, ADR-0004) | Lap & Position depends on it | `lap`, `max_lap`, `new_lap`, `crossing_rejected`, `distance`, `off_course` | `course-data.md` §6 lists Lap & Position |
| Race Session & Synced Clock (row 8) | Depends on it | `go_tick`, the tick number | No GDD yet |
| Fall & Respawn (row 12) | Both | Runs first in stage 7; `PROG_FLAG_RESPAWNED`, `wrapped_respawn_pending`; finished karts still respawn | `fall-and-respawn.md` §6 |
| Driving & Drift (row 9) | Depends on it | Coast drag for the finished kart; a zero driver row | `driving-and-drift.md` does not list it yet: add when next revised |
| CPU Racers (row 16) | Depended on | Bots stop driving at finish | No GDD yet |
| Race Flow & Lobby (row 17) | Depends on Lap & Position | Lap count from setup; race end; results | No GDD yet |
| Race HUD & Minimap (row 19), story 057 | Depends on it | `hud_lap`, `PROG_RANK`, the four event bits, lap times | No GDD yet |
| Network Session & Sync (row 4, ADR-0006) | Both | Lap count in the race setup; remote lap (drawn pose now, wire later); remote finish tick (Q1) | No GDD yet |
| Items & Item Boxes (row 15) | Depends on it | Rank (item odds), finished state | No GDD yet |
| Slipstream (25), Team Racing (32), Elimination Race (33), Spectate & Broadcast (41) | Depend on it | Rank, laps, finish | No GDDs yet |

---

## 7. Tuning Knobs

| Knob | Home | Default | Source | Safe range (proposal) | Affects |
|---|---|---|---|---|---|
| `default_lap_count` | `RaceRules`, `assets/data/core/race_rules.tres` (new) | 4 | owner 2026-12-10 | 1 – 9 | Race length when setup does not choose; about 4 × 60 s on the frozen tracks |
| Lap count per race | Race setup (solo menu, lobby) | `default_lap_count` | owner 2026-12-10 | 1 – 9 (u8 wire lap, single-digit HUD) | Race length |
| `finish_linger` | `NetConfig`, `assets/data/core/net_config.tres:27` | 3.0 s | owner 2026-12-10; legacy `main.gd:630` | 1 – 10 s | Time after the last human finishes before results |
| `finish_timeout` | `NetConfig`, `net_config.tres:28` | 30.0 s | owner 2026-12-10; legacy `main.gd:631` | 15 – 90 s | Longest wait for stragglers after the first finish |
| `offline_finish_linger` | `RaceRules`, `race_rules.tres` (new) | 1.5 s | frozen `solo_results_delay`, `ui_theme.tres:47` **[own call]** | 0.5 – 5 s | Offline pause after the last kart finishes |

---

## 8. Acceptance Criteria

Verifiable through `RaceSim` in `tests/unit/race/` or `tests/integration/race/`, or by a scripted run.

- **LP1 (default).** A race set up without a lap count has 4 laps, read from `race_rules.tres`;
  changing the file to 2 gives a 2-lap race with no code change.
- **LP2 (laps).** An autopilot over 4 laps produces `PROG_FLAG_NEW_LAP` on exactly 5 ticks (the first
  crossing and four lap completions) and finishes on the 5th; `lap_state()` `max_lap` reads 5 and
  `finish_tick` equals that tick.
- **LP3 (no diffed events).** Reverse over the line and drive on: `PROG_LAP` goes n → n − 1 → n,
  `NEW_LAP` is not set on the second crossing, and the HUD lap (F5) never decreases.
- **LP4 (refused).** A scripted key cut reaching the line sets `PROG_FLAG_CROSSING_REFUSED` on that
  tick only, and neither bit 32 nor `NEW_LAP`.
- **LP5 (finish coast).** After the finish, with full throttle held in the driver row, the kart's speed
  decreases every tick until it is 0 and it never accelerates; a finished bot does the same.
- **LP6 (lap times).** With `NEW_LAP` at ticks 300, 3900, 7400, 10950, 14460 and GO at 240, lap times are
  60.00, 58.33, 59.17, 58.50 s, best 58.33 s, race time 237.00 s.
- **LP7 (wrapped respawn).** A kart respawned at gate 0's wrapped respawn: its next forward line
  crossing sets `PROG_FLAG_REFUSED_WRAP`, not `PROG_FLAG_CROSSING_REFUSED`, and `lap` is unchanged
  (story 032 note; fall-and-respawn.md FR11).
- **LP8 (ranking).** Every tick, `PROG_RANK` equals the order of F3 over all slots (12-kart run),
  including: two finishers on the same tick ordered by slot; a kart with a higher `PROG_LAP` and less
  distance ranked first; a finished kart ranked above every unfinished one.
- **LP9 (left after finishing).** A slot marked STALE after finishing keeps its `PROG_RANK` and appears
  in the results with its race time.
- **LP10 (race end, online).** With finishes at ticks 14460 (bot), 14600 and 15000 (humans), the race
  ends at tick 15180; with the second human never finishing and still connected, it ends at 16260.
- **LP11 (race end, offline).** Offline with 11 bots, the race ends 90 ticks after the last kart
  finishes, or 1800 ticks after the first finish, whichever is first.
- **LP12 (respawn bit).** `PROG_FLAG_RESPAWNED` is set on the respawn tick only and is never set for a
  remote slot.
- **LP13 (budget).** Stage 7 with the finish rule and event bits stays within the race-logic budget
  (0.15 ms p95, `architecture.md`), measured with `tools/bench_race_stage7.gd`.

---

## Own calls for owner review

| # | Rule | Where |
|---|---|---|
| O1 | `RaceRules` Resource at `assets/data/core/race_rules.tres` holds `default_lap_count` and `offline_finish_linger` | §3.1, §7 |
| O2 | `RaceSim.configure_laps(lap_count)` bound call | §3.1 |
| O3 | Bit values 8 / 16 / 32 / 64; a refused crossing sets exactly one of 16 and 32 | §3.3 |
| O4 | Remote slots get `NEW_LAP` from drawn-pose progress, never 16 / 32 / 64 | §3.3 |
| O5 | Remote finish from drawn-pose progress until the wire carries a finish tick | §3.4 |
| O6 | No sub-tick finish time; same-tick ties by slot | §3.4 |
| O7 | Results and HUD final time show race time from GO (frozen HUD showed the sum of laps) | §3.5 |
| O8 | Unfinished STALE karts rank after every connected unfinished kart | §3.6 |
| O9 | Shown-place debounce is HUD presentation; the simulation rank is exact | §3.6 |
| O10 | Offline post-finish delay is the frozen `solo_results_delay` 1.5 s | §3.7 |
| O11 | `max_lap`, `finish_tick`, `lap_start_tick` in a new `lap_state()` int buffer | §3.8 |
| O12 | Race end on the first tick ≥ `T_end` (frozen compare was strict) | F4 |
| O13 | HUD lap from `max_lap` (frozen HUD used `lap`) | §3.2 (follows the coordinator's "max_lap for the HUD") |

## Conflicts found

- **C1 (ADR-0004 §5, remote ranking).** ADR-0004 §5 says remote karts are ranked from the wire's `lap`
  and `distance` and "receivers never recompute a remote kart's progress". The coordinator's decision
  (story 051, kept here) ranks them on a drawn-pose `CourseProgress` computed on the receiver. Needs an
  ADR-0004 note or a return to wire values in story 056.
- **C2 (ADR-0004 §5 and Implementation Guidelines, ranking key).** The ADR text says distance only
  ("Ranking must use distance"); this document uses lap then distance per proposal s5, which is being
  accepted in parallel. Resolved once s5 is pasted in, including the Implementation Guidelines line.
- **C3 (course-data.md).** §3.3.2 (lap count "3 … TrackDef or Race Flow, INTENT UNKNOWN") and Open
  decision 10 are now answered by the owner (race setup, default 4 in a data Resource). §3.3.4 says
  "distance, descending" (the s5 change). Not edited here: game-designer edits.

## Open questions

- **Q1 Remote finish on the wire.** Close finishes between karts owned by different PCs need the
  owner's finish tick on the wire (ADR-0006) so every PC agrees on the order. Story 056.
- **Q2 Lap count range in the lobby.** 1 – 9 is proposed; the owner may want a fixed menu (for example
  2 / 3 / 4 / 5).

## Version History

| Version | Date | Change |
|---|---|---|
| 0.1 | 2026-12-10 | First draft (systems-designer, orchestrated run): owner decisions 2026-12-10 (lap count, finish, race end), coordinator decisions (event bits, ranking key, `PROG_LAP` meaning, remote ranking), frozen rules ported from `lap_counter.gd`, `main.gd`, `race_ranking.gd` |
