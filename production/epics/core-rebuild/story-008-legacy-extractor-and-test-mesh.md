# Story 008: Legacy track extractor and generator-baked test mesh

> **Epic**: Core Rebuild (Phase A)
> **Status**: Complete
> **Layer**: Foundation
> **Type**: Integration
> **Estimate**: M
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-03

## Context

**GDD**: `design/gdd/track-collision-and-surfaces.md` (§8 Acceptance Criteria)
**Requirement**: ADR-0004 §15 (one extractor, consumer 1: the `tools/` test builder); `architecture.md` Test Harness (spline-vs-mesh equivalence over ~100k samples); ADR-0003 Migration Plan step 5 (the parity harness needs the generator bake path)
**Roadmap step**: `architecture.md` Phase A Sequencing step 2-3 (the generator-baked test mesh the kart is driven on). Epic story numbers are not roadmap item numbers.

**ADR Governing Implementation**: ADR-0004: Course Data Format (Accepted); ADR-0002: Collision Backend and Surface Attributes (Accepted); ADR-0005: Blender Track Pipeline (Accepted)
**ADR Decision Summary**:
- ADR-0004: A binary `CourseData` `.res` (checkpoint gates with group ids and next links plus key groups for laps, routes with baked per-sample and span tables, item-box, respawn and 12 grid poses, oriented `areas`) is built by a `@tool` `CourseBuilder` in `src/core/course/` from a neutral `CourseAuthoring` plus a `CollisionQuery`; per-kart `CourseProgress` runs a sector cursor in O(1) amortised time and handles junctions, shortcuts, wrong-way driving and off-course flight; bots read only routes and tables, never `CollisionQuery`; mirror swaps every left/right field.
- ADR-0002: Jolt, used only through `PhysicsServer3D`: a RefCounted `CollisionQuery` owns a private space and server-created shapes and bodies, freed in a fixed order; ground is one concave shape whose surface id comes from the triangle `face_index`; walls are one body with one shape per wall attribute on their own layer; queries use the 4.8 non-allocating `_into` methods; moving colliders are evaluated analytically from keyframed pose curves. Budget: collision <= 0.3 ms p95 per tick for 12 karts (spike: 0.06 ms median).
- ADR-0005: Editor-time import: a headless Blender exporter (`tools/blender/export_track.py`) writes one `.glb` with `kk_*` custom properties; a Godot `EditorScenePostImport` script (`import_script/path`, also run headless with `--import`) validates it (I1-I16) and bakes a binary `TrackPackage` (`.res`); any failed check refuses the file and names the reason. Runtime `GLTFDocument` is kept only as a future front end for user tracks.
- ADR-0004 §15: one extractor, `tools/legacy_track_export.gd`, runs the frozen `TrackModel` headless and writes neutral JSON outside `assets/`; consumer 1 is a `tools/` test builder producing `TrackCollisionData` plus `CourseAuthoring`; consumer 2 is `tools/blender/legacy_to_blend.py`. Proposed amendment text: tools may run or read the frozen game; nothing under `src/` may load them; their output carries no `src/legacy` reference; they are retired at A3.

**ADR Version**: ADR-0004 2026-11-22; ADR-0002 2026-11-22; ADR-0005 2026-11-22

**Engine**: Godot 4.8-beta3 | **Risk**: HIGH
**Engine Notes**: The `.res` round trip and cache identity are VERIFIED by probe (`prototypes/collision-spike/out/probe_adr45_*`). Scripts the baker touches are `@tool` and loaded by `preload("res://...")` path, not `class_name` (ADR-0005 NV-7). Jolt 5.6.0 in 4.8. Unit tests are valid only once the main project pins Jolt. `face_index` needs the project setting the load check tests for. Use the 4.8 `_into` query methods (non-allocating); no Dictionary query forms in per-tick code. Probe evidence: `prototypes/collision-spike/out/probe_adr2.txt`.

---

## Acceptance Criteria

*Each criterion cites its source (GDD AC id, ADR Validation Criteria, or `architecture.md`).*

