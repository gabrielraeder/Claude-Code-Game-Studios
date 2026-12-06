# Story 039: Post-import checks I9-I16 and TrackPackage bake

> **Epic**: Core Rebuild (Phase A)
> **Status**: Complete
> **Layer**: Core
> **Type**: Logic
> **Estimate**: M
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-05

## Context

**GDD**: none for the pipeline itself (ADR-0005 is the spec); `design/gdd/track-collision-and-surfaces.md` (§8 Acceptance Criteria) for the import refusals
**Requirement**: ADR-0005 Validation Criteria (I9-I16, bake determinism); Track Collision AC-19; ADR-0005 checks I9 Wall normals, I10 Required empties, I11 Probe, I12 Triangle budget, I13 Movers, I14 No collision nodes, I15 Course, I16 Climbable
**Roadmap step**: `architecture.md` Phase A Sequencing step 5 (roadmap item 024: Blender track pipeline end to end). Epic story numbers are not roadmap item numbers.

**ADR Governing Implementation**: ADR-0005: Blender Track Pipeline (Accepted); ADR-0002: Collision Backend and Surface Attributes (Accepted); ADR-0004: Course Data Format (Accepted)
**ADR Decision Summary**:
- ADR-0005: Editor-time import: a headless Blender exporter (`tools/blender/export_track.py`) writes one `.glb` with `kk_*` custom properties; a Godot `EditorScenePostImport` script (`import_script/path`, also run headless with `--import`) validates it (I1-I16) and bakes a binary `TrackPackage` (`.res`); any failed check refuses the file and names the reason. Runtime `GLTFDocument` is kept only as a future front end for user tracks.
- ADR-0002: Jolt, used only through `PhysicsServer3D`: a RefCounted `CollisionQuery` owns a private space and server-created shapes and bodies, freed in a fixed order; ground is one concave shape whose surface id comes from the triangle `face_index`; walls are one body with one shape per wall attribute on their own layer; queries use the 4.8 non-allocating `_into` methods; moving colliders are evaluated analytically from keyframed pose curves. Budget: collision <= 0.3 ms p95 per tick for 12 karts (spike: 0.06 ms median).
- ADR-0004: A binary `CourseData` `.res` (checkpoint gates with group ids and next links plus key groups for laps, routes with baked per-sample and span tables, item-box, respawn and 12 grid poses, oriented `areas`) is built by a `@tool` `CourseBuilder` in `src/core/course/` from a neutral `CourseAuthoring` plus a `CollisionQuery`; per-kart `CourseProgress` runs a sector cursor in O(1) amortised time and handles junctions, shortcuts, wrong-way driving and off-course flight; bots read only routes and tables, never `CollisionQuery`; mirror swaps every left/right field.

**ADR Version**: ADR-0005 2026-11-22; ADR-0002 2026-11-22; ADR-0004 2026-11-22

**Engine**: Godot 4.8-beta3 | **Risk**: HIGH
**Engine Notes**: Open NVs closed in the pipeline stories: NV-1 (keep `art_src/.gdignore` as the real guard), NV-10, NV-15 (fresh-clone first import), NV-16 (verified; re-run). Every script the baker touches is `@tool` and loaded by `preload` path. Blender 5.3 on the platform layer. Jolt 5.6.0 in 4.8. Unit tests are valid only once the main project pins Jolt. `face_index` needs the project setting the load check tests for. Use the 4.8 `_into` query methods (non-allocating); no Dictionary query forms in per-tick code. Probe evidence: `prototypes/collision-spike/out/probe_adr2.txt`.

---

## Acceptance Criteria

*Each criterion cites its source (GDD AC id, ADR Validation Criteria, or `architecture.md`).*

