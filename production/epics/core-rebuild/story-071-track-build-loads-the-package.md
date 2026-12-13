# Story 071: Pipeline: track_build.sh loads the package it builds

> **Epic**: Core Rebuild (Phase A)
> **Status**: Complete
> **Layer**: Core
> **Type**: Integration
> **Estimate**: S
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-13

## Context

**GDD**: `design/gdd/course-data.md` (§8 Acceptance Criteria, AC1: a track's package loads)
**Requirement**: ADR-0005 §4 and Key Interfaces (`tools/track_build.sh`, one command from a `.blend` to its baked package) and §6 (`TrackLoader.load_track`); owner decision 2026-12-11 (story 042: "track_build.sh itself loads every package it builds, as a new small story")
**Roadmap step**: `architecture.md` Phase A Sequencing step 6 (Castle Circuit rebuilt); a pipeline follow-up of stories 040 and 042. Epic story numbers are not roadmap item numbers.
**Assigned agent kind**: tools-programmer

**ADR Governing Implementation**: ADR-0005: Blender Track Pipeline (Accepted)
**ADR Decision Summary**:
- ADR-0005: Editor-time import: a headless Blender exporter writes one `.glb`; a Godot `EditorScenePostImport` script validates it (I1-I18) and bakes a binary `TrackPackage` (`.res`); any failed check refuses the file and names the reason. `TrackLoader.load_track(track_id, mirrored, out)` loads a package for a race and refuses a stale or malformed one (`bake_key`, `collision_format_version`, ADR-0005 §6). `tools/track_build.sh <track_id>` runs export, preset, forced reimport and decides PASS or FAIL from the attributed `TRACK_IMPORT RESULT` line plus the package file's existence.

**ADR Version**: ADR-0005 v3.6 2026-12-11

**Engine**: Godot 4.8-beta3 | **Risk**: LOW
**Engine Notes**: The load runs in a separate headless Godot process after `--import`, through a `tools/` script that `preload`s `src/pipeline/track_loader.gd` (ADR-0005 NV-7: scripts the baker and loader touch are `@tool` and loaded by path).

---

## Acceptance Criteria

*Each criterion cites its source (GDD AC id, ADR Validation Criteria, or `architecture.md`).*

- [x] **Load after PASS.** After an attributed `TRACK_IMPORT RESULT PASS`, `tools/track_build.sh <track_id>` loads `<track_id>.track.res` through `TrackLoader.load_track`, unmirrored and mirrored. It prints `TRACK_BUILD RESULT PASS` only when both loads return `OK` (Course Data AC1; ADR-0005 §6).
- [x] **Load failure is a FAIL.** A package that imports but does not load (stale `bake_key`, wrong `collision_format_version`, malformed course) gives `TRACK_BUILD RESULT FAIL <track_id>: package does not load (<loader's reason>)`, naming the log, with exit 1 (ADR-0005 §4 "any failure names the reason").
- [x] **Real tracks.** `test_track` and `castle_circuit` build and load with the new step; the fresh-clone CI (`tools/ci/fresh_clone_import.sh`, story 041) still passes; story 042's run of record is re-run if its inputs change.

---

## Implementation Notes

- The current decision step (story 040) checks only that the package file exists after a PASS; the load is the missing half. Story 042 loads Castle's package in its own compare tool (`tools/legacy_blend_compare.gd` `package_checks`); reuse that shape, not its code (that tool retires at A3).
- Keep one stdout line per build. The load's own output goes to the track's log in `<log dir>/<track_id>.*.log`.
- `track_build.sh` is an input of retained runs (story 042's run of record, story 041's fresh clone). Re-run what goes stale and say so.

---

## Out of Scope

*Handled by neighbouring stories -- do not implement here:*

- Story 042: Castle's own package-load test.
- Running the mesh `track_check` from `track_build.sh` (the header's "not run yet" note): a separate decision.

---

## Files

*Actual (2026-12-13).*

- `tools/track_build.sh`: step 5, the load after an import PASS (`load_package`; output in `<track_id>.load.log`)
- `tools/track_load_check.gd` (+ `.uid`, new): loads one package unmirrored and mirrored; prints a line per load and one `TRACK_LOAD RESULT` line
- `tests/integration/pipeline/track_build_load_test.gd` (+ `.uid`, new)
- `tests/integration/pipeline/track_loader_test.gd`: its stand-in Godot answers the new load step with a load PASS (story 040's track_build tests)
- `production/qa/evidence/core-rebuild-story-071/`
- `production/qa/evidence/core-rebuild-story-042/run_of_record/` (re-run: `tools/track_build.sh` is one of its stamped inputs)

## QA Test Cases

- **AC1**: `test_track` builds: the stdout line is PASS and the log shows both loads `OK`.
- **AC2**: a package made stale after import (a copy whose `bake_key` no longer matches its inputs) and a truncated package each give FAIL with the loader's reason and exit 1; a mutant that skips the load step is killed by these tests.
- **AC3**: `castle_circuit` builds and loads; the fresh-clone script reports PASS.

---

## Test Evidence

**Story Type**: Integration
**Required evidence**: `tests/integration/pipeline/track_build_load_test.gd` -- must exist and pass; run outputs retained in `production/qa/evidence/core-rebuild-story-071/`
**Status**: [x] Created: `tests/integration/pipeline/track_build_load_test.gd` (10 tests, all pass after the review fixes; pipeline 167/167 and unit 1652/1652, `suites/*_review.txt`); real runs, gates and mutant in `production/qa/evidence/core-rebuild-story-071/` (README.md)

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-040-track-loader-and-build-script.md`, `production/epics/core-rebuild/story-042-castle-blend-bootstrap.md`
- Unlocks: none named

## Completion Notes
**Completed**: 2026-12-13
**Criteria**: 3/3 passing. AC2's "wrong `collision_format_version`, malformed course" cases are relayed from the loader's own refusal; story 071 plants a stale `bake_key` and a truncated package end to end, and story 040's loader tests cover the other refusals.
**Deviations**: None against the GDD or ADR-0005. Story 040's suite stand-in edited to answer the new load step; story 042's run of record re-run and committed whenever `tools/track_build.sh` changed (25dd457b, 16c4a539). Advisory items logged as TD-049 and TD-050.
**Test Evidence**: `tests/integration/pipeline/track_build_load_test.gd` (10 tests); `production/qa/evidence/core-rebuild-story-071/README.md` (real runs of test_track and castle_circuit, mutants M1-M4 killed, review rounds 1 and 2). Gates: pipeline 167/0, track_build_load 10/0, unit 1652/0, `build_native --check` 0. Run result: N/A, a build-script step with no player-visible surface; its output is the retained real-run logs.
**Reviewed by**: lead-programmer (LP-CODE-REVIEW round 2: APPROVE) and qa-lead (QL-TEST-COVERAGE round 2: ADEQUATE)

## Calls beyond the design
- A build passes only on exactly one anchored `TRACK_LOAD RESULT PASS <id>:` line and load exit 0; a crash after PASS is a FAIL (`tools/track_build.sh`) · kept 2026-12-13
- The load stops at the first refusal; the mirrored load is not tried after an unmirrored refusal (`tools/track_load_check.gd`) · kept 2026-12-13
- No time limit around the load step, as for the import step (`tools/track_build.sh`; TD-049) · kept 2026-12-13
- The PASS line gains the suffix `; loads unmirrored and mirrored` (`tools/track_build.sh`) · kept 2026-12-13
- A `--root=<dir>` test seam on the load tool (`tools/track_load_check.gd`) · kept 2026-12-13
- A load that comes back as the other side counts as a refusal (`tools/track_load_check.gd`) · kept 2026-12-13
- The AC3 test checks the retained real runs against the current `track_build.sh` hash and the real packages' bake keys and reloads both packages both ways, without re-running Blender (`tests/integration/pipeline/track_build_load_test.gd`) · kept 2026-12-13
- Story 040's test stand-in answers the load step with PASS (`tests/integration/pipeline/track_loader_test.gd`) · kept 2026-12-13
- Story 042's run of record is re-run and committed whenever `track_build.sh` changes · kept 2026-12-13
- Retained load logs are named `.load.txt` because `*.log` is gitignored (`production/qa/evidence/core-rebuild-story-071/real/`) · kept 2026-12-13
