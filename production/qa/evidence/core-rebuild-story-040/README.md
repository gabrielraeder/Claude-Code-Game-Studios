# Story 040 evidence: TrackLoader and tools/track_build.sh

HEAD at the runs: 7de68282f860090c626d50eb929532ed50cf7e7b (story files uncommitted at run time; each file is headed with HEAD and git status).

| Gate | Result | File |
|---|---|---|
| Parse check (3 changed .gd) | 3 ok, 0 errors | gates/parse.txt |
| tests/integration/pipeline/track_loader_test.gd | 16 test cases | 0 errors | 0 failures | 0 flaky | 0 skipped | 0 orphans | rc=0 | gates/track_loader_test.txt |
| tests/integration/pipeline (all) | 114 test cases | 0 errors | 0 failures | 0 flaky | 0 skipped | 0 orphans | rc=0 | gates/integration_pipeline.txt |
| tests/unit --continue | 1515 test cases | 0 errors | 0 failures | 0 flaky | 0 skipped | 0 orphans | rc=0 | gates/unit_full.txt |
| tools/core_greps.sh | 34 PASS, 0 FAIL, rc=0 | gates/core_greps.txt |
| tools/build_native.sh --check | rc=0 | gates/build_native_check.txt |
| tools/native_exit_safety.sh | 5 PASS, rc=0 | gates/native_exit_safety.txt |
| Mutation (8 mutants, killer tests named) | 7/8 killed | mutation/summary.txt |
| PORT=24690 tools/regression.sh | 9/10, trace compare vs golden PASS. The one FAIL (native_negative `final_check_passes`: stale DLL) is the story 034 fix agent's uncommitted edit to `native/src/course/course_tables.cpp` during the run, not this story; to be re-run after that native fix is built | regression_run.txt, regression/ |
| Re-run after the export-line fix | parse ok; track_loader_test 16/16; tests/integration/pipeline 114/114; tests/unit 1519 cases, 3 failures, all in `tests/unit/course/course_progress_test.gd`: story 034's new fork tests, uncommitted and meant to fail before its native fix (not this story) | gates_after_fix/ |
| track_build.sh on real files (Blender export + --import, scratch project) | see below | track_build/summary.txt |

## track_build.sh runs (scratch project from git archive HEAD plus the story files; never the repo's assets)

