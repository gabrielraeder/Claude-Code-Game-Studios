# Story 040: TrackLoader and tools/track_build.sh

> **Epic**: Core Rebuild (Phase A)
> **Status**: Complete
> **Layer**: Core
> **Type**: Integration
> **Estimate**: M
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-06

## Context

**GDD**: none for the pipeline itself (ADR-0005 is the spec); `design/gdd/track-collision-and-surfaces.md` (§8 Acceptance Criteria) for the import refusals
**Requirement**: ADR-0005 Validation Criteria (failing fixture writes no package, stale package refused); ADR-0005 Migration Plan step 3 (`tools/track_build.sh`); ADR-0001 §7 (mirror at load)
**Roadmap step**: `architecture.md` Phase A Sequencing step 5 (roadmap item 024: Blender track pipeline end to end). Epic story numbers are not roadmap item numbers.

**ADR Governing Implementation**: ADR-0005: Blender Track Pipeline (Accepted); ADR-0001: Simulation Conventions and Code Layout (Accepted)
**ADR Decision Summary**:
- ADR-0005: Editor-time import: a headless Blender exporter (`tools/blender/export_track.py`) writes one `.glb` with `kk_*` custom properties; a Godot `EditorScenePostImport` script (`import_script/path`, also run headless with `--import`) validates it (I1-I16) and bakes a binary `TrackPackage` (`.res`); any failed check refuses the file and names the reason. Runtime `GLTFDocument` is kept only as a future front end for user tracks.
- ADR-0001: Godot Y-up, -Z forward, metres; the synced race time is authoritative and the 60 Hz tick follows it with a defined catch-up policy; a fixed step order and one seeded random stream per consumer; our own interpolation with a teleport flag; mirror mode is a proper reflection at track load; the frozen 2.5D game lives in `src/legacy/`, shared data classes in `src/data/`, new code in new folders.

**ADR Version**: ADR-0005 2026-11-22; ADR-0001 2026-11-21

**Engine**: Godot 4.8-beta3 | **Risk**: HIGH
**Engine Notes**: Open NVs closed in the pipeline stories: NV-1 (keep `art_src/.gdignore` as the real guard), NV-10, NV-15 (fresh-clone first import), NV-16 (verified; re-run). Every script the baker touches is `@tool` and loaded by `preload` path. Blender 5.3 on the platform layer. Tick settings are pinned (`physics_ticks_per_second=60`, `max_physics_steps_per_frame=8`, `physics_interpolation=false`). Since 4.4 every script has a `.uid` sidecar. 4.8: strings can no longer be comments; a script can no longer inherit its own inner classes.

---

## Acceptance Criteria

*Each criterion cites its source (GDD AC id, ADR Validation Criteria, or `architecture.md`).*

- [x] **Loader.** `TrackLoader` loads a `TrackPackage`, builds the `CollisionQuery` and hands out `CourseData`, applying the mirror at load when the race asks for it; the cached package is unchanged afterwards (ADR-0001 §7).
- [x] **Stale and failed.** A stale package (`.glb` changed) is refused by `TrackLoader` with a named reason; a failing fixture imported headless writes no package and prints `TRACK_IMPORT RESULT FAIL` (ADR-0005 Validation Criteria).
- [x] **One command.** `tools/track_build.sh <track>` runs the headless Blender export, then `--import`, prints one result line and exits non-zero on failure.

---

## Implementation Notes

> **From story 006:** build collision only through `CollisionBootCheck.checked_query(data, surfaces, walls, probe_max_drop)` (it runs the load check and disposes on failure; `core_greps.sh` forbids a bare `CollisionQuery.new(` outside it), and call `CollisionBootCheck.assert_boot_settings()` at boot, refusing to start on a non-empty result (release builds strip the assert).

