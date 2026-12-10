# Fall & Respawn — Design Document

---
**Status**: Draft (systems-designer, orchestrated run; pending owner review)
**Source**: `src/legacy/vehicle/kart_sim.gd` (`tick` sink branch lines 502-520, hazard and fall checks in `tick` lines 749-769, `_fell_off` lines 941-962, `_start_sinking` lines 986-999, `_respawn` lines 1004-1032, hit immunity lines 482-489 and 610, mover sink lines 782-791); `src/legacy/test_track/track_data.gd` (lines 56-64 respawn fields, line 81 `ground_y`, lines 108-115 `fall_respawn_*`); `assets/tracks/castle_circuit/castle_circuit.tres` lines 481-484, `assets/tracks/dungeon_depths/dungeon_depths.tres` lines 511-514; `assets/data/core/vehicles/armored_cart.tres` (`max_speed` line 93, `air_gravity` line 156), `war_bike.tres` (same lines); `src/legacy/items/item_manager.gd:608`; `src/legacy/ai/bot_driver.gd:821`
**Rebuild contract**: `docs/architecture/adr-0004-course-data-format.md` (§4 Relocation, step 7 safe gate; §9 respawn selection rule) and `docs/architecture/adr-0003-kart-physics-model.md` (§8 frozen mode and teleports, §4 stage table, §7 contact-eligible mask); ADR-0001 §8 (teleport flag); ADR-0007 (per-tick rule in native `RaceSim`)
**Date**: 2026-12-10
**Verified By**: pending owner review
**Implementation Status**: Implemented in the frozen 2.5D game inside `KartSim`. Not built on the new core: story 051 holds its respawn criterion (Course Data AC14, AC15) until this document exists
**Systems index**: row 12 (Fall & Respawn, Gameplay, MVP)
---

> **Provenance.**
> - **Owner decisions 2026-12-10** (settled, not reopened here): the fall trigger and its three legacy
>   values; kart-physics P6 = option B (a `frozen` body mode); no per-tick hold events.
> - **Coordinator decisions 2026-12-10 (under owner delegation)**: the tuning path (`configure_respawn`
>   fed by `assets/data/core/respawn_tuning.tres`, no setup-schema change) and the `PROG_FLAG_RESPAWNED`
>   bit in the progress rows. Each is marked **[coordinator 2026-12-10]** where it is used.
> - **Rules this document chose** where neither decision covers the case are marked **[own call]**
>   and listed in "Own calls for owner review" at the end.
> - Where this document and ADR-0003 or ADR-0004 disagree, the ADRs win; the disagreements found are
>   listed in "Conflicts found".

---

## 1. Overview

Fall & Respawn decides when a kart has left the race surface for good, holds it out of play for a
short, readable moment, and puts it back on the course at the respawn of the last gate it drove past
safely. There are two ways out: a **fall** (the kart is off course and has dropped too far below its
respawn, or has been in the air off course too long) and a **sink** (Track Hazards reports the kart in
a hazard such as moat water or lava). Both put the body in the `FROZEN` mode of ADR-0003 §8: no
integration, no queries, no contact; speed, velocity and knock held at zero. A falling kart keeps
dropping straight down under gravity until the delay ends. Then the kart is relocated through
`CourseProgress.relocate` (no gate credited, key state kept), placed at the respawn pose at
`respawn_speed_frac` of its top speed, and given a few seconds of immunity to item and hazard hits.
A kart that fails again inside that immunity, or that sank in a speed-gated hazard, is sent to the
respawn's fallback on the main road, so a bad branch respawn can never trap it in a loop. The rule
runs natively in `RaceSim` stage 7 for every kart this PC simulates (ADR-0007); other PCs see the
result through the `sinking` and `teleported` snapshot fields.

---

## 3. Detailed Rules

### 3.1 States

Each kart simulated on this PC (local player or bot) has one Fall & Respawn state:

| State | Body mode | Meaning |
|---|---|---|
| `ACTIVE` | `ACTIVE` | Racing. The fall check runs each tick. |
| `FALLING` | `FROZEN` | Fell off the course. Drops under gravity until the timer ends. |
| `SINKING` | `FROZEN` | Entered a hazard. Holds its pose until the timer ends. |