```
== b1_failing_fixture
$ tools/track_build.sh failing_unknown_surface
TRACK_BUILD RESULT FAIL failing_unknown_surface: TRACK_IMPORT RESULT FAIL 1 fail, 3 not assessed, 0 warn (log /c/writechoice/Claude-Code-Game-Studios/production/qa/evidence/core-rebuild-story-040/track_build/logs/failing_unknown_surface.import.log)
exit=1
RESULT lines in its --import log: 1
== b2_asymmetric_fixture
$ tools/track_build.sh asymmetric_track
TRACK_BUILD RESULT PASS asymmetric_track: TRACK_IMPORT RESULT PASS 0 fail, 0 not assessed, 0 warn
exit=0
RESULT lines in its --import log: 2
== b3_test_track_pass
$ tools/track_build.sh test_track --skip-export
TRACK_BUILD RESULT PASS test_track: TRACK_IMPORT RESULT PASS 0 fail, 0 not assessed, 0 warn
exit=0
RESULT lines in its --import log: 2
== b4_failing_fixture_again
$ tools/track_build.sh failing_unknown_surface
TRACK_BUILD RESULT FAIL failing_unknown_surface: TRACK_IMPORT RESULT FAIL 1 fail, 3 not assessed, 0 warn (log /c/writechoice/Claude-Code-Game-Studios/production/qa/evidence/core-rebuild-story-040/track_build/logs/failing_unknown_surface.import.log)
exit=1
RESULT lines in its --import log: 1
== loader after the imports
LOAD test_track mirrored=false err=OK query=true visual_root_scale=(1.0, 1.0, 1.0) visual_children=1 probe=(73.91036, 2.0, 30.61468) problem=
LOAD test_track mirrored=true err=OK query=true visual_root_scale=(-1.0, 1.0, 1.0) visual_children=1 probe=(-73.91036, 2.0, 30.61468) problem=
CACHE test_track unchanged_after_mirrored_load=true same_object=true
LOAD failing_unknown_surface mirrored=false err=File not found query=false visual_root_scale=- visual_children=-1 probe=- problem=track failing_unknown_surface is not imported: no package res://assets/tracks/core/failing_unknown_surface/failing_unknown_surface.track.res; re-import res://assets/tracks/core/failing_unknown_surface
LOAD failing_unknown_surface mirrored=true err=File not found query=false visual_root_scale=- visual_children=-1 probe=- problem=track failing_unknown_surface is not imported: no package res://assets/tracks/core/failing_unknown_surface/failing_unknown_surface.track.res; re-import res://assets/tracks/core/failing_unknown_surface/
LOAD asymmetric_track mirrored=false err=OK query=true visual_root_scale=(1.0, 1.0, 1.0) visual_children=5 probe=(0.0, 0.5, -10.0) problem=
LOAD asymmetric_track mirrored=true err=OK query=true visual_root_scale=(-1.0, 1.0, 1.0) visual_children=5 probe=(0.0, 0.5, -10.0) problem=
CACHE asymmetric_track unchanged_after_mirrored_load=true same_object=true
LOAD no_such_track mirrored=false err=File not found query=false visual_root_scale=- visual_children=-1 probe=- problem=track no_such_track is not imported: no package res://assets/tracks/core/no_such_track/no_such_track.track.res; re-import res://assets/tracks/core/no_such_track/no_such_track.glb
LOAD no_such_track mirrored=true err=File not found query=false visual_root_scale=- visual_children=-1 probe=- problem=track no_such_track is not imported: no package res://assets/tracks/core/no_such_track/no_such_track.track.res; re-import res://assets/tracks/core/no_such_track/no_such_track.glb
== loader, test_track.glb changed (one byte appended)
LOAD test_track mirrored=false err=Invalid data query=false visual_root_scale=- visual_children=-1 probe=- problem=track test_track: stale package res://assets/tracks/core/test_track/test_track.track.res: the .glb changed since the import (package source_sha256 6ae310f7e58fbc9e0d044e97ae22a63a061f102dee63532546139af524fab9ae, cu
LOAD test_track mirrored=true err=Invalid data query=false visual_root_scale=- visual_children=-1 probe=- problem=track test_track: stale package res://assets/tracks/core/test_track/test_track.track.res: the .glb changed since the import (package source_sha256 6ae310f7e58fbc9e0d044e97ae22a63a061f102dee63532546139af524fab9ae, cur
CACHE test_track unchanged_after_mirrored_load=true same_object=true
== loader, .glb restored
LOAD test_track mirrored=false err=OK query=true visual_root_scale=(1.0, 1.0, 1.0) visual_children=1 probe=(73.91036, 2.0, 30.61468) problem=
LOAD test_track mirrored=true err=OK query=true visual_root_scale=(-1.0, 1.0, 1.0) visual_children=1 probe=(-73.91036, 2.0, 30.61468) problem=
CACHE test_track unchanged_after_mirrored_load=true same_object=true
```

## Mutants

```
M1_no_mirror rc=100 KILLED killers=test_mirrored_load_mirrors_collision_and_course_and_leaves_the_cached_package_unchanged
M2_no_sha_check rc=100 KILLED killers=test_changed_glb_is_refused_as_stale_with_a_named_reason
M3_no_scene_check rc=100 KILLED killers=test_dangling_import_with_a_missing_scene_is_not_imported
M4_no_schema_check rc=100 KILLED killers=test_wrong_schema_is_refused
M5_unanchored_result rc=0 SURVIVED killers=
M6_no_attribution rc=100 KILLED killers=test_track_build_passes_on_one_result_pass_line_with_a_package
M7_no_package_check rc=100 KILLED killers=test_track_build_decides_only_from_one_anchored_result_line
M8_mirror_mutates_cache rc=100 KILLED killers=test_mirrored_load_mirrors_collision_and_course_and_leaves_the_cached_package_unchanged
```

Scripts: scripts/ (run_all.sh, mutate.py, load_check.gd, make_pass_glb.gd, readme.sh).

