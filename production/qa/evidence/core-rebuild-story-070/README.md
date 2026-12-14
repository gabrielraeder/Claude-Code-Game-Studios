# Story 070 evidence: run-time ground probe on shared deck edges (AC1 and AC2 measured; AC3 fixed under ADR-0003 v7, the ground-ray retry; AC4 before and after recorded)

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

## AC3: fixed (ADR-0003 v7 section 5, "Retry on a miss"; proposal `docs/architecture/proposals/adr-0003-s5-ground-ray-retry.md`, Accepted)
**Rule as built** (`native/src/kart/kart_body.cpp`, `KartBody::cast_rays` and the new `retry_ground_ray`): a probe whose first
ray gives no usable hit (no hit, or a SURFACE_NONE hit) casts four more `cast_ground` rays, same dir, length and pose time, from
the origin offset by `KartPhysicsConfig.ground_ray_retry_offset_m` (0.001 m) along the pose basis' +right (column 0), -right,
+forward (-column 2), -forward, in that order; the highest usable hit along up is kept (strict greater: a tie keeps the earlier
offset); none usable leaves the probe without contact, as before. A first ray that hits is never retried (no extra casts).
Per tick: no allocation (one scratch `Ref<GroundHit> retry_hit`, built with `hits` and swapped by Ref copy), no state beyond the
body. `cast_ground`, the oracle and CourseBuilder are unchanged. The retry casts are inside the same `CollisionStamp` timer.
Config: `ground_ray_retry_offset_m = 0.001` in `src/core/kart/kart_physics_config.gd` (export, doc comment, `pack_native`
key, `layout_error` finite and > 0) and `assets/data/core/kart_physics.tres`; native `KartConfigParams` + `parse_config`
(known key, FLOAT type, finite and > 0). `CONFIG_SCHEMA_VERSION` stays 1. `GROUND_RETRY_CASTS = 4` is listed in
`tools/core_greps_kart_consts.txt`. Debug seam: `DebugRayRecord` gains `retried[]` and `used[]` (the hit point the kart uses);
`RaceSim.debug_probe_rays` returns them as "retried" and "used"; `tools/probe_edge_sweep.gd` `diff_rays` reads "used" for the
kart's own height when present (a pre-v7 record falls back to the first ray's point).

**Reproduction** (`ac3/repro.gd.txt`, `ac3/repro_result.txt`): the known origin (-0.0000089, 0.5000001, 22.6078949) and the two
other recorded origins miss on the package and on ALL 1442 ground faces built in code; triangles 700/1431 and 624/1355 alone,
and the same four plus two triangles at the package's AABB corners, do NOT miss (the miss depends on more of the mesh, as in
story 007). A removal search (`ac3/ddmin.gd.txt`, `ac3/ddmin_result.txt`, 105 builds) kept 13 triangles (448, 700, 706, 707,
711, 713, 714, 716, 717, 718, 719, 720, 1431) under which the single ray still misses at the known origin and at war_bike's
two probe origins at x = -10 um, z = 25.4 -0.7 / +0.75 (y 0.5 and 0.48). Those 13 float32 triangles are the code-built
fixture of the unit test (no file I/O).

**Test** `tests/unit/kart/kart_body_ground_ray_retry_test.gd` (7 cases): the fixture's single ray misses and 1 mm right hits
(precondition; `cast_ground` is unchanged so it passes before and after); war_bike standing on the welded edge for 30 ticks
keeps 2 of 2 probes and stays grounded, its first rays miss and the kart uses y = 0; a ray that hits is not retried (flat
ground); on a 0.4 mm gap fixture: a level tie across the heading goes to +right, a 2 cm higher -right beats +right, a level
tie along the heading goes to +forward, a higher -forward beats +forward.
- **FAIL before** (unfixed DLL, CHECK PASS, `ac3/fail_before_*.txt`): 7 cases, 196 failures, exit 100; the war_bike case
  "tick 0: 0 of 2 probes have ground", "airborne" on every tick (case 1 failed there only on an exact 0.0 compare of the hit
  height, since changed to a 1e-5 tolerance).
