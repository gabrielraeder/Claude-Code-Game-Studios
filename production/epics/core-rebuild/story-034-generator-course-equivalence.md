# Story 034: Generator-course equivalence oracle

> **Epic**: Core Rebuild (Phase A)
> **Status**: In Progress -- fork-lane amendment accepted 2026-12-10 (ADR-0004 v3.5 s4 step 2b, under owner delegation); AC2 run-time lane work resumes
> **Layer**: Core
> **Type**: Integration
> **Estimate**: M
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-11

## Context

**GDD**: `design/gdd/course-data.md` (§8 Acceptance Criteria)
**Requirement**: ADR-0004 §15 (consumer 1) and Validation Criteria (equivalence); Course Data AC1, AC10
**Roadmap step**: `architecture.md` Phase A Sequencing step 4 (roadmap item 023: Course Data + mesh `track_check`). Epic story numbers are not roadmap item numbers.

**ADR Governing Implementation**: ADR-0004: Course Data Format (Accepted)
**ADR Decision Summary**: A binary `CourseData` `.res` (checkpoint gates with group ids and next links plus key groups for laps, routes with baked per-sample and span tables, item-box, respawn and 12 grid poses, oriented `areas`) is built by a `@tool` `CourseBuilder` in `src/core/course/` from a neutral `CourseAuthoring` plus a `CollisionQuery`; per-kart `CourseProgress` runs a sector cursor in O(1) amortised time and handles junctions, shortcuts, wrong-way driving and off-course flight; bots read only routes and tables, never `CollisionQuery`; mirror swaps every left/right field.

**ADR Version**: ADR-0004 2026-11-22

**Engine**: Godot 4.8-beta3 | **Risk**: HIGH
**Engine Notes**: The `.res` round trip and cache identity are VERIFIED by probe (`prototypes/collision-spike/out/probe_adr45_*`). Scripts the baker touches are `@tool` and loaded by `preload("res://...")` path, not `class_name` (ADR-0005 NV-7).

---

## Acceptance Criteria

*Each criterion cites its source (GDD AC id, ADR Validation Criteria, or `architecture.md`).*

- [ ] **Consumer 1, course half.** `tools/legacy_test_bake.gd` produces a `CourseAuthoring` from the extractor JSON and calls `CourseBuilder`; Castle Circuit and Dungeon Depths build with no FAIL and no NOT_ASSESSED line (ADR-0004 §15; Course Data AC1).
- [ ] **Equivalence.** On the generator-baked course, `CourseProgress.s` follows the golden traces' `track_s` within a tolerance this story sets and records, and lap counts match exactly (ADR-0004 Validation Criteria).
- [ ] **Three laps.** The story-025 pilot driving the main line for 3 laps gets `lap` 1, 2, 3, 4 at the four crossings, `rejected_crossings = 0`, and `distance` never decreases (Course Data AC10).

---

## Implementation Notes

- Do not start until the owner approves the ADR-0001 §9 amendment (ADR-0004 §15).
- Golden CSV columns: `x`, `z`, `height`, `track_s`, `lap`.

### Coordinator decisions 2026-12-05 (for owner review)

- **D1, first_corner waiver (implemented).** GDD 3.5.5 "first corner >= 60 m" is a proposal for the MVP cup (intent unknown); the frozen tracks turn earlier (Castle gate 7 at s 35.015 m, Dungeon gate 4 at s 21.223 m) and moving the line would break golden s. `tools/parity/course_equivalence.json` `legacy_waivers` lists per track the first_corner_min_m the legacy bake uses (35.0 and 21.2, the measured s rounded down to 0.1 m, so the check still runs and a track whose geometry moved earlier would FAIL). The CourseBuilder / CourseBuildSettings default (60 m) is unchanged. AC1 now passes on both tracks without `--measure-despite`.
- **D2, CourseProgress fork fix (NOT implemented; stopped, needs the owner).** The decision asked for a re-evaluation of the sibling sectors that share the current sector's start gate. That does not reach the real defect: by the time the kart leaves the main corridor the cursor has advanced to a later main gate (Castle 98/99/100 link 0), whose sector has no sibling. Two variants were built and measured (`production/qa/evidence/core-rebuild-story-034/README.md`, `gates_fix/proposed_fork_fix/`): unrestricted, it broke the solo traces (max 5.5 / 14.3 / 7.9 m, over the 3.22 m tolerance); restricted to in-span sectors, the unit tests passed but the oracle numbers were unchanged. A working fix needs a lane concept (the other route between a fork and its merge) in ADR-0004 section 4, so it was stopped. AC2 stays open (bots Dungeon kart 8 lap count; fixture branch drive).

