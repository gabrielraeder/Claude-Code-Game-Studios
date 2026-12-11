# Story 041: Fresh-clone import (NV-15) and a Blender test track end to end

> **Epic**: Core Rebuild (Phase A)
> **Status**: Complete
> **Layer**: Core
> **Type**: Integration
> **Estimate**: M
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-11

## Context

**GDD**: none for the pipeline itself (ADR-0005 is the spec); `design/gdd/track-collision-and-surfaces.md` (§8 Acceptance Criteria) for the import refusals
**Requirement**: ADR-0005 Migration Plan steps 1 and 4 (fresh-clone first import in CI, one test track authored end to end); ADR-0005 Validation Criteria (story 024 evidence); NV-15
**Roadmap step**: `architecture.md` Phase A Sequencing step 5 (roadmap item 024: Blender track pipeline end to end). Epic story numbers are not roadmap item numbers.

**ADR Governing Implementation**: ADR-0005: Blender Track Pipeline (Accepted)
**ADR Decision Summary**: Editor-time import: a headless Blender exporter (`tools/blender/export_track.py`) writes one `.glb` with `kk_*` custom properties; a Godot `EditorScenePostImport` script (`import_script/path`, also run headless with `--import`) validates it (I1-I16) and bakes a binary `TrackPackage` (`.res`); any failed check refuses the file and names the reason. Runtime `GLTFDocument` is kept only as a future front end for user tracks.

**ADR Version**: ADR-0005 2026-11-22

**Engine**: Godot 4.8-beta3 | **Risk**: HIGH
**Engine Notes**: Open NVs closed in the pipeline stories: NV-1 (keep `art_src/.gdignore` as the real guard), NV-10, NV-15 (fresh-clone first import), NV-16 (verified; re-run). Every script the baker touches is `@tool` and loaded by `preload` path. Blender 5.3 on the platform layer.

---

## Acceptance Criteria

*Each criterion cites its source (GDD AC id, ADR Validation Criteria, or `architecture.md`).*

- [ ] **NV-15.** On a clean clone (no `.godot/`, no `*.track.res`), one headless `--import` registers the `@tool` scripts, runs the post-import script and bakes and saves the package with no second pass, in CI; if it fails, the named fallback is taken (two-pass import in `tools/track_build.sh`, then Git LFS for the package) and recorded (ADR-0005 NV-15).
- [ ] **Test track.** One test track authored in Blender goes through `tools/track_build.sh` with no FAIL and is driven in the story-027 drive scene; a screenshot of it in game is retained (ADR-0005 Validation Criteria).
- [ ] **Loop time and NV table.** The authoring-loop time is measured against ADR-0005's target, and the NV table is closed with outputs retained in `production/qa/evidence/core-rebuild-story-041/` (ADR-0005 Validation Criteria).

---

## Implementation Notes

- If NV-15 passes without `@tool`, the marks may be dropped (ADR-0005 NV-7); record the decision.
- From story 039: the no-import-cycle, stale-package and failing-fixture-writes-no-package checks proven once in story 039's gate scripts (fixture_import_v4) must become tests in tests/integration/pipeline/ (ADR-0005 Validation Criteria).

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 042: Castle bootstrap from the legacy JSON.

---

## Files

