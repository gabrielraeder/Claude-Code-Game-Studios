# Story 070: Engine: run-time ground probe on shared deck edges (cast_ground measurement)

> **Epic**: Core Rebuild (Phase A)
> **Status**: Complete
> **Layer**: Foundation
> **Type**: Logic
> **Estimate**: M
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-14

## Context

**GDD**: `design/gdd/track-collision-and-surfaces.md` (s8 Acceptance Criteria, AC-20); `design/gdd/kart-physics.md` (s8 Acceptance Criteria)
**Requirement**: ADR-0005 s5 I16 v3.4 ("The run-time exposure of `cast_ground` to the same point miss goes to an engine-programmer measurement story"); `docs/architecture/proposals/adr-0005-i16-shared-edge-miss.md` ("Run-time risk" and the recommended follow-up: the engine-programmer measurement of the run-time probe); story 042 D8, the LP11 crack verdict and its "Open" line.
**Roadmap step**: `architecture.md` Phase A Sequencing step 6 (roadmap item 025: Castle Circuit rebuilt); a Foundation follow-up of story 067. Epic story numbers are not roadmap item numbers.
**Assigned agent kind**: engine-programmer

**ADR Governing Implementation**: ADR-0002: Collision Backend and Surface Attributes (Accepted); ADR-0003: Kart Physics Model (Accepted); ADR-0007: Native Simulation Core (Accepted); ADR-0005: Blender Track Pipeline (Accepted)
**ADR Decision Summary**:
- ADR-0002: `CollisionQuery.cast_ground(cursor, origin, dir, max_dist, t, hit)` casts one ray against the static ground layer (Jolt) and the analytic solid movers and writes a `GroundHit`; collision queries stay <= 0.3 ms p95 for 12 karts.
- ADR-0003: `KartBody::cast_rays` casts one `cast_ground` ray along `-up` from each vehicle ground probe point, `probe_lift` above it; a miss leaves that probe without contact for the tick. armored_cart has 4 probes at +/-0.75 m, war_bike 2 at x = 0. v5 s5: the drivable slope limit lives in `TrackImportLimits`, the kart never reads it.
- ADR-0007: the per-tick simulation is native (`dogworks_core`), deterministic under pinned float flags and slot order, timed per stage; the whole tick <= 2.0 ms p95; `architecture.md` budgets track collision 0.3 ms and kart physics 0.3 ms p95.
- ADR-0005: v3.4 I16 takes the highest of five straight-down casts (`i16_cast_offset_m` 1 mm, +/-x, +/-z) because a single ray can miss at an isolated float32 point beside a welded triangle edge and read the floor below a deck as a step; fixing `cast_ground` before a measurement was rejected because it changes the simulation.

**ADR Version**: ADR-0002 v5.1 2026-11-22; ADR-0003 v5 2026-12-10; ADR-0007 v2.2 2026-12-10; ADR-0005 v3.4 2026-12-10

**Engine**: Godot 4.8-beta3 | **Risk**: HIGH
**Engine Notes**: The miss is inside Jolt 5.6.0's ray-versus-mesh test, reached through `PhysicsDirectSpaceState3D.intersect_ray_into` in `CollisionQuery::cast_ground` (`native/src/collision/collision_query.cpp`); the cause is not verified. Precedent: story 007's static wall sweep found no rest contact exactly at Jolt's unsafe point and one 0.0001 m further found the wall (`tests/unit/collision/collision_unsafe_point_retry_test.gd`); there 22 triangles alone did not reproduce it, the whole mesh did. Per-tick native code never allocates. `physics/3d/run_on_separate_thread=false` stays pinned.

---

## Acceptance Criteria

*Each criterion cites its source (GDD AC id, ADR Validation Criteria, or `architecture.md`).*

