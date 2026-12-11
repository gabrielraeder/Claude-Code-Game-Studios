# Story 038: Post-import checks I1-I8

> **Epic**: Core Rebuild (Phase A)
> **Status**: Complete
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

- [x] **Watched failing.** On scenes built in code (meta `extras`, `ArrayMesh` surfaces), each of I1-I8 fails on a broken fixture and passes on the fixed one: a node without `kk_layer`; a schema mismatch naming the newer side; `kk_index = 1.5`; a 2,001 m vertex; an unknown material; a non-identity Ground transform; a non-orthonormal pose empty; a flipped ground triangle (ADR-0005 Validation Criteria).
- [x] **NOT_ASSESSED.** A missing input yields NOT_ASSESSED, not PASS (ADR-0005 Validation Criteria).
- [x] **Refusal.** Any FAIL refuses the file, names the check and reason, prints `TRACK_IMPORT RESULT FAIL` and writes no package (ADR-0005 Summary).
- [x] **Grep.** No `get_faces()` and no `src/legacy/` reference in `src/pipeline/` (ADR-0005 Validation Criteria).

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

### Story 038 revise record (2026-12-05; reviews LP CONCERNS, QL GAPS, engine minor)

**Close blockers (QL)**
- **B1.** The fixture import re-ran on HEAD with a forced reimport, in `revise/fixture_import/`:
  - `head.txt` records HEAD, the clean-tree check and the sha256 of the scripts;
  - `summary.txt` gives the RESULT lines per phase.
  The old a/b runs are marked superseded (`fixture_import/README.md`).
- **B2.** Full `tests/unit`, `tests/integration/pipeline`, `core_greps` and `regression.sh` (which runs
  `native_negative`) re-ran on HEAD. Each file starts with the HEAD and clean-tree lines, under
  `revise/`. The lock-first mutation script is kept as `revise/mutate.py`.

**Lead programmer (LP)**
- **L1.** The restatement grep now works on bracket literals.
  - The unit is a `[...]` or `{...}` span, followed across lines and read outside strings and comments; a
    trailing `#` comment is never read.
  - A span FAILs on two or more distinct quoted `kk_*` names, or two or more values of one schema enum (or
    `layers`). Pairs in separate expressions, and generic words from different enums, pass.
  - NOT RUN when any enum in the schema is not a one-line array.
  - The integration test plants single-line, multi-line, enum and allowed cases.
- **L2.** These functions are split into helpers: `_node_field_problems` (`_allowed_keys`,
  `_required_keys`, `_key_value_problems`), `_route_problems` (`_collect_routes`), `check_i4_bounds`
  (`_node_bound_problems`, `_extent_problem`), `check_i5_ids_known` (`_mesh_material_problems`,
  `_course_id_problems`) and `check_i8_ground_winding` (`_mesh_winding`, `_tally_triangle`).
- **L3.** NaN and inf fail closed:
  - I4: the bounds and the extent;
  - I6: a non-finite transform FAILs, and the comparison is inverted;
  - I7: a non-finite basis or key quaternion FAILs, and the comparisons are inverted;
  - I8: a non-finite vertex FAILs, and the winding test is inverted.
  Each has a test.
- **L4.** Every printed message goes through `printable()`, which escapes control characters. A test shows
  that a node name or `kk_track_id` holding a line break cannot forge a RESULT line. The rule for CI and
  `track_build.sh` (read one anchored `^TRACK_IMPORT RESULT` line) is in story 039's notes.
- **L5.** I8 counts the triangles that were winding-tested. Zero tested gives NOT_ASSESSED, and the PASS
  text uses the tested count.
- **L6.** The grep patterns are now `get_faces\b` and `src/legacy\b`.
- **L7.** There is one parser, `parse_mover_keys()`, shared by I7 and story 039's I13.
- **L8.** The grep tests moved to `tests/integration/pipeline/import_checks_greps_test.gd`. The scratch path
  is per process, and `after_test` removes it.
- **L11.** Recorded as TD-028: extend the rule to `tools/blender/*.py` and `course_builder.gd`
  `AREA_KIND_NAMES`.

**Engine review**
- **E1.** The evidence script forces the reimport and records the dangling `.import` after a refused first
  import (`import_remap_after_first.txt`). Story 039's notes now carry the `track_build.sh` force, the
  missing-RESULT failure and the stale-package delete.
