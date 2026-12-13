# Story 070 evidence: run-time ground probe on shared deck edges (PARTIAL: AC1 measured; AC2-AC4 open)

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

## AC3: not decided (depends on AC2). AC4 bench: OPEN (not run).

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
