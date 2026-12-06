# Story 035: Mesh track_check

> **Epic**: Core Rebuild (Phase A)
> **Status**: Complete
> **Layer**: Core
> **Type**: Integration
> **Estimate**: M
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-06

## Context

**GDD**: `design/gdd/course-data.md` (§8 Acceptance Criteria)
**Requirement**: ADR-0004 Migration Plan step 1 (mesh `track_check` validations, §13); ADR-0003 Ordering Note (track_check enforces the §5 step-up rule); Course Data AC4, AC5; `architecture.md` Performance Budgets (Tools line)
**Roadmap step**: `architecture.md` Phase A Sequencing step 4 (roadmap item 023: Course Data + mesh `track_check`). Epic story numbers are not roadmap item numbers.

**ADR Governing Implementation**: ADR-0004: Course Data Format (Accepted); ADR-0005: Blender Track Pipeline (Accepted); ADR-0003: Kart Physics Model (Accepted)
**ADR Decision Summary**:
- ADR-0004: A binary `CourseData` `.res` (checkpoint gates with group ids and next links plus key groups for laps, routes with baked per-sample and span tables, item-box, respawn and 12 grid poses, oriented `areas`) is built by a `@tool` `CourseBuilder` in `src/core/course/` from a neutral `CourseAuthoring` plus a `CollisionQuery`; per-kart `CourseProgress` runs a sector cursor in O(1) amortised time and handles junctions, shortcuts, wrong-way driving and off-course flight; bots read only routes and tables, never `CollisionQuery`; mirror swaps every left/right field.
- ADR-0005: Editor-time import: a headless Blender exporter (`tools/blender/export_track.py`) writes one `.glb` with `kk_*` custom properties; a Godot `EditorScenePostImport` script (`import_script/path`, also run headless with `--import`) validates it (I1-I16) and bakes a binary `TrackPackage` (`.res`); any failed check refuses the file and names the reason. Runtime `GLTFDocument` is kept only as a future front end for user tracks.
- ADR-0003: A custom kinematic `KartBody` (RefCounted, Core) is given a `KartIntent` each tick by the Gameplay-layer `DriveState` control law: a wall slide loop capped at 3 sweeps with bounded overlap push-out, then 2 to 4 ground rays, a single damped ride spring, and up from a smoothed normal; kart-vs-kart contact behind a course-distance broadphase with the snapshot written after contact; moving platforms carried by pose delta; lap-time parity measured above the harness's own noise floor. `CharacterBody3D` and `RigidBody3D` are rejected.

**ADR Version**: ADR-0004 2026-11-22; ADR-0005 2026-11-22; ADR-0003 2026-11-22

**Engine**: Godot 4.8-beta3 | **Risk**: HIGH
**Engine Notes**: The `.res` round trip and cache identity are VERIFIED by probe (`prototypes/collision-spike/out/probe_adr45_*`). Scripts the baker touches are `@tool` and loaded by `preload("res://...")` path, not `class_name` (ADR-0005 NV-7). Open NVs closed in the pipeline stories: NV-1 (keep `art_src/.gdignore` as the real guard), NV-10, NV-15 (fresh-clone first import), NV-16 (verified; re-run). Every script the baker touches is `@tool` and loaded by `preload` path. Blender 5.3 on the platform layer.

---

## Acceptance Criteria

*Each criterion cites its source (GDD AC id, ADR Validation Criteria, or `architecture.md`).*

- [x] **Checks.** `tools/track_check_mesh.gd` runs the ADR-0004 §13 validations and the step-up rule (ground rising more than `max_step_up` = 0.5 m within one sample, or steeper than the slope limit, must be wall) on a baked track by sampling, not by re-running about 120,000 single-kart ticks; it prints PASS / WARN / FAIL / NOT_ASSESSED lines and exits non-zero on FAIL (ADR-0004; ADR-0003 §5; `architecture.md`).
- [x] **Proposal lines.** WARN lines list fewer than 3 key groups besides group 0, and consecutive main gates more than 25 m apart or turning more than 45° (Course Data AC4, AC5).
- [x] **Both tracks and a broken copy.** It passes on the generator-baked Castle Circuit and Dungeon Depths, and FAILs on a copy with a removed gate and on one with a 0.6 m ledge on a route; outputs are retained.
- [x] **Regression.** `tools/regression.sh` gains one mesh `track_check` line per track.

---

## Implementation Notes

- Reuse the `CourseBuilder` check lines; `track_check` adds the drive-free sampled checks.

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 039: the same step-up check as import check I16.

---

## Files

*Changed by /dev-story (commit d051d34) and the review revise (2026-12-06).*

