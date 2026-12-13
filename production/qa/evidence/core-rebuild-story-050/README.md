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

## Revise

Review findings (lead-programmer LP1-LP11, QA lead G1-G13) and the commits that addressed them. All runs: Godot 4.8-beta3,
debug dogworks_core DLL built from HEAD 6850bf44.

| Item | What | Commit(s) |
|---|---|---|
| LP1 | Live mutant left in the working tree by the first mutation run | Process: this pass ends with `git diff -- native src tests` empty (`revise/mutation/after-git-diff.txt`) |
| LP2 / G1 | `mark_resynced` drop window started at the last tick run + 1, not after the skipped ticks | aa615c8f (fix: `mark_resynced(slot_mask, next_tick)`), f3302525 (test; failing run `revise/g1-fails-before-fix.txt`) |
| LP3 / G9 | A failed relocate in `place()` kept a stale key; relocate printed on per-tick paths | bd1bf03a (`progress_lost`, quiet relocate), 0bd58026 (test) |
| LP4 | Nothing stops a track's sectors regressing to non-metric s | 8e5dc09f (ADR-0005 proposal), c9e7b969 (G5 coverage test for the test track) |
| LP5 | `setup_race` and native `create`/`validate_packed` too long | bd1bf03a (native split), 96b94589 (RaceMain split) |
| LP6 | `create` did not check `init_grid_progress` | bd1bf03a |
| LP7 | `KartRegistry.rng`/`role` had no bounds | 89ab8fc2 |
| LP8 | Bots get no start decision | bd1bf03a (comment), 6850bf44 (D7, story 054 note) |
| LP9 | `contact_key` purpose undocumented | bd1bf03a |
| LP10 | AC2 wording vs D3 | 6850bf44 (README "AC2 wording gap") |
| LP11 | LF/CRLF warnings on `.gd` | OPEN: `.gitattributes` covers only `*.sh`; a `*.gd` rule is a config change, left to the coordinator |
| G2 | Start window edges untested | f3302525 (`test_start_level_at_each_window_edge`, release-before-GO, last press) |
| G3 | Contact key not pinned to this tick's progress | f3302525 (`test_contact_key_is_this_ticks_progress_distance_while_moving`) |
| G4 | Clock snap during catch-up and late start | 0bd58026 |
| G5 | Test track coverage/metric not a test | c9e7b969 (`tests/integration/course/course_sector_coverage_test.gd`) |
| G6 | Debug-only tests passed silently on a release DLL | f3302525 (`do_skip`), 6850bf44 (DLL note below) |
| G7 | Determinism test vacuous in the seed dimension | 6850bf44 (story 054 note) |
| G8 | Grid hold and heading untested | f3302525 |
| G10 | Remote row layout not pinned | 0bd58026 (`race_layout_test.gd`) |
| G11 | Setup and `mark_resynced` refusals untested | 0bd58026 (`race_sim_factory_test.gd`) |
| G12 | Magic numbers in tests | f3302525, 89ab8fc2, 0bd58026 |
| G13 a-d | Stamp without track data; no Run result line; course failures without an id; unrelated tree changes | this commit (stamp adds `test_track.glb` and `test_track.blend`), 6850bf44 (Run result, TD-029), close commit by pathspec |

### Final gates (`revise/gates/`, HEAD 6850bf44)

| Gate | Exit | Output |
|---|---|---|
| Parse check, 10 `.gd` changed in the revise commits | 0 (each) | `revise/gates/parse-check.txt` |
| `tools/build_native.sh --check` | 0 (CHECK PASS) | `revise/gates/build-native-check.txt` |
| `tools/core_greps.sh` | 0 | `revise/gates/core-greps.txt` |
| `tools/native_exit_safety.sh` | 0 | `revise/gates/native-exit-safety.txt` |
| Unit `res://tests/unit` (`--continue`) | 0: 1562 cases, 0 failures, 0 skipped | `revise/gates/suite-unit.txt` |
| Integration race | 0: 26 cases, 0 failures | `revise/gates/integration-race.txt` |
| Integration kart | 0: 9 / 0 | `revise/gates/integration-kart.txt` |
| Integration course | 100: 44 cases, 3 failures, all in `generator_course_equivalence_test.gd` (TD-029, story 034; same messages as before) | `revise/gates/integration-course.txt` |
| Integration networking | 0: 27 / 0 | `revise/gates/integration-networking.txt` |
| Integration drive_test | 0: 9 / 0 | `revise/gates/integration-drive_test.txt` |
| Integration pipeline | 0: 146 / 0 | `revise/gates/integration-pipeline.txt` |
| `tools/regression.sh` | 0: RESULT PASS 11/11, trace compare vs golden PASS | `revise/gates/regression.txt` |

