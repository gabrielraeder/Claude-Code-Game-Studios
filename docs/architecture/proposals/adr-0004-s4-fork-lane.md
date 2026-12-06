# Proposal: ADR-0004 §4, fork-lane re-assignment in `CourseProgress`

**Status:** Proposed — awaiting owner (written by Claude under delegation, 2026-12-05)
**Amends:** `docs/architecture/adr-0004-course-data-format.md` §4 "Progress computation", step 2 (new step 2b), plus one CourseBuilder check (§13/§14) and one Validation Criteria line. The ADR is not edited by this proposal.
**Unblocks:** story 034 AC2 (`production/epics/core-rebuild/story-034-generator-course-equivalence.md`, status Blocked on this proposal).

## Problem

GDD `design/gdd/course-data.md` §3.3.1 says a kart "is assigned to a branch: by being inside that branch's corridor". ADR-0004 §4 only does that **at the fork gate**: crossing gate b picks the next sector with the smallest outside, ties to the lowest link. At a fork mouth both links give outside 0, so main (link 0) wins, and the choice is never revisited (GDD E14 states the tie rule, not a later correction).

Evidence (`production/qa/evidence/core-rebuild-story-034/README.md`, "Branch diagnosis" and "Update 2026-12-05 D2"; `gates_fix/README.md`):
- **Castle village_lane:** the cursor stays on main sectors (98,0), (99,0), (100,0) while the kart drives the branch; once it is more than `lost_distance` (4 m) outside main it goes off course and `s` is held, 3.4 to 7.4 m behind the geometry (`gates_fix/oracle_nofix/bots_castle_circuit_ticks.csv`).
- **Dungeon lava_gap:** branch karts sit in main sectors for up to 290 ticks; **kart 8's lap 2 is refused** because it went off course just before the lava_gap key gate and the key group was never credited. Whether the lap counts depends on a few ticks of timing (`analysis/sensitivity_oracle7_summary.json`).
- **Variant 1** (`gates_fix/proposed_fork_fix/course_tables_v1.cpp.txt`, re-evaluate sibling links of the current start gate, any outside): regressed the solo traces to 5.530 / 14.306 / 7.942 m (tolerance 3.22 m), because a kart past its sector's end gate was moved to a sibling with a smaller along-axis excess.
- **Variant 2** (`course_tables_v2.cpp.txt`, in-span siblings only): unit tests pass, solo back at baseline, bots numbers **byte-identical** to the baseline: it never fires, because by the time the kart leaves the main corridor the cursor has already walked past the fork gate into sectors with no sibling.

So the fix needs the **whole other lane** (fork to merge), not the fork gate's siblings. That is a §4 change.

## Current text (ADR-0004 §4, step 2 and step 3, quoted)

> 2. **Advance or retreat** (bounded by `MAX_SECTOR_STEPS`, a named `const` of 8, which is a safety bound and not tuning):
>    - While t > 1, cross gate b forward: take b's next links and pick the sector with the **smallest outside**. Ties go to the lowest link index.
>    - While t < 0, cross gate a backward: take a's previous links the same way.
>    - Each crossing applies the lap rule (§5).
> 3. **Off course.** If the best outside distance is > `lost_distance`, set `off_course`, hold `s` and `distance`, and credit nothing.

## Proposed text (insert after step 2, before step 3; ready to paste)

> **Lanes (amended v3.5, owner decision YYYY-MM-DD, story 034).** Lanes are **derived at load** from `gate_next` (no stored field; `FORMAT_VERSION` unchanged):
> - A **fork** is a gate F with two or more next links. Its **merge** M is the nearest gate that every path from F reaches (the immediate post-dominator of F in the next-link graph), with paths stopped at group-0 gates. If no such gate exists before group 0, F has no lanes and CourseBuilder prints a WARN line `fork_lanes`.
> - **Lane k of F** is the set of sectors reachable from sector (F, k) without starting at M. A sector inside a nested fork belongs to the lanes of every fork that encloses it.
> - The lane table is computed once per load (O(gates × forks)) and is the same on every PC.
>
> 2b. **Lane re-assignment** (amended v3.5). After step 2 and before step 3, every tick, whether or not `off_course` is set:
>    - **Trigger:** the cursor's sector C lies in a lane of some fork, the kart is inside C's span (0 ≤ t ≤ 1), and C's outside is > 0 (the excess is lateral or vertical only).
>    - **Candidates:** every sector X in the **other** lanes of every fork whose lane contains C, for which the kart is inside X's span (0 ≤ t ≤ 1). A kart past an end plane is a gate crossing (step 2), never a lane change.
>    - **Choice:** the candidate with the smallest outside, if it is **strictly** smaller than C's. Ties between candidates go to the lowest fork gate index, then the lowest lane (link) index, then the lowest (gate, link). A tie with C keeps C.
>    - **Effect:** the cursor moves to X. **No gate is crossed and nothing is credited** (no lap rule, no key). Steps 3 to 7 then run on X: `s` comes from X, `distance` is smoothed by step 5 as usual (not a snap), and off course is judged on X's outside, so a kart held off course on main but inside the branch corridor is recovered here.
>    - **Key credit for branch takers** comes from the normal crossing of the lane's own key gate after the re-assignment. CourseBuilder's check `lane_key_separation` (§13) guarantees the kart is re-assigned before it reaches that gate.
>
> **§13 addition (CourseBuilder, FAIL):** `lane_key_separation`. For every key gate on a lane, the gate's quad moved back along its forward normal by `CourseBuildSettings.lane_key_margin_m` (default 2.0 m, more than 3 ticks at the boosted cart's 35.1 m/s) must have outside > 0 against every in-span sector of the fork's other lanes. A key gate that still overlaps another lane's corridor could be crossed while the cursor is on the other lane, and the key would be lost.
>
> **Validation Criteria addition:** "A kart driving a branch from the fork is on a branch sector before it reaches the branch's first key gate, on every fork of both generator tracks (story 034 oracle); the solo traces keep their story 034 baseline; bots_dungeon_depths lap counts match the golden exactly."