- [x] **Watched failing.** Each of I9-I16 fails on a broken fixture and passes on the fixed one: a flipped wall; a missing grid slot; a probe over grass; over 160,000 triangles; a duplicate mover id; a `CollisionShape3D` node; a `CourseBuilder` FAIL; a 0.6 m ground ledge on a route (ADR-0005 Validation Criteria).
- [x] **Import refusals.** A vertex at x = 2000.5, an unknown `surf_lava2`, a wall facing away from every route, a 0.6 m ground ledge on a route and 160,001 triangles each refuse the file with the matching I4 / I5 / I9 / I16 / I12 line (Track Collision AC-19).
- [x] **Deterministic bake.** Baking twice gives identical arrays, and a shuffled node order gives identical arrays (ADR-0005 Validation Criteria).
- [x] **Package.** The baked `TrackPackage` `.res` holds `TrackCollisionData`, `CourseData` and the visual scene (an `ext_resource` to the `.glb`, NV-10), plus `source_glb`, `source_sha256` and a `bake_key` that hashes LF-normalised text inputs; it has no theme field (the theme comes from the `TrackDef` catalog, ADR-0005 section 6).
  Original AC (amended 2026-12-05 by the coordinator under owner delegation, for owner review): "The baked `TrackPackage` `.res` holds `TrackCollisionData`, `CourseData`, the visual scene and the theme, plus `source_sha256` and a `bake_key` that hashes LF-normalised text inputs (ADR-0005; commit 0b12cc5)."

---

## Implementation Notes

- I9 runs after the `CourseAuthoring` parse; I15 calls `CourseBuilder.build` (ADR-0004 §14).
- I16 enforces ADR-0003's step-up rule (`max_step_up` = `probe_lift`, 0.5 m).
- (d) Provisional numbers from story 036 must be confirmed or tuned here, with the reason recorded: those this story's checks use (`wall_route_max_dist_m`, `wall_route_max_dy_m`, `wall_flat_normal_y` for I9; `probe_max_drop_m` for I11; `visual_gap_max_m` for the mesh track_check) in `assets/data/core/track_import_limits.tres`.

- **From story 038 (review E1 and L4, 2026-12-05).**
  - **A refused first import leaves a dangling `.import`.** `_post_import` returns null, the importer returns
    OK and writes `<file>.glb.import` pointing at a `.scn` that does not exist.
  - **A plain `--import` does not re-run the checks.** A later run does nothing until the source or its
    options change. Story 038's evidence shows both: `fixture_import/` in its evidence folder.
  - **`tools/track_build.sh` must force the reimport.** Delete the track's `.godot/imported/<name>-<md5>.md5`
    and `.godot/editor/filesystem_cache10` (ADR-0005 section 4).
  - **`tools/track_build.sh` and CI read the result in one fixed way.** They read only an anchored
    `^TRACK_IMPORT RESULT` line, and exactly one per track. A missing line, or more than one, is a failure.
    Story 038 escapes control characters in every message, so scene text cannot print a second RESULT line.
  - **Stale packages.** On every refusal, this story also deletes the stale `*.track.res` (ADR-0005
    section 4). It needs an acceptance test: a refusal after a good import leaves no package.

### Story 039 implementation record (2026-12-05; open: gates run, not closed)

Code: 63530884 (checks I9-I16, baker, package, post-import) and a29edb1b (NV-10 visual scene, vehicle
`bake_key` inputs). Decisions D1-D6 were taken by the coordinator for the owner (owner away) and are applied here.

**(a) NV-10 (D1, owner decision 2026-12-04): built, and it holds.** `TrackPackage.visual_scene` is a
`PackedScene` whose path is the source `.glb` (`TrackPackage.visual_reference`, `Resource.set_path_cache`,
outside the resource cache). `ResourceSaver` writes it as an `ext_resource` to the `.glb` path, which resolves
through the `.glb.import` remap. `source_glb` stays as the ADR's string. Evidence, a real `--import` of a passing
track in a scratch project (`gates/fixture_import_v4/`, summary.txt):
- the package lists `res://tracks/test_track/test_track.glb` (uid and path) as a dependency; the `.glb`'s
  imported scene lists nothing, so the package is not a dependency of the `.glb`'s own import (deps.txt);