Golden hash 49451054b9eb8ce1e683984bdd8916f4ef2b5f54fb8022c187bc5cf16ee39226 unchanged
(`test_scripted_run_matches_the_golden_hash_of_this_machine` PASSED in `suite-unit.txt`). Exit codes: `revise/gates/exits.txt`.

### Revise mutation (`revise/mutation/`)

7 of 7 KILLED by the named test (`revise/mutation/summary.txt`; raw `summary-raw.txt`, per mutant `Rn.txt`). Native mutants
were rebuilt with Git bash before the run; the restored sources were rebuilt (`restore-build.txt`, rc 0), `--check` is CHECK
PASS (`after-build-check.txt`) and `git diff -- native src tests` is empty (`after-git-diff.txt`).

| Mutant | Killing test | Result |
|---|---|---|
| R1 G1: teleport tick = last tick run + 1 | `test_resync_drop_window_starts_after_the_skipped_ticks` | KILLED |
| R2 good window one tick earlier | `test_start_level_at_each_window_edge` | KILLED |
| R3 ok window one tick earlier | `test_start_level_at_each_window_edge` | KILLED |
| R4 stale key after a failed relocate (`progress_lost` dropped from `broadphase_key`) | `test_failed_relocate_in_place_leaves_the_slot_unkeyed_until_a_search_succeeds` | KILLED |
| R5 contact key taken before the progress step | `test_contact_key_is_this_ticks_progress_distance_while_moving` | KILLED |
| R6 backwards hold ignored during catch-up (`_max_target = raw`) | `test_backward_snap_while_catching_up_keeps_catching_up_to_the_held_target` | KILLED |
| R7 KartRegistry bounds removed | `test_out_of_range_consumer_or_slot_is_refused` | KILLED |

### Deviation D7

Start levels are decided for LOCAL slots only; a bot gets no start decision until story 054 (comment in `RaceSim::step_drive`,
note in story 054). See "Deviations" above.

## Stamp

`stamp.txt`: `bash .claude/scripts/review-receipts.sh hash` of every code, test and tool file the story changed, revise files included
(`native/src/course/course_runtime.{h,cpp}`, `tests/integration/course/course_sector_coverage_test.gd`, `tests/unit/race/race_layout_test.gd`),
plus the D6 track data the contact tests depend on: `assets/tracks/core/test_track/test_track.glb` and `art_src/tracks/test_track.blend`
(re-hashed 2026-12-10 at HEAD 6850bf44, 25 files).

## Castle (2026-12-11)

AC1's Castle half, run after story 042 closed (8ae813c9). Godot 4.8-beta3, debug dogworks_core DLL, port 24690, every run
inside the shared Godot lock. Package `assets/tracks/core/castle_circuit/castle_circuit.track.res` sha256 27ddd9de...d983
(the one story 042's run of record built; gitignored, so not stamped), `.glb` 6dcc8892..., `.blend` 5dacc704... (the
committed one; no run here re-saved it): `castle/run/package-sha.txt`. Tests: commit 26a742c0.

