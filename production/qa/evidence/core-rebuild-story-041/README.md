# Story 041 evidence: fresh-clone import (NV-15) and the Blender test track end to end

Every gate file is headed with `git rev-parse HEAD`, `git status --short src tests tools native` and the native
source hash. Scripts: `scripts/` (copies of the scratchpad kit that produced these files).

**Revise 2026-12-06** (review findings, fixes, reruns at `1a538ee3`): `revise/README.md`.

## NV table (ADR-0005 "NEEDS VERIFICATION"; closed for story 024 / roadmap item 024)

| NV | Result | Evidence |
|---|---|---|
| NV-1 | `art_src/.gdignore` kept as the guard; `project.godot` pins `import/blender/enabled=false`. The test track's `.blend` lives under `art_src/tracks/` and no import or clone run imported it (no `.blend` in any `reimport` line) | `nv15/B_no_godot_logs/import_1_first.log`; test `test_test_track_is_committed_with_its_blend_and_preset` |
| NV-2 | VERIFIED earlier (probe); the real exporter runs here without depending on it | `authoring/l2_track_build.txt` |
| NV-3 | VERIFIED; the committed preset holds `nodes/use_name_suffixes=false`, `nodes/use_node_type_suffixes=false` | `assets/tracks/core/test_track/test_track.glb.import`, I14 PASS in `authoring/logs/l2__test_track.import.log` |
| NV-4 | VERIFIED; preset holds `meshes/force_disable_compression=true`; far-vertex fixture test unchanged | `tests/integration/pipeline` 134/134 (`gates_final/integration_pipeline.txt`) |
| NV-5 | Settled (silent failure); re-proven on a real clone: the refused reimport removes the old package | `nv15/A_literal_clone.txt`, `nv15/B_no_godot.txt` (guard `refused_reimport_removes_package`) |
| NV-6 | VERIFIED: the package is saved under `res://` from `_post_import` headless, no reimport loop | `nv15/*` guard `no_import_cycle` |
| NV-7 | **Probe verdict does not hold for the import: the `@tool` marks are required.** With every `@tool` line removed from `src/core` and `src/data` (variant C), the first import gives `SCRIPT ERROR: Nonexistent function 'type_of' in base 'Resource (SurfaceSet)'`, `TRACK_IMPORT RESULT FAIL 0 fail, 3 not assessed` and no package. Keep the marks (recommendation for the ADR text, not changed here) | `nv15/C_no_tool_marks.txt`, `nv15/C_no_tool_marks_clone.txt`, `nv15/C_no_tool_marks_logs/import_1_first.log` |
| NV-8 | VERIFIED; the test track's route and keys pass I3 and I15 | `authoring/logs/l2__test_track.import.log` |
| NV-9 | VERIFIED with the fix (`--python-exit-code 1`, the `EXPORTED` line) on every authoring run | `authoring/logs/*export.log`, `authoring/*_track_build.txt` |
| NV-10 | FALSE for a selective export, fallback taken (story 036/038: visual scene as `ext_resource`); no import cycle re-proven | guard `no_import_cycle` in `nv15/*` and the suite |
| NV-11 | VERIFIED: the committed `.glb.import` preset written by `tools/track_import_preset.gd` is honoured by the first `--import` of a clean clone | `nv15/B_no_godot.txt` |
| NV-12 | Deferred (its own ADR before user tracks) | n/a |
| NV-13 | VERIFIED: `source_sha256` checked on load; a changed `.glb` is refused as stale | guard `stale_package_refused` in `nv15/*` |
| NV-14 | Observed earlier; the forbid rule stands (no negative scale in the test track) | n/a |
| NV-15 | **PASS, no fallback.** A real `git clone` of the repository, one headless `--import`, the scripts registered (class cache written), the post-import script run, the package baked and saved, TrackLoader loads it; both with the tracked class cache (A) and with no `.godot` at all (B). CI side: `tools/ci/fresh_clone_import.sh` + `.github/workflows/fresh-clone-import.yml` **written, run locally only; not run on GitHub** (deviation) | `nv15/A_literal_clone.txt`, `nv15/B_no_godot.txt`, `nv15/*_logs/`; test `fresh_clone_import_test.gd` |
| NV-16 | VERIFIED: I11/I15/I16 (CollisionQuery inside `_post_import`) PASS on the first import of a clean clone | `nv15/B_no_godot_logs/import_1_first.log` |