- **PASS after** (`ac3/pass_after_run.txt`): 7/0. tests/unit/kart 277/0, race_sim_probe_rays 4/0, ground_probe_edge_miss
  10/0 in the same lock hold.

**Mutants** (`mutation/ac3_*`, each in its own lock hold, kart_body.cpp restored from the fixed copy, `cmp` IDENTICAL and
rebuilt CHECK PASS before the lock was released; `ac3/pipeline.sh`, `ac3/pipeline_status.txt`):
- ac3_ma, the retry dropped (`if (false && !hit_valid[i])`): KILLED, 5 cases fail (war_bike on the edge, all four gap cases), exit 100.
- ac3_mb, tie to the last (`height >= best`): KILLED by test_retry_tie_across_the_heading_goes_to_plus_right (2 failures).
  The along-heading tie case survives it: the +forward and -forward hit heights are not bit-equal there (float32 hit
  points). **Corrected in round 2:** that case does not read the forward axis sign either: it survives the forward-sign
  mutant r2_md too, so it reads only which side's float32 hit is higher (the -Z one). It is renamed
  `test_retry_along_the_heading_on_a_level_gap_across_it_uses_the_minus_z_hit`; the genuine along-heading tie is the new
  round-2 case below.
- ac3_mc, first usable retry kept (`if (!found)`): KILLED by both "highest" cases (6 failures).
- Restored: 7/0 (`mutation/ac3_restored_run.txt`).

**Drive after** (same runner and arguments as AC2, `drive/drive-after-run1.txt`, run 2 byte-identical `drive/cmp-after.txt`
sha256 798d51c1..., SIMHASH lines equal with `--record=0` `drive/simhash_cmp-after.txt`, CHECK PASS `drive/build_native_check-after.txt`):

| Track | vehicle, slots | ticks before -> after | MISS before -> after | DIFF | respawns before -> after |
|---|---|---|---|---|---|
| test_track | war_bike, 1 | 3 851 -> 5 160 | 66 -> **0** | 0 | 1 -> **0** |
| test_track | war_bike, 12 | 5 552 -> 5 602 | 892 -> **0** | 0 | 17 -> **0** |
| castle_circuit | war_bike, 12 | 9 049 -> 9 049 | 0 -> 0 | 6 -> 6 | 0 -> 0 |
| every other row (castle 1 bike, both carts; dungeon_depths all four; test_track both carts) | | unchanged | 0 -> 0 | 0 | 0 -> 0 |

(test_track war_bike solo now takes 5 160 ticks to lap 4: before, the run included a fall and a respawn; "ticks" is when
every slot reached lap 4.) Castle's 6 DIFFs are the same low hits through the deck edge onto the floor plane at y = -0.05 (a
first ray that hits is not retried, by the ADR); they stay a content issue (TD-051 Castle floor plane).

**Determinism and golden:** the drive's two runs are byte-identical (12 SIMHASH lines each); `race_sim_drive_wiring_test`
test_scripted_run_matches_the_golden_hash_of_this_machine PASSED (golden 49451054b9eb8ce1e683984bdd8916f4ef2b5f54fb8022c187bc5cf16ee39226
unchanged); `tools/regression.sh` trace capture (6 runs) PASS and **trace compare vs golden PASS**: no pinned trace moved.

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

### AC4 after (fixed DLL)
Same harness (`bench/bench_probe_budget_after.gd.txt` = the baseline bench plus a `--vehicle=` argument, default
armored_cart as before), same machine (Ryzen 7 7800X3D, Windows, headless), **debug DLL**, sha256
`79f7c13b35554f692194aa8f02183cddc406527196e1ce08fa73b7e5538dbacd`, fh `cf3dad7e3447fc0e2a9e59a79454adab5a34b821fe18a58f1eb029cec9454def`,
CHECK PASS (`bench/dll_sha256-after.txt`, `bench/build_native_check-after.txt`). 3 600 timed ticks per run.

