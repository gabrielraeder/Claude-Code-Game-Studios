# Story 024: Kart determinism, boundary greps and contact budget

> **Epic**: Core Rebuild (Phase A)
> **Status**: Complete
> **Layer**: Core
> **Type**: Integration
> **Estimate**: S
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-05

## Context

**GDD**: `design/gdd/kart-physics.md` (§8 Acceptance Criteria)
**Requirement**: Kart Physics AC-26, AC-27, AC-28; ADR-0003 Validation Criteria (determinism, grep, benchmark)
**Roadmap step**: `architecture.md` Phase A Sequencing step 3 (roadmap item 022: Kart Physics + Driving & Drift, checkpoint A1). Epic story numbers are not roadmap item numbers.

**ADR Governing Implementation**: ADR-0003: Kart Physics Model (Accepted)
**ADR Decision Summary**: A custom kinematic `KartBody` (RefCounted, Core) is given a `KartIntent` each tick by the Gameplay-layer `DriveState` control law: a wall slide loop capped at 3 sweeps with bounded overlap push-out, then 2 to 4 ground rays, a single damped ride spring, and up from a smoothed normal; kart-vs-kart contact behind a course-distance broadphase with the snapshot written after contact; moving platforms carried by pose delta; lap-time parity measured above the harness's own noise floor. `CharacterBody3D` and `RigidBody3D` are rejected.

**ADR Version**: ADR-0003 2026-11-22

**Engine**: Godot 4.8-beta3 | **Risk**: HIGH
**Engine Notes**: Verified on 4.8-beta3 by probes: rest geometry is exact for faces and edges, but `PhysicsGetRestInfoResult3D` has no depth field (depth is computed, §6); the cast is blind from an overlapped start, so `sweep_walls` returns at once on `started_inside`; a `Basis` rebuilt from up and heading stays orthonormal without `orthonormalized()`; `Geometry3D.get_closest_points_between_segments` allocates (88 B per call), so use the GDScript helper; no per-space step method exists.

---

## Acceptance Criteria

*Each criterion cites its source (GDD AC id, ADR Validation Criteria, or `architecture.md`).*

- [x] **Determinism.** Two runs with the same inputs (offline, host-bot, and recorded remote events replayed at their ticks) give bit-identical `KartSnapshot` streams on one machine (Kart Physics AC-26).
- [x] **Grep.** `tools/core_greps.sh` finds no `src/legacy`, `src/gameplay`, `src/networking`, `Vector3.DOWN`, `randf`, `randi` or `delta` in `src/core/kart/`, no `Dictionary(` or `Geometry3D.get_closest_points_between_segments` in per-tick paths, and no numeric tuning literal other than 0/1/-1 and the named consts of Kart Physics §3.2 (Kart Physics AC-27).
- [x] **Budget.** 12 karts in a running tree on the owner's PC with every feature on: body + `drive()` <= 0.3 ms p95 and contact <= 0.2 ms p95, debug build accepted as an upper bound until 4.8 export templates exist; report retained (Kart Physics AC-28; `architecture.md` Performance Budgets).

---

## Implementation Notes

- Re-use the story 012 bench, `tools/bench_first_slice.gd` (driver `tools/bench_first_slice.sh`), with contact on: `--full` (the planned `tools/bench_kart.gd` was never made).
- From story 020 (owner-confirmed 2026-12-04): RaceSim must pass the last ground surface id to `DriveState` while airborne (GDD §3.1.7), so a slick tail keeps counting through a jump. Cover it with a RaceSim-level test (slick, jump, land on road: the tail continues).
- Debug-DLL-only tests (2026-12-05 revise): `race_sim_air_surface_carry_test.gd` (the story 020 carry-over) and `test_offline_run_rides_the_platform_and_drifts` read the `debug_` seams, so on the release / bench DLL they are SKIPPED, not passed. Only a debug-DLL run (the default `tools/build_native.sh` build) proves them; a release-DLL run's skip is never read as a pass. The release-DLL run of `tests/integration/kart` is kept in the evidence folder (`revise_release_dll_*`).

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 026: parity against the frozen kart.

---

## Files

