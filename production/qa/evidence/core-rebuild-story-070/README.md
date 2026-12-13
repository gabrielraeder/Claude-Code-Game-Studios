# Story 070 evidence: run-time ground probe on shared deck edges (PARTIAL: AC1 measured, AC4 baseline recorded; AC2-AC3 open)

Story: `production/epics/core-rebuild/story-070-runtime-ground-probe-shared-edges.md`. Godot 4.8-beta3, dogworks_core debug DLL.
No file under `src/` or `native/` changed: the simulation is unchanged, so `tools/regression.sh` was not run for this part
(golden hash 49451054b9eb8ce1e683984bdd8916f4ef2b5f54fb8022c187bc5cf16ee39226 untouched).

## AC1: deterministic sweep (measured)
Tool `tools/probe_edge_sweep.gd`: single `cast_ground` exactly as `KartBody::cast_rays` (origin `probe_lift` 0.5 m above each
probe point along up, dir -up, 0.5 + 0.45 + 0.3 = 1.25 m long), war_bike (2 probes) and armored_cart (4), heading along the
route, up = +Y, laterals -3, -1.5, 0, +1.5, +3 m, 2 points per route span. Reference: highest of five casts, offset
`i16_cast_offset_m` = 0.001 m (+x, -x, +z, -z). Miss: reference finds ground, single gets no hit or a hit > max_step_up
(0.5 m) below it. Output `sweep/sweep-run1.txt`; run 2 byte-identical (`sweep/cmp.txt`).

| Track (source) | routes / samples / ground tris | casts | no ground | misses | miss rate | welded-edge misses |
|---|---|---|---|---|---|---|
| castle_circuit (package) | 4 / 1423 / 60147 | 85 200 | 3 247 | 4 | 4.88e-5 | 0 |
| dungeon_depths (story-034 generator bake) | 5 / 2688 / 59687 | 161 040 | 2 335 | 1 | 6.30e-6 | 0 |
| test_track (package) | 1 / 684 / 1442 | 40 980 | 0 | 0 | 0 | 0 |

All 5 misses lie over ONE ground triangle (no shared edge under them, `edge=none`), so no EDGE_GRID was run on the swept
positions. Worst (all are no-hit): Castle route 1 sample 410, armored_cart probe 1, origin (125.9387817, 6.5109701, 167.0123596),
reference 6.51096, triangle 18009. Two Castle misses (route 1 samples 758 and 767, lateral +-3 m, the story 069 D9/D10
stretch) have the reference hit 1.25 m resp. 0.00001 m below the origin: the ray's end and the ray's start sit on the
surface (a sweep placement artifact of the fixed lateral offset on a slope, not an edge miss). Observation, not a verdict.

Known Castle point (main sample 971, (-20.1523933, 5.8073907, 77.9405746)):
- builder cast (2 m up, 12 m long): single -0.05000 (floor below), reference 5.80745: MISS reproduced; 41 x 41 ulp grid: 4 of 1681 miss (story 042: 4 of 1681).
- kart cast (0.5 m up, 1.25 m long), both vehicles: single 5.80739 = deck, not a miss; 41 x 41 ulp grid: 1 of 1681 miss.
So the kart's own ray geometry also has an isolated miss point next to this welded edge (1 in 1681 float32 points).

## AC2 driven-tick exposure: OPEN (not run)
Recorder `diff_probes` is built and unit-tested (planted miss at tick/slot/probe; clean drive 0). The drives are not run:
reproducing the kart's exact cast origins needs the position after the wall phase and the pre-smoothing pose, which no
binding exposes (post-tick state differs by the ride spring and up smoothing). See the story's handover.
Dungeon Depths has no package (story 061), so RaceMain cannot drive it.

## AC3: not decided (depends on AC2).

## Probe budget baseline (AC4)
No fix (AC2 and AC3 open): this is today's single-ray `cast_ground` cost, the "before" figure. If AC3 applies a fix, the
same bench is re-run on the fixed DLL for the "after" figure.

Bench `bench/bench_probe_budget.gd.txt` (scratch bench, run from the scratchpad as story 050 did; runner `bench/bench_run.sh`,
inside the shared Godot lock). Method of `tools/bench_race_stage7.gd`: a running tree, one `RaceMain.run_tick` per physics
frame; 12 slots, all ROLE_LOCAL driven by the story 051 autopilot (`tests/integration/race/race_autopilot.gd`), seed 51,
armored_cart (4 ground probes per kart, 48 single-ray casts per tick), unmirrored; 120 ticks after GO untimed, then 3 600
timed ticks. Native timers only: stage 3 = `stage_usec()[STAGE_STEP_BODIES]`; collision = `collision_usec()` (every
CollisionQuery call of step_bodies: the ground casts and the wall sweeps; the ground-cast part alone is not separable
without native instrumentation); physics = stage 3 - collision (also holds the CourseProgress update: an upper bound).
Percentiles are nearest rank (the rule of `Sweep.percentile`, on floats).