- `tools/blender/make_test_track.py` (new): authors the test track (and the dense timing variant) in Blender
- `tools/ci/fresh_clone_import.sh`, `tools/ci/fresh_clone_load_check.gd` (+ `.uid`) (new): the NV-15 check and the story-039 import guards; revise: restore trap, stricter clean check, GNU timeout check, guard count
- `.github/workflows/fresh-clone-import.yml` (new): CI workflow (written, run locally only; not run on GitHub)
- `art_src/tracks/test_track.blend`, `assets/tracks/core/test_track/test_track.glb`, `test_track.glb.import` (new)
- `tools/drive_test/drive_test.gd`: `--package=<id>` mode (TrackLoader) for the story-027 drive scene; the `drive` capture shot, TRACE lines, the autopilot flag and the package-mode accessors (revise)
- `tests/integration/pipeline/fresh_clone_import_test.gd` (+ `.uid`), `tests/integration/pipeline/fresh_clone_copy.sh` (new)
- `tests/integration/pipeline/pipeline_test_tools.gd`: `console_godot()` (revise)
- `tests/integration/drive_test/drive_test_scene_test.gd`: parse tests for `--package`
- `tests/integration/drive_test/drive_test_package_test.gd`, `tests/integration/drive_test/package_drive_check.gd` (+ `.uid`) (new, revise): package mode driven on the baked test track in a project copy
- `docs/architecture/proposals/adr-0005-nv7-tool-marks-required.md` (new) and its line in `docs/architecture/proposals/README.md`: the NV-7 finding (the `@tool` marks are required) as an ADR-0005 proposal
- `production/qa/evidence/core-rebuild-story-041/` (NV table, loop time, gates, mutation, screenshot; `revise/` with its own README)

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Integration
**Required evidence**: `tests/integration/pipeline/fresh_clone_import_test.gd` — must exist and pass; run outputs and reports retained in `production/qa/evidence/core-rebuild-story-041/`
**Status**: [x] Created and run locally (`fresh_clone_import_test.gd` 15/15, `ci/fresh_clone_import_test-after-fix.txt`) and in CI on GitHub (run 48751352343, success, `ci/github_run_48751352343.log.txt`)

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-027-checkpoint-a1-feel-signoff.md`, `production/epics/core-rebuild/story-040-track-loader-and-build-script.md`
- Unlocks: `production/epics/core-rebuild/story-042-castle-blend-bootstrap.md`

---

## Notes

### Revise (2026-12-06)

Three reviews (lead-programmer LP1-LP14, QA lead G1-G8, engine 1-12). Each decision below was kept 2026-12-06 (Claude, under owner delegation; for owner review). Code: commit `1a538ee3`. Evidence and the full finding-by-finding table: `production/qa/evidence/core-rebuild-story-041/revise/README.md`.

- **Fixed**: LP1 (the `--guards` changes are undone by an EXIT/INT/TERM trap: the replaced `.glb` is copied back and checked with `cmp`, the `failing_unknown_surface` folder the script added is removed; every `cp` is checked; `--guards` needs an explicit project dir), LP3 / engine 1 (timeout on the preset helper), LP4 (`pipefail` in the copy helper), LP5 / engine 5 (doc comments), LP7 (package mode is a flag; a vehicle switch after a refused package names the package problem), LP8 / engine 7 (an empty `--package=` and `--package` with `--track` are refused; the `_doc` stand-in is commented), LP9 (the RESULT line counts the guard checks that passed), LP10 (clean means `.godot/` absent or holding only `global_script_class_cache.cfg`), LP11 (the script exits 2 unless `timeout` is GNU timeout), LP13 (tab; the workflow text test says it is a drift check only), LP14 (a log with no `reimport |` progress line is named), engine 2 (the suites run the `_console.exe` Godot or fail in `before()`), engine 6 (a refused package load is disposed).
- **LP2 (workflow made plausible, not run)**: VSROOT from `vswhere` + `cygpath -m`, PYTHON from setup-python's `$pythonLocation`, `permissions: contents: read`, a concurrency group, a wider path filter (`addons/dogworks_core/**`, `tools/track_build.sh`, `tools/build_native.sh`, `tools/blender/**`, `.gitattributes`, `.gitignore`), the editor unpacked with pwsh `Expand-Archive` (no `unzip`), job timeout 90 min for the native build. Not run on GitHub: no push from an agent.
- **G2 stays open for the owner**: AC1 says "in CI". The workflow has never run on GitHub, so that part of the criterion is unmet until the owner pushes and runs it once (`workflow_dispatch`), or accepts a rewording (a scope change, the owner's call). The criterion text is unchanged.
- **LP12**: `GODOT_TAG: 4.8-beta3` duplicates the VERSION.md pin and the `C:/Godot/...beta3` tool defaults; accepted, noted in the workflow; all move together at 4.8 stable (follow-up). Actions are not pinned by SHA (no project convention).
- **G1 (test track driven)**: package mode now drives: `revise/drive/test_track_cart_drive.png` (the `drive` shot, 600 ticks along the main route at full throttle: 26 m/s, 232.7 m along the road, on the road) with its TRACE lines (`revise/drive/capture_drive.txt`). The colinear `look_at` warning came from the camera still at the origin when the first frame was drawn, and this track's route starts at the origin (the start gate); the camera is now placed first. drift_t3 and wall_impact time out on this track for track reasons: the drift leaves corner 1 over its inside edge (the fixture base has no inner wall) and falls; the wall shot steers left on the start straight, which has no wall. Not changed: the test track keeps the fixture base's walls. Observed: the drive scene has no respawn below the track, so a fall runs to the shot timeout.
- **LP6 / G7 / engine 8**: `tests/integration/drive_test/drive_test_package_test.gd` bakes the test track in a project copy (one `--import`) and drives the scene there: legacy -> package (300 ticks at full throttle: 26 m/s, route 0.0 -> 103.1 m) -> vehicle switch -> legacy, a refused missing package, and a clean exit.
- **G5**: two no-import tests (a stray package under `assets/` is refused; one under `prototypes/` is not looked at); mutant M6 (the `assets/` check deleted) is killed by the first.
- **G4**: `.txt` extracts of the cited log lines for NV-1, 3, 7, 8, 9 and 16 are committed (`revise/nv_extracts/`), and the revise capture logs as `.txt`.
- **G3**: NV-15 A (literal clone) and B (no `.godot`) rerun at `1a538ee3` with the committed glb: both RESULT PASS, exit 0 (`revise/nv15/`). Mutation pass: 8 mutants (M1, M5-M9, M11, M13), each killed by its named test (`revise/mutation/summary.txt`).
- **Gates at `1a538ee3`** (`revise/gates/`): parse 10 ok; `build_native.sh --check`, `core_greps.sh`, `native_exit_safety.sh` rc=0; `tests/unit` 1515/0; `tests/integration/pipeline` 146/0 (includes story 042's untracked suite); `tests/integration/drive_test` 9/0; regression 11/11 PASS, trace compare IDENTICAL; golden hash unchanged.
- **Accepted**: G6 (advisory; story 042's Castle will be the second committed track, which exercises the first-pass attribution with two tracks), G8, engine 3 (unverified whether gdUnit's timeout applies to `before()`; every real run passes), engine 9-12 (no defects; engine 12's exporter flags are unverified against Blender 5.3 docs but run on every authoring pass). The engine `@tool` finding is a proposal (`docs/architecture/proposals/adr-0005-nv7-tool-marks-required.md`); its grep guard test is a follow-up.

### Held at In Review (2026-12-06, coordinator)

Every criterion is met except the "in CI" part of AC1 (G2 above). Status is In Review, not Complete, until the owner either pushes and runs `.github/workflows/fresh-clone-import.yml` once (then retain its log under `production/qa/evidence/core-rebuild-story-041/ci/`), or accepts a rewording of AC1 (a scope change). Then `/story-done` closes it.

**G2 met on GitHub (2026-12-11, coordinator).** The owner authorized the push on 2026-12-11. The first GitHub runs exposed three faults, fixed in order: a BEL byte made the workflow file unparseable (5ae71004); the clean-clone check refused the `extension_list.cfg` seed that `tools/build_native.sh` writes (89575032, regression test watched failing first); the committed Castle `.glb` and then `test_track` failed the new story 069 import rules (story 069 D9-D12). Run 48751352343 on e5621d9e (windows-latest, push) concluded **success**: `FRESH_CLONE RESULT PASS 2 track(s) baked by one --import and loaded; 5 guard checks pass` (Castle `TRACK_IMPORT RESULT PASS 0 fail, 0 not assessed, 2503 warn`; test_track `PASS 0 fail, 0 not assessed, 62 warn`). Logs: `production/qa/evidence/core-rebuild-story-041/ci/github_run_48751352343.log.txt` (pass), `github_run_48722003209.log.txt` (the earlier Castle failure). AC1 is met as written; the story waits only for the owner's `/story-done` close.

## Completion Notes
**Completed**: 2026-12-11
**Criteria**: all passing; AC1's "in CI" met by GitHub run 48751352343 (success, `ci/github_run_48751352343.log.txt`)
**Deviations**: advisory: `GODOT_TAG: 4.8-beta3` in the workflow duplicates the VERSION.md pin and must move with it at 4.8 stable (TD-035); drift_t3 and wall_impact shots do not complete on the test track for track reasons (kept call 3)
**Test Evidence**: `tests/integration/pipeline/fresh_clone_import_test.gd`, `tests/integration/drive_test/drive_test_package_test.gd`, `production/qa/evidence/core-rebuild-story-041/` (README, `revise/`, `ci/`)
**Reviewed by**: lead-programmer (LP-CODE-REVIEW LP1-LP14), qa-lead (QL-TEST-COVERAGE G1-G8) and the engine specialist, 2026-12-06; findings fixed or accepted in the Revise section; the CI fixes 5ae71004 and 89575032 came after the reviews (89575032 with a regression test watched failing first)

## Calls beyond the design
- The CI workflow pins the editor as `GODOT_TAG: 4.8-beta3`, duplicating the version pin; both move together at 4.8 stable; GitHub actions pinned by version tag, not commit SHA (`.github/workflows/fresh-clone-import.yml`) · kept 2026-12-11
- The clean-clone check accepts the `extension_list.cfg` seed that `tools/build_native.sh` writes (`tools/ci/fresh_clone_import.sh`, 89575032) · kept 2026-12-11
- On the test track the drift and wall-impact shots time out for track reasons (no inner wall at corner 1, no wall on the start straight) and are not captured; the drive shot is (`revise/drive/`) · kept 2026-12-11
- The `@tool` marks stay required (ADR-0005 NV-7, `proposals/adr-0005-nv7-tool-marks-required.md`) · kept 2026-12-11
