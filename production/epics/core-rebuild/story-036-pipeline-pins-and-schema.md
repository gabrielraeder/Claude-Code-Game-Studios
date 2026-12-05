# Story 036: Track pipeline pins, limits and schema

> **Epic**: Core Rebuild (Phase A)
> **Status**: Complete
> **Layer**: Core
> **Type**: Integration
> **Estimate**: S
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-04

## Context

**GDD**: none for the pipeline itself (ADR-0005 is the spec); `design/gdd/track-collision-and-surfaces.md` (§8 Acceptance Criteria) for the import refusals
**Requirement**: ADR-0005 Migration Plan steps 1-2 (preset, `project.godot` keys, NV-1/NV-10/NV-16, `.gdignore`, gitignore, core registry instances, `TrackImportLimits`)
**Roadmap step**: `architecture.md` Phase A Sequencing step 5 (roadmap item 024: Blender track pipeline end to end). Epic story numbers are not roadmap item numbers.

**ADR Governing Implementation**: ADR-0005: Blender Track Pipeline (Accepted)
**ADR Decision Summary**: Editor-time import: a headless Blender exporter (`tools/blender/export_track.py`) writes one `.glb` with `kk_*` custom properties; a Godot `EditorScenePostImport` script (`import_script/path`, also run headless with `--import`) validates it (I1-I16) and bakes a binary `TrackPackage` (`.res`); any failed check refuses the file and names the reason. Runtime `GLTFDocument` is kept only as a future front end for user tracks.

**ADR Version**: ADR-0005 2026-11-22

**Engine**: Godot 4.8-beta3 | **Risk**: HIGH
**Engine Notes**: Open NVs closed in the pipeline stories: NV-1 (keep `art_src/.gdignore` as the real guard), NV-10, NV-15 (fresh-clone first import), NV-16 (verified; re-run). Every script the baker touches is `@tool` and loaded by `preload` path. Blender 5.3 on the platform layer.

---

## Acceptance Criteria

*Each criterion cites its source (GDD AC id, ADR Validation Criteria, or `architecture.md`).*

- [x] **Pins.** The import preset (`tools/track_import_preset.gd`) and the `project.godot` keys, including `import_script/path` -> `src/pipeline/track_post_import.gd`, are pinned; NV-1, NV-10 and NV-16 are re-run on the real pipeline with outputs retained (ADR-0005 Migration Plan step 1).
- [x] **Repo guards.** `art_src/.gdignore` exists, `.gitignore` has a `*.track.res` line, and `assets/data/core/track_import_limits.tres` holds the limits (including `collision_tris_fail` 160,000) with `##` comments (ADR-0005 Migration Plan step 2; I12).
- [x] **Schema.** `src/pipeline/track_schema.json` defines `SCHEMA`, the `kk_*` keys and `curve_expand_spacing_m`, and is read by both the exporter and the post-import script (ADR-0005; ADR-0004 §14).

---

## Implementation Notes

- Where a pipeline threshold and a builder threshold coincide, the pipeline fills the builder's `CourseBuildSettings` field from `TrackImportLimits` (ADR-0004 §14).

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 037: the exporter.
- Story 038-039: the checks.

---

## Files

*Replaced by /dev-story (core-rebuild story 036) with the files it changed.*