*Rationale:* the frozen kart has exactly these two out-of-play behaviours (`kart_sim.gd:504-512`);
everything else about them is the same, so one timer and one set of exit rules serve both.

Remote karts have no Fall & Respawn state on this PC. Their owner decides; this PC sees
`SNAP_SINKING` and `teleported` on the wire and treats a remote kart flagged `sinking` as not
contact-eligible (ADR-0003 §7).

### 3.2 Where the rule runs in the tick

Fall & Respawn runs in `RaceSim` stage 7 (`step_progress_items_hazards`, ADR-0003 §4 step 13) on
the end-of-tick snapshot, per simulated slot in slot order, **before** laps and ranking in the same
hook (story 051 hook comment, `race_sim.cpp:1227`). Per slot:

1. **Immunity countdown.** If `immunity_ticks > 0`, subtract 1. *Rationale:* counting once per tick at a
   fixed point keeps it exact in ticks; see F4.
2. **If FALLING or SINKING:** advance the out-of-play step (§3.5). If its timer reaches 0, respawn
   (§3.6) this tick.
3. **If ACTIVE and not held** (`hold(slot_mask)`, countdown or clock resync):
   1. Track Hazards' sink test runs first (it owns the hit test). A sink starts SINKING (§3.4).
   2. Otherwise the fall check (§3.3) runs, unless Track Hazards reports the kart above a hazard
      area, in which case the fall check is skipped this tick.
   *Rationale:* the frozen kart tested hazards before falls and skipped the fall test over a hazard,
   so a kart dropping into the moat from a raised road sinks when it reaches the water instead of
   respawning mid-air (`kart_sim.gd:746-761`).

A held kart is never checked: during the countdown and a resync hold the body does not integrate, so
nothing can fall. **[own call]**

### 3.3 Fall trigger (owner decision 2026-12-10)

An ACTIVE kart falls when **either** condition holds (F1):

- **Depth:** it is more than `fall_respawn_depth` (2.5 m) below the height of the respawn its
  current `safe_gate` would use, **while it is off course** (`CourseProgress.off_course`).
- **Airtime:** it has been airborne **and** off course for more than `fall_respawn_time` (1.2 s) of
  consecutive ticks.

Values: `track_data.gd:110` and `:112` (legacy defaults; neither track `.tres` overrides them).

- **The depth test is gated on off course. [own call]** The owner's rule measures against the safe
  gate's respawn, which sits behind the kart. On a descending road the kart is legitimately lower than
  that respawn: a 10 % descent with a respawn 40 m behind (course-data §3.5.4 spacing) puts a kart on
  the road 4 m below it. Without the gate, every such descent would drop the kart. The frozen game
  avoided this by measuring against the road beside the kart and only off the deck
  (`kart_sim.gd:942-952`); "off course" is the new core's equivalent of "off the deck". A kart that
  leaves the road over a drop leaves the gate corridor's vertical extent within a few ticks
  (ADR-0004 §3 outside distance), so the gate delays a true fall only briefly.
- **The airtime counter resets** on any tick the kart is grounded or back on course. **[own call]**
  The frozen counter reset only when the kart was on the deck or on a surface zone
  (`kart_sim.gd:942-948`); it did not reset on landing off the deck, because a third clause (grounded
  well below the road, `:954`) caught that case. The owner's rule has no third clause, so a counter
  that kept running on the ground would drop a kart that landed on a lower ledge and is driving back.
- **Heights are world Y** (ADR-0001, Y-up). The respawn height is
  `respawn_pose(p, false).origin.y` for the kart's `safe_gate`. Anti-gravity sections (ADR-0009) will
  need a gravity-relative depth; out of scope for MVP.
- The frozen game's third fall clause ("grounded and more than `air_takeoff_gap` below the road",
  `kart_sim.gd:954`) is **not ported**: the owner's rule has two conditions. See Open questions.

### 3.4 Starting a fall or a sink

On the trigger tick:

1. The state becomes FALLING (fall) or SINKING (sink, called by Track Hazards with `gate_sink` = true
   when the hazard is speed-gated or is a sink mover such as the raised drawbridge).
2. `KartBody.set_frozen(true)` (owner decision P6 = B; ADR-0003 §8). From now on the body runs no
   integration, queries or contacts, holds `speed`, `velocity`, `knock` and `pending_push` at zero,
   drops received bumps, and is excluded from the contact-eligible mask.
