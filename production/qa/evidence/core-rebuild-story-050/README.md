# Story 050 evidence: race clock, kart registry and tick order

Story: `production/epics/core-rebuild/story-050-castle-race-clock-registry-tick.md`. Godot 4.8-beta3, dogworks_core debug DLL.
Commits: 34866ffe (wobble sign), e9f6a3e1 (RaceClock, KartRegistry), bbf494ad (core_greps allow), fc20715a (RaceMain,
RaceSim course progress, contact wrap, race start), 31c59bdb (ADR-0003 s7 proposal), f81e54ae (test track gates, D6),
f10ce331 (D5 + D4), and the closing evidence commit.

## What each file and folder shows

### Final gates (`gates/`), run on the committed D5/D4 code

| File | Shows |
|---|---|
| `gates/exits.txt` | First full gate pass: the exit code of every gate. Its failures are explained in `gates/exits-rerun.txt` below. |
| `gates/exits-rerun.txt` | Rerun after the two fixes (core_greps literal keys in `tools/track_sector_check.gd`; `race_sim_factory_test` cases and `set_remote` pin): all exit 0. |
| `gates/parse-check.txt`, `gates/parse-check-rerun.txt` | Parse check of every `.gd` the story changed: no errors. |
| `gates/build-native-check.txt` | `tools/build_native.sh --check`: PASS (the DLL matches the sources). |
| `gates/core-greps.txt` | `tools/core_greps.sh` (rerun): no FAIL rule. |
| `gates/native-exit-safety.txt` | `tools/native_exit_safety.sh`: PASS. |
| `gates/suite-unit.txt` | Full unit suite `res://tests/unit` with `--continue` (rerun): 1551 cases, 0 failures; includes `test_scripted_run_matches_the_golden_hash_of_this_machine` PASSED (golden 49451054b9eb8ce1e683984bdd8916f4ef2b5f54fb8022c187bc5cf16ee39226 unchanged). |
| `gates/suite-integration-race.txt` | `tests/integration/race`: 16 cases, 0 failures (before the start-window test was added); `mutation/baseline-race.txt`: 17 cases, 0 failures, with it. |
| `gates/suite-integration-kart.txt`, `-networking.txt`, `-drive_test.txt` | 9 / 27 / 9 cases, 0 failures. |
| `gates/suite-integration-pipeline.txt` | Rerun: 146 cases, 0 failures (first pass failed only `test_grep_rules_pass_on_the_repo`, the same core_greps finding). |
| `gates/suite-integration-course.txt` | 42 cases, 3 failures, all in `generator_course_equivalence_test.gd` (`test_fixture_branch_drive_from_main_follows_the_linear_branch_s`, `test_real_tracks_lap_counts_match_exactly`). PRE-EXISTING: the same messages are in `core-rebuild-story-034/gates_fix/final_integration_course.txt` (2026-12-05) and `core-rebuild-story-035/revise/integration/course.txt` (2026-12-06); story 050 changed no course code. |
| `gates/regression.txt`, `gates/regression-trace-compare.txt` | `tools/regression.sh` (rerun): RESULT PASS 11/11, all six traces IDENTICAL to the golden. |

### Mutation (`mutation/`)

See "Mutation table" below. `mutation/summary.txt` is the machine summary; `mutation/Mxx.txt` holds each mutant's diff, build
log (native) and test run; `mutation/restore-build.txt` the rebuilds from the restored sources; `mutation/after-build-check.txt`
the final `build_native.sh --check`; `mutation/after-git-status.txt` the tree afterwards; `mutation/baseline-race.txt` the race
suite on unmutated sources with the start-window test.

### Earlier files (agents 1-4, kept as history)

| File | Shows |
|---|---|
| `parse-check.txt`, `parse-check-contact.txt` | Early parse checks of the story's GDScript. |
| `build-native-check.txt`, `core-greps.txt` | Early `--check` and core_greps runs (superseded by `gates/`). |
| `run-race_clock_test.txt`, `run-kart_registry_test.txt`, `run-drive_wobble_mirror_test.txt` | First passing runs of the new unit suites (9 / 4 / 4). |
| `run-race_tick_order_test.txt` | Old run without `--continue`: fail-fast stopped at the failing cross-check (10 of 12 cases ran). |
| `run-race_tick_order_test-continue.txt` | Same with `--continue`: 12 ran, 11 pass, the contact cross-check failed (the defect that led to D5 and D6). |
| `diag-contact-miss-progress.txt` | Diagnosis: on the old 4-gate test track the grid lay outside its sectors (off course, distance held) and s was non-metric; RaceSim's progress wiring reproduced exactly by a standalone CourseProgress. |
| `diag-contact-miss-after-d5.txt` | After D5 the cross-check still missed contacts between two on-course karts (non-metric s, 2.4 m key per m): led to D6. |
| `run-race-integration-d5d4.txt` | D5/D4 tests on the old track (4 new tests pass, cross-check fails). |
| `regression-d5d4.txt`, `run-networking-d5d4.txt` | D5/D4 code: regression 11/11 with traces identical; networking unit + integration suites all pass. |
| `run-race-integration-final.txt` | After the three tests were moved to poses derived from the new track: 16/16 pass. |
| `test-track-gates/` | D6 (commit f81e54ae): Blender regeneration of the test track with 37 gates, `track_build.sh`, sector check before (FAIL, metric -59.9..109.3, grid outside up to 20.58 m) and after (PASS, metric 0.9087..1.0671, outside 0), suites, its own `stamp.txt`. |

