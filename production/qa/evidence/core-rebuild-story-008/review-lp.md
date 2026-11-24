# Story 008: LP-CODE-REVIEW with test-coverage pass (2026-11-24): CONCERNS

The mesh is credible, and the claimed numbers match the evidence: 84,363 / 80,996 triangles, bake exit 0, 0 unexpected edges, 12/12 tests. The four acceptance criteria are met in letter.

## Findings to fix (round 10)
1. **Equivalence does not gate.** About 18% of wall samples sit in rows that are not held: opening 895, junction 1,181 and no-barrier 2 samples, with 268, 1,044 and 2 misses. These rows are checked against nothing (`tools/spline_mesh_equivalence.gd:430-447, 505-511`).
   - For each such row, report the misses against the frozen barrier, with a stated rationale per row.
   - Add a closure check.
   - The run exits non-zero only for residues not on an explicit allow-list (sample id + jump + reason).
2. **The "FROZEN DISCONTINUITY" verdict is a threshold label, not a proof** (`:490-512`). It shows the frozen game jumps, but not that the mesh is right.
   - Reword it to "step-position residue".
   - Record the jump, the step-line offset and the local leaf size.
   - Gate it through the allow-list.
3. **The 0.001 m probe turns the wall row into a ray test** (`:51`).
   - Keep 0.001 for the offset row.
   - Add a non-gating kart-radius row and a `wall_at` diagnostic row.
4. **The watertightness evidence is partly self-referential** (`tools/legacy_test_bake.gd:1293-1345`). Step and outer edges are exempt from the edge count, and the seam probes come from the bake's own cut points.
   - Add an independent dense per-level footprint ray sweep.
   - Add a wall-chord closure probe with 1 mm tolerance.
5. **Maintainability.** `bake_doc` is 154 lines, and `_deck_tri`, `_bake_deck`, `_deck_leaf` and `BakePath.nearest` are each over 40 lines. The depth-5 fold gaps have no known root cause. Logged as tech debt; the fix is to split the file before story 034 and add a REFINE_DEPTH sweep canary.
6. **`legacy_bake_tri_dump` is missing from `legacy_paths`** (`tools/core_greps.sh:127`). Re-capture the real and planted-fail evidence afterwards.
7. **`core_greps` does not scan `project.godot` autoloads** for the legacy tools. Add a one-line check.
8. **The determinism test covers the fixture only** (`tests/integration/collision/generator_bake_test.gd:339-344`). Extend it to movers and the seam fixture, and print a mesh hash line for the real tracks.
9. **`bake_run.txt` prints wall-clock time in the BAKED lines.** Move timing to its own line so runs can be diffed.
10. **The `core_greps` evidence is stale** (11-22, while the script changed on 11-24). Re-capture it.

## Test gaps
- **AC1 extractor:**
  - no re-runnable test;
  - no JSON byte-identity check across two runs;
  - no mover-keys check.
- **AC2 consumer 1:** the fixture covers only the barrel mover. Not covered:
  - portcullis, drawbridge and cart movers;
  - a multi-level overlap;
  - a ramp on a bank;
  - wall openings;
  - surface-id counts and locations.
- **AC3 equivalence:**
  - no test asserts the numbers;
  - the wall check is never shown failing when a wall is absent;
  - the open-edge band has 15 out-of-tolerance samples (max 0.133 m) with no explanation.
- **AC4 boundary:** the evidence predates the last script edit.

## Carried to story 026 (owner awareness)
- Dungeon `mine_rail` `floor_drag_mult`.
- E-25: the surface id at a shared vertex.
- Walls dropped in junction corridors.
- Kart sphere contact on doubled overlap layers.
- Centroid-classified triangles: 3 on Castle, 7 on Dungeon.
