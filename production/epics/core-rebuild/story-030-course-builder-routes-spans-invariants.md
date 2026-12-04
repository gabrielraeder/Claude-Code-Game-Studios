# Story 030: CourseBuilder: routes, spans, respawn and grid checks

> **Epic**: Core Rebuild (Phase A)
> **Status**: Complete
> **Layer**: Core
> **Type**: Logic
> **Estimate**: M
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-04

## Context

**GDD**: `design/gdd/course-data.md` (§8 Acceptance Criteria)
**Requirement**: Course Data AC2, AC6 to AC9; ADR-0004 §14, §13
**Roadmap step**: `architecture.md` Phase A Sequencing step 4 (roadmap item 023: Course Data + mesh `track_check`). Epic story numbers are not roadmap item numbers.

**ADR Governing Implementation**: ADR-0004: Course Data Format (Accepted)
**ADR Decision Summary**: A binary `CourseData` `.res` (checkpoint gates with group ids and next links plus key groups for laps, routes with baked per-sample and span tables, item-box, respawn and 12 grid poses, oriented `areas`) is built by a `@tool` `CourseBuilder` in `src/core/course/` from a neutral `CourseAuthoring` plus a `CollisionQuery`; per-kart `CourseProgress` runs a sector cursor in O(1) amortised time and handles junctions, shortcuts, wrong-way driving and off-course flight; bots read only routes and tables, never `CollisionQuery`; mirror swaps every left/right field.

**ADR Version**: ADR-0004 2026-11-22

**Engine**: Godot 4.8-beta3 | **Risk**: HIGH
**Engine Notes**: The `.res` round trip and cache identity are VERIFIED by probe (`prototypes/collision-spike/out/probe_adr45_*`). Scripts the baker touches are `@tool` and loaded by `preload("res://...")` path, not `class_name` (ADR-0005 NV-7).

---

## Acceptance Criteria

*Each criterion cites its source (GDD AC id, ADR Validation Criteria, or `architecture.md`).*

- [x] **Routes and spans.** Routes are sampled at `sample_spacing_m`; `PAD` and `RAMP` spans come from surface kinds and `HAZARD` spans from areas (ADR-0004 §14, Validation Criteria).
- [x] **Structure.** A line FAILs unless there is exactly one closed `main` route, gate 0 is in group 0, and there are exactly 12 grid poses, slots 0 ... 11 (Course Data AC2).
- [x] **Respawn invariants.** Lines FAIL when a respawn's `s` exceeds the `gate_s` of a gate using it, lies across the line from its gates, or sits in a hazard, a mover's swept volume, on a pad or on a ramp; when a gate in a `min_speed` branch run-up uses a respawn off `main`; and when, on a route with a `DROP` or `OPEN_EDGE` span, a gate is more than 40 m from its respawn (Course Data AC6, AC7, AC8).
- [x] **Grid invariants.** Lines FAIL unless every grid pose is behind gate 0 on road ground, at least 2 × the largest kart radius + margin from the others, and the first corner (first gate turning > 15° from gate 0) is at least 60 m after the line (Course Data AC9). Each line above is watched failing on a broken fixture.

---

## Implementation Notes

- Owner decision 2026-12-04: add four `##`-commented fields to `CourseBuildSettings` and `assets/data/core/course_build_settings.tres`: `respawn_drop_max_m` 40.0, `first_corner_min_m` 60.0, `first_corner_angle_deg` 15.0, `grid_spacing_margin_m` 0.5. The largest kart radius comes from vehicle data, passed in, never a literal.
- Owner decision 2026-12-04 (story 029 review): the structure line also FAILs gates no lap path reaches (reachability). Gate 0's default respawn is the last respawn of the lap (wrap), since no respawn can sit behind the line.

- Lateral wall sweeps derive `WALL_OPENING` / `OPEN_EDGE` (no wall `opening` field, ADR-0002 v5.1).

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 035: running these checks from `track_check` on a baked track.

---

## Files

*Changed by the story (2026-12-04; the review revise the same day).*

- `src/core/course/course_builder.gd` (routes, spans, s_main, respawn and grid invariants, sectors and fallback; BUILDER_VERSION 2; the review revise: O1-O3, F1-F8)
- `src/core/course/course_build_context.gd` (new: the SurfaceSet, vehicles and movers passed to `build()`, ADR-0004 v3.2; revise: `largest_bump_radius()`, `largest_bump_half_length()`)
- `src/core/course/course_build_settings.gd` and `assets/data/core/course_build_settings.tres` (the four owner fields; revise: `validate()` needs `lateral_scan_range_m >= sample_spacing_m`)
- `tests/unit/course/course_builder_fixtures.gd` and `tests/unit/course/course_builder_gates_test.gd` (complete legal courses, owner decision 2026-12-04; revise: bump capsule on `vehicle()`, `ground_with_hole()`, `two_line_gates()`)
- `docs/architecture/adr-0004-course-data-format.md` (v3.2 amendment, §14 signature; v3.3 notes from the review, §6, §9, §10, §14)
- `src/core/collision/mover_def.gd` (new `sweeps_point(p, r)`; the mover sweep moved here for the key_pos rule)
- `tests/unit/course/course_builder_routes_test.gd` (new, 52 tests after the revise)
- `production/epics/core-rebuild/story-052-castle-features-and-hazards.md`, `story-053-castle-items.md` (one note each)
- Evidence: `production/qa/evidence/core-rebuild-story-030/` (revise: `r6`-`r9` runs, `revise_mutants.py`, `revise_mutation_run.sh`, `revise_mutation_codes.txt`, `revise_mutation_rerun_codes.txt`, `revise_final_*`)

