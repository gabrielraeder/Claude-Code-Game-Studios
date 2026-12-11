# Core-rebuild story 042: Castle Circuit .blend bootstrap, evidence

Story: `production/epics/core-rebuild/story-042-castle-blend-bootstrap.md` (ends **Blocked** on AC2; see its Progress
Notes). Suite: `tests/integration/pipeline/castle_bootstrap_test.gd` (9 tests). Every Godot run was made inside the
shared Godot lock on port 24690. Gate files are headed with `git rev-parse HEAD` and `git status --short src tests
tools native`. `regression/out/` and `exit_safety/out/` are gitignored (`out/`): the per-check logs stay on the
machine that ran them; the summaries are in `regression/regression.txt` and `exit_safety/exit_safety.txt`.

## Gate table

| Gate | Result | Evidence |
|---|---|---|
| Parse (suite, `tools/legacy_blend_compare.gd`, `tools/legacy_blend_source.gd`; `bash -n` of `tools/core_greps.sh`, `run_of_record.sh`, `gates.sh`; Python AST of `legacy_to_blend.py`, `legacy_blend_audit.py`) | PASS | `parse/parse.txt` |
| `tools/build_native.sh --check` | PASS (no native source changed) | `build_check/build_check.txt` |
| `tools/core_greps.sh` | PASS, rc 0 (the legacy rule now also names the story-042 tools) | `core_greps/core_greps.txt` |
| `tools/native_exit_safety.sh` | PASS, rc 0 | `exit_safety/exit_safety.txt` |
| Story suite `castle_bootstrap_test.gd` | PASS, 9/9 | `castle/castle.txt` |
| Full `tests/unit --continue` | PASS, 1515 tests, 0 failures, 0 errors, 0 orphans; `test_scripted_run_matches_the_golden_hash_of_this_machine` PASSED (golden hash unchanged) | `unit/unit.txt` |
| `PORT=24690 tools/regression.sh` | PASS, 11/11, warnings 0, `trace compare vs golden` PASS (no item_net / net_stress flake) | `regression/regression.txt` |
| Mutation (6 mutants + control) | 6/6 killed by the named test; control passes; every file restored (cmp) | `mutation/results.txt`, `mutation/*.txt` |

## Run of record (`run_of_record/`, `run_of_record.sh`)

One chain, 2026-12-06 05:50-06:01: `tools/legacy_blend_source.gd` -> `tools/blender/legacy_to_blend.py` ->
`tools/track_build.sh castle_circuit` -> `tools/legacy_blend_compare.gd --settings=waived` and `--settings=shipped` ->
`tools/blender/legacy_blend_audit.py` on the `.blend`, then on a planted copy (a `src/legacy` custom property).
Exit codes: `exit_codes.txt`. The `.blend` was re-saved by this run (sha256 `4aefbb55...`, the committed one); the
exported `.glb` is byte-identical to the earlier runs (`f9cf76ce...`).

**Current run of record (2026-12-11 06:12, HEAD `ba18e19c`, re-run by story 069 after its decisions D9-D13; committed in
`15135d05`).** The figures below the table are the 2026-12-06 run; the current `run_of_record/` files read: exit codes
blend_source 0, legacy_to_blend 0, track_build 0, compare_waived 0, compare_shipped 1, audit 0, planted_save 0,
audit_planted 1. `TRACK_IMPORT RESULT PASS 0 fail, 0 not assessed, 2503 warn` (`track_build.txt`,
`castle_circuit.import.log`). Inventory (`audit.txt`): ground 60147 triangles in 7 `ground_<surface>` meshes (road
58314); walls 27204: `walls_standard` 25014, `walls_standard_wide` 1503 (story 069 AC3 split plus the D11 drop face),
`walls_standard_slope` 1 (story 069 D9, I16 triangle), `walls_rough` 686; Visual 82; empties checkpoint 253, respawn
229, grid 12, mover 5, probe 1, track 1; 4 POLY route curves. Compare waived (`compare_waived.txt`): RESULT PASS 0 fail;
gates origin 0.0000 m, s 0.0000 m; routes 0.0000 m; movers 0.000602 m; `compare.collision_vs_generator` the generator
bake's 87433 triangles (ground 60231, walls 27202) == the package's 87351 ground + wall triangles + 82 Visual faces.
Compare shipped (60 m first corner): RESULT FAIL 1 fail, the builder builds no course, as designed. Audit PASS; planted
copy FAIL (2 lines). Story 042's AC2 close uses this run (its Open line); story 069's suite
`tests/integration/pipeline/castle_import_rules_test.gd` reads the same files.

