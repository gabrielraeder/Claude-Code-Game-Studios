# Proposal: ADR-0004 §14, a per-track first-corner minimum for the frozen legacy tracks

**Status:** Proposed — awaiting owner (written by Claude under delegation, 2026-12-06; coordinator decision D5 of story 042)
**Amends:** `docs/architecture/adr-0004-course-data-format.md` §14 "`CourseBuilder` and `CourseAuthoring`", the **`CourseBuildSettings`** bullet. The ADR is not edited by this proposal.
**Affects:** story 042 (Castle Circuit bootstrap; AC2 blocked on this), story 061 (Dungeon Depths bootstrap, same case); GDD `design/gdd/course-data.md` §3.5.5 rule 2 and AC9 (game-designer edit, if accepted); `tools/parity/course_equivalence.json` (the story-034 waiver this generalises).

## Problem

GDD §3.5.5 rule 2 and AC9 ask for the first corner (the first gate turning more than 15° from gate 0) at least 60 m after the line. The GDD marks that number a proposal: "INTENT UNKNOWN: frozen Castle's first-corner distance is not in the files". The frozen tracks turn earlier, and the line cannot move without breaking the golden `s` (story 034):

- Castle Circuit: gate 7 at s 35.015 m (generator course), 35.014 m (Blender pipeline).
- Dungeon Depths: gate 4 at s 21.223 m (generator course).

Story 034 waived this for the generator-course path only: `tools/parity/course_equivalence.json` `legacy_waivers.first_corner_min_m` (Castle 35.0, Dungeon 21.2: the measured value rounded down to 0.1 m, so the check still runs at the frozen geometry), read only by `tools/legacy_test_bake.gd`.

The Blender pipeline has no such override. `src/pipeline/track_checks_bake.gd` hands I15 the one shared instance, `assets/data/core/course_build_settings.tres` (`first_corner_min_m = 60.0`), through `TrackImportLimits.build_settings_from()`; no per-track value exists in `src/pipeline/`, the `.glb` schema or the settings (checked by grep, 2026-12-06). So `tools/track_build.sh castle_circuit` refuses the file:

> `TRACK_IMPORT FAIL I15.first_corner gate 7 turns 20.1 deg from gate 0 at s 35.014 m, under 60.000 m after the line`

With the waived value (35.0 m) the same check PASSes on the same `.blend` (story 042 compare tool, `tools/legacy_blend_compare.gd`: `I15.first_corner 1 first corner(s), each at least 35.000 m after the line`).

## Current text (ADR-0004 §14, quoted)

> - **`CourseBuildSettings`** (`@tool Resource`, `src/core/course/`, instance `assets/data/core/course_build_settings.tres`) holds what the builder needs: `sample_spacing_m`, `fork_merge_tolerance_m`, the lateral scan range and ground-cast limits, the gate-sector tolerances, and (v3.2, story 030) `respawn_drop_max_m`, `first_corner_min_m`, `first_corner_angle_deg` and `grid_spacing_margin_m`. `CourseBuilder.BUILDER_VERSION` (a `const`) is bumped on any output change. **The builder never references `TrackImportLimits` or any `src/pipeline/` class.** The pipeline loads the settings and passes them in; where a pipeline threshold and a builder threshold coincide, the pipeline fills the builder's field from `TrackImportLimits`.

## Proposed text (ready to paste, appended to that bullet)

> - **Legacy track waivers** (amended v3.x, owner decision YYYY-MM-DD, story 042): the frozen legacy tracks (Castle Circuit, Dungeon Depths, bootstrapped under §15) may carry a per-track waiver in `assets/data/core/legacy_track_waivers.tres`, keyed by `kk_track_id`. A waiver may only lower `first_corner_min_m`, to the track's measured first-corner `s` rounded **down** to 0.1 m, and carries the measured value and the reason. The pipeline applies it after `build_settings_from()`; the builder still sees one `CourseBuildSettings`. The waiver file is hashed into `bake_key`. A track with no entry gets the shared settings unchanged; a Blender-authored track never gets an entry. Values: `castle_circuit` 35.0 m (gate 7 at 35.015 m), `dungeon_depths` 21.2 m (gate 4 at 21.223 m).

## Consequences

- **Code:** the pipeline (`src/pipeline/track_checks_bake.gd` or `track_post_import.gd`) loads the waiver file and copies the settings with the lowered field for a listed track; `TrackBaker.KEY_TEXTS` gains the file; `tools/legacy_test_bake.gd` could read the same file and `course_equivalence.json` drop its copy. One unit test per direction (listed track lowered, unlisted unchanged, a waiver that raises or carries no reason refused). Owned by the pipeline story that takes it, not by story 042.
- **`bake_key`:** changes for every package (a new hashed text), so `test_track` rebuilds once. **Golden hash:** unaffected (no simulation change).
- **Schema/config:** a new shared data file; no `.glb` schema change.
- **GDD:** §3.5.5 rule 2 / AC9 gain "except the frozen legacy tracks, whose waiver is recorded per track".
- **Story 042:** AC2 then PASSes on this point (the other two blockers are `adr-0005-i9-wall-route-distance.md` and `adr-0005-i16-shared-edge-miss.md`).

## Alternatives considered

1. **A `kk_first_corner_min_m` property on the track empty:** the value would live in the `.blend`, where any author could loosen it for any track and a reviewer would not see it in one place. Rejected.
2. **Lower the shared default to 21.2 m:** loosens the rule for every future track to fit two frozen ones. Rejected.
3. **Move the line on the legacy tracks:** breaks the golden `s` the equivalence oracle (story 034) depends on. Rejected.

## Owner choices

1. **Per-track waiver file for the legacy tracks (Recommended):** one reviewed place, hashed, cannot raise the rule, the check still runs at the frozen geometry. Shares the file with `adr-0005-i9-wall-route-distance.md` option 1 if both are accepted.
2. **Keep 60 m for every track:** Castle and Dungeon cannot pass the pipeline until their start lines move, which breaks the golden `s`; stories 042 and 061 stay Blocked.
3. **Drop the rule (GDD AC9 first-corner clause) for all tracks:** a design decision for the game-designer, since the 60 m number is itself only a proposal.
