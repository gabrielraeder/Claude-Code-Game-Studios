# Story 070 evidence: run-time ground probe on shared deck edges (AC1 and AC2 measured, AC4 baseline recorded; AC3 open: a driven tick changes, the fix waits for an ADR amendment proposal)

Story: `production/epics/core-rebuild/story-070-runtime-ground-probe-shared-edges.md`. Godot 4.8-beta3, dogworks_core debug DLL.
AC1 and AC4 changed no file under `src/` or `native/`. AC2 added the owner-approved read-only test seam
`RaceSim.debug_probe_rays(slot)` (scope change 2026-12-13; debug DLL only, see "Driven-tick exposure (AC2)"); it changes no
simulation output (same SIMHASH with and without the recorder; `tools/regression.sh` in `gates/regression.txt`).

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

## Driven-tick exposure (AC2)
**Result: yes, misses change driven ticks.** war_bike on the test track loses ground contact on a welded edge along the
route centre line, takes off with no ray hitting and falls through the deck to a respawn; on Castle Circuit war_bike's
single ray falls 5 to 12.7 cm through a welded deck edge to the floor plane below (the body's ground height changes, no
takeoff). armored_cart (probes at +/-0.75 m) and Dungeon Depths show no differing probe. AC3 applies (plan: the story's
report to the coordinator; no fix here).

**Seam** (owner scope change 2026-12-13): `KartBody::cast_rays` writes a `DebugRayRecord` (origin, dir, max_dist, t, raw hit,
the kart's valid flag, hit point per ray, and the tick of the casting step) under `#ifdef DEBUG_ENABLED` only; nothing in the
step reads it. `RaceSim.debug_probe_rays(slot) -> Dictionary` (bound with the other `debug_*` seams, debug DLL only, defined
outside every PER_TICK region) returns it with `fresh` = the record is from the body's current tick. Files:
`native/src/kart/kart_body.{h,cpp}`, `native/src/race/race_sim.{h,cpp}`.

**Recorder** `diff_rays` (`tools/probe_edge_sweep.gd`): per probe it casts the AC1 five-cast reference at the kart's exact
origin, dir, length and pose time, and compares the kart's OWN result (a hit with a usable surface). Kinds: MISS (AC1 rule:
no usable hit, or more than max_step_up 0.5 m below the reference), DIFF (both hit, the kart's more than `diff_eps` 0.01 m
below: ten times the 1 mm offset), RECAST (re-casting the recorded ray gives another raw result than the kart got: an inexact
origin). **RECAST = 0 in every run: the recorded origins reproduce the kart's own casts bit for bit.**

