# Story 042: Castle Circuit .blend bootstrap (legacy consumer 2)

> **Epic**: Core Rebuild (Phase A)
> **Status**: Blocked — owner decisions: three ADR amendment proposals (docs/architecture/proposals/adr-0004-per-track-first-corner.md, adr-0005-i9-wall-route-distance.md, adr-0005-i16-shared-edge-miss.md); AC1 and AC3 pass, AC4 passes except the package half, AC2 refused on I9, first corner and I16 only
> **Layer**: Core
> **Type**: Integration
> **Estimate**: M
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-06

## Context

**GDD**: `design/gdd/course-data.md` (§8 Acceptance Criteria); `design/gdd/track-collision-and-surfaces.md` (§8 Acceptance Criteria)
**Requirement**: ADR-0004 §15 (consumer 2); ADR-0005 Migration Plan (Legacy tracks); Course Data AC1
**Roadmap step**: `architecture.md` Phase A Sequencing step 6 (roadmap item 025: Castle Circuit rebuilt). Epic story numbers are not roadmap item numbers.

**ADR Governing Implementation**: ADR-0005: Blender Track Pipeline (Accepted); ADR-0004: Course Data Format (Accepted)
**ADR Decision Summary**:
- ADR-0005: Editor-time import: a headless Blender exporter (`tools/blender/export_track.py`) writes one `.glb` with `kk_*` custom properties; a Godot `EditorScenePostImport` script (`import_script/path`, also run headless with `--import`) validates it (I1-I16) and bakes a binary `TrackPackage` (`.res`); any failed check refuses the file and names the reason. Runtime `GLTFDocument` is kept only as a future front end for user tracks.
- ADR-0004: A binary `CourseData` `.res` (checkpoint gates with group ids and next links plus key groups for laps, routes with baked per-sample and span tables, item-box, respawn and 12 grid poses, oriented `areas`) is built by a `@tool` `CourseBuilder` in `src/core/course/` from a neutral `CourseAuthoring` plus a `CollisionQuery`; per-kart `CourseProgress` runs a sector cursor in O(1) amortised time and handles junctions, shortcuts, wrong-way driving and off-course flight; bots read only routes and tables, never `CollisionQuery`; mirror swaps every left/right field.

**ADR Version**: ADR-0005 2026-11-22; ADR-0004 2026-11-22

**Engine**: Godot 4.8-beta3 | **Risk**: HIGH
**Engine Notes**: Open NVs closed in the pipeline stories: NV-1 (keep `art_src/.gdignore` as the real guard), NV-10, NV-15 (fresh-clone first import), NV-16 (verified; re-run). Every script the baker touches is `@tool` and loaded by `preload` path. Blender 5.3 on the platform layer. The `.res` round trip and cache identity are VERIFIED by probe (`prototypes/collision-spike/out/probe_adr45_*`). Scripts the baker touches are `@tool` and loaded by `preload("res://...")` path, not `class_name` (ADR-0005 NV-7).

---

## Acceptance Criteria

*Each criterion cites its source (GDD AC id, ADR Validation Criteria, or `architecture.md`).*

- [x] **Bootstrap.** `tools/blender/legacy_to_blend.py` builds `art_src/tracks/castle_circuit/castle_circuit.blend` from the extractor JSON: ground with surface materials, walls with `wall_<name>` materials, movers, checkpoint, respawn, grid and item-box empties, and routes as curves (ADR-0004 §15).
- [ ] **Through the pipeline.** `tools/track_build.sh castle_circuit` imports it with no FAIL and no NOT_ASSESSED line, and the package loads (Course Data AC1).
- [x] **Matches the generator course.** Gate positions, route samples and surface ids match the story-034 generator course within that story's tolerance, and the mesh `track_check` passes (story 035).
- [ ] **Boundary.** The `.blend` and package carry no `src/legacy` reference; the script is listed for retirement at A3 (story 065).

---

## Implementation Notes