- [ ] **Extractor.** `tools/legacy_track_export.gd` runs the frozen `TrackModel` headless for Castle Circuit and Dungeon Depths and writes neutral JSON outside `assets/`; the JSON contains no `src/legacy` reference (grep) (ADR-0004 §15).
- [ ] **Consumer 1, collision half.** `tools/legacy_test_bake.gd` builds `TrackCollisionData` (ground with surface ids, walls per wall attribute, movers) for both tracks from the JSON; a `CollisionQuery` builds from each and passes the story-006 load checks.
- [ ] **Spline-vs-mesh equivalence.** Over about 100k samples on Castle Circuit, height, surface id and wall offset from the mesh are compared with the frozen spline; the tolerances are set and recorded by this story, and the report is retained (`architecture.md` Test Harness).
- [ ] **Boundary.** `tools/core_greps.sh` gains a rule: nothing under `src/` (outside `src/legacy/`) loads the extractor, its output or `src/legacy/`; both tools are listed for retirement at A3 (story 065).

---

## Implementation Notes

- The ADR-0001 §9 amendment (tools may run or read the frozen game) was approved by the owner on 2026-11-22.
- Output location: a gitignored folder outside `assets/` (for example `build/legacy_tracks/`), never imported by Godot.
- The `CourseAuthoring` half of consumer 1 is story 034 (it needs `CourseBuilder`).

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 034: the `CourseAuthoring` half and the course equivalence oracle.
- Story 042 / 061: consumer 2, `legacy_to_blend.py`.

---

## Files

Changed by the story (commits `wip: ... (core-rebuild story 008)`, rounds 1-18):

- Code (debug tools, retired at A3 by story 065):
  - `tools/legacy_track_export.gd` (new): the extractor, frozen `TrackModel` to the neutral JSON in `build/legacy_tracks/` (gitignored).
  - `tools/legacy_test_bake.gd` (new): the generator bake, JSON to `TrackCollisionData`, with its runner checks (I12 budget, watertight deck, seam and step casts, footprint sweep, wall-chord closure, mesh hash).
  - `tools/legacy_bake_tri_dump.gd` (new): triangle dump of a bake, for triage.
- Tools:
  - `tools/spline_mesh_equivalence.gd` (new): the spline-vs-mesh equivalence run, gate and planted negatives (`--plant=no-walls|snap-wall|flare-edge|zone-lift`).
  - `tools/spline_mesh_equivalence_allow.json` (new): the allow-list of step-position residues (2 entries).
  - `tools/core_greps.sh`: the legacy-tools rule (`legacy_paths`; it landed in commit eadd8ab).
- Test:
  - `tests/integration/collision/generator_bake_test.gd` (new).
- Evidence: `production/qa/evidence/core-rebuild-story-008/` (see Test Evidence).

