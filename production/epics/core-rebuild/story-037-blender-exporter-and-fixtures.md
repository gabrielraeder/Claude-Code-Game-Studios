# Story 037: Blender exporter and fixture .glb files

> **Epic**: Core Rebuild (Phase A)
> **Status**: Complete
> **Layer**: Core
> **Type**: Integration
> **Estimate**: M
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-05

## Context

**GDD**: none for the pipeline itself (ADR-0005 is the spec); `design/gdd/track-collision-and-surfaces.md` (§8 Acceptance Criteria) for the import refusals
**Requirement**: ADR-0005 Migration Plan step 3 and Validation Criteria (integration fixtures, NV-4, mover round trip, grep); ADR-0001 Validation Criteria (Blender axes)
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

- [x] **Exporter.** `tools/blender/export_track.py` (with `common.py`) runs headless in Blender and writes one `.glb` with `kk_*` custom properties per `track_schema.json`; an object facing Blender +Y and a pose empty with +Y along travel both arrive facing Godot -Z, +Y up, at 1:1 scale (ADR-0005; ADR-0001 Validation Criteria).
- [x] **Fixtures.** A fixture Blender script builds committed fixture `.glb` files: an asymmetric track, a vertex at 1,900 m, a mover, and a failing fixture (ADR-0005 Validation Criteria).
- [x] **Round trips.** Imported headless with `--import`: the asymmetric track's G4 positions reproduce; the 1,900 m vertex round-trips within 1 mm (NV-4); the mover's t = 0 key equals its node and `mover_pose` at t = period/2 matches Blender's sampled pose within 1 mm (ADR-0005 Validation Criteria).
- [x] **Grep.** No `export_scene.gltf` call outside `tools/blender/` (ADR-0005 Validation Criteria).

---

## Implementation Notes

- Route curves are expanded into points by the exporter at `curve_expand_spacing_m`; the builder re-samples at `sample_spacing_m` (ADR-0004 §14).
- `export_track.py` imports `tools/blender/track_schema.py` (the story 036 reader; `load()`, `problems()`, `full_match()`), and that reader is run under Blender 5.3's own Python (`blender --background --python ...`), not only system Python.
- Godot import hints (revise): `GODOT_NODE_HINTS`, `GODOT_MATERIAL_HINTS`, `GODOT_MESH_HINTS`, the strip rule and the node-name sanitising were verified against `editor/import/3d/resource_importer_scene.cpp` @ c51ff06e8 (4.8-beta3), read only. `_pre_fix_node` returns at once when `nodes/use_name_suffixes` is false, so the preset already turns every hint off and the exporter's checks are a second guard; `use_node_type_suffixes` gates only the node-type hints.
- Grep rule exemptions (owner question, rule not tightened): the "no export_scene.gltf call outside tools/blender/" rule in `tools/core_greps.sh` does not scan `prototypes/` (excluded dir), and skips commented-out calls (lines starting with `#`, `//` or `REM `). It scans `*.py`, `*.gd`, `*.sh` and `*.bat` only.

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 038-039: the post-import checks.
- Story 042: `legacy_to_blend.py`.

---

## Files

*Changed by story 037 (replaces the planned list).*

