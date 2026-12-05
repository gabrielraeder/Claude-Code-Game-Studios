# Parity noise floor (core-rebuild story 025)

Headroom ratio: 2.0 (a tolerance sits above its floor when floor x ratio < tolerance).

| metric | self-error (max over traces) | worst trace | AC-P2 tolerance | above floor |
|---|---|---|---|---|
| lap_time | 0.00341 | solo_castle_circuit_bike | rel 0.02 | yes |
| sector_splits | 0.091667 | solo_castle_circuit_bike | rel 0.03 | NO |
| top_speed | 0.000109 | solo_castle_circuit_bike | rel 0.01 | yes |
| drift_boosts | 0.0 | solo_castle_circuit_bike | abs 1 | yes |
| takeoffs | 0.0 | solo_castle_circuit_bike | exact 0 | yes |
| landings | 0.0 | solo_castle_circuit_bike | exact 0 | yes |
| laps | 0.0 | solo_castle_circuit_bike | exact 0 | yes |
| stuck_intervals | 0.0 | solo_castle_circuit_bike | max 0 | yes |

## Pilot compensation (meta.json)

| trace | racing_ticks | guard_hold_ticks | tier_cap_ticks | steer_saturated_ticks | cross_track_rms_m |
|---|---|---|---|---|---|
| solo_castle_circuit_bike | 2683 | 1 | 0 | 784 | 0.50967 |
| solo_castle_circuit_cart | 2584 | 0 | 0 | 652 | 0.180535 |
| solo_dungeon_depths_bike | 2353 | 1 | 1 | 717 | 0.089205 |
| solo_dungeon_depths_cart | 2342 | 0 | 0 | 563 | 0.106485 |

## Injected golden events (story 026, owner decision 2026-12-05)

| trace | start_level | start_press_time_to_go | spins_fired | spins_planned | pad_onsets | pad_ticks | pads_planned |
|---|---|---|---|---|---|---|---|
| solo_castle_circuit_bike | 3 | 0.066667 | 2 | 2 | 1 | 10 | 1 |
| solo_castle_circuit_cart | 3 | 0.066667 | 1 | 1 | 1 | 7 | 1 |
| solo_dungeon_depths_bike | 3 | 0.066667 | 0 | 0 | 3 | 37 | 3 |
| solo_dungeon_depths_cart | 3 | 0.066667 | 0 | 0 | 3 | 35 | 3 |

## solo_castle_circuit_bike

| metric | golden | run | error | within |
|---|---|---|---|---|
| lap_time | [43.983333] | [44.133333] | 0.00341 | yes |
| sector_splits | [4.5, 3.516667, 4.1, 6.5, 6.166667, 4.366667, 4.0, 4.016667, 3.516667, 3.883333] | [4.516667, 3.516667, 4.1, 6.25, 6.233333, 4.3, 4.366667, 3.983333, 3.533333, 3.916667] | 0.091667 | NO |
| top_speed | 33.696 | 33.699677 | 0.000109 | yes |
| drift_boosts | {"1": [12, 1, 0]} | {"1": [12, 1, 0]} | 0.0 | yes |
| takeoffs | 1 | 1 | 0.0 | yes |
| landings | 1 | 1 | 0.0 | yes |
| laps | 1 | 1 | 0.0 | yes |
| stuck_intervals | 0 | 0 | 0.0 | yes |

## solo_castle_circuit_cart

| metric | golden | run | error | within |
|---|---|---|---|---|
| lap_time | [42.266667] | [42.4] | 0.003155 | yes |
| sector_splits | [4.383333, 3.866667, 4.15, 4.766667, 5.633333, 4.483333, 4.116667, 4.016667, 3.5, 4.016667] | [4.383333, 3.866667, 4.216667, 4.75, 5.55, 4.466667, 4.266667, 4.033333, 3.5, 4.033333] | 0.036437 | NO |
| top_speed | 35.1 | 35.10371 | 0.000106 | yes |
| drift_boosts | {"1": [8, 0, 0]} | {"1": [8, 0, 0]} | 0.0 | yes |
| takeoffs | 1 | 1 | 0.0 | yes |
| landings | 1 | 1 | 0.0 | yes |
| laps | 1 | 1 | 0.0 | yes |
| stuck_intervals | 0 | 0 | 0.0 | yes |

## solo_dungeon_depths_bike

| metric | golden | run | error | within |
|---|---|---|---|---|
| lap_time | [38.6] | [38.6] | 0.0 | yes |
| sector_splits | [4.0, 3.866667, 4.183333, 3.1, 4.7, 4.133333, 3.65, 3.816667, 3.766667, 4.0] | [4.0, 3.883333, 4.183333, 3.116667, 4.683333, 4.116667, 3.65, 3.833333, 3.75, 4.0] | 0.005376 | yes |
| top_speed | 33.696 | 33.699181 | 9.4e-05 | yes |
| drift_boosts | {"1": [11, 0, 0]} | {"1": [11, 0, 0]} | 0.0 | yes |
| takeoffs | 0 | 0 | 0.0 | yes |
| landings | 0 | 0 | 0.0 | yes |
| laps | 1 | 1 | 0.0 | yes |
| stuck_intervals | 0 | 0 | 0.0 | yes |

## solo_dungeon_depths_cart

| metric | golden | run | error | within |
|---|---|---|---|---|
| lap_time | [38.316667] | [38.333333] | 0.000435 | yes |
| sector_splits | [4.116667, 3.916667, 4.116667, 3.283333, 4.15, 4.483333, 3.666667, 3.8, 3.65, 3.833333] | [4.133333, 3.933333, 4.116667, 3.283333, 4.133333, 4.483333, 3.666667, 3.816667, 3.633333, 3.833333] | 0.004566 | yes |
| top_speed | 35.1 | 35.102364 | 6.7e-05 | yes |
| drift_boosts | {"1": [6, 0, 0]} | {"1": [6, 0, 0]} | 0.0 | yes |
| takeoffs | 0 | 0 | 0.0 | yes |
| landings | 0 | 0 | 0.0 | yes |
| laps | 1 | 1 | 0.0 | yes |
| stuck_intervals | 0 | 0 | 0.0 | yes |
