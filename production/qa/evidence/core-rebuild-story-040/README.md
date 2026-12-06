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