- `tools/blender/export_track.py` (new): the exporter (checks, kk_layer stamp, curve expansion, mover keys, atomic write, scene state restored after each run)
- `tools/blender/make_fixtures.py` (new): the fixture script (`--cases` hands over to `make_fixture_cases.py`)
- `tools/blender/make_fixture_cases.py` (new): the exporter's test scenes (broken scenes, boundary pairs, pass cases)
- `tools/blender/common.py` (changed): `user_args`, `read_tres_numbers`, `write_text_atomic` appended
- `tools/core_greps.sh` (changed): rule "no export_scene.gltf call outside tools/blender/"
- `tests/integration/pipeline/fixtures/` (new, committed): `asymmetric_track.glb`, `far_vertex.glb`, `mover_track.glb`, `failing_unknown_surface.glb`, each with its `.glb.import` (story 036 preset minus `import_script/path`), and `fixtures.json` (Blender-side values)
- `tests/integration/pipeline/pipeline_test_tools.gd` (new, + `.uid`): shared tool paths, a process runner with a deadline, scratch removal, the .glb normaliser
- `tests/integration/pipeline/exporter_round_trip_test.gd` (new, + `.uid`): round trips on the imported fixtures, and the grep rule
- `tests/integration/pipeline/blender_export_test.gd` (new, + `.uid`): Blender runs (regeneration, CLI, test scenes, schema reader under Blender's Python); suite-level skip or fail when Blender is missing (77f00ad)
- `tests/integration/pipeline/blender_policy_test.gd` (new, + `.uid`, 77f00ad): the Blender-missing policy (CI fails, a dev machine skips with a warning)
- `tests/integration/pipeline/pipeline_test_tools.gd` (changed, 77f00ad): `blender_decision` and `skip_without_blender` for the Blender-missing policy
- `tests/integration/pipeline/pipeline_pins_test.gd` (changed, 77f00ad): `ADR_PRESET` holds the three owner pins; `test_preset_pins_the_owner_naming_and_root_scale_options`
- `tools/track_import_preset.gd` (changed, 77f00ad; a story 036 file): pins `gltf/naming_version=2`, `nodes/root_scale=1.0`, `nodes/apply_root_scale=true`
- `production/qa/evidence/core-rebuild-story-037/` (new): run outputs, Blender logs, mutation passes (first run and `revise_*`)

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Integration
**Required evidence**: `tests/integration/pipeline/fixtures/*.glb` (new, committed), `tests/integration/pipeline/exporter_round_trip_test.gd` — must exist and pass; run outputs and reports retained in `production/qa/evidence/core-rebuild-story-037/`
**Status**: [x] Created and passing (2026-12-05)

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-036-pipeline-pins-and-schema.md`
- Unlocks: `production/epics/core-rebuild/story-038-post-import-checks-i1-i8.md`

## Completion Notes
**Completed**: 2026-12-05
**Criteria**: 4/4 passing (none deferred)
**Deviations**: Advisory (owner decisions 2026-12-05): (1) `tools/track_import_preset.gd` pins `gltf/naming_version=2`, `nodes/root_scale=1.0` and `nodes/apply_root_scale=true`; this is a change to a story 036 config file, implemented in 77f00ad, and ADR-0005 v3.3 records the pins (commit 5b35702); (2) Blender-missing policy: with `CI` set a missing Blender fails the Blender tests, on a dev machine they skip with a warning naming the missing path (77f00ad); (3) the Grep criterion's two exceptions are accepted: `prototypes/` is not scanned (the spike calls `export_scene.gltf` there) and commented-out calls are skipped; (4) ADR-0005 v3.2 adds `export_current_frame` to the export flags and "movers share the start frame" (commit a22e5af); (5) `--auto-gates` (ADR-0005 §3, optional) is not built here; the exporter refuses the flag with exit 2, and the generator is deferred to story 042 (note 1a2da9d).
**Test Evidence**: tests/integration/pipeline/fixtures/ (four committed `.glb` files with their `.glb.import`, and `fixtures.json`) and tests/integration/pipeline/exporter_round_trip_test.gd, with blender_export_test.gd, blender_policy_test.gd and pipeline_pins_test.gd (at least one test per criterion: exporter `test_object_facing_blender_plus_y_faces_godot_minus_z_at_one_to_one`, `test_pose_empties_face_godot_minus_z_with_plus_y_up`, `test_extras_carry_the_schema_and_kk_values`, `test_every_recorded_node_round_trips_its_blender_transform`, `test_exporter_cli_exports_the_saved_blend_identically`; fixtures `test_manifest_lists_the_four_fixtures`, `test_make_fixtures_reproduces_the_committed_fixtures`, `test_failing_fixture_differs_from_its_twin_only_by_its_named_reason`; round trips `test_asymmetric_track_g4_positions_reproduce`, `test_far_vertex_round_trips_within_1mm`, `test_mover_t0_key_equals_its_node`, `test_mover_pose_at_half_period_matches_blender_sample`; grep `test_grep_rule_passes_on_the_repo_and_fails_on_a_call_outside_tools_blender`); production/qa/evidence/core-rebuild-story-037/: final2_parse.txt (5 scripts ok), final2_policy_and_pins.txt (48/48), final2_pipeline_suite.txt (93/93 with Blender, 4/4 suites), final2_missing_blender_dev_skip.txt (27 skipped, exit 0), final2_missing_blender_ci_fail.txt (`CI=true`: 27 fail, exit 100, as designed), final2_full_unit.txt (1438/1438, 53/53 suites), final2_core_greps.txt (exit 0, the story 037 rule passes), final2_regression_console.txt and final2_regression/ (10/10), final2_codes.txt (every gate's exit code), final2_mutation/summary.txt (5/5 killed, sources restored); earlier passes in mutation/, mutation_rerun/ and revise_mutation/. Commits 2f01979, 425ced6, 77f00ad.
**Reviewed by**: lead-programmer (LP-CODE-REVIEW), qa-lead (QL-TEST-COVERAGE) and engine check by godot-specialist; their findings were closed in the revise 425ced6, and the questions they raised were decided by the owner on 2026-12-05 and closed in 77f00ad and the ADR-0005 notes (a22e5af, 5b35702)

## Calls beyond the design
- Fixtures live in `tests/integration/pipeline/fixtures/`, written by `tools/blender/make_fixtures.py OUT_DIR` · kept 2026-12-05
- Each fixture is the base track plus one change, so story 038 can use them as passing and failing twins (`make_fixtures.py` docstring) · kept 2026-12-05
- The failing fixture's reason is I5, unknown surface `surf_not_registered`, checked here only as present and unregistered since the import check is story 038's (`make_fixtures.py` `add_unknown_surface`, `test_failing_fixture_*`) · kept 2026-12-05
- Fixture `.glb.import` files use the story 036 preset minus `import_script/path`, tied to `Preset.PRESET` by `test_fixture_imports_use_the_preset_without_post_import_script` · kept 2026-12-05
- `fixtures.json` stores Blender's own values, and the tests convert them with their own basis change (`make_fixtures.py` `Scene.record` / `record_mover`) · kept 2026-12-05
- `identity_tol` and `pose_scale_tol` are read from `track_import_limits.tres` by a text parse, so the schema is unchanged (`common.py` `read_tres_numbers`, `export_track.py` `LIMIT_KEYS`) · kept 2026-12-05
- Mover `kk_keys` hold frames start..end-1, so t is in [0, period); the end frame is sampled only for the loop check (`export_track.py` `_check_movers`) · kept 2026-12-05
- Mover keys are formatted `%.9g`, with the quaternion sign kept continuous (`export_track.py` `_check_movers`) · kept 2026-12-05
- All movers must start on the same frame (FAIL otherwise), and the scene is set to that frame for export; `export_current_frame=True` is in the export flags, and the `mover_track` fixture keeps it (`export_track.py` `_check_movers`, `EXPORT_FLAGS`; see Deviations 4) · kept 2026-12-05
- Route-curve rules: optional `kk_type` must be `route_point`; one spline; points every L/round(L/spacing); +Y along the segment, +Z up; header keys and `kk_closed` (= cyclic, FAIL on mismatch) on point 0; points named `<curve>_pNNNN` (`export_track.py` `_check_curves`, `_resample`, `_pose`) · kept 2026-12-05
- Godot name-hint lists and the strip rule (first pass from memory; the revise verified them against `resource_importer_scene.cpp` @ c51ff06e8, see Implementation Notes) (`export_track.py` `GODOT_NODE_HINTS`, `GODOT_MATERIAL_HINTS`, `GODOT_MESH_HINTS`) · kept 2026-12-05
- Collections: nested collections count as their top-level parent, a known collection wins over a scratch one, and objects that cannot be selected FAIL (`export_track.py` `_check_collections`) · kept 2026-12-05
- Course objects must be empties or curves; Ground and Walls objects must be meshes (`export_track.py` `_check_object_types`) · kept 2026-12-05
- Negative determinant is checked on every exported object, not only Ground and Walls (`export_track.py` `_check_determinants`) · kept 2026-12-05
- The default output path comes from the single track empty's `kk_track_id` (`export_track.py` `_default_out`) · kept 2026-12-05
- `--auto-gates` is refused with exit 2 (`export_track.py` docstring, `test_exporter_cli_unknown_argument_exits_2`; see Deviations 5) · kept 2026-12-05
- An extra `EXPORT_TRACK RESULT PASS|FAIL <n>` line comes before `EXPORTED` (`export_track.py` `run`) · kept 2026-12-05
- The grep rule scans `.py`, `.gd`, `.sh` and `.bat`, and skips `prototypes/`, `.git`, `.godot` and the rule's own file (`tools/core_greps.sh`; see Deviations 3) · kept 2026-12-05
- The Blender path comes from env `BLENDER`, defaulting to the 5.3 install path, and Git Bash from env `GIT_BASH`, defaulting to `C:/Program Files/Git/bin/bash.exe`, because the `bash` Godot finds is WSL's and cannot open C:/ paths (`pipeline_test_tools.gd`) · kept 2026-12-05
- The track schema reader runs under Blender through `--python-expr` calling `track_schema.main([])` (`test_track_schema_reader_runs_under_blender_python`) · kept 2026-12-05
- The integration test that calls `CollisionQuery` preloads `native_test_guard` like the unit suites (`exporter_round_trip_test.gd` `_GUARD`) · kept 2026-12-05
- The exporter's test scenes are a separate module, and `make_fixtures.py --cases` hands over to it (`tools/blender/make_fixture_cases.py`) · kept 2026-12-05
- `run()` can be repeated on one scene, with only the selection left changed (`export_track.py` `SceneState`) · kept 2026-12-05
- Mesh-data names carrying a mesh hint also FAIL (`export_track.py` `_check_name_suffixes`, `mesh_name_hint` case) · kept 2026-12-05
- Angles use double-precision atan2, because float32 `Quaternion.angle` cannot resolve 0.1 degree (`export_track.py` `_angle_deg`) · kept 2026-12-05
- `_check_kk_keys` skips non-EMPTY/CURVE Course objects, so a mesh in Course gives a single object_type FAIL (`export_track.py` `_check_kk_keys`) · kept 2026-12-05
- The stale-tmp removal is kept though redundant with the `finally`; mutant V03 is equivalent (`export_track.py` `_write_glb`) · kept 2026-12-05
- A LINEAR spinner mover was added to `mover_track` for the between-key test, since a Bezier mover deviates within a frame (`make_fixtures.py` `SPINNER_KEYS`) · kept 2026-12-05
- The exact on-limit test cases use schema or limits overrides at 2^-17 and 2^-10 (`make_fixture_cases.py` `EXACT_IDENTITY_TOL` / `EXACT_LOOP_POS`) · kept 2026-12-05
- One helper file shared by the pipeline suites, with env var `DW_TOOLS_BLENDER_DIR`, an `execute_with_pipe` runner and `DRAIN_QUIET_MS` = 500 (`pipeline_test_tools.gd`) · kept 2026-12-05
- The policy test lives in `tests/integration/pipeline/` next to its helper, because `tests/unit/pipeline/` belongs to story 038 (`blender_policy_test.gd`) · kept 2026-12-05
- The Blender-missing skip is suite-level through gdUnit's `before(do_skip := ...)`, since gdUnit cannot skip a single running test; the reason text is static, so the missing path goes into a printed warning plus `push_warning`, and the console shows the warning doubled (`blender_export_test.gd` `before`, `pipeline_test_tools.gd` `skip_without_blender`) · kept 2026-12-05
- `CI=""` counts as unset, a dev machine ("set" means non-empty) (`pipeline_test_tools.gd` `blender_decision`, `test_ci_empty_string_counts_as_unset_and_skips`) · kept 2026-12-05
- `ADR_PRESET` holds the three owner pins too, so the exact-keys test keeps holding; its comment marks them as owner pins (`pipeline_pins_test.gd` `ADR_PRESET`) · kept 2026-12-05
- The committed fixture `.glb.import` files already carried `naming_version=2`, `root_scale=1.0` and `apply_root_scale=true`, so no reimport was needed (`tests/integration/pipeline/fixtures/`) · kept 2026-12-05
- The policy test helpers are bound methods instead of one-line lambdas, an equivalent change made while chasing a hang (`blender_policy_test.gd`) · kept 2026-12-05
