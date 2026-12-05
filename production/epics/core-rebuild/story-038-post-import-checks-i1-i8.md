# Story 038: Post-import checks I1-I8

> **Epic**: Core Rebuild (Phase A)
> **Status**: In Progress
> **Layer**: Core
> **Type**: Logic
> **Estimate**: M
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-05

## Context

**GDD**: none for the pipeline itself (ADR-0005 is the spec); `design/gdd/track-collision-and-surfaces.md` (§8 Acceptance Criteria) for the import refusals
**Requirement**: ADR-0005 Validation Criteria (each of I1-I15 watched failing, NOT_ASSESSED, grep); ADR-0005 checks I1 Origin, I2 Schema, I3 Fields, I4 Bounds, I5 Ids known, I6 Collision transforms, I7 Pose empties, I8 Ground winding
**Roadmap step**: `architecture.md` Phase A Sequencing step 5 (roadmap item 024: Blender track pipeline end to end). Epic story numbers are not roadmap item numbers.

**ADR Governing Implementation**: ADR-0005: Blender Track Pipeline (Accepted)
**ADR Decision Summary**: Editor-time import: a headless Blender exporter (`tools/blender/export_track.py`) writes one `.glb` with `kk_*` custom properties; a Godot `EditorScenePostImport` script (`import_script/path`, also run headless with `--import`) validates it (I1-I16) and bakes a binary `TrackPackage` (`.res`); any failed check refuses the file and names the reason. Runtime `GLTFDocument` is kept only as a future front end for user tracks.

**ADR Version**: ADR-0005 2026-11-22

**Engine**: Godot 4.8-beta3 | **Risk**: HIGH
**Engine Notes**: Open NVs closed in the pipeline stories: NV-1 (keep `art_src/.gdignore` as the real guard), NV-10, NV-15 (fresh-clone first import), NV-16 (verified; re-run). Every script the baker touches is `@tool` and loaded by `preload` path. Blender 5.3 on the platform layer.

---

## Acceptance Criteria

*Each criterion cites its source (GDD AC id, ADR Validation Criteria, or `architecture.md`).*

- [ ] **Watched failing.** On scenes built in code (meta `extras`, `ArrayMesh` surfaces), each of I1-I8 fails on a broken fixture and passes on the fixed one: a node without `kk_layer`; a schema mismatch naming the newer side; `kk_index = 1.5`; a 2,001 m vertex; an unknown material; a non-identity Ground transform; a non-orthonormal pose empty; a flipped ground triangle (ADR-0005 Validation Criteria).
- [ ] **NOT_ASSESSED.** A missing input yields NOT_ASSESSED, not PASS (ADR-0005 Validation Criteria).
- [ ] **Refusal.** Any FAIL refuses the file, names the check and reason, prints `TRACK_IMPORT RESULT FAIL` and writes no package (ADR-0005 Summary).
- [ ] **Grep.** No `get_faces()` and no `src/legacy/` reference in `src/pipeline/` (ADR-0005 Validation Criteria).

---

## Implementation Notes

- `track_post_import.gd` is an `EditorScenePostImport`; it loads core scripts by `preload("res://...")` path, never by `class_name` (NV-7).
- (a) NV-10 (owner decision 2026-12-04): the package references the visual scene as an `ext_resource`, not only a path string, after checking it creates no import cycle; a test exports selectively (`export_filter="resources"` listing the package) and asserts the visual scene is packed (story 036 evidence: `production/qa/evidence/core-rebuild-story-036/nv_reruns/`).
- (b) The baker reads key presence, not the defaulted value, for `kk_closed` (a route with header fields on both its first point and a `route_header` fails, ADR-0005 §2); the schema's `defaults` must not mask an absent key.
- (c) `TrackBaker` and `track_post_import.gd` read the schema through `TrackSchema` by `preload("res://src/pipeline/track_schema.gd")`; add a grep (tools/core_greps.sh) that no `kk_*` key list or enum is restated outside the two readers (`src/pipeline/track_schema.gd`, `tools/blender/track_schema.py`).
- (d) Provisional numbers from story 036 must be confirmed or tuned here, with the reason recorded: `min_extent_m`, `degenerate_area_m2`, `wall_route_max_dist_m`, `wall_route_max_dy_m`, `wall_flat_normal_y`, `probe_max_drop_m`, `visual_gap_max_m` (`assets/data/core/track_import_limits.tres`) and `loop_pos_m`, `loop_rot_deg`, `curve_expand_spacing_m` (`src/pipeline/track_schema.json`).

### Story 038 implementation record (2026-12-05)

**Shape.** `src/pipeline/track_checks.gd` holds pure static checks on a scene tree. Its inputs are injected
as a context Dictionary: the schema Dictionary, `TrackImportLimits`, the surface and wall-attribute names and
the source path. `src/pipeline/track_post_import.gd` is thin. It loads those inputs by `preload` path, runs
the checks, prints every line and returns `null` on a refusal. Neither script has a `class_name`, and both
are `@tool`. Output:
- `TRACK_IMPORT <PASS|FAIL|NOT_ASSESSED|WARN> <Iid> <Name>: <reason>`;
- then `TRACK_IMPORT RESULT PASS|FAIL <n> fail, <n> not assessed, <n> warn`.

Any FAIL or NOT_ASSESSED gives RESULT FAIL. Engine source at c51ff06e8 (`resource_importer_scene.cpp`)
shows how a `null` return behaves. The importer reports "Error running post-import script" and saves
nothing for that file. The fixture run confirms it: the refused files have an `.md5` and no `.scn`. This
story writes no file of its own on any path.

