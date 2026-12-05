# Story 026: Parity run: rebuilt kart against the golden traces

> **Epic**: Core Rebuild (Phase A)
> **Status**: Complete
> **Layer**: Core
> **Type**: Integration
> **Estimate**: M
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-05

## Context

**GDD**: `design/gdd/driving-and-drift.md` (§8 Acceptance Criteria); `design/gdd/kart-physics.md` (§8 Acceptance Criteria)
**Requirement**: Driving & Drift AC-P2; Kart Physics AC-P1; ADR-0003 Validation Criteria (gate, solo traces; advisory bot traces)
**Roadmap step**: `architecture.md` Phase A Sequencing step 3 (roadmap item 022: Kart Physics + Driving & Drift, checkpoint A1). Epic story numbers are not roadmap item numbers.

**ADR Governing Implementation**: ADR-0003: Kart Physics Model (Accepted); ADR-0004: Course Data Format (Accepted)
**ADR Decision Summary**:
- ADR-0003: A custom kinematic `KartBody` (RefCounted, Core) is given a `KartIntent` each tick by the Gameplay-layer `DriveState` control law: a wall slide loop capped at 3 sweeps with bounded overlap push-out, then 2 to 4 ground rays, a single damped ride spring, and up from a smoothed normal; kart-vs-kart contact behind a course-distance broadphase with the snapshot written after contact; moving platforms carried by pose delta; lap-time parity measured above the harness's own noise floor. `CharacterBody3D` and `RigidBody3D` are rejected.
- ADR-0004: A binary `CourseData` `.res` (checkpoint gates with group ids and next links plus key groups for laps, routes with baked per-sample and span tables, item-box, respawn and 12 grid poses, oriented `areas`) is built by a `@tool` `CourseBuilder` in `src/core/course/` from a neutral `CourseAuthoring` plus a `CollisionQuery`; per-kart `CourseProgress` runs a sector cursor in O(1) amortised time and handles junctions, shortcuts, wrong-way driving and off-course flight; bots read only routes and tables, never `CollisionQuery`; mirror swaps every left/right field.

**ADR Version**: ADR-0003 2026-11-22; ADR-0004 2026-11-22

**Engine**: Godot 4.8-beta3 | **Risk**: HIGH
**Engine Notes**: Verified on 4.8-beta3 by probes: rest geometry is exact for faces and edges, but `PhysicsGetRestInfoResult3D` has no depth field (depth is computed, §6); the cast is blind from an overlapped start, so `sweep_walls` returns at once on `started_inside`; a `Basis` rebuilt from up and heading stays orthonormal without `orthonormalized()`; `Geometry3D.get_closest_points_between_segments` allocates (88 B per call), so use the GDScript helper; no per-space step method exists. The `.res` round trip and cache identity are VERIFIED by probe (`prototypes/collision-spike/out/probe_adr45_*`). Scripts the baker touches are `@tool` and loaded by `preload("res://...")` path, not `class_name` (ADR-0005 NV-7).

---

## Acceptance Criteria

*Each criterion cites its source (GDD AC id, ADR Validation Criteria, or `architecture.md`).*

- [x] **Timing gate.** On the generator-baked Castle Circuit and Dungeon Depths meshes (story 008), the pilot of story 025 driving the new `KartBody` + `DriveState` on the 4 solo traces gives lap time within +/-2% of golden (Castle Circuit Cart 42.27 s -> 41.42-43.11 s), per-checkpoint sector splits within +/-3%, top speed within +/-1% (Driving & Drift AC-P2). *Passes with Castle Circuit sector 7 under the owner's waiver (owner decision 2026-12-05: the new wall response is judged correct; sector 7 is judged at story 027; Bike 0.0875 cap 0.095, Cart 0.036437 cap 0.04; ADVISORY, owner-approved deviation).*
- [x] **Counts gate.** Drift boosts within +/-1 per tier per lap; takeoff, landing and lap counts exact; no interval with speed < 2 m/s for more than 1 s after the start on any solo trace (Driving & Drift AC-P2; Kart Physics AC-P1).
- [x] **Diagnostics.** The report counts `depenetrated` guard events per track (ADR-0003 Risks) and reports the bot traces' finish spread as advisory, not gating (ADR-0003 Validation Criteria).

---

## Implementation Notes

- Tolerances are Open decision D3 (driving-and-drift.md); the owner may move them at A1 (story 027).
- Checkpoint positions for sector splits come from the extractor JSON (story 008).
- From story 025 (owner decision 2026-12-04), known limit: with drift cues fired 1 tick early, the frozen kart's own sector_splits error is 0.029046 against the 0.03 tolerance (inside it, but not with the ×2 headroom; `production/qa/evidence/core-rebuild-story-025/robust/sensitivity-floor.md`). A sector-split failure near the tolerance must be checked against this before it is blamed on the rebuilt kart. The adapter must follow the contract in `tools/parity/README.md` ("Adapter contract for story 026").

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 027: owner feel sign-off.
- Story 054-055: rebuilt bots.

