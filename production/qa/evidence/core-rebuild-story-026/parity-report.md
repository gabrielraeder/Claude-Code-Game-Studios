# Story 026 parity report: the rebuilt kart against the golden traces

Run: `bash tools/parity/run_parity.sh production/qa/evidence/core-rebuild-story-026/gate new-kart` (2026-12-05, debug DLL,
Godot 4.8-beta3). Adapter `tests/integration/parity/new_kart_adapter.gd` (location: provisional own call, option (a), see
`tools/parity/README.md`). Pilot and tolerances unchanged (`trace_pilot.gd`, `parity_config.json`, sha1 in each meta.json).
Golden traces unchanged (story 001). Raw report: `gate/report.md`, `gate/report.json`; diagnostics: `gate/diagnostics.md`;
sector-by-sector diagnosis: `gap-diagnosis.md` (made by `gap_diagnosis.py` from the retained files).

**Verdict: the gate FAILS** (lap time on 3 traces, sector splits on all 4). Every count metric and top speed pass. The failures
come almost entirely from known harness gaps (i); one Castle Circuit sector (7, the secret-passage stretch) is attributed to the
rebuilt kart (iii) on the Bike and sits in the story 025 noise band (ii) on the Cart.

## Gate metrics (AC-P2 tolerances, owner decision D3)

| trace | lap_time (2%) | sector_splits (3%) | top_speed (1%) | drift_boosts (+-1) | takeoffs | landings | laps | stuck |
|---|---|---|---|---|---|---|---|---|
| castle_circuit_bike | 0.0402 FAIL | 0.2757 FAIL | 0.000108 PASS | 1 PASS | 0 PASS | 0 PASS | 0 PASS | 0 PASS |
| castle_circuit_cart | 0.0047 PASS | 0.3107 FAIL | 0.000106 PASS | 0 PASS | 0 PASS | 0 PASS | 0 PASS | 0 PASS |
| dungeon_depths_bike | 0.0548 FAIL | 0.2875 FAIL | 0.000100 PASS | 0 PASS | 0 PASS | 0 PASS | 0 PASS | 0 PASS |
| dungeon_depths_cart | 0.0531 FAIL | 0.2348 FAIL | 0.000061 PASS | 0 PASS | 0 PASS | 0 PASS | 0 PASS | 0 PASS |

Lap times (golden -> run): Castle Bike 43.983 -> 42.217 s; Castle Cart 42.267 -> 42.067 s (inside 41.42-43.11, but by
cancellation: see below); Dungeon Bike 38.600 -> 40.717 s; Dungeon Cart 38.317 -> 40.350 s. Top speed 33.70 / 35.10 m/s on
both sides. Drift boosts per tier: Castle Bike [12,1,0] -> [11,1,0], the others identical. Takeoffs/landings 1/1 on Castle, 0/0
on Dungeon, both sides. No stuck interval.

## Diagnosis

(i) Known harness gaps: RaceSim runs only what it has. Its start logic, hazard and pad wiring are stubs, so the rebuilt kart gets
- no start boost (golden: level 3, 1.98 s boost from the first racing tick): sector 1 is 23-31% slow on every trace (about
  1.0-1.3 s); the run reaches 50 m 0.9-1.2 s later;
- no spin (golden Castle Cart: one spin at 17.93 s for 1.10 s; Castle Bike: two spins at 16.47 s and 19.07 s, 1.25 s each): the
  run is 24-31% fast in the spin sectors (4-5);
- no boost pad (golden: Castle s=1099 (1.1 s), Dungeon s=310, 808, 1011 (0.8 s each); RaceSim never calls DriveState.take_pad):
  the sectors after each pad are 10-14% slow.

  Over the sectors none of these touch ("kart" class, `gap-diagnosis.md`), the lap time error is 0.0128 (Castle Bike), 0.0069
  (Castle Cart), 0.0050 (Dungeon Bike) and 0.0025 (Dungeon Cart): all inside the 2% lap tolerance. The Castle Cart whole-lap PASS
  is a cancellation (missing start boost and pad, about +1.6 s; no spin, about -1.75 s), not parity.

(ii) Story 025 known limit (frozen kart's own sector error 0.029046 with cues 1 tick early): kart-class sector errors at or below
tolerance + limit (0.059) are not attributed to the kart: Castle Cart sector 7 (0.0405) and Dungeon Bike sector 2 (0.0302).

(iii) The rebuilt kart: Castle Bike sector 7 (checkpoints 687 -> 802 m, the secret-passage stretch) is 9.2% slow (4.367 vs
4.000 s): 262 vs 240 ticks at the same mean speed (26.64 vs 26.84 m/s), so the run covers more ground there; the Cart loses speed
in the same sector (minimum 16.93 vs 21.38 m/s golden). The Cart's 4.1% there is consistent with the same cause. Not tuned
(out of scope); flagged for the owner at story 027.

## Diagnostics (criterion 3)

Depenetrated guard events (`gate/diagnostics.md`): Castle Circuit 2 ticks (1 per vehicle; 0 guard cause, 0 mover cause;
KartBody depenetrated_count 2), Dungeon Depths 0. Unusable wall faces: 0 on both tracks.

Bot traces' finish spread (advisory, not gating): golden Castle Circuit 3.050 s over the 7 of 12 karts that finished the lap,
Dungeon Depths 2.367 s (7 of 12). Rebuilt side: not run (no rebuilt bots before stories 054-055).

## Frozen frame (adapter contract item 4)

The adapter's track_s is the projection on the extractor's centre lines (branches mapped linearly onto [s_in, s_out], as the
frozen TrackModel does). At every golden checkpoint and line crossing it matches the golden track_s within one tick of travel
(`test_frozen_frame_projects_golden_rows_onto_golden_track_s`). Away from the crossings it can differ by up to 4.1 m near the
drawbridge branch entry (s 162-178) and 1.3 m near s 747: the frozen road choice keeps the current road with a switch margin,
the projection takes the nearest. No checkpoint lies in those stretches.

## History

`gate-run1-lap-column-bug/`: the first run wrote the `lap` column as completed laps and timed the lap from GO. The frozen
convention (checked on the golden traces) is lap 0 until the first line crossing, then 1, with lap times from that crossing.
Fixed in the adapter (`FrozenLapCounter`), then re-run; nothing else changed between the runs.

## Gates (2026-12-05)

- Parse: the three new scripts `ok` (`parse.txt`).
- `tools/core_greps.sh`: exit 0 (`core_greps.txt`), the story 068 debug-seam rule included.
- `tests/integration/parity/`: parity_harness_test 43/43 pass; parity_gate_test 16/17 pass, the one failure is
  `test_timing_gate_lap_time_sector_splits_top_speed_within_tolerance` (the measured gate failure above)
  (`gdunit-parity-integration.txt`).
- `tests/unit` (`--continue`, `gdunit-unit.txt`): every suite passes except `tests/unit/pipeline/import_checks_i1_i8_test.gd`
  (untracked work in progress of another story; this story touches no file it loads). A first run
  (`gdunit-unit-run1-aborted.txt`) aborted on another story's in-progress course test (native rebuild pending).
- `tools/build_native.sh --check`: PASS (`build_check.txt`); `PORT=24690 tools/regression.sh regression2`: RESULT PASS 10/10
  (`regression2.txt`). The first regression run (`regression/`, not committed) is discarded: native sources of another story were
  changing during it.
- Mutation pass (`mutants.py`, `mutants3/mutants.txt`): 13 of 13 mutants killed, each by a named test (`mutants1/`, `mutants2/`:
  earlier passes whose survivors M3, M8, M10 led to sharper tests).
