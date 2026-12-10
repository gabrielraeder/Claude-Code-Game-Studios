# Story 051 part 2: respawn and finish (evidence)

Head of record: 70605269 (code d690d51c, tests 70605269). Gates run 11:49-12:34 on 2026-12-10, debug DLL
fh c322cc11...d1f3f (`bench/build_hash.txt`), AMD Ryzen 7 7800X3D, Windows 11.

## Gates (`gates/exits.txt`)
All exit 0 except `integration_course` (100): the 3 known TD-029 failures in
`generator_course_equivalence_test.gd`, unchanged since story 034.

| Suite | Result |
|---|---|
| unit | 1568 cases, 0 failures |
| integration/race | 51 cases, 0 failures, 6 skipped (Castle-only parts) |
| kart, networking, drive_test, pipeline | 0 failures |
| course | 44 cases, 3 failures (TD-029) |
| regression.sh | 11/11 PASS; trace compare vs golden PASS, so 49451054...26 is unchanged (no re-capture) |

## Bench (`bench/`, 3 runs, 12 autopiloted karts, 3600 ticks)
| Run | stage 7 p95 (us) | stage 3 p95 (us) | stage 3 + stage 7 per-tick p95 (us), upper bound |
|---|---|---|---|
| 1 | 1.00 | 82.1 | 82.9 |
| 2 | 1.00 | 75.4 | 76.4 |
| 3 | 1.00 | 74.4 | 75.4 |

Within the 150 us race-logic budget as an upper bound (stage 3 also holds body physics).

## Mutation (`mutation/summary.txt`)
9/9 killed (fall depth on course, airtime off by one, frozen zeroing, teleport during the fall, finish input
kept, finish tick not ranked, RESPAWNED bit, zero depth accepted, story 021 carry). Restore rebuilt, --check
PASS, `git diff -- native src tests` empty.

## Acceptance criteria to tests (`tests/integration/race/castle_laps_respawn_test.gd` unless named)
- **Respawn (AC2), test track:** `test_off_each_open_edge_respawns_at_the_last_safe_gate_with_the_teleport_flag`,
  `test_airtime_off_course_over_fall_respawn_time_starts_the_fall`, `test_depth_trigger_runs_only_off_course`,
  `test_falling_kart_is_frozen_with_zero_motion_and_drops_without_teleport`,
  `test_kart_already_below_fall_floor_y_holds_its_height_while_falling`,
  `test_immunity_counts_down_from_respawn_immunity_time_after_a_respawn`, `test_prog_flag_bits_are_one_tick_edges`,
  `test_bad_configure_respawn_and_configure_laps_are_refused_naming_the_key`; mirrored:
  `test_mirrored_off_edge_respawns_at_the_mirrored_safe_gate_respawn`. Story 021 note:
  `tests/unit/kart/kart_body_platform_test.gd::test_frozen_kart_released_on_a_platform_carries_from_its_last_evaluated_pose_time`.
  Still skipped (Castle, story 042/069): `test_failed_speed_gated_jump_respawns_on_main`,
  `test_refused_crossing_after_the_gate_0_wrapped_respawn_is_not_a_cheat_event` (the test track has no key groups).
- **Finish (AC5):** `test_four_lap_finish_sets_finish_tick_clears_input_and_coasts_to_a_stop`,
  `test_finished_kart_ranks_by_finish_tick_ahead_of_an_unfinished_kart_on_a_higher_lap`.

## Run result
Run result: N/A -- no player-reachable surface shows a respawn, laps or the finish yet: the HUD is story 057 and
RaceMain becomes the main scene in story 063; headless observation is the suite above. Story 057 owes the OBSERVED
screenshot.

## Choices not in the GDDs or ADRs (for owner review)
- Story 021 carry: a held or frozen kart's release carries platform motion from its last evaluated pose time
  through an explicit `resume_carry` (hold release in `begin_tick`, `set_frozen(false)`), replacing a tick-gap
  heuristic that broke the kart_body ground/air unit tests (`native/src/kart/kart_body.cpp`).
- The hold path of the carry rule is RaceSim-only and is not tested on a moving platform (no mover course for RaceSim
  tests); the frozen path is tested.
- Bots do not yet stop at finish: there is no bot driver until story 054 (`src/race_main.gd:157`).
- The Resource classes live in `src/core/race/` (`respawn_tuning.gd`, `race_rules.gd`).