| Check | Result | Evidence |
|---|---|---|
| AC1 tick order, Castle unmirrored: 12 karts (3 local driving, 9 bots), 421 ticks to GO + 240, every tick the eight stages in STAGE_LABELS order then the send; spawn on the 12 grid poses with the grid heading (AC4); course distance of each driving kart +42.2 / +40.1 / +35.8 m | PASS | `test_castle_twelve_kart_race_runs_every_tick_in_the_adr_0003_v4_stage_order` |
| AC1 tick order, Castle mirrored (loaded reflected through `TrackLoader`; `is_mirrored`) | PASS (+47.0 / +44.2 / +39.9 m) | `test_castle_mirrored_twelve_kart_race_runs_every_tick_in_the_adr_0003_v4_stage_order` |
| AC3 determinism on Castle: two runs, same inputs and seed, byte-identical per tick | PASS, `RACE050_CASTLE_TRACE_SHA256 1059fe95...e5c7` | `test_castle_two_headless_runs_with_same_inputs_and_seed_give_identical_traces` |
| Story 022 note on Castle: brute force (every pair) against the broadphase, tick for tick, 12 all-local karts, rear six ramming the front six | PASS both sides: hits 612, candidates 4670, fewer candidates than all pairs on 240 ticks, zero misses (same hits and snapshots every tick) | `test_castle_broadphase_misses_no_contact_against_all_pairs`, `test_castle_mirrored_...` |
| Course coverage check on Castle (I18, proposal `adr-0005-sector-coverage-and-metric.md`, Accepted; ADR-0005 v3.6) | PASS: 9387 samples, main metric 0.9847..1.0293 (bounds 0.9..1.1), outside max 10.4785 m (legacy waiver 10.5 m), grid 0.0000 m | `tests/integration/course/course_sector_coverage_test.gd` `test_castle_circuit_sectors_cover_the_road_and_course_distance_is_near_metric` |

Suite file: `tests/integration/race/castle_race_tick_order_test.gd` (new, 5 cases). On a machine without the package every
case skips with "the Castle package is not on this machine (gitignored): build it with tools/track_build.sh castle_circuit
(story 042)"; the two contact cases also skip on the release DLL. First runs: `castle/run/castle-race-first.txt` (5/5),
`castle/run/coverage-first.txt` (4/4), parse `castle/run/parse-first.txt`.

**Mutation** (`castle/mutation/`, `summary.txt`): 3 of 3 killed (exit 100), each file restored from a copy and checked with
`cmp` and an empty `git diff`; the sha256 lists before and after are identical (`sha-compare.txt`); after C3 the restored
native sources were rebuilt (`restore-build.txt` exit 0), `--check` exit 0 (`after-build-check.txt`); both suites pass again
after the restore (`baseline-after-restore-*.txt`).

| Mutant | Change | Killed by |
|---|---|---|
| C1 | `RaceMain.run_tick`: contact before the remote sample (`src/race_main.gd`) | both Castle tick-order tests (`C1-run.txt`) |
| C2 | `tools/track_sector_check.gd` `import_ctx` skips `TrackBaker.with_waivers` (Castle measured without its accepted 10.5 m row) | `test_castle_circuit_sectors_cover_...` only; the test-track case still passes (`C2-run.txt`) |
| C3 | `RaceSim::broadphase_key` returns 2 x distance (a stretched, non-metric key), native rebuilt | both Castle contact cross-checks (`C3-run.txt`, 456 failed asserts) |

**Gates** (`castle/gates/`, `exits.txt`, HEAD 26a742c0; `tree.txt` is `git status` of src tests tools native): parse 0
(both changed `.gd`); `build_native.sh --check` 0; core_greps 0; native_exit_safety 0; unit 1642/0 (golden test
`test_scripted_run_matches_the_golden_hash_of_this_machine` PASSED); integration race 59 (53 run, 6 skipped: the OPEN
cases of `castle_laps_respawn_test.gd`, not this story's), kart 9/0, course 56/0 (the 3 TD-029 failures no longer
occur), networking 27/0, drive_test 9/0, pipeline 157/0. `PORT=24690 tools/regression.sh` exit 1, 10/11: the one FAIL
is `track_check_mesh castle_circuit` `mesh.slope route main sample 767` on the frozen generator bake
(`castle/gates/regression-track_check_mesh-castle-fail-lines.txt`), the deliberate story 069 D11 tripwire, expected.
net_stress PASS (no TD-014 line), trace compare vs golden PASS: golden
49451054b9eb8ce1e683984bdd8916f4ef2b5f54fb8022c187bc5cf16ee39226 unchanged.

