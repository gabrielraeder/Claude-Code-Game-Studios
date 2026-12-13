# Story 071 evidence: track_build.sh loads the package it builds

Run 2026-12-13 by `gates.sh all` (this folder; Godot and Blender runs behind the shared lock). Godot
4.8-beta3 c51ff06e8, Blender 5.3.

## Per criterion

| AC | Result | Evidence |
|---|---|---|
| AC1 Load after PASS | PASS. `tools/track_build.sh test_track` (real Blender export, real `--import`): `TRACK_BUILD RESULT PASS test_track: TRACK_IMPORT RESULT PASS 0 fail, 0 not assessed, 62 warn; loads unmirrored and mirrored`, exit 0; the load log shows `TRACK_LOAD unmirrored OK` and `TRACK_LOAD mirrored OK` (1442 ground triangles, 37 gates). Tests `test_ac1_*` pass. | `real/track_build_test_track.txt`, `real/test_track.load.txt`, `suites/track_build_load.txt` |
| AC2 Load failure is a FAIL | PASS. A package re-saved with a wrong `bake_key` and a package truncated to its first half, each planted in a scratch tracks root under `user://story071_<pid>/` (never the repository), give `TRACK_BUILD RESULT FAIL test_track: package does not load (<the loader's problem>) (log <logs>/test_track.load.log)`, exit 1; a mirrored refusal, no or two RESULT lines, a PASS for another track and a PASS with exit 3 are FAILs too. | `suites/track_build_load.txt`, mutant below |
| AC3 Real tracks | PASS. Castle: story 042's run of record re-run (its `inputs` stamp covers `tools/track_build.sh`, so this change made it stale): `TRACK_BUILD RESULT PASS castle_circuit: TRACK_IMPORT RESULT PASS 0 fail, 0 not assessed, 2503 warn; loads unmirrored and mirrored`, exit 0, both loads OK (60147 ground triangles, 253 gates); its other exit codes are the recorded ones (compare_shipped 1, audit_planted 1, audit_rscc 1 are its negative controls). Fresh clone: `fresh_clone_import_test.gd` (runs `tools/ci/fresh_clone_import.sh --guards` on a clean copy) passed every test case in the pipeline suite; that script does not call `track_build.sh`. `castle_bootstrap_test.gd` and `castle_import_rules_test.gd` pass against the re-run 042 files. | `real/track_build_castle_circuit.txt`, `real/castle_circuit.load.txt`, `real/run_of_record_042.txt`, `suites/pipeline.txt` |

`art_src/tracks/castle_circuit.blend`: re-saved and put back by the 042 run of record itself (`git restore`, step 4,
`restore_blend 0`); its `.blend1` was removed by that script (`remove_blend1 0`). `real/art_src_status_after.txt` is
empty: `art_src/` is clean after the runs.

## Gates

- Parse: `parse/parse.txt`, ok for `tools/track_load_check.gd`, `tests/integration/pipeline/track_build_load_test.gd`,
  `tests/integration/pipeline/track_loader_test.gd`. `bash -n`: `parse/bash_n.txt`, exit 0 for `tools/track_build.sh`
  and `gates.sh`.
- Suites (gdUnit `--continue`, port 24690): `suites/track_build_load.txt` 8 cases, `suites/pipeline.txt` 165 cases
  (11 suites), `suites/unit.txt` 1652 cases (65 suites; log trimmed to its first and last 400 lines). **Every failure
  in the integration runs is the native guard in `before()`**: "stale native DLL: sources hash 69fea17d... but the
  loaded DLL says 04194442...". The working tree held story 050's unbuilt native work in progress
  (`native/src/kart/kart_contact_solver.*`) during the run; this story changes no native source and did not build it
  (coordinator instruction). Pipeline: 4 failures, one per suite that has the guard (`exporter_round_trip`,
  `fresh_clone_import`, `track_build_load`, `track_loader`), every test case passed. Unit: 49 failures; the trimmed
  log shows guard failures (`collision_load_and_mirror`, `race_sim_*`) and `suites/unit_failures.txt` (the gdUnit XML)
  names `native_hash_parity_test` and `native_toolchain_test` (the same stale hash). No unit test reads a file this
  story changes. The unit gate is therefore **not clean** and must be re-run after story 050 builds its native.
- `suites/track_build_load.txt` was re-run alone after the retained load logs were renamed from `.load.log` to
  `.load.txt` (`*.log` is gitignored, so a clone would not have them): 8 of 8 pass, 0 failures, exit 0. The native
  guard passed in that run (the DLL had been rebuilt by then).
- Mutant M1, load step skipped (`mutation/m1_skip_load.diff`: the PASS branch prints PASS without loading, the
  pre-071 line): `track_build_load_test.gd` fails 5 of 8 tests (AC1 end to end on the missing load log; all four
  AC2 build tests) - killed (`mutation/m1_skip_load.txt`). Restored from the kept copy, `cmp` identical.

## Review fixes (2026-12-13)

LP APPROVE with notes, QL GAPS. Fixed, then re-run with `gates.sh review` (real runs, the 042 run of record, mutants
M1-M4) and `SKIP_REAL=1 gates.sh review` (mutants and suites again after a test-only CRLF fix). Where this section
and the text above differ, this section is current.

- **QL AC1 / M4.** `tools/track_load_check.gd`: the OK line's side and its new `mirrored=<bool>` field come from
  `LoadedTrack.mirrored`, not the loop variable; a load that returns the other side is a refusal. The in-process
  and end-to-end AC1 tests assert `mirrored=false` then `mirrored=true`.
