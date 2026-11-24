# Story 010 review fixes (LP: CONCERNS; engine check: 2 test defects, 10 advisories), 2026-11-24

## Code
1. **LP 1, airborne up.** When `grounded == false` and rays still hit, pick the up target and rate from `grounded`, not from the hit count. In that case use `-gravity.normalized()` at `air_up_smoothing`, and do not overwrite `surface_id`, `support_id` or `ground_normal`, until story 015 re-grounds the body. Add a test.
2. **LP 2, engine A4.** Apply the zero-gravity guard at `kart_body.cpp:243` the same way as at :182.
3. **LP 3, engine A6, feed-forward.**
   - Keep the "[inferred - confirm]" item for the owner.
   - Store a bitmask of hit rays. When the mask changes, set `target_rate = 0`.
   - Compute the rate as the height change along `up` over the same ray set.
   - Add a steady-climb test: `ride_offset` stays near 0 with no lag.
4. **LP 4, LP 5.** State in the header and in story 012's notes:
   - The body does not re-ground until story 015, so do not wire it into the race before then.
   - RaceSim must call `clear_events()` once per tick, before `step`.
5. **Engine A1.** Use `Math::PI` from `math_defs.hpp` in place of `std::acos(-1.0)`.
6. **Engine A2.** Carry the heading along with up: apply the same rotation to the heading during smoothing. Also project the fallback.
7. **Engine A3.** `place()` refuses a degenerate basis with `ERR_FAIL_COND_MSG(flat.length() < HEADING_EPSILON)`, and resets `ray_hits` and `hit_valid`.
8. **Engine A5.** Add a ride-settle test near (1500, 0, 1500). If it jitters, compute the gap and the contact delta relative to the kart position.
9. **Engine A7.** `write_row`: cast each element to `(float)`, or `static_assert(sizeof(real_t)==sizeof(float))`.
10. **Engine A8.** Document in `step_intent` that RaceSim validates once at setup, and that the guards are preconditions that never fire in a correct run.
11. **Engine A9.** `is_built()` returns `built && cursor.is_valid() && cursor->is_built()`.
12. **Engine A10.** Document that `smooth_up` passes NaN through.

## Tests
- **LP A.** Assert the physical gap each tick, not the clamped `ride_offset`. Add a 0.3 to 0.45 gap case that clamps to 0.3 without takeoff, and a case with the kart sunk below the plane.
- **LP B.** Use non-zero surface ids, with a 3-versus-1 majority and a tie case.
- **LP C.**
  - Assert at `cross_tick + 15`, using `z > 0.75` (all probes clear).
  - Pin the first ticks to 0.15 and 0.0975.
  - Add a single-overshoot check.
- **LP D.** Steady-climb feed-forward test (see code item 3).
- **LP E.** A small test of takeoff by gap.
- **LP F.**
  - Partial ray hits (1 to 3 of 4).
  - The Bike's 2-ray case.
  - A `SURFACE_NONE` hit counts as a miss.
  - No stale hit is reused.
- **LP G.** Assert the heading advanced by the yaw rate. Sample every tick in the 36,000-tick run.
- **LP H.**
  - Bank and uphill on the Bike as well.
  - A determinism test: two runs give bit-equal state.
- **Engine D1.** One refusal test per bound method (`set_gravity`, `clear_events`, `snapshot_row`, and the 15 getters).
- **Engine D2.** Dispose in `after_test()`, tracking the body and the query.
- Wrap `KartBody.new().get_tick()` in `assert_error`.

## Process
- Re-run the parse check with `.claude/scripts/godot-parse-check.gd`, not `--check-only`, and keep the output.
- Reconcile `STATE.md`.
- Attribute every regression failure, or re-run regression once story 011's files are in.
