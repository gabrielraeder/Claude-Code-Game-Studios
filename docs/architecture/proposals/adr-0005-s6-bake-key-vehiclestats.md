# Proposal: ADR-0005 §6, `bake_key` also hashes the core `VehicleStats` files

**Status:** Proposed — awaiting owner (written by Claude under delegation, 2026-12-05)
**Amends:** `docs/architecture/adr-0005-blender-track-pipeline.md` §6 "`TrackPackage`", the `bake_key` bullet and the `tools/track_build.sh` bullet. The ADR is not edited by this proposal.
**Affects:** story 039 (closed 2026-12-05, deviation 3 and call D3 left open for this amendment); story 040 (`tools/track_build.sh`, `TrackLoader` recomputes `bake_key` in editor runs).

## Problem

The bake reads vehicle data: CourseBuilder uses `CourseBuildContext.vehicles` (`largest_kart_radius()`, ADR-0004 §14), and I16 uses `max_step_up` = the smallest `probe_lift` of the vehicles (story 039 Calls). A change to `assets/data/core/vehicles/*.tres` can therefore change the package's checks or contents, but §6's `bake_key` list does not include them, so a stale package would load without complaint.

Story 039 implemented the hash and proposed the text (`production/epics/core-rebuild/story-039-post-import-checks-i9-i16-and-bake.md`, implementation record (d), Calls D3 and "Vehicle inputs are keyed `vehicles/<file name>`…"): every `assets/data/core/vehicles/*.tres`, keyed `vehicles/<file>`, sorted by name, LF-normalised, hashed after the ADR's text inputs; none at all is NOT_ASSESSED under I2 (`src/pipeline/track_baker.gd`, `test_bake_key_ignores_crlf_line_endings`).

**Theme field:** §6 already reads "**No theme field.** The theme comes from the `TrackDef` catalog (§1)." Story 039's Package criterion was the one that differed, and it was amended to match the ADR (d85061a3, D2). No ADR change is needed for the theme.

## Current text (ADR-0005 §6, quoted)

> - **`bake_key`** is a SHA-256 over: the `.glb` bytes, `track_schema.json`, the registry instances (`SurfaceSet`, `WallAttrSet`), `TrackImportLimits`, the `CourseBuildSettings` instance, `CourseBuilder.BUILDER_VERSION`, `BAKER_VERSION`, `CourseData.FORMAT_VERSION` and `TrackCollisionData.FORMAT_VERSION` (ADR-0002).

> - **`tools/track_build.sh`** re-imports every affected `.glb` when a `bake_key` input changes (a registry, the schema, the limits), using the md5 deletion recipe of §4.

## Proposed text (ready to paste)

> - **`bake_key`** is a SHA-256 over: the `.glb` bytes, `track_schema.json`, the registry instances (`SurfaceSet`, `WallAttrSet`), `TrackImportLimits`, the `CourseBuildSettings` instance, **the core `VehicleStats` instances (`assets/data/core/vehicles/*.tres`, keyed `vehicles/<file name>`, in file-name order, after the other text inputs; CourseBuilder's kart radius and I16's `max_step_up` read them; amended v-next, owner decision YYYY-MM-DD, story 039 D3)**, `CourseBuilder.BUILDER_VERSION`, `BAKER_VERSION`, `CourseData.FORMAT_VERSION` and `TrackCollisionData.FORMAT_VERSION` (ADR-0002). An empty vehicle folder is NOT ASSESSED under I2.

> - **`tools/track_build.sh`** re-imports every affected `.glb` when a `bake_key` input changes (a registry, the schema, the limits, a core vehicle file), using the md5 deletion recipe of §4.

## Consequences

- **Code and tests:** none; `track_baker.gd` and `track_post_import.gd` already do this (story 039). `BAKER_VERSION` stayed 1 because no package had shipped.
- **Workflow cost:** every vehicle tuning change (speed, drift, anything in the file) now makes every track package stale, and `tools/track_build.sh` re-imports them all. During heavy kart tuning that is a re-import per tweak.
- **Network:** ADR-0006 refuses a race on a `bake_key` mismatch, so two PCs with different vehicle files no longer race; that is correct, because the physics would also differ.
- **Golden hash, schema:** unaffected.

## Alternatives considered

1. **Hash whole files (proposed, built):** simple and safe; costs re-imports on unrelated tuning.
2. **Hash only the fields the bake reads** (a canonical digest of `radius`, `probe_lift` and any later field, per vehicle): re-imports only when a bake input really changes; but each new bake-read field must be added to the digest by hand, and a forgotten one is a silent stale package. Worth switching to if tuning churn makes re-imports painful.
3. **Leave vehicles out:** rejected, stale packages pass the editor check.

## Owner choices

1. **Accept whole-file hashing (Recommended):** records what is built; revisit if re-import time hurts.
2. **Bake-read field digest:** fewer re-imports; code change in `track_baker.gd` and a maintenance rule.

## Addendum (story 040 revise, 2026-12-06): `collision_format_version` in `TrackPackage`

- **What was built:** story 040's lead-programmer review (LP4) found that an exported build skips the
  `bake_key` check, so a package with an old collision layout got a generic layout error instead of
  "re-import". The revise added `@export var collision_format_version: int = 0` to
  `src/pipeline/track_package.gd`, set by `track_baker.gd`, and `TrackLoader` refuses a mismatch with
  "collision format_version N, current M; re-import <glb>" (commit b13cf03d).
- **Why it is here:** it adds a field to the package format ADR-0005 §6 lists. Coordinator decision
  under the owner's delegation, for owner review; the ADR text is not edited.
- **Proposed §6 text:** add to the package fields: "`collision_format_version` (int): the
  `TrackCollisionData` format the package was baked with; the loader refuses a mismatch and names a
  re-import."
- **Consequences:** every `.track.res` baked before b13cf03d reads 0 and is refused until re-imported
  (packages are gitignored build outputs). `BAKER_VERSION` was not bumped.
- **Owner choices:** keep the field (Recommended) / drop it and rely on `bake_key` in the editor only.