- **E6.** Joins take a `PackedStringArray`, and the index array is a typed `PackedInt32Array`.
- **New finding (4.8-beta3).** `Mesh` has no `surface_get_primitive_type` for scripts; only `ArrayMesh`
  does. `primitive_type()` reads it from an ArrayMesh, which an imported mesh is, and treats any other mesh
  as triangles. Test G7 uses a script Mesh with 4 vertices, because an ArrayMesh would refuse to build one.

**QA (QL) gaps.** G1-G8 are tests `test_g1_*` .. `test_g8_*`, each with a mutant killed
(`revise/mutation.txt`).

**Tech debt.** TD-014 gains the story 038 `item_net` occurrence, and TD-028 is new.

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 039: I9-I16 and the bake.

---

## Files

- `src/pipeline/track_checks.gd` (new): checks I1-I8 as pure static functions on a scene tree, plus `parse_mover_keys()` and `printable()`
- `src/pipeline/track_post_import.gd` (new): the `EditorScenePostImport` that the preset names; it loads the inputs, prints the lines and returns null on a refusal
- `tests/unit/pipeline/import_checks_i1_i8_test.gd` (new): 89 tests
- `tests/integration/pipeline/import_checks_greps_test.gd` (new, revise L8): 5 grep tests
- `tools/core_greps.sh`: story 038 block, three rules: `get_faces\b`, `src/legacy\b`, and the bracket-span `kk_*` / enum restatement rule
- `tools/native_negative_checks.sh`: `mk_tree` scratch trees carry `src/pipeline/` (a placeholder plus the schema)
- `docs/tech-debt-register.md`: TD-028 added, TD-014 occurrence added
- `production/epics/core-rebuild/story-039-post-import-checks-i9-i16-and-bake.md`: notes from E1 and L4
- `production/qa/evidence/core-rebuild-story-038/`: fixture import, gates and mutation outputs (`revise/` holds the outputs on HEAD)

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Logic
**Required evidence**: `tests/unit/pipeline/import_checks_i1_i8_test.gd` — must exist and pass, with at least one test per acceptance criterion (`qa.level: full`)
**Status**: [x] Created and passing (2026-12-05): `tests/unit/pipeline/import_checks_i1_i8_test.gd` (89 tests) and `tests/integration/pipeline/import_checks_greps_test.gd` (5 tests); evidence in `production/qa/evidence/core-rebuild-story-038/revise/`

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-037-blender-exporter-and-fixtures.md`
- Unlocks: `production/epics/core-rebuild/story-039-post-import-checks-i9-i16-and-bake.md`

## Completion Notes
**Completed**: 2026-12-05
**Criteria**: 4/4 passing (none deferred)
**Deviations**: None. Advisory notes: (1) the restatement grep does not scan `tools/blender/*.py` or `course_builder.gd` `AREA_KIND_NAMES`; recorded as TD-028; (2) NV-10 is not built here, and what 038 found is handed to story 039 (Implementation record (a)); (3) a refused first import leaves a dangling `.import` (engine review F1, `revise/fixture_import/import_remap_after_first.txt`); the `track_build.sh` force, the missing-RESULT failure and the stale-package delete are in story 039's notes; (4) no provisional number was changed (Implementation record (d)).
**Test Evidence**: tests/unit/pipeline/import_checks_i1_i8_test.gd (89 tests; at least one per criterion: watched failing `test_i1_node_without_kk_layer_fails`, `test_i2_newer_file_schema_names_the_file_as_newer`, `test_i3_non_integral_index_fails`, `test_i4_vertex_at_2001_m_fails_and_1999_m_passes`, `test_i5_unknown_surface_material_fails`, `test_i6_non_identity_ground_transform_fails`, `test_i7_skewed_pose_empty_fails`, `test_i8_flipped_ground_triangle_fails_with_count_and_blender_centre`, each against `test_good_scene_passes_every_check`; NOT_ASSESSED `test_na_*` (9 tests, e.g. `test_na_missing_schema_is_not_assessed_not_pass`); refusal `test_refusal_names_the_check_and_reason_and_prints_result_fail`, `test_refusal_on_not_assessed_alone`, `test_post_import_refuses_by_returning_null_and_the_checks_write_no_file`) and tests/integration/pipeline/import_checks_greps_test.gd (grep `test_grep_rules_pass_on_the_repo`, `test_grep_rules_fail_on_planted_lines`, and 3 restatement-rule tests); production/qa/evidence/core-rebuild-story-038/revise/, every file on HEAD f504a83 with a clean-tree line: unit_full.txt (1453/1453, 0 failures; the story suite 89/89), integration_pipeline.txt (98/98), core_greps.txt (exit 0; `get_faces`, `src/legacy` and the restatement rule pass), regression.txt and regression/ (10/10, one known TD-011 warning), fixture_import/ (forced reimport on HEAD: asymmetric_track, far_vertex and mover_track PASS, failing_unknown_surface FAILs I5, the `wrong_folder/` copy FAILs I2; summary.txt), mutation.txt (34 mutants KILLED, each with its named killer) with mutate.py. One more mutant, the 20-line cap in `format_lines`, was applied when a session died and left in the tree; it was restored to HEAD at 16:30 with no recorded result, so its killer (`test_refusal_caps_lines_per_check_and_counts_the_rest`) was not recorded for it. Earlier outputs in the story's evidence folder are superseded (`fixture_import/README.md`). Commits 44f5ed9, f504a83, eaadf42, 7fc5ace.
**Reviewed by**: lead-programmer (LP-CODE-REVIEW, CONCERNS), qa-lead (QL-TEST-COVERAGE, GAPS with close blockers B1 and B2) and engine check by godot-gdscript-specialist (no wrong 4.8 API; F1 handed to story 039's notes); their findings were closed in the revise f504a83 (Story 038 revise record), and the owner kept all own calls on 2026-12-05

## Calls beyond the design
- A refusal returns `null` from `_post_import`, so the importer saves nothing for the file (`track_post_import.gd` `_post_import`) · kept 2026-12-05
- Output is `TRACK_IMPORT <PASS|FAIL|NOT_ASSESSED|WARN> <Iid> <Name>: <reason>` then one `TRACK_IMPORT RESULT` line, at most 20 lines per check with the rest counted, every message escaped by `printable()` (`track_checks.gd` `format_lines`, `MAX_LINES`, `printable`) · kept 2026-12-05
- I8 gives WARN for degenerate triangles and leaves them out of the winding test; zero tested triangles gives NOT_ASSESSED (`track_checks.gd` `_tally_triangle`, `check_i8_ground_winding`) · kept 2026-12-05
- I5 checks every schema enum, not only surfaces and wall materials (`track_checks.gd` `_course_id_problems`) · kept 2026-12-05
- I3 route rules: header fields by key presence on point 0 or one `route_header`, never both, two headers or a later point; a `main` route needs `kk_closed` present and true (`track_checks.gd` `_collect_routes`, `_route_problems`; Implementation record (b)) · kept 2026-12-05
- An extra `kk_*` key on a Ground, Walls or Visual node FAILs I3 (`track_checks.gd` `_non_course_key_problems`) · kept 2026-12-05
- A non-triangle Ground surface FAILs I8 (`track_checks.gd` `_mesh_winding`, `test_i8_non_triangle_ground_surface_fails`) · kept 2026-12-05
- An unparseable mover key is NOT_ASSESSED in I7, read by one shared `parse_mover_keys()` that story 039's I13 also uses (`track_checks.gd` `parse_mover_keys`, `_key_basis_problems`) · kept 2026-12-05
- I2 compares `kk_track_id` with the folder name only, and a missing `kk_schema` is NOT_ASSESSED (`track_checks.gd` `check_i2_schema`, `_track_id_problem`) · kept 2026-12-05
- Node types are strict: a mesh in Course, an empty in Ground, or a mesh node without a mesh in Walls FAILs I1 (`track_checks.gd` `_content_problem`) · kept 2026-12-05
- The restatement grep works on `[..]` / `{..}` spans in `.gd` files under `src/pipeline/` and `tools/`; extending it to `.py` and `AREA_KIND_NAMES` is TD-028 (`tools/core_greps.sh`, story 038 block) · kept 2026-12-05
- `min_extent_m` 10 and `degenerate_area_m2` 1e-6 are confirmed unchanged, with the reasons in Implementation record (d) (`assets/data/core/track_import_limits.tres`) · kept 2026-12-05
- The grep tests live in `tests/integration/pipeline/` with a per-process scratch path removed in `after_test` (`import_checks_greps_test.gd`) · kept 2026-12-05
- `primitive_type()` reads the primitive from an `ArrayMesh` only and treats any other mesh as triangles, because 4.8-beta3 `Mesh` has no `surface_get_primitive_type` for scripts; G7 uses a script Mesh (`track_checks.gd` `primitive_type`, `test_g7_index_count_not_a_multiple_of_3_fails`) · kept 2026-12-05
