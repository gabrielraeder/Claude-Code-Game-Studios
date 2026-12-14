# Story 070 follow-up: upper bound on ground_ray_retry_offset_m (owner answer, 2026-12-14)

Story: `production/epics/core-rebuild/story-070-runtime-ground-probe-shared-edges.md` (not edited). Godot 4.8-beta3, dogworks_core debug DLL.
Base commit in `head.txt`.

## Owner decisions applied
1. `ground_ray_retry_offset_m` is valid when finite, > 0 and <= 0.01 m. The bound is a named format limit on both sides:
   `KartPhysicsConfig.MAX_GROUND_RAY_RETRY_OFFSET_M = 0.01` (src/core/kart/kart_physics_config.gd, `layout_error`) and
   `constexpr double MAX_GROUND_RAY_RETRY_OFFSET_M = 0.01` (native/src/kart/vehicle_params.h, checked in `parse_config` in
   vehicle_params.cpp). Both error texts end "(must be finite, > 0 and <= 0.01)". The native constant is listed in
   tools/core_greps_kart_consts.txt (the AC-27 numeric-constexpr rule).
2. CONFIG_SCHEMA_VERSION stays 1. The doc comments on `NATIVE_SCHEMA_VERSION` (GDScript) and `CONFIG_SCHEMA_VERSION` (native)
   now say it changes only when the packed layout breaks; an added key is caught by the strict key check (missing or unknown
   keys are refused), so additions do not bump it.

The shipped value (assets/data/core/kart_physics.tres, 0.001) is unchanged, so simulation output must not move.

## Test
`tests/unit/kart/kart_types_and_pack_native_test.gd`, `test_retry_offset_zero_negative_nan_and_infinite_are_refused_by_gdscript_and_native`:
0.0100001 and 0.011 added to the refused values (GDScript layout_error and native KartDataCheck.validate_config both name the key and
state the full rule); 0.01 exactly is accepted on both sides; the GD constant is pinned at 0.01. Mutants: `mutants.txt` (4 of 4 killed).

## Gates (all in one godot.lock hold, `run.sh.txt`)
| Gate | File | Result |
|---|---|---|
| tools/build_native.sh | build_native.txt | exit 0 |
| tools/build_native.sh --check (before and after the mutants) | build_native_check.txt, build_native_check_after.txt | exit 0, exit 0 |
| parse check of the two changed .gd | parse.txt | ok, ok |
| gdUnit tests/unit --continue | unit.txt (trimmed under 1 MB, see its first line) | 1723 cases, 0 errors, 0 failures; `test_scripted_run_matches_the_golden_hash_of_this_machine` PASSED |
| gdUnit tests/integration/kart | integration_kart.txt | 9 cases, 0 failures |
| gdUnit tests/integration/race | integration_race.txt | 68 cases, 0 failures, 2 skipped (the two deliberate OPEN skips in castle_laps_respawn_test.gd: AC14 open edge, AC5 bots) |
| tools/core_greps.sh | core_greps.txt | exit 0 (constexpr list rule: 52 listed names) |
| tools/native_exit_safety.sh | native_exit_safety.txt | exit 0 |
| tools/regression.sh | regression.txt | RESULT FAIL, 1 check: `track_check_mesh castle_circuit` mesh.slope at main 767, the known TD-039 tripwire (Blender source, unrelated). Trace capture (6 runs) PASS and **trace compare vs golden PASS**. |

`status_after.txt`: the tree after the run (no mutant left; only this change and the coordinator's files modified).