**Observations (not failures; for the owner).**
- Castle's I18 edge-ratio WARN reaches 45.7 on `main` (283 WARN lines, e.g. 3.2 at Blender (7, 92.5) and (63.1, 129.7)),
  over the 1.74 the contact window allows at full reach. I18 makes that a WARN by design (ADR-0005 v3.6). The ram run
  here covers the grid stretch only, so two touching karts on the inside of one of those turns are not exercised.
- Castle's accepted coverage waiver (10.5 m outside) is over `lost_distance` (4.0 m): a kart there goes off course and,
  by D5, is unkeyed (tested against every kart), so a miss cannot come from it; it does hold progress there (story 051).

**Stamp** re-hashed 2026-12-11 after these runs (28 files): the 25 before, plus `tests/integration/race/castle_race_tick_order_test.gd`, `assets/tracks/core/castle_circuit/castle_circuit.glb` and `art_src/tracks/castle_circuit.blend` (the package is gitignored; its sha256 is above). 30 MB of Castle gate and mutation logs are retained (owner may trim).

## All pairs (2026-12-11)

Owner decision 2026-12-11 after the corner MISS above (`castle/corner/`): the contact stage tests **every pair** of captured
karts (66 for 12) every tick on every track, with no course-distance cull. ADR-0003 section 7 is amended by the coordinator
after owner approval (this story did not edit it). Godot 4.8-beta3, debug dogworks_core DLL, port 24690, every run inside
the shared Godot lock. Evidence: `castle/allpairs/`.

**Change.** `KartContactSolver` (`native/src/kart/kart_contact_solver.{h,cpp}`): `broadphase` now defaults to false; with it
off (shipped) `resolve` marks every captured pair except two remote karts, with no sort. The course-distance window cull
(sort by key, window 4.7 m, lap wrap, unkeyed karts against all, self-crossing skip) is kept unchanged as a debug seam,
`RaceSim.debug_set_broadphase(true)`. Pair resolution order is unchanged: the narrow phase always walked the pair bits in
ascending (i, j) slot order; the key sort only chose candidates. Doc comments updated in `race_sim.{h,cpp}`. No data,
schema or bound-method change.

**Cost** (`castle/allpairs/bench/`; scratch bench `bench_contact.gd.txt`: `Time.get_ticks_usec()` around `step_contact()`
in a 12-kart all-local RaceMain race, 1200 ticks after GO, 3 processes per track, 1 us resolution, the GDScript call
included; debug DLL, template_debug). Budget: 0.2 ms (200 us) p95.

| Track | Scenario | All pairs p95 (us), 3 runs | Old cull p95 (us) | Max hits/tick | Candidates max |
|---|---|---|---|---|---|
| Castle | race: all 12 drive, steering pattern | 5 / 4 / 4 | 2 / 2 / 2 | 9 | 66 (cull 26) |
| Castle | ram: rear six ram the front six on the grid | 5 / 5 / 4 | 3 / 3 / 3 | 12 | 66 (cull 62) |
| Castle | stacked worst case: all 12 placed within 0.5 m of grid pose 0 every tick, all ramming (66 hits every tick) | 6 / 6 / 4 | 6 / 6 / 5 | 66 | 66 |
| test track | race | 4 / 3 / 3 | 2 / 2 / 2 | 15 | 66 |
| test track | ram | 4 / 4 / 4 | 3 / 3 / 4 | 17 | 66 (cull 60) |
| test track | stacked worst case | 5 / 5 / 5 | 5 / 4 / 5 | 66 | 66 |

Worst p95 6 us = 0.006 ms, 3% of the budget; p99 at most 7 us. Single-tick maxima reach 151 us (one tick in 1200, in
both modes: scheduler noise). Hit totals are equal in both modes in these runs (Castle race 3423, ram 1789; the scripted
races never put two karts on a corner the cull misses). Not measured: the release or bench DLL (`build_native.sh --bench`
swaps DLLs and refuses while any Godot runs).

