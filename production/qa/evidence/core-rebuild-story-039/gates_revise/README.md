# Story 039 revise gates (2026-12-05)

Run by `scripts/gates3.sh` on HEAD d85061a3, one lock hold per step.

| Gate | Result | File |
|---|---|---|
| Parse (11 files) | all ok | `parse.txt` |
| `build_native.sh --check` | CHECK PASS | `build_native_check.txt` |
| `core_greps` | exit 1: `import_checks_i9_i16_test.gd` used native classes without the story-067 guard. Fixed; exit 0 after | `core_greps.txt`, `guard_fix/core_greps.txt` |
| `native_exit_safety` | exit 0 | `native_exit_safety.txt` |
| Full `tests/unit --continue` | 1515 cases, 0 failures | `unit_full.txt` |
| `tests/integration/pipeline` | 98/98 | `integration_pipeline.txt` |
| `regression.sh` (port 24690) | 8/10. The two failures, native_negative `classdb_fed_greps_on_the_real_tree_pass` and core_greps, are the missing guard. track_check, bot_race, item_net, bump, net_stress, trace capture and trace compare vs golden all PASS, so the golden hash is unchanged | `regression.txt`, `regression/` |
| Fixture forced reimport | EXPECT ALL OK on the first and the forced import. asymmetric_track, far_vertex, mover_track and test_track PASS I1-I16 and bake a package. failing_unknown_surface fails only I5 (I11/I15/I16 NOT_ASSESSED), and wrong_folder fails only I2 | `fixture_import/summary.txt` |
| Mutation N01-N14 | 13 killed. N03 (wall attributes in first-seen order) survived. A new assertion in `test_shuffled_node_order_gives_identical_arrays` (ids ascending) now kills it | `mutation.txt`, `guard_fix/n03_mutant.txt` |

## The guard fix (after the run)

- `tests/unit/pipeline/import_checks_i9_i16_test.gd` now preloads `native_test_guard.gd` and asserts `problem()` is empty in `before()`, as every native suite does.
- `core_greps` was seen failing on it here, then passing (`guard_fix/core_greps.txt`).
- `tests/unit/pipeline` passes 140/140 (`guard_fix/unit_pipeline.txt`), and `track_bake_test.gd` passes 20/20 (`guard_fix/track_bake_after.txt`).
- The regression was not re-run after the fix. Its only two failures were this rule, and both now pass in core_greps.