- Do not start until the owner approves the ADR-0001 §9 amendment (ADR-0004 §15).
- From here on Castle Circuit ships only through the Blender pipeline (ADR-0005).
- From story 037 (owner decision 2026-12-05): the exporter's `--auto-gates <N>` option (ADR-0005 §3: a generated checkpoint gate every N metres along `main`, an authored gate in the same stretch overriding it; key groups never generated) was not built in story 037 and is deferred to this story, the first to need gates on a real track. Build it in `tools/blender/export_track.py` with tests if the bootstrap uses generated gates; otherwise record why the authored gates suffice.

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 061: Dungeon Depths bootstrap.
- Story 052: re-authoring hazards beyond what the JSON carries.

---

## Files

*Changed by this story (2026-12-06).*

- `tools/legacy_blend_source.gd` (+ `.uid`, new): extractor JSON to the blend-source JSON through the story-034 generator-course path
- `tools/blender/legacy_to_blend.py` (new): blend source to `art_src/tracks/castle_circuit.blend`
- `tools/legacy_blend_compare.gd` (+ `.uid`, new): the exported `.glb` against the generator course and the blend source (AC3)
- `tools/blender/legacy_blend_audit.py` (new): `.blend` inventory and `src/legacy` boundary scan (AC1, AC4)
- `tools/core_greps.sh`: `legacy_paths` gains the story-042 tool names
- `art_src/tracks/castle_circuit.blend` (new; flat path, decision D4)
- `assets/tracks/core/castle_circuit/castle_circuit.glb`, `castle_circuit.glb.import` (new)
- `tests/integration/pipeline/castle_bootstrap_test.gd` (+ `.uid`, new)
- `docs/architecture/proposals/adr-0004-per-track-first-corner.md`, `adr-0005-i9-wall-route-distance.md`, `adr-0005-i16-shared-edge-miss.md` (new), `docs/architecture/proposals/README.md` (index lines)
- `production/epics/core-rebuild/story-065-legacy-retirement.md` ("Retire at A3" list)
- `production/qa/evidence/core-rebuild-story-042/` (run of record, gates, mutation, diagnosis)

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Integration
**Required evidence**: `tests/integration/pipeline/castle_bootstrap_test.gd` — must exist and pass; run outputs and reports retained in `production/qa/evidence/core-rebuild-story-042/`
**Status**: [x] Created, 9 tests, passing (AC2 asserted as its blocked FAIL); evidence README `production/qa/evidence/core-rebuild-story-042/README.md`

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-035-mesh-track-check.md`, `production/epics/core-rebuild/story-041-fresh-clone-import-and-test-track.md`; owner approval of the ADR-0001 §9 amendment (ADR-0004 §15)
- Unlocks: `production/epics/core-rebuild/story-050-castle-race-clock-registry-tick.md`, `production/epics/core-rebuild/story-061-dungeon-blend-bootstrap.md`

---

## Progress Notes (2026-12-06, story ends Blocked on AC2)

Evidence: `production/qa/evidence/core-rebuild-story-042/README.md`. Suite: `tests/integration/pipeline/castle_bootstrap_test.gd`.

**AC status.** AC1 met (audit inventory). AC2 **blocked**: `tools/track_build.sh castle_circuit` refuses the file on I9 (1511 lines), I15.first_corner and I16 only, each traced to frozen geometry against a rule, each with an ADR amendment proposal awaiting the owner; the AC2 test asserts that refusal and flips when a proposal is decided. AC3 met with the story-034 first-corner waiver (`tools/legacy_blend_compare.gd --settings=waived`; a measurement, no package). AC4 met for the `.blend`, the `.glb` and the `.glb.import`; the package part waits for AC2 (no package is built while the import refuses), and the tools are listed in story 065's "Retire at A3".

**Diagnoses of the refusal (none is a conversion fault).**
- I9: all `walls_standard`; every face has a route sample in front of it at 30-70.51 m, none within `wall_route_max_dist_m` 30 m (the frozen track's wide openings). Flipping would make them face away from their road (walls are one-sided at run time). Proposal `docs/architecture/proposals/adr-0005-i9-wall-route-distance.md`.
- I15.first_corner: gate 7 at s 35.014 m under the shipped 60 m; the pipeline has no per-track settings (one `course_build_settings.tres`); the story-034 waiver lives only in `tools/parity/course_equivalence.json`. Proposal `docs/architecture/proposals/adr-0004-per-track-first-corner.md`.
- I16: main sample 971 lies on a shared deck edge; the single straight-down cast misses the deck and reads the floor 5.83 m below, in the pipeline and the generator query alike; ±1 mm hits the deck. The kart's ground probes use the same single cast. Proposal `docs/architecture/proposals/adr-0005-i16-shared-edge-miss.md`.
- Compare item "main last sample 0.1458 m = lap_length -0.1458 m": explained. The exporter re-samples each route curve uniformly (`curve_expand_spacing_m` 1.0, `export_track.py` `_resample`), which cuts the 922-point main polyline's corners: closed length 1145.8748 -> 1145.7290 m, exactly -0.1458 m; the s deficit accumulates to the lap end. Within the 3.22 m tolerance.

**Decisions, each kept 2026-12-06 (Claude, under owner delegation; for owner review).**
- D3: the import keeps the shipped `first_corner_min_m` 60 m; the expected I15.first_corner FAIL is reported, not loosened.
- D4: flat source path `art_src/tracks/castle_circuit.blend` (ADR-0005 §1, `track_build.sh`, `make_test_track` use `art_src/tracks/<id>.blend`), not the Files list's `art_src/tracks/castle_circuit/castle_circuit.blend`.
- D5: no new settings field; first-corner proposal written; story ends Blocked.
- D6: the 82 exactly vertical `trick_ramp` ground faces (the one wedge's sides and lip) go to a Visual mesh `visual_trick_ramp_vertical_faces` (`tools/legacy_blend_source.gd`, `tools/blender/legacy_to_blend.py`). They are inert in the generator (down rays never hit vertical faces; the wall sweep sees the walls layer only). The collision is the generator's minus those 82 triangles (`compare.surfaces`: generator bake 60231 = 60149 + 82).
- D7: I9 faces and limit unchanged; proposal written.
- D8: I16 geometry and check unchanged; proposal written, with a recommended engine-programmer measurement story for the run-time probe.

**Other calls (own, for review).**
- Gates: the bootstrap uses the generator's 253 authored gates, so `export_track.py --auto-gates` was not built: the authored gates reproduce the generator course exactly (`compare.gates` origin 0.0000 m), and generated gates could only diverge from it.
- No item-box empties: the frozen Castle has none (blend source 0; the import WARNs I10).
- `tools/blender/legacy_blend_audit.py` (new): AC1 inventory and AC4 scan of the decompressed `.blend` (Blender 5 saves zstd), its ID names and string properties, the whole `.glb` and the `.glb.import`; a planted copy proves it can FAIL.
- `tools/core_greps.sh`: `legacy_paths` gains the story-042 tool names, so nothing under `src/` may load them either.
- The suite reads stamped retained outputs (story 035 precedent): the real-track chain takes minutes and needs Blender.

### Coordinator decisions D1-D2 (2026-12-06)

- D1: started with story 041 not Complete (it ran in parallel; now In Review) and story 034 Blocked (its defect is the native CourseProgress fork lane, not geometry); AC3 uses story 034's comparison tolerances. Accepted dependency risk, kept 2026-12-06 (Claude, under owner delegation; for owner review).
- D2: no `--auto-gates`: the 253 authored gates from the extractor reproduce the generator course exactly (origin difference 0.0000 m). Kept 2026-12-06 (Claude, under owner delegation; for owner review).
- Status set to Blocked by the coordinator; reviews (LP, QA, engine) follow.