GDD §3.3.1 and E14 would then need one sentence each ("and re-assigned while it is inside another lane's corridor, ADR-0004 §4 step 2b"); that is a GDD edit for the game designer, not part of this proposal.

## Schema decision: lane table derived at load, not stored

| | Derived at load (proposed) | Stored in `CourseData` |
|---|---|---|
| Schema | unchanged | new CSR arrays (`fork_lane_start`, `lane_sector_gate/link`), `FORMAT_VERSION` bump |
| Packages | still valid except via the new builder check | every package stale (`FORMAT_VERSION` is a `bake_key` input) |
| Truth | one function of `gate_next`, so it cannot disagree with the links | a second copy that the load check must verify against `gate_next` anyway |
| Cost | O(gates × forks) once per load, under 1 ms for 263 gates | none at load |

Storing it buys nothing the load check would not have to recompute, so derive it.

## Consequences

- **Code:** native `course_tables.cpp` gains the lane derivation in `load_course` and step 2b after `walk_sectors`; GDScript `CourseBuilder` gains `lane_key_separation` and the `fork_lanes` WARN; `CourseBuildSettings.lane_key_margin_m` (data). Any change to CourseBuilder output bumps `BUILDER_VERSION` (ADR-0005 §6 rule), so packages re-import once.
- **Tests:** the 4 native unit tests in `proposed_fork_fix/course_progress_tests.patch` adapted to lanes (a kart re-assigned two gates past the fork; a kart past an end plane not re-assigned; tie keeps the current sector; no key credited by the switch); the two intended failures in `tests/integration/course/` (`test_fixture_branch_drive_from_main_follows_the_linear_branch_s`, `test_real_tracks_lap_counts_match_exactly`) must pass; the story 033 bench gains a fork case.
- **Performance:** the rule runs only when the cursor is in a lane with outside > 0. Worst case is one sector evaluation per other-lane sector: 50 on Castle, 75 on Dungeon, about 75 × 12 karts of plane distances. The story 033 bench had 66 µs of headroom (84 of 150 µs); if the bench shows the fork case over budget, filter candidates to sectors whose `gate_s` range overlaps `s ± lost_distance` (an implementation choice, no ADR change).
- **Golden hash:** progress does not feed the frozen kart, so the golden traces and hash should stay unchanged; the regression's trace compare must confirm it.
- **Risk:** the real tracks' key gates on lanes might fail `lane_key_separation`. Dungeon lava_gap is the one to measure first; a FAIL means moving that gate on the extractor side, which must keep its `gate_s` within the story 034 tolerance.

## Alternatives considered

1. **Sibling re-evaluation at the fork gate only** (story 034 D2, variants 1 and 2): measured, does not reach the defect or regresses solo traces.
2. **Credit skipped key groups on a lane switch** (instead of the separation check): robust to late switches, but a switch is a jump between corridors, and crediting a key on a jump reopens the cut the key groups exist to refuse. Rejected unless the separation check proves impossible to author.
3. **Narrow the gates at forks** (authoring only): the corridor is wide at the mouth by design (both roads are legal there), and the earlier gate-width runs (`oracle6`, `oracle7`) show lap counts flipping with a 1 m width change. Fragile.
4. **Stored lane table** (above): rejected for duplication and the format bump.

## Owner choices

1. **Lane rule as written, derived at load (Recommended):** fixes the defect with no schema change; costs a new builder check that may move one Dungeon gate.
2. **Lane rule plus key credit on switch:** no authoring constraint; weakens the anti-cut guarantee.
3. **Stored lane table:** same behaviour, schema bump and full re-import.