**Before / after hits at the corners.**

| Check | Before (cull, `castle/corner/`) | After (all pairs, `castle/allpairs/run/castle-suite.txt`) |
|---|---|---|
| Sweep (observation of the old window): 104412 poses, 6359837 pairs within 2.7 m, 78286 pairs with key gap over 4.7 m, 12 miss sites, max gap 28.248 m | FAIL (the shipped window missed them) | Observation only; the 12 miss sites' runtime pairs are placed: 9 placeable (3 sites have no miss pair 0.3 m inside reach), 2 rounds: candidates 66 / 66, hits 6 of 6 placed, 5 of 3 placed |
| Runtime top 5 sites (gates 234, 131, 249, 53, 31): shipped vs all pairs | shipped 0 hits, all pairs 1 per tick | shipped = all pairs at every site and tick: 2 / 2 / 2 / 1 / 2 hits; the old cull, run alongside, 0 at every site |
| Grid-stretch ram, 12 karts, GO + 240 inclusive, both mirrors | hits 612 equal, cull fewer candidates on 240 ticks | candidates and hits equal to explicit all pairs every tick: hits 614, candidates 15906, all 66 pairs on 241 ticks |

**Tests changed.** `castle_race_tick_order_test.gd`: the corner tests restated (`test_castle_corner_sweep_pairs_outside_the_old_window_are_candidates_and_touch`,
`test_castle_corner_sites_shipped_contact_matches_all_pairs`), the ram cross-checks renamed
`test_castle_contact_tests_every_pair_on_the_grid_stretch` and `test_castle_mirrored_contact_tests_every_pair_on_the_grid_stretch`
(assert equal candidates, hits and snapshots against explicit all pairs every tick, loop to GO + 240 inclusive, messages
name shipped vs all-pairs values); review items: MIN_PROGRESS 18 m with grid distances read after tick 0 (gains 46.0 to
53.9 m), idle bot slots 3 to 11 gain at most 0.5 m (measured 0.0 and -2.3e-5 m), skips probe `debug_set_broadphase`, header
states the order proof is the composition root's call order and lists the cases. `race_tick_order_test.gd`: the
cross-check asserts equal candidates (was "fewer"); `test_self_crossing_course_tests_every_pair` runs both races under the
debug cull. `kart_contact_local_test.gd` (lap wrap, invalid progress) and `kart_contact_remote_test.gd` (drawn-pose key)
enable the debug cull, which they test; `test_pair_of_two_remote_karts_is_skipped` now expects 2 candidates (the two
local-remote pairs; the remote pair would make 3).

**Mutation** (`castle/allpairs/mutation/`): M1 sets the solver default back to `broadphase = true` (the key cull shipped
again), native rebuilt: killed. Castle suite exit 100, 4 cases fail (both grid-stretch cross-checks: 0 ticks with all 66
pairs; the corner sweep: candidates 1 and 0, hits 0; the corner sites: shipped 0 hits vs all pairs 2/2/2/1/2);
`race_tick_order_test.gd` exit 100 (`test_broadphase_misses_no_contact_against_all_pairs`). Restored from a copy: `cmp`
equal, sha256 lists of the kart and race native sources identical before and after, rebuilt (exit 0), `--check` exit 0,
Castle suite 7/7 again. (`summary.txt` prints "M1 NOT RESTORED": a false negative of the script's second clause, explained
at its end.)

