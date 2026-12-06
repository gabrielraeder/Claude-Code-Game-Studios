# Story 042 revise evidence (2026-12-06)

Revise of story 042 (Castle Circuit .blend bootstrap) after the LP (`LP1`-`LP11`), QL (`G1`-`G8`) and engine (1-7)
reviews. The story stays **Blocked** on the three proposals in `docs/architecture/proposals/`. Decisions are in the
story file, section "Revise (2026-12-06)". The first pass's evidence (`../README.md`, `../mutation/`, `../castle/`, ...)
is kept as it was; the run of record (`../run_of_record/`) was re-run by this revise and is current.

## Findings

| Finding | Result | Where |
|---|---|---|
| LP11 crack check | **Not a crack** (welded, bit-identical shared vertices; isolated float32-point miss 35 µm inside one triangle); proposal updated | `diagnosis/crack_run.txt`, `adr-0005-i16-shared-edge-miss.md` |
| LP11 1 mm literal | fixed in the proposal: `TrackImportLimits.i16_cast_offset_m` proposed (not added: shared-format change) | `adr-0005-i16-shared-edge-miss.md` |
| LP11 CourseData at sample 971 | measured: sound on both sides | `diagnosis/crack_run.txt` |
| Engine I16 exposure | accepted as an engine-programmer follow-up (medium), stated in the proposal | `adr-0005-i16-shared-edge-miss.md` |
| G1 / LP2 orientation, movers, routes | fixed: basis angles (gates, respawns, grid), mover shape/solid/size/rotation, route attributes | `tools/legacy_blend_compare.gd` |
| G2 / G6 stamps | fixed: `inputs=` stamp (importer, builder, exporter, producers), `.blend` sha256 on the SAVED line | compare tool, `../run_of_record/run_of_record.sh`, `legacy_to_blend.py` |
| G3 collision vs generator | fixed: `compare.collision_vs_generator` measured (87 433 = 87 351 + 82) | compare tool, `legacy_blend_source.gd` |
| G3 / LP5 build_source unit tests | fixed: `tests/unit/pipeline/legacy_blend_source_test.gd` (13 tests) | unit suite |
| G4 / LP7 pinned values, status match | fixed: `MEASURED` pinned exactly; "not Proposed" with the new status in the message | `castle_bootstrap_test.gd` |
| G5 / LP10 I9 numbers and options | fixed: importer figures (max 70.511 m, the 9 importer-only triangles, 950 still FAIL flipped); mesh-scoped waiver recommended; lateral-extent alternative | `diagnosis/i9_importer.txt`, `adr-0005-i9-wall-route-distance.md` |
| LP9 first-corner proposal | fixed: why 60 m, grid run (Castle measured, Dungeon from the GDD rule), permanence, one shared schema, applied values in `bake_key` | `diagnosis/grid_run.txt`, `adr-0004-per-track-first-corner.md` |
| LP1 tilted casts beside the wedge | measured: **not inert** for tilted casts (3 319 of 291 060 differ, from 15°); D6 kept and re-stated as a collision-content change for the owner | `diagnosis/tilt_run.txt`, story D6 |
| LP3 mesh.slope tolerance, waived AC3 | accepted: deviation D9 recorded, AC text unchanged | story D9 |
| LP4 method length | accepted: waiver D10 (tools retire at A3) | story D10 |
| LP6 literals, dead code | fixed: named consts / `TrackImportLimits`; `_verdict_of` removed | compare tool |
| LP8 paths and ADR drift | fixed: AC1 path flat; drift noted in `docs/architecture/proposals/README.md`; D11 | story, proposals README |
| Engine 1-6 | fixed (flag comment, header sentence, integer divisions, packed appends, typed query, renames); 7 no defect | tools, suite |
| G8 | fixed: last pass on the restored files is `mutation/m0.txt`; 971 vs 972 sentence in the story | here, story |
| G7 Dungeon replicas | fixed as replicas on the generator bake: I9 0 FAIL (largest 26.965 m), I16 0 rises, first corner needs the 21.2 m waiver; one line per proposal (importer run impossible until areas are supported, story 061) | `diagnosis/dungeon_run.txt` |

## Gates (all at HEAD 00f2327e, headed with `git status --short src tests tools native`)

