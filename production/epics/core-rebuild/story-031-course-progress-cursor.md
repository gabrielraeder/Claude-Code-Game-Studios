# Story 031: CourseProgress sector cursor, smoothing, wrong way and off course

> **Epic**: Core Rebuild (Phase A)
> **Status**: In Progress
> **Layer**: Core
> **Type**: Logic
> **Estimate**: M
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-05

## Context

**GDD**: `design/gdd/course-data.md` (§8 Acceptance Criteria)
**Requirement**: ADR-0004 Validation Criteria (sectors, smoothing, wrong way, off course)
**Roadmap step**: `architecture.md` Phase A Sequencing step 4 (roadmap item 023: Course Data + mesh `track_check`). Epic story numbers are not roadmap item numbers.

**ADR Governing Implementation**: ADR-0004: Course Data Format (Accepted)
**ADR Decision Summary**: A binary `CourseData` `.res` (checkpoint gates with group ids and next links plus key groups for laps, routes with baked per-sample and span tables, item-box, respawn and 12 grid poses, oriented `areas`) is built by a `@tool` `CourseBuilder` in `src/core/course/` from a neutral `CourseAuthoring` plus a `CollisionQuery`; per-kart `CourseProgress` runs a sector cursor in O(1) amortised time and handles junctions, shortcuts, wrong-way driving and off-course flight; bots read only routes and tables, never `CollisionQuery`; mirror swaps every left/right field.

**ADR Version**: ADR-0004 2026-11-22

**Engine**: Godot 4.8-beta3 | **Risk**: HIGH
**Engine Notes**: The `.res` round trip and cache identity are VERIFIED by probe (`prototypes/collision-spike/out/probe_adr45_*`). Scripts the baker touches are `@tool` and loaded by `preload("res://...")` path, not `class_name` (ADR-0005 NV-7).

---

## Acceptance Criteria

*Each criterion cites its source (GDD AC id, ADR Validation Criteria, or `architecture.md`).*

- [ ] **Sectors.** The fraction is monotone along a sector, and `s` is continuous at a fork and at a merge (ADR-0004 Validation Criteria).
- [ ] **Smoothing.** `distance` never changes by more than `progress_rate_cap × moved + progress_slack` except on a snap event, and is continuous across a valid line crossing (ADR-0004 Validation Criteria).
- [ ] **Wrong way.** Set after `wrong_way_distance` of backward travel and cleared after `wrong_way_clear` (ADR-0004 Validation Criteria).
- [ ] **Off course.** Progress is held and no gate is credited during a full search; full searches are staggered by slot (ADR-0004 Validation Criteria and Benchmark).

---

## Implementation Notes

- O(1) amortised sector cursor; no per-call scan of a whole route (`architecture.md` rule).
- From story 030 (2026-12-04): measure a point's distance outside a sector per plane, `max(0, -d_a) + max(0, d_b)` (the builder's `_sector_of`), not from `t = d_a / (d_a - d_b)`, which goes negative past both planes of non-parallel gates. The ADR-0004 test "respawning at gate 0's wrapped respawn changes neither progress nor lap" has its runtime half here (story 030 covered the builder half).

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 032: laps, respawn and grid.
- Story 033: benchmark.

---

## Files

*Changed by story 031 (native per ADR-0007 section 1: the planned `course_progress.gd` / `route_cursor.gd` became native; RouteCursor is not built here).*

- `native/src/course/course_tables.h`, `native/src/course/course_tables.cpp` (new): tables, tuning, per-kart state, packed validation, the per-tick progress rule
- `native/src/course/course_progress.h`, `native/src/course/course_progress.cpp` (new): `CourseProgress`
- `native/src/course/course_runtime.h`, `native/src/course/course_runtime.cpp` (new): `CourseRuntime` (create, validate_packed, validate_config, reload_config, progress, relocate, sector_of, sector_fraction, sector_outside, dispose)
- `native/src/register_types.cpp`: registers `CourseProgress` and `CourseRuntime`
- `src/core/course/course_data.gd`: `NATIVE_SCHEMA_VERSION`, `pack_native()` (gate tables)
- `src/core/course/course_tuning.gd`: `NATIVE_SCHEMA_VERSION`, `pack_native()`
- `tests/unit/course/course_progress_test.gd` (new)
- `production/qa/evidence/core-rebuild-story-031/` (mutation, final gates)

---

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Logic
**Required evidence**: `tests/unit/course/course_progress_test.gd` — must exist and pass, with at least one test per acceptance criterion (`qa.level: full`)
**Status**: [ ] Not yet created

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-030-course-builder-routes-spans-invariants.md`
- Unlocks: `production/epics/core-rebuild/story-032-course-laps-respawn-grid.md`