- `tools/core_greps.sh` (story 024 kart rules: boundary words and relative paths, world-up / world-down (allowlisted lines), random sources, delta, Dictionary / closest-points, literals in the kart per-tick code, methods outside a PER_TICK region, header constexprs against an allowlist; a string-aware comment stripper with block-comment state; C++ mapping in the rule comment)
- `tools/core_greps_kart_consts.txt` (new: the allowlist of numeric constexpr names in `native/src/kart/*.h`)
- `tools/native_negative_checks.sh` (kart stub in every scratch tree; 49 `greps_kart_*` cases)
- `tools/bench_first_slice.gd`, `tools/bench_first_slice.sh` (the story 012 bench, re-used: `--full` turns contact, surfaces, walls, air, platforms, mover pushes and drift on and exits 4 when a feature never happened; `--require-dll=NAME` / `REQUIRE_DLL`; `BODY_DRIVE`, `FEATURES`, `AIR_SUBSET` and `BUDGET_INPUTS` lines; the planned `tools/bench_kart.gd` was never made)
- `tools/bench_track_fixture.gd` (additive `add_platform_discs` and `add_sweepers`, ids = largest + 1; `build()` unchanged)
- `tests/integration/kart/kart_determinism_test.gd` (new), `tests/integration/kart/race_sim_air_surface_carry_test.gd` (new; story 020 carry-over)
- `production/epics/core-rebuild/story-054-castle-bots-on-routes.md` (one Implementation Notes line: bot-driven determinism rows)
- `production/qa/evidence/core-rebuild-story-024/` (budget report `kart-budget-bench.md`, bench runs, suites, mutation passes, gates, `revise_*`)

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Integration
**Required evidence**: `tests/integration/kart/kart_determinism_test.gd` — must exist and pass; run outputs and reports retained in `production/qa/evidence/core-rebuild-story-024/`
**Status**: [x] Created and passing (2026-12-05)

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-020-drive-surface-transitions-and-boundary.md`, `production/epics/core-rebuild/story-021-kart-moving-platforms.md`, `production/epics/core-rebuild/story-023-kart-contact-remote-and-events.md`
- Unlocks: `production/epics/core-rebuild/story-026-parity-run-rebuilt-kart.md`, `production/epics/core-rebuild/story-050-castle-race-clock-registry-tick.md`

## Completion Notes
**Completed**: 2026-12-05
**Criteria**: 3/3 passing (none deferred)
**Deviations**: Advisory (owner decisions 2026-12-05): (1) AC-27 names only the four GDD §3.2 guards; the 50 numeric constexpr names in `native/src/kart/*.h` (46 of them named before this story) are accepted as the allowlist `tools/core_greps_kart_consts.txt`, and the AC wording is unchanged; (2) KNOWN, accepted: the worst single body + drive() tick is 595 us (1.98 x the 300 us p95 budget, cluster run), its cause not measured; p95 is 82.6 us (spread) and 80.3 us (cluster); (3) the budget was measured on the debug DLL, accepted by the AC as an upper bound until 4.8 export templates exist; (4) the broadphase is all-pairs in the bench (66 pairs) because progress distance is not wired before story 050; (5) `race_sim_air_surface_carry_test.gd` and `test_offline_run_rides_the_platform_and_drifts` read the debug_ seams and are SKIPPED on the release / bench DLL: only the debug-DLL run proves them.
**Test Evidence**: tests/integration/kart/kart_determinism_test.gd (8 tests), tests/integration/kart/race_sim_air_surface_carry_test.gd (1 test); production/qa/evidence/core-rebuild-story-024/: revise_kart_integration.txt (9/9 on the debug DLL), revise_two_launch_sha.txt (same OFFLINE_STREAM_SHA256 from two Godot launches), revise_release_dll_* (bench DLL: 7 pass, 2 debug-seam tests skipped, then restore and --check 0), revise_core_greps.txt (all rules PASS, 50 listed constexpr names), revise_grep_mutation/ and grep_mutation/ (grep mutants killed), revise_mutation_rerun/ and mutation_rerun/ (native mutants killed), kart-budget-bench.md with revise_bench/ (budget report), revise_unit_summary.txt (1355 pass), revise_regression.txt (10/10), revise_exit_safety.txt, revise_final_check.txt, notes.txt. Commits 18e5158, 538f07d.
**Reviewed by**: lead-programmer (LP-CODE-REVIEW: CONCERNS, fixed in 538f07d); qa-lead (QL-TEST-COVERAGE: GAPS, closed in 538f07d); engine check by godot-gdscript-specialist: no problems found

## Calls beyond the design
- Kart grep scope (`tools/core_greps.sh`, story 024 block): "src/core/kart/" means `native/src/kart/` (C++) plus `src/core/kart/` (GDScript), either folder missing is a failure; `native/src/drive` keeps its story 011/020 rules · kept 2026-12-05
- C++ mapping of the forbidden forms (`tools/core_greps.sh`, written in the rule comment): `delta` also `get_process_delta_time` / `get_physics_process_delta_time`; `Vector3.DOWN` also `Vector3::DOWN` and a literal `Vector3(0, -1, 0)`; `randf` / `randi` also `rand(`, `srand(`, the `*_range` forms, `rand_from_seed(`, `Math::random`, `#include <random>`; any `Dictionary` inside a native per-tick region and `Dictionary(` anywhere in the GDScript folder; `get_closest_points_between_segments` anywhere · kept 2026-12-05
- Literal rule scope (`tools/core_greps.sh`): C++ per-tick regions and GDScript code lines; `const` and `@export` lines skipped; `[N]` subscripts and sizes, `get_column(N)` / `get_row(N)`, `static_assert` lines and the 3-axis `for` loop count as geometry; kart headers are covered by the constexpr allowlist instead · kept 2026-12-05
- Anti-empty-region check (`tools/core_greps.sh`): the literal rule fails unless `KartBody::step_intent` and `KartContactSolver::resolve` are each defined once inside a per-tick region · kept 2026-12-05
- Grep allowlists (`tools/core_greps.sh`): `KART_AXIS_ALLOW` (create-time world gravity `Vector3(0, 1, 0) * -air_gravity` in `kart_body.cpp`, the contact solver's degenerate-up fallback, the `kart_body.h` initialisers of `up` and `ground_normal`); `KART_DELTA_ALLOW` (`delta_point(`, a pose difference, not a frame time); `KART_OUTSIDE_ALLOW` (step, create, validate_*, get_*, place*, is_*, the setters, dispose, _bind_methods, the event and window accessors) · kept 2026-12-05
- Constexpr allowlist file (`tools/core_greps_kart_consts.txt`, 50 names with category and source; `KART_CONSTS_FILE` env var overrides the path) · kept 2026-12-05
- Bench reused, not a new tool (`tools/bench_first_slice.gd` / `.sh`): `--full` added instead of `tools/bench_kart.gd`, default mode unchanged so story 012's numbers stay reproducible; `EXIT_FEATURE_MISSING` 4 when a feature never happened; `COL_AIR`, an "air tick" being any kart airborne or with EV_LANDED, timed on its own (`AIR_SUBSET`) · kept 2026-12-05
- Bench layout (`tools/bench_first_slice.gd`): kart i on lane -8.25 + 1.5 i m (inside the 1.7 m contact reach, outer lanes on grass and sand); spread layout pair p starts at segment 5p; all 12 karts are driven local karts (bots have no decisions before story 054); drift karts 2, 6, 10 (`DRIFT_PHASE` 2) drive straight, press drift at tick 60 and release at tick 148, steering while drifting; the drift counter reads `SNAP_BOOST > 0` on drift karts (no drift state in the snapshot yet, TD-024) · kept 2026-12-05
- Bench platforms and movers (`tools/bench_track_fixture.gd`, bench constants, no data file): 6 spinning discs, one every 200 m at lateral -4.5 m (radius 3 m, half height 0.25 m, top 0.03 m above the road, 0.5 rad/s, mover ids from largest + 1), a kart placed over a disc is lifted onto it; 6 sweepers (`add_sweepers`, `SWEEPER_HALF_EXTENTS` (1, 0.5, 2), `SWEEPER_CLEARANCE` 0.03, `SWEEPER_SWEEP_TIME` 3 s, `SWEEPER_EVERY_SEGMENTS` 5, `SWEEPER_PHASE` 2, `SWEEPER_HALF_RANGE` 6 m) · kept 2026-12-05
- Budget measurement (`kart-budget-bench.md`): body + drive() = `step_drive` + `step_bodies` including the collision queries (the strict reading), the figure without collision reported too; broadphase all-pairs (66 pairs, the contact worst case); debug DLL only (`dll=debug` enforced) · kept 2026-12-05
- Determinism stream (`kart_determinism_test.gd`): "bit-identical" compares the bytes of `snapshots()` plus that tick's event rows, each run building its own CollisionQuery; the client replay sees the host one tick late (`REMOTE_DELAY_TICKS` 1), since with zero delay the client's own contact fires first and the hit-merge rule discards the replayed rows · kept 2026-12-05
- Platform and drift checks are their own test (`test_offline_run_rides_the_platform_and_drifts`), so a release-DLL skip does not also drop the stream feature checks of `test_offline_run_exercises_every_feature` · kept 2026-12-05
- Slick-tail test reuses story 020's pin (`race_sim_air_surface_carry_test.gd`): `FROZEN_SLICK_TAIL_TICKS` 35, the jump at least 36 ticks · kept 2026-12-05
- Integration tests also run the native test guard in `before()` (`tests/unit/native/native_test_guard.gd`), though the guard rule covers only `tests/unit` · kept 2026-12-05
