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