---

## Files

Changed by the story (commits `572ee80`, `74606c6`, `9299d9a`, `145470b`, `3ff899a`):

- `tests/integration/parity/new_kart_adapter.gd` (new, + `.uid`): the new-kart adapter (README contract), under `tests/` (owner decision: it reads DriveState drift state and KartBody guard counters through RaceSim `debug_` seams, which story 068's grep allows only under `tests/` and `native/`). Revise: `EventInjector` (golden start level, spins, pads through `apply_start`, `hit`, `take_pad`), `[wall]` and `[surface]` log lines. Waiver change: a golden spin is the frozen mover hit (`hit()`, `apply_hit_slowdown(profile)`, `start_hit_immunity()`), meta.json `"adapter": "new_kart"`.
- `tests/integration/parity/parity_gate_test.gd` (new, + `.uid`): 29 tests (adapter parts, injection, diagnostics, contract with the adapter hash check, the three criteria and the waivers on the retained `gate-final/` run).
- `tests/integration/parity/parity_waiver_test.gd` (new, + `.uid`): 10 tests (waiver rules on fixtures, frozen-kart and noise-floor reports byte-identical, no waivers file, the owner's waivers).
- `tests/integration/parity/parity_harness_test.gd`: the story 025 determinism test fails on empty or missing trace files; a top-speed pass case.
- `tools/parity/new_kart_diagnostics.gd` (new, + `.uid`): depenetrated per track, bot finish spread (advisory). No debug seam.
- `tools/parity/parity_report.py`: prints a meta's `injected` counters (only when present; frozen-kart reports unchanged); sector waivers in gate mode for a rebuilt-kart run (`--waivers PATH`, default `tools/parity/parity_waivers.json`), `WAIVED` / `ABOVE-CAP` / `NO-SECTOR` / `NO-TRACE`, the waived-sector table.
- `tools/parity/parity_waivers.json` (new): the owner's waivers, Castle Circuit sector 7 for Bike (cap 0.095) and Cart (cap 0.04), review at story 027.
- `tools/parity/run_parity.sh`: `new-kart` mode (new adapter, gate report, diagnostics); unknown modes exit 2.
- `tools/parity/README.md`: where the new-kart adapter lives and why; the new rows; Sector waivers section.
- `.gitattributes`: `tools/parity/*.json` eol=lf (owner, `145470b`); `new_kart_adapter.gd`, `trace_pilot.gd` and `core-rebuild-story-026/gate-final/*.csv` eol=lf (`3ff899a`).
- `.gitignore`: tracks `core-rebuild-story-026/gate-final/*.csv` and `core-rebuild-story-025/robust/run*/*.csv` (the retained traces the parity tests read).
- `production/epics/core-rebuild/story-027-checkpoint-a1-feel-signoff.md`: the sector 7 review note.
- `production/qa/evidence/core-rebuild-story-026/`: `parity-report.md` (final PASS verdict, waived sectors, history), `gate-final/` + `gate-final.txt` (the run of record), `waiver-gates/`, `waiver-gates-2/` and `waiver-gates-3/` (gates and mutants of the waiver change and the revise), `gate-waiver/` + `gate-waiver.txt` (first run with the waiver, history), `sector4-diagnosis.md`, `wall-diagnosis.md`, `wall-lateral.md` + `wall_lateral.py`, `sector7-diagnosis.md` + `sector7_diagnosis.py`, `mutants_waiver.py`, `mutants_revise.py`, `parse-waiver.txt`, `gate/` (the revise run, FAIL, history), `gate-run1-lap-column-bug/` and `gate-run2-no-injection/` (history, with `gap-diagnosis.md`), `mutants.py` + `mutants1..4/`, `regression2/`, `regression3/` (+ `.txt`), `build_check.txt`, `core_greps.txt`, `parse.txt`, `gdunit-*.txt`, `gap_diagnosis.py`.

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Integration
**Required evidence**: `tests/integration/parity/parity_gate_test.gd` — must exist and pass; run outputs and reports retained in `production/qa/evidence/core-rebuild-story-026/`
**Status**: [x] Created and passing (2026-12-05): `tests/integration/parity/parity_gate_test.gd` (29 tests) and `tests/integration/parity/parity_waiver_test.gd` (10 tests); run of record in `production/qa/evidence/core-rebuild-story-026/gate-final/`, gates in `waiver-gates-2/` and `waiver-gates-3/`

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-008-legacy-extractor-and-test-mesh.md`, `production/epics/core-rebuild/story-024-kart-determinism-and-budget.md`, `production/epics/core-rebuild/story-025-parity-harness-noise-floor.md`
- Unlocks: `production/epics/core-rebuild/story-027-checkpoint-a1-feel-signoff.md`, `production/epics/core-rebuild/story-034-generator-course-equivalence.md`

## Completion Notes
**Completed**: 2026-12-05
**Criteria**: 3/3 passing (none deferred)
**Deviations**: ADVISORY, owner-approved: Castle Circuit sector 7 is waived for both vehicles (owner decision 2026-12-05: the rebuilt wall response at the narrowing walls is judged correct, `wall-diagnosis.md`), judged against its own cap (Bike 0.0875 cap 0.095, Cart 0.036437 cap 0.04, `tools/parity/parity_waivers.json`); review at story 027. Advisory notes: (1) the report's `BELOW-FLOOR sector_splits self_error=0.016064 tolerance=0.03` is the known story 025 limit of sector_splits against the harness noise floor (floor x headroom 2.0 = 0.032), accepted and judged at story 027; (2) the rebuilt bots' finish spread is not run (no rebuilt bots before stories 054-055), the golden spread is reported as advisory; (3) `waiver-gates-3/core_greps.txt` and `waiver-gates-3/build_check.txt` fail only because of another story's uncommitted native work in the tree at the time (story 033's `RaceRanking` native class against `src/legacy/race/race_ranking.gd`, and a stale DLL from the changed native sources), not story 026's files; the same gates pass in `waiver-gates-2/` (core_greps 34 PASS / 0 FAIL, build check PASS).
**Test Evidence**: tests/integration/parity/parity_gate_test.gd (29 tests: Timing gate `test_timing_gate_lap_time_sector_splits_top_speed_within_tolerance` with `test_gate_report_applies_every_waiver_in_the_file`; Counts gate `test_counts_gate_boosts_air_laps_and_stuck_within_tolerance`; Diagnostics `test_diagnostics_count_depenetrated_per_track_and_bot_spread_is_advisory`, `test_guard_counter_counts_depenetrated_and_its_causes_per_tick`, `test_diagnostics_sum_counters_per_track_over_vehicles`, `test_diagnostics_finish_spread_over_finished_karts_only`; contract `test_gate_run_follows_the_adapter_contract`) and tests/integration/parity/parity_waiver_test.gd (10 tests, e.g. `test_waived_sector_above_its_cap_fails_the_gate`, `test_sector_outside_tolerance_that_is_not_waived_still_fails`, `test_rebuilt_kart_gate_without_waivers_file_has_no_waiver_output_and_fails_the_long_sector`); production/qa/evidence/core-rebuild-story-026/: `gate-final/` (the run of record: PASS on all 4 solo traces, `report.json` `all_within` true, Castle sector 7 WAIVED; depenetrated Castle Circuit 3 ticks, 0 guard, 0 mover, Dungeon Depths 0; bot spread advisory, `diagnostics.json`), `parity-report.md` (final PASS verdict), `waiver-gates-2/` (core_greps 34/0, build check PASS, unit 1453/0, 16/16 mutants W1-W9 and S1-S7 killed, story 025 reports byte-identical), `waiver-gates-3/` (parity suites 83/83 with parity_gate_test 29/29, unit 1453/0, mutants R5-R7 killed, report regenerated), `sector4-diagnosis.md`, `wall-diagnosis.md`. Commits 572ee80, 74606c6, 9299d9a, 145470b, 3ff899a.
**Reviewed by**: lead-programmer (LP-CODE-REVIEW, CONCERNS: 6 advisory, stale parity-report, story file drift, waiver heading, config sha1 CRLF, BELOW-FLOOR note, tight bike cap) and qa-lead (QL-TEST-COVERAGE, GAPS: fresh-clone CSVs, story 025 determinism test passing on empty files, adapter hash not checked, no top-speed pass case, story drift), 2026-12-05; all closed in the revise 3ff899a, the story file drift at this close

## Calls beyond the design
- The run's `track_s` is the projection on the extractor's centre lines, with branches mapped linearly onto [s_in, s_out] like the frozen TrackModel (`new_kart_adapter.gd`, `test_frozen_frame_projects_golden_rows_onto_golden_track_s`, `test_frozen_frame_maps_branch_distance_onto_main_span`; parity-report "Frozen frame") · kept 2026-12-05
- The adapter's lap counter counts a lap only after every checkpoint, the first line crossing starts lap 1 without a lap time, backward moves and wraps are ignored, and a later lap is timed from the previous finish (`new_kart_adapter.gd`, `test_lap_counter_*`) · kept 2026-12-05
- `race_time` reads 0 through the countdown and one tick on the first racing tick (`new_kart_adapter.gd`, `test_race_time_reads_zero_in_countdown_and_one_tick_on_the_first_racing_tick`) · kept 2026-12-05
- The depenetrated counter counts ticks with a depenetration and their causes (guard, mover) per tick, read through RaceSim `debug_` seams in the adapter and written to meta.json (`new_kart_adapter.gd`, `test_guard_counter_counts_depenetrated_and_its_causes_per_tick`) · kept 2026-12-05
- The diagnostics are a separate tool with no debug seam that reads the metas: counters summed per track over both vehicles, finish spread over finished karts only, and the rebuilt bots reported as "not run" until stories 054-055 (`tools/parity/new_kart_diagnostics.gd`, `test_diagnostics_*`) · kept 2026-12-05
- `run_parity.sh` gets a `new-kart` mode (adapter, gate report, diagnostics) and an unknown mode exits 2 (`tools/parity/run_parity.sh`) · kept 2026-12-05
- The gate tests judge the three criteria on the retained run's report and diagnostics, not by launching a new run (`parity_gate_test.gd`) · kept 2026-12-05
- The gap diagnosis sorts each failing sector into start, spin, pad or kart, and a kart-class error at or below tolerance + the story 025 limit (0.029046) is not attributed to the kart (`gate-run2-no-injection/gap-diagnosis.md`, `gap_diagnosis.py`) · kept 2026-12-05
- The injected start level is applied only after a countdown press at the golden press time (`EventInjector`, `test_injector_applies_the_golden_start_level_only_after_a_countdown_press`) · kept 2026-12-05
- Each golden spin fires once, and a spin while hit-immune does nothing (`EventInjector`, `test_injector_fires_each_spin_once_at_its_golden_distance`, `test_injector_spin_while_hit_immune_does_nothing`) · kept 2026-12-05
- A pad is taken on each tick inside a golden boost stretch and cleared outside it (`EventInjector`, `test_injector_takes_the_pad_inside_a_golden_stretch_and_clears_it_outside`) · kept 2026-12-05
- `parity_report.py` prints a meta's `injected` counters only when present, so frozen-kart reports are unchanged (`tools/parity/parity_report.py`, `test_gate_report_prints_injection_matching_the_golden_plan`) · kept 2026-12-05
- The adapter prints `[wall]` and `[surface]` lines to the run log for the sector diagnoses (`new_kart_adapter.gd`; `sector7-diagnosis.md`) · kept 2026-12-05
- A new test runs a rebuilt-kart gate with no waivers file (no waiver output, the long sector fails), killed mutant W9 (`parity_waiver_test.gd` `test_rebuilt_kart_gate_without_waivers_file_has_no_waiver_output_and_fails_the_long_sector`; `waiver-gates-2/mutation/W9.txt`) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- `parity_report.py --waivers PATH` defaults to `tools/parity/parity_waivers.json`; a missing file means no waivers, and a file without a `waivers` list or with bad JSON exits 2 (`tools/parity/parity_report.py`, README Sector waivers) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- The owner-decision test also asserts that `parity_config.json` has no `waivers` key (`parity_waiver_test.gd` `test_config_waivers_are_the_owner_decision_of_2026_12_05`) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- The waiver tests are renamed to the file-based design (`parity_waiver_test.gd`, `parity_gate_test.gd` `test_gate_report_applies_every_waiver_in_the_file`) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- `gate-final/` is a new capture folder for the run of record, and `gate-waiver/` is kept as history (`production/qa/evidence/core-rebuild-story-026/`) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- The waiver `review` text records the single-run values (Bike 0.0917 before the mover-hit injection, 0.0875 after; Cart 0.0364), so a rise above them is a regression, not drift (`tools/parity/parity_waivers.json`) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- `.gitattributes` checks out `gate-final/*.csv` with LF (its header is compared raw with `TRACE_HEADER`) but not story 025's robust CSVs (compared run1 against run2 and parsed only) (`.gitattributes`) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- `.gitattributes` checks out `new_kart_adapter.gd` and `trace_pilot.gd` with LF, because every meta.json hashes their raw bytes (`.gitattributes`, `test_gate_run_follows_the_adapter_contract`) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- `parity-report.md` shows takeoffs and landings only as errors in the final gate table (`production/qa/evidence/core-rebuild-story-026/parity-report.md`) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- `mutants_revise.py` is kept separate from `mutants_waiver.py` (`production/qa/evidence/core-rebuild-story-026/`) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- A golden spin is injected as the frozen mover hit: `hit()`, then `apply_hit_slowdown(profile)`, then `start_hit_immunity()`; the profile is the nearest spin mover's span, and tied movers must agree (`tests/integration/parity/new_kart_adapter.gd`, `EventInjector`) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
