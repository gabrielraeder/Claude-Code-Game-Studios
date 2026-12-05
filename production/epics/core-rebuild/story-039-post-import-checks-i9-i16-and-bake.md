# Story 039: Post-import checks I9-I16 and TrackPackage bake

> **Epic**: Core Rebuild (Phase A)
> **Status**: Ready
> **Layer**: Core
> **Type**: Logic
> **Estimate**: M
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: not started (set by /dev-story)

## Context

**GDD**: none for the pipeline itself (ADR-0005 is the spec); `design/gdd/track-collision-and-surfaces.md` (§8 Acceptance Criteria) for the import refusals
**Requirement**: ADR-0005 Validation Criteria (I9-I16, bake determinism); Track Collision AC-19; ADR-0005 checks I9 Wall normals, I10 Required empties, I11 Probe, I12 Triangle budget, I13 Movers, I14 No collision nodes, I15 Course, I16 Climbable
**Roadmap step**: `architecture.md` Phase A Sequencing step 5 (roadmap item 024: Blender track pipeline end to end). Epic story numbers are not roadmap item numbers.

**ADR Governing Implementation**: ADR-0005: Blender Track Pipeline (Accepted); ADR-0002: Collision Backend and Surface Attributes (Accepted); ADR-0004: Course Data Format (Accepted)
**ADR Decision Summary**:
- ADR-0005: Editor-time import: a headless Blender exporter (`tools/blender/export_track.py`) writes one `.glb` with `kk_*` custom properties; a Godot `EditorScenePostImport` script (`import_script/path`, also run headless with `--import`) validates it (I1-I16) and bakes a binary `TrackPackage` (`.res`); any failed check refuses the file and names the reason. Runtime `GLTFDocument` is kept only as a future front end for user tracks.
- ADR-0002: Jolt, used only through `PhysicsServer3D`: a RefCounted `CollisionQuery` owns a private space and server-created shapes and bodies, freed in a fixed order; ground is one concave shape whose surface id comes from the triangle `face_index`; walls are one body with one shape per wall attribute on their own layer; queries use the 4.8 non-allocating `_into` methods; moving colliders are evaluated analytically from keyframed pose curves. Budget: collision <= 0.3 ms p95 per tick for 12 karts (spike: 0.06 ms median).
- ADR-0004: A binary `CourseData` `.res` (checkpoint gates with group ids and next links plus key groups for laps, routes with baked per-sample and span tables, item-box, respawn and 12 grid poses, oriented `areas`) is built by a `@tool` `CourseBuilder` in `src/core/course/` from a neutral `CourseAuthoring` plus a `CollisionQuery`; per-kart `CourseProgress` runs a sector cursor in O(1) amortised time and handles junctions, shortcuts, wrong-way driving and off-course flight; bots read only routes and tables, never `CollisionQuery`; mirror swaps every left/right field.

**ADR Version**: ADR-0005 2026-11-22; ADR-0002 2026-11-22; ADR-0004 2026-11-22

**Engine**: Godot 4.8-beta3 | **Risk**: HIGH
**Engine Notes**: Open NVs closed in the pipeline stories: NV-1 (keep `art_src/.gdignore` as the real guard), NV-10, NV-15 (fresh-clone first import), NV-16 (verified; re-run). Every script the baker touches is `@tool` and loaded by `preload` path. Blender 5.3 on the platform layer. Jolt 5.6.0 in 4.8. Unit tests are valid only once the main project pins Jolt. `face_index` needs the project setting the load check tests for. Use the 4.8 `_into` query methods (non-allocating); no Dictionary query forms in per-tick code. Probe evidence: `prototypes/collision-spike/out/probe_adr2.txt`.

---

## Acceptance Criteria

*Each criterion cites its source (GDD AC id, ADR Validation Criteria, or `architecture.md`).*

- [ ] **Watched failing.** Each of I9-I16 fails on a broken fixture and passes on the fixed one: a flipped wall; a missing grid slot; a probe over grass; over 160,000 triangles; a duplicate mover id; a `CollisionShape3D` node; a `CourseBuilder` FAIL; a 0.6 m ground ledge on a route (ADR-0005 Validation Criteria).
- [ ] **Import refusals.** A vertex at x = 2000.5, an unknown `surf_lava2`, a wall facing away from every route, a 0.6 m ground ledge on a route and 160,001 triangles each refuse the file with the matching I4 / I5 / I9 / I16 / I12 line (Track Collision AC-19).
- [ ] **Deterministic bake.** Baking twice gives identical arrays, and a shuffled node order gives identical arrays (ADR-0005 Validation Criteria).
- [ ] **Package.** The baked `TrackPackage` `.res` holds `TrackCollisionData`, `CourseData`, the visual scene and the theme, plus `source_sha256` and a `bake_key` that hashes LF-normalised text inputs (ADR-0005; commit 0b12cc5).

---

## Implementation Notes

- I9 runs after the `CourseAuthoring` parse; I15 calls `CourseBuilder.build` (ADR-0004 §14).
- I16 enforces ADR-0003's step-up rule (`max_step_up` = `probe_lift`, 0.5 m).
- (d) Provisional numbers from story 036 must be confirmed or tuned here, with the reason recorded: those this story's checks use (`wall_route_max_dist_m`, `wall_route_max_dy_m`, `wall_flat_normal_y` for I9; `probe_max_drop_m` for I11; `visual_gap_max_m` for the mesh track_check) in `assets/data/core/track_import_limits.tres`.

- **From story 038 (review E1 and L4, 2026-12-05).**
  - **A refused first import leaves a dangling `.import`.** `_post_import` returns null, the importer returns
    OK and writes `<file>.glb.import` pointing at a `.scn` that does not exist.
  - **A plain `--import` does not re-run the checks.** A later run does nothing until the source or its
    options change. Story 038's evidence shows both: `fixture_import/` in its evidence folder.
  - **`tools/track_build.sh` must force the reimport.** Delete the track's `.godot/imported/<name>-<md5>.md5`
    and `.godot/editor/filesystem_cache10` (ADR-0005 section 4).
  - **`tools/track_build.sh` and CI read the result in one fixed way.** They read only an anchored
    `^TRACK_IMPORT RESULT` line, and exactly one per track. A missing line, or more than one, is a failure.
    Story 038 escapes control characters in every message, so scene text cannot print a second RESULT line.
  - **Stale packages.** On every refusal, this story also deletes the stale `*.track.res` (ADR-0005
    section 4). It needs an acceptance test: a refusal after a good import leaves no package.

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 040: `TrackLoader`.

---

## Files

*Planned; `/dev-story` replaces this list with the files it changed.*

- `src/pipeline/track_checks.gd` (I9-I16), `src/pipeline/track_package.gd`, `src/pipeline/track_baker.gd` (new)
- `tests/unit/pipeline/import_checks_i9_i16_test.gd`, `tests/unit/pipeline/track_bake_test.gd` (new)

---

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Logic
**Required evidence**: `tests/unit/pipeline/import_checks_i9_i16_test.gd`, `tests/unit/pipeline/track_bake_test.gd` — must exist and pass, with at least one test per acceptance criterion (`qa.level: full`)
**Status**: [ ] Not yet created

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-038-post-import-checks-i1-i8.md`
- Unlocks: `production/epics/core-rebuild/story-040-track-loader-and-build-script.md`
