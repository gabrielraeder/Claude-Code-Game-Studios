# Proposal: ADR-0003 §7, an off-course kart has no broadphase key

**Status:** Proposed — awaiting owner (written by Claude under delegation, 2026-12-10; story 050 deviation D5)
**Amends:** `docs/architecture/adr-0003-kart-physics-model.md` §7 "Kart-vs-kart contact" (heading line 390), list "Broadphase on course distance", step 1 (lines 403-405) and step 4 (lines 413-414). Alternative 7 (lines 722-723) is cited, not changed. The ADR is not edited by this proposal.
**Affects:** story 050 (`RaceSim::hook_contact` keys local slots; its brute-force cross-check in `tests/integration/race/race_tick_order_test.gd` fails without this); `native/src/race/race_sim.cpp` `hook_contact`; `native/src/kart/kart_contact_solver.cpp` (unchanged: it already treats a non-finite key as unkeyed); ADR-0004 §4 step 3 (line 243, read only); the remote-key work of story 023/046 (see "Remote karts").

## Problem

§7 keys the broadphase on course distance: the `distance` from the kart's `CourseProgress`, reduced modulo the lap length. ADR-0004 §4 step 3 (line 243) has `CourseProgress` **hold `s` and `distance`** while a kart is `off_course`, that is, outside the gate-to-gate sectors by more than `lost_distance` (4.0 m). So while a kart is off course its key is stale: it stays where the kart left the sectors while the kart keeps moving. Two karts can then touch in the world while their keys are far apart, and the broadphase misses the contact.

§7 step 4 already says "karts with invalid progress (off course, flying, or relocated this tick) are tested against all others", but it does not say how the solver learns that a kart is off course. Step 1 says the key **is** the `CourseProgress` distance, and a held distance is finite, so a faithful implementation of step 1 passes the held value and step 4 never fires.

Measured in story 050 (`production/qa/evidence/core-rebuild-story-050/diag-contact-miss-progress.txt`; handover notes of the third agent):

- **Test track** (4 gates, lap 682.26 m). The grid (x ±1.5, z 3 to 23) and the first straight lie on the road but outside the straight sector quads (half width 7 m). Grid outside distances for slots 0-11 are 0, 0, 3.37, 0.58, 7.98, 5.29, 12.36, 9.74, 16.54, 14.0, 20.58 and 18.11 m, so slots 4, 6, 8, 10 and 11 start `off_course` and their `distance` is held from tick 1.
- Slot 6 drives from z 13.63 to z 13.42 over ticks 270-272 while its distance stays -26.8385; it regains the course at z about 3.7 (tick 320) and leaves it again at z about -11 (sector 0→1 is a diagonal).
- From tick 270 a brute-force all-pairs check finds **2-6 hits per tick and the broadphase finds 0** (7 candidate pairs out of 66).
- A standalone `CourseRuntime`/`CourseProgress` fed the same positions reproduces RaceSim's `PROG_DISTANCE` on every tick, so the RaceSim wiring is faithful. The miss is in the rule, not the code.
- The same happens on any course for karts that fly over or cut across an infield, or leave the road anywhere sectors do not cover: there, a kart is off course by design and two such karts can meet.

## Current text (ADR-0003 §7, quoted)

> - **Broadphase on course distance:**
>   1. The sort key is `distance` modulo the lap length:
>      - for local karts, from their `CourseProgress`;
>      - for remote karts, from the `distance` **sampled at the tick, at the drawn pose**: the remote buffer interpolated at `n × SIM_DT − view_delay`, the same sample as the remote pose (ADR-0004 / ADR-0006). The latest received snapshot's `distance` is about 6 m ahead of the drawn pose and would break the 2 m window.

> 4. Karts with invalid progress (off course, flying, or relocated this tick) are tested against all others.
>    - **All-pairs fallback:** a course that crosses itself at the same height (a figure-eight) is resolved with all pairs. Two karts at the crossing have far-apart `s`, so the broadphase would miss them. The track flag comes from Course Data. Story 022's brute-force cross-check catches a course that needs the flag and does not have it.

And Alternative 7, which bounds the all-pairs cost:

> ### Alternative 7: All 66 pairs, no broadphase
> - **Rejection Reason:** this stays the fallback. Its worst case is near the frozen 0.28 ms for 132 ordered pairs, which is over the 0.2 ms budget.