Clone notes: attempt 1 failed to check out (Windows path length under the scratchpad; `nv15_attempt1_clone_path_too_long/`),
rerun with `core.longpaths=true`. Attempt 2 was refused by the script's own clean check because the committed
collision-spike prototype holds `*.track.res` files in its nested project (`nv15_attempt2_prototype_track_res/`);
the check now looks under `assets/` only (commit 82258303). The native addon binaries are copied into each clone
(the CI workflow builds them with `tools/build_native.sh`).

## Authoring loop vs ADR-0005's target (export + import + package checks <= 20 s at 150k collision / 300k visual)

`authoring/timing.txt` (scratch project from `git archive HEAD` plus the story files, warm project; Blender save ->
`tools/track_build.sh` -> TrackLoader load):

| Run | Track | Collision / visual tris | Blender author+save | track_build.sh | load | Blend saved -> loadable |
|---|---|---|---|---|---|---|
| l3 (committed) | test_track, road grid 30 x 4 per segment | 1,452 / 4 | 1.4 s | 10.4 s | 0.5 s | 10.9 s |
| l1 | test_track, plain road (first version) | 24 / 4 | 3.7 s | 8.9 s | 0.5 s | 9.4 s |
| l2 | test_track, plain road | 24 / 4 | 1.3 s | 7.3 s | 0.5 s | 7.8 s |
| d1 | test_track_dense | 150,012 / 300,000 | 1.9 s | 8.7 s | 0.7 s | 9.4 s |
| d2 | test_track_dense | 150,012 / 300,000 | 1.8 s | 8.6 s | 0.7 s | 9.3 s |

Result: **9.3-9.4 s at the target size, under the 20 s target.** The dense track is not committed (made by
`make_test_track.py --track-id test_track_dense --along 250 --across 50 --visual-along 500 --visual-across 50`);
it imports PASS with 1 warn (I12, over `collision_tris_warn` 120,000). The mesh track_check is not part of the loop (ADR-0005 section 7).

## Gates

| Gate | Result | File |
|---|---|---|
| Parse (2 .gd, bash -n, py_compile) | all ok | `gates_final/parse.txt` |
| tools/core_greps.sh | rc=0 | `gates/core_greps.txt` |
| tools/build_native.sh --check | rc=0 | `gates/build_native_check.txt` |
| tools/native_exit_safety.sh | rc=0 | `gates/native_exit_safety.txt` |
| tests/unit --continue | 1515 cases, 0 errors, 0 failures, rc=0 | `gates/unit_full.txt` |
| tests/integration/pipeline | 134 cases, 0 errors, 0 failures, rc=0 | `gates_final/integration_pipeline.txt` |
| fresh_clone_import_test.gd | 10 cases, 0 failures, rc=0 | `gates_final/fresh_clone_import_test.txt` |
| PORT=24690 tools/regression.sh | RESULT PASS 11/11, trace compare vs golden PASS; native source hash d8f42aee7edea972 before and after | `gates/regression_run_031725.txt`, `gates/regression_031726/` |
| Mutation (5 mutants, killers named) | 5/5 killed by the named test | `mutation_final/summary.txt` (attempt 1, `mutation/`: all killed but 3 by the whole-run test, which then came first; fixed in e9eee8e5) |