| Gate | Result | File |
|---|---|---|
| parse | ok (2 suites, 2 tools, 5 shell scripts, 2 Python) | `parse/parse.txt` |
| `tools/build_native.sh --check` | rc 0 | `build_check/build_check.txt` |
| `tools/core_greps.sh` | rc 0 | `core_greps/core_greps.txt` |
| `tools/native_exit_safety.sh` | rc 0 | `exit_safety/exit_safety.txt` |
| gdUnit `tests/integration/pipeline` | 146 tests, 0 failures | `pipeline/pipeline.txt` |
| gdUnit `tests/unit --continue` | 1 528 tests, 0 failures; golden-hash test `test_scripted_run_matches_the_golden_hash_of_this_machine` PASSED (49451054...ee39226 unchanged) | `unit/unit.txt` |
| `PORT=24690 tools/regression.sh` | RESULT PASS 11/11, warnings 0 | `regression/regression.txt` |

Run of record (re-run): `../run_of_record/` (`exit_codes.txt`: blend_source 0, legacy_to_blend 0, track_build 1 as
designed, compare_waived 0, compare_shipped 1 as designed, audit 0, audit_planted 1 as designed). Script:
`../run_of_record/run_of_record.sh`; gates: `gates.sh`.

## Mutation (`mutation/mutation.sh`, `mutation/mutation_p5b.sh`; `mutation/results.txt`)

| Mutant | Killer | Result |
|---|---|---|
| p1 audit never FAILs | `test_ac4_audit_finds_no_src_legacy_in_the_blend_glb_and_import_file` | killed |
| p2 compare tolerance x0.1 | `test_ac3_waived_compare_passes_every_compare_and_mesh_line_in_fresh_output` | killed |
| p3 grid empties identity rotation (`legacy_to_blend.py`) | `compare.poses` FAIL, compare exit 1 | killed |
| p4 mover quaternion axis inverted (`legacy_to_blend.py`) | `compare.movers` FAIL, compare exit 1 | killed |
| p5 gates reversed (`legacy_to_blend.py`) | the CourseBuilder refuses the course (`FAIL parse`), compare exit 1 | killed (before compare.gates) |
| p5b gates turned 2° | `compare.gates` FAIL on the basis angle (2.0002° > 0.10°; the old axis metric read 0.0349 < 3.22) | killed |
| p6 `build_source` lifts a ground corner 0.01 m | `test_build_source_up_facing_ground_keeps_its_float_corners_under_its_surface_name` | killed |
| t1 extra import FAIL line | `test_ac2_blocked_import_fails_only_on_i9_first_corner_and_i16_while_the_three_proposals_are_open` | killed |
| t2 I16 proposal not Proposed | the same AC2 test | killed |
| t3 audit stamp names another `.blend` | `test_ac1_blend_holds_ground_walls_course_empties_and_route_curves_in_the_fresh_audit` | killed |
| t4 audit tool not listed for A3 | `test_ac4_bootstrap_tools_are_listed_for_retirement_at_a3` | killed |
| t5 importer input edited (`tools/track_build.sh`) | the AC2 test, "stale evidence" | killed |
| t6 I9 proposal Rejected | the AC2 test, message names "Rejected" | killed |
| m0 control, all restored | none | suite passes (the last pass on the restored files) |

Producer mutants p3-p5b write only to `build/legacy_tracks/mutants/` (gitignored); each tool is restored and `cmp`-checked
before the compare runs.

## Notes

- **CI / fresh clone:** `build/legacy_tracks/` is gitignored, so the compare stamps `source`, `generator_course` and
  `generator_collision` are reported and skipped there; `inputs`, `glb`, `blend` and `tool` are always checked.
- **Hashing is LF-safe** (core.autocrlf=true): every text input is hashed with carriage returns removed, in GDScript
  (`lf_sha256`) and bash (`tr -d '\r'`) alike; binaries (`.blend`, `.glb`, `.res`) are hashed raw.
- **Stray empty directories:** the first mutation attempt ran from one directory too high and created the empty,
  gitignored `production/build/legacy_tracks/mutants/` and `.../mutation_backup/`. Nothing was written into them; they
  should be removed (not deleted here, per the agent rules).
- Diagnosis scripts are retained as `.txt` copies under `diagnosis/` (they are scratch probes, not tools).