- no import cycle: a plain `--import` after the package exists does not reimport the track (phases 2 and 3p);
  a forced reimport works and prints exactly one RESULT line for it, PASS (phase 3, kit/expect.py);
- a selective export (`export_filter="resources"`, only the package listed) packs the package, the
  `.glb.import` remap and the imported `.scn` it names; `res://…/test_track.glb` resolves as a resource from
  the pack (pck_report.txt);
- stale package: replacing the passing `.glb` with a failing one and forcing the reimport leaves no package.

The passing track is the unit suites' good scene written as a `.glb` by `GLTFDocument` (node meta `extras`
becomes glTF extras), because no story 037 fixture passes (b).

**(b) The story 037 fixtures fail I15; the fixtures are wrong, not the checks.** asymmetric_track, far_vertex
and mover_track (and the wrong_folder copy) FAIL three CourseBuilder checks (ADR-0004, story 030/032 code):
- `respawn_progress`: `make_fixtures.py` puts respawn_0 at Blender (0, 5, 0), 5 m ahead of gate 0, so a
  respawn gains progress;
- `respawn_drop`: the road ring has no inner wall, so `main` has DROP / OPEN_EDGE spans, and one respawn serves
  gates up to 268 m away (max `respawn_drop_max_m` 40 m);
- `grid_spacing`: grid rows are 3.0 m apart in one lane; the owner rule (2026-12-04) needs 3.5 m along or
  2.2 m across.
No check was changed. The fixture run states the expectation per track (`kit/expect.py`): these three FAIL
lines and nothing else, failing_unknown_surface FAIL I5 with I11/I15/I16 NOT_ASSESSED, wrong_folder the same
three plus I2, test_track PASS. All held on the first and the forced import. Regenerating the fixtures
(`tools/blender/make_fixtures.py`: a respawn behind each gate, or walls on both edges; grid rows 3.5 m apart)
needs Blender and changes story 037's evidence. Proposed as a follow-up for the owner; not done here.

**(c) Theme (D2): ADR-0005 section 6 wins.** No theme field; the theme comes from the TrackDef catalog. The
Package criterion's "and the theme" conflicts with the ADR. Advisory deviation. Proposed AC text: "The baked
`TrackPackage` `.res` holds `TrackCollisionData`, `CourseData` and the visual scene (an `ext_resource` to the
`.glb`, NV-10), plus `source_glb`, `source_sha256` and a `bake_key` that hashes LF-normalised text inputs; it has
no theme field (the theme comes from the `TrackDef` catalog, ADR-0005 section 6)."

**(d) `bake_key` and the vehicles (D3).** 63530884 did not hash them. `bake_key` now also hashes every
`assets/data/core/vehicles/*.tres` by file name (`vehicles/<file>`, sorted, LF-normalised, after the ADR's
text inputs); a missing one is NOT_ASSESSED under I2. Proposed ADR-0005 section 6 list addition, for the owner
(the ADR was not edited): "… the `CourseBuildSettings` instance, **the core `VehicleStats` instances
(`assets/data/core/vehicles/*.tres`, by file name; I16's `max_step_up` and CourseBuilder read them)**,
`CourseBuilder.BUILDER_VERSION`, …".

**(e) I16 slope (D5): not checked; open for the owner.** No data field or ADR holds a ground slope limit.
Proposed ADR-0003 question: "What is the steepest ground slope a kart may drive (degrees, or normal.y), and
where does it live (`VehicleStats` or `TrackImportLimits`)? ADR-0005 I16 needs it to refuse ground steeper than
it on a drivable route."

**(f) F1 (D6).** The dangling `.import` after a refused first import is story 040's; a note is in its
Implementation Notes. **(g) D4:** the `core_greps.sh` exception for `m.key_pos = pos` in
`track_checks_bake.gd` is accepted.

**(h) Provisional numbers.** Unchanged: `wall_route_max_dist_m` 30, `wall_route_max_dy_m` 5,
`wall_flat_normal_y` 0.5 (I9) and `probe_max_drop_m` 2 (I11). Against the real imports: the story 037 walls
pass I9 at 4 m from the route and vertical; the probe stands 0.5 m above the road; test_track passes with the
unit fixture's 92 m wall ring. `visual_gap_max_m` has no data yet (story 023's check). No value change proposed.