- [x] **Deterministic sweep.** A measurement tool sweeps the run-time single-ray `cast_ground`, cast exactly as `KartBody::cast_rays` casts it (origin `probe_lift` above the probe point, along `-up`, `probe_lift + air_takeoff_gap + ride_snap_margin` long), at kart-probe positions (each vehicle's probe points, both vehicles, headings along the route, route line and lateral offsets across the road) along every drivable route of Castle Circuit (story 042 package), Dungeon Depths (story-034 generator bake) and the test track (package), plus a dense grid around every welded shared deck edge it finds. A probe **misses** when it gets no hit, or a hit more than `max_step_up` below the highest of the five-cast reference (ADR-0005 I16). Two runs give identical output. The report gives per track the casts, misses, miss rate and the worst case (position, edge, the two triangles, drop height), and reproduces the known Castle point (main sample 971, 35 um inside one triangle of a welded edge) (ADR-0005 s5 I16 v3.4; story 042 LP11, D8).
- [x] **Driven-tick exposure.** Deterministic drives on each of the three tracks (the story 051 autopilot on the route centre line for 3 laps, war_bike and armored_cart, and a 12-kart bot race where bots run) record, tick by tick, every probe whose single-ray result differs from the five-cast reference. The report states whether any miss changed a driven tick (a probe's contact, the body's ground height, a step read as a fall, a takeoff, a respawn), with the first such tick, slot, probe and before/after hit (ADR-0003 s5 v5; `adr-0005-i16-shared-edge-miss.md` Run-time risk).
- [x] **Fix, only if a driven tick changes.** If AC2 finds a changed tick, the same fix family as I16 (multi-cast or epsilon nudge) is applied at run time, first written as an ADR amendment proposal and applied after the coordinator accepts it. A unit test reproduces a miss on a code-built fixture and fails before the fix, passes after; two seeded runs stay bit-identical; every golden hash is unchanged, or is re-captured only with tick-by-tick evidence of the intended change, logged for owner review and on the coordinator's word. If AC2 finds no changed tick, nothing in the simulation changes and the measurement is the result (ADR-0007 determinism; `tools/regression.sh` golden hash policy).
- [x] **Probe budget.** A bench on the 12-kart test-track race reports stage 3's p95 and the collision share before and after (DLL build hash, machine named): the collision share stays <= 0.3 ms p95 and kart physics plus its queries within the stage-3 rows of `architecture.md` (0.3 + 0.3 ms p95). With no fix, the bench records today's single-ray cost as the baseline (Track Collision AC-20; `architecture.md` Performance budgets).

---

## Implementation Notes

- **Code**: `CollisionQuery::cast_ground` (`native/src/collision/collision_query.cpp`, about line 688); `KartBody::cast_rays` (`native/src/kart/kart_body.cpp`, about line 571); `CollisionQuery::probe_error` and the `CourseBuilder` ground casts use the same call.
- **Exposure** (engine review in the proposal): medium. war_bike's two probes sit at x = 0, and bots and the autopilot follow the route centre line, which on Castle runs along deck edges, so a probe can stay micrometres from an edge for many ticks. The story 042 grid found 4 of 1 681 float32 points missing, each one step wide (6 in 4 001 casts on a line 35 um from the edge).
- **Where a fix goes is the engine-programmer's choice with the technical-director's review**, and it decides which ADR the proposal amends:
  - in `KartBody::cast_rays` (ADR-0003): for example a retry with a tiny offset only after a static miss that follows a tick with contact (the engine review's suggestion). The kart alone changes; the `CollisionQuery` contract, the GDScript parity oracle (`tests/oracle/collision/`) and CourseBuilder output stay as they are.
  - in `cast_ground` itself (ADR-0002 behaviour contract): the kart, `probe_error` and CourseBuilder all change. That breaks the oracle parity of story 067, changes builder output (`BUILDER_VERSION` bump, every package re-imports) and is the larger blast radius.
- **Determinism.** Any multi-cast or nudge must be a pure function of the inputs: fixed offsets, a fixed order, the highest hit by a fixed tie rule, no state outside `BodyState`. The determinism suites (story 024, RaceSim) and `tools/regression.sh` run before and after.
- **Golden re-capture** (agent rules): allowed only with tick-by-tick evidence of the intended change, logged for owner review, and only when the coordinator says so. Report a moved hash; do not re-capture on your own.
- **Fixture for the unit test**: Unit tests do no file I/O. Search the sweep's output for a code-built mesh that reproduces a miss (a welded deck in the shape of Castle's, as `tools/bench_track_fixture.gd` builds its mesh in code). If no code-built mesh reproduces one, keep the reproduction as an integration test on the Castle package and record the deviation.
- The sweep tool lives under `tools/` and is never called from `src/`; `tools/core_greps.sh` must still PASS.

---

## Out of Scope

*Handled by neighbouring stories -- do not implement here:*

- Story 069: I16's five casts at import, the slope clause and the Castle import that yields the package.
- Story 061: the Dungeon Depths package (this story uses the generator bake).
- Finding and fixing the cause inside Jolt: nothing goes upstream; a draft `/bug-report` is the most this story writes.

---

## Files

*Expected; /dev-story records the actual list.*

Actual (2026-12-13, partial): `tools/probe_edge_sweep.gd` (+ `.uid`, new; AC2 added `diff_rays` and the pose-time parameter of `classify`); `tests/unit/collision/ground_probe_edge_miss_test.gd` (+ `.uid`, new); `tests/integration/collision/ground_probe_edge_miss_castle_test.gd` (+ `.uid`, new; the package-backed known-point check, file I/O so not a unit test); AC2 (owner scope change 2026-12-13): `native/src/kart/kart_body.h` / `.cpp` (the `DebugRayRecord`, written in `cast_rays` under `DEBUG_ENABLED` only) and `native/src/race/race_sim.h` / `.cpp` (the debug-DLL seam `debug_probe_rays(slot)`); `tests/unit/race/race_sim_probe_rays_test.gd` (+ `.uid`, new); `tests/unit/race/race_sim_factory_test.gd` (UNBUILT_CASES gains `debug_probe_rays`); `tests/integration/collision/ground_probe_drive_record.gd` (+ `.uid`, new; the AC2 drive runner, a SceneTree script, not a suite); `production/qa/evidence/core-rebuild-story-070/`. No `src/` change.
AC3 (ADR-0003 v7, 2026-12-13): `native/src/kart/kart_body.h` / `.cpp` (`retry_ground_ray`, `retry_hit`, `GROUND_RETRY_CASTS`, the debug record's `retried` / `used`); `native/src/kart/vehicle_params.h` / `.cpp` (config key `ground_ray_retry_offset_m`); `native/src/race/race_sim.h` / `.cpp` (`debug_probe_rays` keys `retried`, `used`); `src/core/kart/kart_physics_config.gd` and `assets/data/core/kart_physics.tres` (the owner-approved field); `tools/probe_edge_sweep.gd` (`diff_rays` reads `used`); `tools/core_greps_kart_consts.txt` (lists `GROUND_RETRY_CASTS`); `tests/unit/kart/kart_body_ground_ray_retry_test.gd` (+ `.uid`, new); `tests/unit/kart/kart_types_and_pack_native_test.gd` (CONFIG_KEYS and the float keys gain the field).

- `tools/probe_edge_sweep.gd` (+ `.uid`, new): the sweep and the driven-tick recorder
- `tests/unit/collision/ground_probe_edge_miss_test.gd` (+ `.uid`, new)
- Only if AC3 applies: `native/src/kart/kart_body.cpp` / `.h` or `native/src/collision/collision_query.cpp` / `.h`, and an amendment proposal in `docs/architecture/proposals/`
- `production/qa/evidence/core-rebuild-story-070/`

## QA Test Cases

- **AC1**: the sweep run twice gives byte-identical reports; it finds the Castle sample 971 point (a sweep that cannot find the known miss fails); a flat single-triangle fixture gives 0 misses.
- **AC2**: a planted miss (a stand-in query that misses at one probe on one tick) is reported at that tick, slot and probe; a clean drive reports 0 changed ticks.
- **AC3** (if it applies): the reproduction test FAILs on the single ray and PASSes with the fix; a mutant that drops the fix is killed; seeded runs bit-identical; golden hash unchanged or re-captured under the policy.
- **AC4**: the bench output with p95 figures and the DLL hash, retained.

---

## Test Evidence

**Story Type**: Logic
**Required evidence**: `tests/unit/collision/ground_probe_edge_miss_test.gd` -- must exist and pass; sweep, drive and bench outputs retained in `production/qa/evidence/core-rebuild-story-070/`
**Status**: [x] Created, passing (10 cases: 8 AC1 and 2 AC2 `diff_rays`); plus `tests/integration/collision/ground_probe_edge_miss_castle_test.gd` (known sample 971). AC1 sweep outputs in `production/qa/evidence/core-rebuild-story-070/sweep/` (two runs byte-identical). AC4 baseline bench (no fix): `production/qa/evidence/core-rebuild-story-070/bench/` (harness `bench_probe_budget.gd.txt`, 3 test_track runs + 1 Castle run, debug DLL, Ryzen 7 7800X3D; collision p95 <= 101.6 us, stage 3 - collision p95 <= 22.2 us, within budget; an "after" run is owed if AC3 applies a fix). AC2: `tests/unit/race/race_sim_probe_rays_test.gd` (4 cases, the debug seam) and 2 `diff_rays` cases in the unit suite above (10 cases), passing; drive outputs in `production/qa/evidence/core-rebuild-story-070/drive/` (runner `tests/integration/collision/ground_probe_drive_record.gd`, two runs byte-identical, SIMHASH equal with and without the recorder): misses change driven ticks (war_bike on the test track: first takeoff tick 2038 slot 0, falls through the centre-line welded edge, respawn tick 2124; Castle: 6 ground-height drops of 0.05-0.127 m); mutants M2 and M3 (`mutation/`). AC3 fixed under ADR-0003 v7 (ground-ray retry): `tests/unit/kart/kart_body_ground_ray_retry_test.gd` (7 cases in AC3, 10 after review round 2; code-built 13-triangle test_track fixture) FAILED on the unfixed DLL (`ac3/fail_before_run.txt`) and passes on the fixed one; mutants ac3_ma/mb/mc killed; drive after: test_track war_bike MISS 0 and 0 respawns (solo and 12), Castle's 6 DIFF low hits remain (content, TD-051); golden hash and pinned traces unchanged; AC4 after bench collision p95 <= 61.0 us (`bench/after-*`); gates in `gates_ac3/`. Review round 2 (2026-12-14, tests and evidence only, README "AC3 and AC4 review round 2"): retry cases for SURFACE_NONE first and retry hits and a genuine along-heading tie, a validation case (0, negative, NaN, +-inf refused by GDScript and native), mutants r2_* all killed (`r2/mutation/`); retry-count bench war_bike x12 test_track before/after/forced-airborne, 3 runs each, collision p95 <= 107.4 us (`r2/bench/`); gates in `gates_r2/`

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-067-native-collision-query-port.md`; `production/epics/core-rebuild/story-042-castle-blend-bootstrap.md` (the Castle package, built when `production/epics/core-rebuild/story-069-pipeline-accepted-import-rules.md` unlocks its AC2)
- Unlocks: none named; a fix, if any, feeds stories 050-055 (Castle driving and bots)

## Scope change (owner, 2026-12-13)

AC2 needs the exact origin of each ground probe ray every tick. The owner approved adding a read-only, debug-only native getter for it (for example on KartBody or RaceSim, debug DLL only, like the other `debug_*` seams). It must not change the simulation or any golden or pinned trace hash. The native files it touches are added to `## Files`.

## Completion Notes
**Completed**: 2026-12-14
**Criteria**: 4/4 passing (AC1 sweep, AC2 driven exposure, AC3 fix under ADR-0003 v7, AC4 bench before and after)
**Deviations**: None blocking. Owner answers at close: `ground_ray_retry_offset_m` bounded at 0.01 m in GDScript and native (6a81000b, evidence `bound/`); CONFIG_SCHEMA_VERSION stays 1, documented as changing only on a layout break; ADR-0003 v7.1 wording "a ray with a usable hit is never retried (SURFACE_NONE is not usable)" (10689606); the debug seam keys `retried` and `used` are inside the AC2 scope change; no airborne retry skip for now (airborne collision p95 107.4 us of 300 us). Evidence stamp: the `kart_body.cpp`/`.h` lines are stale because of the TD-021 refactor (f5e2d2d7, hashes byte-identical), not this story. Castle's 6 low hits through the floor plane remain content (TD-051). Advisory LP6: the retry cases skip on a release DLL, so CI needs the debug DLL to run them.
**Test Evidence**: `tests/unit/collision/ground_probe_edge_miss_test.gd`, `tests/unit/kart/kart_body_ground_ray_retry_test.gd`, `tests/unit/race/race_sim_probe_rays_test.gd`, `tests/unit/kart/kart_types_and_pack_native_test.gd`; outputs in `production/qa/evidence/core-rebuild-story-070/`
**Reviewed by**: lead-programmer (LP-CODE-REVIEW CONCERNS, advisory, round 2 closed), qa-lead (QL-TEST-COVERAGE GAPS, advisory, round 2 closed)

## Calls beyond the design
- Retry axes: right = pose column 0, forward = -column 2 (`native/src/kart/kart_body.cpp` cast_rays) · kept 2026-12-14
- Height compare `point.dot(up)` in float32 with strict `>`: a tie keeps the earlier offset · kept 2026-12-14
- A first ray on SURFACE_NONE is retried; a retry hit on SURFACE_NONE is not used · kept 2026-12-14
- Retry casts are counted in the collision timer · kept 2026-12-14
- `GROUND_RETRY_CASTS` (4) listed in `tools/core_greps_kart_consts.txt` as a design-rule count · kept 2026-12-14
- The 13-triangle test_track fixture is built in the test, test-local · kept 2026-12-14
- Debug record `retried` means "the first ray had no usable hit" · kept 2026-12-14