| Run | stage 3 p95 (us) | collision p95 (us) | stage 3 - collision p95 (us) | before: collision / stage 3 - collision p95 |
|---|---|---|---|---|
| test_track armored_cart x12, run 1 | 59.4 | 50.0 | 10.2 | 83.0 / 19.2 |
| test_track armored_cart x12, run 2 | 61.2 | 51.0 | 10.2 | 78.8 / 18.1 |
| test_track armored_cart x12, run 3 | 59.6 | 50.4 | 10.3 | 101.6 / 22.2 |
| castle_circuit armored_cart x12 | 69.9 | 61.0 | 10.5 | 84.6 / 15.5 |
| test_track **war_bike** x12, run 1 | 47.3 | 39.3 | 9.1 | (no before run) |
| test_track **war_bike** x12, run 2 | 47.5 | 39.6 | 8.9 | (no before run) |

**Budget:** collision <= 300 us p95: worst after 61.0 us, PASS; stage 3 - collision <= 300 us: worst 10.5 us, PASS.
Observations, not verdicts: the after runs are lower than the baseline on the same drive (same DRIVE line, grounded 0.998)
although the armored_cart drive casts no retry there (its probes never missed): the difference is machine load (the
baseline ran while other agents worked; these ran with no other Godot process), not the fix. The war_bike case is the
one that used to miss on the x = 0 edge (grounded fraction 1.000 now); it was not run on the unfixed DLL, so its before
column is empty. The bench does not count retries; with 2 probes per kart its collision share is lower than the cart's 4.
A "jump-heavy" case in the strict sense (long airborne stretches) does not exist on test_track: the autopilot keeps war_bike
grounded; the retry cost while airborne is bounded by 5 casts per probe per tick.

## AC3 and AC4 review round 2 (2026-12-14, `r2/`, `gates_r2/`)
Tests and evidence only: no simulation, validation, schema or ADR change; no native file changed (every native mutant
and the temporary "before" build were applied, built, run, restored and rebuilt inside one godot.lock hold each, then
`cmp` IDENTICAL and `build_native.sh --check` CHECK PASS: `r2/mutation/*_restore.txt`, `r2/bench/before_restore.txt`;
pipeline `r2/stepB.sh.txt`).

**New cases** (`tests/unit/kart/kart_body_ground_ray_retry_test.gd` now 10 cases, `kart_types_and_pack_native_test.gd` 11):
- LP3 `test_retry_offset_zero_negative_nan_and_infinite_are_refused_by_gdscript_and_native`: 0, -0.001, NaN, +inf and -inf
  are refused by `KartPhysicsConfig.layout_error()` and by native `parse_config` (through `KartDataCheck.validate_config`,
  the entry the existing config cases use), each naming the key; the defaults pass both.
- LP1/QL3 `test_a_first_ray_on_a_surface_none_face_is_retried_onto_the_road`: a 0.4 mm SURFACE_NONE strip between two
  road quads (`strip_ground`); the first rays hit the strip (hit 1), are retried (retried 1), the kart uses a road hit 1 mm
  to a side, 2 of 2 probes, surface ROAD.
- LP1/QL3 `test_a_retry_hit_on_a_surface_none_face_is_not_used`: the 0.4 mm gap with the +right side SURFACE_NONE and 2 cm
  higher (`gap_ground_ids`): usable, it would win by height and by order; the kart uses the -right road hit at y = 0.
  Both surface fixtures build the query with `CollisionQuery.create(pack_native())` (no id check, which refuses -1), the
  way `kart_body_ground_test.gd` test_a_surface_none_hit_counts_as_a_miss does. The existing fixtures are all ROAD_ID.
- QL1 `test_retry_tie_along_the_heading_goes_to_plus_forward` (new; the old case of that name is renamed, see above):
  war_bike heading +X on the level gap along z (`gap_ground(true, 0.0)`), probe 0 in the gap; precondition asserted in the
  case: the +X and -X `cast_ground` hit heights at the record's origin are bit-equal (it holds); the tie goes to +forward.