## Revise (2026-12-05, after the LP, QL and engine reviews of 36b80247)

Each file is headed with HEAD, `git status --short src tests tools native` and the native source hash. Scripts: revise/scripts/.

| Gate | Result | File |
|---|---|---|
| Fail-first: the new tests against the unfixed code (HEAD 36b80247), --continue | 26 test cases | 2 errors | 27 failures | 0 flaky | 0 skipped | 0 orphans; failed: test_a_track_rebaked_in_the_same_process_loads_the_new_package test_package_of_another_track_or_format_version_is_refused test_package_without_a_visual_scene_is_refused test_an_invalid_track_id_or_a_null_out_is_refused test_track_build_passes_on_one_result_pass_line_with_a_package test_track_build_import_exit_code_after_pass_fails  | revise/fail_first/track_loader_test.txt |
| Parse check (5 changed .gd) | 5 ok, 0 errors | revise/gates/parse.txt |
| tools/core_greps.sh | 34 PASS, 0 FAIL, rc=0 | revise/gates/core_greps.txt |
| track_loader_test.gd | 26 test cases | 0 errors | 0 failures | 0 flaky | 0 skipped | 0 orphans rc=0 | revise/gates/track_loader_test.txt |
| tests/integration/pipeline | 124 test cases | 0 errors | 0 failures | 0 flaky | 0 skipped | 0 orphans rc=0 | revise/gates/integration_pipeline.txt |
| tests/unit --continue | 1515 test cases | 0 errors | 0 failures | 0 flaky | 0 skipped | 0 orphans rc=0; failing tests:  | revise/gates/unit_full.txt |
| Mutation (15 mutants, all killers named, --continue) | 15/15 killed | revise/mutation/summary.txt |
| track_build.sh on real files (Blender export + --import, scratch project) | see below | revise/track_build/summary.txt |
| PORT=24690 tools/regression.sh (last; HEAD's copy run from the scratchpad with ROOT set to the repo, attempt 3) | rc=0; 12 PASS, 0 FAIL; native source hash before/after: da9a9703a108 da9a9703a108 ; attempt 1 broke on a syntax error because another agent edited the working-tree tools/regression.sh mid-run (3/3 checks passed before it); attempt 2 was this agent's harness path error (nothing ran) | revise/regression_run.txt, revise/regression2/, revise/regression_run_attempt1_regression_sh_edited_mid_run.txt |

### Mutants

```
M1_no_mirror rc=100 KILLED killers=test_mirrored_load_mirrors_collision_and_course_and_leaves_the_cached_package_unchanged
M2_no_sha_check rc=100 KILLED killers=test_changed_glb_is_refused_as_stale_with_a_named_reason
M3_no_scene_check rc=100 KILLED killers=test_dangling_import_with_a_missing_scene_is_not_imported
M4_no_schema_check rc=100 KILLED killers=test_wrong_schema_is_refused
M5_unanchored_result rc=100 KILLED killers=test_track_build_decides_only_from_one_anchored_result_line
M6_no_attribution rc=100 KILLED killers=test_track_build_decides_only_from_one_anchored_result_line,test_track_build_passes_on_one_result_pass_line_with_a_package
M7_no_package_check rc=100 KILLED killers=test_track_build_decides_only_from_one_anchored_result_line
M8_mirror_mutates_cache rc=100 KILLED killers=test_mirrored_load_mirrors_collision_and_course_and_leaves_the_cached_package_unchanged
M9_LP2_no_cache_bypass_reload rc=100 KILLED killers=test_a_track_rebaked_in_the_same_process_loads_the_new_package
M10_LP10_import_rc_ignored rc=100 KILLED killers=test_track_build_import_exit_code_after_pass_fails
M11_G2_export_last_line_of_whole_log rc=100 KILLED killers=test_track_build_export_passes_when_a_blender_line_follows_exported
M12_LP9_cache_name_pinned rc=100 KILLED killers=test_track_build_passes_on_one_result_pass_line_with_a_package
M13_LP4_no_collision_format_check rc=100 KILLED killers=test_package_of_another_track_or_format_version_is_refused
M14_LP8_no_visual_check rc=100 KILLED killers=test_package_without_a_visual_scene_is_refused
M15_LP7_no_track_id_check rc=100 KILLED killers=test_an_invalid_track_id_or_a_null_out_is_refused
```

### Real track_build runs

```
== b1_failing_fixture
$ tools/track_build.sh failing_unknown_surface
TRACK_BUILD RESULT FAIL failing_unknown_surface: TRACK_IMPORT RESULT FAIL 1 fail, 3 not assessed, 0 warn (log /c/writechoice/Claude-Code-Game-Studios/production/qa/evidence/core-rebuild-story-040/revise/track_build/logs/failing_unknown_surface.import.log)
exit=1
RESULT lines in its --import log: 1
TRACK_BUILD --import exit code 0
absent C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/s040/proj_rv_232956/.godot/editor/filesystem_cache*
== b2_asymmetric_fixture
$ tools/track_build.sh asymmetric_track
TRACK_BUILD RESULT PASS asymmetric_track: TRACK_IMPORT RESULT PASS 0 fail, 0 not assessed, 0 warn
exit=0
RESULT lines in its --import log: 2
TRACK_BUILD --import exit code 0
deleted C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/s040/proj_rv_232956/.godot/editor/filesystem_cache10
== b3_test_track_pass
$ tools/track_build.sh test_track --skip-export
TRACK_BUILD RESULT PASS test_track: TRACK_IMPORT RESULT PASS 0 fail, 0 not assessed, 0 warn
exit=0
RESULT lines in its --import log: 2
TRACK_BUILD --import exit code 0
deleted C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/s040/proj_rv_232956/.godot/editor/filesystem_cache10
== b4_failing_fixture_again
$ tools/track_build.sh failing_unknown_surface
TRACK_BUILD RESULT FAIL failing_unknown_surface: TRACK_IMPORT RESULT FAIL 1 fail, 3 not assessed, 0 warn (log /c/writechoice/Claude-Code-Game-Studios/production/qa/evidence/core-rebuild-story-040/revise/track_build/logs/failing_unknown_surface.import.log)
exit=1
RESULT lines in its --import log: 1
TRACK_BUILD --import exit code 0
deleted C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/s040/proj_rv_232956/.godot/editor/filesystem_cache10
== loader after the imports
LOAD test_track mirrored=false err=OK query=true visual_root_scale=(1.0, 1.0, 1.0) visual_children=1 probe=(73.91036, 2.0, 30.61468) problem=
LOAD test_track mirrored=true err=OK query=true visual_root_scale=(-1.0, 1.0, 1.0) visual_children=1 probe=(-73.91036, 2.0, 30.61468) problem=
CACHE test_track unchanged_after_mirrored_load=true same_object=true
LOAD failing_unknown_surface mirrored=false err=File not found query=false visual_root_scale=- visual_children=-1 probe=- problem=track failing_unknown_surface is not imported: no package res://assets/tracks/core/failing_unknown_surface/failing_unknown_surface
LOAD failing_unknown_surface mirrored=true err=File not found query=false visual_root_scale=- visual_children=-1 probe=- problem=track failing_unknown_surface is not imported: no package res://assets/tracks/core/failing_unknown_surface/failing_unknown_surface.
LOAD asymmetric_track mirrored=false err=OK query=true visual_root_scale=(1.0, 1.0, 1.0) visual_children=5 probe=(0.0, 0.5, -10.0) problem=
LOAD asymmetric_track mirrored=true err=OK query=true visual_root_scale=(-1.0, 1.0, 1.0) visual_children=5 probe=(0.0, 0.5, -10.0) problem=
CACHE asymmetric_track unchanged_after_mirrored_load=true same_object=true
LOAD no_such_track mirrored=false err=File not found query=false visual_root_scale=- visual_children=-1 probe=- problem=track no_such_track is not imported: no package res://assets/tracks/core/no_such_track/no_such_track.track.res; re-import res://assets/track
LOAD no_such_track mirrored=true err=File not found query=false visual_root_scale=- visual_children=-1 probe=- problem=track no_such_track is not imported: no package res://assets/tracks/core/no_such_track/no_such_track.track.res; re-import res://assets/tracks
```
