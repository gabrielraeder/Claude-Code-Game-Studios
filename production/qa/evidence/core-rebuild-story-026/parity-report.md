# Story 026 parity report: the rebuilt kart against the golden traces

Run (final, 2026-12-05): `bash tools/parity/run_parity.sh production/qa/evidence/core-rebuild-story-026/gate-final new-kart`,
debug DLL, Godot 4.8-beta3 (`gate-final.txt`). Adapter `tests/integration/parity/new_kart_adapter.gd`; pilot, tolerances
(`tools/parity/parity_config.json`, unchanged from story 025) and golden traces unchanged (sha1 in each meta.json). The adapter
injects the golden start result, hazard spins and boost pads through DriveState's own entry points (owner decision
2026-12-05); a golden spin is the frozen mover hit: `hit()`, `apply_hit_slowdown(profile)`, `start_hit_immunity()`
(`sector4-diagnosis.md`). Sector waivers come from `tools/parity/parity_waivers.json` (owner decision 2026-12-05). Report
files: `gate-final/report.md`, `report.json`, `report.txt` (regenerated from the retained traces after the waiver-heading fix;
`waiver-gates-3/report-regen-diff.txt`).

**Verdict: the gate PASSES.** Every metric is within its AC-P2 tolerance on all four traces. Castle Circuit sector 7 is
WAIVED for both vehicles and judged against its own cap: Bike 0.0875 (cap 0.095), Cart 0.036437
(cap 0.04). Cause: the rebuilt wall response at the narrowing walls (`wall-diagnosis.md`); to be judged at story 027.
Castle Bike sector 4 is inside the tolerance after the mover-hit fix (-0.3 %, was -3.9 %; `sector4-diagnosis.md`).

Observation (not a gate failure): the report prints `BELOW-FLOOR sector_splits self_error=0.016064 tolerance=0.03`: the
largest sector_splits error over the traces is 0.016064 (Castle Cart, sector 7 left out), and floor x headroom 2.0 = 0.032 is
above the 0.03 tolerance. This is the known story 025 limit of sector_splits against the harness noise floor, accepted here;
it is judged at story 027.

## Gate metrics (AC-P2 tolerances, owner decision D3; sector_splits without the waived sector)

| trace | lap_time (2%) | sector_splits (3%) | top_speed (1%) | drift_boosts (+-1) | takeoffs | landings | laps | stuck |
|---|---|---|---|---|---|---|---|---|
| castle_circuit_bike | 0.0072 PASS (43.983 -> 44.300 s) | 0.015267 PASS | 0.000108 PASS | 0.0 PASS ({"1": [12, 1, 0]}) | 0.0 PASS | 0.0 PASS | 0.0 PASS | 0.0 PASS |
| castle_circuit_cart | 0.005126 PASS (42.267 -> 42.483 s) | 0.016064 PASS | 0.000106 PASS | 0.0 PASS ({"1": [8, 0, 0]}) | 0.0 PASS | 0.0 PASS | 0.0 PASS | 0.0 PASS |
| dungeon_depths_bike | 0.0 PASS (38.600 -> 38.600 s) | 0.005376 PASS | 9.4e-05 PASS | 0.0 PASS ({"1": [11, 0, 0]}) | 0.0 PASS | 0.0 PASS | 0.0 PASS | 0.0 PASS |
| dungeon_depths_cart | 0.000435 PASS (38.317 -> 38.333 s) | 0.004566 PASS | 6.7e-05 PASS | 0.0 PASS ({"1": [6, 0, 0]}) | 0.0 PASS | 0.0 PASS | 0.0 PASS | 0.0 PASS |

Sector errors (run/golden - 1, %, from `gate-final/report.json`): Castle Bike [0.4, 0.0, 0.0, -0.3, 0.0, -1.5, 8.7, -0.4, 0.5, 0.9], Castle Cart [0.0, 0.0, 1.6, -0.3, 0.3, -0.7, 3.6, 0.4, 0.0, 0.4]. Sector 7 (index 6) is
the waived one on both.

## Waived sectors (`tools/parity/parity_waivers.json`)

| trace | sector (from 1) | error | cap | status | review |
|---|---|---|---|---|---|
| solo_castle_circuit_bike | 7 | 0.0875 | 0.095 | WAIVED | review at story 027; cap set from one deterministic run (0.0917 before the mover-hit injection, 0.0875 after), so a rise above 0.0875 is a regression, not drift |
| solo_castle_circuit_cart | 7 | 0.036437 | 0.04 | WAIVED | review at story 027; cap set from one deterministic run (0.0364), so a rise above 0.0364 is a regression, not drift |

