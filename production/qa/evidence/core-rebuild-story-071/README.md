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
