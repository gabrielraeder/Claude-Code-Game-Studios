# Proposal: ADR-0003 §7, kart-vs-kart contact tests all pairs

**Status:** Accepted (owner, 2026-12-13: wording approved; direction chosen 2026-12-11, "check all pairs", fixed inside story 050). Applied as ADR-0003 v6 on 2026-12-13 by the coordinator, with the follow-on wording below.
**Amends:** `docs/architecture/adr-0003-kart-physics-model.md`:
- §7 "Kart-vs-kart contact", the list "Broadphase on course distance" (lines 414-430);
- the v5 header line 19, Summary line 86, §4 table line 247;
- Alternative 7 (lines 751-752), Risks (lines 778-781), GDD Requirements lines 793 and 801, Performance line 813, Validation lines 856 and 869.

Line numbers are as of the proposal; the ADR is edited (v6).
**Supersedes in part:** `adr-0003-s7-off-course-contact-key.md` (Accepted 2026-12-10). Its unkeyed-kart rule becomes moot in shipped play, because every kart is now tested against every kart. The rule still describes the debug cull.
**Affects:** story 050 (commits 67a1d4b8 and a0c6f716); `native/src/kart/kart_contact_solver.{h,cpp}`; follow-on wording in ADR-0004, ADR-0006, ADR-0007, `architecture.md` and the kart-physics GDD (listed at the end).

## Problem

§7 culled kart pairs by course distance. A pair became a candidate only when the two karts' `distance mod lap` keys were within a window of 4.7 m. That window assumes `s` advances about one unit per world metre where two karts can touch, and that assumption fails across the inside of a tight corner. On Castle Circuit, two karts 2.1 to 2.7 m apart (within contact reach) can differ by up to 28.2 m in key.

Measured in story 050 (`production/qa/evidence/core-rebuild-story-050/castle/corner/summary.txt`):

- **Sweep, native key.** 104,412 on-course poses and 6,359,837 pairs within reach were checked. **78,286 pairs were missed**, at 12 sites. The worst key gap was 28.248 m against the 4.7 m window, 6.0 times the window.
- **Runtime, the 5 worst sites.** Two karts were placed touching. The broadphase found **0** hits and all pairs found **1** at every site, and the snapshots diverged on the next tick: one kart drives through the other.
- **Lining up with I18.** The sites match the ADR-0005 I18 edge-ratio WARN sectors (up to 45.7, against the 1.74 the window allows). I18 is a warning by design, so the import never stopped this.

## Decision (owner, 2026-12-11)

Test **all 66 pairs** every tick, on every track. No course-distance cull ships.

Cost, measured in story 050 (`castle/allpairs/`, debug DLL; `step_contact()` timed over 1 200 ticks after GO, 3 processes per case):

| Case | All pairs, p95 | Old cull, p95 |
|---|---|---|
| Castle race | 4-5 µs | 2 µs |
| Castle ram on the grid | 4-5 µs | 3 µs |
| Castle, all 12 stacked, 66 hits every tick | 4-6 µs | 5-6 µs |
| Test track, all cases | 3-5 µs | 2-5 µs |
| 32 karts stacked on flat ground, 496 hits every tick (2026-12-13, `castle/review/bench/`) | 28-35 µs | not run |

- The worst p95 is **6 µs against the 0.2 ms (200 µs) budget**; p99 is at most 9 µs.
- Alternative 7 was rejected on the frozen game's 0.28 ms for 132 ordered pairs. That figure no longer applies: the new solver resolves each pair once, in one pass, with no wall re-clamps.

The resolution order does not change: pairs are walked in ascending `(i, j)` slot order, as before. No pinned trace or snapshot changed, and the golden hash is unchanged.

## Proposed text (ready to paste)

**Line 19** (v5 header), replaced:

> - §7 an off-course, unlocated or relocated kart has no broadphase key (`adr-0003-s7-off-course-contact-key.md`, story 050 D5); since v6 that key feeds only the debug cull (§7, "Which pairs").

**New v6 header note**, added after the v5 notes:

> This is **v6** (2026-12-13). §7 now tests all pairs; the course-distance cull is a debug seam only (`proposals/adr-0003-s7-all-pairs-contact.md`; owner decision 2026-12-11, story 050).

**Line 86** (Summary), replaced:

> - kart-vs-kart contact over all pairs (66 for 12 karts), with the snapshot written after contact;

**Line 247** (§4 table, `step_bodies()` row), the last sentence replaced:

> Progress stays before contact: contact reads no progress since v6, but ranking, the wire and the debug cull do (§7).

**Lines 414-430** (§7 "Broadphase on course distance", items 1-5), replaced by:

> - **All pairs** (v6; owner decision 2026-12-11, `proposals/adr-0003-s7-all-pairs-contact.md`):
>   1. Every pair `(i, j)` with i < j is a candidate each tick: 66 pairs for 12 karts. The two-remote skip above still applies.
>   2. Candidates are resolved in ascending `(i, j)` order, for determinism (ADR-0001 §6).
>   3. Karts excluded by the `contact_eligible` mask are skipped. The mask is set by the composition root. A kart is excluded (mask 0) when it is:
>      - **STALE** (disconnected);
>      - **EMPTY** (an unfilled slot);
>      - remote and extrapolated past `contact_extrapolation_max` (0.1 s, a `NetConfig` value owned by ADR-0006);
>      - in the body's frozen mode (§8), which covers sinking, falling and respawning karts.
>   4. **Why not a course-distance broadphase.** It keyed karts on `distance mod lap` within a window of `2 × max(bump_half_length + bump_radius) + broadphase_margin` (4.7 m). Across the inside of a tight corner, two touching karts are up to 28 m apart in `s`. Castle Circuit missed 78 286 pairs at 12 sites (story 050). A window that held there would be about 30 m, which culls almost nothing. All pairs cost a worst p95 of 6 µs against the 0.2 ms budget.
>   5. **Capacity.** The solver captures up to 32 slots (`CONTACT_MAX_KARTS`): at most 496 pairs, one 64-bit mask per slot. `candidates()` counts every captured pair except remote-remote, 66 for a full 12-kart grid. 32 karts were measured too: 32 karts stacked within 1.1 m, all 496 pairs hitting every tick, p95 at most 34.9 µs over 3 runs (story 050 review fixes, `castle/review/bench/`; RaceSim built directly on flat ground, because RaceMain allows only the course's 12 grid poses).
>   6. **Debug cull.** The old cull stays behind `RaceSim.debug_set_broadphase(true)`, for tests of the key itself: lap wrap, unkeyed karts, `self_crossing`. It is off in every shipped build. The key rules it uses are the v5 text, kept in `proposals/adr-0003-s7-off-course-contact-key.md`. `self_crossing` and `broadphase_margin` have no effect on shipped contact. The debug cull, its key work per tick and these two fields are to be removed when story 050's corner evidence is no longer needed (tech-debt entry at the story 050 close).

**Lines 751-752** (Alternative 7), retitled and replaced:

> ### Alternative 7: All 66 pairs, no broadphase. **Chosen in v6**
> - First rejected on the frozen game's 0.28 ms for 132 ordered pairs. The new solver measures a worst p95 of 6 µs for 66 pairs (story 050, `castle/allpairs/`), and the course-distance broadphase it was rejected for misses contacts on real corners (§7 item 4).

**Lines 778-781** (Risks), replaced:

> - **Closed: broadphase misses.** All pairs are tested (v6). The story 022 brute-force cross-check compares the shipped path with all pairs; it keeps a corner case on Castle (story 050).
> - **Contact cost grows with kart count.** 66 pairs at 12 karts is about 6 µs p95. A mode with many more karts would need a spatial broadphase on world position, never on course distance.

**Line 793** (GDD Requirements, Kart Physics row), the phrase "course-distance broadphase with owner-authoritative contact" becomes "all-pairs owner-authoritative contact".

**Line 801** (Performance Budgets row), "broadphase" becomes "all pairs, measured 6 µs p95".

**Line 813** (Performance Implications, CPU contact), replaced:

> - **CPU, kart-vs-kart contact (budget 0.2 ms p95):** the frozen contacts cost 1.88 ms mean (47% of the tick), of which 1.52 ms was separation passes with wall re-clamps. The new solver has one pass and no re-clamps, and it tests all 66 pairs. Measured p95 is 3-6 µs on Castle and the test track, including 12 stacked karts with 66 hits every tick (story 050, debug DLL).

**Line 856** (Validation), replaced:

> - the remote kart is tested at the pose sampled at the drawn time; its sampled `distance` feeds ranking and the debug cull, not shipped contact;

**Line 869** (Validation), replaced:

> - shipped contact finds the same pairs as brute force over a 12-kart race and at Castle's worst corner sites (zero misses);

## Follow-on wording elsewhere (coordinator, after approval)

These lines say that contact or the broadphase reads course distance. Each becomes "the debug contact cull" or is dropped:

- **ADR-0007:** line 173 (`step_contact` row, "the broadphase sorts by `CourseProgress`") and line 177 ("Progress runs before contact because the contact broadphase sorts by `CourseProgress` distance").
- **ADR-0004:** line 82 ("the kart-pair broadphase" in the list of `distance` uses), line 311 ("Kart-pair broadphase"), line 653 (Performance Budgets row) and the `self_crossing` flag at line 91. The flag now affects only the debug cull; keep it, or retire it in a later version.
- **ADR-0006:** lines 298-302 and 612 (the remote broadphase `distance` sample). The sample still feeds ranking, so only the word "broadphase" changes.
- **`docs/architecture/architecture.md`:** line 294 ("Kart-vs-kart contact (broadphase on route distance)") becomes "Kart-vs-kart contact (all pairs)".
- **GDD `design/gdd/kart-physics.md`:**
  - lines 326-327 (§3.1.11 broadphase) and line 650 (§4.17, `W_bp`) become "all pairs";
  - line 691 (E-27): the risk is closed;
  - line 709 (Course Data dependency): `distance` is no longer used for contact;
  - line 770 (`broadphase_margin` tuning knob): debug only.
- **Code comments** that still describe the shipped broadphase: `native/src/race/race_sim.h` (the `set_remote` and `broadphase_key` docs), `native/src/race/race_sim.cpp` (around lines 1165, 1171, 1235, 1297), and `src/race_main.gd:33` (the `self_crossing` export doc).

## If the owner rejects this wording

Story 050 stays In Progress. The code stays as committed (all pairs), because the owner chose that direction. Only the wording changes.