- `project.godot` (`[filesystem] import/blender/enabled=false`), `.gitignore` (`*.track.res`), `art_src/.gdignore` (new)
- `tools/track_import_preset.gd` (new): the per-file import preset, including `import_script/path` (owner decision 2026-12-04: per track file, not project-wide)
- `src/pipeline/track_import_limits.gd`, `assets/data/core/track_import_limits.tres` (new)
- `src/pipeline/track_schema.json`, `src/pipeline/track_schema.gd`, `tools/blender/track_schema.py` (new): the schema and its Godot and Python readers
- `tests/integration/pipeline/pipeline_pins_test.gd` (new)
- `production/qa/evidence/core-rebuild-story-036/` (gates, NV re-runs, mutation pass, regression)

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Integration
**Required evidence**: `tests/integration/pipeline/pipeline_pins_test.gd` — must exist and pass; run outputs and reports retained in `production/qa/evidence/core-rebuild-story-036/`
**Status**: [x] Created and passing (2026-12-04)

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-030-course-builder-routes-spans-invariants.md`
- Unlocks: `production/epics/core-rebuild/story-037-blender-exporter-and-fixtures.md`

## Completion Notes
**Completed**: 2026-12-04
**Criteria**: 3/3 passing (none deferred)
**Deviations**: Advisory (owner decisions 2026-12-04): (1) `import_script/path` is pinned per track file through the preset tool, not as a `project.godot` key as the Pins criterion words it (a project-wide importer default would run on the dog and kart models; ADR-0005 §4 puts it per file); a test checks `project.godot` has no project-wide `import_script`; (2) NV-10 is FALSE for a selective export (`export_filter="resources"`): path-string references are not followed, so the imported scene and the `.glb.import` remap are not packed; it holds only under `all_resources` or an explicit include; the ADR fallback applies and story 038's baker references the visual scene as an `ext_resource` after an import-cycle check (ADR-0005 NV table updated); (3) NV-1: the setting exists and is pinned, but its own effect cannot be shown on this machine (no Blender path set); `art_src/.gdignore` is the proven guard; (4) NV-16 re-run on fresh and forced reimport with a stand-in post-import script and the spike's fixture (the real script is story 038); (5) the "read by both the exporter and the post-import script" part of the Schema criterion is covered through the two shared readers, since the exporter (037) and the post-import script (038) do not exist yet; notes added to stories 037-039; (6) the `##` comments live on the `@export` lines of `track_import_limits.gd` (a `.tres` cannot carry them); (7) the Windows rename being remove-then-move is unverified on 4.8-beta3; (8) the revise run's full unit pass had 9 failures, all in story 023's then-uncommitted `kart_contact_remote_test.gd`; the pipeline suite passed 42/42 in the same run and story 036 touches no kart code.
**Test Evidence**: tests/integration/pipeline/pipeline_pins_test.gd (42 tests); production/qa/evidence/core-rebuild-story-036/ (first pass: unit 1246/0, regression 10/10, mutants 15/15; revise/: pipeline 42/42, regression 10/10 in revise/revise_regression, mutants 19/19, each killed by its named test; nv_reruns/ incl. forced_reimport/). Commits 51349d4, fa58482, 04ddc3f, 0fc723b, a83dc49.
**Reviewed by**: lead-programmer (LP-CODE-REVIEW: CONCERNS, fixed in 04ddc3f/0fc723b); qa-lead (QL-TEST-COVERAGE: GAPS, closed in 04ddc3f/a83dc49); engine check by godot-gdscript-specialist (4 low findings, fixed in 04ddc3f)

## Calls beyond the design
- Schema: one `src/pipeline/track_schema.json` read by two readers (`src/pipeline/track_schema.gd` TrackSchema, `tools/blender/track_schema.py`) that agree through sorted `path=value` lines with numbers as `%.6f`; the Python reader checks a subset, the cross-checks run in Godot; patterns full-matched by the readers; a `doc` block in the JSON; value type `int_list` for `kk_next`; `shape_key` / `required_by_shape`; ADR defaults for optional keys (`kk_render_collision` false, `kk_key` false, `kk_closed` false, `kk_area_shape` "box", `kk_solid` true); a default must be one of its enum's values; enum keys start with `kk_`; grid count 12..12 in the schema, tied to `CourseData.GRID_SLOTS` by a test · kept 2026-12-04
- Provisional numbers, confirmed or tuned by stories 038/039: `loop_pos_m` 0.001, `loop_rot_deg` 0.1, `curve_expand_spacing_m` 1.0 (`track_schema.json`); `min_extent_m` 10.0, `degenerate_area_m2` 1e-6, `wall_route_max_dist_m` 30.0, `wall_route_max_dy_m` 5.0, `wall_flat_normal_y` 0.5, `probe_max_drop_m` 2.0, `visual_gap_max_m` 0.1 (`track_import_limits.gd` / `.tres`) · kept 2026-12-04
- ADR tolerances as limits fields: `identity_tol` 1e-5, `pose_scale_tol` 1e-4, `int_integral_tol` 1e-6, `mover_key_pos_tol_m` 0.001, `mover_key_rot_tol_deg` 0.1; the ±2 km bound, step-up and `sample_spacing_m` left to their owners; `BUILDER_FIELDS` empty with a shared-name guard and `build_settings_from()`; build settings reached by preload path (`track_import_limits.gd`) · kept 2026-12-04
- Preset tool (`tools/track_import_preset.gd`): `import_script/path` per track file; refuses while the post-import script is missing; merges into an existing `.import` keeping its uid; temp file then rename (atomic on POSIX, remove-then-move on Windows, unverified), the temp kept and named on a rename failure; exit 2 on bad usage, 1 on refusal; track ids from the schema's `kk_track_id` pattern; test-only `--root` / `--post-import` arguments · kept 2026-12-04
- Repo and tests: `art_src/.gdignore` empty; the Python-agreement test tries python, python3, `py -3` and fails (not skips) if none runs; the rename-failure test puts a directory where the `.import` goes; the preload test scans code lines for the class name; NV re-runs in a scratch copy of the project, no `export_presets.cfg` added to the repository · kept 2026-12-04
