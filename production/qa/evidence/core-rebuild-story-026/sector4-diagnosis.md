# Castle Circuit Bike sector 4: the spin (story 026, owner request 2026-12-05)

Verdict: **a harness artifact (the injection), fixed in the adapter.** Nothing in native/, the bake, golden, trace_pilot or
any tuning changed; sector 4 is not waived.

## What the golden spin is

The golden log has `[item] t=16.47 SPIN kart=0` and `t=19.07 SPIN kart=0` (each `SPINEND ... dur=1.25`). `[item]` is only the
logger (`src/legacy/items/item_manager.gd` `_log_spins` logs any rise of `spin_time`). Both hits sit at s 445.7 and 467.6, on
the barrels' run (`barrel_0..2`, main path 446.37-514.50, hit radius 1.4, `hit_effect spin`, `hit_profile 1`). A frozen
mover spin (`src/legacy/vehicle/kart_sim.gd` `_mover_hit`) is not only `hit()`: it is

    if hit_effect == spin and closing >= spin_min_speed and not is_hit_immune() and hit():
        apply_hit_slowdown(m.hit_profile)    # medium: duration 0.45 s, decel_frac 1.25, min_speed_frac 0.28
        start_hit_immunity()                 # war_bike / armored_cart hit_immunity_time 0.6 s

The first revise injected `hit()` alone, so the rebuilt kart spun with spin drag only and lacked the medium slowdown
(1.25 x 24.96 = 31.2 m/s^2 = 0.52 m/s per tick on top of the drag).

## Speed profile, golden vs both runs (Bike; t = race time)

| t | golden s, speed | hit() only (gate/) | mover hit (gate-waiver/) |
|---|---|---|---|
| 16.467 | 445.66, 24.96 | 445.57, 24.96 | 445.57, 24.96 |
| 16.500 | 446.40, 21.79 | 446.33, 23.86 | 446.32, 23.34 |
| 16.617 | 448.60, 12.56 | 448.72, 17.33 | 448.62, 13.72 |
| 16.917 | 451.28, 3.47 | 452.64, 7.17 | 451.53, 3.71 |
| 17.717 (stopped) | 452.21, 0.00 | 455.32, 0.00 | 452.57, 0.00 |
| 19.067 (2nd hit) | 467.56, 24.63 | 470.67, 16.15 | 467.56, 24.40 |
| 19.317 | 472.95, 6.88 | 475.05, 7.74 | 472.91, 6.76 |
| 20.317 (stopped) | 475.90, 0.00 | 478.05, 2.12 | 475.83, 0.00 |
| 21.517 | 486.86, 21.90 | 489.87, 23.95 | 486.74, 21.83 |
| 22.517 | 511.58, 33.70 | 517.87, 31.30 | 511.60, 33.70 |

- Spin duration: 1.25 s in all three (DriveState `hit()` = frozen `hit()`: spin_time = VehicleStats.spin_time, drift ended
  unpaid, boost 0; spin drag 2.5 and no control while spinning; the same recovery from 0 once control returns).
- With `hit()` only the kart slid 3.1 m further before stopping. The second spin is keyed by golden path distance (467.56),
  so the kart, now 3 m ahead, reached it at t 18.93 instead of 19.07 and was still at 21.65 m/s, not 24.63: the second spin
  started earlier and ended earlier. Net: the sector was 0.25 s short (-3.85 %).
- With the mover hit the stop point is 0.36 m off golden and the second hit lands on the golden tick (19.067, s 467.56).
- Injection point: the first spin fires one tick after the golden onset (the run passes the golden row's distance 0.09 m
  later, so the hit is applied after row 16.483 instead of 16.467). Kept: it is the keying the owner approved (distance along
  the golden path), and one tick is inside every tolerance.

## Fix (adapter only, tests/integration/parity/new_kart_adapter.gd)

`EventInjector.after_tick` now runs the frozen mover-hit sequence through DriveState's own entry points: nothing while
`is_hit_immune()`; else `hit()`, then `apply_hit_slowdown(profile)` and `start_hit_immunity()`. The profile is the spin mover's
`hit_profile`: the extractor JSON does not carry it, so `spin_mover_profiles` reads it as text from
`assets/tracks/<track>/<track>.tres` (no legacy script is loaded) and `spin_profile_at` takes the spin mover whose span is
nearest the golden hit's frozen-frame s (tied movers must agree, else the run stops with exit 2). meta.json `injected` adds
`spin_slowdowns`, `spin_immunities` and `spin_profiles`; the report prints them.

## Result (gate-waiver/, tools/parity/run_parity.sh new-kart)

| trace | sector 4 before | sector 4 now | sector 7 now | lap error now |
|---|---|---|---|---|
| Castle Bike | 0.0385 | 0.0026 | 0.0875 (WAIVED, cap 0.095) | 0.0072 |
| Castle Cart | 0.0148 | 0.0030 | 0.0364 (WAIVED, cap 0.040) | 0.0051 |

Every non-waived sector is within 0.03 (largest: Castle Cart sector 3, 0.0161); the gate passes.