- **QL AC3 / LP 4.** The AC3 test is now
  `test_ac3_retained_real_runs_match_the_current_script_and_the_real_packages_load_both_ways`, documented as
  evidence-bound: it compares the sha256 of the current `tools/track_build.sh` (LF text) with the one the real runs
  recorded (`real/track_build_sh.sha256`), reads each real package with CACHE_MODE_IGNORE and checks its
  `bake_key.left(16)` against the retained load log, and loads both real packages both ways in process now, expecting
  the retained OK lines exactly. A missing real package fails it.
- **LP 2.** `tools/track_build.sh`: the load helper is labelled "Step 5 (load) ... defined here because step 4's PASS
  branch calls it", and the call site carries "# 5. load".
- **LP 3.** `String(args["root"])`; `check()` keeps the preloaded `_Loader` type, documented: it is TrackLoader itself,
  loaded by path per ADR-0005 NV-7 so the tool does not depend on the global class cache.
- **QL advisory.** `test_ac2_the_check_exits_2_on_bad_usage` (a child Godot: unknown argument, no track id). Also
  `test_ac2_only_an_anchored_load_result_line_decides` (kills M3).
- **LP 6, class cache.** `.godot/global_script_class_cache.cfg` was already modified in the working tree by others;
  its sha256 was the same before and after a direct `track_load_check.gd` run and before and after the
  `track_build_load_test.gd` suite (`suites/class_cache_review.txt`). Neither rewrote it. Not staged.
- **Real runs re-made** with the final script: test_track and castle_circuit PASS with both loads OK, `mirrored=` on
  each OK line (`real/`). The 042 run of record was re-run again (its stamp covers `tools/track_build.sh`) and
  committed on its own. `art_src/` clean afterwards (`real/art_src_status_after.txt`). The test_track build rewrites
  `assets/tracks/core/test_track/test_track.glb.import` while it runs (preset step and `--import`); after the run it
  is identical to the committed file (no diff), so nothing was restored.
- **Test bug found and fixed:** the end-to-end AC1 test asserted `", mirrored=false\n"` on the raw load log, which is
  CRLF on Windows; `_run_build` now strips CR. The first review run's AC1 failure was this.

| Mutant | Change (`mutation/<name>.diff`) | Killed by | Restore |
|---|---|---|---|
| M1 `m1_skip_load` | PASS branch prints PASS without loading | AC1 end to end, the four AC2 build tests, anchored test, AC3 | cmp identical |
| M2 `m2_no_load_exit_check` | drops the `lrc` exit-code check after a load PASS | `test_ac2_no_load_result_line_or_a_load_crash_after_pass_fails_the_build` (and AC3, script hash) | cmp identical |
| M3 `m3_unanchored_load_result` | `^TRACK_LOAD RESULT` anchor removed from the result grep | `test_ac2_only_an_anchored_load_result_line_decides` (and AC3, script hash) | cmp identical |
| M4 `m4_always_unmirrored` | `load_track(track_id, false, loaded)` always | `test_ac1_the_check_loads_a_good_package_unmirrored_then_mirrored`, AC1 end to end, AC3 | cmp identical |

Gates under one lock (`suites/*_review.txt`): `build_native.sh --check` exit 0; parse ok for the three changed .gd
files and `bash -n` exit 0 for the two .sh files; `track_build_load_test.gd` 10/10 exit 0; pipeline 167/167 exit 0
(castle_bootstrap and castle_import_rules pass on the re-run 042 files); unit 1652/1652 exit 0. These replace the
stale-DLL runs above (`suites/unit.txt`, `suites/pipeline.txt`). The coordinator's `suites/unit_rerun.txt` and
`suites/pipeline_rerun.txt` are not committed (the latter ran mid-edit and is invalid).

## Review fixes, round 2 (2026-12-13)

LP APPROVE, QL ADEQUATE; three advisories closed.

- **The mtimes of `mutation/m*.txt` and `suites/*_review.txt` (05:15:09-11, alphabetical).** I rewrote them by hand
  after the runs: a `sed -i 's/\x1b\[[0-9;?]*[A-Za-z]//g; s/\x1b//g'` loop over `mutation/*.txt` and
  `suites/*_review.txt`. `gates.sh`'s own `strip` removes only `ESC[...m`, so other escape sequences from the gdUnit
  console were still in the logs. That loop removed ANSI escape bytes and nothing else. `sed -i` rewrites every file it
  is given, in glob (alphabetical) order, changed or not. The test results in them are unchanged. The `review2` step of
  `gates.sh` now strips in the same step.
- **`track_build_load_test.gd`:** `test_ac2_the_check_exits_2_on_bad_usage` returns right after the failed assert
  when there is no console Godot; `_run_build` does the same (it would also have started the stand-in with an empty
  `REAL_GODOT`).
- **`tools/track_load_check.gd`:** the OK line prints `side` (after the guard it always equals the loaded side); the
  `mirrored=<bool>` field stays the observed `LoadedTrack.mirrored`. The output text is unchanged.
- `tools/track_load_check.gd` is not in `INPUT_GLOBS` (`tools/legacy_blend_compare.gd`), so story 042's run of record
  stays current and was not re-run.
- Under one lock (`gates.sh review2`): parse ok for the three .gd files and `bash -n` exit 0 (`suites/parse_review2.txt`);
  `track_build_load_test.gd` 10/10 exit 0; pipeline 167/167 exit 0 (`suites/*_review2.txt`).