**Calls beyond the design (story 039).** Previous agent (63530884), read from the code:
- I9 front face is Godot's `(c - a) x (b - a)`; degenerate wall triangles (normal length < `NORMAL_EPSILON`
  1e-12) are skipped; a track without wall triangles PASSes (`track_checks_bake.gd` `check_i9_wall_normals`, `_wall_triangle`)
- I9 samples every route densified at `CourseBuildSettings.sample_spacing_m`, authored points kept (`densify`, `route_samples`)
- I10 reads its counts from the schema's `count_min`/`count_max`; checkpoint `kk_index` and grid `kk_slot` must be 0..n-1 each once; `main` needs `MIN_MAIN_POINTS` = 3 contiguous points; a repeated `kk_mover_id` FAILs I10 and I13 (`check_i10_required`, `_contiguous`)
- I11 builds the query through `CollisionBootCheck.checked_query`, checks the face-index setting from the context's physics settings, and keeps the query only on a PASS for I15/I16 (`check_i11_probe`; `track_baker.gd` disposes it)
- I13: a capsule needs `kk_height >= 2 kk_radius`, the period must exceed the last key time, the t = 0 key is compared within `mover_key_pos_tol_m` / `mover_key_rot_tol_deg`, the angle by `2 atan2(|v|, |w|)` (`_mover_problems`, `rotation_gap_deg`)
- I14 refuses subclasses too and checks the root; it is never NOT_ASSESSED (`check_i14_no_collision_nodes`)
- I15 prints each builder line as `TRACK_IMPORT <verdict> I15.<id>`; I15 and I16 are NOT_ASSESSED when I5 or I11 did not pass (`check_i15_course`, `track_baker.gd` `bake`)
- I16: drivable = every route kind but `item`; ground heights from the builder's static cast at t = 0; samples without ground are left to CourseBuilder; `max_step_up` = the smallest `probe_lift` of the vehicles (`check_i16_climbable`, `max_step_up`)
- A missing `bake_key` input is a NOT_ASSESSED line of I2 (`track_baker.gd` `_key_inputs_problem`)
- Sub-resource ids `package`, `collision`, `course`, `course_route_<i>`, `mover_<i>` (ADR example `course/route_3`) (`track_baker.gd` `_package`)
- A failed `ResourceSaver.save` adds `FAIL Package` and turns RESULT into FAIL (`track_post_import.gd` `import_track`)
- The strip moves a removed node's children to its parent, keeping their transforms (`track_post_import.gd` `_remove_keeping_children`)
- `track_checks.gd` gained `summarize(results, order)` and a `LINES` result key so I15 prints its own lines; story 038's test now checks the refusal through `import_track`'s return (`import_checks_i1_i8_test.gd`)

This run (a29edb1b and the gates):
- The visual scene reference is an empty `PackedScene` with `set_path_cache(glb)`, made in the pure baker (`track_package.gd` `visual_reference`, `track_baker.gd` `_package`)
- Vehicle inputs are keyed `vehicles/<file name>`, hashed after `KEY_TEXTS` in name order; none at all is NOT_ASSESSED (`track_baker.gd` `KEY_VEHICLE_PREFIX`, `vehicle_key_names`, `_key_inputs_problem`; `track_post_import.gd` `key_texts`, `vehicle_files`)
- `BAKER_VERSION` stays 1: no package was ever shipped, and the new `bake_key` differs anyway (`track_baker.gd`)
- The NV-10 proof uses a GLTFDocument-written track, not a Blender export (`gates/scripts/make_pass_glb.gd.txt`)
- The story 037 fixture expectation is explicit in the gate script, not in a gdUnit test (`gates/scripts/expect.py`)