Machine `Desktop-kabum`, AMD Ryzen 7 7800X3D (the architecture.md reference machine), Windows, headless, Godot 4.8-beta3,
**debug DLL** (`dll_target=debug`), sha256 `2e646b05e858f5ae35906bc33cd813c8987ce9718e79fcae829c9cf63fcb3790`, build hash
(fh) `b15c54ce9220a966c2c3c9af6888f7e691c047d430549a348d825a4bc2fd49a1`, sh `69fea17d...`; `tools/build_native.sh --check`
CHECK PASS, exit 0, at HEAD 90153d20 (`bench/build_native_check.txt`, `bench/dll_sha256.txt`, `bench/machine.txt`).

| Run (separate process) | stage 3 p95 / p99 / max (us) | collision p95 / p99 / max (us) | stage 3 - collision p95 / p99 / max (us) | 8-stage sum p95 (us) |
|---|---|---|---|---|
| test_track run 1 | 102.2 / 123.6 / 4 731.9 | 83.0 / 101.3 / 4 707.9 | 19.2 / 24.3 / 147.1 | 119.5 |
| test_track run 2 | 96.8 / 120.1 / 7 732.2 | 78.8 / 96.9 / 7 703.7 | 18.1 / 23.1 / 435.7 | 111.8 |
| test_track run 3 | 125.8 / 585.8 / 9 284.3 | 101.6 / 479.9 / 9 245.7 | 22.2 / 41.9 / 5 785.3 | 147.7 |
| castle_circuit run 1 | 99.1 / 158.0 / 5 239.3 | 84.6 / 121.1 / 5 067.4 | 15.5 / 23.9 / 622.4 | 110.1 |

Medians (test_track): stage 3 56-78 us, collision 48-65 us. Drive: grounded fraction 0.998 (test_track), 0.989 (Castle),
mean speed 24.7 / 25.7 m/s; the three test_track runs drive identical ticks (same DRIVE line).

**Budget (architecture.md Performance Budgets, p95 per tick):** collision <= 300 us: worst run 101.6 us, PASS (3 of 3,
and Castle). Kart physics <= 300 us: worst stage 3 - collision 22.2 us, PASS. Stage 3 (collision + physics rows,
<= 600 us): worst 125.8 us, PASS.

Observations, not verdicts:
- The collision share is about 80-85% of stage 3 at p95 (the 48 ground casts plus the wall sweeps).
- The multi-ms maxima fall on different ticks in each run (1615, 3812, 440) although the three runs drive the same
  ticks, so they are not a place on the track; run 3 is also the noisiest at p99. The PC is shared with other agents'
  work; a debug DLL is an upper bound (no release export templates for 4.8-beta3).
- The per-tick CSVs (`bench/*.csv`) are gitignored (`.gitignore` line 178); they stay on the local disk only.

## Tests
- `tests/unit/collision/ground_probe_edge_miss_test.gd` (8 cases): flat single-triangle 0 misses; planted miss found at its origin; two sweeps identical; classify NO_GROUND/AGREE; recorder planted tick/slot/probe; recorder clean 0; quantile; ulp steps.
- `tests/integration/collision/ground_probe_edge_miss_castle_test.gd`: the known sample 971 builder cast is a MISS, reference reads the deck at 5.80739.

## Mutation
M1 (`mutation/`): classify drops `is_nan(single) or` (a no-hit single is no longer a miss). Killed: test_sweep_finds_a_planted_miss_at_its_origin, test_two_sweeps_give_identical_reports and test_driven_recorder_reports_the_planted_tick_slot_and_probe FAIL (m1_run.txt; its other failure is the stale-DLL guard);
restored, cmp IDENTICAL, re-run passes (`m0_restored_run.txt`).

## Gates (`gates/`, re-run 2026-12-13 04:38-04:52 by the coordinator at HEAD 25dd457b in `gates/head.txt`)
The first gate run (03:3x) was invalid: story 050's unbuilt native edits were in the tree, so the stale-DLL guard failed in
every suite. Those edits were built and committed (83af7b0d) and the gates below were re-run on the rebuilt DLL
(`scratchpad/s070/gates2.sh`, inside the shared Godot lock). The tool and tests of this story are unchanged since b6359668.
- parse: exit 0 (3 files, first run; files unchanged). build_native --check: exit 0. core_greps: exit 0. native_exit_safety: exit 0.
- integration collision 23/0, kart 9/0, course 56/0, race 61 (55 run, 6 skipped: the OPEN cases of
  `castle_laps_respawn_test.gd`, story 051's); unit 1652/0. Every suite exit 0.
- unit.txt is trimmed to stay under 1 MB: first 60 lines, every test result line and suite statistics, last 80 lines
  (full copy kept outside the repo).
- Mutation M1 (above) ran in the first run: its kills are real (three named cases fail on the classify change); its
  extra failure there was the stale-DLL guard.
- regression.sh: not run (no src/ or native/ change in this story).