## Mutation table

All 15 mutants KILLED (`mutation/summary.txt`). Each was applied alone; native mutants were rebuilt with
`tools/build_native.sh` before the run, and after the last native mutant the restored sources were rebuilt (`restore-build.txt`,
rc 0). Afterwards `build_native.sh --check` is CHECK PASS and `git diff -- native src` is empty (`after-git-status.txt`).
`mutation/failed-run-1/` is a first attempt that did not run (the driver's Python called WSL `bash`: every build rc 1, gdUnit
exit 127); sources were restored and the tree was clean after it. Kept only as a record; it proves nothing.

| Mutant | Change | Killing test (file) | Result |
|---|---|---|---|
| M01 wobble: sign dropped | `rubble_wobble` returns without `wobble_sign` (`drive_state.cpp`) | `test_mirrored_wobble_alone_is_the_exact_negation`, `test_mirrored_kart_with_mirrored_steer_yaws_the_negation` (`tests/unit/drive/drive_wobble_mirror_test.gd`) | KILLED |
| M02 wobble: sign on `ground_yaw_rate` | sign moved from the wobble to `ground_yaw_rate` | same two tests | KILLED |
| M03 wobble: flipped when not mirrored | `? -1.0 : -1.0` | `test_mirror_key_sets_the_wobble_sign`, `test_unmirrored_wobble_is_bump_yaw_times_sin_phase` (+2) | KILLED |
| M04 RaceClock: no backwards-hold | `_max_target = raw` | `test_backward_snap_holds_the_target_and_never_repeats_a_tick` (`tests/unit/race/race_clock_test.gd`) | KILLED |
| M05 RaceClock: no resync jump | resync branch disabled | `test_hitch_beyond_catch_up_plus_resync_jumps_to_the_synced_target`, `test_from_config_reads_net_config` | KILLED |
| M06 RaceClock: resync without teleport flag | `_resynced = true` removed | `test_hitch_beyond_resync_jumps_with_the_teleport_flag` (`tests/integration/race/race_tick_order_test.gd`) | KILLED |
| M07 KartRegistry: same seed for every consumer | `seed_of(race_seed, 0, 0)` for streams and `seeds()` | `test_each_consumer_has_its_own_stream_and_same_seed_repeats`, `test_seed_is_hash_of_race_seed_slot_and_system` (`tests/unit/race/kart_registry_test.gd`) | KILLED |
| M08 tick order: two stages swapped | `step_contact` before `set_remote` in `RaceMain.run_tick` (native refuses the order) | `test_one_tick_runs_the_adr_0003_v4_stage_order` (+8 in the same file) | KILLED |
| M09 self_crossing ignored | `self_crossing` dropped from the all-pairs condition (`kart_contact_solver.cpp`) | `test_self_crossing_course_tests_every_pair` | KILLED |
| M10 lap-length wrap removed | across-the-lap-end pair test disabled | `test_broadphase_misses_no_contact_against_all_pairs` (not `test_broadphase_wraps_at_the_course_lap_length`, which checks the key fmod) | KILLED |
| M11 start boost off by one window | perfect window `floor(w*hz) - 1` (`race_sim.cpp`) | `test_press_at_the_perfect_window_edge_gives_level_3_and_one_tick_earlier_level_2` (added by agent 5: no test pinned the window edge) | KILLED |
| M12 D5: off-course key kept finite | `broadphase_key` ignores `is_off_course()` | `test_off_course_slot_is_unkeyed_and_on_course_slot_keeps_its_distance` | KILLED |
| M13 D4: remote keyed by the held (wire-like) distance | remote key set while off course (the held distance an off-course owner sends) | `test_off_course_remote_is_unkeyed` | KILLED |
| M14 D4: no local progress key (pre-D4) | `remote_key` never set from the remote's CourseProgress | `test_remote_broadphase_key_is_the_drawn_pose_course_distance`, `test_remote_teleport_relocates_its_progress` | KILLED |
| M15 D4: no relocate on teleport | `p_teleported` ignored in `remote_progress_update` | `test_remote_teleport_relocates_its_progress` | KILLED |

