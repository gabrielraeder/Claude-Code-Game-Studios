# Story 013 LP-CODE-REVIEW and test pass (2026-11-24): CONCERNS

No correctness bug in the AC-6, AC-7 or AC-8 paths, and the push-out numbers match the GDD. Fix the following before close.

## Fixes
1. **Split `run_wall_phase` (kart_body.cpp:167-274).** It runs about 107 lines with complexity around 25, against a limit of 40 lines and complexity 10. Split it into `resolve_resting`, `resolve_guard`, `push_out` and `slide_blocked`, then run the tests.
2. **Missing `wall_attr < 0` guard (story note).** Substitute the default attribute, or document in the story and header that story 014 owns it. Say what "normal unreliable" does here.
3. **Resting checked before the guard (GDD says guard first).** This needs owner sign-off and a GDD amendment to 3.1.6. Test the boundary.
4. **Shared per-tick push-out budget.** This needs owner sign-off and a GDD edit. Document that a budget stop drops that tick's motion.
5. **Resting on wall A while driving into wall B.** The kart can pop up to about 0.43 m. Add a test, and record it as a known limit.
6. **Zero motion length.** Guard `len > WALL_MOTION_EPSILON` before computing `dir` (kart_body.cpp:257).
7. **Faces with |n_h| < 0.3 that a sweep touches or blocks.** Add a counter or an event, a test, and an E-11 note.
8. **Optional:** use the double `n_flat_len` in the depth division.
9. **Stale comment at :318.** The wall-slide grip work belongs to story 014.
10. **Event bits 8-10:** confirm against the ADR-0003 event table. Document whether counters reset per race. Confirm `collision_usec` resets at `begin_tick` and never feeds the hash.
11. **Tech debt:** `speed` stays untouched near walls until story 014.
12. **The timing test is vacuous.**
    - Add a native `collision_calls` counter and assert it equals rays plus sweeps, or assert `get_wall_sweeps()` and require `debug_body`.
    - Drop the `> 0` timing assertion.

## Test gaps
- **Slope and edge:** assert the exact cleared position, so that dropping `+ skin` fails.
- **Third tick:** add one to show the kart is stable and silent after clearing.
- **Deep corner:** state the "2 sweeps" claim honestly.
- **Faces near |n_h| = 0.3:** add faces at 0.25 and 0.35.
- **Untested branches:**
  - mover walls (`collider_velocity`, `EV_DEPEN_MOVER`);
  - the `!usable` branches;
  - a flush wall-top;
  - depth at 0.019 and 0.021;
  - zero-length motion.
- **Determinism:** `place()`, then re-run on the same body.

## Mutations to run (expect each to fail a test)
1. `>=` to `>` at :182.
2. Touch treated as a block at :248.
3. Drop `+ skin` at :229.
4. Reset `push_left` per sweep.
5. Divide by 1 at :229.
6. Resting threshold `<` or `<= 0` at :207.
7. Swap the guard and resting order. Expected to show the gap.
8. `WALL_NORMAL_MIN` at 0.2 or 0.4. Expected to show the gap.
9. Remove `!usable` at :220.
10. Delete the velocity removal at :162-164.
11. Remove the stamp at :192. Expected to show the gap.
12. Remove `must_sweep = true` at :245.
13. Remove the `wanted > pushed` stop at :236-240.
14. Invert `usable` at :210 and :251.
