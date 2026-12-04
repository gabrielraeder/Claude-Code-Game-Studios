# Story 030: CourseBuilder: routes, spans, respawn and grid checks

> **Epic**: Core Rebuild (Phase A)
> **Status**: In Progress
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

- [ ] **Routes and spans.** Routes are sampled at `sample_spacing_m`; `PAD` and `RAMP` spans come from surface kinds and `HAZARD` spans from areas (ADR-0004 §14, Validation Criteria).
- [ ] **Structure.** A line FAILs unless there is exactly one closed `main` route, gate 0 is in group 0, and there are exactly 12 grid poses, slots 0 ... 11 (Course Data AC2).
- [ ] **Respawn invariants.** Lines FAIL when a respawn's `s` exceeds the `gate_s` of a gate using it, lies across the line from its gates, or sits in a hazard, a mover's swept volume, on a pad or on a ramp; when a gate in a `min_speed` branch run-up uses a respawn off `main`; and when, on a route with a `DROP` or `OPEN_EDGE` span, a gate is more than 40 m from its respawn (Course Data AC6, AC7, AC8).
- [ ] **Grid invariants.** Lines FAIL unless every grid pose is behind gate 0 on road ground, at least 2 × the largest kart radius + margin from the others, and the first corner (first gate turning > 15° from gate 0) is at least 60 m after the line (Course Data AC9). Each line above is watched failing on a broken fixture.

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
