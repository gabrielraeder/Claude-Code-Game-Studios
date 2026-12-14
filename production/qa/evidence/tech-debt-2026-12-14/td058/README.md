# TD-058 evidence (2026-12-14): track_build.sh time limit covers the Blender export and the preset step

## What changed

- `tools/track_build.sh`: the export (Blender) and preset steps now run under the existing `run_limited` helper, as
  `--import` and load already did (TD-049). All four share ONE deadline, `TRACK_BUILD_TIMEOUT` seconds (default 1200)
  from the start of the first limited step that runs: the export, or the preset with `--skip-export`. The first
  `run_limited` call sets `DEADLINE`; later calls share it (before, `DEADLINE` was set just before `--import`). A step
  still running at the limit fails the build with
  `the <export|preset|--import|load> step hit the time limit of N s (TRACK_BUILD_TIMEOUT; log ...)`.
  The header and the TRACK_BUILD_TIMEOUT comments now name all four steps.
- `tests/integration/pipeline/track_build_load_test.gd`: two new tests,
  `test_td058_a_hung_export_hits_the_time_limit_and_names_the_step` (a stand-in Blender that sleeps; an empty
  placeholder `<id>.blend` in the scratch project, never a real .blend) and
  `test_td058_a_hung_preset_hits_the_time_limit_and_names_the_step` (the stand-in Godot sleeps on the preset run).
  `_assert_hang_stopped` takes the step from a `HANG_STEPS` table; `_run_build` can run without `--skip-export`.

## Owner's calls

- 2026-12-14: one shared deadline that starts at the first limited step and covers export, preset, `--import` and
  load (not a separate limit per step).
- 2026-12-14: `tools/track_build.sh` is a stamped input of the story 071 real run
  (`core-rebuild-story-071/real/track_build_sh.sha256`, checked by track_build_load_test.gd AC3) and of the story 042
  run of record (`tools/legacy_blend_compare.gd` INPUT_GLOBS). The owner allowed re-recording both, the way commit
  cf18e9a1 (TD-049) did.

## Validation before the re-record (`run.sh`, one godot.lock hold, originals restored by trap; `validation/`)

- `fail_before_orig_script.txt`: the new tests against the original script: both TD-058 tests FAIL (the build ran the
  full 60 s hang).
- `mut/` and `validation/m058*.txt`, mutants on the fixed script, each killed (exit 100):
  - m058a_export_unlimited (export not under `run_limited`): the export test FAILS (60.9 s), the preset test passes.
  - m058b_preset_unlimited (preset not under `run_limited`): the preset test FAILS (61.6 s), the export test passes.
- `track_build_load_after.txt`: all time-limit tests pass on the fix; the one failure is AC3 (stamp, before the
  re-record). `pipeline_after.txt`: 178 cases, 8 failures, all stamp failures (AC3 sha + 7 castle "stale evidence").
- `parse.txt`, `core_greps_after.txt`: bash -n and parse check exit 0; core greps exit 0.

## Re-record (`rerecord.sh`; `gates/rerecord_info.txt`, `gates/gates_real.txt`)

`LOCK=<godot.lock> bash production/qa/evidence/core-rebuild-story-071/gates.sh real`, exit 0 in 220 s. It runs the
071 real build of test_track (Blender export of art_src/tracks/test_track.blend, --import, load) and then the story 042
`run_of_record/run_of_record.sh` (Blender saves castle_circuit.blend, the script git-restores it and removes the
.blend1, then exports, builds, compares and audits). Both scripts take and release the lock per step themselves.
Exit codes match cf18e9a1's run (compare_shipped 1, audit_planted 1, audit_rscc 1 are the expected negatives).
After the run `git status` shows no .blend or .blend1 modified or untracked; run_info.txt: blend restored to 5dacc704,
.blend1 absent.

| Stamp | Old (cf18e9a1) | New |
|---|---|---|
| track_build.sh (LF) sha256 | 6c312a860a1a5e2739cd01583ba12043351da6c3fab3dc87c160ef071eb77416 | 5cc455b0d8d28c89ba9fd5363a411af210b57b8de963f62c6f9410e61558d313 |
| run of record inputs sha256 | e50ca4e63a6b9db22f6b86bc9c04c519b489fc391ea6b86747923aaf971da6ad | a0e53db41020c53500df0b2b8924f4ca414631bacc8d8074a8fdd2e37fe2b148 |
| resave_blend (Blender re-save, not kept) | e47ff52ca7200ed1cb8f10d4e9802074eed20e6648a4e893d1a0211569cf9c2d | 45f23206c16825d9403e9bb2531d24c2ebf3a60dd66314e0204598518d92f885 |
| blend (committed castle_circuit.blend) | 5dacc7049818bd47228f9eaddd8bc872939cdd980281a1a560be71c185524125 | unchanged |
| glb / resave_glb | 6dcc8892f2ba47c73f3407ab4f39dd5890075f4f19e92b988095d7cfbd3383d4 | unchanged |
| package | 27ddd9de6121fb8ee95beb6cfccbd6977f61f39f9804626426519d93a7ccd983 | unchanged |

Results: test_track PASS (0 fail, 62 warn, loads unmirrored and mirrored); castle_circuit PASS (0 fail, 2503 warn,
loads unmirrored and mirrored). In this run the castle build (export through load) took about 20-25 s.

## Gates after the re-record (`gates.sh`, one godot.lock hold; `gates/`)

- `gate_parse.txt`: bash -n tools/track_build.sh exit 0; parse check of the test exit 0.
- `gate_pipeline.txt`: tests/integration/pipeline 178 cases, 0 failures (no stale-evidence failure), exit 0.
- `gate_unit.txt`: tests/unit --continue, 1723 cases, 0 failures, exit 0. Trimmed (over 1 MB): first and last 400
  lines; the full log stays in the session scratchpad (td/td058b/out/gate_unit.txt).
- `gate_core_greps.txt`: exit 0.
- `gate_regression.txt`, `regression/` (top-level logs only; trace CSVs stay in the scratchpad): 10/11 checks PASS;
  sole FAIL the expected track_check_mesh castle_circuit mesh.slope route main sample 767. Trace compare IDENTICAL
  vs golden on all traces. item_net and net_stress passed first run (no rerun).

ANSI colour codes are stripped from every log here.
