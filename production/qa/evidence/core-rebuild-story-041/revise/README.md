# Story 041 revise (2026-12-06): review findings, fixes and evidence

Three reviews of story 041: lead-programmer code review (LP1-LP14), QA lead test coverage (G1-G8), Godot engine
API review (engine 1-12 and the `@tool` finding). The code fixes are commit `1a538ee3`; every run below is at that
HEAD (each gate file is headed with `git rev-parse HEAD`, `git status --short src tests tools native` and the native
source hash `d8f42aee7edea972`, unchanged).

Decisions marked **kept 2026-12-06** were kept by Claude under the owner's delegation and are for owner review.

## Findings

| Finding | Outcome | Where | Evidence |
|---|---|---|---|
| LP1 `--guards` restore not failure-safe | Fixed: EXIT/INT/TERM trap puts the replaced `.glb` back and checks it with `cmp`, removes the `failing_unknown_surface` folder the script added; both `cp` calls checked; `--guards` needs an explicit project dir | `tools/ci/fresh_clone_import.sh` | test `test_the_guards_put_the_track_back_and_remove_the_failing_track`; mutants M7, M8 killed (`mutation/summary.txt`) |
| LP2 workflow toolchain on `windows-latest` | Fixed in the file (VSROOT from `vswhere` + `cygpath -m`, PYTHON from setup-python's `$pythonLocation`, job timeout 90 min for the native build). **Not run on GitHub** (see G2) | `.github/workflows/fresh-clone-import.yml` | text check `test_ci_workflow_runs_the_fresh_clone_script_on_a_fresh_checkout` only |
| LP3 / engine 1 preset helper without `timeout` | Fixed (`timeout "$HELPER_TIMEOUT"`) | `tools/ci/fresh_clone_import.sh` | `gates/integration_pipeline.txt`, `nv15/` |
| LP4 copy helper hides a `tar` failure | Fixed (`set -o pipefail`) | `tests/integration/pipeline/fresh_clone_copy.sh` | `gates/parse.txt` (`bash -n`), `gates/integration_pipeline.txt` |
| LP5 / engine 5 displaced doc comment | Fixed (`from_doc` and `from_route` each have their own comment) | `tools/drive_test/drive_test.gd` (RoadPath) | `gates/parse.txt` |
| LP6 / G7 / engine 8 package mode untested | Fixed: new suite bakes the test track in a project copy (one `--import`) and drives the scene there: legacy -> package (300 ticks at full throttle) -> vehicle switch -> legacy, a refused missing package, a clean exit | `tests/integration/drive_test/drive_test_package_test.gd`, `package_drive_check.gd` | `gates/drive_test_suite.txt` (9/9): `PKG_CHECK package OK speed 26.00 s_start 0.0 s_end 103.1 length 681.8`, `PKG_CHECK vehicle OK ... bike package_loaded true`, `test_the_package_run_exits_clean` |
| LP7 vehicle switch after a refused package | Fixed (`_package_mode` flag) | `tools/drive_test/drive_test.gd` | test `test_a_missing_package_is_refused_and_the_vehicle_switch_names_it`; mutant M9 killed |
| LP8 / engine 7 `_doc` stand-in, empty `--package=`, `--package` + `--track` | Fixed (both refused by `parse_args`; stand-in commented) | `tools/drive_test/drive_test.gd` | test `test_parse_args_rejects_an_empty_package_and_package_with_track`; mutant M11 killed |
| LP9 literal "4 guards pass" | Fixed (counted: `GUARD_PASSES`) | `tools/ci/fresh_clone_import.sh` | `nv15/A_literal_clone.txt`: `... 4 guard checks pass` |
| LP10 clean check too loose | Fixed: `.godot/` must be absent or hold only `global_script_class_cache.cfg` | `tools/ci/fresh_clone_import.sh` | test `test_a_project_imported_before_is_refused_as_not_clean`; mutant M1 killed |
| LP11 Windows `timeout.exe` on PATH | Fixed: exit 2 unless `timeout` is GNU timeout. Not changed: `run_limited` not reused (the MSYS child-kill concern is unverified here; every real run exited by itself) | `tools/ci/fresh_clone_import.sh` | `gates/integration_pipeline.txt` |
| LP12 workflow details | Fixed: pwsh `Expand-Archive` (no `unzip`), `permissions: contents: read`, a concurrency group, wider path filter (`addons/dogworks_core/**`, `tools/track_build.sh`, `tools/build_native.sh`, `tools/blender/**`, `.gitattributes`, `.gitignore`), a comment on `$GITHUB_WORKSPACE`. Accepted: `GODOT_TAG: 4.8-beta3` duplicates the VERSION.md pin and the `C:/Godot/...beta3` tool defaults (noted in the workflow; all move together at 4.8 stable, follow-up) -- **kept 2026-12-06**. Accepted: actions not pinned by SHA (no project convention); `art_src/**` not in the filter (the import reads the `.glb`, engine 11 agrees) | `.github/workflows/fresh-clone-import.yml` | n/a (not run) |
| LP13 tab, text-only workflow test, copy vs clone | Fixed (tab; the workflow test's doc comment says it is a drift check only). Copy vs clone: the literal-clone NV-15 runs were redone at this HEAD (G3) | `tests/integration/pipeline/fresh_clone_import_test.gd` | `nv15/` |
| LP14 progress-line format | Fixed: a log with no `[ nn% ] reimport \| <file>` line is named as the problem | `tools/ci/fresh_clone_import.sh` | `gates/integration_pipeline.txt` |
| G1 test track never shown driven | Fixed: `drive` capture shot (600 ticks along the main route at full throttle) with TRACE lines every 60 ticks; colinear `look_at` warning fixed (camera placed before the first frame; this track's route starts at the origin). drift_t3 and wall_impact diagnosed (below) | `tools/drive_test/drive_test.gd` | `drive/test_track_cart_drive.png`, `drive/capture_drive.txt`, `drive/capture_drift_t3.txt`, `drive/capture_wall_impact.txt` |
| G2 "in CI" never ran | **OPEN FOR THE OWNER.** The workflow has never run on GitHub (no push from an agent). AC1 "in CI" is unmet until the owner pushes and runs it once (`workflow_dispatch`, keep the log and the `fresh-clone-import-logs` artifact under `../ci/`), or accepts a rewording of AC1 (a scope change, the owner's call) | n/a | n/a |
| G3 literal-clone runs predate the re-authored glb | Fixed: NV-15 A (literal clone) and B (no `.godot`) rerun at `1a538ee3`, committed glb sha `f7b19866`: both `RESULT PASS`, exit 0, 23 s / 21 s; `tests/integration/pipeline` 146/146 at this HEAD | n/a | `nv15/A_literal_clone.txt`, `nv15/B_no_godot.txt`, `gates/integration_pipeline.txt` |
| G4 NV evidence only in git-ignored `.log` files | Fixed: `.txt` extracts per NV row; the revise capture logs are also kept as `.txt` | n/a | `nv_extracts/NV-1_no_blend_imported.txt`, `NV-3_I14.txt`, `NV-7_type_of_script_error.txt`, `NV-8_I3_I15.txt`, `NV-9_EXPORTED.txt`, `NV-16_I11_I15_I16.txt`; `drive/*.txt` |
| G5 second clean-clone refusal and `prototypes/` exclusion untested | Fixed: two no-import tests | `tests/integration/pipeline/fresh_clone_import_test.gd` | `test_a_stray_package_under_assets_is_refused_as_not_clean` (mutant M6 killed), `test_a_package_under_prototypes_does_not_make_the_project_unclean` |
| G6 first-pass attribution seen with one track only | Accepted (advisory): story 042's Castle will be the second committed track and exercises it -- **kept 2026-12-06** | n/a | n/a |
| G7 | See LP6 | | |
| G8 golden hash not recomputed | Accepted -- **kept 2026-12-06**. For this revise: the golden-hash unit test passed and the trace compare is IDENTICAL | n/a | `gates/unit_full.txt` (`test_scripted_run_matches_the_golden_hash_of_this_machine PASSED`), `gates/regression_061134/compare.txt` |
| engine `@tool` finding | The marks are kept; the ADR text change is a proposal (`docs/architecture/proposals/adr-0005-nv7-tool-marks-required.md`, commit `d4243738`). Not added: the grep guard test and the comment in the post-import script (follow-up; NV-15 variant C shows the import fails loudly without the marks) | proposal | `../nv15/C_no_tool_marks.txt`, `nv_extracts/NV-7_type_of_script_error.txt` |
| engine 2 GUI exe captures no child output | Fixed: `Tools.console_godot()`; the suites fail in `before()` without a `_console.exe` | `tests/integration/pipeline/pipeline_test_tools.gd`, `fresh_clone_import_test.gd`, `drive_test_package_test.gd` | `gates/integration_pipeline.txt` |
| engine 3 gdUnit timeout on `before()` | Accepted, unverified whether it applies: the three-import `before()` passes in every real run | n/a | `gates/integration_pipeline.txt` |
| engine 4 | See LP13 | | |
| engine 6 refused package load not disposed | Fixed (`loaded.dispose()` on failure) | `tools/drive_test/drive_test.gd` `_load_package` | `test_a_missing_package_is_refused_and_the_vehicle_switch_names_it`, `test_the_package_run_exits_clean` |
| engine 9 tracked class cache | No defect. Not changed: untracking `.godot/global_script_class_cache.cfg` is a shared config change for the owner; NV-15 variant A tests the clone with it | n/a | `nv15/A_literal_clone.txt` |
| engine 10 copy helper needs the built DLL | No defect. Optional DLL check not added (CI builds first) | n/a | n/a |
| engine 11 workflow | No defect | n/a | n/a |
| engine 12 glTF exporter flags for Blender 5.3 | Unverified against Blender 5.3 docs; the exporter runs with them on every authoring run (NV-9 `EXPORTED`) | n/a | `nv_extracts/NV-9_EXPORTED.txt` |

## G1 diagnosis: drift_t3 and wall_impact on the test track

Both shots time out (rc 4) for reasons of the track, not the scene:

- **drift_t3** (`drive/capture_drift_t3.txt`): on the road at 26 m/s to tick 360 (s 125.9 m); at tick 420 the kart is in
  the air at y -0.5 having left corner 1 over its inside edge, and falls (y -1045.5 at tick 1020). The fixture base the
  test track is built on has walls on the outer edge of segments 1-5 only and drop edges elsewhere.
- **wall_impact** (`drive/capture_wall_impact.txt`): steers left on the start straight at tick 120; segment 0 has no
  wall, so the kart leaves the road at x -14 by tick 180 and falls (y -278.3 at tick 480).

Not changed: the test track keeps the fixture base's walls. Observed: the drive scene has no respawn below the
track, so a fall runs to the shot timeout.

## Screenshot

`drive/test_track_cart_drive.png` (opened): the red cart seen from behind on the grey road, a grey wall along the
left (outer) edge, open sky to the right of the road (the test track has no ground beyond the road and apron), the
road curving away right in the distance. HUD: `test_track | cart | tick 602`, `speed 26.0 m/s | surface road |
ground`, `CAPTURE drive main road at full throttle for 600 ticks`. Captured windowed in a project copy (one
`--import`) of the working tree that became `1a538ee3` (`drive/head.txt`, `drive/copy.txt`).

## Gates (HEAD 1a538ee3)

| Gate | Result | File |
|---|---|---|
| Parse (7 .gd, 2 `bash -n`, py_compile) | 10 ok | `gates/parse.txt` |
| `tools/build_native.sh --check` | rc=0 | `gates/build_native_check.txt` |
| `tools/core_greps.sh` | rc=0 (the file has story 042's uncommitted edits in the tree) | `gates/core_greps.txt` |
| `tools/native_exit_safety.sh` | rc=0 | `gates/native_exit_safety.txt` |
| `tests/unit --continue` | 1515 cases, 0 errors, 0 failures, rc=0 | `gates/unit_full.txt` |
| `tests/integration/pipeline` | 146 cases, 0 errors, 0 failures, rc=0 (includes story 042's untracked `castle_bootstrap_test.gd`) | `gates/integration_pipeline.txt` |
| `tests/integration/drive_test` | 9 cases, 0 failures, rc=0 | `gates/drive_test_suite.txt` |
| `PORT=24690 tools/regression.sh` | RESULT PASS (11/11 checks) warnings=0; trace compare IDENTICAL | `gates/regression_run_061133.txt`, `gates/regression_061134/` |
| Golden hash `49451054...6226` | unchanged (`test_scripted_run_matches_the_golden_hash_of_this_machine` PASSED) | `gates/unit_full.txt` |
| NV-15 A / B literal clone | RESULT PASS, exit 0 | `nv15/` |
| Mutation (8 mutants) | 8/8 killed by the named test | `mutation/summary.txt` |

## Mutants (each applied inside the Godot lock, the file restored before release; `mutation/head.txt`)

| Mutant | Change | Killer |
|---|---|---|
| M1_no_clean_precondition | the `.godot` clean refusal deleted | `test_a_project_imported_before_is_refused_as_not_clean` |
| M5_unattributed_result | awk prints every `RESULT` line | `test_a_failing_track_writes_no_package_and_prints_result_fail` |
| M6_no_assets_package_check | the `assets/**/*.track.res` refusal deleted | `test_a_stray_package_under_assets_is_refused_as_not_clean` |
| M7_failing_folder_kept | the restore does not remove the failing-track folder | `test_the_guards_put_the_track_back_and_remove_the_failing_track` |
| M8_glb_not_put_back | the restore does not copy the `.glb` back | `test_the_guards_put_the_track_back_and_remove_the_failing_track` |
| M9_set_vehicle_by_loaded | `set_vehicle` chooses the mode by `_loaded` instead of `_package_mode` | `test_a_missing_package_is_refused_and_the_vehicle_switch_names_it` |
| M11_empty_package_accepted | `parse_args` accepts `--package=` | `test_parse_args_rejects_an_empty_package_and_package_with_track` |
| M13_autopilot_no_throttle | the autopilot drives at throttle 0 | `test_package_mode_drives_the_test_track_at_full_throttle` |

`summary.txt` column `failed=` shows the suite name for M9, M11 and M13 (a parse quirk of the script); the killer was
checked in each log: it is the one FAILED test case of M9 and M11, and the one test case run of M13.
M2-M4 of the first pass (`../mutation_final/`) were not rerun: the code they mutate did not change in this revise.