| AC | Result | Where |
|---|---|---|
| AC1 Bootstrap | PASS: ground 60149 triangles in 7 `ground_<surface>` meshes with `surf_<surface>` materials; walls 27202 in `walls_standard` / `walls_rough` with `wall_<name>`; 82 Visual triangles; empties checkpoint 253, respawn 229, grid 12, mover 5, probe 1, track 1; 4 POLY route curves (main cyclic). No item box: the frozen Castle has none | `audit.txt`, `legacy_to_blend.txt` |
| AC2 Through the pipeline | **BLOCKED**: `TRACK_IMPORT RESULT FAIL 1513 fail, 0 not assessed`: I9 x1511, I15.first_corner x1, I16 x1, nothing else. Each is frozen geometry against a rule; proposals in `docs/architecture/proposals/` (`adr-0005-i9-wall-route-distance.md`, `adr-0004-per-track-first-corner.md`, `adr-0005-i16-shared-edge-miss.md`) | `track_build.txt`, `castle_circuit.import.log` |
| AC3 Matches the generator course | PASS with the story-034 first-corner waiver: gates origin 0.0000 m, s 0.5222 m; routes 1.0128 m (tolerance 3.22 m); spans, poses, surface ids identical; 87351 triangles bit-identical to the blend source; movers 0.000602 m; mesh track_check drive-free checks PASS both ways (mesh.slope NOT_ASSESSED by story-035 design). Shipped 60 m: the builder builds no course (blocked with AC2) | `compare_waived.txt`, `compare_shipped.txt` |
| AC4 Boundary | PASS for the `.blend` (whole decompressed file and every ID name / string property), the `.glb` and the `.glb.import`; the planted copy FAILs. Package: none exists while the import refuses (blocked with AC2). Tools listed in story 065 "Retire at A3" | `audit.txt`, `audit_planted.txt` |

**The compare's `lap_length -0.1458 m` (main's last sample 0.1458 m off):** explained, not a fault. The exporter
re-samples each route curve uniformly at `curve_expand_spacing_m` 1.0 (`tools/blender/export_track.py` `_resample`),
which cuts the corners of the 922-point main polyline: closed length 1145.8748 -> 1145.7290 m, exactly -0.1458 m
(`diagnosis/lap_resample.txt`). The s deficit accumulates to the lap end.

## Diagnosis (`diagnosis/`)

Scripts are kept as `.txt` (Godot would load a `.gd` here). `track_build1.txt`: the first import, before the 82
vertical trick_ramp faces moved to Visual (I8 FAIL then). `compare4.txt`: the previous agent's compare. `i9front`,
`i9class`, `i9power`, `i9ground`: the I9 numbers of the proposal. `diag_i16.gd.txt` / `diag_i16_run1.txt`: the I16
edge miss in both queries. `lap_resample`: the lap_length gap.

## Mutation (`mutation/mutation.sh`)

Producer mutants change a tool, re-run it into the run of record, restore the tool (so the stamp check does not kill
it trivially), then run the suite. Input mutants change one file the suite reads.

| Mutant | Killer |
|---|---|
| P1 audit never FAILs a forbidden string | `test_ac4_audit_finds_no_src_legacy_in_the_blend_glb_and_import_file` |
| P2 compare gate tolerance x0.1 | `test_ac3_waived_compare_passes_every_compare_and_mesh_line_in_fresh_output` |
| T1 an extra FAIL line in the import log | `test_ac2_blocked_import_fails_only_on_i9_first_corner_and_i16_while_the_three_proposals_are_open` |
| T2 the I16 proposal no longer Proposed | the same AC2 test (the flip) |
| T3 the audit stamp names another `.blend` | `test_ac1_blend_holds_ground_walls_course_empties_and_route_curves_in_the_fresh_audit` (stale evidence) |
| T4 the audit tool missing from story 065's list | `test_ac4_bootstrap_tools_are_listed_for_retirement_at_a3` |

Not mutated: `tools/legacy_blend_source.gd` and `tools/blender/legacy_to_blend.py` (each re-run rewrites the
gitignored blend source or the `.blend`; their outputs are pinned by the audit inventory and the compare's geometry
line instead).

## Unblocked 2026-12-11

The three proposals are Accepted (ADR-0004 v3.5, ADR-0005 v3.4) and story 069 is Complete, so AC2-AC4 were
re-verified at HEAD 564f15c9 plus this change. Where this section and the sections above differ, this section is
current.