## Evidence

- `sector4-diagnosis.md`: Castle Bike sector 4 was a harness artifact (the spin injected as `hit()` alone); fixed in the adapter.
- `wall-diagnosis.md` (and `sector7-diagnosis.md`, `wall-lateral.md`): Castle sector 7, the rebuilt wall response.
- `waiver-gates-2/`: gates of the waiver and mover-hit change (parse, parity suites, unit, core greps, build check, story 025
  reports byte-identical, report re-check, mutants W1-W9 and S1-S7 all killed); `waiver-gates-3/`: gates of this revise.
- `gate-waiver/`: the first run with the waiver (same traces as gate-final; recorded the config that still held the waivers).

## History

### Revise run 2026-12-05 (`gate/`): FAIL, superseded by `gate-final/`


Run (revise, 2026-12-05): `bash tools/parity/run_parity.sh production/qa/evidence/core-rebuild-story-026/gate new-kart`, debug
DLL, Godot 4.8-beta3. Adapter `tests/integration/parity/new_kart_adapter.gd` (owner decision: stays under tests/). Pilot,
tolerances and golden traces unchanged (sha1 in each meta.json). Owner decision 2026-12-05: the adapter injects the golden start
result, hazard spins and boost pads through DriveState's own entry points (`apply_start`, `hit`, `take_pad`), because RaceSim's
start, hazard and pad hooks are still stubs; each injection is counted and printed (report.md "Injected golden events").

**Verdict (then): the gate FAILS on one metric**: sector splits on Castle Circuit (Bike 0.0917, Cart 0.0364 against 0.03). The worst
sector is sector 7 on both; Castle Bike sector 4 (-0.0385, the sector holding its two injected 1.25 s spins: the run is 0.25 s
faster through it) is also outside, inside the story 025 band (tolerance + 0.029). Every other metric passes on all four traces.

#### Gate metrics (AC-P2 tolerances, owner decision D3)

| trace | lap_time (2%) | sector_splits (3%) | top_speed (1%) | drift_boosts (+-1) | takeoffs | landings | laps | stuck |
|---|---|---|---|---|---|---|---|---|
| castle_circuit_bike | 0.003410 PASS (43.983 -> 44.133 s) | 0.091667 FAIL | 0.000109 PASS | 0 PASS ([12,1,0]) | 0 PASS (1/1) | 0 PASS (1/1) | 0 PASS | 0 PASS |
| castle_circuit_cart | 0.003155 PASS (42.267 -> 42.400 s) | 0.036437 FAIL | 0.000106 PASS | 0 PASS ([8,0,0]) | 0 PASS (1/1) | 0 PASS (1/1) | 0 PASS | 0 PASS |
| dungeon_depths_bike | 0.000000 PASS (38.600 -> 38.600 s) | 0.005376 PASS | 0.000094 PASS | 0 PASS ([11,0,0]) | 0 PASS (0/0) | 0 PASS (0/0) | 0 PASS | 0 PASS |
| dungeon_depths_cart | 0.000435 PASS (38.317 -> 38.333 s) | 0.004566 PASS | 0.000067 PASS | 0 PASS ([6,0,0]) | 0 PASS (0/0) | 0 PASS (0/0) | 0 PASS | 0 PASS |

Sector errors (run/golden - 1, from `gate/report.json`): Castle Bike [0.4, 0, 0, -3.9, 1.1, -1.5, **9.2**, -0.8, 0.5, 0.9] %, Castle Cart
[0, 0, 1.6, -0.4, -1.5, -0.4, **3.6**, 0.4, 0, 0.4] %, Dungeon Bike and Cart within +-0.6 % everywhere. Outside sector 7 the largest is Castle Bike sector 4 at -3.85 % (the
sector of the first injected spin), but sector_splits is a relative error per sector (+-3 %), so it fails there too: the
report's 0.0917 is sector 7; sector 4's 0.0385 also exceeds 0.03.

#### Injected golden events (meta.json "injected", report.md)

| trace | start level (press time_to_go) | spins fired / planned | pads hit / planned (pad ticks) |
|---|---|---|---|
| castle_circuit_bike | 3 (0.0667 s) | 2 / 2 | 1 / 1 (10) |
| castle_circuit_cart | 3 (0.0667 s) | 1 / 1 | 1 / 1 (7) |
| dungeon_depths_bike | 3 (0.0667 s) | 0 / 0 | 3 / 3 (37) |
| dungeon_depths_cart | 3 (0.0667 s) | 0 / 0 | 3 / 3 (35) |