Mutants: M1 no clean precondition (killer `test_a_project_imported_before_is_refused_as_not_clean`); M2 post-import
never saves (`test_one_import_on_a_clean_copy_bakes_the_test_track_and_the_loader_loads_it`); M3 refusal keeps the
old package (`test_a_refused_reimport_removes_the_old_package`); M4 no stale check in TrackLoader
(`test_a_changed_glb_leaves_a_stale_package_the_loader_refuses`); M5 unattributed RESULT line
(`test_a_failing_track_writes_no_package_and_prints_result_fail`).

## Test track in game (story 027 drive scene, package mode)

The drive scene (`tools/drive_test/drive_test.gd`, story 027) gained `--package=<id>`: the track is loaded through
TrackLoader and its CourseData main route replaces the extractor JSON path (coordinator decision, under the owner's
delegation). Run in the NV-15 literal clone after `tools/track_build.sh test_track --skip-export` there (the repo's own
`.godot` is never imported into):

| Capture | Result | File |
|---|---|---|
| `--package=test_track --capture=surface:road` | **saved**, opened and checked: the red cart on the grey test-track road, the green grass apron ahead, HUD `test_track / cart / surface road / ground`, tick 32, speed 0 | `drive/test_track_cart_surface_road.png`, `drive/capture_surface_road.log` |
| `--capture=drift_t3` | timed out after 3600 ticks (rc 4): no tier-3 drift on this track's long, gentle corners | `drive/capture_drift_t3.log` |
| `--capture=wall_impact` | timed out after 3600 ticks (rc 4) | `drive/capture_wall_impact.log` |

The first committed version of the track (one quad per road segment, 24 collision triangles) could not be captured:
the scene's surface pick needs a road triangle under `MAX_PICK_AREA` (50 m2), so the track was re-authored with a
30 x 4 grid per segment (1,452 triangles; `make_test_track.py` defaults). Drive-scene gates: `drive/parse.txt`,
`gates_after_reauthor/drive_test_suite.txt`. `tools/core_greps.sh` reports one FAIL in `tools/legacy_blend_source.gd`
(not this story's file; another agent's story 042 work in progress).

Final gates after the re-author: `gates_after_reauthor/` (parse, core_greps, fresh_clone_import_test, tests/integration/pipeline, tests/integration/drive_test).

After the re-author (`gates_after_reauthor/`): parse ok; `fresh_clone_import_test.gd` 10/10 (rerun after its copy was
narrowed to `assets/tracks/core/test_track`: the first run picked up another story's uncommitted
`assets/tracks/core/castle_circuit/`, which fails its import); `tests/integration/drive_test` 4/4;
`tests/integration/pipeline` 130 cases, 3 failures, all from that same uncommitted work (the castle track in the copy,
and `import_checks_greps_test` on `tools/legacy_blend_source.gd`); the clean run of the pipeline folder before that
work appeared is `gates_final/integration_pipeline.txt` (134/134). Note: `*.log` files are git-ignored, so the raw
`--import` and Blender logs named above stay on this disk only; the `.txt` summaries are committed.

## CI on GitHub (2026-12-11)

| Run | Commit | Result | Cause / fix |
|---|---|---|---|
| first push | before 5ae71004 | 0 jobs | BEL byte in the workflow file; fixed 5ae71004 |
| 48718923133 | 5ae71004 | failure | clean check refused the `extension_list.cfg` seed of `tools/build_native.sh`; fixed 89575032 (`ci/fresh_clone_import_test-before-fix.txt`, `-after-fix.txt`) |
| 48722003209 | 89575032 | failure | Castle `TRACK_IMPORT RESULT FAIL 1512` under story 069's rules (`ci/github_run_48722003209.log.txt`); fixed by story 069 D9-D11 |
| 48744559210 | 41946154 | failure | test_track I18 coverage; fixed by story 069 D12 (631a5005) |
| **48751352343** | **e5621d9e** | **success** | `FRESH_CLONE RESULT PASS 2 track(s) baked by one --import and loaded; 5 guard checks pass` (`ci/github_run_48751352343.log.txt`) |