**Tool changes.**
- `tools/legacy_blend_compare.gd`: `--settings=accepted|shipped|waived`. `accepted` (new) bakes with the import's own
  context, checks that the accepted legacy waivers apply as the import applies them (`PASS measure waivers`,
  `TrackBaker.with_waivers`), then builds its course under them (first_corner_min_m 35.000). It also loads the real
  package through `TrackLoader` unmirrored and mirrored (`package.load` lines), compares the package's own course
  with the generator course (`compare.package.gates|routes|surface_spans|poses`) and runs the mesh checks on the
  package (`package.<side>.mesh.*`). The D9 `mesh.slope` NOT_ASSESSED tolerance is removed: `finish` (now public)
  counts every NOT_ASSESSED line.
- `tools/blender/legacy_blend_audit.py`: scans the package too (`boundary.package`; a missing package FAILs); the
  stamp gains `package=`.
- `run_of_record/run_of_record.sh`: the compare loop runs `accepted shipped waived`.

**Run of record** (`run_of_record/`; exit codes: compare_accepted 0, compare_shipped 1, compare_waived 0, audit 0,
audit_planted 1). `compare_accepted.txt`: RESULT PASS 0 fail 0 not assessed, `package.load` PASS both sides,
`compare.package.*` PASS with the same figures as `compare.*`, `package.<side>.mesh.slope` PASS (22.1 deg <= 26.5).
`audit.txt`: PASS boundary.package (3655332 bytes, RSRC). The package's sha256 was the same before and after the run
(27ddd9de...d983) and the exported `.glb` is byte-identical to the committed one (6dcc8892...).