**Gates** (`castle/allpairs/gates/`; `exits-run3.txt` is the first full pass, `exits.txt` the re-run after the test
fixes): parse 0 (4 changed `.gd`); `build_native.sh --check` 0; core_greps 0; native_exit_safety 0; unit 1642/0 (golden
test `test_scripted_run_matches_the_golden_hash_of_this_machine` PASSED); integration race 61 (55 run, 6 skipped: the OPEN
cases of `castle_laps_respawn_test.gd`), kart 9/0, course 56/0, networking 27/0, drive_test 9/0, pipeline 157/0 (these four
from the first pass; the later edits touched only race and kart tests). `PORT=24690 tools/regression.sh` exit 1, 10/11:
the one FAIL is `track_check_mesh castle_circuit` `mesh.slope route main sample 767`, the story 069 D11 tripwire, expected;
net_stress PASS (no TD-014 line); trace compare vs golden PASS: golden
49451054b9eb8ce1e683984bdd8916f4ef2b5f54fb8022c187bc5cf16ee39226 unchanged. Castle determinism trace sha256 1059fe95...e5c7
unchanged (no contact in that run's three driving karts differs). No pinned new-core trace or snapshot hash changed
(`race_sim_snapshot_fields_test` PREFIX_SHA256 passes).

**Stamp** re-hashed after these runs (30 files): the 28 before plus `tests/unit/kart/kart_contact_local_test.gd` and
`tests/unit/kart/kart_contact_remote_test.gd`.


## Review fixes (2026-12-13)

LP and QL review of the all-pairs fix (67a1d4b8, a0c6f716). Evidence: `castle/review/` (`gates/`, `bench/`, `mutation/`).
Godot 4.8-beta3, debug dogworks_core DLL, port 24690; every build and the tests after it ran inside the shared Godot lock
(`gates/exits.txt`). Full, untrimmed logs stay in the scratchpad; the committed ones are ANSI-stripped and under 1 MB.

| Finding | Fix |
|---|---|
| LP F1 `resolve()` 54 lines | Split into `mark_all_pairs()` (shipped, 11 lines), `cull_pairs()` (debug, 29), `narrow_phase()` (16); `resolve()` computes `const bool cull = broadphase && !self_crossing;` once and calls one marker, then the narrow phase. Loop bodies moved verbatim: same pairs, same ascending (i, j) bit walk, no allocation (fixed `std::array` members only). Unit 1652/0 and the Castle suite unchanged in result; mutant M2 below. |
| LP F2 / QL G1 shipped-default unit cases | `kart_contact_local_test.gd`: `test_shipped_contact_tests_all_6_pairs_across_the_lap_end` (keys 99, 1, NaN, 50 on a 100 m lap: candidates 6, the pair across the wrap hits) and `test_shipped_contact_hits_a_touching_pair_with_invalid_progress` (candidates 3, hits 1); neither calls a broadphase seam. The five cull-enabled cases renamed `test_debug_cull_...`. |
| LP F4 / QL G4 shipped vs all pairs compares a path with itself | `race_tick_order_test.gd`: renamed `test_shipped_contact_tests_all_66_pairs`, loop to GO + 240 inclusive, asserts all 66 pairs on 241 of 241 ticks and candidates = 241 x 66 = 15906. Castle grid stretch (both mirrors) asserts `full_ticks == RUN_TICKS + 1` (241). Counter-evidence: a third race under `debug_set_broadphase(true)` prints the cull's candidates and must test fewer: test track 7990 (hits 1278, equal: the grid ram puts no pair on a corner), Castle 4716 per mirror vs 15906 shipped. |
| QL G2 round 2 masked by leftover slots | Before each round the slots it does not use are parked on sweep points more than 15 m (xz) from each other and from the round's pairs (`_park_points`, every 101st point); each round asserts hits == pairs placed. Round 2 now 3 hits of 3 placed (was 5 of 3 with leftovers). |
| QL G3 floor `placed >= 5` | Pinned `PLACED_MIN = 9`, `UNPLACEABLE_MAX = 3` for Castle package sha256 `27ddd9de6121fb8e...` (comment names it). |
| LP F5 `broadphase_margin` | `KartPhysicsConfig` doc comment: debug cull only; `KartContactSolver::window()` doc likewise. `kart_physics.tres` has no comment line, unchanged; value 2.0 unchanged. |
| LP F6 32-kart cost | Below. |
| QL G5 / G6 mutation evidence | Below; `allpairs/mutation/M1-diff.txt` replaced by the pre-mutant vs mutant diff. |

**32 karts, all 496 pairs** (`bench/bench-slots-all.txt`, harness `bench/bench_contact.gd.txt`, `--slots=N`). RaceMain
refuses more slots than the course's 12 grid poses, so the bench builds the RaceSim directly (`RaceSim.create`, flat fixture
ground, as `test_contact_stage_p95_for_12_karts_is_within_budget` does), 32 local carts stacked in an 8 x 4 grid within
1.1 m and re-posed every tick: 496 candidates and 496 hits on every one of 1200 ticks. Shipped default, `stage_usec()`
contact stage, 3 processes:

| Karts | Pairs | p95 (us), 3 runs | p99 (us) | Max (us) | Budget |
|---|---|---|---|---|---|
| 32 | 496 | 34.9 / 34.4 / 28.0 | 50.3 / 46.8 / 32.8 | 388.8 / 96.5 / 132.0 | 200 us p95: met, worst 17% |
| 12 (same harness) | 66 | 4.9 / 5.0 / 5.0 | 5.3 / 5.2 / 5.2 | 10.7 / 9.6 / 11.8 | |

Cost grows with the pair count (7.5x pairs, about 7x time). The 388.8 us maximum is one tick of 1200 in one process.

**Mutation** (`mutation/`, each restored from a copy, `cmp` equal, rebuilt exit 0):

| Mutant | Change | Killed by (first failure lines in `*-failures.txt`) |
|---|---|---|
| M1 | `kart_contact_solver.h` default `broadphase = true` (the key cull shipped again), `M1-diff.txt` | unit: both new shipped-default cases (candidates 4 and 2, not 6 and 3); `test_shipped_contact_tests_all_66_pairs` (0 of 241 ticks with all 66 pairs); Castle: both grid-stretch cases (tick 180: 6 pairs tested, all-pairs 66), the corner sweep and the corner sites. Exits 100 / 100 / 100. |
| M2 | `mark_all_pairs()` drops the remote-remote skip (`if (true)`), `M2-diff.txt` | `kart_contact_remote_test.gd` `test_pair_of_two_remote_karts_is_skipped` (exit 100); the local suite survives it (no remote karts), as expected. |

After M1: restore build exit 0, `--check` exit 0 (`gates/build-native-check.txt`), sha256 lists of the kart sources equal
before and after. After M2: `--check` exit 0 (`mutation/M2-after-check.txt`).

**The earlier failed M1 attempt** (`allpairs/gates/exits.txt`: "M1 build EXIT 1", "M1 restore build EXIT 1"). That run's
build log ends in "CHECK PASS" with every DLL marker matching, so the exit 1 is not explained by its log; the attempt is
void and none of its results are cited. The M1 kill cited in "All pairs" is the later re-run (`allpairs/mutation/`,
build exit 0), and this review re-ran it again (above). The gates after the void attempt are valid because
`build_native.sh --check` exited 0: it recomputes the source hash and matches it against each DLL's marker, so the DLL the
gates loaded was built from the restored (committed) source, not from the mutant.

**Gates** (`gates/`, HEAD f239d2db plus these edits): parse 0 (4 changed `.gd`); build 0; `build_native.sh --check` 0
before and, after the mutants, 0; core_greps 0; native_exit_safety 0; unit 1652/1652 (golden test
`test_scripted_run_matches_the_golden_hash_of_this_machine` PASSED); integration race 61 (55 run, 6 skipped: the OPEN cases
of `castle_laps_respawn_test.gd`), kart 9/9, course 56/56, networking 27/27, drive_test 9/9, pipeline 165/165 (includes
another story's uncommitted pipeline tests in the working tree). `PORT=24690 tools/regression.sh` exit 1, 10 of 11: the
one FAIL is `track_check_mesh castle_circuit` `mesh.slope route main sample 767`, the story 069 D11 tripwire, expected;
net_stress PASS (no TD-014 line, no re-run needed); trace compare vs golden PASS: golden
49451054b9eb8ce1e683984bdd8916f4ef2b5f54fb8022c187bc5cf16ee39226 unchanged.

**Stamp** re-hashed after these runs (31 files): the 30 before plus `src/core/kart/kart_physics_config.gd`.
