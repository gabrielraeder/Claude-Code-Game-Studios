# Story 069: Pipeline: accepted import rules (legacy waivers, I16 five casts, slope limit, I18 sector coverage, lane separation)

> **Epic**: Core Rebuild (Phase A)
> **Status**: Complete
> **Layer**: Core
> **Type**: Integration
> **Estimate**: L
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-11

## Context

**GDD**: `design/gdd/course-data.md` (s8 Acceptance Criteria); `design/gdd/track-collision-and-surfaces.md` (s8 Acceptance Criteria)
**Requirement**: The pipeline half of the 11 ADR amendment proposals accepted 2026-12-10 (Claude, under owner delegation; for owner review), recorded in `docs/architecture/proposals/` and its `README.md`: `adr-0004-per-track-first-corner.md`, `adr-0005-i9-wall-route-distance.md`, `adr-0005-i16-shared-edge-miss.md`, `adr-0003-slope-limit.md`, `adr-0005-sector-coverage-and-metric.md`, and the CourseBuilder half of `adr-0004-s4-fork-lane.md`. Story 042 AC2 (Castle through the pipeline, Course Data AC1) waits on this story.
**Roadmap step**: `architecture.md` Phase A Sequencing step 5 (roadmap item 024: Blender track pipeline), closing step 6's Castle import (roadmap item 025). Epic story numbers are not roadmap item numbers.

**ADR Governing Implementation**: ADR-0005: Blender Track Pipeline (Accepted); ADR-0004: Course Data Format (Accepted); ADR-0003: Kart Physics Model (Accepted)
**ADR Decision Summary**:
- ADR-0005: Editor-time import: a headless Blender exporter writes one `.glb` with `kk_*` properties; a Godot `EditorScenePostImport` script validates it (I1-I18) and bakes a binary `TrackPackage`; any FAIL or NOT_ASSESSED refuses the file and names the reason. v3.4: I9 takes a mesh-scoped legacy waiver (`castle_circuit` / `walls_standard_wide` / 70.6 m); I16 takes the highest of five straight-down casts (`i16_cast_offset_m` 1 mm, +/-x and +/-z) and adds the slope clause (`ground_max_slope_deg`); new I18 bounds sector coverage and the course-distance metric (six `TrackImportLimits` fields); s3 Curves puts a route point on every POLY vertex; s6 adds the applied legacy waiver values, the core vehicle files and `collision_format_version` to the package contract.
- ADR-0004: CourseBuilder builds `CourseData` from `CourseAuthoring` plus a `CollisionQuery` and prints the s13 bake checks. v3.5: per-track legacy waivers live in one file, `assets/data/core/legacy_track_waivers.tres` (schema `LegacyTrackWaivers` in `src/pipeline/`, legacy ids and an allow-list only), first corner Castle 35.0 m and Dungeon 21.2 m, applied after `build_settings_from()`; fork lanes derived at load, with CourseBuilder's `lane_key_separation` FAIL and `fork_lanes` WARN and `CourseBuildSettings.lane_key_margin_m` 2.0 m (s13, s14).
- ADR-0003: v5 s5: the drivable limit is `TrackImportLimits.ground_max_slope_deg`, 26.5 deg, which must stay below the ray-reach bound (min over core vehicles of atan(`probe_lift` / (`max_speed` x `boost_speed_mult` x `SIM_DT`)), 40.5 deg today) and below acos(`wall_flat_normal_y`); a limits instance that breaks either is NOT ASSESSED under I2.

**ADR Version**: ADR-0005 v3.4 2026-12-10; ADR-0004 v3.5 2026-12-10; ADR-0003 v5 2026-12-10

**Engine**: Godot 4.8-beta3 | **Risk**: HIGH
**Engine Notes**: Every script the baker touches is `@tool` and loaded by `preload("res://...")` path, not `class_name` (ADR-0005 NV-7, v3.4: required, a clean clone fails without it); the new `LegacyTrackWaivers` script(s) join that set and `tools/ci/fresh_clone_import.sh` must still pass. 4.8: strings can no longer be comments; a script can no longer inherit its own inner classes (keep `LegacyTrackWaiver` in its own file). Ground casts go through the native `CollisionQuery` (Jolt 5.6.0, `intersect_ray_into`). Blender 5.3 for the exporter and the bootstrap. The wall mesh name must survive export and import (`gltf/naming_version=2`, ADR-0005 v3.3): verify it on the stripped scene before I9 reads it.