**Revise (2026-12-05; reviews LP CONCERNS, QL GAPS, engine check; decisions by the coordinator under owner
delegation).** Commits 3686a208 (fixtures) and 6c9caaa2 (code and tests).
- **D1 holds after the cache test.** A scene loaded and cached at the source path stays cached, as the same
  instance, after a package naming that path is baked, saved as text (its `ext_resource` line present) and
  freed (`test_visual_reference_leaves_a_cached_scene_cached`). `visual_scene` stays.
- **Story 037's fixtures regenerated; their fixture evidence is superseded by this run.**
  `tools/blender/make_fixtures.py` puts a respawn 15 m behind each gate and grid rows 4 m apart; re-exported
  with Blender 5.3 headless. A real `--import` (`revise_dev/fixture_import_dev1/`): asymmetric_track,
  far_vertex and mover_track PASS I1-I16 and bake a package, the first Blender-exported tracks to pass end to
  end; failing_unknown_surface fails only I5 (I11/I15/I16 NOT_ASSESSED), wrong_folder only I2. far_vertex is
  a passing fixture (`fixtures.json` `expect: pass`), not a failing one. tests/integration/pipeline 98/98.
  Record (b) above is superseded.
- **Engine verify.** Two forced reimports give byte-identical binary packages. The binary package's `.glb`
  dependency uid equals the `.glb.import` uid on every passing track. A text (`.tres`) save differs between
  two bakes only in the `ext_resource` ids (Godot gives each a random suffix per save); every `sub_resource`
  id, nested ones included, is derived (`test_two_bakes_saved_as_text_match_with_derived_sub_resource_ids`).
  A `.tres` written by a `-s` script carries no `uid=` on its `ext_resource` lines, so the uid was checked in
  the binary package, not by grepping text.
- **I16 is step-only, pending ADR-0003** (record (e), D5): the code comment says so.

Calls beyond the design (revise):
- I15 caps FAIL, NOT_ASSESSED and WARN builder lines at `MAX_LINES` each with "... and N more"; PASS lines
  (one per CourseBuilder check, a fixed number) are not capped, as `format_lines` caps only the ranked
  verdicts (`track_checks_bake.gd` `builder_lines`)
- The RESULT line has one format function, also used for the failed-save recount (`track_checks.gd`
  `result_line`, `track_post_import.gd` `import_track`)
- A route's kind is read from its first point; I3 requires `kk_route_kind` on every point but does not check
  that one route's points agree (`track_baker.gd` `_parse_routes`; a gap, not fixed here)
- The I16 boundary test uses a duck-typed stand-in query with exact heights (`StepGround`,
  `import_checks_i9_i16_test.gd`); the wall exemption uses a level wall-layer patch, which also fails I9
