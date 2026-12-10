# Story 051 evidence: laps, ranking and mirror (respawn OPEN)

Story: `production/epics/core-rebuild/story-051-castle-laps-ranking-respawn.md`. Godot 4.8-beta3, dogworks_core debug DLL.
Commits: 99eb0e8f (feat: native stage 7 laps and ranking), d9060d09 (test + bench), and the docs commit with this folder.

Run result: N/A — RaceMain has no visual surface and is not the main scene (story 063)

## Scope (coordinator decisions 2, 2026-12-10)
Built: RaceSim stage 7 (`hook_progress_items_hazards` -> `hook_laps_and_ranking`), course races only: PROG_LAP from each
local/bot slot's CourseProgress, KartRanking `rank_karts` every tick into PROG_RANK; `validate_packed` refuses a course race
with more than 12 slots; debug seam `debug_course_progress` (bound under DEBUG_ENABLED only). Not built: Fall & Respawn,
PROG_FLAG bits, GDScript Lap & Position / Fall & Respawn modules, finish logic.

## Acceptance criteria
| AC | State | Evidence / reason |
|---|---|---|
| AC1 Laps: autopilot 3 laps | PASS on the test track | `test_autopilot_three_laps_...`: laps [0,1,2,3,4], rejected_crossings 0, invalid_wraps 0, distance drop 0.0 (gates/castle_laps_respawn_test.txt) |
| AC1 shortcuts (Course Data AC11) | OPEN, skipped visibly | test track has no branch route; needs Castle (story 042) |
| AC1 infield cut (AC12) | OPEN, skipped visibly | test track has key_groups = [] and a void infield; needs Castle key groups (story 042) |
| AC2 Respawn (AC14, AC15) | OPEN, skipped visibly | not built: owner questions Q1, Q2, Q4 and the missing GDDs below |
| story 032 note (wrapped respawn) | OPEN, skipped visibly | needs respawn and key groups (on the test track that crossing is valid) |
| AC3 Mirror (AC16) | PASS for AC10 on the test track | `test_mirrored_autopilot_...`: laps [0,1,2,3,4] mirrored, cached CourseData byte-for-byte unchanged; `test_mirrored_run_really_drives_the_reflected_line` (not vacuous). AC11/AC12 mirrored: OPEN with the above |
| AC4 Ranking | PASS | `test_ranking_orders_the_twelve_karts_every_tick`: 12 karts, 1080 ticks, ranks a permutation and equal to KartRanking.rank_values every tick, lead changes; stage-7 p95 0.60 us vs 150 us budget (bench/) |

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
