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

## Castle (2026-12-13)
Story 050 is Complete and Castle's package builds, so the Castle parts now race on `castle_circuit` explicitly (the suite's
`TRACK` stays the test track; Castle cases pass `CASTLE`). Debug DLL built from the tree (`castle/bench/build_hash.txt`).
Suite: `castle/suite/castle_laps_respawn_test.txt`, 31 cases, 0 failures, 1 visible skip.
Commit: 2d12c21c (test). `stamp.txt` re-stamped from the HEAD blobs after it (the same 7 paths; `race_sim.cpp` in the working tree also holds story 070's uncommitted edits, which the stamp leaves out).

| AC | State | Tests (`tests/integration/race/castle_laps_respawn_test.gd`) and figures |
|---|---|---|
| AC1 laps (AC10) | PASS on Castle | `test_castle_autopilot_three_laps_...`: laps [0,1,2,3,4], rejected_crossings 0, invalid_wraps 0, key groups present (9), distance drop 0.0 from the first line crossing on; 8589 ticks |
| AC1 shortcuts (AC11) | PASS on Castle | `test_each_shortcut_driven_by_a_scripted_line_counts_the_lap`: drawbridge, secret_passage, village_lane, one lap each on `RaceAutopilot.line_through`: laps [0,1,2], no refusal, largest one-tick distance change 0.77 / 0.77 / 0.87 m (bound 2.0), closest pass to the branch's middle sample 0.24 / 0.56 / 0.23 m (12.6-22.5 m from main) |
| AC1 infield cut (AC12) | PASS on Castle | `test_scripted_infield_cut_earns_no_lap`: main 0..180, across to 14 m beside drawbridge sample 64, drawbridge, main; 147 off-course ticks; at the line PROG_FLAG_CROSSING_REFUSED (16), `is_crossing_rejected()` true, lap and max_lap stay 1, rejected_crossings 1 |
| AC2 drive off the open edge (AC14) | OPEN on Castle, skipped visibly | `test_castle_driving_off_the_open_edge_...` (skip, reason in the test). Castle's only OPEN_EDGE span, main left 735..758, has edge flags WALL\|DROP: `course_builder.gd` `_scan_side` finds no ground at 11 m just before the wall at about 11.07 m, and the mesh has a lip there. A kart driven at it at 26 m/s, at shallow and steep angles, is held on the lip at y=10.62 for 1400+ ticks (`castle/probe/drive2_edge.txt`, `wall.txt`, `ground.txt`, `open.txt`). The only physically open spot found is secret_passage left sample 19 (one sample, 13.4 m drop), which the data does not mark. Finding for stories 042/069 (data, not native) |
| AC2 respawn from past that edge | PASS on Castle | `test_castle_kart_past_the_open_edge_lip_respawns_...`: placed 13 m left of main 745 (past the lip, over the drop): fall at +51 ticks, respawn after N_delay at the respawn of safe gate 138 (s 743.3 <= 745), lap unchanged, distance not greater, teleported on the respawn tick only, F4 speed |
| AC2 failed speed-gated jump (AC15) | N/A on Castle, asserted | `test_castle_has_no_speed_gated_jump_...`: 4 routes, every min_speed and min_boost 0, 0 areas: Castle has no speed-gated jump |
| story 032 note (gate-0 wrapped respawn) | PASS on Castle | `test_refused_crossing_after_the_gate_0_wrapped_respawn_is_not_a_cheat_event`: placed 5 m under the road at distance 2 m after lap 1 (safe gate 0), respawn behind the line with wrapped_pending 1 and the teleport flag, next crossing flagged REFUSED_WRAP (32) and never 16, no lap, label cleared; the following crossing counts lap 2; rejected_crossings 1, invalid_wraps 1 |
| 767 face (coordinator probe) | reported, asserted | `test_castle_kart_driven_at_the_walled_face_at_main_767_...`: data flags it WALL (no DROP). A kart driven at it from main 764 sits against the face at (-86.55, 9.14, 150.66), lateral 7.7 of half 8, moving 0.0 m over the last 60 ticks, never below the road, no fall, no respawn, lap unchanged. SNAP_SPEED reads 25.8 m/s while it is pinned (drive speed, not motion). The regression `mesh.slope` FAIL at main 767 is this face |
| AC3 mirror (AC16) | PASS on Castle | `test_castle_mirrored_three_laps_...` (laps [0,1,2,3,4], cached CourseData byte-for-byte unchanged, same package and course objects), `test_mirrored_shortcut_counts_the_lap` (3 branches, cache bytes unchanged), `test_mirrored_infield_cut_earns_no_lap` (the `CourseData.mirror_pose` reflection of the plain cut line; refused, 16) |
| AC4 ranking (12 karts) | PASS on Castle | `test_castle_ranking_orders_the_twelve_karts_every_tick`: published ranks equal KartRanking every tick for 900 ticks after GO; lead changes. Grid: row order [1,0,3,2,...] (see findings) |
| AC4 budget | PASS as an upper bound | `castle/bench/bench_race_stage7-castle.txt` (`--track=castle_circuit`, 12 karts, 3600 ticks): stage 7 p95 0.80 us; stage 3 + stage 7 p95 72.1 us <= 150 us (stage 3 holds body physics) |
| AC5 bots stop at finish | OPEN | waits on story 054 (bots do not drive yet) |

Findings (for the coordinator; nothing changed for them):
- F1 Castle open edge: SPAN_OPEN_EDGE is made from any DROP flag, including a drop just beyond a wall (main left 735..758, WALL\|DROP). Either the builder should not mark a walled drop as an open edge, or the lip is unintended. Pipeline/data, stories 042/069.
- F2 Castle grid: rows are side by side (slots 0 and 1 at z +2.5 / -2.5, same x), and their distances differ by 1 um (-5.997037 vs -5.997036), so slot 1 ranks P1 on the grid. Whether a row ties to slot order (for example a quantised distance in KartRanking) is a ranking design question (story 033 / 057).
- F3 Castle grid slope: the grid slopes up about 0.6 degrees forward; after GO the kart rolls back about 5 um a tick before the drive builds (`castle/probe/drop.txt`), so PROG_DISTANCE falls by 5 um before the line. The AC10 check is non-decreasing from the first line crossing on; the test track still asserts no drop at all.

Mutation (`castle/mutation/results.txt`, script `run.sh` + `mutate.py`; backups of the current files, restored and checked with cmp, DLL rebuilt from the restored tree and `--check` 0): 4/4 killed.
- C1 key groups ignored at the line (`course_tables.cpp`): killed by both infield-cut tests and the wrapped test.
- C2 wrapped refusal labelled 16 (`race_sim.cpp`): killed by the wrapped test.
- C3 mirror writes the cached poses (`course_data.gd mirror_poses`): killed by both cache-bytes tests, the mirrored shortcut test and the wrapped test.
- C4 rank written as order (`race_sim.cpp`): killed by both 12-kart ranking tests and the lap-over-distance test.

Gates (`castle/gates/exits.txt`, script `gates.sh`, one lock): parse 0; build_native --check 0; core_greps 0; native_exit_safety 0; unit 1659/0 (golden-hash test PASSED); integration race 67/0 (1 skip: the open-edge drive-off), course 56/0, kart 9/0, networking 27/0, drive_test 9/0, pipeline 167/0; `PORT=24690 tools/regression.sh` 10/11, the one FAIL `track_check_mesh castle_circuit` = `mesh.slope route main sample 767` (expected), trace compare vs golden PASS (49451054...26 unchanged). Logs trimmed (ANSI and STARTED lines removed); full logs and the regression traces stay in the session scratch.

Probes (`castle/probe/`): branch lines (`branch_sp.txt`: secret passage jams at look-ahead 10; look-ahead 5 under 12 m/s drives it), cut (`drive2_cut.txt`), edge drives (`drive2_edge.txt`), grid and roll-back (`drop.txt`), wall, ground and physical-openness surveys.

Files: `tests/integration/race/castle_laps_respawn_test.gd`, `tests/integration/race/race_autopilot.gd` (`line_through`, open lines, per-sample `speed_cap`), `tools/bench_race_stage7.gd` (`--track=`).

### Round 2 (review fixes, 2026-12-13)
From LP-CODE-REVIEW (LP1-LP4) and QL-TEST-COVERAGE (gaps 1-4). Suite `castle/round2/castle_laps_respawn_test.txt`: 32 cases, 30 pass, 2 visible skips (the Castle drive-off, F1; AC5 bots, story 054).

What changed (`tests/integration/race/castle_laps_respawn_test.gd`, `tests/integration/race/race_autopilot.gd`):
- LP4: RaceMain keeps `_driver_rows` between ticks, so the placed open-edge test now writes zero rows (`rows.fill(0.0)`) after the placing instead of leaving the autopilot's last throttle and steer. Other input sources checked: `_fall_run` writes steer and throttle every tick (brake is never written, so 0), the lap-over-distance lambda and the depth test never write rows (zero-filled at setup); no other comment claims "no input" wrongly. Result unchanged: placed at 2089, fall at 2140 (+51), respawn at 2188, safe gate 138 (s 743.30 <= 745), the same as round 1.
- LP1 `FACE_AT = 767`, `FACE_FROM = FACE_AT - FACE_LEAD`; LP2 `FR_WRAPPED_PENDING = 4` (debug_respawn_state index); LP3 the branch run asserts `speed_cap.size() == line.size()` where it is filled, and `RaceAutopilot.fill` asserts it where it is read.
- QL gap 4: `test_bots_stop_driving_after_their_finish` skips visibly, pointing to story 054.
- QL gap 1(a), the driven Castle drive-off: NOT added, because no spot on Castle can be driven off (F4 below). The F1 skip is unchanged; AC2's driven Castle case stays open.

F4 (correction, for stories 042/069): secret_passage left sample 19 is NOT a physical drop. Round 1's openness survey (`probe_open.gd`) cast the ground from 6 m above the road; at sample 19 that cast hits an overhead collider at y 13.4 (collider id 2), and its wall sweep at that height (14.0) passed over the wall, which made a false "13.4 m drop". Probe 2 (`castle/probe/probe_sp_check.gd`, `sp_check.txt`): cast from 2 m above, the ground at sample 19 is the road (8.0); wall sweeps at road + 0.3, 0.6 and 1.5 m hit the wall at 2.65 m left at samples 18, 19 and 20; the corrected survey of every Castle route and side finds no physically open spot. Driven: six autopilot lines along secret_passage leaving left at samples 16, 17, 18 (1.0 or 0.5 m left per 0.7 m on, under 12 m/s) never fell (lowest y 7.16, no fall state; `castle/probe/probe_sp_drive.gd`, `sp_drive.txt`), and a kart placed at sample 19 facing left at full throttle stays at 1.73 m left, against the wall, for 270 ticks. The passage is a walled corridor with ground about 8 m below beyond the wall. So Castle has no drivable drop at all: main left 735..758 has a lip (F1) and the rest is walled. A driven AC14 on Castle needs a drop the data marks and the mesh leaves open (stories 042/069).

Mutants (`castle/mutation/results.txt` "Round 2", scripts `run_r2.sh` + `mutate_r2.py`; backups of the current files, restored and checked with cmp; C5b built, restored and rebuilt inside one lock hold, `--check` 0 after, `git diff --stat -- native/` identical before and after, holding only story 070's work):
- Baseline (no mutant): 0 failures.
- C5 a branch key gate does not credit its key group (`course_data.gd pack_native`: the key gates off the main chain get a group no key list has): killed by `test_each_shortcut_...` and `test_mirrored_shortcut_counts_the_lap` (drawbridge and village_lane laps [0, 1]). The Castle 3-lap tests cannot kill it: they drive the main route only, which has no branch gate. The secret passage has no key gate (gates 245-252 are all key 0), so its run is unaffected.
- C5b the last key group is never credited (`course_tables.cpp cross_forward`, native): killed by both Castle 3-lap tests, both shortcut tests and the wrapped-respawn test (the over-refusal case on the main route).
- C6 the branch-to-main distance mapping is offset 5 m (`course_data.gd pack_native`: gate_s + 5 on every gate off the main chain): killed by 10 tests, among them both shortcut tests (drawbridge and village_lane: laps [0, 1] and a recorded max one-tick change of 1145.4 m, over the 2.0 m bound). The first assertion that fails there is the lap list, so this run does not show the jump check killing it alone. The secret_passage run is unchanged under C6 (max change 0.77 m, laps [0, 1, 2]): its progress never used the branch gates' s, which suggests the kart's CourseProgress stays on main sectors through the passage (open question).

Gates (`castle/round2/exits.txt`, script in `run_r2.sh`, one lock hold; HEAD f281f4cc plus this round's test edits and story 070's uncommitted native work): parse 0; build_native --check 0; native_exit_safety 0; unit 1666/0 (log trimmed to result lines); integration race 68/0 (2 skips), course 56/0, kart 9/0, networking 27/0, drive_test 9/0; core_greps FAIL: `native/src/kart/kart_body.h:518 GROUND_RETRY_CASTS is not listed` (story 070's uncommitted edit, not this story); `PORT=24690 tools/regression.sh` RESULT FAIL with 3 checks: track_check_mesh castle_circuit `mesh.slope route main sample 767` (expected), core_greps (the same 070 line), native_negative `classdb_fed_greps_on_the_real_tree_pass` (it runs core_greps on the tree, so the same line); trace compare vs golden PASS (49451054...26 unchanged).

## Stamp note (coordinator, 2026-12-13)

Commit 4adf674e captured story 051 mutant C2 (one line in `native/src/race/race_sim.cpp`, the wrapped-respawn refusal flag) from the shared tree while that mutant was applied; the working tree and the built DLL were the restored, correct code throughout the gate and drive runs. Commit 92f58728 put the line back in HEAD, and `stamp.txt` was re-hashed at that commit.

Stamp note 2 (coordinator, 2026-12-13): re-hashed after story 070 AC3 (cc3b205a). That commit changed only the debug seam `debug_probe_rays` in `race_sim.cpp`/`.h` (two new keys, `retried` and `used`, in a DEBUG_ENABLED getter); nothing that story 051 tests reads changed. Story 070's gates on that tree: race 68/0 (2 skips), unit 1666/0.