- Fixture respawns 15 m behind each gate (clear of mover_track's gate mover) and grid rows 4 m apart, lanes
  ±1.5 m (`tools/blender/make_fixtures.py` `RESPAWN_BEHIND_M`, `GRID_ROW_M`, `GRID_LANE_X`)

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 040: `TrackLoader`.

---

## Files

- `src/pipeline/track_checks_bake.gd` (new): checks I9-I16 as pure static functions, the mover conversion and route densify; `builder_lines()` (I15 lines and counts from one pass, capped at 20 per verdict)
- `src/pipeline/track_baker.gd` (new): runs I1-I16, parses CourseAuthoring and TrackCollisionData, builds the package; `bake_key` (ADR inputs plus the core VehicleStats files, D3)
- `src/pipeline/track_package.gd` (new): the `TrackPackage` resource, with `visual_scene` as an `ext_resource` to the `.glb` (NV-10, D1) and `visual_reference()`
- `src/pipeline/track_post_import.gd`: deletes the stale package first, bakes, saves, strips; `load_context`, `key_texts`, `vehicle_files`; a failed save recounts RESULT
- `src/pipeline/track_checks.gd`: `summarize(results, order)`, `result_line(counts)`, the `LINES` result key and `blender()`
- `tests/unit/pipeline/import_checks_i9_i16_test.gd` (new, 31 tests, with the story-067 native guard in `before()`), `tests/unit/pipeline/track_bake_test.gd` (new, 20 tests), `tests/unit/pipeline/track_scene_fixtures.gd` (new): the suites and the scenes built in code
- `tests/unit/pipeline/import_checks_i1_i8_test.gd`: the refusal test follows `import_track`'s return
- `tools/core_greps.sh`: the `m.key_pos = pos` exception in `track_checks_bake.gd` (D4)
- `tools/blender/make_fixtures.py`, `tests/integration/pipeline/fixtures/*.glb`, `fixtures.json`, `tests/integration/pipeline/exporter_round_trip_test.gd`: story 037's fixtures regenerated (respawns 15 m behind each gate, grid rows 4 m apart) so they pass I15
- `production/epics/core-rebuild/story-040-track-loader-and-build-script.md` (F1 note, D6), `story-041-fresh-clone-import-and-test-track.md` (integration guards note)
- `production/qa/evidence/core-rebuild-story-039/`: `dev/`, `gates/` (first gates, HEAD e16d5377), `revise_dev/` (revise dev runs), `gates_revise/` (every gate on HEAD d85061a3; `guard_fix/` the native-guard fix and the N03 kill)

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Logic
**Required evidence**: `tests/unit/pipeline/import_checks_i9_i16_test.gd`, `tests/unit/pipeline/track_bake_test.gd` — must exist and pass, with at least one test per acceptance criterion (`qa.level: full`)
**Status**: [x] Created and passing (2026-12-05, revise gates on HEAD d85061a3 + the guard fix; story not closed): `tests/unit/pipeline/import_checks_i9_i16_test.gd` (31 tests) and `tests/unit/pipeline/track_bake_test.gd` (20 tests); evidence in `production/qa/evidence/core-rebuild-story-039/gates_revise/`

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-038-post-import-checks-i1-i8.md`
- Unlocks: `production/epics/core-rebuild/story-040-track-loader-and-build-script.md`

## Completion Notes
**Completed**: 2026-12-05
**Criteria**: 4/4 passing (none deferred; Package checked against the amended text)
**Deviations**: ADVISORY: (1) The Package criterion was amended (d85061a3) to ADR-0005 section 6: no theme field, the theme comes from the `TrackDef` catalog; the original text is kept in the criterion, for owner review. (2) I16 checks step height only; the slope clause has no number in any data field or ADR (D5, a proposed ADR-0003 question for the owner). (3) `bake_key` also hashes the core `VehicleStats` files (D3); the ADR-0005 section 6 list amendment is proposed, not made. (4) I3 does not check that one route's points agree on `kk_route_kind` (a gap, for the owner). (5) Story 037's fixtures were regenerated (respawns 15 m behind each gate, grid rows 4 m apart) and its fixture evidence is superseded by this story's revise gates. (6) The revise gates' regression ran before the native-guard fix; its only 2 failures (native_negative `classdb_fed_greps_on_the_real_tree_pass`, core_greps) were that rule. Re-run after the close on HEAD 106f28f2: RESULT PASS 10/10, trace compare vs golden PASS (`gates_revise/regression_after_close/regression.txt`). (7) F1 (dangling `.import` after a refused first import) handed to story 040 (D6). (8) Integration guards (no import cycle, stale package, a failing fixture writes no package) handed to story 041. (9) NV-10 is proven once with a GLTFDocument-written track (`gates/fixture_import_v4/`) and with the Blender fixtures in the revise gates (`gates_revise/fixture_import/`).
**Test Evidence**: `tests/unit/pipeline/import_checks_i9_i16_test.gd` (31 tests: `test_i9_flipped_wall_fails`, `test_i10_missing_grid_slot_fails`, `test_i11_probe_over_grass_fails`, `test_i12_budget_boundaries`, `test_i13_duplicate_mover_id_fails`, `test_i14_collision_shape_node_fails`, `test_i15_course_builder_fail_refuses_with_an_i15_line`, `test_i16_ledge_of_0_6_m_fails_and_0_4_m_passes`, `test_good_scene_passes_every_check_and_bakes`, `test_ac19_*` for I4/I5/I9/I16/I12); `tests/unit/pipeline/track_bake_test.gd` (20 tests: `test_bake_twice_gives_identical_arrays`, `test_shuffled_node_order_gives_identical_arrays`, `test_package_holds_collision_course_and_hashes`, `test_package_references_the_visual_scene_as_an_ext_resource`, `test_bake_key_ignores_crlf_line_endings`); `production/qa/evidence/core-rebuild-story-039/` (`gates/`: first gates, mutants M01-M24 24/24 killed; `gates_revise/README.md`: unit 1515/0, integration pipeline 98/98, fixture forced reimport EXPECT ALL OK with asymmetric_track, far_vertex, mover_track and test_track passing I1-I16, mutation N01-N14 all killed (N03 after the new assertion, `guard_fix/n03_mutant.txt`), regression 8/10 with trace compare vs golden PASS, the 2 failures the missing guard; `gates_revise/guard_fix/`: core_greps PASS, unit pipeline 140/140, track_bake 20/20)
**Reviewed by**: lead-programmer (LP-CODE-REVIEW, CONCERNS), qa-lead (QL-TEST-COVERAGE, GAPS), godot-gdscript-specialist (engine check, no defects, 2 verify items), 2026-12-05; all addressed in the revise 6c9caaa2, d85061a3 and 53e9feca, as decided by the coordinator under the owner's delegation

## Calls beyond the design
- D1 (coordinator): NV-10 built: `TrackPackage.visual_scene` is a `PackedScene` saved as an `ext_resource` to the source `.glb`; `source_glb` stays as the ADR's string; kept after the cache test (`track_package.gd`, `test_visual_reference_leaves_a_cached_scene_cached`) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- D2 (coordinator): ADR-0005 section 6 wins over the Package criterion: no theme field, the criterion amended with the original kept (`track_package.gd`, Acceptance Criteria) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- D3 (coordinator): `bake_key` also hashes every `assets/data/core/vehicles/*.tres`; the ADR-0005 section 6 list addition is proposed, not made (`track_baker.gd`, record (d)) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- D4 (coordinator): the `core_greps.sh` exception for `m.key_pos = pos` in `track_checks_bake.gd` is accepted (`tools/core_greps.sh`) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- D5 (coordinator): I16 checks step height only; the slope limit is left open as an ADR-0003 question (`track_checks_bake.gd` `check_i16_climbable`, record (e)) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- D6 (coordinator): F1, the dangling `.import` after a refused first import, is story 040's (`story-040-track-loader-and-build-script.md`, record (f)) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- I9 front face is Godot's `(c - a) x (b - a)`; degenerate wall triangles (normal length < `NORMAL_EPSILON` 1e-12) are skipped; a track without wall triangles PASSes (`track_checks_bake.gd` `check_i9_wall_normals`, `_wall_triangle`) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- I9 samples every route densified at `CourseBuildSettings.sample_spacing_m`, authored points kept (`track_checks_bake.gd` `densify`, `route_samples`) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- I10 reads its counts from the schema's `count_min`/`count_max`; checkpoint `kk_index` and grid `kk_slot` must be 0..n-1 each once; `main` needs `MIN_MAIN_POINTS` = 3 contiguous points; a repeated `kk_mover_id` FAILs I10 and I13 (`track_checks_bake.gd` `check_i10_required`, `_contiguous`) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- I11 builds the query through `CollisionBootCheck.checked_query`, checks the face-index setting from the context's physics settings, and keeps the query only on a PASS for I15/I16 (`track_checks_bake.gd` `check_i11_probe`; `track_baker.gd` disposes it) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- I13: a capsule needs `kk_height >= 2 kk_radius`, the period must exceed the last key time, the t = 0 key is compared within `mover_key_pos_tol_m` / `mover_key_rot_tol_deg`, the angle by `2 atan2(|v|, |w|)` (`track_checks_bake.gd` `_mover_problems`, `rotation_gap_deg`) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- I14 refuses subclasses too and checks the root; it is never NOT_ASSESSED (`track_checks_bake.gd` `check_i14_no_collision_nodes`) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- I15 prints each builder line as `TRACK_IMPORT <verdict> I15.<id>`; I15 and I16 are NOT_ASSESSED when I5 or I11 did not pass (`track_checks_bake.gd` `check_i15_course`, `track_baker.gd` `bake`) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- I16: drivable = every route kind but `item`; ground heights from the builder's static cast at t = 0; samples without ground are left to CourseBuilder; `max_step_up` = the smallest `probe_lift` of the vehicles (`track_checks_bake.gd` `check_i16_climbable`, `max_step_up`) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- A missing `bake_key` input is a NOT_ASSESSED line of I2 (`track_baker.gd` `_key_inputs_problem`) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- Sub-resource ids `package`, `collision`, `course`, `course_route_<i>`, `mover_<i>` (ADR example `course/route_3`) (`track_baker.gd` `_package`) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- A failed `ResourceSaver.save` adds `FAIL Package` and turns RESULT into FAIL (`track_post_import.gd` `import_track`) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- The strip moves a removed node's children to its parent, keeping their transforms (`track_post_import.gd` `_remove_keeping_children`) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- `track_checks.gd` gained `summarize(results, order)` and a `LINES` result key so I15 prints its own lines; story 038's test checks the refusal through `import_track`'s return (`track_checks.gd`, `import_checks_i1_i8_test.gd`) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- The visual scene reference is an empty `PackedScene` with `set_path_cache(glb)`, made in the pure baker (`track_package.gd` `visual_reference`, `track_baker.gd` `_package`) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- Vehicle inputs are keyed `vehicles/<file name>`, hashed after `KEY_TEXTS` in name order; none at all is NOT_ASSESSED (`track_baker.gd` `KEY_VEHICLE_PREFIX`, `vehicle_key_names`, `_key_inputs_problem`; `track_post_import.gd` `key_texts`, `vehicle_files`) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- `BAKER_VERSION` stays 1: no package was ever shipped, and the new `bake_key` differs anyway (`track_baker.gd`) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- The NV-10 proof uses a GLTFDocument-written track, not a Blender export (`gates/scripts/make_pass_glb.gd.txt`) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- The story 037 fixture expectation is explicit in the gate script, not in a gdUnit test (`gates/scripts/expect.py`) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- I15 caps FAIL, NOT_ASSESSED and WARN builder lines at `MAX_LINES` each with "... and N more"; PASS lines (one per CourseBuilder check) are not capped (`track_checks_bake.gd` `builder_lines`, `test_i15_caps_builder_lines_at_20_per_verdict_and_counts_them_all`) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- The RESULT line has one format function, also used for the failed-save recount (`track_checks.gd` `result_line`, `track_post_import.gd` `import_track`) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- A route's kind is read from its first point; I3 requires `kk_route_kind` on every point but does not check that one route's points agree (`track_baker.gd` `_parse_routes`; a gap, not fixed) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- The I16 boundary test uses a duck-typed stand-in query with exact heights; the wall exemption uses a level wall-layer patch, which also fails I9 (`import_checks_i9_i16_test.gd` `StepGround`, `test_i16_rise_made_of_wall_faces_passes`) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
- Fixture respawns 15 m behind each gate (clear of mover_track's gate mover) and grid rows 4 m apart, lanes ±1.5 m (`tools/blender/make_fixtures.py` `RESPAWN_BEHIND_M`, `GRID_ROW_M`, `GRID_LANE_X`) · kept 2026-12-05 (Claude, under owner delegation; for owner review)