- Staleness compares the package's `source_sha256` to the current `.glb`.
- From story 039 (coordinator decision for the owner, 2026-12-05; story 038 engine review F1): a refused FIRST import leaves a dangling `<file>.glb.import` whose remap names a `.scn` that does not exist (`_post_import` returns null, the importer still writes the `.import`; evidence `production/qa/evidence/core-rebuild-story-038/revise/fixture_import/import_remap_after_first.txt`). It belongs to this story: `tools/track_build.sh` and `TrackLoader` must treat a missing `.scn` or a missing `*.track.res` as "not imported" with a "re-import `<path>`" message, never as a load crash, and `track_build.sh` decides only from the one anchored `^TRACK_IMPORT RESULT` line after its forced reimport.

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 041: fresh-clone import in CI.

---

## Files

- `src/pipeline/track_loader.gd` (new; revise: track id and null-out refusals, ResourceLoader.exists, stale cache bypass with CACHE_MODE_IGNORE, collision format and visual scene checks)
- `src/pipeline/loaded_track.gd` (new)
- `src/pipeline/track_package.gd` (revise: `collision_format_version` field, LP4)
- `src/pipeline/track_baker.gd` (revise: sets `collision_format_version`, LP4)
- `tools/track_build.sh` (new, executable; revise: filesystem_cache* glob with logged deletes, --import exit code policy)
- `tests/integration/pipeline/track_loader_test.gd` (new, 26 tests after the revise)
- `production/qa/evidence/core-rebuild-story-040/` (evidence; revise/ for the 2026-12-05 revise)

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Integration
**Required evidence**: `tests/integration/pipeline/track_loader_test.gd` — must exist and pass; run outputs and reports retained in `production/qa/evidence/core-rebuild-story-040/`
**Status**: [x] Created and passing (2026-12-05, revise gates on HEAD e909d43d): `tests/integration/pipeline/track_loader_test.gd` (26 tests); evidence in `production/qa/evidence/core-rebuild-story-040/` (first gates) and `revise/` (revise gates)

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-039-post-import-checks-i9-i16-and-bake.md`
- Unlocks: `production/epics/core-rebuild/story-041-fresh-clone-import-and-test-track.md`

## Completion Notes
**Completed**: 2026-12-06
**Criteria**: 3/3 passing (none deferred)
**Deviations**: ADVISORY: (1) `TrackPackage` gained a stored `collision_format_version` field (LP4), a package-format addition beyond ADR-0005 section 6's list; written up for the owner as an addendum in `docs/architecture/proposals/adr-0005-s6-bake-key-vehiclestats.md`; `BAKER_VERSION` not bumped; old packages read 0 and are refused until re-imported. (2) A second file `src/pipeline/loaded_track.gd` (class `LoadedTrack`) beyond the planned Files. (3) `ResourceLoader.exists` in an exported build and the `track_schema.json` export inclusion are unverified; they are story 041's export and fresh-clone work. (4) The mesh track_check step is not in `tools/track_build.sh`: story 023's tool does not exist; story 035 is building `tools/track_check_mesh.gd`. (5) No passing `.blend` exists in the repo yet except fixtures; the real Blender export PASS is the `asymmetric_track` fixture (`revise/track_build/summary.txt` b2). (6) The first regression run (9/10) failed `native_negative` only because a parallel story-034 agent edited `native/src` during it; the revise regression ran clean on HEAD e909d43d with the native source hash recorded before and after (da9a9703a108, unchanged): 12 PASS lines, 0 FAIL, RESULT PASS 10/10 checks, trace compare vs golden PASS, rc=0 (`revise/regression_run.txt`). (7) Lead-programmer findings accepted as low: LP5 `_check_source` is read from `OS.has_feature("editor")` in `_init` and cannot be injected, so the exported-build path has no test; LP6 injected `surfaces`/`walls`/`limits` change the load check but `stale_problem` always hashes the core files through `key_texts()`; LP11 the tracks root is duplicated in `tools/track_build.sh`, `TrackLoader.TRACKS_ROOT` and `track_import_preset.gd` with no test pinning them together; LP12 deleting `.godot/editor/filesystem_cache*` while an editor or a second build uses the project can corrupt that process's scan (documented "not concurrent with the editor" in the script header).
**Test Evidence**: `tests/integration/pipeline/track_loader_test.gd` (26 tests: Loader `test_unmirrored_load_builds_a_checked_query_from_the_package_data`, `test_mirrored_load_mirrors_collision_and_course_and_leaves_the_cached_package_unchanged`, `test_visual_root_is_mirrored_with_negative_x_scale`, `test_a_track_rebaked_in_the_same_process_loads_the_new_package`; Stale and failed `test_changed_glb_is_refused_as_stale_with_a_named_reason`, `test_changed_bake_key_is_refused_as_stale`, `test_missing_package_is_not_imported_with_a_reimport_message`, `test_dangling_import_with_a_missing_scene_is_not_imported`, `test_failing_fixture_writes_no_package_and_prints_result_fail`; One command `test_track_build_passes_on_one_result_pass_line_with_a_package`, `test_track_build_fails_on_result_fail`, `test_track_build_import_exit_code_after_pass_fails`, `test_track_build_decides_only_from_one_anchored_result_line`, `test_track_build_without_a_blend_fails_at_the_export_step`); `production/qa/evidence/core-rebuild-story-040/` (`README.md`: first gates; `revise/README.md`: track_loader_test 26/26, tests/integration/pipeline 124/124, tests/unit 1515/1515, core_greps 34 PASS, mutation 15/15 killed (`revise/mutation/summary.txt`), real `tools/track_build.sh` runs b1-b4 in a scratch project with Blender 5.3 and Godot: the failing fixture FAIL exit 1 twice with no package, `asymmetric_track` through the Blender export PASS, `test_track --skip-export` PASS; loader checks after the imports: mirrored probe x negated, cached package unchanged, missing package refused with a named re-import reason (`revise/track_build/summary.txt`); regression as in deviation (6))
**Reviewed by**: lead-programmer (LP-CODE-REVIEW, CONCERNS, 16 items: LP1-4, 7-10, 13, 14 fixed; LP5, LP6, LP11, LP12 accepted as low), qa-lead (QL-TEST-COVERAGE, GAPS: G1-G4 fixed), godot-gdscript-specialist (engine check, no blocking defects, 2 low fixed), 2026-12-05; addressed in the revise b13cf03d, e909d43d and a6f13655, as decided by the coordinator under the owner's delegation

## Calls beyond the design
- A second file `loaded_track.gd` holds the load result; both files have a `class_name` (`src/pipeline/loaded_track.gd` `LoadedTrack`, `track_loader.gd` `TrackLoader`) · kept 2026-12-06 (Claude, under owner delegation; for owner review)
- Source checks (staleness, imported scene) run only when `OS.has_feature("editor")`, per ADR-0005 section 6 step 2: exported builds do not ship the `.glb` (`track_loader.gd` `_init`) · kept 2026-12-06 (Claude, under owner delegation; for owner review)
- Staleness checks `source_sha256` first, then `bake_key` through `track_post_import.gd` `key_texts()`, loaded by path in the editor branch only (`track_loader.gd` `stale_problem`, `POST_IMPORT_PATH`) · kept 2026-12-06 (Claude, under owner delegation; for owner review)
- The schema comes from `track_schema.json`; the load is refused when it does not load (`track_loader.gd` `package_problem`) · kept 2026-12-06 (Claude, under owner delegation; for owner review)
- The pinned physics and tick settings are checked on every load (`ERR_UNCONFIGURED`), plus the package's `track_id` and `course.format_version` (`track_loader.gd` `load_track`, `package_problem`) · kept 2026-12-06 (Claude, under owner delegation; for owner review)
- Error codes: `ERR_FILE_NOT_FOUND` not imported, `ERR_CANT_OPEN` does not load, `ERR_INVALID_DATA` wrong or stale data, `ERR_UNCONFIGURED` settings or registries (`track_loader.gd` class doc, `_open_package`) · kept 2026-12-06 (Claude, under owner delegation; for owner review)
- The tracks root and the surface, wall and limits registries are injectable for tests; no theme field (`track_loader.gd` `_init`, `_registries`) · kept 2026-12-06 (Claude, under owner delegation; for owner review)
- `instantiate_visual` wraps the scene in a `TrackVisual` Node3D with `scale.x = -1` when mirrored (`loaded_track.gd` `instantiate_visual`, `VISUAL_ROOT_NAME`) · kept 2026-12-06 (Claude, under owner delegation; for owner review)
- `track_build.sh` attributes the RESULT line to the track through the importer progress line `[ nn% ] reimport | <id>.glb` that precedes it, colour codes stripped (`tools/track_build.sh` step 3) · kept 2026-12-06 (Claude, under owner delegation; for owner review)
- `--skip-export` and the env overrides `GODOT`, `BLENDER`, `TRACK_PROJECT`, `TRACK_BLEND_DIR`, `TRACK_BUILD_LOGS` (`tools/track_build.sh` header) · kept 2026-12-06 (Claude, under owner delegation; for owner review)
- Build logs go to `.godot/track_build/` (`tools/track_build.sh` `LOGS`) · kept 2026-12-06 (Claude, under owner delegation; for owner review)
- The source blend path is `art_src/tracks/<id>.blend` (`tools/track_build.sh` `BLEND_DIR`) · kept 2026-12-06 (Claude, under owner delegation; for owner review)
- The mesh track_check step is not run: story 023's tool does not exist (`tools/track_build.sh`; deviation (4)) · kept 2026-12-06 (Claude, under owner delegation; for owner review)
- Revise LP4: `TrackPackage.collision_format_version` stored at bake and checked at load; an ADR-0005 section 6 addendum proposed (`track_package.gd`, `track_baker.gd` `_package`, `track_loader.gd` `package_problem`) · kept 2026-12-06 (Claude, under owner delegation; for owner review)
- Revise: `BAKER_VERSION` not bumped for the new field; old packages read 0 and are refused until re-imported (`track_baker.gd` `BAKER_VERSION`) · kept 2026-12-06 (Claude, under owner delegation; for owner review)
- Revise LP7: an empty or invalid track id is refused with `ERR_INVALID_PARAMETER` and a named reason (`track_loader.gd` `track_id_problem`) · kept 2026-12-06 (Claude, under owner delegation; for owner review)
- Revise LP7: a null `out` returns `ERR_INVALID_PARAMETER` without `push_error` (`track_loader.gd` `load_track`) · kept 2026-12-06 (Claude, under owner delegation; for owner review)
- Revise LP9: a failed `.md5` or `filesystem_cache*` delete fails the build (`tools/track_build.sh` step 3) · kept 2026-12-06 (Claude, under owner delegation; for owner review)
- Revise LP10: the PASS line does not show the `--import` exit code; it is in the log and on FAIL only (`tools/track_build.sh`) · kept 2026-12-06 (Claude, under owner delegation; for owner review)
- Revise LP10: a PASS line with a non-zero `--import` exit code is a FAIL (`tools/track_build.sh`, `test_track_build_import_exit_code_after_pass_fails`) · kept 2026-12-06 (Claude, under owner delegation; for owner review)
- Revise LP2: a stale cached package is reloaded once with `CACHE_MODE_IGNORE`, never `CACHE_MODE_REPLACE`; the extra load happens only when stale (`track_loader.gd` `_open_package`) · kept 2026-12-06 (Claude, under owner delegation; for owner review)
- Revise: `load_track` split into `load_track` and `_open_package` (`track_loader.gd`) · kept 2026-12-06 (Claude, under owner delegation; for owner review)
- Revise LP13: `tools/track_build.sh` committed executable (+x) (e909d43d) · kept 2026-12-06 (Claude, under owner delegation; for owner review)
