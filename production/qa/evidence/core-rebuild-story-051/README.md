# Story 051 evidence: laps, ranking and mirror (respawn OPEN)

Story: `production/epics/core-rebuild/story-051-castle-laps-ranking-respawn.md`. Godot 4.8-beta3, dogworks_core debug DLL.
Commits: 99eb0e8f (feat: native stage 7 laps and ranking), d9060d09 (test + bench), and the docs commit with this folder.

Run result: N/A — no player-reachable surface shows laps or ranks yet: the HUD is story 057 and RaceMain becomes the main scene in story 063; headless observation: RACE051_* lines in `production/qa/evidence/core-rebuild-story-051/revise/gates/integration_race.txt`. Story 057 owes the OBSERVED screenshot of lap and rank.

## Scope (coordinator decisions 2, 2026-12-10)
Built: RaceSim stage 7 (`hook_progress_items_hazards` -> `hook_laps_and_ranking`), course races only: PROG_LAP from each
local/bot slot's CourseProgress, KartRanking `rank_karts` every tick into PROG_RANK; `validate_packed` refuses a course race
with more than 12 slots; debug seam `debug_course_progress` (bound under DEBUG_ENABLED only). Not built: Fall & Respawn,
PROG_FLAG bits, GDScript Lap & Position / Fall & Respawn modules, finish logic.

## Acceptance criteria
| AC | State | Evidence / reason |
|---|---|---|
| AC1 Laps: autopilot 3 laps | PASS on the test track | `test_autopilot_three_laps_...`: laps [0,1,2,3,4], rejected_crossings 0, invalid_wraps 0, distance drop 0.0 (gates/castle_laps_respawn_test.txt). The `rejected_crossings` / `invalid_wraps == 0` checks cannot fail on the test track (key_groups = []: every forward crossing is valid); `_assert_three_laps` now asserts that Castle has key groups when TRACK flips (QL G2) |
| AC1 shortcuts (Course Data AC11) | OPEN, skipped visibly | test track has no branch route; needs Castle (story 042) |
| AC1 infield cut (AC12) | OPEN, skipped visibly | test track has key_groups = [] and a void infield; needs Castle key groups (story 042) |
| AC2 Respawn (AC14, AC15) | OPEN, skipped visibly | not built: owner questions Q1, Q2, Q4 and the missing GDDs below |
| story 032 note (wrapped respawn) | OPEN, skipped visibly | needs respawn and key groups (on the test track that crossing is valid) |
| AC3 Mirror (AC16) | PASS for AC10 on the test track | `test_mirrored_autopilot_...`: laps [0,1,2,3,4] mirrored, cached CourseData byte-for-byte unchanged; `test_mirrored_run_really_drives_the_reflected_line` (not vacuous). AC11/AC12 mirrored: OPEN with the above |
| AC4 Ranking | PASS (ranking); budget PASS as an upper bound | ranking: `test_ranking_orders_the_twelve_karts_every_tick` (12 karts, every tick equal to KartRanking), `test_remote_slot_lap_...` and `test_higher_lap_ranks_first_...` (revise). Budget: per-tick p95 of stage 3 + stage 7 = 58.40 / 64.50 / 61.60 us (3 runs) <= 150 us; stage 3 also holds body physics, so this is an upper bound of race logic + lap/progress; the lap/progress share alone is not separated; net send not built (revise/bench/) |

## Revise after the three reviews (2026-12-10; coordinator decisions under owner delegation)
Commits: 73062847 (fix: native), 81f038f6 (test + autopilot profile + bench), 51bd4480 (fix: bench DLL line), and the docs commit with `revise/`.

- **Remote slots (LP1, G3, G4).** Stage 7 writes PROG_LAP and PROG_DISTANCE of a ROLE_REMOTE slot from its own CourseProgress on
  the drawn pose (`remote_progress_update`, story 050 D4), the same as a local kart; an untracked or off-course remote keeps its
  last lap and distance. Story 056 may replace this with the wire lap. Tests: `test_remote_slot_lap_comes_from_its_drawn_pose_progress_and_ranks_by_it`
  (a remote walked along the route by RemoteKartSet records reaches lap 2 past one lap length and ranks above the local kart on
  lap 1) and `test_higher_lap_ranks_first_when_its_distance_is_smaller` (lap and distance disagree through `debug_write_progress`;
  the lap key orders first). Deviation: the remote is driven by RemoteKartSet records, not `debug_set_remote_sample`, because that
  seam sets only the contact broadphase key and never moves the remote's CourseProgress.
- **PROG_LAP is the ranking lap (LP2).** It is CourseProgress `get_lap()`, which a backward crossing lowers; it is NOT laps
  completed. `max_lap` gets its own field when finish / HUD land (story 057), and lap events must be edge-detected from
  `was_new_lap()` in stage 7, never by diffing PROG_LAP (race_layout.h and the hook comment say so).
- **Order and stale distance (LP "when Castle and respawn arrive" 1, LP5).** The stage-7 hook comment states that a respawn
  decided in a tick must run before the ranking in the same hook; slots with `progress_lost` rank on their stale distance.
