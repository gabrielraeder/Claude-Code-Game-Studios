# Story 033: Race ranking, progress determinism and benchmark

> **Epic**: Core Rebuild (Phase A)
> **Status**: Complete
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

- [x] **Ranking.** `RaceRanking` orders karts by finish, then lap, then `distance`, with a deterministic tie-break by slot; unit tests cover ties, a finished kart and a wrong-way kart. *(Native `KartRanking`; `tests/unit/race/race_ranking_test.gd`, 11 tests; mutants M1-M6 killed.)*
- [x] **Determinism.** Two runs give identical progress traces (ADR-0004 Validation Criteria). *(`course_progress_bench_test.gd` `test_two_runs_give_identical_progress_traces`; mutants M7, M9, M10 killed.)*
- [x] **Benchmark.** 12 karts' `progress` and 11 bots' route reads in a running tree, including the case of all 12 off course with staggered searches, stay inside the race-logic row (0.15 ms p95, together with net send) on the owner's PC, debug build as upper bound; report retained (ADR-0004 Benchmark; `architecture.md`). *(Met with caveats: worst p95 84 µs vs 150 µs, debug build upper bound, `bench/bench_course-report.txt`; bot route reads are a GDScript stand-in (native `route_sample`/spans_ahead not built) and net send is not built, so "together with net send" is unmeasured; follow-ups in stories 055 and 056.)*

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
- `tests/unit/race/race_ranking_test.gd` (new, 11 tests) and its `.uid`
- `tests/integration/course/course_progress_bench_test.gd` (new, 2 tests) and its `.uid`
- `tools/bench_course.gd`, `tools/bench_course_fixture.gd` (new) and their `.uid` files
- `production/epics/core-rebuild/story-051-castle-laps-ranking-respawn.md`, `story-055-castle-bot-race-and-budget.md`, `story-056-castle-network-switch.md`, `story-057-castle-hud-minimap-race-flow.md` (one-line notes from the revise: `KartRanking` name, bench follow-ups)
- `production/qa/evidence/core-rebuild-story-033/` (README, bench report and runs, gates (superseded), gates2, gates3, mutation)

---

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Integration
**Required evidence**: `tests/unit/race/race_ranking_test.gd`, `tests/integration/course/course_progress_bench_test.gd` — must exist and pass; run outputs and reports retained in `production/qa/evidence/core-rebuild-story-033/`
**Status**: [x] Created and passing (2026-12-05)

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-032-course-laps-respawn-grid.md`
- Unlocks: `production/epics/core-rebuild/story-034-generator-course-equivalence.md`

## Completion Notes
**Completed**: 2026-12-05
**Criteria**: 3/3 passing (none deferred; Benchmark met with caveats, below)
**Deviations**: ADVISORY: (1) Benchmark caveats: the debug build is the upper bound (allowed by the criterion); the 11 bots' route reads are a GDScript stand-in because the native `route_sample`/spans_ahead are not built yet, and net send is not built, so "together with net send" is unmeasured (worst p95 84 µs leaves 66 µs of the 150 µs row); follow-ups recorded in stories 055 and 056. (2) The story's `RaceRanking` is implemented as the native `KartRanking`, because `src/legacy/race/race_ranking.gd` holds `class_name RaceRanking` (a native class of that name broke `src/legacy/main.gd`); notes added to stories 051 and 057. (3) Ranking keeps lap before distance (story criterion) while ADR-0004 §5 and GDD §3.3.4 say distance only; an amendment is proposed to the owner, not made. (4) The wall-clock budget lives in the retained bench report; the gdUnit bench test has only a 3x gross ceiling. (5) Known test gaps: the fork/link tie-break and respawn are not in the ring trace. Tooling note: `tools/bump_test.sh` has no timeout of its own (a broken boot hung the regression 17:42-18:12, `gates/`, superseded).
**Test Evidence**: `tests/unit/race/race_ranking_test.gd` (11 tests: ties, finished karts, wrong-way kart, lap over distance, refusals, non-finite distance); `tests/integration/course/course_progress_bench_test.gd` (2 tests: `test_two_runs_give_identical_progress_traces`, `test_bench_in_a_running_tree_staggers_full_searches_under_a_gross_ceiling`); `production/qa/evidence/core-rebuild-story-033/` (README; `gates2/`: unit 1502/0, regression 10/10; `gates3/`: unit 1507/0, integration course 2/2, core_greps all PASS, build check PASS, native_exit_safety PASS, regression 9/10 with the item_net rerun PASS (known flake TD-014), golden compare PASS; `gates3/mutation/mutation.txt`: M1-M10 killed, each with its killing test; `bench/bench_course-report.txt`: worst total p95 84 µs vs 150 µs, 3 runs, debug build)
**Reviewed by**: lead-programmer (LP-CODE-REVIEW, CONCERNS), qa-lead (QL-TEST-COVERAGE, GAPS), godot-gdextension-specialist (engine check, no blocking issues), 2026-12-05; all addressed in the revise 85f2f1f2, as decided by the coordinator under the owner's delegation

## Calls beyond the design
- Ranking is native, in `native/src/race/` (ADR-0007 §1), named `KartRanking` (`native/src/race/kart_ranking.h`, `kart_ranking.cpp`, `register_types.cpp`) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- Finish state is an input (`finish_tick` per slot, -1 while racing); finished karts are ordered by finish tick, then slot (`kart_ranking.cpp`, `test_finished_karts_order_by_finish_tick_then_slot`) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- Lap before distance, using `get_lap()` not `max_lap` (`kart_ranking.cpp`, `test_a_higher_lap_ranks_first_even_with_less_distance`) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- The wrong-way flag does not affect ranking (`kart_ranking.cpp`, `test_a_wrong_way_kart_ranks_by_its_lap_and_distance`) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- `rank_values(finish_tick, lap, distance)` serves wire-sourced karts (`kart_ranking.h`, ADR-0004 §5) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- Refusals return an empty order with an error: mismatched sizes, more than 12 karts (`MAX_RANKED` = `GRID_SLOTS`), a non-`CourseProgress` element, a finish tick below -1, a non-finite distance (`kart_ranking.cpp`, `test_rank_refuses_*`, `test_rank_values_refuses_*`) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- The bench course is built in code: a 300-gate ring of radius 240 m, keys at 75/150/225, sample 1 m, span 50 m, with named consts; tuning from `CourseTuning.CORE_PATH`, while unit tests use `CourseTuning.new()` (`tools/bench_course_fixture.gd`) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- The off-course case drives the karts 20 m outside the course, and `safe` is false while off (`tools/bench_course_fixture.gd`, `tools/bench_course.gd`) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- The gdUnit bench test has a 450 µs gross ceiling (3x the row), and the bench report is the budget gate (`course_progress_bench_test.gd`, `bench/bench_course-report.txt`) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- The test file keeps the story's name, `race_ranking_test.gd`, for the `KartRanking` tests (`tests/unit/race/race_ranking_test.gd`) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- The bench report comes from 3 runs taken before b1350142 on the same code (`bench/bench_course-report.txt`, `bench_course-run1..3.txt`) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- The reversing kart in the determinism trace is slot 0 for 60 ticks, made by mirroring time around `reverse_from` (`tools/bench_course_fixture.gd`, `test_two_runs_give_identical_progress_traces`, mutant M10) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- NaN never reaches `rank()` through the bound API, so that is tested instead of a `rank()` refusal (`test_progress_never_gives_rank_a_non_finite_distance`) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- The bench was not re-run after the revise, because the timed code did not change (`production/qa/evidence/core-rebuild-story-033/README.md`) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
