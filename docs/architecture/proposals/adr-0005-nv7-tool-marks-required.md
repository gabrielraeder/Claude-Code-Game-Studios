# Proposal: ADR-0005 NV-7, `@tool` marks are required, not insurance

**Status:** Proposed — awaiting owner (written by Claude under delegation, 2026-12-06)
**Amends:** `docs/architecture/adr-0005-blender-track-pipeline.md`, the NV-7 row of the verification table (line 77 on 2026-12-06). The ADR is not edited by this proposal.
**Affects:** story 041 (fresh-clone import, In Progress on 2026-12-06); any later story that adds a script the baker touches.

## Problem

The NV-7 row says the `@tool` marks on the scripts the baker touches are "only cheap insurance" for the fresh-clone case, and ends: "If NV-15 passes without `@tool`, drop the marks".

Story 041 ran NV-15 on a real `git clone`, in three versions (evidence `production/qa/evidence/core-rebuild-story-041/nv15/`):
- A, the clone as git makes it: one `--import` registers the scripts, bakes `test_track.track.res`, and TrackLoader loads it.
- B, the same with `.godot/` moved out: the same result.
- C, the same with every `@tool` line removed from `src/core` and `src/data`: the import fails with `SCRIPT ERROR: Nonexistent function 'type_of' in base 'Resource (SurfaceSet)'`, prints `RESULT FAIL 0 fail, 3 not assessed`, and saves no package.

So NV-15 does **not** pass without `@tool`. Since the import runs inside the editor, the data scripts' instance methods need `@tool` there. The earlier probe ran in a project whose scripts were already registered, which is why it saw no failure. The condition in the row ("if NV-15 passes without `@tool`, drop the marks") is now settled: keep them.

## Current text (ADR-0005 NV-7 row, quoted)

> **VERIFIED (probe):** instance methods of non-`@tool` data scripts run from the post-import script, so `@tool` is not required for that. **Decision kept:** every script the baker touches is still marked `@tool` (...), only as cheap insurance for the fresh-clone case (NV-15), where script classes are not yet registered. (...) Story 024 proves it on a clean clone in CI. If NV-15 passes without `@tool`, drop the marks

## Proposed text (ready to paste)

> **VERIFIED (story 041, clean clone, 2026-12-06): `@tool` is required.** On a fresh `git clone`, a headless `--import` with the marks removed from `src/core` and `src/data` fails (`Nonexistent function 'type_of' in base 'Resource (SurfaceSet)'`) and saves no package; with the marks it bakes and loads in one pass (NV-15). The earlier probe ran in an already-registered project and did not show this. **Rule:** every script the baker touches is marked `@tool` (`src/core/course/*`, `src/data/surface_set.gd`, `surface_type.gd`, `wall_attr_set.gd`, and any script added to that set later; additive per ADR-0001 §9), and the post-import script loads them by `preload("res://…")` path, not by `class_name`. `tools/ci/fresh_clone_import.sh` checks it on every change to the pipeline.

## Consequences

- **Code:** none. The marks are already there.
- **Guard (optional, at the owner's call):** a `core_greps.sh` rule that fails when a script under `src/core/course/` or the three `src/data` files loses its `@tool` line. This is cheap, and it turns the variant C failure into a named rule instead of an import failure.
- **Schema, `bake_key`, golden hash:** unaffected.

## Alternatives considered

1. **Leave the row as is:** its "drop the marks" condition invites someone to remove them, and the import then breaks on a clean clone only. Rejected.
2. **A `@tool` adapter for the data scripts (the row's fallback column):** not needed while every script can be `@tool`.