**Evidence of the real fixtures.** `production/qa/evidence/core-rebuild-story-038/fixture_import/` holds the
real preset tool run and `--import` in a scratch project copy, with each fixture at
`tracks/<id>/<id>.glb`:
- asymmetric_track, far_vertex and mover_track pass I1-I8;
- failing_unknown_surface FAILs I5 (`surf_not_registered`);
- a copy of asymmetric_track under `wrong_folder/` FAILs I2.

**(a) NV-10, for story 039.** Not built here. What 038 found:
- `_post_import` runs before the importer saves the scene to `.godot/imported/<name>-<hash>.scn`. The save
  happens after the script returns, in the same function (engine source above). A package saved inside
  `_post_import` therefore cannot `ext_resource` a `.scn` that does not exist yet.
- The reference has to be the `.glb` path. It resolves through the `.import` remap.
- The import cycle question is therefore whether the package becomes a dependency of the `.glb`'s own
  import. UNVERIFIED: story 039's selective-export test must show it.
- A refusal returns `null`, so the importer keeps an earlier good `.scn` (NV-5). Story 039 must delete any
  stale package on a refusal, as ADR-0005 section 4 says.

**(b) `kk_closed` by key presence.** Done in I3. A route's header fields are the schema's
`route_header.optional` keys, read by presence and never defaulted. Rules:
- they may sit on its first point (`kk_index` 0) or on one `route_header`;
- both, two headers, or a header field on a later point FAIL;
- a `main` route FAILs unless `kk_closed` is present and true. The message says "absent" or "it is false",
  so a default cannot mask it. Mutant M07 applies the schema default and is killed.

**(c) The restatement grep.** It is in `tools/core_greps.sh`. It scans `.gd` files under `src/pipeline/` and
`tools/`. A non-comment line FAILs if it holds two or more quoted `kk_*` names, or two or more quoted values
of one enum (or of `layers`). The enum lists are read from `track_schema.json`. `src/pipeline/track_schema.gd`
is allowed. A missing schema file is NOT RUN, which is a FAIL. Not scanned, and reported:
- `tools/blender/export_track.py` (story 037, .py) restates a route-key tuple at line 529 and uses
  `("ground", "walls")` layer tuples at lines 297, 336 and 352;
- `src/core/course/course_builder.gd:121` `AREA_KIND_NAMES` restates the `kk_area` enum (ADR-0004's file).

Extending the rule to them is the owners' call.

`tools/native_negative_checks.sh` `mk_tree` now gives each scratch tree a `src/pipeline/` placeholder and a
schema copy, following the story 028 placeholder pattern.

**(d) Provisional numbers.** All unchanged; no value in `track_import_limits.tres` or `track_schema.json`
was edited.

Read by I1-I8:
- `min_extent_m` = 10 m: confirmed. The fixtures' collision extents are 93.9 m, 95.3 m and 1960.2 m. A
  centimetre-unit export of the smallest of them would be 0.94 m, about ten times under the bound. A real
  kart track is longer than these fixtures.
- `degenerate_area_m2` = 1e-6 m^2: confirmed. No fixture triangle came near it (0 WARN on all four). It
  catches only collapsed triangles (1 mm x 2 mm), not small authored ones.

Not read by I1-I8. Confirmed for now against the fixtures, and story 039 re-confirms each against its own
check:
- `wall_route_max_dist_m` = 30 and `wall_route_max_dy_m` = 5 (I9): the fixture walls stand 4 m from the
  route (`ROAD_HALF_WIDTH`) and 1.5 m tall.
- `wall_flat_normal_y` = 0.5 (I9): the fixture walls are vertical (probe normal y = 0).
- `probe_max_drop_m` = 2 (I11): the fixture probe stands 0.5 m above the road.
- `visual_gap_max_m` = 0.1 (track_check, section 7): there is no fixture data for it yet.
- `loop_pos_m` = 1 mm and `loop_rot_deg` = 0.1 (exporter): they equal ADR-0005's own mover cross-check
  tolerances; the story 037 fixture movers pass at them.
- `curve_expand_spacing_m` = 1.0: equals `CourseBuildSettings.sample_spacing_m` (1.0), so expansion never
  under-samples what CourseBuilder re-samples.

No value change is proposed.

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 039: I9-I16 and the bake.

---

## Files

- `src/pipeline/track_checks.gd` (new): checks I1-I8 as pure static functions on a scene tree
- `src/pipeline/track_post_import.gd` (new): the `EditorScenePostImport` that the preset names; it loads the inputs, prints the lines and returns null on a refusal
- `tests/unit/pipeline/import_checks_i1_i8_test.gd` (new): 74 tests
- `tools/core_greps.sh`: story 038 block, three rules: no `get_faces()`, no `src/legacy/`, no `kk_*` list or enum restated
- `tools/native_negative_checks.sh`: `mk_tree` scratch trees carry `src/pipeline/` (a placeholder plus the schema)
- `production/qa/evidence/core-rebuild-story-038/`: fixture import, gates and mutation outputs

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Logic
**Required evidence**: `tests/unit/pipeline/import_checks_i1_i8_test.gd` — must exist and pass, with at least one test per acceptance criterion (`qa.level: full`)
**Status**: [x] Created: `tests/unit/pipeline/import_checks_i1_i8_test.gd` (74 tests, passing); evidence in `production/qa/evidence/core-rebuild-story-038/`

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-037-blender-exporter-and-fixtures.md`
- Unlocks: `production/epics/core-rebuild/story-039-post-import-checks-i9-i16-and-bake.md`