**The .blend is not committed.** The full run re-saved `art_src/tracks/castle_circuit.blend` (sha256 82a92426...;
committed 5dacc704...) with the same SAVED counts and a byte-identical `.glb` export. Blender saves are not
byte-deterministic, so it was restored with `git restore` and the downstream steps (track_build, the three compares,
the audit and the planted copy) were re-run so their stamps name the committed `.blend` (`run_info.txt`).
`legacy_to_blend.txt` keeps the full run's SAVED line, whose hash is the re-saved file's. Owner decision 2026-12-11:
the AC1 test no longer compares that hash; it checks the SAVED counts and that the run's exported `.glb`
(`track_build.txt` stamp `glb`) is byte-identical to the committed one. `art_src/tracks/castle_circuit.blend1`
(untracked, Blender's backup) was not deleted by this work, but it was no longer on disk at the end of it
(`art_src/tracks/` modified 2026-12-11 15:59); reported to the coordinator.

**AC3** is met on the imported package (owner decision 2026-12-11): the mesh checks pass on the package. The frozen
generator bake's own `tools/track_check_mesh.gd` mesh.slope FAIL at main sample 767 stays as regression.sh's tripwire
(story 069 D11 moved that face to a wall in the `.blend` and package only).

**Suite** `tests/integration/pipeline/castle_bootstrap_test.gd`: 11 cases, 11 PASS (`unblocked/mutation/baseline.txt`,
again after every restore in `final.txt`).

**Mutation** (`unblocked/mutation/mutants.sh.txt`, `summary.txt`; every mutant exit 100, every file restored, the
sha256 lists before and after identical):

| Mutant | Killer |
|---|---|
| M1 accepted mode skips `TrackBaker.with_waivers` for its own pass (tool re-run into the run of record with the genuine stamp, tool restored): first_corner_min_m 60, no course | `test_ac3_accepted_compare_passes_every_compare_mesh_and_package_line_in_fresh_output` (also the AC2 package and collision tests) |
| M2 `finish` tolerates a `.mesh.slope ` NOT_ASSESSED line again (the old D9 behaviour: the watch-fail) | `test_ac3_compare_result_counts_a_mesh_slope_not_assessed_line_as_a_failure` (exit 0, expected 1) |
| M3 `package.load unmirrored` PASS -> FAIL | `test_ac2_package_loads_unmirrored_and_mirrored_through_track_loader` |
| M4 the `PASS boundary.package` line removed from `audit.txt` | `test_ac4_audit_finds_no_src_legacy_in_the_blend_glb_import_file_and_package` |
| M5 the `compare.package.gates` basis 0.0280 -> 0.0290 deg (the `compare.gates` line untouched) | `test_ac3_accepted_compare_passes_every_compare_mesh_and_package_line_in_fresh_output` (the new per-line pin) |
| M6 a SAVED count changed (routes=4 -> 5) | `test_ac1_bootstrap_runs_of_record_saved_the_blend_from_the_blend_source` |
| M7 the run's exported `.glb` differs from the committed one (`track_build.txt` stamp glb) | `test_ac1_bootstrap_runs_of_record_saved_the_blend_from_the_blend_source` (also AC2, stale evidence) |

**Gates** (`unblocked/gates.sh`, outputs and `exits.txt` beside it): parse ok (the four story-042 `.gd` files, `bash -n` of gates.sh and
run_of_record.sh, python ast of the two Blender scripts); build_native --check 0; core_greps 0; native_exit_safety 0;
unit 1642/1642; integration race 54 (48 run, 6 skipped, 0 fail), kart 9/9, course 55/55, networking 27/27,
drive_test 9/9, pipeline 157/157.

Regression (`regression.txt`, `out/regression/`): 9/11 PASS, RESULT FAIL, attributed:
- track_check_mesh castle_circuit: FAIL mesh.slope main sample 767 on the frozen generator bake (9.620 m tall), the
  deliberate tripwire (story 069 D11). Expected.
- net_stress_test: 4/4 summaries and places, but one host log line at the race end, `ERROR: Unable to send packet on
  channel 0, max channels: 0` (`modules/enet/enet_packet_peer.cpp:64`), just before two finished clients leave.
  Story 042 changed no runtime code (`git status --short src native` empty; only `tools/`, the suite and evidence), so
  this is not a story-042 regression; not re-run. Reported to the coordinator.
- trace compare vs golden PASS: golden 49451054b9eb8ce1e683984bdd8916f4ef2b5f54fb8022c187bc5cf16ee39226 unchanged.
  track_check_mesh dungeon_depths and item_net_test PASS this run.

regression.sh was not loosened.

### Review fixes 2026-12-11

The owner decided to fix all four review findings, then close. Settled, not changed here: AC3 = the mesh checks on the
imported package; AC1 checks the SAVED counts and `.glb` byte identity, not the `.blend` sha256 (Blender saves are not
byte-deterministic); `track_build` loading the package is story 071. Where this subsection and the text above differ,
this subsection is current (it supersedes the "downstream re-run" and the `track_build.txt`-stamp reading of AC1).

**Fixes.**
1. AC1 `.glb` identity reads the right export. `run_of_record.sh` now exports the `.blend` that `legacy_to_blend.py`
   has just saved, before any restore, with `tools/blender/export_track.py --out build/legacy_tracks/castle_circuit_resave.glb`
   (`run_of_record/resave_export.txt`: `resave_blend=` the saved `.blend`'s sha256, the exporter's output,
   `resave_glb=` the export's sha256). The AC1 test asserts `resave_blend` equals the SAVED line's sha256 and
   `resave_glb` equals the committed `.glb`'s; the false comment ("the .blend that run saved is the committed one") is
   gone: after the restore, track_build and the audit read the committed `.blend`.
2. `run_of_record.sh` reproduces the evidence by itself, in one run: blend source, bootstrap save, the re-save export,
   `git restore art_src/tracks/castle_circuit.blend`, removal of Blender's backup `art_src/tracks/castle_circuit.blend1`
   (that exact path, plain `rm`, only when it exists), track_build, the three compares, the audit and the negative
   controls. `run_info.txt` (HEAD, `git status` before and after, the `.blend`'s sha256 after the restore, the
   `.blend1` presence) and `exit_codes.txt` are written by the script.
3. The accepted compare is tied to its package and waivers. `tools/legacy_blend_compare.gd`'s stamp gains `package=`
   (the package's sha256; `missing` on a machine without it, then reported and skipped like the other gitignored
   inputs); `INPUT_GLOBS` and the script's bash `inputs_sha()` gain `assets/data/core/legacy_track_waivers.tres` and
   `tools/track_check_mesh.gd` (both hashes agreed, 3663428a..., before the run). The suite's `_compare` freshness
   check compares `package`; `inputs` covers the two new files.
4. `boundary.package` is seen failing. `tools/blender/legacy_blend_audit.py --package=PATH` scans another package file
   (the "OBSERVE input" line names it). The run copies the package to `build/legacy_tracks/` (never the repository
   tree): `castle_circuit_planted.track.res` with `res://src/legacy/planted.gd` appended, audited with the planted
   `.blend` copy (`audit_planted.txt`: `FAIL boundary.package 3655359 bytes hold 'src/legacy' x1`, 3 FAIL lines,
   exit 1), and `castle_circuit_rscc.track.res`, the package with its first four bytes `RSCC`, audited with the
   committed `.blend` (`audit_rscc.txt`: `FAIL boundary.package ...: not an uncompressed RSRC resource, cannot scan`,
   exit 1). The AC4 test asserts both.

**Run of record** (2026-12-11 17:00, HEAD 28d2cb5e plus these changes; `run_info.txt`, `exit_codes.txt`): blend_source
0, legacy_to_blend 0, resave_export 0, restore_blend 0, remove_blend1 0, track_build 0, compare_accepted 0,
compare_shipped 1, compare_waived 0, audit 0, planted_save 0, planted_package 0, rscc_package 0, audit_planted 1,
audit_rscc 1. The bootstrap saved a `.blend` with sha256 e1f74919... (SAVED counts unchanged); its export
`resave_glb=6dcc8892...` is byte-identical to the committed `.glb`. After the restore the `.blend` is the committed
5dacc704... and no `.blend1` is left (`run_info.txt`; `git status` shows no change under `art_src/`). Every other
figure is as in the run above: import PASS 0 fail 0 not assessed 2503 warn; `compare_accepted.txt` RESULT PASS 0 fail
0 not assessed; audit PASS (package 3655332 bytes, sha256 27ddd9de...).

**Tolerated WARN lines in `compare_accepted.txt`** (WARN only, accepted; outside decision (a), which is about the
mesh checks passing, and not FAIL or NOT_ASSESSED): `*.mesh.main_gate_gap` and `package.*.mesh.main_gate_gap`, gates
202 -> 0 are 47.5 m apart against the proposed 25 m (Course Data AC5, proposal 3.5.1), and 3 of the 206 gates on the
main line are not in the 203-gate main chain, so they are not checked; `*.mesh.step_up_road` and
`package.*.mesh.step_up_road`, 14 of 21560 off-line road sample steps rise over max_step_up 0.5 m (frozen geometry;
on an authored track those faces would go on the wall layer).

**net_stress in the gates.** The regression gate above recorded one net_stress failure, the host log line `ERROR:
Unable to send packet on channel 0, max channels: 0` at the race end. The coordinator re-ran it three times
(`CHECKS=net_stress`, 2026-12-11) and it passed 3/3: intermittent, in the frozen game (enet), and not a story-042
regression (story 042 changes no runtime code).

**Suite** `tests/integration/pipeline/castle_bootstrap_test.gd`: 11 cases, 11 PASS (`unblocked/mutation/review/baseline.txt`,
again after every restore in `final.txt`).

**Mutation** (`unblocked/mutation/review/mutants4.sh.txt`, `summary.txt`; every mutant exit 100, every file restored
and checked with `cmp`, the sha256 lists before and after identical):

| Mutant | Killer |
|---|---|
| M8 (fix 1) `resave_glb` differs from the committed `.glb` (first hex digit 6 -> 7) | `test_ac1_bootstrap_runs_of_record_saved_the_blend_from_the_blend_source` |
| M9 (fix 3) `assets/data/core/legacy_track_waivers.tres` edited after the run (one trailing newline): `compare_accepted.txt` and `track_build.txt` stale | `test_ac3_accepted_compare_passes_every_compare_mesh_and_package_line_in_fresh_output` (also the AC2 import and package tests, the AC3 collision and shipped tests: 5 FAILED) |
| M10 (fix 3) `compare_accepted.txt`'s stamp names another package (`package=` first hex digit 2 -> 3) | `test_ac3_accepted_compare_passes_every_compare_mesh_and_package_line_in_fresh_output` (also the AC2 package and AC3 collision tests: 3 FAILED) |
| M11 (fix 4) the package scan always PASSes (scans no bytes); the planted audit re-run with that tool into `audit_planted.txt`, tool restored | `test_ac4_audit_finds_no_src_legacy_in_the_blend_glb_import_file_and_package` (no `FAIL boundary.package` in the planted audit) |
| M12 (fix 4) the RSRC header guard dropped; the RSCC audit re-run with that tool (it scans and PASSes, exit 0) into `audit_rscc.txt`, tool restored | `test_ac4_audit_finds_no_src_legacy_in_the_blend_glb_import_file_and_package` |

**Gates** (inputs changed: two `.gd`, one `.py`, one `.sh`; `unblocked/review/gates.sh`, outputs and `exits.txt` beside
it): parse ok (`tools/legacy_blend_compare.gd`, `tests/integration/pipeline/castle_bootstrap_test.gd`); `bash -n`
ok (`run_of_record.sh`, `gates.sh`); python ast ok (`tools/blender/legacy_blend_audit.py`); integration pipeline
157/157 (exit 0; `castle_import_rules_test.gd` reads the re-run `track_build.txt` with the new `inputs`). Native,
runtime and the other suites have no changed input and were not re-run; their results above stand.
