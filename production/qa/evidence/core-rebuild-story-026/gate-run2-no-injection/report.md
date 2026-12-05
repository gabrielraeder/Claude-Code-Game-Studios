# Parity noise floor (core-rebuild story 025)

Headroom ratio: 2.0 (a tolerance sits above its floor when floor x ratio < tolerance).

| metric | self-error (max over traces) | worst trace | AC-P2 tolerance | above floor |
|---|---|---|---|---|
| lap_time | 0.054836 | solo_dungeon_depths_bike | rel 0.02 | NO |
| sector_splits | 0.310651 | solo_castle_circuit_cart | rel 0.03 | NO |
| top_speed | 0.000108 | solo_castle_circuit_bike | rel 0.01 | yes |
| drift_boosts | 1 | solo_castle_circuit_bike | abs 1 | NO |
| takeoffs | 0.0 | solo_castle_circuit_bike | exact 0 | yes |
| landings | 0.0 | solo_castle_circuit_bike | exact 0 | yes |
| laps | 0.0 | solo_castle_circuit_bike | exact 0 | yes |
| stuck_intervals | 0.0 | solo_castle_circuit_bike | max 0 | yes |

## Pilot compensation (meta.json)

| trace | racing_ticks | guard_hold_ticks | tier_cap_ticks | steer_saturated_ticks | cross_track_rms_m |
|---|---|---|---|---|---|
| solo_castle_circuit_bike | 2588 | 2 | 0 | 738 | 0.644374 |
| solo_castle_circuit_cart | 2586 | 0 | 0 | 642 | 0.463015 |
| solo_dungeon_depths_bike | 2499 | 1 | 1 | 822 | 0.530214 |
| solo_dungeon_depths_cart | 2483 | 2 | 2 | 709 | 0.76565 |

## solo_castle_circuit_bike

| metric | golden | run | error | within |
|---|---|---|---|---|
| lap_time | [43.983333] | [42.216667] | 0.040167 | NO |
| sector_splits | [4.5, 3.516667, 4.1, 6.5, 6.166667, 4.366667, 4.0, 4.016667, 3.516667, 3.883333] | [5.55, 3.516667, 4.1, 4.933333, 4.466667, 4.3, 4.366667, 4.0, 3.533333, 4.366667] | 0.275676 | NO |
| top_speed | 33.696 | 33.699642 | 0.000108 | yes |
| drift_boosts | {"1": [12, 1, 0]} | {"1": [11, 1, 0]} | 1 | yes |
| takeoffs | 1 | 1 | 0.0 | yes |
| landings | 1 | 1 | 0.0 | yes |
| laps | 1 | 1 | 0.0 | yes |
| stuck_intervals | 0 | 0 | 0.0 | yes |

## solo_castle_circuit_cart

| metric | golden | run | error | within |
|---|---|---|---|---|
| lap_time | [42.266667] | [42.066667] | 0.004732 | yes |
| sector_splits | [4.383333, 3.866667, 4.15, 4.766667, 5.633333, 4.483333, 4.116667, 4.016667, 3.5, 4.016667] | [5.666667, 3.866667, 4.2, 4.766667, 3.883333, 4.45, 4.283333, 4.033333, 3.5, 4.45] | 0.310651 | NO |
| top_speed | 35.1 | 35.103737 | 0.000106 | yes |
| drift_boosts | {"1": [8, 0, 0]} | {"1": [8, 0, 0]} | 0.0 | yes |
| takeoffs | 1 | 1 | 0.0 | yes |
| landings | 1 | 1 | 0.0 | yes |
| laps | 1 | 1 | 0.0 | yes |
| stuck_intervals | 0 | 0 | 0.0 | yes |

## solo_dungeon_depths_bike

| metric | golden | run | error | within |
|---|---|---|---|---|
| lap_time | [38.6] | [40.716667] | 0.054836 | NO |
| sector_splits | [4.0, 3.866667, 4.183333, 3.1, 4.7, 4.133333, 3.65, 3.816667, 3.766667, 4.0] | [5.15, 3.983333, 4.316667, 3.316667, 4.7, 4.133333, 3.65, 4.233333, 3.75, 4.416667] | 0.2875 | NO |
| top_speed | 33.696 | 33.699379 | 0.0001 | yes |
| drift_boosts | {"1": [11, 0, 0]} | {"1": [11, 0, 0]} | 0.0 | yes |
| takeoffs | 0 | 0 | 0.0 | yes |
| landings | 0 | 0 | 0.0 | yes |
| laps | 1 | 1 | 0.0 | yes |
| stuck_intervals | 0 | 0 | 0.0 | yes |

## solo_dungeon_depths_cart

| metric | golden | run | error | within |
|---|---|---|---|---|
| lap_time | [38.316667] | [40.35] | 0.053067 | NO |
| sector_splits | [4.116667, 3.916667, 4.116667, 3.283333, 4.15, 4.483333, 3.666667, 3.8, 3.65, 3.833333] | [5.083333, 3.95, 4.2, 3.75, 4.183333, 4.483333, 3.666667, 4.216667, 3.633333, 4.216667] | 0.234818 | NO |
| top_speed | 35.1 | 35.102142 | 6.1e-05 | yes |
| drift_boosts | {"1": [6, 0, 0]} | {"1": [6, 0, 0]} | 0.0 | yes |
| takeoffs | 0 | 0 | 0.0 | yes |
| landings | 0 | 0 | 0.0 | yes |
| laps | 1 | 1 | 0.0 | yes |
| stuck_intervals | 0 | 0 | 0.0 | yes |
