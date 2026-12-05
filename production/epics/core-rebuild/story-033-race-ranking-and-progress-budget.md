# Story 033: Race ranking, progress determinism and benchmark

> **Epic**: Core Rebuild (Phase A)
> **Status**: In Progress
> **Layer**: Feature
> **Type**: Integration
> **Estimate**: S
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-05

## Context

**GDD**: `design/gdd/course-data.md` (§8 Acceptance Criteria)
**Requirement**: ADR-0004 Validation Criteria (determinism, benchmark incl. 12-off-course case); `architecture.md` Performance Budgets (race logic, lap/progress, net send 0.15 ms)
**Roadmap step**: `architecture.md` Phase A Sequencing step 4 (roadmap item 023: Course Data + mesh `track_check`). Epic story numbers are not roadmap item numbers.

**ADR Governing Implementation**: ADR-0004: Course Data Format (Accepted)
**ADR Decision Summary**: A binary `CourseData` `.res` (checkpoint gates with group ids and next links plus key groups for laps, routes with baked per-sample and span tables, item-box, respawn and 12 grid poses, oriented `areas`) is built by a `@tool` `CourseBuilder` in `src/core/course/` from a neutral `CourseAuthoring` plus a `CollisionQuery`; per-kart `CourseProgress` runs a sector cursor in O(1) amortised time and handles junctions, shortcuts, wrong-way driving and off-course flight; bots read only routes and tables, never `CollisionQuery`; mirror swaps every left/right field.

**ADR Version**: ADR-0004 2026-11-22

**Engine**: Godot 4.8-beta3 | **Risk**: HIGH
**Engine Notes**: The `.res` round trip and cache identity are VERIFIED by probe (`prototypes/collision-spike/out/probe_adr45_*`). Scripts the baker touches are `@tool` and loaded by `preload("res://...")` path, not `class_name` (ADR-0005 NV-7).

---

## Acceptance Criteria

*Each criterion cites its source (GDD AC id, ADR Validation Criteria, or `architecture.md`).*

- [ ] **Ranking.** `RaceRanking` orders karts by finish, then lap, then `distance`, with a deterministic tie-break by slot; unit tests cover ties, a finished kart and a wrong-way kart.
- [ ] **Determinism.** Two runs give identical progress traces (ADR-0004 Validation Criteria).
- [ ] **Benchmark.** 12 karts' `progress` and 11 bots' route reads in a running tree, including the case of all 12 off course with staggered searches, stay inside the race-logic row (0.15 ms p95, together with net send) on the owner's PC, debug build as upper bound; report retained (ADR-0004 Benchmark; `architecture.md`).

---

## Implementation Notes

- `RaceRanking` belongs to Lap & Position (Feature layer) and reads `CourseProgress` only.
- From story 033 (2026-12-05, revise): the story's `RaceRanking` is the native class `KartRanking` (`native/src/race/kart_ranking.h`): ADR-0007 section 1 puts ranking in the native per-tick core, and the name `RaceRanking` is the frozen game's `src/legacy/race/race_ranking.gd` `class_name` (a native class of that name broke `src/legacy/main.gd`). `KartRanking.rank_values(finish_tick, lap, distance)` serves wire-sourced (remote) karts, ADR-0004 section 5. Lap before distance is kept (story criterion); ADR-0004 section 5 says distance only, amendment proposed to the owner 2026-12-05.

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 051: the ranking shown in a race.

---

## Files

- `native/src/race/kart_ranking.h`, `native/src/race/kart_ranking.cpp` (new; the story's `RaceRanking`, named `KartRanking` because `src/legacy/race/race_ranking.gd` holds `class_name RaceRanking`)
- `native/src/register_types.cpp` (registers `KartRanking`)
- `tests/unit/race/race_ranking_test.gd` (new, 10 tests)
- `tests/integration/course/course_progress_bench_test.gd` (new, 2 tests)
- `tools/bench_course.gd`, `tools/bench_course_fixture.gd` (new)
- `production/qa/evidence/core-rebuild-story-033/` (bench report and runs, gates, gates2, mutation)

---

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Integration
**Required evidence**: `tests/unit/race/race_ranking_test.gd`, `tests/integration/course/course_progress_bench_test.gd` — must exist and pass; run outputs and reports retained in `production/qa/evidence/core-rebuild-story-033/`
**Status**: [ ] Not yet created

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-032-course-laps-respawn-grid.md`
- Unlocks: `production/epics/core-rebuild/story-034-generator-course-equivalence.md`