3. `SNAP_SINKING` = 1 in the snapshot row, for both a fall and a sink (owner decision 2026-12-10: the
   existing `sinking` flag carries it). It stays 1 until the respawn tick.
4. Driving state is cleared as the frozen `_start_sinking` did: drift ended without its boost, boost
   time 0, trick pending cleared (`kart_sim.gd:987-995`).
5. **Remember why.** `repeat_sink` = (`immunity_ticks > 0`): the kart failed again before its last
   respawn's immunity ran out. `gate_sink` is kept from the sink call (false for a fall).
   *Rationale:* these two are the frozen `_repeat_sink` / `_gate_sink` inputs to the fallback rule
   (`kart_sim.gd:994`, `:753`, `:789`; ADR-0004 §9). The frozen test also required
   `respawn_count > 0`; immunity is only ever set by a respawn here, so that term is implied.
6. **Timer.** `out_ticks` = `N_delay` for a fall, `N_sink` for a sink (F2).
7. **Fall velocity.** For a fall, `v_fall` = the component of the body's last velocity along the
   gravity direction, kept (F3). *Rationale:* the frozen kart zeroed its horizontal velocity but kept
   its vertical velocity (`kart_sim.gd:506-515`), so it dropped straight down from where it left.

### 3.5 While out of play

- **CourseProgress is not updated** for a FROZEN kart: `step_bodies` skips the progress call for that
  slot, so `s`, `distance`, `lap` and `safe_gate` hold their trigger-tick values. **[own call]**
  *Rationale:* a falling kart may pass beneath gate planes of another part of the course; crediting or
  un-crediting a crossing there would be wrong, and `relocate` resets the cursor at respawn anyway.
  `safe` is false while FROZEN.
- **FALLING:** each tick the kart's position moves along gravity by F3 and stops at `fall_floor_y`
  (the frozen `ground_y`). Fall & Respawn writes this pose **without** setting `teleported`: it is
  continuous motion that presentation should interpolate. **[own call]**; see Conflicts C1.
- **SINKING:** the pose is held. How deep the kart appears to sink is presentation (it may derive it
  from the ticks since `SNAP_SINKING` rose); it is not simulation state and not on the wire.
- Driver input is ignored (the body is frozen). Bots stop targeting the kart: a sinking kart is not a
  valid item or overtake target (`bot_driver.gd:821`, `item_manager.gd:608`).
- `out_ticks -= 1` each tick. When it reaches 0, the kart respawns on that tick (§3.6).

### 3.6 Respawn

1. **Which respawn (ADR-0004 §9).** `fallback = repeat_sink or gate_sink`. The pose is
   `respawn_pose(p, fallback)` and the sector is `respawn_sector(p, fallback)` for the kart's
   `safe_gate`. With `fallback`, the respawn's baked `respawn_fallback` (on main) is used.
   *Rationale:* "the branch respawn point did not work for this kart: the next respawn uses the main
   road instead (no loop)" (`kart_sim.gd:992-994`, `:1005-1007`). A fall inside immunity also counts,
   as in the frozen game (`_start_sinking` computed `_repeat_sink` for falls too).
2. **Progress.** `relocate(p, sector_gate, sector_link, position)`: no crossing credited, key state
   kept, `distance` snapped, wrong-way state reset (ADR-0004 §4 Relocation).
3. **Body.** `set_frozen(false)`, then the respawn event effect of ADR-0003 §8 at the respawn pose:
   `velocity`, `knock`, `pending_push`, spring state, support and pair memory cleared; `teleported`
   set in the next snapshot; `last_teleport_tick` = this tick (so stale remote bumps are dropped).
4. **Speed.** `speed = respawn_speed_frac × max_speed` of the kart's `VehicleStats` (F4), along the
   respawn pose's forward; `velocity = heading × speed`. *Rationale:* back at 30 mph of a 115 mph top
   speed, the owner's notes (`track_data.gd:58-60`, `gen_castle_circuit.py` lines 26-29).
5. **Driving state.** Spin cleared; the surface tail cleared (`kart_sim.gd:1015-1018`).
6. **Immunity.** `immunity_ticks = N_imm` (F2, 3.0 s). While `immunity_ticks > 0` the kart ignores
   item hits and hazard spin hits (the frozen `is_hit_immune()` gate, `kart_sim.gd:796`,
   `item_manager.gd:608`). Kart-vs-kart bumps still apply, as in the frozen game.
