# Parity harness (core-rebuild story 025)

Drives a kart along each solo golden trace of story 001
(`production/qa/evidence/core-rebuild-story-001/golden/solo_*`) and compares the gated metrics of
Driving & Drift AC-P1 against the AC-P2 tolerances.

| File | Role |
|---|---|
| `trace_pilot.gd` | The pilot: golden path, cues, steering. Kart-agnostic. |
| `frozen_kart_adapter.gd` | Adapter for the frozen `KartSim` (runs `src/legacy/main.tscn`). |
| `parity_report.py` | Metric report; `--mode noise-floor` (frozen kart) or `--mode gate` (a rebuilt kart). |
| `parity_config.json` | Pilot settings, AC-P2 tolerances, the stuck rule, the headroom ratio. |
| `parity_waivers.json` | Owner-waived sectors of the gate (story 026); see Sector waivers below. |
| `run_parity.sh` | Runs an adapter on the 4 solo traces, then the report. `ADAPTER=` / `CONFIG=` select them; mode `new-kart` runs the story 026 adapter, the gate report and the diagnostics. |
| `new_kart_diagnostics.gd` | Story 026: depenetrated guard events per track and the bot traces' finish spread (advisory). |

## Adapter contract for story 026

The new-kart adapter (story 026) is `tests/integration/parity/new_kart_adapter.gd`, run by `run_parity.sh <dir> new-kart`
(then `new_kart_diagnostics.gd`). It lives under `tests/` because it reads the DriveState drift state and the KartBody guard
counters through RaceSim `debug_` seams, which story 068 (`tools/core_greps.sh`) allows only under `tests/` and `native/`, until
Driving & Drift defines the `SNAP_DRIFT_STATE` packing and a production guard counter exists (provisional, owner batch).

An adapter is a SceneTree script run as
`godot --headless --fixed-fps 60 --path . -s <adapter> -- --golden=G.csv --golden-log=G.log
--trace-out=OUT.csv --meta-out=OUT.meta.json [--config=CFG] <game args>`. It must:

1. **Build the pilot**: `Pilot.new().setup(Pilot.parse_trace_csv(golden csv text),
   Pilot.parse_takeoff_times(golden log text), config["pilot"])`; a non-empty return is an error.
2. **Every tick, before the kart's tick**: call `pilot.set_vehicle_model(drift_yaw, turn_rate)` with
   - `drift_yaw = Vector2(drift_yaw_base, drift_yaw_range)` (rad/s) of the driven vehicle,
   - `turn_rate` = grounded yaw rate (rad/s) of a full steer at the kart's current speed
     (0 = unknown: the pilot then steers on the heading error alone),
   - optional third argument `start_steer` = the |steer| a drift start needs (omit: unknown, a drift
     starts at full steer);

   and, optionally, `pilot.set_drift_charge_model(tier_times, steer_bonus)` (charge seconds of tiers
   1, 2, ..; charge rate `1 + steer_bonus * max(steer * drift_dir, 0)`), which turns on the tier cap;

   then `pilot.command(state, time_to_go)` and apply the returned
   `{throttle: float, brake: float, steer: float (-1..1, + = left), drift: bool}` to the kart.
3. **State** passed to `command` (the kart BEFORE the tick; Godot Y-up, metres):

   | key | type | required | meaning |
   |---|---|---|---|
   | `x`, `z`, `height` | float | yes | position (`height` = Y) |
   | `yaw` | float | yes | rad; 0 faces -Z; + turns left |
   | `speed` | float | yes | m/s along the heading |
   | `drifting` | bool | yes | |
   | `drift_dir` | int | yes | -1, 0, +1 |
   | `grounded` | bool | no (default true) | false: the pilot steers on heading error alone |
   | `drift_tier` | int | no | enables the tier guard |
   | `drift_charge` | float | no | drift charge (s); with the charge model, enables the tier cap |

   `time_to_go` is the countdown's seconds to GO, 0 once racing.
4. **Write the trace** with `tools/capture_traces.gd`'s `TRACE_HEADER` and number text, one row per
   racing tick (countdown ticks included, `race_time` 0), the run's `track_s` in the frozen course frame.
5. **Print** `[air] TAKEOFF ...` and `[air] LAND ...` lines (one per takeoff / landing) to the run
   log: the report counts takeoffs and landings from them.
6. **Write meta.json**: `track_length`, `checkpoint_s` (interior checkpoints, ascending, frozen
   frame), `pilot` = `pilot.compensation()`, `config_warnings` = `pilot.config_warnings`, and
   `sha1` = `{"trace_pilot.gd": ..., "parity_config.json": ...}` of the files used.

## Compensation (owner decision 2026-12-04, "keep, prove and log")

The pilot reads the golden `yaw` (heading target, yaw-rate feed-forward) and the golden
`drift_tier` paid at each release (tier guard and tier cap). `pilot.compensation()` counts, over racing
ticks: `guard_hold_ticks` (drift held past the golden release by the tier guard), `tier_cap_ticks`
(drift released early so it does not charge past the paid tier), `steer_saturated_ticks` (|steer| = 1)
and `cross_track_rms_m`. The report prints them per trace.

Cue-timing robustness (owner decision 2026-12-04): a drift's first tick steers to land on the golden
yaw (not full steer) when `start_steer` is known, and a drift the kart has not started yet (up to 2
ticks past its cue) is aimed at the golden yaw before the drift. The sensitivity pass re-runs the
frozen kart with the cues 1 tick early and late, `tier_hold_ticks` 0, `release_lead_s` 0 and
`cross_gain` +-30%.

## Sector waivers (story 026, owner decision 2026-12-05)

`parity_waivers.json` (`waivers`, explained by its `_doc`) lists sectors the owner has waived: one entry per `track`, `vehicle`
and `sector` (counted from 1, as the reports name them; the report also prints the 0-based index),
with its own cap `max` (rel) and the `reason`, `owner` and `review` text. `parity_report.py` applies
them in gate mode to a rebuilt-kart run only (meta.json `"adapter": "new_kart"`): a waived sector
leaves the trace's `sector_splits` error and is judged against its cap, and the report lists it as
`WAIVED` with its error and cap. The gate fails when a waived sector is above its cap (`ABOVE-CAP`),
or a waiver names a sector the golden trace lacks (`NO-SECTOR`) or a trace the run lacks
(`NO-TRACE`). A frozen-kart run and the noise-floor mode never read the list, so story 025 reports
are unchanged. A missing waivers file means no waivers; `--waivers PATH` reads another file
(the waiver tests use fixtures). `parity_config.json` carries no waivers. Today's waivers: Castle Circuit sector 7, Bike and Cart, rebuilt wall response at
narrowing walls (`production/qa/evidence/core-rebuild-story-026/wall-diagnosis.md`), review at story 027.