**Mutants** (each killed; `r2/mutation/<name>_diff.txt`, `_run.txt`, `_restore.txt`; restored runs 10/0 and 11/0 in
`r2_restored_*_run.txt`):

| Mutant | Change | Result |
|---|---|---|
| r2_cfg_gd | `layout_error`: `> 0.0` dropped (is_finite only) | KILLED: the LP3 case (2 failures: 0 and -0.001) |
| r2_cfg_native | `parse_config`: `> 0.0` dropped (isfinite only) | KILLED: the LP3 case (2 failures) |
| r2_sn_first | first ray: `hit_valid = hit` (SURFACE_NONE filter dropped) | KILLED: test_a_first_ray_on_a_surface_none_face_is_retried_onto_the_road |
| r2_sn_retry | retry: `if (!hit)` (SURFACE_NONE filter dropped) | KILLED: test_a_retry_hit_on_a_surface_none_face_is_not_used |
| r2_md | `forward = +column(2)` | KILLED: the new along-heading tie only (the renamed old case survives) |
| r2_mb | tie to the last, `height >= best` | KILLED: both tie cases (across and the new along) |
| r2_always (QL2) | `if (true)` around the retry call | KILLED: test_a_ray_that_hits_is_not_retried (its `used == points` check; the `retried` flag is written before the call, so it stays 0 under this mutant) |

**Retry count and probe budget** (QL4/LP5). Harness `r2/bench/bench_probe_budget_r2.gd.txt` = the AC4 after bench plus a
RETRY line (per timed tick, every slot's `RaceSim.debug_probe_rays` record, read outside the native timers: "retried" =
probe-ticks whose first ray had no usable hit) and `--airborne=H` (every slot placed H m above its end-of-warm-up pose
before every tick, so every ray misses and every probe pays 1 + 4 casts). test_track, 12 x war_bike, seed 51, debug DLL,
Ryzen 7 7800X3D, Windows, headless; other agents' Godot runs were queued on the same lock but their editors/CPU load were
not controlled, so each case ran 3 times.

| Case | DLL (sha256, fh) | ticks | stage 3 p95 (us) runs 1/2/3 | collision p95 (us) runs 1/2/3 | probe-ticks | retried (resolved) | grounded |
|---|---|---|---|---|---|---|---|
| (a) after, fixed | 82c8d101..., fh cf3dad7e... | 3 600 | 67.9 / 65.2 / 97.5 | 54.1 / 53.2 / 75.8 | 86 400 | 194 (194), 776 retry casts | 1.000 |
| (b) before, retry dropped (ac3_ma) | b75e5b8e..., fh 006c7036... | 3 600 | 68.7 / 79.9 / 87.3 | 56.1 / 63.6 / 68.1 | 86 286 | 322 misses, none retried | 0.995 |
| (c) airborne 2 m, fixed | 82c8d101..., fh cf3dad7e... | 600 | 164.3 / 60.9 / 49.8 | 107.4 / 45.4 / 37.3 | 14 400 | 14 400 (0), 57 600 retry casts | 0.000 |

(Full hashes: `r2/bench/dll_sha256-after-r2.txt`, `dll_sha256-before-ma.txt`; both CHECK PASS at bench time, the before
one against the tree with the mutant applied, `before_ma_diff.txt`. The after DLL's file hash fh cf3dad7e... equals the
round-1 after bench; its sha256 differs from round 1's 79f7c13b... because the DLL was rebuilt by the mutant restores; the
sources are the same.) The RETRY counts are identical in all three runs of each case (deterministic); the p95 spread is
machine load (run 3 of (a) has a 21 ms max tick, run 1 of (c) a p99 of 1.06 ms).

**Budget:** collision <= 300 us p95: worst of all nine runs 107.4 us (airborne run 1), PASS; stage 3 <= 600 us p95 (the
collision + physics rows): worst 164.3 us, PASS. Observations, not verdicts: with retries 0.22 % of probe-ticks in the
driven race, (a) and (b) are within run-to-run noise of each other; (b) has 114 fewer probe-ticks because 57 slot-ticks
were spent frozen in a fall or respawn (no rays cast, `stale_slot_records=57`). The forced-airborne case pays 5 casts on
every probe every tick and its quiet runs (2, 3) are lower than the driven race: a ray 2 m above a flat track misses
Jolt's broadphase cheaply, and no wall sweeps run while held still. It is a bound on the retry's cast count, not on the
cost of a miss beside geometry; a miss beside a welded edge costs 4 near-geometry casts, and the driven runs above include
194 of those.