---

## Acceptance Criteria

*Each criterion cites its source (GDD AC id, ADR Validation Criteria, or `architecture.md`). Each has a failing-fixture case and a passing-fixture case (QA Test Cases).*

- [ ] **Waiver file and schema.** `LegacyTrackWaivers` (`@tool Resource`, `src/pipeline/`) with `entries: Array[LegacyTrackWaiver]` (`track_id`, `field`, `value`, `measured`, `reason`, `mesh`) loads from the one file `assets/data/core/legacy_track_waivers.tres`, which holds `castle_circuit` `first_corner_min_m` 35.0 (measured 35.015), `dungeon_depths` `first_corner_min_m` 21.2 (measured 21.223) and `castle_circuit` `wall_route_max_dist_m` 70.6 on mesh `walls_standard_wide` (measured 70.511). The import is refused, with a named line, for: an id outside `LEGACY_TRACK_IDS`; a field outside the allow-list code constant; a value that moves the rule the wrong way or is not `measured` rounded in the allowed direction to 0.1 m; an empty `reason`; a `mesh` on a field that is not per mesh. Only the values applied to the track being baked enter its `bake_key`, as the sorted `field=value` pairs in one text; a track with no entry keeps its `bake_key` (ADR-0004 s14 v3.5; ADR-0005 s6 v3.4).
- [ ] **First-corner waiver.** The pipeline applies a track's `first_corner_min_m` waiver after `build_settings_from()`, so CourseBuilder still sees one `CourseBuildSettings`; the shipped default stays 60 m for every other track (ADR-0004 s14 v3.5).
- [ ] **I9 mesh-scoped waiver.** I9 raises `wall_route_max_dist_m` only for the wall triangles of the named mesh of the named legacy track; every other wall of that track and every authored track stays at 30 m. The Castle blend source puts the wall triangles the importer's I9 predicate FAILs at 30 m (1 502 on the generator bake) plus the D11 `mesh.slope` drop face in their own wall mesh `walls_standard_wide` (same `wall_standard` material and wall attribute): 1 503 triangles, exactly the set the importer's I9 FAILs at 30 m with the waiver off on the committed `.glb` (`tests/integration/pipeline/castle_i9_wide_mesh_test.gd`). Story 042's 1 511 counted 9 more walls on a `.glb` whose exporter re-sampled the routes; with AC7's POLY exporter they have a front route sample at 29.77-29.95 m and stay in `walls_standard` (text corrected 2026-12-11, owner approved), and the package collision is unchanged triangle for triangle (`compare.collision_vs_generator` still "package + 82 Visual faces == generator bake") (ADR-0005 s5 I9 v3.4; story 042 D16).
- [ ] **I16 five casts.** Each I16 sample height is the highest hit of five straight-down casts: at the sample and `TrackImportLimits.i16_cast_offset_m` (1 mm) off in +x, -x, +z and -z, Godot axes; the FAIL line still names the route, sample and height (ADR-0005 s5 I16 v3.4).
- [ ] **Slope limit.** `TrackImportLimits.ground_max_slope_deg` 26.5 exists; I16 FAILs a ground triangle inside a drivable route corridor with `normal . up` < cos(`ground_max_slope_deg`) and a vertical extent above `max_step_up` unless it is on the wall layer (a short riser or kerb passes); the import is NOT ASSESSED under I2 when the value is at or above the ray-reach bound or acos(`wall_flat_normal_y`) (ADR-0003 s5 v5; ADR-0005 s5 I16 v3.4).
- [ ] **I18 sector coverage and metric.** `check_i18_sector_metric` runs after I15 (NOT_ASSESSED when I15 did not PASS) and samples `main` and every `branch` route, line and both road edges, every `sector_sample_step_m` (0.5), lifted `sector_sample_lift_m` (0.5). It FAILs (a) a sample outside every sector or more than `sector_outside_max_m` (0.5) outside its sector, (b) a `main` line ratio of `s` change to world distance, measured along the authored `CourseAuthoring` polyline with its corners kept, outside [`sector_metric_min` 0.9, `sector_metric_max` 1.1], (c) a grid pose more than `sector_outside_max_m` outside its baked sector; it WARNs a `main` road-edge ratio over `sector_edge_metric_warn` (1.7). Each FAIL names route, line, Blender position, sector and value; the PASS line prints the metric range and outside maximum; limits come from the six fields, no literals. A data test pins `sector_metric_max` and `sector_edge_metric_warn` x 2 x max reach of the shipped vehicles <= the contact window from `kart_physics.tres` (4.7 m) (ADR-0005 s5 I18 v3.4; ADR-0003 s7 v5).
- [ ] **POLY corners in the exporter.** `tools/blender/export_track.py` puts a route point on every vertex of a `POLY` spline and applies `curve_expand_spacing_m` between vertices; smooth Bezier and NURBS routes are unchanged; `test_track.glb` is re-exported and `tools/track_build.sh test_track` still PASSes (ADR-0005 s3 Curves v3.4).
- [ ] **Lane key separation.** CourseBuilder prints `lane_key_separation` FAIL when a key gate on a fork lane, moved back along its forward normal by `CourseBuildSettings.lane_key_margin_m` (2.0 m), still has outside <= 0 against an in-span sector of another lane of the same fork, and `fork_lanes` WARN for a fork with no merge before group 0; at import both reach the I15 lines (ADR-0004 s4 Lanes, s13, s14 v3.5).
- [ ] **Castle through the pipeline.** `tools/track_build.sh castle_circuit` on the re-bootstrapped `.blend` imports with no FAIL and no NOT_ASSESSED line, I8, I9, I15 (first corner and `lane_key_separation` included), I16 and I18 each PASS under the waivers, and the package loads through `TrackLoader` (Course Data AC1; story 042 AC2).
- [ ] **Legacy measurements.** Castle (importer) and Dungeon Depths (replica on the story-034 generator bake, as story 042 G7) are measured against I18 and `lane_key_separation`, and Castle's mesh `track_check` is re-run now that `ground_max_slope_deg` exists (story 035 `mesh.slope`); the figures are retained. An I18 waiver is used only if the measurement needs one (ADR-0005 s5 I18 "Legacy tracks").