7. `SNAP_SINKING` = 0; state ACTIVE; `respawn_count += 1`; the airtime counter is 0.
8. **Event.** `PROG_FLAG_RESPAWNED` is set in the slot's progress row for this tick
   **[coordinator 2026-12-10]**. It is a per-tick edge, not a level.
9. **Wrapped respawn.** If the respawn used lies behind the line across the wrap (its `s` is greater
   than the `gate_s` of the `safe_gate` that chose it: the group-0 allowance of ADR-0004 §9), the
   slot's `wrapped_respawn_pending` is set. Lap & Position reads it to label the next refused line
   crossing (lap-and-position.md §3.5). It is cleared by the next forward line crossing.

The respawn pose is not checked for other karts. Two karts respawned onto the same pose overlap for
up to one tick and are separated by `pending_push` (ADR-0003 §7); immunity protects the respawned kart
from items meanwhile. **[own call]**

### 3.7 Interactions

- **Moving platforms.** A respawn pose is never on a mover (ADR-0004 §9 bake invariant), and the
  respawn clears the support, so the stale-carry case noted in story 051 (from story 021: a body held
  on a platform carried one tick of platform motion on release) cannot arise from Fall & Respawn. It
  remains a `hold()` concern only.
- **Finished karts** still fall and respawn: they keep coasting under Driving's coast drag after the
  finish (lap-and-position.md §3.4) and may roll off an open edge. Their finish tick and place are not
  changed.
- **Laps.** A respawn changes neither `lap` nor `max_lap` (ADR-0004 §9 bake invariants), and can
  never credit a key.

---

## 4. Formulas

All tick counts use `SIM_DT = 1/60 s` (ADR-0001 §5; `constexpr` in native code).

### F1. Fall trigger

```
falls = off_course and ( (y_resp − y_kart) > fall_respawn_depth  or  n_air > N_air )
n_air = (not grounded and off_course) ? n_air_prev + 1 : 0
```

| Symbol | Type | Range | Description |
|---|---|---|---|
| `y_kart` | float | any (m) | Kart position Y, end-of-tick snapshot |
| `y_resp` | float | any (m) | Y of `respawn_pose(p, false)` for the kart's `safe_gate` |
| `fall_respawn_depth` | float | 1.0 – 5.0 m (safe range) | Owner 2026-12-10, legacy 2.5 (`track_data.gd:110`) |
| `off_course` | bool | | `CourseProgress.off_course` after this tick's progress update |
| `grounded` | bool | | `KartSnapshot.grounded` |
| `n_air` | int | 0 – ∞ | Consecutive ticks airborne and off course |
| `N_air` | int | 72 at default | F2 of `fall_respawn_time` 1.2 s (`track_data.gd:112`) |
| `falls` | bool | | Start FALLING this tick |

**Output:** a boolean; both comparisons are strict, as in the frozen `_fell_off` (`>`, line 953).
**Example:** respawn at Y 12.0, kart off course at Y 9.4: 12.0 − 9.4 = 2.6 > 2.5, the kart falls. A
kart off course and airborne for 72 ticks does not fall yet; on the 73rd tick (1.217 s) it does.

### F2. Seconds to ticks

```
N(t) = max(1, round(t / SIM_DT))
```

| Symbol | Type | Range | Description |
|---|---|---|---|
| `t` | float | > 0 s | A duration from `RespawnTuning` |
| `N` | int | ≥ 1 | Ticks |

**Output:** at least 1 tick, so a zero or tiny duration cannot skip the out-of-play step (the frozen
code clamped `_sink_total` to `EPSILON` for the same reason, `kart_sim.gd:996`). Values at default:
`N_delay` = N(0.8) = 48, `N_sink` = N(1.0) = 60, `N_imm` = N(3.0) = 180, `N_air` = N(1.2) = 72.
Converting once at `configure_respawn` keeps the per-tick rule in integers, so it is exact on every PC.
**[own call]** (the frozen code accumulated float seconds).

### F3. Fall motion while FALLING