**Runner** `tests/integration/collision/ground_probe_drive_record.gd` (SceneTree script under tests/, because it names a
`debug_` seam). Per track: war_bike and armored_cart alone (1 slot), then a 12-slot race of each vehicle; every slot is
autopiloted by `tests/integration/race/race_autopilot.gd` (seed 70, unmirrored, launch stagger 30 ticks per slot after GO);
a run ends when every slot reaches lap 4 (3 laps after the start-line crossing) or 30 000 ticks. **Bots: RaceSim's bot hook
produces no driving until story 054, so the "12-kart bot race" is the 12-slot autopilot race.** Castle Circuit: package,
PROFILES castle_circuit. Test track: package, PROFILES test_track. **Dungeon Depths: no package (story 061) and no PROFILES
entry: built from the story-034 generator bake (`build/legacy_tracks/dungeon_depths.json`, `legacy_test_bake.gd` bake +
CourseBuilder) into a LoadedTrack and driven through RaceMain's own setup steps on test_track's gains.**
Runner script `drive/drive_run.sh` (inside the shared Godot lock): `drive-run1.txt`, `drive-run2.txt`: **byte-identical**
(`drive/cmp.txt`, sha256 dcb8f044...); `drive-norecord.txt` (`--record=0`, no recorder casts): its 12 SIMHASH lines (sha256
of every tick's snapshots) equal run 1's (`drive/simhash_cmp.txt`): the seam and the recorder do not change the simulation.
DLL CHECK PASS at the run (`drive/build_native_check.txt`; tree state `drive/head.txt`). HIT lines are capped at 100 per run
(counts complete). Note: `race_autopilot.gd` was being edited by story 051 in the shared tree during the runs (an optional
scripted line and speed cap, both off by default); run 1 and run 2 loaded different saves of it and are byte-identical.

| Track | vehicle, slots | ticks | all reached lap 4 | probes checked | MISS | DIFF | RECAST | respawns |
|---|---|---|---|---|---|---|---|---|
| castle_circuit | war_bike, 1 | 8 562 | yes | 16 764 | 0 | 0 | 0 | 0 |
| castle_circuit | war_bike, 12 | 9 049 | yes | 212 856 | 0 | **6** | 0 | 0 |
| castle_circuit | armored_cart, 1 | 8 462 | yes | 33 128 | 0 | 0 | 0 | 0 |
| castle_circuit | armored_cart, 12 | 8 948 | yes | 420 864 | 0 | 0 | 0 | 0 |
| dungeon_depths (bake) | war_bike, 1 | 8 155 | yes | 15 950 | 0 | 0 | 0 | 0 |
| dungeon_depths (bake) | war_bike, 12 | 8 644 | yes | 203 136 | 0 | 0 | 0 | 0 |
| dungeon_depths (bake) | armored_cart, 1 | 8 046 | yes | 31 464 | 0 | 0 | 0 | 0 |
| dungeon_depths (bake) | armored_cart, 12 | 8 535 | yes | 401 040 | 0 | 0 | 0 | 0 |
| test_track | war_bike, 1 | 3 851 | yes | 7 246 | **66** | 0 | 0 | **1** |
| test_track | war_bike, 12 | 5 552 | yes | 127 296 | **892** | 0 | 0 | **17** |
| test_track | armored_cart, 1 | 5 165 | yes | 19 940 | 0 | 0 | 0 | 0 |
| test_track | armored_cart, 12 | 5 610 | yes | 260 640 | 0 | 0 | 0 | 0 |

**First changed ticks** (race tick, slot, probe, kart's hit -> reference):
- test_track, war_bike alone: tick 1776, slot 0, probe 0, origin (-0.0000089, 0.5000001, 22.6078949): no hit -> deck at
  0.00000 (a probe's contact; probe 1 still hits, flat deck, so the body height is unchanged). **First takeoff: tick 2038,
  slot 0, probes 0 and 1, origins (-0.0000039, 0.5000001, -86.3837738) and (-0.0000013, 0.5000001, -84.9337769): both no hit
  -> deck 0.00000; ray_hits 0, grounded 1 -> 0 (GDD E-13 takeoff on no hit).** The rays keep missing as the kart sinks
  (origin y 0.494, 0.483 ... 0.250 on ticks 2039-2047): it falls through the deck. **Respawn: tick 2124** (count 1, 74 ticks
  after the last miss, 2050).
- test_track, 12 war_bikes: first changed tick 426, slot 1, probe 0, (-0.0000028, 0.5000001, -68.6243210): no hit -> 0.00000.
  First takeoff tick 2038, slot 0 (as above). 17 respawns, every one 74 ticks after that slot's last miss; 10 of 12 slots
  fell at least once (slots 8 and 9 never did).
- castle_circuit, 12 war_bikes: first changed tick 601, slot 11, probe 1, origin (-18.8651142, 0.5000091, 0.0149206) on the
  start straight (lap 0): -0.05015 (floor) -> -0.00015 (deck), a 0.05 m lower ground height; no takeoff (probe 0 hit, gap
  within air_takeoff_gap), no respawn. Largest: tick 3171, slot 4, probe 1, (-0.7331417, 0.5777220, -0.0000422):
  -0.04248 -> 0.08464 (0.127 m). The 6 DIFFs sit on two edges (z = 0.015 near x = -18.9 and -27.3, z = 0 near x = -0.73).

**Where** (`drive/diag-*.txt`, scratch tool `drive/diag_edge.gd.txt` run by `drive/diag_run.sh`; classify at t = 0 and dir
straight down): test_track's misses lie on the welded edge x = 0 between ground triangles 700 / 1431 and 624 / 1355 (both
vertices shared bit for bit), i.e. the test track's centre line, where the autopilot keeps war_bike's x = 0 probes. A
5 um-step scan across the edge at each origin misses over 4-5 points (about 20 um wide) and along it over the whole
+/-100 um scanned: a band along the edge, not an isolated float32 point. Castle: welded deck edge z = 0.015 between
triangles 47157 / 47158 (and 47206 / 47214); the single ray passes it and hits triangle 59187, a ground plane at y = -0.05
under the course; the band there is about 100 um wide (20 of 41 points at 5 um). armored_cart's probes (+/-0.75 m) do not
follow these edges. The AC1 sweep's fixed positions did not land in these bands (it found 0 welded-edge misses on both
tracks): it understated the run-time exposure for x = 0 probes. Observations, not verdicts; the cause inside Jolt is not
verified.

**Tests** (`tests/unit/race/race_sim_probe_rays_test.gd`, 4 cases): tick-0 origins equal the placed pose's probe origins
(within 0.01 m), every ray hits the plane; driving both vehicles on flat and 10-degree ground for 90 ticks, `diff_rays`
re-casts every recorded ray to the same result (no MISS/DIFF/RECAST) and the slope tilts dir; a FROZEN step leaves the
record stale (`fresh` false); an out-of-range slot gives {}. `tests/unit/collision/ground_probe_edge_miss_test.gd` +2 cases:
`diff_rays` reports a planted kart miss at its tick, slot and probe (MISS and RECAST); a no-usable-surface hit is a MISS and a
0.1 m low hit a DIFF.

**Mutants** (`mutation/`): M2 (`m2_diff.txt`): `diff_rays` reads the re-cast instead of the kart's own result. M3
(`m3_diff.txt`, native, rebuilt): the record stores the probe point (probe_lift dropped) as the origin.
- M2 killed: test_ray_recorder_reports_the_kart_miss_at_its_tick_slot_and_probe and
  test_ray_recorder_counts_a_usable_surface_only_and_a_low_hit_as_diff FAIL (`m2_run.txt`, exit 100); restored, cmp IDENTICAL
  (`m2_restore.txt`).
- M3 killed: test_probe_rays_are_the_placed_pose_probe_origins_on_the_first_tick and
  test_recast_from_the_recorded_rays_reproduces_every_kart_hit_while_driving FAIL (`m3_run.txt`, exit 100); restored, cmp
  IDENTICAL (`m3_restore.txt`), rebuilt (build exit 0, CHECK PASS).
- Both suites pass on the restored files and the rebuilt DLL: 4/0 and 10/0 (`m23_restored_run.txt`).

## AC3: applies (a driven tick changes); not fixed here
The fix needs an ADR amendment proposal first (coordinator). The plan is in the story agent's report to the coordinator:
the fix family of I16 in `KartBody::cast_rays` (ADR-0003 s5), cast only after a static miss or a low hit, keeping
`cast_ground` (ADR-0002), the oracle and CourseBuilder unchanged. Until then the war_bike falls through the test track's
centre-line edge under the autopilot.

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

## Gates of the AC1 part (superseded by the AC2 run below; `gates/`, re-run 2026-12-13 04:38-04:52 by the coordinator at HEAD 25dd457b in `gates/head.txt`)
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

## Gates (AC2 run, 2026-12-13 13:59-14:36, `gates/`)
One lock hold (`scratchpad/s070/ac2/gates.sh`, after the mutants, on the rebuilt DLL), at HEAD 1a7c4a8d with this story's
uncommitted AC2 files and story 051's uncommitted test edits in the shared tree (`gates/head.txt`):
- parse (the 4 changed or new .gd files): exit 0. build_native --check: CHECK PASS, exit 0. core_greps: exit 0 (the debug_
  seam rule now covers `debug_probe_rays`: no name in src/ or tools/). native_exit_safety: exit 0.
- integration collision 23/0, kart 9/0, course 56/0, race 61 (55 run, 6 skipped), every suite exit 0.
- unit, first run: 1658 cases, 1 failure (`gates/unit_first_run.txt`): race_sim_factory_test
  test_every_bound_method_has_an_unbuilt_refusal_case: the new bound `debug_probe_rays` had no unbuilt refusal case. Added
  `["debug_probe_rays", [0]]` to its UNBUILT_CASES and re-ran in a second lock hold (`scratchpad/s070/ac2/gates2.sh`,
  14:34-14:36): parse exit 0, build_native --check exit 0, core_greps exit 0, unit **1659/0, exit 0** (`gates/unit.txt`,
  `*_rerun.txt`, `head_rerun.txt`). unit*.txt are trimmed under 1 MB (first 60 lines, every result line and statistics,
  last 80 lines). The integration and regression runs were not repeated for that one-line test-list change.
- Golden hash 49451054b9eb8ce1e683984bdd8916f4ef2b5f54fb8022c187bc5cf16ee39226 unchanged:
  race_sim_drive_wiring_test test_scripted_run_matches_the_golden_hash_of_this_machine PASSED in both unit runs.
- `PORT=24690 tools/regression.sh` (`gates/regression.txt`): 10 PASS, trace capture (6 runs) PASS, **trace compare vs golden
  PASS** (the story-001 golden traces); the one FAIL is the expected Castle `track_check_mesh` mesh.slope route main
  sample 767 (exit 1). RESULT FAIL on that check only.

## Stamp note (coordinator, 2026-12-13)

Commit 4adf674e captured story 051 mutant C2 (one line in `native/src/race/race_sim.cpp`, the wrapped-respawn refusal flag) from the shared tree while that mutant was applied; the working tree and the built DLL were the restored, correct code throughout the gate and drive runs. Commit 92f58728 put the line back in HEAD, and `stamp.txt` was re-hashed at that commit.