- `tools/track_check_mesh.gd` (new): the mesh track_check. It reuses the CourseBuilder lines as `builder.<id>` and adds the sampled `mesh.*` checks: load, route_tables, span_next, hint_arrays, step_up (the route line, FAIL), step_up_road (the rest of the road surface; verdict from the config key `step_up_road_verdict`), slope (against the route up; NOT_ASSESSED until the optional `TrackImportLimits.ground_max_slope_deg` exists), key_groups, main_gate_gap and main_gate_turn (WARN). Prints a `# stamp` line; strict arguments (exit 2 on a bad command line). Broken copies `--remove-gate`, `--remove-gate-stripped`, `--ledge`
- `tools/track_check_mesh.json` (new): the AC4/AC5 proposal thresholds (3 key groups, 25 m, 45 deg) and `step_up_road_verdict` (WARN)
- `tools/regression.sh`: adds the `track_check_mesh` check, one line per track, failing on any builder line that is not PASS; the total is now 11
- `tests/integration/course/mesh_track_check_test.gd` (new, 26 tests)
- `tests/integration/course/mesh_track_check_cli_test.gd` (new, 4 tests: the tool as a process, exit codes)
- `tests/integration/course/course_fixture_docs.gd` (new): the shared stadium fixture (a copy of story 034's; its suite still has its own)
- `production/qa/evidence/core-rebuild-story-035/` (README gate table, tool outputs, gates, mutation; `revise/` for the review fixes)

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Integration
**Required evidence**: `tests/integration/course/mesh_track_check_test.gd` — must exist and pass; run outputs and reports retained in `production/qa/evidence/core-rebuild-story-035/`
**Status**: [x] Created and passing (2026-12-06, revise gates on HEAD 8358aa67 / 82258303 with the revise uncommitted, committed in c6970964): `tests/integration/course/mesh_track_check_test.gd` (26 tests) and `tests/integration/course/mesh_track_check_cli_test.gd` (4 tests); evidence in `production/qa/evidence/core-rebuild-story-035/` (first gates, `tool/` runs of record) and `revise/` (revise gates)

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-034-generator-course-equivalence.md`
- Unlocks: `production/epics/core-rebuild/story-042-castle-blend-bootstrap.md`

## Completion Notes
**Completed**: 2026-12-06
**Criteria**: 4/4 passing (none deferred; the slope half of AC1 is NOT_ASSESSED by design, see deviation (1))
**Deviations**: ADVISORY: (1) AC1 slope half: `mesh.slope` is NOT_ASSESSED on every real track because no slope limit exists in data or ADR (story 039 D5); the check reads the optional `TrackImportLimits.ground_max_slope_deg` with no code change once the owner rules on `docs/architecture/proposals/adr-0003-slope-limit.md`; the code path is tested through a fake field (`test_slope_field_in_data_is_picked_up_and_checked`, `test_slope_is_measured_against_the_route_up`). Accepted 2026-12-06 (Claude, under owner delegation; for owner review). (2) Step-up coverage: ADR-0003 section 5 says a climb a kart cannot make "must be on the wall layer"; `mesh.step_up` FAILs on the route line (ADR-0005 I16's line) and `mesh.step_up_road` reports the rest of the road surface with the verdict from `step_up_road_verdict` in `tools/track_check_mesh.json`, WARN today (14 of 21567 off-line steps up to 9.2 m on Castle Circuit, 6 of 24452 up to 8.2 m on Dungeon Depths: deck folds and stacked decks); whether authored tracks go FAIL is the owner's one-word change; the coverage question is in `docs/architecture/proposals/README.md`. (3) Dependency risk: story 035 proceeded with story 034 not Complete (034 is Blocked on the ADR-0004 section 4 fork-lane proposal); the checks read 034's generator-baked courses and its legacy first_corner waiver, not its runtime CourseProgress. (4) `tests/integration/course` runs 42 tests with 3 failures, all in story 034's `generator_course_equivalence_test.gd`: `test_fixture_branch_drive_from_main_follows_the_linear_branch_s` (the known fork defect) and `test_real_tracks_lap_counts_match_exactly` (2 assertions; it reads only `production/qa/evidence/core-rebuild-story-034/oracle/*.json`, last changed in story 034's commits 56f30055 and bd1031d5, which no story-035 commit touches; never reached in the first pass, which ran without `--continue`). Not fixed here. (5) Standing proposal WARNs on the frozen tracks: `mesh.main_gate_gap` 202 -> 0 47.5 m (Castle Circuit) and 187 -> 0 51.5 m (Dungeon Depths), the grid stretch; regression.sh counts no WARNs, they are recorded in the evidence README. (6) The first-pass gates (README gate table) had `core_greps` and `native_negative` red from story 027's `tools/drive_test/` seams; the revise gates are clean (core_greps exit 0, regression 11/11). (7) Engine review N1 accepted: a GDScript runtime error in `_initialize` stalls until regression.sh's 600 s timeout (no watchdog).
**Test Evidence**: `tests/integration/course/mesh_track_check_test.gd` (26 tests, 26/26 in `revise/integration/mesh_track_check_final.txt`) and `tests/integration/course/mesh_track_check_cli_test.gd` (4 tests, the tool as a process: exit 0 clean, 1 broken copies, 1 `--remove-gate=999`, 2 bad command lines; 4/4 in `revise/integration/mesh_track_check_cli.txt`). Tool runs of record in `production/qa/evidence/core-rebuild-story-035/tool/` (exit codes in `tool/exit_codes.txt`: castle_circuit 0 RESULT PASS with 25/25 builder lines PASS, dungeon_depths 0 RESULT PASS 25/25, `--remove-gate=2` 1 `FAIL builder.next_links gate 1: next 2 is not a gate`, `--remove-gate-stripped=2` 0, `--ledge=main:10:0.6` 1 `FAIL mesh.step_up route main sample 11 ... rises 0.613 m`); each starts with a `# stamp` line, and at close the tool, config, bake and builder hashes recomputed (LF-normalised) equal the stamps, so the outputs are of the committed source. Revise gates (`revise/README.md`): parse PASS, core_greps exit 0, tests/unit 1515/1515, `PORT=24690 tools/regression.sh` RESULT PASS 11/11 warnings 0 with `PASS track_check_mesh castle_circuit` and `PASS track_check_mesh dungeon_depths` and trace compare vs golden PASS (golden untouched, native source hash da9a9703 before and after), mutation 21/21 killed by the named test (`revise/mutation/results.txt`; m17 survived pass 1 and was killed after the test pinned the over-limit message). First-pass gates in the evidence `README.md` (build_check PASS, native_exit_safety PASS, 12/12 mutants).
**Run result**: N/A — a headless authoring tool with no player-visible output; its observable result is the retained text outputs above
**Reviewed by**: lead-programmer (LP-CODE-REVIEW, CONCERNS, 12 items: LP3, LP4, LP5, LP6, LP7, LP8, LP10, LP11, LP12 fixed; LP1 and LP2 accepted as deviations (1) and (2); LP9 recorded as deviation (5)), qa-lead (QL-TEST-COVERAGE, GAPS: G1 stamp, G2 CLI suite, G3 boundaries, G4 pinned messages, G5 mutation record fixed; G6 and G7 are deviations (1) and (2)), godot-gdscript-specialist (engine check, no verdict-changing defects; U1 confirmed by the passing suite, N1 accepted), 2026-12-06; addressed in the revise c6970964, as decided by the coordinator under the owner's delegation

## Calls beyond the design
- The builder lines are `CourseBuilder.CHECK_ORDER` reused and printed as `builder.<id>`, not re-implemented; when the builder refuses the copy, every `mesh.*` line is NOT_ASSESSED (`tools/track_check_mesh.gd` `check_doc`) · kept 2026-12-06 (Claude, under owner delegation; for owner review)
- The real tracks are the generator-baked ones: `build/legacy_tracks/<id>.json` baked by `tools/legacy_test_bake.gd` (about 100 s each) and built by its `build_course`, the story-034 path with its legacy first_corner waiver (`tools/track_check_mesh.gd` header, `check_doc`) · kept 2026-12-06 (Claude, under owner delegation; for owner review)
- "Within one sample" is between two consecutive route samples; the ground is the first static hit of a cast along the sample's -up from `ground_cast_up_m` above, `ground_cast_up_m + ground_cast_down_m` long, at `CourseBuilder.BAKE_T`; a mover hit (collider id not `STATIC_COLLIDER_ID` 0) or a miss is no sample; a drop is not a rise (`check_ground`, `_scan_route`, `_lane_hit`) · kept 2026-12-06 (Claude, under owner delegation; for owner review)
- `max_step_up` is the smallest `VehicleStats.probe_lift` of the vehicles, read from data (`Limits.from_data`, `STEP_FIELD`) · kept 2026-12-06 (Claude, under owner delegation; for owner review)
- Every drivable route is checked (every kind but item), on its line (`mesh.step_up`, FAIL) and on lanes one route spacing apart across `half_left`/`half_right` (`mesh.step_up_road`); lanes outside the road edge are dropped (`_scan_route`, `_lane_hit`) · kept 2026-12-06 (Claude, under owner delegation; for owner review)
- Route line FAIL, rest of the road surface WARN through the config key `step_up_road_verdict` (WARN) in `tools/track_check_mesh.json`; an unknown value gives a FAIL line naming it (LP2; `ROAD_VERDICT_KEY`) · kept 2026-12-06 (Claude, under owner delegation; for owner review)
- Slope: read from the optional `TrackImportLimits.ground_max_slope_deg` (the field the slope proposal names); NOT_ASSESSED while absent or not > 0; measured against the route's up at the sample, not world up (LP8; `SLOPE_FIELD`, `_slope_line`) · kept 2026-12-06 (Claude, under owner delegation; for owner review)
- The AC4/AC5 thresholds (3 key groups, 25 m, 45 deg) live in `tools/track_check_mesh.json`; the lines are WARN only, at-limit values PASS (`>`, not `>=`) · kept 2026-12-06 (Claude, under owner delegation; for owner review)
- Main gate gap is the lap-distance (`gate_s`) difference, not the straight-line distance (LP9; `check_main_gates`) · kept 2026-12-06 (Claude, under owner delegation; for owner review)
- Main gate chain: from gate 0, follow the next link nearest the main line among forward links (lap distance greater than the current gate's, measured from gate 0's `gate_s`), ties to the lower lap distance; the wrap pair only when the chain closes (LP7; `main_gate_chain`, `_next_main`) · kept 2026-12-06 (Claude, under owner delegation; for owner review)
- Main-line gate count: gates whose foot is within one main sample spacing of a main sample; when the chain is shorter than that count the gap line says how many are not checked (LP7; `main_line_gate_count`) · kept 2026-12-06 (Claude, under owner delegation; for owner review)
- Broken copies are flags of the tool: `--remove-gate=KK` leaves the next links naming the removed gate (the AC3 copy, FAILs `builder.next_links`); `--remove-gate-stripped=KK` also strips it from every next list and PASSes on Castle Circuit (a valid track), kept for the record (LP5) · kept 2026-12-06 (Claude, under owner delegation; for owner review)
- The `--ledge=ROUTE:ALONG:HEIGHT[:LENGTH]` copy is a flat ground slab HEIGHT m up, starting half a sample after ALONG, default 4 m long, reaching 1 m past the widest road edge (`LEDGE_LENGTH_M`, `LEDGE_MARGIN_M`, `LEDGE_PROBE_M`, `with_ledge`) · kept 2026-12-06 (Claude, under owner delegation; for owner review)
- Exit codes: 0 no FAIL, 1 any FAIL (also an input that cannot be baked and `--remove-gate` naming no gate, e.g. 999), 2 a bad command line (no `--track`, an unknown flag, a non-integer gate, a malformed `--ledge`; nothing baked) (LP6; `EXIT_*`, `parse_args`) · kept 2026-12-06 (Claude, under owner delegation; for owner review)
- A `# stamp` line with the LF-normalised sha256 of the tool, its config, `tools/legacy_test_bake.gd`, every `src/core/course/*.gd` (the `builder` field) and the input JSON; the suite fails "stale evidence" on a changed source and only reports an absent input JSON (fresh clone) (QL G1; `stamp_fields`) · kept 2026-12-06 (Claude, under owner delegation; for owner review)
- The real-track AC3 tests read the retained `tool/` outputs (a live bake is about 100 s per track); the real-track PASS is also re-run live by `tools/regression.sh` (`test_real_tracks_pass_...`, `test_real_track_broken_copies_...`) · kept 2026-12-06 (Claude, under owner delegation; for owner review)
- `tools/regression.sh`: the `track_check_mesh` check per track needs exit 0, no script errors, exactly one `RESULT PASS` and every builder line PASS (LP3); timeout 600 s; the total is 11 · kept 2026-12-06 (Claude, under owner delegation; for owner review)
- Messages name at most 5 offenders, then "and N more" (`MAX_LISTED`, `_listed`); the bake's up-facing winding is learned from up to 200 faces (`WINDING_SAMPLE`, `_up_winding`) · kept 2026-12-06 (Claude, under owner delegation; for owner review)
- The CLI cases are a separate suite running the tool as a nested Godot process via `OS.execute` (QL G2; `tests/integration/course/mesh_track_check_cli_test.gd`); its fixture JSON is overwritten per run, never deleted · kept 2026-12-06 (Claude, under owner delegation; for owner review)
- The stadium fixture is a shared copy in `tests/integration/course/course_fixture_docs.gd` (story 034's suite keeps its own) (LP11) · kept 2026-12-06 (Claude, under owner delegation; for owner review)
- gdUnit evidence runs use `--continue` (without it the runner stops at the first failing test) · kept 2026-12-06 (Claude, under owner delegation; for owner review)
