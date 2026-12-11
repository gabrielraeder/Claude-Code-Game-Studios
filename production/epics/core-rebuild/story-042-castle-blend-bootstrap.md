# Story 042: Castle Circuit .blend bootstrap (legacy consumer 2)

> **Epic**: Core Rebuild (Phase A)
> **Status**: Complete
> **Layer**: Core
> **Type**: Integration
> **Estimate**: M
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-11

## Context

**GDD**: `design/gdd/course-data.md` (§8 Acceptance Criteria); `design/gdd/track-collision-and-surfaces.md` (§8 Acceptance Criteria)
**Requirement**: ADR-0004 §15 (consumer 2); ADR-0005 Migration Plan (Legacy tracks); Course Data AC1
**Roadmap step**: `architecture.md` Phase A Sequencing step 6 (roadmap item 025: Castle Circuit rebuilt). Epic story numbers are not roadmap item numbers.

**ADR Governing Implementation**: ADR-0005: Blender Track Pipeline (Accepted); ADR-0004: Course Data Format (Accepted)
**ADR Decision Summary**:
- ADR-0005: Editor-time import: a headless Blender exporter (`tools/blender/export_track.py`) writes one `.glb` with `kk_*` custom properties; a Godot `EditorScenePostImport` script (`import_script/path`, also run headless with `--import`) validates it (I1-I16) and bakes a binary `TrackPackage` (`.res`); any failed check refuses the file and names the reason. Runtime `GLTFDocument` is kept only as a future front end for user tracks.
- ADR-0004: A binary `CourseData` `.res` (checkpoint gates with group ids and next links plus key groups for laps, routes with baked per-sample and span tables, item-box, respawn and 12 grid poses, oriented `areas`) is built by a `@tool` `CourseBuilder` in `src/core/course/` from a neutral `CourseAuthoring` plus a `CollisionQuery`; per-kart `CourseProgress` runs a sector cursor in O(1) amortised time and handles junctions, shortcuts, wrong-way driving and off-course flight; bots read only routes and tables, never `CollisionQuery`; mirror swaps every left/right field.

**ADR Version**: ADR-0005 2026-11-22; ADR-0004 2026-11-22

**Engine**: Godot 4.8-beta3 | **Risk**: HIGH
**Engine Notes**: Open NVs closed in the pipeline stories: NV-1 (keep `art_src/.gdignore` as the real guard), NV-10, NV-15 (fresh-clone first import), NV-16 (verified; re-run). Every script the baker touches is `@tool` and loaded by `preload` path. Blender 5.3 on the platform layer. The `.res` round trip and cache identity are VERIFIED by probe (`prototypes/collision-spike/out/probe_adr45_*`). Scripts the baker touches are `@tool` and loaded by `preload("res://...")` path, not `class_name` (ADR-0005 NV-7).

---

## Acceptance Criteria

*Each criterion cites its source (GDD AC id, ADR Validation Criteria, or `architecture.md`).*

- [x] **Bootstrap.** `tools/blender/legacy_to_blend.py` builds `art_src/tracks/castle_circuit.blend` from the extractor JSON: ground with surface materials, walls with `wall_<name>` materials, movers, checkpoint, respawn, grid and item-box empties, and routes as curves (ADR-0004 §15).
- [x] **Through the pipeline.** `tools/track_build.sh castle_circuit` imports it with no FAIL and no NOT_ASSESSED line, and the package loads (Course Data AC1).
- [x] **Matches the generator course.** Gate positions, route samples and surface ids match the story-034 generator course within that story's tolerance, and the mesh `track_check` passes on the imported package (story 035). *(Owner decision 2026-12-11: on the package, not the frozen generator bake, where `mesh.slope` FAILs at main sample 767 on purpose as the regression tripwire, story 069 D11.)*
- [x] **Boundary.** The `.blend` and package carry no `src/legacy` reference; the script is listed for retirement at A3 (story 065).

---

## Implementation Notes

- Do not start until the owner approves the ADR-0001 §9 amendment (ADR-0004 §15).
- From here on Castle Circuit ships only through the Blender pipeline (ADR-0005).
- From story 037 (owner decision 2026-12-05): the exporter's `--auto-gates <N>` option (ADR-0005 §3: a generated checkpoint gate every N metres along `main`, an authored gate in the same stretch overriding it; key groups never generated) was not built in story 037 and is deferred to this story, the first to need gates on a real track. Build it in `tools/blender/export_track.py` with tests if the bootstrap uses generated gates; otherwise record why the authored gates suffice.

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 061: Dungeon Depths bootstrap.
- Story 052: re-authoring hazards beyond what the JSON carries.