- **Budget (G1, LP3).** `tools/bench_race_stage7.gd` now records stage 3 (STEP_BODIES: every kart's CourseProgress update, plus the
  body physics) and stage 7 per tick, prints the loaded DLL (G7) and labels each "within" by what it measured. 3 runs, 3600 ticks,
  12 autopiloted karts, debug DLL `debug` build hash `b600cc10f9765ea3b44425e5fdfb7778c34834b41bfb0e8ea9affd286348e682` (revise/bench/build_hash.txt):
  - stage 7 p95: 0.70 / 0.70 / 0.70 us
  - stage 3 p95: 57.70 / 63.80 / 60.60 us
  - stage 3 + stage 7 per-tick p95 (upper bound): 58.40 / 64.50 / 61.60 us, budget 150 us -> PASS as an upper bound
  The in-test ceiling (`test_race_logic_stage_p95_stays_under_the_gross_ceiling`) stays as a time-based gross guard (G5).
- **Mirrored OPEN parts (G6).** `test_mirrored_shortcut_counts_the_lap` and `test_mirrored_infield_cut_earns_no_lap` skip visibly
  (`do_skip := TRACK != CASTLE`, `fail()` body). The suite is 15 cases: 8 run, 7 skipped.
- **Cleanup.** >12 message built from MAX_RANKED (LP6); autopilot gains, turn_ticks and race_laps in `race_autopilot.gd` PROFILES
  keyed by track, test_track only, and a track with no entry fails by name (LP7); `race.input_source = Callable()` before free in
  the suite and the bench (engine LOW); the ranking test comment no longer claims an overtake (LP4).
- **Evidence.** `revise/gates/exits.txt` (gates.sh, head 81f038f6): parse, build, check, native_exit_safety, unit 1563/0,
  integration race 41/0 (7 skipped), kart 9/0, networking 27/0, drive_test 9/0, pipeline 146/0, course 44 with the 3 known
  TD-029 failures (generator_course_equivalence_test.gd); core_greps and regression FAILED there on one line: the bench named
  a RaceSim debug seam in tools/ (story 068 rule). Fixed in 51bd4480; `revise/gates/exits2.txt` (gates2.sh, head 51bd4480)
  re-ran parse, build --check, core_greps, native_exit_safety, regression (golden trace compare) and the 3 bench runs. Unit and
  integration were not re-run for 51bd4480: it changes one INFO line of a tools/ bench no suite loads, and the DLL is unchanged.
  `revise/bench/`, `revise/mutation/summary.txt` (4/4 killed).

## Files
| Path | Shows |
|---|---|
| `bench/bench_race_stage7-run{1,2,3}.txt` (+ `.log`) | `tools/bench_race_stage7.gd`, story 033 method (running tree, _physics_process, 120 warm-up ticks after GO, 3600 timed). Stage 7 p50 0.50 us, p95 0.60 us, max 5.9 / 15.0 / 10.9 us. Machine: AMD Ryzen 7 7800X3D, 16 threads, Windows, debug DLL (upper bound). The CourseProgress update runs in stage 3 with the body step and is not in this figure; net send is not built. |
| `gates/exits.txt` | exit code of every gate (script `gates/gates.sh`) |
| `gates/parse_check.txt` | 4 changed .gd files ok |
| `gates/build_native_check.txt`, `gates/core_greps.txt`, `gates/native_exit_safety.txt` | PASS |
| `gates/unit.txt` | 1563 cases, 0 failures; golden-hash test PASSED (49451054...26 unchanged) |
| `gates/integration_*.txt` | race 37/0 (5 skipped, story 051's), kart 9/0, networking 27/0, drive_test 9/0, pipeline 146/0, course 44 with 3 failures: the known TD-029 failures in generator_course_equivalence_test.gd (also in story 050 evidence) |
| `gates/regression.txt`, `gates/regression/` | RESULT PASS 11/11, trace compare vs golden PASS |
| `gates/castle_laps_respawn_test.txt` | the story suite: 11 cases, 0 failures, 5 skipped |
| `mutation/summary.txt` | 7/7 mutants killed, restore rebuilt, `after-git-diff.txt` empty |

## Deviations
- D1 (story 050): the test track stands in for Castle Circuit until story 042 imports it; the suite takes the track as a constant (`TRACK`).
- Scope cut to laps, ranking and mirror (coordinator decision 2); respawn waits on the owner.
- Story Files list planned `src/gameplay/race/lap_and_position.gd` and `src/gameplay/respawn/fall_and_respawn.gd`: not written (no GDScript modules, Q3; ADR-0007 s1 puts the per-tick rule native).
- No finish: every kart ranks with finish_tick NOT_FINISHED.

## Owner questions
- Q1 Fall trigger: no designed rule and no native area data (kill plane from a tuning value, native fall_boundary areas = CourseData schema change, or off-course + airborne for N ticks).
- Q2 How respawn tuning (course-data 3.4.3 values) reaches RaceSim: new setup key (setup schema change) or a bound configure call.
- Q4 Kart-physics P6: is a respawning kart held (`hold`) or frozen.
- GDD gap: the Lap & Position and Fall & Respawn GDDs that course-data.md:857 refers to do not exist.
- Q5 No finish: lap count per race is not Course Data (TrackDef or Race Flow); no finish until it is decided.

Note: `gates/regression/traces/*.csv` (about 14 MB) stay on disk, not committed (story 050 did not commit traces either); `gates/regression.txt` holds the compare result.
