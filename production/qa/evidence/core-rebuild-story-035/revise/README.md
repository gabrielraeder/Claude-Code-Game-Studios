# Core-rebuild story 035 revise (2026-12-06): gates after the LP, QL and engine reviews

Every Godot run was made inside the shared Godot lock on port 24690. Each file is headed with `git rev-parse HEAD` and
`git status --short src tests tools native` (HEAD 9110fb1d; the revise was uncommitted while the gates ran).
gdUnit runs use `--continue`: without it the runner stops at the first failing test (the first pass's
`integration/course.txt` and mutation files were made that way).

## Gate table

| Gate | Result | Evidence |
|---|---|---|
| Parse (tool, both suites, `course_fixture_docs.gd`, `bash -n tools/regression.sh`) | PASS | `parse/parse.txt` |
| `tools/core_greps.sh` | PASS, exit 0 (story 027 had moved the drive_test debug seams by then) | `core_greps/core_greps.txt` |
| Full `tests/unit --continue` | PASS, 1515 tests, 0 failures, 0 errors, 0 orphans | `unit/unit.txt` |
| `tests/integration/course --continue` | 42 tests, 3 failures, all in story 034's `generator_course_equivalence_test.gd` (Blocked): `test_fixture_branch_drive_from_main_follows_the_linear_branch_s` (the known fork defect) and `test_real_tracks_lap_counts_match_exactly` (reads story 034's retained oracle outputs; no story-035 file is read by it; it was never reached in the first pass, which ran without `--continue`). Both story-035 suites pass | `integration/course.txt` |
| `mesh_track_check_test.gd` (26 tests) and `mesh_track_check_cli_test.gd` (4 tests, nested Godot via OS.execute) | PASS 26/26 and 4/4; final run after the m17 test fix in `mesh_track_check_final.txt` | `integration/mesh_track_check.txt`, `integration/mesh_track_check_cli.txt`, `integration/mesh_track_check_final.txt` |
| `PORT=24690 tools/regression.sh` | RESULT PASS 11/11, warnings 0, `trace compare vs golden` PASS (golden untouched); native source hash da9a9703a108433ecccf2e22e823cd25b081ab178e111cf9a1fc533188eb56ee before and after | `regression/regression.txt`, `regression/run/`, `regression/git_status_before.txt`, `regression/git_status_after.txt` |
| Mutation (21 mutants: the 12 first-pass mutants re-pointed at the new code, 3 boundary, 6 for LP2/LP3/LP5/LP6/LP7/LP8) | 21/21 killed by the named test. m17 (LP2) survived pass 1: a "FAIL" key fell through to the unknown-value refusal, which also FAILs; the test now pins the over-limit message and the rerun kills it | `mutation/results.txt`, `mutation/m*.txt` (mN = index N, 0-based; labels M1..M12, B1..B3, L2..L8) |

Every mutant of `tools/track_check_mesh.gd` also fails the two retained-output tests: the stamp's tool sha256
changes. That is the freshness guard working, not a second killer.

## Tool runs of record (re-run on the final source, `../tool/`)

Each output starts with the tool's `# stamp` line (LF-normalised sha256 of the tool, its config,
`tools/legacy_test_bake.gd`, `src/core/course/*.gd` and the input JSON). The suite recomputes it and fails
"stale evidence" when a source changed; the input JSON (`build/legacy_tracks/`, gitignored) is reported, not
asserted, when it is absent (a fresh clone).

| Run | Exit | Result |
|---|---|---|
| `castle_circuit.txt` | 0 | RESULT PASS; 25/25 builder lines PASS |
| `dungeon_depths.txt` | 0 | RESULT PASS; 25/25 builder lines PASS |
| `castle_circuit_remove_gate.txt` (`--remove-gate=2`, links left naming the gate) | 1 | `FAIL builder.next_links gate 1: next 2 is not a gate` |
| `castle_circuit_remove_gate_stripped.txt` (`--remove-gate-stripped=2`) | 0 | RESULT PASS: gate 2 deleted and stripped from every next list is a valid track (the remaining gates still cover the lap). Kept for the record (LP5) |
| `castle_circuit_ledge.txt` (`--ledge=main:10:0.6`) | 1 | `FAIL mesh.step_up route main sample 11 lateral +0.0 m ... rises 0.613 m` |

**Re-run 2026-12-11 by story 069 (AC10), HEAD `15135d05`** (`ground_max_slope_deg` 26.5 now in data, so
`mesh.slope` is assessed; CourseBuilder has 27 check lines with story 069's `lane_key_separation` and `fork_lanes`):

| Run | Exit | Result |
|---|---|---|
| `castle_circuit.txt` | 1 | 27/27 builder lines PASS; one FAIL: `mesh.slope route main sample 767 lateral -9.0 m ... the steep run 9.620 m tall` (the frozen generator bake; the Castle import puts this face in `walls_standard_wide`, story 069 D11). Pinned in `mesh_track_check_test.gd` |
| `dungeon_depths.txt` | 1 | 26 builder lines PASS; one FAIL: `builder.lane_key_separation` at [fork, key gate] [36, 38], [36, 188], [36, 204], [144, 175], [144, 260] (story 034 D6, goes to story 061); no course, so every mesh line NOT_ASSESSED. Pinned as the story-061 tripwire |
| `castle_circuit_remove_gate.txt` | 1 | `FAIL builder.next_links gate 1: next 2 is not a gate` (unchanged) |
| `castle_circuit_remove_gate_stripped.txt` | 1 | builder PASS; exit 1 from the same `mesh.slope` FAIL as `castle_circuit.txt` |
| `castle_circuit_ledge.txt` | 1 | `FAIL mesh.step_up route main sample 11 lateral +0.0 m ... rises 0.613 m` (unchanged) plus the `mesh.slope` FAIL |

The table above is the story-035 run of record (2026-12 earlier); the files in `../tool/` are now this re-run.


- Castle Circuit: `mesh.main_gate_gap` gates 202 -> 0, 47.5 m (the grid stretch); the main gate chain has 203 gates
  and 206 gates stand on the main line (3 not checked). `mesh.step_up_road` 14 of 21567 off-line steps (up to 9.2 m).
- Dungeon Depths: `mesh.main_gate_gap` gates 187 -> 0, 51.5 m; chain 178 gates, 194 on the main line (16 not
  checked: gates of other routes whose foot is within 1 m of a main sample, or main gates behind a non-forward
  link). `mesh.step_up_road` 6 of 24452 off-line steps (up to 8.2 m).

All are WARN (proposal lines and the WARN `step_up_road_verdict`); none is a FAIL.

## Accepted, not fixed

- AC1 slope half: `mesh.slope` stays NOT_ASSESSED until the owner rules on
  `docs/architecture/proposals/adr-0003-slope-limit.md` (coordinator decision; the closer records it as an accepted
  deviation).
- Engine N1 (no watchdog if `_initialize` hits a runtime error; regression.sh's 600 s timeout covers it).
