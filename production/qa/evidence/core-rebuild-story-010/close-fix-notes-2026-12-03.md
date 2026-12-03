# Story 010 close pass, 2026-12-03 (owner-approved fixes)

## Surface tie-break (GDD 3.1.8, E-15)

On a surface-id tie among the ground hits, the lowest probe index now wins (it was the hit nearest the centre of mass). The support is still the hit nearest the centre of mass.

Test that tells the rules apart: `test_surface_id_tie_ignores_which_probe_is_nearest_the_centre_of_mass` (kart 0.3 m right of centre: probe 1 is the nearest hit, probe 0 the lowest index). It failed on the old code (expected 7, got 42) and passes now.

## Golden run hash (`GOLDEN_RUN_SHA256`, `tests/unit/race/race_sim_drive_wiring_test.gd`)

It did NOT change. Proof: the kart and race suites ran in four builds, and `race_sim_drive_wiring_test` passed in all four:

| build | tie-break | nudge clear | golden hash test |
|---|---|---|---|
| both fixes (first fixed build, `c1`) | lowest index | cleared | passed |
| M20 (`close-fix-m20-*`) | nearest hit (old rule) | cleared | passed |
| M18 (`../core-rebuild-story-013/close-fix-m18-*`) | lowest index | not cleared (old behaviour) | passed |
| final gates (`close-fix-unit-2026-12-03.txt`) | lowest index | cleared | passed |

So the golden run has no surface-id tie and no resting-then-push-out tick; neither fix reaches it. No re-pin.

## Deliberate breaks of the new tests (each build plus kart and race suites)

| id | break | failing test | verdict |
|---|---|---|---|
| M20 | tie-break back to the nearest hit | test_surface_id_tie_ignores_which_probe_is_nearest_the_centre_of_mass | caught |
| M21 | feed-forward clamp removed | test_feed_forward_is_clamped_to_ride_max_target_speed | caught |
| M22 | feed-forward no longer checks that the ray set is unchanged | test_feed_forward_is_zero_on_a_tick_where_the_set_of_hit_rays_changes | caught |

Logs: `close-fix-m20-*`, `close-fix-m21-*`, `close-fix-m22-*` in this folder.

## Should-fix tests

- AC-10: `ride_offset` is checked in [0, 0.3] on every tick of the 0.2 m drop, against a 0.3 constant (the data value is asserted equal to it).
- Feed-forward: clamp (rising platform 36 m/s, ride velocity 25.275 clamped, 29.475 unclamped), follow below the clamp (20 m/s), and rate 0 when the ray set changes (2 rays then 4).
- E-20: `test_pose_with_a_heading_just_above_the_epsilon_keeps_its_heading`. The `last_heading` fallback inside the step cannot be reached through the bound API (`place()` refuses a heading that projects to nothing, and the step rebuilds an orthonormal basis every tick), so the branch itself has no test. The lower (negative) clamp is also unreachable: a drop that stays under `air_takeoff_gap` (0.45 m) is at most 27 m/s, below the 30 m/s clamp.
- `ride_offset` comment in `kart_body.cpp`: write-only inside the step; the spring input is the re-measured gap.