```
v_fall(k+1) = v_fall(k) + g × SIM_DT
y(k+1)      = max(fall_floor_y, y(k) − v_fall(k+1) × SIM_DT)        (downward positive)
v_fall(0)   = max(0, −velocity_at_trigger · up_world)
```

| Symbol | Type | Range | Description |
|---|---|---|---|
| `g` | float | 20.0 m/s² for both vehicles | `VehicleStats.air_gravity` (`armored_cart.tres:156`, `war_bike.tres:156`); the frozen fall used `stats.air_gravity` (`kart_sim.gd:506`) |
| `v_fall` | float | ≥ 0 m/s | Downward speed |
| `fall_floor_y` | float | any (m); default −0.05 | Lowest Y the falling kart is drawn at; frozen `ground_y` (`track_data.gd:81`) |
| `y` | float | ≥ `fall_floor_y` | Kart Y while falling; X and Z are held |

**Output:** bounded below by `fall_floor_y`; `v_fall` is unbounded but runs for at most `N_delay` ticks.
`v_fall(0)` is clamped at 0, so a kart that triggered while still rising (airtime trigger near the top
of a jump) stops rising at once. **[own call]** (the frozen kart could keep rising briefly).
**Example:** `v_fall(0)` = 0, g = 20, 48 ticks: total drop = g × SIM_DT² × 48 × 49 / 2 =
20 / 3600 × 1176 = **6.53 m**, unless the floor stops it first.

### F4. Respawn speed and immunity

```
speed_respawn = respawn_speed_frac × max_speed
immune        = immunity_ticks > 0         (set to N_imm on the respawn tick, −1 per later tick)
```

| Symbol | Type | Range | Description |
|---|---|---|---|
| `respawn_speed_frac` | float | 0.0 – 0.5 (safe range) | 0.2609 (`castle_circuit.tres:482`, `dungeon_depths.tres:512`; the class default 0.26 in `track_data.gd:60` is overridden on both tracks) |
| `max_speed` | float | m/s | `VehicleStats.max_speed`: Cart 26.0, Bike 24.96 (`assets/data/core/vehicles/*.tres:93`) |
| `speed_respawn` | float | 0 – 0.5 × max_speed | Speed set on the respawn tick |
| `immunity_ticks` | int | 0 – `N_imm` | Remaining immune ticks |

**Output:** Cart 0.2609 × 26.0 = **6.78 m/s**; Bike 0.2609 × 24.96 = **6.51 m/s**. Immune on the
respawn tick and the 179 ticks after it (180 ticks = 3.0 s), from `respawn_immunity_time` 3.0
(`castle_circuit.tres:483`).

### F5. Time out of play (design check)

```
T_out_fall = (n_trigger + N_delay) × SIM_DT        T_out_sink = N_sink × SIM_DT
```

For an airtime fall: (73 + 48) / 60 = **2.02 s** from leaving the course to respawning; for a depth fall
it is shorter (the depth is usually crossed first). A sink costs 1.0 s. These are the frozen game's
costs, so the frozen shortcut risk/reward numbers (course-data §3.4.2, about 3.8 s lost on a failed
drawbridge) stay valid as a starting point.

---

## 5. Edge Cases

