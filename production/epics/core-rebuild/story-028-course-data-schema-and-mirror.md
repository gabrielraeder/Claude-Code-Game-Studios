# Story 028: CourseData schema, tuning, build settings and mirror

> **Epic**: Core Rebuild (Phase A)
> **Status**: Complete
> **Layer**: Core
> **Type**: Logic
> **Estimate**: M
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-04

## Context

**GDD**: `design/gdd/course-data.md` (§8 Acceptance Criteria)
**Requirement**: ADR-0004 Summary and Migration Plan step 1; ADR-0004 Validation Criteria (mirror, grep)
**Roadmap step**: `architecture.md` Phase A Sequencing step 4 (roadmap item 023: Course Data + mesh `track_check`). Epic story numbers are not roadmap item numbers.

**ADR Governing Implementation**: ADR-0004: Course Data Format (Accepted)
**ADR Decision Summary**: A binary `CourseData` `.res` (checkpoint gates with group ids and next links plus key groups for laps, routes with baked per-sample and span tables, item-box, respawn and 12 grid poses, oriented `areas`) is built by a `@tool` `CourseBuilder` in `src/core/course/` from a neutral `CourseAuthoring` plus a `CollisionQuery`; per-kart `CourseProgress` runs a sector cursor in O(1) amortised time and handles junctions, shortcuts, wrong-way driving and off-course flight; bots read only routes and tables, never `CollisionQuery`; mirror swaps every left/right field.

**ADR Version**: ADR-0004 2026-11-22

**Engine**: Godot 4.8-beta3 | **Risk**: HIGH
**Engine Notes**: The `.res` round trip and cache identity are VERIFIED by probe (`prototypes/collision-spike/out/probe_adr45_*`). Scripts the baker touches are `@tool` and loaded by `preload("res://...")` path, not `class_name` (ADR-0005 NV-7).

---

## Acceptance Criteria

*Each criterion cites its source (GDD AC id, ADR Validation Criteria, or `architecture.md`).*

- [x] **Schema.** `CourseData`, `CourseRoute`, `RouteSample`, `RouteLocation`, `CourseGate` and `CourseTuning` exist as `@tool` resources in `src/core/course/` with doc comments, holding gates with group ids and next links, key groups, routes with per-sample and span tables, item-box, respawn and 12 grid poses and oriented `areas` (ADR-0004 Summary).
- [x] **Data instances.** `assets/data/core/course_tuning.tres` and `assets/data/core/course_build_settings.tres` (`sample_spacing_m`, `fork_merge_tolerance_m`, lateral scan range, ground-cast limits, gate-sector tolerances) exist with `##` comments (ADR-0004 §14).
- [x] **Mirror.** `mirrored()` swaps `half_left`/`half_right`, `clear_*`, edge nibbles, span sides and lane order, and leaves the source untouched (ADR-0004 Validation Criteria).
- [x] **Grep.** `tools/core_greps.sh` finds no `src/legacy/` reference under `src/core/course/` and no `CollisionQuery` reference under `src/ai/` (ADR-0004 Validation Criteria).

---

## Implementation Notes

- Unit tests build fixture courses in code, no file I/O (ADR-0004 Validation Criteria).
- Course Data stays separate from collision (architecture Principle 4).

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 029-030: `CourseBuilder`.
- Story 031-032: `CourseProgress`.

---

## Files

- `src/core/course/course_data.gd`, `course_route.gd`, `route_sample.gd`, `route_location.gd`, `course_gate.gd`, `course_tuning.gd`, `course_build_settings.gd` (new)
- `assets/data/core/course_tuning.tres`, `assets/data/core/course_build_settings.tres` (new)
- `tools/core_greps.sh` (course and ai rules), `tools/native_negative_checks.sh` (course placeholder, 5 permanent grep cases)
- `tests/unit/course/course_data_schema_test.gd`, `tests/unit/course/course_fixtures.gd` (new)

---

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Logic
**Required evidence**: `tests/unit/course/course_data_schema_test.gd`, `tests/unit/course/course_fixtures.gd` — must exist and pass, with at least one test per acceptance criterion (`qa.level: full`)
**Status**: [x] Created and passing (2026-12-04)

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-006-collision-load-checks-and-mirror.md`
- Unlocks: `production/epics/core-rebuild/story-029-course-builder-gates-and-keys.md`

## Completion Notes
**Completed**: 2026-12-04
**Criteria**: 4/4 passing (none deferred)
**Deviations**: Advisory: (1) tuning and build-setting values are provisional within GDD §7 safe ranges (owner: keep, tune in 031/032); (2) open for later stories: who owns `CourseData.validate_load()` and `pack_native()` (suggested 031 / 035); `self_crossing` home (CourseData vs TrackPackage); whether RouteSample/RouteLocation become native classes before the CourseRuntime story; the unit-level owner of "mirrored drive gives the same s sequence"; (3) ADR-0004 `grid_pose(slot)` renamed `grid_pose_at(slot)` (ADR amendment approved 2026-12-04); (4) RouteSample, RouteLocation and CourseGate are RefCounted per the ADR, where the story text said "resources".
**Test Evidence**: tests/unit/course/course_data_schema_test.gd (26 tests), tests/unit/course/course_fixtures.gd; production/qa/evidence/core-rebuild-story-028/ (regression 10/10, golden unchanged, mutations caught). Commits b98f8f4, 550f30e, 04ef60f, c87ee4e.
**Reviewed by**: lead-programmer (LP-CODE-REVIEW: CONCERNS, revised); qa-lead (QL-TEST-COVERAGE: GAPS, closed in 04ef60f); engine check by godot-gdscript-specialist: no 4.8 problems

## Calls beyond the design
- Provisional values: offcourse_search_interval_ticks 8, wrong_way_distance 10.0, wrong_way_clear 5.0, lost_distance 4.0, locate_window_m 20.0; fork_merge_tolerance_m 1.0, lateral_scan_range_m 30.0, ground_cast_up_m 2.0, ground_cast_down_m 10.0, gate_sector_tolerance_m 0.01 · kept 2026-12-04
- `grid_pose_at(slot)` accessor name (field clash) · kept 2026-12-04
- Course grep rules: no src/legacy under src/core/course; no CollisionQuery under src/ai and native/src/ai; unconditional, with a scratch placeholder `src/core/course/placeholder.gd` in the negative-check trees · kept 2026-12-04
- The safe-range test covers only the fields GDD §7 gives ranges for · kept 2026-12-04