---

## Files

*Changed by this story (2026-12-06, revise included; unblock 2026-12-11).*

- `tools/legacy_blend_source.gd` (+ `.uid`, new): extractor JSON to the blend-source JSON through the story-034 generator-course path; also saves the generator CourseData and TrackCollisionData
- `tools/blender/legacy_to_blend.py` (new): blend source to `art_src/tracks/castle_circuit.blend`; the SAVED line prints the `.blend` sha256
- `tools/legacy_blend_compare.gd` (+ `.uid`, new): the exported `.glb` against the generator course, the generator collision and the blend source (AC3); orientation, mover and route attributes; `inputs` stamp. Unblock 2026-12-11: `--settings=accepted` (the accepted legacy waivers applied as the import applies them; the package loaded through `TrackLoader` unmirrored and mirrored, its course compared, the mesh checks run on it); the D9 `mesh.slope` NOT_ASSESSED tolerance removed; `finish` public. Review fixes 2026-12-11: stamp `package=`; `INPUT_GLOBS` gains `legacy_track_waivers.tres` and `tools/track_check_mesh.gd`
- `tools/blender/legacy_blend_audit.py` (new): `.blend` inventory and `src/legacy` boundary scan (AC1, AC4). Unblock 2026-12-11: scans the package (`boundary.package`), stamp `package=`. Review fixes 2026-12-11: `--package=PATH` scans another package file (the negative controls)
- `tools/core_greps.sh`: `legacy_paths` gains the story-042 tool names
- `art_src/tracks/castle_circuit.blend` (new; flat path, decision D4)
- `assets/tracks/core/castle_circuit/castle_circuit.glb`, `castle_circuit.glb.import` (new)
- `tests/integration/pipeline/castle_bootstrap_test.gd` (+ `.uid`, new)
- `tests/unit/pipeline/legacy_blend_source_test.gd` (+ `.uid`, new, revise)
- `docs/architecture/proposals/adr-0004-per-track-first-corner.md`, `adr-0005-i9-wall-route-distance.md`, `adr-0005-i16-shared-edge-miss.md` (new), `docs/architecture/proposals/README.md` (index lines; ADR drift note)
- `production/epics/core-rebuild/story-065-legacy-retirement.md` ("Retire at A3" list)
- `production/qa/evidence/core-rebuild-story-042/` (run of record, gates, mutation, diagnosis; `revise/` for the revise; `unblocked/` for the 2026-12-11 gates and mutation; `run_of_record/run_of_record.sh` runs the accepted compare; `stamp.txt`). Review fixes 2026-12-11: `run_of_record.sh` runs the whole sequence in one run (the re-save export `resave_export.txt`, the restore of the `.blend` and removal of its `.blend1`, the planted package and non-RSRC negative controls `audit_planted.txt` / `audit_rscc.txt`, `run_info.txt` and `exit_codes.txt` written by the script); `unblocked/mutation/review/` (M8-M12) and `unblocked/review/` (gates)

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Integration
**Required evidence**: `tests/integration/pipeline/castle_bootstrap_test.gd` — must exist and pass; run outputs and reports retained in `production/qa/evidence/core-rebuild-story-042/`
**Status**: [x] Created, 11 tests, 11 passing at the unblock (2026-12-11): AC2 is the PASS test under the accepted rules plus the package load, AC3 reads the accepted compare on the imported package; mutants M1-M7 each killed (`production/qa/evidence/core-rebuild-story-042/unblocked/mutation/`); gates in `unblocked/`. Review fixes (2026-12-11): 11 tests, 11 passing on a single end-to-end run of record; AC1 asserts the export of the freshly saved `.blend` (`resave_export.txt`) is the committed `.glb`, AC4 sees the planted package and a non-RSRC package FAIL, the compare stamp carries `package=` and `inputs` covers the waivers and the mesh checks; mutants M8-M12 each killed (`unblocked/mutation/review/`); gates in `unblocked/review/` (parse, `bash -n`, python ast, pipeline 157/157); evidence README `production/qa/evidence/core-rebuild-story-042/README.md` section "Unblocked 2026-12-11"; review stamp `production/qa/evidence/core-rebuild-story-042/stamp.txt`

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-035-mesh-track-check.md`, `production/epics/core-rebuild/story-041-fresh-clone-import-and-test-track.md`; owner approval of the ADR-0001 §9 amendment (ADR-0004 §15)
- Unlocks: `production/epics/core-rebuild/story-050-castle-race-clock-registry-tick.md`, `production/epics/core-rebuild/story-061-dungeon-blend-bootstrap.md`

---

## Progress Notes (2026-12-06, story ends Blocked on AC2)

Evidence: `production/qa/evidence/core-rebuild-story-042/README.md`. Suite: `tests/integration/pipeline/castle_bootstrap_test.gd`.

**AC status.** AC1 met (audit inventory). AC2 **blocked**: `tools/track_build.sh castle_circuit` refuses the file on I9 (1511 lines), I15.first_corner and I16 only, each traced to frozen geometry against a rule, each with an ADR amendment proposal awaiting the owner; the AC2 test asserts that refusal and flips when a proposal is decided. AC3 met with the story-034 first-corner waiver (`tools/legacy_blend_compare.gd --settings=waived`; a measurement, no package). AC4 met for the `.blend`, the `.glb` and the `.glb.import`; the package part waits for AC2 (no package is built while the import refuses), and the tools are listed in story 065's "Retire at A3".

**Diagnoses of the refusal (none is a conversion fault).**
- I9: all `walls_standard`; every face has a route sample in front of it at 30-70.51 m, none within `wall_route_max_dist_m` 30 m (the frozen track's wide openings). Flipping would make them face away from their road (walls are one-sided at run time). Proposal `docs/architecture/proposals/adr-0005-i9-wall-route-distance.md`.
- I15.first_corner: gate 7 at s 35.014 m under the shipped 60 m; the pipeline has no per-track settings (one `course_build_settings.tres`); the story-034 waiver lives only in `tools/parity/course_equivalence.json`. Proposal `docs/architecture/proposals/adr-0004-per-track-first-corner.md`.
- I16: main sample 971 lies on a shared deck edge; the single straight-down cast misses the deck and reads the floor 5.83 m below, in the pipeline and the generator query alike; ±1 mm hits the deck. The kart's ground probes use the same single cast. Proposal `docs/architecture/proposals/adr-0005-i16-shared-edge-miss.md`.
- Compare item "main last sample 0.1458 m = lap_length -0.1458 m": explained. The exporter re-samples each route curve uniformly (`curve_expand_spacing_m` 1.0, `export_track.py` `_resample`), which cuts the 922-point main polyline's corners: closed length 1145.8748 -> 1145.7290 m, exactly -0.1458 m; the s deficit accumulates to the lap end. Within the 3.22 m tolerance.

**Decisions, each kept 2026-12-06 (Claude, under owner delegation; for owner review).**
- D3: the import keeps the shipped `first_corner_min_m` 60 m; the expected I15.first_corner FAIL is reported, not loosened.
- D4: flat source path `art_src/tracks/castle_circuit.blend` (ADR-0005 §1, `track_build.sh`, `make_test_track` use `art_src/tracks/<id>.blend`), not the Files list's `art_src/tracks/castle_circuit/castle_circuit.blend`.
- D5: no new settings field; first-corner proposal written; story ends Blocked.
- D6: the 82 exactly vertical `trick_ramp` ground faces (the one wedge's sides and lip) go to a Visual mesh `visual_trick_ramp_vertical_faces` (`tools/legacy_blend_source.gd`, `tools/blender/legacy_to_blend.py`). They are inert in the generator (down rays never hit vertical faces; the wall sweep sees the walls layer only). The collision is the generator's minus those 82 triangles (`compare.surfaces`: generator bake 60231 = 60149 + 82).
- D7: I9 faces and limit unchanged; proposal written.
- D8: I16 geometry and check unchanged; proposal written, with a recommended engine-programmer measurement story for the run-time probe.

**Other calls (own, for review).**
- Gates: the bootstrap uses the generator's 253 authored gates, so `export_track.py --auto-gates` was not built: the authored gates reproduce the generator course exactly (`compare.gates` origin 0.0000 m), and generated gates could only diverge from it.
- No item-box empties: the frozen Castle has none (blend source 0; the import WARNs I10).
- `tools/blender/legacy_blend_audit.py` (new): AC1 inventory and AC4 scan of the decompressed `.blend` (Blender 5 saves zstd), its ID names and string properties, the whole `.glb` and the `.glb.import`; a planted copy proves it can FAIL.
- `tools/core_greps.sh`: `legacy_paths` gains the story-042 tool names, so nothing under `src/` may load them either.
- The suite reads stamped retained outputs (story 035 precedent): the real-track chain takes minutes and needs Blender.

### Coordinator decisions D1-D2 (2026-12-06)

- D1: started with story 041 not Complete (it ran in parallel; now In Review) and story 034 Blocked (its defect is the native CourseProgress fork lane, not geometry); AC3 uses story 034's comparison tolerances. Accepted dependency risk, kept 2026-12-06 (Claude, under owner delegation; for owner review).
- D2: no `--auto-gates`: the 253 authored gates from the extractor reproduce the generator course exactly (origin difference 0.0000 m). Kept 2026-12-06 (Claude, under owner delegation; for owner review).
- Status set to Blocked by the coordinator; reviews (LP, QA, engine) follow.

### Revise (2026-12-06)

After the LP, QL and engine reviews (`LP1`-`LP11`, `G1`-`G8`, engine 1-7). Story stays **Blocked** on the three proposals. Where this section and the Progress Notes above differ, this section is current. Evidence: `production/qa/evidence/core-rebuild-story-042/revise/README.md`.

**Crack verdict (LP11):** not a crack. The deck under I16 sample 971 is welded (the two triangles share bit-identical vertices, in the package and the generator alike); the sample lies 35 µm inside one triangle, and the miss is an isolated float32 point (±1 float step hits; 4 of 1681 neighbouring points miss). The ground-derived CourseData there (up, half widths, clearances, edge flags, nearest respawn) is sound on both sides. `adr-0005-i16-shared-edge-miss.md` updated: the 1 mm becomes a proposed `TrackImportLimits.i16_cast_offset_m`, axes stated, run-time exposure (medium: war_bike centre probes, bots on the centre line) kept as an engine-programmer follow-up to raise now.

**Decisions, each kept 2026-12-06 (Claude, under owner delegation; for owner review).**
- D6 (revised, LP1): the 82 exactly vertical `trick_ramp` faces stay in Visual, but they are **not** inert in the generator for tilted casts: straight-down casts never hit them, while casts along a tilted `-up` (as `KartBody::cast_rays` does) beside the wedge hit them in the generator query and miss in the package query in 3 319 of 291 060 measured casts (tilt 15°: 319, 30°: 631, 45°: 967, 60°: 1 402; 0°: 0; `revise/diagnosis/tilt_run.txt`). So D6 is a **collision-content change** for a kart tilted beside the ramp, not only a pipeline detail. Alternatives for the owner: put the faces on the walls layer (the wall sweep then sees them: karts bump the ramp's sides, which the generator never did), or an ADR-0005 I8 exemption for exactly vertical ground (a fourth proposal; not written). A drive over the ramp against the legacy track is open until Castle runs from the package (story 050).
- D9 (LP3): AC3's "the mesh `track_check` passes" is met with `mesh.slope` NOT_ASSESSED tolerated (story 035 design, until `adr-0003-slope-limit.md` is decided), and the AC3 comparison passes only under the story-034 first-corner waiver (`--settings=waived`, a measurement; the shipped settings build no course). Recorded as a deviation; the AC text is unchanged.
- D10 (LP4): the tools' long methods (`build_source` about 100 lines, `compare_course` about 110, `compare_collision`, `run`, `legacy_to_blend.py` `build`) exceed the 40-line / complexity-10 standard; waived because the four tools and the suite retire at A3 (story 065 "Retire at A3"). The new compare code was added as small helpers (`compare_movers`, `compare_collision_vs_generator`, `basis_angle_deg`, `route_attr_difference`, `inputs_sha256`).
- D11 (LP8): `tools/blender/legacy_to_blend.py` reads the blend source written by `tools/legacy_blend_source.gd` (the story-034 generator-course path), not the extractor JSON that ADR-0004 §15 names, so the `.blend` reproduces the generator course. ADR drift noted in `docs/architecture/proposals/README.md` (the ADRs are not edited).
- D12 (G1, LP2, LP6): orientation and attributes are compared. Gate, respawn and grid bases by the largest column angle against `BASIS_ANGLE_LIMIT_DEG` 0.10° (a named tool epsilon; measured 0.0280° gates, 0.0198° respawns, 0.0000° grid); movers' shape, solid, sizes and key rotations against ADR-0005 I13's own `TrackImportLimits` limits (1 mm, 0.1°; measured 0.000602 m, 0.0560°); routes' branch_type, min_speed, min_boost, lane_count and lane offsets exactly. `_verdict_of` removed; literals named.
- D13 (G2, G6): every retained output's stamp carries `inputs=`, one LF-normalised sha256 over `src/pipeline/*.gd`, `src/pipeline/track_schema.json`, `src/core/course/*.gd`, `track_import_limits.tres`, `course_build_settings.tres`, `tools/blender/{common,export_track,track_schema,legacy_to_blend}.py`, `tools/legacy_blend_source.gd`, `tools/legacy_test_bake.gd`, `tools/parity/course_equivalence.json` and `tools/track_build.sh` (`legacy_blend_compare.gd` `INPUT_GLOBS`; the bash stamp computes the same). The SAVED line prints the `.blend`'s sha256. On CI or a fresh clone the gitignored `source`, `generator_course` and `generator_collision` stamps are reported and skipped (README).
- D14 (G3, LP5): `tools/legacy_blend_source.gd` saves the generator `TrackCollisionData`; `compare.collision_vs_generator` measures "package collision + the 82 Visual faces == generator bake" triangle for triangle (87 433 = 87 351 + 82). New unit suite `tests/unit/pipeline/legacy_blend_source_test.gd` (13 tests) on the pure `build_source`.
- D15 (G4, LP7): the AC3 test pins the run's own figures exactly (`MEASURED`); the proposal tests assert "not Proposed" and their message names the new status (Accepted: turn into the PASS test; anything else: the owner's new plan).
- D16 (G5, LP10): the I9 figures now come from the importer (max 70.511 m over all 1 511; the 9 importer-only triangles identified, all at 30.009-30.242 m; 950 of 1 511 would still FAIL flipped). The recommendation changed from a whole-track waiver (71 m) to a waiver scoped to one wall mesh (`walls_standard_wide`, 70.6 m), which keeps I9 at 30 m on Castle's other walls (41.4% power vs 21.5%); it needs a bootstrap mesh split after the decision.
- D17 (LP9): first-corner proposal completed: 60 m is the GDD's "12 karts sort themselves out" proposal; Castle's front row has 40.9 m to the first corner (3 of 6 rows inside 60 m), Dungeon's about 27.2 m (GDD grid rule, not measured); waivers permanent, removed only by the owner; one shared waiver schema for both proposals; only applied values hashed into `bake_key`; a playtest line recommended per track.
- D18 (mutation): the reversed-gate producer mutant (P5) dies in the CourseBuilder (no course), before `compare.gates`; a 2° gate mutant (P5b) proves the basis check itself.
- Engine review: 1 (flag origin commented), 2 (header sentence), 3 (integer divisions), 4 (`PackedFloat64Array` appends), 5 (`CollisionQuery` typed), 6 (renamed shadowing names) fixed; 7 no defect.
- G8: the evidence README cites the mutation control `revise/mutation/m0.txt` as the last pass on the restored files. Sample numbering: the I16 FAIL line names sample 972 (the rise from 971 to 972); the miss itself is at sample 971.

- G7 (Dungeon Depths replicas, `revise/diagnosis/dungeon_run.txt`, on the story-034 generator bake): I9 0 FAIL at 30 m (largest 26.965 m), I16 0 rises (one cast and five), first corner passes only at the 21.2 m waiver. One line added to each proposal. Replicas, not the importer (Dungeon cannot be bootstrapped until the blend source carries areas, story 061).

**Owner decision (2026-12-06):** D6 settled. The 82 exactly vertical `trick_ramp` faces stay visual-only, as built; the walls-layer and I8-exemption alternatives are dropped. No code change. The known difference stays recorded: tilted ground casts beside the wedge hit these faces in the generator and miss them in the package.

**Open.** D6's drive check (story 050). The engine-programmer measurement story for the `cast_ground` point miss (to be raised by the coordinator).

**Follow-up:** story 069 (pipeline: accepted import rules, unlocks AC2) / story 070 (run-time `cast_ground` measurement on shared deck edges), raised 2026-12-10.

### Unblocked (2026-12-11)

Evidence: `production/qa/evidence/core-rebuild-story-042/README.md` section "Unblocked 2026-12-11". Where this section and the notes above differ, this section is current.

**AC status.** AC1 met (audit inventory; the run's SAVED counts; its exported `.glb` byte-identical to the committed one). AC2 met: the import passes with no FAIL and no NOT_ASSESSED under the accepted rules, and the package loads through `TrackLoader` unmirrored and mirrored. AC3 met on the imported package (owner decision 2026-12-11): `compare_accepted.txt` RESULT PASS, the package's course matches the generator course with the same figures, and the mesh checks pass on the package both sides, `mesh.slope` included; D9's tolerance is gone. The frozen generator bake's own `track_check_mesh.gd` mesh.slope FAIL at main sample 767 stays as regression.sh's tripwire (story 069 D11). AC4 met: the audit scans the `.blend`, `.glb`, `.glb.import` and the package (no `src/legacy`).

**Owner decisions (2026-12-11).** AC1's test no longer compares the SAVED line's `.blend` sha256 with the committed `.blend`: Blender saves are not byte-deterministic. The run's re-saved `.blend` was restored with `git restore` (not committed); `art_src/tracks/castle_circuit.blend1` was deleted on the owner's yes (2026-12-11); since the review fixes, `run_of_record.sh` restores the `.blend` and removes that one backup file itself. AC3's "mesh `track_check` passes" means on the imported package.

**Other calls (own, for review).** See the evidence README section and the hand-off: `compare_waived.txt` kept as an observation; the AC1 `.glb` identity read from `resave_export.txt` (the export of the `.blend` the bootstrap just saved; review fix 2026-12-11, superseding the `track_build.txt` stamp reading); the AC3 test pins the package's gates, routes and poses figures per line.

## Completion Notes
**Completed**: 2026-12-11
**Criteria**: 4/4 passing (AC3 on the imported package, owner decision 2026-12-11)
**Deviations**: Advisory, logged as tech debt: TD-042 (AC1 `missing`/`none` vacuous pass), TD-043 (`run_of_record.sh` discards an uncommitted `.blend` edit; bash/GDScript `inputs` missing-file divergence), TD-044 (AC4 negative-control asserts). The frozen generator bake's `mesh.slope` FAIL at main 767 stays as regression.sh's tripwire (story 069 D11). `net_stress` failed once in the gates with the TD-014 ENet line and passed 3 of 3 on re-run (TD-014 updated).
**Test Evidence**: `tests/integration/pipeline/castle_bootstrap_test.gd` (11/11), `tests/unit/pipeline/legacy_blend_source_test.gd`; `production/qa/evidence/core-rebuild-story-042/` (README sections "Unblocked 2026-12-11" and "Review fixes 2026-12-11", `run_of_record/`, `unblocked/`, `stamp.txt`); mutants M1-M12 each killed
**Reviewed by**: lead-programmer (LP-CODE-REVIEW round 1 CONCERNS, four findings fixed; round 2 APPROVE), qa-lead (QL-TEST-COVERAGE round 1 GAPS on AC1, fixed; round 2 ADEQUATE)
**Run result**: N/A — a pipeline and evidence story: nothing changed in the game a player runs (the legacy game is still the main scene; the package is drivable only once story 063 switches the composition root)

## Calls beyond the design
- D2: the 253 authored gates come from the extractor, no `--auto-gates` · kept 2026-12-11
- D4: flat source path `art_src/tracks/castle_circuit.blend` · kept 2026-12-11
- D6: the 82 exactly vertical `trick_ramp` faces go to a Visual mesh, not ground collision (`tools/legacy_blend_source.gd`, `tools/blender/legacy_to_blend.py`) · kept 2026-12-11
- D10: the legacy tools' long methods are waived until their retirement at A3 (story 065) · kept 2026-12-11
- D11: `legacy_to_blend.py` reads the generator blend source, not the extractor JSON · kept 2026-12-11
- D12: gate, respawn and grid orientation compared against `BASIS_ANGLE_LIMIT_DEG` 0.10° · kept 2026-12-11
- D1, D3, D5, D7-D9, D13-D18 as recorded in the Progress Notes above · kept 2026-12-11
- WARN-only lines accepted in `compare_accepted.txt`: `package.*.mesh.main_gate_gap` 47.5 m against the proposed 25 m (3 gates unchecked) and `step_up_road` 14 of 21 560 steps · kept 2026-12-11
- `run_of_record.sh` restores the `.blend` from git and removes `art_src/tracks/castle_circuit.blend1` (exact path) itself; the AC1 `.glb` identity is read from `resave_export.txt` · kept 2026-12-11