| # | Situation | What happens | Source |
|---|---|---|---|
| R1 | Kart drives down a long descent, below its safe gate's respawn by more than 2.5 m | No fall: it is on course, and the depth test runs only off course | §3.3 [own call] |
| R2 | Kart jumps a ramp and is airborne for more than 1.2 s inside the gate corridor | No fall: the airtime counter only runs off course. The bake's airborne coverage check keeps legal jumps inside gates (course-data E11) | §3.3; ADR-0004 §3 |
| R3 | Kart flies off an open edge and lands on lower ground less than 2.5 m below the respawn, still off course | No fall while grounded (counter reset, depth not exceeded). It can drive back; a full search re-finds it when it re-enters a corridor (no gate credited). If it cannot get back, it stays (Open question Q1) | §3.3 |
| R4 | Kart falls from a raised road towards a hazard area (moat) | Fall check skipped while above the hazard area; it keeps flying until Track Hazards' hit test sinks it at the surface | §3.2; `kart_sim.gd:746-761` |
| R5 | Kart sinks again within 3.0 s of a branch respawn | `repeat_sink` = true, so it respawns at the fallback on main; no loop | §3.6; `kart_sim.gd:992-994`; course-data E9 |
| R6 | Kart fails a speed-gated jump (lava gap) | Track Hazards sinks it with `gate_sink` = true; fallback respawn on main | ADR-0004 §9; course-data E10 |
| R7 | Kart falls again within immunity after a respawn on main | `fallback` = true; a main respawn's fallback is on main, so the result is a main respawn either way | §3.6 |
| R8 | Kart falls while finished | Falls and respawns normally; finish tick and place unchanged; input stays cleared | §3.7 |
| R9 | Kart falls during the countdown or a resync hold | Impossible: held karts are not checked and do not move | §3.2 |
| R10 | Two karts respawn on the same pose in the same tick | They overlap for at most one tick; contact separates them through `pending_push`; both are item-immune | §3.6 [own call] |
| R11 | A remote kart's bump, detected before this kart's respawn, arrives after it | Dropped: its tick is earlier than `last_teleport_tick` | ADR-0003 §7 |
| R12 | A bump arrives while the kart is FROZEN | Dropped (frozen mode) | ADR-0003 §8 |
| R13 | Kart's `safe_gate` is a group-0 gate whose respawn is behind the line | Respawn behind the line, `lap` unchanged; `wrapped_respawn_pending` set; the next forward line crossing is refused without a cheat cue | §3.6 step 9; story 032 note in story 051 |
| R14 | Kart falls under a bridge and passes under other gate planes | No crossing: CourseProgress is not updated while FROZEN | §3.5 [own call] |
| R15 | Kart reaches `fall_floor_y` before the delay ends | Stops there; respawns when the timer ends | F3 |
| R16 | Kart triggers the airtime fall while still rising | `v_fall(0)` = 0: it stops rising and drops from there | F3 [own call] |
| R17 | A tuning duration of 0 | Clamped to 1 tick by F2 | F2 |
| R18 | `off_course` on the first tick after a respawn | `relocate` sets the cursor at the respawn's baked sector, so the kart is on course; nothing to check | ADR-0004 §4 |
| R19 | Kart stands still off course on lower ground for a long time | No respawn under the owner's rule (no stuck rule). See Open question Q1 | §3.3 |

---

## 6. Dependencies

| System | Direction | Interface | Reciprocal mention |
|---|---|---|---|
| Course Data (row 3, ADR-0004) | Fall & Respawn depends on it | `safe_gate`, `off_course`, `respawn_pose(p, fallback)`, `respawn_sector(p, fallback)`, `relocate`, the respawn's `s` | `course-data.md` §6 lists Fall & Respawn |
| Kart Physics (row 6, ADR-0003) | Depends on it | `set_frozen`, the respawn event effect, `teleported`, `grounded`, `last_teleport_tick`, `max_speed`, `air_gravity`; owns P6 = B here | `kart-physics.md` §6 lists Fall & Respawn; P6 marked decided |
| Driving & Drift (row 9) | Depends on it | Drift end without boost, boost clear, spin and surface tail clear on sink and respawn | `driving-and-drift.md` does not list it yet: add when next revised |
| Track Hazards (row 14) | Depended on by it (Hazards calls in) | Sink test (`start_sink(slot, gate_sink)`), "above a hazard area" test; reads `immune` for spin hits | No GDD yet; must list Fall & Respawn |
| Items & Item Boxes (row 15) | Depends on Fall & Respawn | Reads `immune` and `sinking` to skip targets | No GDD yet |
| CPU Racers (row 16) | Depends on Fall & Respawn | Skips sinking karts as targets (`bot_driver.gd:821`) | No GDD yet |
| Lap & Position (row 11) | Both | Reads `PROG_FLAG_RESPAWNED` and `wrapped_respawn_pending`; Fall & Respawn runs before laps and ranking in stage 7 | `lap-and-position.md` §6 |
| Network Session & Sync (row 4, ADR-0006) | Depends on Fall & Respawn | `SNAP_SINKING` and `teleported` on the wire; receivers never re-run the rule | No GDD yet |
| Race HUD & Minimap (row 19), Chase Camera (row 18), Race Audio | Depend on Fall & Respawn | `SNAP_SINKING`, `PROG_FLAG_RESPAWNED`, `teleported` | No GDDs yet |
| Native core (ADR-0007) | Hosts the rule | `RaceSim` stage 7; `configure_respawn(packed)` | — |