---

## Implementation Notes

- Tripwire (coordinator, 2026-12-10): `tests/integration/pipeline/castle_bootstrap_test.gd` asserts that the three proposal files (first corner, I9, I16) still read `**Status:** Proposed`. The ADRs accepted them on 2026-12-10, but the proposal files were left unchanged so main stays green. When AC9 passes, set those three Status lines to Accepted and turn the AC2 test into the PASS test in the same commit.

- **Where the code lives** (from stories 035, 038-040, 042): `src/pipeline/track_checks_bake.gd` (`check_i9_wall_normals`, `check_i15_course`, `check_i16_climbable`, new `check_i18_sector_metric`), `src/pipeline/track_post_import.gd` (`key_texts`, the waiver load and apply), `src/pipeline/track_baker.gd` (`bake_key` inputs), `src/pipeline/track_import_limits.gd` (`validate`, `build_settings_from`, `_POSITIVE_FLOATS`) and `assets/data/core/track_import_limits.tres`; `src/core/course/course_builder.gd` and `course_build_settings.gd` (+ `assets/data/core/course_build_settings.tres`); `tools/track_build.sh`; `tools/track_check_mesh.gd` (reads `ground_max_slope_deg` when the field exists, story 035).
- **Config and schema.** The new fields (`i16_cast_offset_m`, `ground_max_slope_deg`, the six I18 fields, `lane_key_margin_m`) and the new `legacy_track_waivers.tres` are the changes the accepted amendments name. They are still config/schema changes under `CLAUDE.md`: confirm them with the coordinator before the first edit, and add each with a `##` doc comment (the proposals give the text). They change every track's `bake_key` once (`TrackImportLimits` and `CourseBuildSettings` are hashed whole); re-import `test_track`. No `BAKER_VERSION` bump: I18 and the new checks write nothing into the package. Bump `CourseBuilder.BUILDER_VERSION` only if builder output data changes (ADR-0005 s6 rule).
- **Waiver application.** One loader, shared by I9 and the first-corner apply; the allow-list is a code constant (`first_corner_min_m` lower only, rounded down; `wall_route_max_dist_m` raise only, rounded up, per mesh). A new allow-list row is an ADR amendment, never a code-only change. Story 034's oracle keeps its own `legacy_waivers` in `tools/parity/course_equivalence.json`; add a data test that its two values equal the `.tres` rows, and leave moving the oracle onto the shared file to story 034.
- **I9 mesh split (bootstrap side).** `tools/legacy_blend_source.gd` and `tools/blender/legacy_to_blend.py` (story 042 files, D11) gain the split: select the wide-opening triangles with the importer's own I9 predicate (call it, do not copy it), so the selection is the importer's 30 m FAIL set, not the replica's count (1 502 on the generator bake + the D11 drop face = 1 503; story 042 D16's 9 extra importer-only triangles at 30.009-30.242 m came from the old exporter's route re-sampling; corrected 2026-12-11, owner approved). Then rebuild `art_src/tracks/castle_circuit.blend`. Pin the count in `tests/unit/pipeline/legacy_blend_source_test.gd`. A renamed mesh cannot loosen I9: the waiver names the mesh and the track id is fixed.
- **I16 slope clause.** "Within the route corridor" uses the route's baked half widths; the vertical extent is the triangle's own. Story 039's `StepGround` stand-in query pattern serves the five-cast tests (`import_checks_i9_i16_test.gd`).
- **I18.** The core of `tools/track_sector_check.gd` moves into the check; the tool then calls the check and stays a diagnostic. Drop its heuristic corner restoration (`_restore_corners`, `_chamfer_pass`): ADR-0005 rejected it in favour of the authored polyline (POLY vertices). Import only: not part of track_check P4.
- **Legacy I18 waivers.** ADR-0005 I18 says the I18 allow-list rows (`sector_outside_max_m` raise only; `sector_metric_max` raise only, never above 1.74; `sector_metric_min` lower only, above 0) are added "by amendment only if the measurement needs them". So if Castle or Dungeon needs one: write the proposal for the allow-list row in `docs/architecture/proposals/`, record the measured value and the choice as an own call, and hold the Castle criterion until the coordinator accepts the row. Do not add the row in code first. A Blender-authored track never gets one; it adds gates.
- **Split with story 034 (fork lanes).** This story owns the CourseBuilder half only: the GDScript fork / merge / lane derivation the check needs, `lane_key_separation`, `fork_lanes`, `lane_key_margin_m` and their unit tests. Story 034 keeps the run-time half: the native lane derivation in `course_tables.cpp` `load_course`, step 2b re-assignment, its four native unit tests, the two intended integration failures, the story 033 bench fork case and AC2 equivalence. The derivation exists twice (GDScript builder, native load), so the expected fork / merge / lane tables of the shared fixtures go in one fixture file (`tests/unit/course/fork_lane_fixtures.gd`) that story 034's native tests also assert against. Do not touch `native/src/course/` here.
- **Lane risk** (fork-lane proposal, Consequences): a real-track key gate on a lane may FAIL `lane_key_separation`. Dungeon `lava_gap` is the first to measure. A Castle FAIL holds the Castle criterion and goes to the coordinator (a fix moves a gate on the extractor side within story 034's `gate_s` tolerance). A Dungeon FAIL is reported to story 061, not fixed here.
- **Retained-output tests.** As in story 042: the real-track chain takes minutes and needs Blender, so the Castle integration suite reads stamped retained outputs with the story 042 D13 `inputs=` hash, and the fixture cases run in process.
- **Story 042's suite.** `tests/integration/pipeline/castle_bootstrap_test.gd` asserts AC2's refusal and the proposals' status (story 042 D15). Its flip to PASS and AC2's close are story 042's (its Open line), using this story's run of record.

---

## Out of Scope

*Handled by neighbouring stories -- do not implement here:*

- Story 034: run-time fork lanes (native derivation at load, step 2b, AC2 equivalence, bench fork case).
- Story 042: closing AC2 and AC4's package half, flipping `castle_bootstrap_test.gd`.
- Story 061: the Dungeon Depths bootstrap and its import; this story measures Dungeon on the generator bake only.
- Story 070: the run-time `cast_ground` probe on shared deck edges.
- Already built, not repeated here: `TrackPackage.collision_format_version`, stored at bake and refused on mismatch by `TrackLoader` in every build (story 040 LP4, `track_package.gd`, `track_baker.gd`, `track_loader.gd` `package_problem`); the core `assets/data/core/vehicles/*.tres` in `bake_key`, keyed `vehicles/<file name>`, after the text inputs in name order, an empty folder NOT ASSESSED under I2 (story 039 D3, `track_baker.gd` `KEY_VEHICLE_PREFIX`, `track_post_import.gd` `key_texts`). The only new `bake_key` input is the applied legacy waiver text.
- The I3 route-kind agreement gap (proposals README note): a separate small story at the owner's call.

---

## Files

*Actual list (story 069 commits 5d8f5144..66766412; checked against each commit message).*

- `src/pipeline/legacy_track_waivers.gd`, `src/pipeline/legacy_track_waiver.gd` (+ `.uid`, new)
- `assets/data/core/legacy_track_waivers.tres` (new; I18 rows added by D9)
- `src/pipeline/track_import_limits.gd`, `assets/data/core/track_import_limits.tres` (nine new fields; the ninth, `sector_corner_turn_deg`, is the AC6 corner window, owner decision 2026-12-11, d621ef25)
- `src/pipeline/track_checks_bake.gd`, `src/pipeline/track_post_import.gd`, `src/pipeline/track_baker.gd`, `src/pipeline/track_loader.gd` (waiver key texts)
- `src/core/course/course_builder.gd`, `src/core/course/course_build_settings.gd`, `assets/data/core/course_build_settings.tres`
- `tools/blender/export_track.py` (`_resample_corners`), `assets/tracks/core/test_track/test_track.glb` (re-export), `tests/integration/pipeline/fixtures/*.glb` (re-made)
- `tools/legacy_blend_source.gd`, `tools/blender/legacy_to_blend.py`, `tools/legacy_blend_compare.gd`, `art_src/tracks/castle_circuit.blend`, `assets/tracks/core/castle_circuit/castle_circuit.glb`
- `tools/track_sector_check.gd` (calls the check; D13 import inputs and `--limits`)
- `tools/track_check_mesh.gd` (mesh.slope height test, slope_fail_runs)
- `tests/unit/pipeline/legacy_track_waivers_test.gd`, `tests/unit/pipeline/import_check_i18_test.gd`, `tests/unit/course/course_builder_lane_key_test.gd` (+ `.uid`, new); `tests/unit/pipeline/import_checks_i9_i16_test.gd`, `tests/unit/pipeline/legacy_blend_source_test.gd`, `tests/unit/pipeline/track_scene_fixtures.gd`, `tests/unit/course/course_builder_fixtures.gd`, `tests/integration/pipeline/exporter_round_trip_test.gd`, `tests/integration/pipeline/pipeline_pins_test.gd` (extended)
- `tests/unit/course/fork_lane_fixtures.gd` (read; created by story 034 in 7b78be2f)
- `tests/integration/pipeline/castle_import_rules_test.gd`, `tests/integration/pipeline/castle_i9_wide_mesh_test.gd` (+ `.uid`, new); `tests/integration/pipeline/castle_bootstrap_test.gd` (AC2 PASS form)
- `tests/integration/course/course_sector_coverage_test.gd` (rewritten, D13), `tests/integration/course/mesh_track_check_test.gd` (extended)
- `tests/integration/race/race_autopilot.gd` (castle_circuit profile), `tests/integration/race/castle_circuit_laps_test.gd` (+ `.uid`, new)
- `docs/architecture/proposals/adr-0005-i18-corner-metric.md`, `docs/architecture/proposals/adr-0004-s14-i18-legacy-rows.md` (new); three proposals set Accepted (dbbd9961)
- `src/pipeline/track_checks_bake.gd`, `tests/unit/pipeline/import_check_i18_test.gd`, `tests/integration/pipeline/pipeline_pins_test.gd` (AC6 corner window and its tests, d621ef25)
- `production/qa/evidence/core-rebuild-story-069/` (index: `README.md`); `production/qa/evidence/core-rebuild-story-042/run_of_record/`

## QA Test Cases

*Failing fixture / passing fixture per criterion; each new test proven by a named mutant.*

- **AC1 Waivers**: FAIL: an entry for `test_track`; field `sample_spacing_m`; `first_corner_min_m` 36.0 with measured 35.015 (wrong rounding); `wall_route_max_dist_m` 20.0 (lowers); empty `reason`; `mesh` on `first_corner_min_m`; each refuses with a line naming the entry. PASS: the shipped file loads; Castle's `bake_key` text holds its two applied pairs sorted; `test_track`'s `bake_key` is unchanged by the waiver file; a changed Castle value changes Castle's `bake_key` only; CRLF and LF give the same key.
- **AC2 First corner**: FAIL: a fixture track with its first corner at 30 m and no entry FAILs I15.first_corner at 60 m. PASS: Castle and Dungeon replicas build with their waivers; the settings CourseBuilder receives equal the shared ones but for that one field.
- **AC3 I9**: FAIL: a flipped wall in another mesh of the waived track still FAILs at 30 m; a wide wall on an unlisted track FAILs; a wide wall in a mesh not named FAILs. PASS: the same wall in `walls_standard_wide` on `castle_circuit` with its nearest front route sample 70.5 m away passes; at 70.7 m it FAILs. Blend source: 1 503 triangles in the split mesh (1 502 I9 + 1 drop face), equal to the unwaived 30 m I9 FAIL set of the committed `.glb` (`castle_i9_wide_mesh_test.gd`); collision triangle for triangle unchanged.
- **AC4 I16**: FAIL: a real 0.6 m ledge still FAILs with five casts. PASS: a stand-in query that misses only at the exact sample (reads a floor 5.8 m below) passes with five casts and FAILs with the offset set to 0.
- **AC5 Slope**: FAIL: a 30 deg ramp 1 m tall in the corridor; `ground_max_slope_deg` 41 (over the ray-reach bound) is NOT ASSESSED under I2. PASS: a 20 deg ramp; a 30 deg kerb 0.3 m tall; a 30 deg face on the wall layer; a 30 deg slope outside the corridor.
- **AC6 I18**: FAIL (b): a 4-gate stretched sector; (a): a road edge outside every sector; (c): a grid pose outside its sector; WARN: a tight turn's inner edge over 1.7. PASS: the densified course; a sharp 90 deg POLY corner measured along the authored line where the chord reads over 1.1; a branch longer than main does not FAIL the metric; NOT_ASSESSED when I15 failed. Data test: the bound with the shipped vehicles and `kart_physics.tres`.
- **AC7 POLY**: FAIL (before the change): a POLY square route has no point on a corner vertex. PASS: every POLY vertex is a route point and spacing holds between vertices; a Bezier route's points are unchanged.
- **AC8 Lanes**: FAIL: a fixture fork whose branch key gate overlaps the main lane's corridor within 2.0 m. PASS: the same gate 3 m further down the branch; WARN `fork_lanes` on a fork without a merge before group 0; the fixture lane tables match `fork_lane_fixtures.gd`.
- **AC9 Castle**: the run of record's RESULT PASS line, per-check PASS lines and the package load, read from stamped retained outputs.
- **AC10 Measurements**: retained Castle and Dungeon I18 and lane figures; the mesh `track_check` slope verdict on Castle.

---

## Test Evidence

**Story Type**: Integration
**Required evidence**: `tests/integration/pipeline/castle_import_rules_test.gd` -- must exist and pass, with the unit suites above; run outputs and reports retained in `production/qa/evidence/core-rebuild-story-069/`
**Index**: `production/qa/evidence/core-rebuild-story-069/README.md` (per-AC table, decisions D6-D13, gates, mutation, open risks, own calls)
**Tests**: `tests/integration/pipeline/castle_import_rules_test.gd`, `tests/integration/pipeline/castle_i9_wide_mesh_test.gd`, `tests/unit/pipeline/legacy_track_waivers_test.gd`, `tests/unit/pipeline/import_checks_i9_i16_test.gd`, `tests/unit/pipeline/import_check_i18_test.gd`, `tests/unit/pipeline/legacy_blend_source_test.gd`, `tests/unit/course/course_builder_lane_key_test.gd`, `tests/integration/pipeline/exporter_round_trip_test.gd`, `tests/integration/pipeline/castle_bootstrap_test.gd`, `tests/integration/course/course_sector_coverage_test.gd`, `tests/integration/course/mesh_track_check_test.gd`, `tests/integration/race/castle_circuit_laps_test.gd`
**Status**: [x] Created (gates at 66766412: unit 1629/0, integration suites green, regression 8/11 attributed; item_net re-run PASS twice; 24 mutants, 24 killed; AC6 corner window (d621ef25): I18 suite 15/15, unit 1642/1642, integration pipeline 155/155, course 55/55, race 48 run 6 skipped 0 fail, 3 more mutants killed; README `production/qa/evidence/core-rebuild-story-069/README.md`)

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-039-post-import-checks-i9-i16-and-bake.md`, `production/epics/core-rebuild/story-040-track-loader-and-build-script.md`, `production/epics/core-rebuild/story-042-castle-blend-bootstrap.md` (its blend-source tools and `.blend`); coordination with `production/epics/core-rebuild/story-034-generator-course-equivalence.md` (fork-lane split above)
- Unlocks: story 042 AC2 (and through it `story-050-castle-race-clock-registry-tick.md` and `story-061-dungeon-blend-bootstrap.md`); `production/epics/core-rebuild/story-070-runtime-ground-probe-shared-edges.md` (the Castle package)

## Completion Notes
**Completed**: 2026-12-11
**Criteria**: all passing (AC3 text corrected to 1 503 with owner approval; AC6 sharp corner by owner decision, ADR-0005 v3.6, `sector_corner_turn_deg` 45)
**Deviations**: advisory, logged as TD-036 to TD-041: edge samples over no ground counted but never warned (LP round 1 finding 4); turns of 45-60 deg still FAIL with the corner window (ADR-0005 note 0099dd13); reviewers' test suggestions (exact-45 boundary, 45-60 characterization assert, metric FAIL line naming the corner, branch longer than main, Blender position in metric and grid FAIL lines, skipped-step count pin); driving off Castle's 9.62 m drop edge is untested; Castle gates to widen in the .blend so the 10.5 m `sector_outside_max_m` row can go; the 9e5fb821 commit carries a no-content `.blend` re-save
**Test Evidence**: the tests listed under Test Evidence; `production/qa/evidence/core-rebuild-story-069/` (README, `review_fixes/`, `ac6_corner/`, `lp_round2/`, `gates/`); stamp `stamp.txt` (41 files)
**Reviewed by**: lead-programmer (LP-CODE-REVIEW round 1 CONCERNS fixed; round 2 CONCERNS low, items 1-2 fixed in 4817bcf0 by owner choice), qa-lead (QL-TEST-COVERAGE round 1 GAPS fixed; round 2 ADEQUATE)

## Calls beyond the design
- D9: legacy rows `sector_outside_max_m` Castle 10.5 m, Dungeon 5.1 m (measured, rounded up; new tracks 0.5 m); at forks the I18 metric reads `main`'s own lane (`src/pipeline/track_checks_bake.gd`, `assets/data/core/legacy_track_waivers.tres`) · kept 2026-12-11
- D10: a steep ground face no taller than `probe_lift` (0.5 m) is a climbable kerb; taller must be a wall (I16 / mesh.slope height test) · kept 2026-12-11
- D11: Castle's 9.62 m drop face at main 767 goes into `walls_standard_wide` (`tools/legacy_blend_source.gd`) · kept 2026-12-11
- D12: I18 coverage tests road-edge samples only where a cast lands on road ground; others are counted (`track_checks_bake.gd`) · kept 2026-12-11
- D13: `tools/track_sector_check.gd` runs I18 with the import's inputs and `--limits` · kept 2026-12-11
- Sharp-corner window: `sector_corner_turn_deg` 45 (largest measured passing turn), radius one road half width (larger side) at the nearest baked sample, a step skipped when either sample is in a window (`track_checks_bake.gd`, `track_import_limits.tres`) · kept 2026-12-11
- POLY exporter: round(length / spacing) points per segment, at least one, Bezier and NURBS untouched (`tools/blender/export_track.py`) · kept 2026-12-11
- Castle laps test tolerates a 0.001 m drop for the float32 progress buffer (`tests/integration/race/castle_circuit_laps_test.gd`) · kept 2026-12-11
- Castle mesh.slope (frozen generator bake) kept as a tripwire test; `regression.sh` not loosened (`tests/integration/course/mesh_track_check_test.gd`) · kept 2026-12-11
- The waiver text enters `bake_key` only when non-empty, so `test_track`'s key is unchanged (`src/pipeline/track_baker.gd`) · kept 2026-12-11
- The other successor calls listed in `production/qa/evidence/core-rebuild-story-069/README.md` "Own calls" · kept 2026-12-11