---

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Logic
**Required evidence**: `tests/unit/course/course_builder_routes_test.gd` — must exist and pass, with at least one test per acceptance criterion (`qa.level: full`)
**Status**: [x] Created and passing (2026-12-04)

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-029-course-builder-gates-and-keys.md`
- Unlocks: `production/epics/core-rebuild/story-031-course-progress-cursor.md`, `production/epics/core-rebuild/story-036-pipeline-pins-and-schema.md`

## Completion Notes
**Completed**: 2026-12-04
**Criteria**: 4/4 passing (none deferred)
**Deviations**: Advisory (owner decisions 2026-12-04): (1) `build()` takes a 4th argument, `CourseBuildContext` (SurfaceSet, vehicles, movers); missing input gives NOT_ASSESSED (ADR-0004 v3.2); (2) four additive CourseBuildSettings fields (respawn_drop_max_m 40, first_corner_min_m 60, first_corner_angle_deg 15, grid_spacing_margin_m 0.5) plus a `validate()` cross-check; (3) road ground uses neutral surface kinds; story 029 fixtures completed into legal courses (3 gate-0 constants updated); (4) review rules: run-up is only the gates before the speed gate, hazards inflated by the kart radius, grid spacing uses the bump capsule extent; (5) ADR-0004 v3.2 and v3.3 notes; (6) the runtime half of the gate-0 wrap test and the per-plane sector note go to stories 031/032; NV-15 class_name risk noted for pipeline stories 039/041; (7) the first final gate run aborted on a stale native DLL from story 022's in-progress work; re-run on 3027518: unit 1204/0, regression 10/10 (`close_regression/`).
**Test Evidence**: tests/unit/course/course_builder_routes_test.gd (52 tests; course suites 123/123); production/qa/evidence/core-rebuild-story-030/ (first pass 24/24 mutants; revise 59/59 mutants killed by their intended tests; `revise_final_codes.txt`: parse 0, native check 0, core_greps 0, unit 1204/0 with the golden hash; `close_regression.txt` 10/10). Commits 2de928e, de7a85b, c0508ce, 3899371, cff413e, 9b6b83d, e234c75, 4a0a219, 30a2e74.
**Reviewed by**: lead-programmer (LP-CODE-REVIEW: CONCERNS, F1-F9 fixed in the revise); qa-lead (QL-TEST-COVERAGE: GAPS, gaps 1-9 closed in 9b6b83d); engine check by godot-gdscript-specialist: no problems

## Calls beyond the design
- First pass (about 25, kept by the owner 2026-12-04, listed in the implementation report): wrapped-respawn classification; s_main projection of branch samples; route ownership; widths at sample granularity; WALL_OPENING; ramp lip height; unbaked span kinds; movers evaluated at t = 0; hazard containment by area origin; mover sweep inflated by the largest radius; footprint of 4 points; grid_behind within half a lap; first_corner by depth-first search; respawn_main limited to the branch; the fallback rule; full sector scan; `VehicleStats.radius`; `MoverDef.sweeps_point`; fixtures build their own query; story 029 test rename and WIDE_GATE_WIDTH 170 · kept 2026-12-04
- The O1 speed check starts at the branch's first gap in the ground under its centre line; with no gap the whole branch counts as run-up · kept 2026-12-04
- The F7 warning compares a cpu/item sample's distance from main's point at its `s_main` with main's half width on that side · kept 2026-12-04
- Hazard inflation is converted per axis into the area's local units (basis column lengths), so scaled areas work · kept 2026-12-04
- Grid spacing is measured in slot i's heading frame; a pair fails only when short both along and across · kept 2026-12-04
- A vertical gate forward counts as a 90° turn for the first-corner rule · kept 2026-12-04
- Bump radius and bump half length are each the maximum over all vehicles (may come from different vehicles) · kept 2026-12-04
- `wrap_s` snaps values within S_EPSILON of either end to 0.0 · kept 2026-12-04
- The mutation runner takes the lock before applying a mutant and restores the file before releasing it · kept 2026-12-04
