# Story 040: TrackLoader and tools/track_build.sh

> **Epic**: Core Rebuild (Phase A)
> **Status**: In Progress
> **Layer**: Core
> **Type**: Integration
> **Estimate**: M
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-05

## Context

**GDD**: none for the pipeline itself (ADR-0005 is the spec); `design/gdd/track-collision-and-surfaces.md` (§8 Acceptance Criteria) for the import refusals
**Requirement**: ADR-0005 Validation Criteria (failing fixture writes no package, stale package refused); ADR-0005 Migration Plan step 3 (`tools/track_build.sh`); ADR-0001 §7 (mirror at load)
**Roadmap step**: `architecture.md` Phase A Sequencing step 5 (roadmap item 024: Blender track pipeline end to end). Epic story numbers are not roadmap item numbers.

**ADR Governing Implementation**: ADR-0005: Blender Track Pipeline (Accepted); ADR-0001: Simulation Conventions and Code Layout (Accepted)
**ADR Decision Summary**:
- ADR-0005: Editor-time import: a headless Blender exporter (`tools/blender/export_track.py`) writes one `.glb` with `kk_*` custom properties; a Godot `EditorScenePostImport` script (`import_script/path`, also run headless with `--import`) validates it (I1-I16) and bakes a binary `TrackPackage` (`.res`); any failed check refuses the file and names the reason. Runtime `GLTFDocument` is kept only as a future front end for user tracks.
- ADR-0001: Godot Y-up, -Z forward, metres; the synced race time is authoritative and the 60 Hz tick follows it with a defined catch-up policy; a fixed step order and one seeded random stream per consumer; our own interpolation with a teleport flag; mirror mode is a proper reflection at track load; the frozen 2.5D game lives in `src/legacy/`, shared data classes in `src/data/`, new code in new folders.

**ADR Version**: ADR-0005 2026-11-22; ADR-0001 2026-11-21

**Engine**: Godot 4.8-beta3 | **Risk**: HIGH
**Engine Notes**: Open NVs closed in the pipeline stories: NV-1 (keep `art_src/.gdignore` as the real guard), NV-10, NV-15 (fresh-clone first import), NV-16 (verified; re-run). Every script the baker touches is `@tool` and loaded by `preload` path. Blender 5.3 on the platform layer. Tick settings are pinned (`physics_ticks_per_second=60`, `max_physics_steps_per_frame=8`, `physics_interpolation=false`). Since 4.4 every script has a `.uid` sidecar. 4.8: strings can no longer be comments; a script can no longer inherit its own inner classes.

---

## Acceptance Criteria

*Each criterion cites its source (GDD AC id, ADR Validation Criteria, or `architecture.md`).*

- [ ] **Loader.** `TrackLoader` loads a `TrackPackage`, builds the `CollisionQuery` and hands out `CourseData`, applying the mirror at load when the race asks for it; the cached package is unchanged afterwards (ADR-0001 §7).
- [ ] **Stale and failed.** A stale package (`.glb` changed) is refused by `TrackLoader` with a named reason; a failing fixture imported headless writes no package and prints `TRACK_IMPORT RESULT FAIL` (ADR-0005 Validation Criteria).
- [ ] **One command.** `tools/track_build.sh <track>` runs the headless Blender export, then `--import`, prints one result line and exits non-zero on failure.

---

## Implementation Notes

> **From story 006:** build collision only through `CollisionBootCheck.checked_query(data, surfaces, walls, probe_max_drop)` (it runs the load check and disposes on failure; `core_greps.sh` forbids a bare `CollisionQuery.new(` outside it), and call `CollisionBootCheck.assert_boot_settings()` at boot, refusing to start on a non-empty result (release builds strip the assert).

- Staleness compares the package's `source_sha256` to the current `.glb`.
- From story 039 (coordinator decision for the owner, 2026-12-05; story 038 engine review F1): a refused FIRST import leaves a dangling `<file>.glb.import` whose remap names a `.scn` that does not exist (`_post_import` returns null, the importer still writes the `.import`; evidence `production/qa/evidence/core-rebuild-story-038/revise/fixture_import/import_remap_after_first.txt`). It belongs to this story: `tools/track_build.sh` and `TrackLoader` must treat a missing `.scn` or a missing `*.track.res` as "not imported" with a "re-import `<path>`" message, never as a load crash, and `track_build.sh` decides only from the one anchored `^TRACK_IMPORT RESULT` line after its forced reimport.

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 041: fresh-clone import in CI.

---

## Files

- `src/pipeline/track_loader.gd` (new; revise: track id and null-out refusals, ResourceLoader.exists, stale cache bypass with CACHE_MODE_IGNORE, collision format and visual scene checks)
- `src/pipeline/loaded_track.gd` (new)
- `src/pipeline/track_package.gd` (revise: `collision_format_version` field, LP4)
- `src/pipeline/track_baker.gd` (revise: sets `collision_format_version`, LP4)
- `tools/track_build.sh` (new, executable; revise: filesystem_cache* glob with logged deletes, --import exit code policy)
- `tests/integration/pipeline/track_loader_test.gd` (new, 26 tests after the revise)
- `production/qa/evidence/core-rebuild-story-040/` (evidence; revise/ for the 2026-12-05 revise)

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Integration
**Required evidence**: `tests/integration/pipeline/track_loader_test.gd` — must exist and pass; run outputs and reports retained in `production/qa/evidence/core-rebuild-story-040/`
**Status**: [ ] Not yet created

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-039-post-import-checks-i9-i16-and-bake.md`
- Unlocks: `production/epics/core-rebuild/story-041-fresh-clone-import-and-test-track.md`