---

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Integration
**Required evidence**: `tests/integration/collision/generator_bake_test.gd` — must exist and pass; run outputs and reports retained in `production/qa/evidence/core-rebuild-story-008/`
**Status**: [x] Created and passing (round 18, 2026-12-03). Retained evidence in `production/qa/evidence/core-rebuild-story-008/`:
- `gdunit_generator_bake_test.txt`: the gdUnit run of `generator_bake_test.gd`.
- `bake_run.txt`: two full bakes (Castle, Dungeon); every runner check passes and the mesh hashes match across the runs.
- `equivalence_report.md`, `equivalence_run.txt`: the equivalence report and run (exit 0; gated rows, allow-list, the opening flare zone and the decision paragraph).
- Planted negatives (each must fail): `equivalence_planted_no_walls.txt`, `equivalence_planted_snap_wall.txt`, `equivalence_planted_flare_edge.txt`, `equivalence_planted_zone_lift.txt`.
- `core_greps_real.txt`, `core_greps_planted.txt`: the legacy-tools grep rule and its planted fail.
- `extract_run.txt`: the extractor run.
- `flare_parity.txt` (script `flare_parity.py.txt`): the flare walls against the frozen-race traces, for story 026.
- `STATE.md`: the round-by-round record (rounds 1-18).

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-006-collision-load-checks-and-mirror.md`; owner approval of the ADR-0001 §9 amendment (ADR-0004 §15)
- Unlocks: `production/epics/core-rebuild/story-026-parity-run-rebuilt-kart.md`, `production/epics/core-rebuild/story-034-generator-course-equivalence.md`

## Completion Notes
**Completed**: 2026-12-03
**Criteria**: 4/4 passing (none deferred)
**Deviations**: Advisory, logged as tech debt by the owner 2026-12-03: (1) `tools/legacy_test_bake.gd` is 2,757 lines with seven functions over 40 lines and no REFINE_DEPTH canary (TD-013, updated; split before story 034); (2) `_zone_subtract` does not count pieces dropped at or below AREA_EPS (tools/legacy_test_bake.gd:2351) (TD-017); (3) `_cell_inset` gives no skirt to a wall just past OPEN_EPS (:1650), left to the deck-edge band gate (TD-017); (4) the hint-switch snap rule is inert (all its samples are inside the opening flare zone) and its planted negative predates round 18 (TD-018); (5) no automated extractor test, by design (re-run evidence `close-extract-determinism-2026-12-03.txt` instead); (6) ADR-0004 lines 16 and 413 still said the ADR-0001 §9 amendment was pending (fixed in this close); (7) story 065's Removed criterion omits `spline_mesh_equivalence.gd`, its allow-list and `legacy_bake_tri_dump.gd` (TD-019). Carried to story 026: mine_rail floor_drag_mult, E-25, junction walls dropped, sphere contact on doubled layers, centroid-classified triangles (7 Castle / 29 Dungeon); Dungeon has no equivalence run.
**Test Evidence**: tests/integration/collision/generator_bake_test.gd (22/22); production/qa/evidence/core-rebuild-story-008/ (equivalence_report.md, bake_run.txt, planted negatives, close-extract-determinism-2026-12-03.txt, close-core-greps-2026-12-03.txt)
**Reviewed by**: lead-programmer (LP-CODE-REVIEW: CONCERNS, closed and logged as tech debt by the owner 2026-12-03); qa-lead (QL-TEST-COVERAGE: GAPS, advisory)

## Calls beyond the design
- Tolerances (tools/spline_mesh_equivalence.gd:113-118, :71): height 0.05 m on held samples and the deck-edge band; wall 0.05 m along the ray with a 0.001 m probe; surface exact outside a 0.25 m band; ramp-edge band and drawbridge deck not gated · kept 2026-12-03
- Allow-list of 2 frozen step residues, matched within 0.001 m, stale entries fail (tools/spline_mesh_equivalence_allow.json; tools/spline_mesh_equivalence.gd:52) · kept 2026-12-03
- Samples (tools/spline_mesh_equivalence.gd:56-69): 90,000 deck plus 10,000 zone (R2 sequence), walls every 0.25 m, Castle only · kept 2026-12-03
- Opening flare zone (tools/legacy_test_bake.gd:148-149, :2579; tools/spline_mesh_equivalence.gd:686): a wall offset change over 5 m at an opening, walls blended in 4 pieces, reported not gated · kept 2026-12-03
- Snap rule at 5 m, inert since round 17 (tools/spline_mesh_equivalence.gd:88) · kept 2026-12-03
- Road wall attribute is the nearest scrape_drag_mult; fences use standard (tools/legacy_test_bake.gd:743, :1077, :225) · kept 2026-12-03
- Wall height: 2.0 m over and 0.5 m under the edge (tools/legacy_test_bake.gd:79-80) · kept 2026-12-03
- Openings and fences (tools/legacy_test_bake.gd:85, :2585, :2669): opening walls at the widened offset; no chord clip near openings; junction walls dropped 0.05 m inside another corridor; a straddling fence keeps its off-deck part · kept 2026-12-03
- Zone ground clipped by deck cells inset 2 mm, plus a 0.03 m skirt on walled edges (tools/legacy_test_bake.gd:102, :118, :1648, :2240-2367) · kept 2026-12-03
- Movers (tools/legacy_test_bake.gd:40, :58-60, :183; tools/legacy_track_export.gd:32, :35): drawbridge deck as a solid mover box; portcullis as a solid grille, half-thickness at least 0.1 m; barrel and burst non-solid; cart per the frozen solid_body; keys at every 60 Hz tick, static movers 1 s with 2 keys · kept 2026-12-03
- Floor, ramp, probe (tools/legacy_test_bake.gd:48, :89, :76, :99, :165): floor at ground_y with a 20 m margin; ramp wedge 5 mm over the deck; load probe 2 m over the main start with a 4 m drop · kept 2026-12-03
- Meshing and check constants (tools/legacy_test_bake.gd:71-72, :128-165, :201-218; tools/spline_mesh_equivalence.gd:80-140): cells 1.5 × 2.5 m; refine 5 mm to depth 4 and 6; wall and deck-edge refine 5 mm at depth 4; owner splits past depth 4 only for edges of at least 0.25 m over a step above 0.05 m; the seam, footprint and closure probe constants · kept 2026-12-03