**Coverage note:** `ac3/pass_after_run.txt` is the suite-level run in the AC3 fix's lock hold (retry suite 7/0, tests/unit/kart
277/0, race_sim_probe_rays 4/0, ground_probe_edge_miss 10/0); `gates_ac3/` is the full gate (unit 1666/0, integration
collision, kart, course and race). Neither contains the round-2 cases; `r2/mutation/r2_restored_*_run.txt` and `gates_r2/`
do.

**Gates round 2** (`gates_r2/`, one lock hold, `scratchpad/s070/r2/stepC.sh`; other agents' uncommitted work (stories 053
items and 054 bots: `src/ai/`, `src/gameplay/`, `src/networking/`, `tests/unit/ai/`, `tests/unit/items/`, `tools/core_greps.sh`)
was in the shared tree during the gates, recorded in `gates_r2/head_and_status.txt` and `status_after.txt`):
2026-12-14 04:00:52-04:32:41, HEAD a291e6e0 (the tree also held uncommitted edits of another agent's tech-debt work under
`tests/integration/pipeline/`, `tests/integration/race/`, `tests/unit/kart/kart_contact_local_test.gd`,
`tests/unit/pipeline/`, `tools/track_build.sh`, `tools/track_load_check.gd`; listed in `head_and_status.txt`).
- parse (the 2 changed .gd files) exit 0; build_native --check CHECK PASS exit 0; core_greps PASS exit 0;
  native_exit_safety PASS exit 0.
- integration collision 23/0, kart 9/0, exit 0 each.
- unit **1697/0, exit 0** (`unit.txt`, trimmed under 1 MB: first 60 lines, every result line and statistics, last 80
  lines); race_sim_drive_wiring_test test_scripted_run_matches_the_golden_hash_of_this_machine PASSED (golden
  49451054b9eb8ce1e683984bdd8916f4ef2b5f54fb8022c187bc5cf16ee39226 unchanged).
- `PORT=24690 tools/regression.sh` (`regression.txt`): every check PASS including trace capture and **trace compare vs
  golden**; the sole FAIL is the expected `track_check_mesh castle_circuit` mesh.slope route main sample 767 (exit 1).

## Tests
- `tests/unit/collision/ground_probe_edge_miss_test.gd` (10 cases: the 8 AC1 cases below and 2 AC2 `diff_rays` cases): flat single-triangle 0 misses; planted miss found at its origin; two sweeps identical; classify NO_GROUND/AGREE; recorder planted tick/slot/probe; recorder clean 0; quantile; ulp steps.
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

## Gates (AC3 run, 2026-12-13 16:53-17:27, `gates_ac3/`, one lock hold at the end of `ac3/pipeline.sh`, fixed DLL)
- parse (4 changed or new .gd files) exit 0; build_native --check CHECK PASS exit 0; core_greps exit 0 (GROUND_RETRY_CASTS listed);
  native_exit_safety exit 0.
- integration collision 23/0, kart 9/0, course 56/0, race 68 (66 run, 2 skipped), every suite exit 0.
- unit **1666/0, exit 0** (`gates_ac3/unit.txt`, trimmed under 1 MB: first 60 lines, every result line and statistics, last
  80 lines; full log kept outside the repo).
- `PORT=24690 tools/regression.sh` (`gates_ac3/regression.txt`): native_check, native_exit, native_negative, core_greps,
  track_check x2, track_check_mesh dungeon_depths, bot_race, item_net, bump, net_stress PASS, trace capture PASS, **trace compare
  vs golden PASS**; the one FAIL is the expected `track_check_mesh castle_circuit` mesh.slope route main sample 767 (exit 1).