---

## 7. Tuning Knobs

All live in one `RespawnTuning` Resource, `assets/data/core/respawn_tuning.tres`, each an `@export` with
a `##` comment, packed by `pack_native()` and passed to `RaceSim.configure_respawn(packed)` before the
race starts **[coordinator 2026-12-10]**. There is no setup-schema change. One file serves every track
at MVP; a per-track override is future work **[own call]** (the frozen values were per track but equal
on both tracks).

| Knob | Default | Source of default | Safe range (proposal) | Affects |
|---|---|---|---|---|
| `fall_respawn_depth` | 2.5 m | owner 2026-12-10; `track_data.gd:110` | 1.0 – 5.0 m | How soon a dropping kart is called fallen. Too small: a kart dipping off an edge onto a nearby ledge is lost; too big: long dead air before the respawn |
| `fall_respawn_time` | 1.2 s | owner 2026-12-10; `track_data.gd:112` | 0.8 – 2.0 s | Longest off-course flight before a fall. Must exceed the longest legal off-corridor airtime (none expected: E11) |
| `fall_respawn_delay` | 0.8 s | owner 2026-12-10; `track_data.gd:115` | 0.5 – 1.5 s | Time the fall is shown before the respawn; part of the fall cost |
| `respawn_sink_time` | 1.0 s | `castle_circuit.tres:481`, `dungeon_depths.tres:511` | 0.5 – 2.0 s | Sink cost; part of the shortcut failure cost (course-data §3.5.3) |
| `respawn_speed_frac` | 0.2609 | `castle_circuit.tres:482`, `dungeon_depths.tres:512` | 0.0 – 0.5 | Speed after a respawn; with the delay, the total cost of a fall |
| `respawn_immunity_time` | 3.0 s | `castle_circuit.tres:483`, `dungeon_depths.tres:513` | 1.0 – 5.0 s | Item and hazard-hit protection after a respawn, and the repeat-sink window that triggers the main-road fallback |
| `fall_floor_y` | −0.05 m | `track_data.gd:81` (`ground_y`) **[own call: new field]** | any; below the lowest road of the track | Cosmetic: where a falling kart stops being drawn lower. Does not change timing |

`respawn_back_off` (4.0 m, `castle_circuit.tres:484`) has no equivalent: the new respawn pose is
authored per gate (course-data §3.4.3 parity note).

---

## 8. Acceptance Criteria

Each is verifiable by a `tests/unit/race/` or `tests/integration/race/` test through `RaceSim`
(tick-order tests go through `RaceSim`, `.claude/rules/native-code.md`).

- **FR1 (fall by depth).** A kart driven off an open edge, off course, falls on the first tick its Y is
  more than 2.5 m below its safe gate's respawn Y, and not on the tick before. `SNAP_SINKING` = 1 from
  that tick.
- **FR2 (fall by airtime).** A kart held airborne and off course (scripted pose, no depth) falls on the
  73rd consecutive tick and not on the 72nd. A kart that touches ground on tick 40 restarts the count.
- **FR3 (no false fall on course).** A kart on course 4 m below its safe gate's respawn (descent
  fixture) and a kart airborne inside the corridor for 90 ticks do not fall.
- **FR4 (frozen body).** From the trigger tick until the respawn tick, the kart's `speed`, horizontal
  velocity and knock read 0 every tick, it is not contact-eligible, and a bump sent to it changes
  nothing. No hold event is sent (event stream contains no hold for that slot).
- **FR5 (fall motion).** Starting from `v_fall(0)` = 0 over a deep drop, the kart's Y after 48 ticks is
  6.53 m (± 0.01) below the trigger Y; X and Z do not change; no snapshot in between has `teleported`.
- **FR6 (timing).** A fall respawns exactly 48 ticks after its trigger tick; a sink exactly 60.
- **FR7 (where).** The respawn pose equals `respawn_pose(p, false)` of the safe gate at the trigger;
  `lap` and `max_lap` are unchanged; `distance` is not greater than before the fall (Course Data AC14).
- **FR8 (fallback).** A second fall or sink within 180 ticks of a branch respawn respawns at that
  respawn's `respawn_fallback`; a sink with `gate_sink` respawns there on the first try (Course Data
  AC15).
