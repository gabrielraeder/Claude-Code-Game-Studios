# Story 011 LP-CODE-REVIEW and test pass (2026-11-24): CONCERNS (no correctness bug)

The speed law follows GDD §4.2 and the frozen `kart_sim.gd` line by line. It is deterministic and allocation-free.

## Findings
1. **`clamp_d` passes NaN through** (`drive_state.cpp:38-39`), and `drive_native` does not check a non-finite dt. Make both NaN-safe (same idea as engine D2).
2. **The AC-21 literal rule** (`core_greps.sh:314-335`) has gaps:
   - Also assert that `DriveState::drive_native` is defined inside the PER_TICK region.
   - The awk token regex misses `.5` and hex literals.
   - Keep a planted-literal negative run.
3. **The surface id is a `drive()` argument**, not `snapshot.surface_id`. Record the deviation, and give story 012 an acceptance criterion for the snapshot-to-DriveSnapshot copy.
4. **`reset()` zeroes `unknown_surface_count`.** Keep it across reset and add a separate clear (same as engine A7).
5. **GDD AC-3 does not state "throttle held".** This is an owner clarification; it is on the morning list.
6. **Record `floor_drag_mult`** as a known divergence under GDD D6.

## Test gaps, in priority order
1. Pin the first-tick drop on grass (about 0.49) so it fails if `overspeed_decel` is used. Add a case where `overspeed_decel` is the correct one.
2. Coast: Cart from 26 to 0 with no input in 5.2 s ± 1 tick. Also test no coast while boosting and no coast while braking.
3. Input clamping: throttle above 1, throttle below 0, steer beyond ±1.
4. Non-finite input at `drive_native`.
5. `reset()` behaviour: boost, snapshot and intent are cleared, and the counter is kept. A reset object replays the same stream.
6. A fixture with non-contiguous or shuffled surface ids, to prove the id-to-row mapping.
7. AC-22: a third run on a reset object, a stored golden stream, and air ticks included.
8. Boost: a boost ending mid-run, `boost_ignores = false`, and the Bike boost rise time (0.160 s).
9. Pin the exact tick goldens (112, 83, 13, 31) alongside ±1 tick.
10. AC-5: slope with throttle 0, at the cap, and with a boost.
11. Minor:
    - The literal inputs in test bodies (`sin(i*0.1)`) go against the no-inline-data rule.
    - The integer-division warning.
