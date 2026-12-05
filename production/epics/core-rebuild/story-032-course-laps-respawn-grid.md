# Story 032: CourseProgress lap rule, respawn and grid

> **Epic**: Core Rebuild (Phase A)
> **Status**: In Progress
> **Layer**: Core
> **Type**: Logic
> **Estimate**: M
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-05

## Context

**GDD**: `design/gdd/course-data.md` (§8 Acceptance Criteria)
**Requirement**: Course Data AC13; ADR-0004 Validation Criteria (lap rule, `relocate`, respawn, grid)
**Roadmap step**: `architecture.md` Phase A Sequencing step 4 (roadmap item 023: Course Data + mesh `track_check`). Epic story numbers are not roadmap item numbers.

**ADR Governing Implementation**: ADR-0004: Course Data Format (Accepted)
**ADR Decision Summary**: A binary `CourseData` `.res` (checkpoint gates with group ids and next links plus key groups for laps, routes with baked per-sample and span tables, item-box, respawn and 12 grid poses, oriented `areas`) is built by a `@tool` `CourseBuilder` in `src/core/course/` from a neutral `CourseAuthoring` plus a `CollisionQuery`; per-kart `CourseProgress` runs a sector cursor in O(1) amortised time and handles junctions, shortcuts, wrong-way driving and off-course flight; bots read only routes and tables, never `CollisionQuery`; mirror swaps every left/right field.

**ADR Version**: ADR-0004 2026-11-22

**Engine**: Godot 4.8-beta3 | **Risk**: HIGH
**Engine Notes**: The `.res` round trip and cache identity are VERIFIED by probe (`prototypes/collision-spike/out/probe_adr45_*`). Scripts the baker touches are `@tool` and loaded by `preload("res://...")` path, not `class_name` (ADR-0005 NV-7).

---

## Acceptance Criteria

*Each criterion cites its source (GDD AC id, ADR Validation Criteria, or `architecture.md`).*

- [ ] **Lap rule.** Every frozen `LapCounter` case is ported: forward laps; reversing over the line and back (no extra lap); an illegal cut missing a key group (refused, `rejected_crossings` +1, recoverable); a legal shortcut crossing the shared key groups (counted); invalid wraps undone by reversing (ADR-0004 Validation Criteria).
- [ ] **Reverse over the line.** `lap` goes n -> n - 1 -> n, `max_lap` is unchanged, and no new lap is emitted (Course Data AC13).
- [ ] **Respawn and relocate.** The respawn pose is never ahead of `safe_gate`, the fallback is on main, `lap` is unchanged, and `relocate` keeps the key state (ADR-0004 Validation Criteria).
- [ ] **Grid.** The 12 grid karts start at lap 0, and the first crossing gives lap 1 (ADR-0004 Validation Criteria).

---

## Implementation Notes

- Read `src/legacy/test_track/lap_counter.gd` as reference only; nothing imported.
- From story 030 / ADR-0004 §9 (2026-12-04): the QA cases must cover the runtime half of the gate-0 wrap test: a kart whose safe gate is gate 0 on lap n respawns at the gate's wrapped default respawn (behind the line); its lap stays n, its distance does not increase, `max_lap` is unchanged, and its next forward crossing of the line earns no lap (the key groups were not crossed). The wrap allowance covers every group-0 gate (owner decision 2026-12-04).
- From the story 030 engine check: the builder references `CourseBuildContext`, `CourseAuthoring` and `CourseCheckLine` by `class_name`; ADR-0005 NV-15 (fresh clone, empty class cache) is the risk — the pipeline stories (039/041) must confirm the baker loads them by `preload` path or survive a fresh clone.
- From story 031 (2026-12-05, LP review L5): an off-course kart recovered by a search (local or full) does not go through the lap rule, so a recovery across the line leaves `lap` and `key_next` stale and smoothing then drags `distance` towards the new sector's raw value; a legitimate recovery is a respawn through `relocate`. Story 032 decides whether a search recovery across the line must run the lap rule.
- Story 032 revise (QL Q9): the frozen LapCounter's other items (lap times, `lap_completed`, `finished`, `lap_target`, `best_lap`, `total_time`) belong to Lap & Position, story 051; this story ports the lap rule and `max_lap` only.

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 051: Lap & Position and Fall & Respawn on a real track.

---

## Files

*Changed by `/dev-story` (2026-12-05). ADR-0007 section 1 puts CourseProgress in the native `dogworks_core` core, so the planned `src/core/course/course_progress.gd` is superseded.*

- `native/src/course/course_tables.h` / `course_tables.cpp`: schema 2 (respawn and grid tables, validation, respawn order check), `max_lap` and `new_lap`, `line_forward` / `line_backward`, the search-recovery line rule, `respawn_index`, `respawn_progress`, `relocate_search`, `init_grid_progress`
- `native/src/course/course_runtime.h` / `course_runtime.cpp`: bound `respawn_index`, `respawn_pose`, `respawn_sector`, `respawn`, `relocate_search`, `init_grid_progress`, `respawn_count`, `GRID_SLOTS`
- `native/src/course/course_progress.h` / `course_progress.cpp`: `get_max_lap`, `was_new_lap`
- `src/core/course/course_data.gd`: `pack_native()` schema 2 (`NATIVE_SCHEMA_VERSION` 2)
- `tests/unit/course/course_progress_test.gd`: schema 2 key pins, respawn and grid fixtures, the full-search test held at 30 degrees
- `tests/unit/course/course_laps_respawn_test.gd` (new, 22 tests)
- `production/qa/evidence/core-rebuild-story-032/` (gates, mutation pass)

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Logic
**Required evidence**: `tests/unit/course/course_laps_respawn_test.gd` — must exist and pass, with at least one test per acceptance criterion (`qa.level: full`)
**Status**: [ ] Not yet created

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-031-course-progress-cursor.md`
- Unlocks: `production/epics/core-rebuild/story-033-race-ranking-and-progress-budget.md`, `production/epics/core-rebuild/story-050-castle-race-clock-registry-tick.md`