- **FR9 (after the respawn).** On the respawn tick: `teleported` set, `speed` = 6.78 m/s (Cart) or
  6.51 m/s (Bike) ± 0.01, `PROG_FLAG_RESPAWNED` set for that tick only, `SNAP_SINKING` = 0.
- **FR10 (immunity).** An item hit on the respawn tick and on tick +179 is ignored; one on tick +180
  applies. A kart bump on tick +1 applies.
- **FR11 (wrapped respawn).** A kart respawned at gate 0's wrapped respawn keeps `lap`; its next
  forward line crossing sets `PROG_FLAG_REFUSED_WRAP` and not `PROG_FLAG_CROSSING_REFUSED`
  (story 032 note; lap-and-position.md LP7).
- **FR12 (data).** Changing each `respawn_tuning.tres` value changes the behaviour (one test per
  knob), and no respawn literal other than the named `SIM_DT` exists in the native rule
  (`tools/core_greps.sh` or a review grep).
- **FR13 (determinism).** The same scripted fall run twice gives identical per-tick snapshot and
  progress rows.

---

## Own calls for owner review

| # | Rule | Where |
|---|---|---|
| O1 | Depth test only while off course (avoids false falls on descents) | §3.3 |
| O2 | Airtime counter resets when grounded or back on course | §3.3 |
| O3 | Frozen third fall clause (grounded below the road) not ported | §3.3 |
| O4 | Held karts are never checked | §3.2 |
| O5 | CourseProgress not updated while FROZEN | §3.5 |
| O6 | Fall pose written without `teleported` | §3.5 (Conflict C1) |
| O7 | `v_fall(0)` clamped at 0 (no rising after the trigger) | F3 |
| O8 | Durations converted to ticks once, `round`, minimum 1 | F2 |
| O9 | `repeat_sink` from respawn immunity only; the frozen shared timer also counted mover-hit immunity (`kart_sim.gd:800`) | §3.4 |
| O10 | No occupancy check at the respawn pose | §3.6 |
| O11 | New `fall_floor_y` field (−0.05) in `RespawnTuning`; one global file, no per-track override at MVP | §7 |
| O12 | Immunity blocks item and hazard spin hits, not kart bumps (frozen behaviour) | §3.6 |
| O13 | `wrapped_respawn_pending` defined as respawn `s` > safe gate's `gate_s`, cleared by the next forward line crossing | §3.6 step 9 |

## Conflicts found

- **C1 (ADR-0003 §8 vs §4).** §8 says Fall & Respawn writes the fall pose "through `place`", and the
  Key Interfaces say `place` sets `teleported`; §4 (ADR-0007 amendment) says `place()` is for the start
  grid and debug only. A fall pose written through `place` would set `teleported` on 48 consecutive
  ticks and break interpolation of the drop. This document asks for an internal frozen-pose write
  inside `RaceSim` that does not set `teleported`. Needs an ADR-0003 note (not made here).
- **C2 (ADR-0003 §8).** "`speed`, `velocity` … held at zero" while the fall still moves the kart: the
  fall speed lives in Fall & Respawn's own `v_fall`, not in the body's `velocity`, so the snapshot
  velocity of a falling kart reads 0. Presentation that wants a falling streak must use position deltas.

## Open questions

- **Q1 Stuck off course.** With the owner's two conditions, a kart that lands off course on ground less
  than 2.5 m below its respawn and cannot drive back is never respawned. Options: a third condition
  (off course and grounded for N s), a player-requested respawn, or authoring (fall-boundary areas,
  ADR-0004 `areas`, a schema change). Needs an owner call before Castle (story 042).
- **Q2 Fall vs sink on the wire.** One `sinking` flag carries both; if presentation or audio needs to
  tell them apart on other PCs, a wire field is needed (ADR-0006).
- **Q3 Per-track tuning.** Whether any MVP track needs its own respawn values (TrackDef override).

## Version History

| Version | Date | Change |
|---|---|---|
| 0.1 | 2026-12-10 | First draft (systems-designer, orchestrated run): owner decisions 2026-12-10 (fall trigger, P6 = B), coordinator decisions (tuning path, `PROG_FLAG_RESPAWNED`), legacy rules ported from `kart_sim.gd` |