The literal "remote key taken from wire distance" mutant cannot be written: the remote row (REMOTE_STRIDE 16) carries no
distance. M13 is the nearest equivalent (the wire carries the held distance while the owner is off course).

## Deviations

- **D1:** the test track (`test_track`) stands in for Castle Circuit; AC1's Castle half is open (story 042's Castle package is not imported yet).
- **D2:** a backwards ClockSync snap holds the target tick until synced time passes it again (no tick repeats; `RaceClock.held_calls()`).
- **D3:** an exact 0.5 s hitch catches up and does not resync under the shipped NetConfig (catch_up_ticks_max 3, resync_ticks 30: 30-31 ticks behind is caught up; a jump needs more than catch_up + resync); the owner may set `resync_ticks` to 26 or less to make a 0.5 s hitch resync.
- **D4:** a remote kart's contact key is computed locally: RaceSim runs a CourseProgress on the drawn pose (relocated on first sample and on teleport, `set_remote(..., teleported_mask)`), NaN off course; the wire `distance` is not used. ADR-0007 s3 signature change proposed: `docs/architecture/proposals/adr-0007-s3-set-remote-teleported-mask.md`.
- **D5:** an off-course local or bot kart is unkeyed (NaN) in the contact broadphase and tested against every kart; proposal `docs/architecture/proposals/adr-0003-s7-off-course-contact-key.md`.
- **D6:** the test track's gates were densified to 37 (commit f81e54ae) so its sectors cover the road and course distance is near metric. Test-track specific: Castle's coverage gate follows the owner's decision on `docs/architecture/proposals/adr-0005-sector-coverage-and-metric.md` (see `tests/integration/course/course_sector_coverage_test.gd`).
- **D7 (review LP8):** start levels are decided for LOCAL slots only; a bot gets no start decision until story 054 (comment in `RaceSim::step_drive`).
- **D3, AC2 wording gap (review LP10):** AC2 says the own kart "resyncs with the teleport flag" after a 0.5 s hitch. Under the shipped NetConfig it catches up instead (D3), so `test_half_second_hitch_catches_up_on_synced_time` asserts no resync; the resync-with-teleport path is covered by `test_hitch_beyond_resync_jumps_with_the_teleport_flag`. AC2's literal wording is not met at 0.5 s until the owner changes `resync_ticks` or the AC.
- **Pre-existing course failures (review G13c):** the 3 `generator_course_equivalence_test.gd` failures are TD-029 in `docs/tech-debt-register.md`, owned by blocked story 034.

## Run result and DLL

Run result: N/A — RaceMain has no visual surface and is not the main scene (story 063); headless observation: RACE050_TRACE_SHA256, RACE050_HITCH_0_5S, RACE050_CONTACT lines in `revise/gates/integration-race.txt`.

DLL (review G6): `addons/dogworks_core/dogworks_core.gdextension` maps `windows.debug.x86_64` to `bin/dogworks_core.windows.template_debug.x86_64.dll` and `windows.release.x86_64` to the template_release DLL. The editor and every gdUnit run here use `-d`/the editor binary, which loads the debug DLL (DEBUG_ENABLED: the `debug_*` seams exist, so no test skips; no "SKIPPED" line in the logs). CI (`.github/workflows/fresh-clone-import.yml`, the only workflow) builds with `bash tools/build_native.sh` (debug, release and bench) and runs a headless `--import` with the pinned editor (debug DLL); it runs no gdUnit suite, so the suites are run locally (debug DLL) only. A release export would load the release DLL, where the debug-only tests report SKIPPED (gdUnit `do_skip`).

## Note for the owner

- The contact broadphase assumes course distance is near metric (window in metres compared with a key difference in s). No import check bounds it: a track whose sectors stretch s (as the old 4-gate test track did, about 2.4 m of key per metre) silently misses contacts. Candidate ADR-0005 import check: the `tools/track_sector_check.gd` metric ratio and sector coverage, as a FAIL rule.
- `tools/track_check_mesh.gd` cannot run on a Blender-only track: it needs a legacy JSON (`build/legacy_tracks/<id>.json`), so the test track has no mesh check (see `test-track-gates/track_check_mesh.txt`).

## Stamp

`stamp.txt`: `bash .claude/scripts/review-receipts.sh hash` of every code, test and tool file the story changed.