#### Sector 7 diagnosis (Castle Circuit, checkpoints 687.16 -> 801.69 m)

Per-tick evidence: `sector7-diagnosis.md` (`sector7_diagnosis.py` over the retained traces and the run logs' `[wall]` and
`[surface]` lines). Neither kart takes the secret passage (golden and run alike: 1 row near the branch); no surface change in
the sector on either run; no takeoff or landing in it; the pilot's cross-track is small up to the wall hit.

- **Cart (+3.6 %, 0.0364; inside tolerance + the story 025 limit, 0.059):** both karts hit the same wall at s = 764.2. The golden
  kart loses 17 % (26.0 -> 21.6 m/s); the rebuilt kart loses 34 % (26.0 -> 17.1 m/s, one IMPACT tick), then scrapes the wall for
  14 TOUCH ticks (s 769.8 -> 774). Same path length (112.37 vs 112.64 m), same drift ticks (89); the time goes in the slower
  recovery from the harder impact: 256 vs 247 ticks. Cause: the rebuilt wall response at that wall (impact speed loss about
  twice the frozen one: a steeper contact angle against the baked wall, or the impact law), not the pilot or the ground.
- **Bike (+9.2 %, 0.0917; attributed to the rebuilt kart, (iii)):** the rebuilt Bike hits a wall at s = 725.9 (IMPACT,
  33.5 -> 29.2 m/s, boosting) where the golden Bike touches nothing. The hit throws it off the golden line: up to 5.04 m off at
  s = 738.1 (mean 0.70 m over the sector against the Cart's 0.18 m), its path is 5.6 m longer (111.70 vs 106.05 m) and it ends
  its boost off line (speed 33.4 -> 28.9 m/s by s = 741 where the golden keeps 33.7 -> 32.8): 262 vs 240 ticks. Cause: a wall
  contact the frozen Bike does not have at s = 726. Hypothesis (not verified here): the baked wall stands where the frozen lateral
  clamp stops the kart's centre (story 008 bake, `_barrier`), and the rebuilt Bike's body reaches it earlier at that corner.
- Depenetration is not the cause: 1 (Bike) and 2 (Cart) depenetrated ticks over the whole lap, 0 guard, 0 mover.

Nothing was tuned (owner instruction). Candidates for story 027 / 034: the wall offset of the bake at s 725-775 against the
rebuilt kart's body radius, and the impact speed loss there.

#### Diagnostics (criterion 3)

Depenetrated guard events (`gate/diagnostics.md`): Castle Circuit 3 ticks (Bike 1, Cart 2; 0 guard cause, 0 mover cause;
KartBody depenetrated_count 3), Dungeon Depths 0. Unusable wall faces: 0 on both tracks. Bot traces' finish spread (advisory,
not gating): golden Castle Circuit 3.050 s (7 of 12 finished), Dungeon Depths 2.367 s (7 of 12); rebuilt: not run (no rebuilt
bots before stories 054-055).

#### Frozen frame (adapter contract item 4)

track_s is the projection on the extractor's centre lines (branches mapped linearly onto [s_in, s_out] like the frozen
TrackModel); at every golden checkpoint and line crossing it matches the golden track_s within one tick of travel. Away from
the crossings it can differ by up to 4.1 m near the drawbridge entry and 1.3 m near s 747 (frozen road-choice hysteresis).

#### History

- `gate-run1-lap-column-bug/`: lap column and lap-time origin bug in the adapter; fixed.
- `gate-run2-no-injection/` (with its `gap-diagnosis.md`): the run before the owner's injection decision. Lap time failed on 3
  traces and sector splits on 4, nearly all from the missing start boost, spins and pads.

#### Gates (revise, 2026-12-05)

- Parse: the three scripts `ok` (`parse.txt`). `tools/core_greps.sh`: exit 0 (`core_greps.txt`).
- `tests/integration/parity/`: parity_harness_test 43/43; parity_gate_test 23/24, the one failure is
  `test_timing_gate_lap_time_sector_splits_top_speed_within_tolerance` (the sector 7 result above) (`gdunit-parity-integration.txt`).
- `tests/unit --continue`: exit 0 (`gdunit-unit.txt`).
- `tools/build_native.sh --check`: PASS (`build_check.txt`); `PORT=24690 tools/regression.sh regression3`: RESULT PASS 10/10
  (`regression3.txt`). `regression2/` is the pre-revise run; `regression/` (untracked) is discarded, the owner deletes it.
- Mutation pass (`mutants4/mutants.txt`): 21 of 21 killed, M14-M21 on the injection.
