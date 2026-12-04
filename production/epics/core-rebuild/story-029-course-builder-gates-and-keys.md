# Story 029: CourseBuilder: gates, key groups and defaults

> **Epic**: Core Rebuild (Phase A)
> **Status**: Complete
> **Layer**: Core
> **Type**: Logic
> **Estimate**: M
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-04

## Context

**GDD**: `design/gdd/course-data.md` (§8 Acceptance Criteria)
**Requirement**: Course Data AC3; ADR-0004 §14 and Validation Criteria (builder tests)
**Roadmap step**: `architecture.md` Phase A Sequencing step 4 (roadmap item 023: Course Data + mesh `track_check`). Epic story numbers are not roadmap item numbers.

**ADR Governing Implementation**: ADR-0004: Course Data Format (Accepted)
**ADR Decision Summary**: A binary `CourseData` `.res` (checkpoint gates with group ids and next links plus key groups for laps, routes with baked per-sample and span tables, item-box, respawn and 12 grid poses, oriented `areas`) is built by a `@tool` `CourseBuilder` in `src/core/course/` from a neutral `CourseAuthoring` plus a `CollisionQuery`; per-kart `CourseProgress` runs a sector cursor in O(1) amortised time and handles junctions, shortcuts, wrong-way driving and off-course flight; bots read only routes and tables, never `CollisionQuery`; mirror swaps every left/right field.

**ADR Version**: ADR-0004 2026-11-22

**Engine**: Godot 4.8-beta3 | **Risk**: HIGH
**Engine Notes**: The `.res` round trip and cache identity are VERIFIED by probe (`prototypes/collision-spike/out/probe_adr45_*`). Scripts the baker touches are `@tool` and loaded by `preload("res://...")` path, not `class_name` (ADR-0005 NV-7).

---

## Acceptance Criteria

*Each criterion cites its source (GDD AC id, ADR Validation Criteria, or `architecture.md`).*

- [x] **Gate lift and defaults.** The gate lift puts the quad centre half a height above the authored origin; the default `next` wraps; the default respawn is behind the gate (ADR-0004 Validation Criteria).
- [x] **Key groups.** A disagreeing `kk_key` in a group FAILs; the key-coverage line PASSes on a legal fixture and FAILs on a copy with one shortcut gate's `kk_key` removed (Course Data AC3; ADR-0004).
- [x] **Check lines.** Each §13 check line this story owns is watched failing on a broken `CourseAuthoring`; a missing input gives NOT_ASSESSED, never PASS (ADR-0004 Validation Criteria).
- [x] **Boundary.** `CourseBuilder.BUILDER_VERSION` is a `const`; grep finds no `TrackImportLimits` or `src/pipeline/` reference in `src/core/course/` (ADR-0004 §14).

---

## Implementation Notes

- `CourseBuilder` is `@tool` and takes a `CourseAuthoring` plus a `CollisionQuery` and the `CourseBuildSettings` passed in; it never loads pipeline classes.
- Every check emits PASS / WARN / FAIL / NOT_ASSESSED lines.

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 030: routes, spans, respawn and grid invariants.

---

## Files

- `src/core/course/course_builder.gd` (new)
- `src/core/course/course_authoring.gd` (new)
- `src/core/course/course_build_result.gd`, `src/core/course/course_check_line.gd` (new; ADR-0004 §14 build() types)
- `tests/unit/course/course_builder_gates_test.gd` (new, 45 tests)
- `tests/unit/course/course_builder_fixtures.gd` (new)
- `tools/core_greps.sh` (no TrackImportLimits or src/pipeline/ under src/core/course/)
- `tools/native_negative_checks.sh` (greps_course_pipeline_* cases)

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Logic
**Required evidence**: `tests/unit/course/course_builder_gates_test.gd` — must exist and pass, with at least one test per acceptance criterion (`qa.level: full`)
**Status**: [x] Created and passing (2026-12-04)

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-028-course-data-schema-and-mirror.md`
- Unlocks: `production/epics/core-rebuild/story-030-course-builder-routes-spans-invariants.md`

## Completion Notes
**Completed**: 2026-12-04
**Criteria**: 4/4 passing (none deferred)
**Deviations**: Advisory: (1) owner decisions 2026-12-04 moved two items into story 030: gate 0's default respawn wraps to the last respawn of the lap, and reachability FAILs the structure line; (2) branch `gate_s` is a provisional projection onto main until 030's s_main; (3) "gates covering airborne paths" (ADR-0004 §13) has no owning story; track flags (kk_self_crossing) have no CourseAuthoring field yet; (4) three files beyond the planned list: course_build_result.gd, course_check_line.gd (ADR-0004 §14 build() types; CourseCheckLine follows ADR-0005 TrackCheckLine), course_builder_fixtures.gd; (5) story 020's commit d15e03d swept in this story's two `\b` boundary negative cases in tools/native_negative_checks.sh (shared index); no functional effect; (6) QL mutants M5 and M6 were not run; the permuted-ring test is expected to kill them.
**Test Evidence**: tests/unit/course/course_builder_gates_test.gd (45 tests), course_builder_fixtures.gd; production/qa/evidence/core-rebuild-story-029/ (course 71/71, unit 1042/1042, regression 10/10, golden unchanged, 36/36 mutants killed by their intended test). Commits c815806, 1939a26, 2dea281, a36e1c9, 77dc23a, 750d294.
**Reviewed by**: lead-programmer (LP-CODE-REVIEW: CONCERNS, revised in a36e1c9); qa-lead (QL-TEST-COVERAGE: GAPS, closed); engine check by godot-gdscript-specialist: no 4.8 problems

## Calls beyond the design
- BUILDER_VERSION 1; MAX_LISTED 5 offenders per message, then "and N more" · kept 2026-12-04
- `gate_s` / `lap_length` from the authored main polyline via `wrap_s()` (public static, exact rounding guard, no epsilon) · kept 2026-12-04
- `respawn_default` FAILs when no respawn has s <= gate_s; a respawn tie goes to the lowest kk_index · kept 2026-12-04
- Default next = the next gate in sorted kk_index order, wrapping; `next_links` FAILs self-links (default links included) and duplicates · kept 2026-12-04
- `gate_fields`: index >= 0 and unique, group >= 0, finite positive width and height, finite invertible pose, conformal basis, determinant > 0 (order: finite/invertible, then conformal, then mirrored) · kept 2026-12-04
- Lift along `basis.y.normalized()`, authored basis kept · kept 2026-12-04
- Key coverage uses each gate's own key flag; a path crossing a group twice FAILs; a cycle not passing group 0 FAILs; NOT_ASSESSED with no group-0 gate; walk by explicit stack, at most MAX_LISTED + 1 sequences per gate · kept 2026-12-04
- A null query refuses the course (input_query NOT_ASSESSED) · kept 2026-12-04
- CourseAuthoring shape: inner RefCounted classes Gate, Route, Respawn, GridPose, ItemBox, Area with NONE = -1; KeyWalk and BuildState inner classes · kept 2026-12-04
- Grep rule: no TrackImportLimits or src/pipeline/ under src/core/course/, with permanent negative and boundary cases · kept 2026-12-04