## Proposed text (ready to paste)

Step 1, local bullet, replaced:

>      - for local karts, from their `CourseProgress`, **only while that progress is valid** (step 4); otherwise the kart has no key;

Step 4, replaced (the All-pairs fallback sub-bullet is unchanged):

> 4. **Unkeyed karts** (amended, owner decision YYYY-MM-DD, story 050 D5). A kart whose `CourseProgress` is `off_course` (ADR-0004 §4 step 3: `s` and `distance` are held, so the held value says nothing about where the kart is), has no located progress yet, or was relocated this tick, is passed to the solver with **no key** (NaN). A remote kart with no sampled `distance` is passed the same way. The solver treats any non-finite key as unkeyed: an unkeyed kart is a candidate against every other kart (the two-remote skip still applies). Flying karts are covered when their progress is held or off course; a grounded kart keeps its key.
>    - **All-pairs fallback:** ... (unchanged) ...

## Consequences

- **Correctness:** an off-course kart is never missed by the broadphase. Keyed karts are unchanged: two on-course karts are still paired by the 2 m window.
- **Cost:** bounded by the number of off-course karts. k unkeyed karts add at most k × 11 − k(k − 1)/2 candidate pairs; the worst case, all 12 off course, is all 66 pairs, which is Alternative 7. Alternative 7 puts that worst case near the frozen 0.28 ms (132 ordered pairs), over the 0.2 ms contact budget; the §Performance Implications per-pair figure (about 0.4 µs, debug) gives about 26 µs for 66 pairs with the new one-pass solver. Neither is measured on the new solver; the story 022/023 contact benchmark should add a "12 off course" case, as ADR-0004 already does for the off-course search. A self-crossing course already pays all 66 pairs every tick, so this is not a new worst case.
- **No schema change, no wire change.** The key is computed per tick from state RaceSim already holds (`CourseProgress.is_off_course()`); the solver already maps a non-finite key to `key_valid = false` (`kart_contact_solver.cpp` `fill`) and remote karts without a sample are already NaN (`race_sim.cpp` `set_remote`).
- **Golden hash:** the regression run (`tools/regression.sh`) has no course, so no slot has progress and the contact path is unchanged; the hash is expected unchanged. Story 050 checks it.
- **Determinism:** the unkeyed set depends only on simulation state; candidate pairs are still resolved in ascending (i, j) order (step 5), so adding candidates does not change the resolve order of pairs that were candidates before.
- **Remote karts (open, not part of this amendment's code):** when story 023/046 supplies remote `distance` at the drawn pose, a remote kart that is off course on its owner's PC carries a held distance too, and the receiver cannot tell (the wire has no `off_course` bit). Until then remote karts are unkeyed and tested against every local kart, so there is no miss today. Closing it later needs either an `off_course` bit in the snapshot (an ADR-0006 wire change) or the receiver running a `CourseProgress` on the sampled pose. To be decided with the remote-distance work.
- **Test:** story 050's brute-force cross-check (`race_tick_order_test.gd`) is the regression test; a mutant that passes the held distance for an off-course slot must fail it.

## Alternatives considered

1. **Densify the gates so the sectors cover the road.** A data rule, not a code change: it fixes the test track's grid and first straight, but it does not cover karts that fly or cut across an infield, which are off course on any course. It may deserve its own import WARN for drivable road outside every sector quad by more than `lost_distance` (ADR-0005, separate proposal if wanted). The test track's gate density (`tools/blender/make_test_track.py`) is left to the owner; it is worth doing as well, because off-course karts also earn no progress.
2. **Key an off-course kart by its nearest sector projection.** Needs a new nearest-sector query per off-course kart per tick (the ADR-0004 full search is rate-limited for cost), and the projection is still wrong across an infield: a kart in the middle of a hairpin projects onto one leg and can touch a kart on the other. Rejected.
3. **All pairs always (Alternative 7).** Never misses, but pays the worst case every tick for every course. The proposed rule pays it only for off-course karts. Rejected, as in the ADR.

## Owner choices

1. **Accept the rule (Recommended);** densify the test track's gates separately at the owner's call.
2. **Accept the rule plus an import WARN** for road outside the sectors (needs an ADR-0005 proposal).
3. **Reject:** story 050's cross-check then fails on the test track until its gates are densified, and the infield/flight case stays open.