### Coordinator decisions 2026-12-11 (under owner delegation; for owner review)

- **D3, branch-drive expectation follows ADR-0004 v3.5 step 2b (implemented, c29b1cf8).** Past the fork mouth the branch and main corridors overlap for about 10 m; main's outside is 0 there and a tie keeps the current sector, so the cursor stays on main. `test_fixture_branch_drive_stays_on_main_in_the_overlap_then_follows_the_linear_branch_s` asserts: (1) while on main, main's corridor contains the kart, s is main's s and distance is non-decreasing (0.05 m); (2) the switch comes at the edge of the overlap, main outside in (0, one tick's travel]; (3) from the switch on, the linear branch s within 0.05 m (not loosened). Measured: 67 overlap ticks, switch at main outside 0.0615 m; (1) and (2) PASS. (3) failed at 0.409 m in the merge sector (branch gate 80 to main gate 43), from the accepted ADR-0004 interpolation of t between two non-parallel gates, not from lanes.
- **D4, merge-sector bound (implemented in the test; the assertion FAILS, needs a coordinator decision).** On the branch outside the merge sector: 0.05 m against the linear branch s. In the merge sector: distance non-decreasing, and the error against the linear branch s grows by at most (`sector_metric_max` - 1) x the distance travelled in the sector, `sector_metric_max` read from the shipped `track_import_limits.tres` (1.1). Past the merge gate: main s within 0.05 m. Result: branch PASS, distance non-decreasing PASS (0 drops), past the merge PASS (32 ticks, 0.0000 m), the growth bound FAILS by 0.078 m (error 0.278 m after 2.0 m, tick 237). Cause (`production/qa/evidence/core-rebuild-story-034/lanes/d4_merge_sector_diag.txt`): the bound assumes the reference advances 1 per metre, but the linear branch s advances 0.894 per metre (70 m span over the branch arc), so a sector at 1.065 per metre, inside [0.9, 1.1], drifts 0.171 per metre from it. ADR-0005 I18 also exempts branch routes from the metric. Not loosened.
- **D5, corrected merge-sector bound (coordinator decision, 2026-12-11, under owner delegation).** D4's bound assumed the reference s advances 1 per metre; the linear branch s advances r = 0.894 per metre (main's 70 m span spread over the longer branch arc), so D4 measured the reference rate, not our error. Option (a) of the diagnosis: in the merge sector the error may grow by at most max(`sector_metric_max` - r, r - `sector_metric_min`) x the distance travelled, both bounds read from `TrackImportLimits.CORE_PATH`, r measured from the reference itself on each step (the linear branch rate 0.8941 /m on the branch, 1 on main; no literal). The distance non-decreasing check and the 0.05 m check past the merge are kept. Result: the test PASSES, worst excess -0.0139 m (tick 233); mutants r = 1 (excess 0.078 m) and max() reduced to r - `sector_metric_min` (0.437 m) fail it; max() reduced to `sector_metric_max` - r is equivalent on this fixture (r <= 1 on every merge step). Evidence: `production/qa/evidence/core-rebuild-story-034/lanes/d5/`, `lanes/equivalence_suite_d5.txt` (12/12 PASS). TD-029 resolved.

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 042: the Blender bootstrap of the same tracks.

---

## Files

*Files changed by the implementation (commits de77cd6c, 7de68282, 56f30055).*

- `tools/legacy_test_bake.gd`: the course half (build_course, course_authoring, print_course, `--course-out`).
- `tools/course_equivalence.gd` (new): the equivalence oracle, plus the AC10 `--make-main-line` and `--three-laps` modes.
- `tools/parity/course_equivalence.json` (new): the equivalence tolerance and its derivation.
- `tests/integration/course/generator_course_equivalence_test.gd` (new): the fixture course in process, plus checks on the retained real-track outputs.
- `production/qa/evidence/core-rebuild-story-034/`: README.md (the equivalence report and branch diagnosis), `oracle/` (the run of record), `three_laps/` (AC10), `analysis/`, `gates/`, `mutation/`.

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Integration
**Required evidence**: `tests/integration/course/generator_course_equivalence_test.gd` — must exist and pass; run outputs and reports retained in `production/qa/evidence/core-rebuild-story-034/`
**Status**: [ ] Not yet created

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-008-legacy-extractor-and-test-mesh.md`, `production/epics/core-rebuild/story-026-parity-run-rebuilt-kart.md`, `production/epics/core-rebuild/story-033-race-ranking-and-progress-budget.md`; owner approval of the ADR-0001 §9 amendment (ADR-0004 §15)
- Unlocks: `production/epics/core-rebuild/story-035-mesh-track-check.md`
