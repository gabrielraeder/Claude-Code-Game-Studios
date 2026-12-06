# Core-rebuild story 035: Mesh track_check, evidence

Tool: `tools/track_check_mesh.gd` (thresholds `tools/track_check_mesh.json`). Suite:
`tests/integration/course/mesh_track_check_test.gd` (17 tests). Every Godot run was made inside the shared Godot lock
on port 24690. Each file is headed with `git rev-parse HEAD` and `git status --short src tests tools native`.

**Accepted dependency risk (coordinator, under the owner's delegation):** story 034 is Blocked on the ADR-0004 section 4
fork-lane amendment. Its generator-baked courses build (AC1) and carry the legacy first_corner waiver
(`tools/parity/course_equivalence.json`). This story checks those courses. The fork defect is in runtime
CourseProgress, not in the baked data, so it does not affect these static checks.

## Gate table

| Gate | Result | Evidence |
|---|---|---|
| Parse (tool, suite, `bash -n tools/regression.sh`) | PASS | `parse/parse.txt`, `parse/parse_final_test.txt` |
| `tools/core_greps.sh` | FAIL, not this story: the 1 FAIL rule (story 068 "RaceSim debug_ seams never under tools/") is 7 lines in `tools/drive_test/drive_test.gd`, another agent's untracked file. No line names a story-035 file | `core_greps/core_greps.txt` |
| `tools/build_native.sh --check` | PASS (no native source changed; native source hash da9a9703… before and after the regression run) | `build_check/build_check.txt` |
| `tools/native_exit_safety.sh` | PASS | `exit_safety/exit_safety.txt` |
| Full `tests/unit --continue` | PASS, 1515 tests, 0 failures, 0 errors, 0 orphans | `unit/unit.txt` |
| `tests/integration/course` | the story-035 suite passes, 17/17. `generator_course_equivalence_test` fails `test_fixture_branch_drive_from_main_follows_the_linear_branch_s`: this is the known story-034 fork defect (story 034 is Blocked, AC2 "fixture branch drive"), and no story-035 file touches it | `integration/course.txt`, `integration/mesh_track_check_final.txt` |
| `PORT=24690 tools/regression.sh` | 9/11 PASS, including the new `track_check_mesh castle_circuit` and `track_check_mesh dungeon_depths` lines, `trace compare vs golden` PASS, warnings 0 (no item_net or net_stress flake). FAIL `core_greps`: the same `tools/drive_test/` cause as above. FAIL `native_negative`: its `classdb_fed_greps_on_the_real_tree_pass` case runs core_greps on the real tree and hits the same rule (see `regression/run/native_negative/classdb_fed_greps_on_the_real_tree_pass.txt`) | `regression/regression.txt`, `regression/run/`, `regression/git_status_before.txt`, `regression/git_status_after.txt` |
| Mutation pass (12 mutants) | 12/12 killed. M9 survived the first pass because the test's road was symmetric; the test was fixed and M9 rerun | `mutation/results.txt`, `mutation/m*.txt`, `mutation/m8_rerun.txt` |

The golden traces folder (`core-rebuild-story-001/golden/`) is untouched, and the trace compare passes against it.

## Revise (2026-12-06)

The review fixes and their gates: `revise/README.md`. The `tool/` runs below were re-run on the revised source
(5 runs; `--remove-gate-stripped` is new) and now carry a `# stamp` line; the table below is the first pass, kept for
history. Standing WARNs (LP9): Castle Circuit gates 202 -> 0 47.5 m, Dungeon Depths gates 187 -> 0 51.5 m.

## Tool outputs (AC3)

`tool/exit_codes.txt` records each run's exit code:

| Run | Exit | Result |
|---|---|---|
| `tool/castle_circuit.txt` | 0 | RESULT PASS. Lines: 25 builder PASS. mesh.step_up PASS (largest rise on a route line 0.130 m). WARN mesh.step_up_road (14 of 21567 off-line steps). WARN mesh.main_gate_gap (gates 202 -> 0, 47.5 m: the grid stretch). mesh.slope NOT_ASSESSED |
| `tool/dungeon_depths.txt` | 0 | RESULT PASS. Largest rise on a route line 0.090 m. WARN step_up_road (6 of 24452). WARN main_gate_gap (gates 187 -> 0, 51.5 m). mesh.slope NOT_ASSESSED |
| `tool/castle_circuit_remove_gate.txt` (`--remove-gate=2`) | 1 | FAIL builder.next_links "gate 1: next 2 is not a gate". The mesh lines are NOT_ASSESSED because the builder refused the copy |
| `tool/castle_circuit_ledge.txt` (`--ledge=main:10:0.6`) | 1 | FAIL mesh.step_up "route main sample 11 lateral +0.0 m … rises 0.613 m" |

## Finding for the owner (step_up_road)

On both frozen tracks, a few ground steps lie off the route line but inside the baked road width: deck folds and
stacked decks, rising 0.8 to 9.2 m. The frozen kart's height spring hid them. ADR-0003 section 5 (and I16) define the
rule on the route line, and that line is the FAIL. Steps across the rest of the road are WARN, so an author sees them.
If the rule should cover the whole road surface, that needs an ADR-0003 or ADR-0005 decision, and the frozen tracks
would then fail.
