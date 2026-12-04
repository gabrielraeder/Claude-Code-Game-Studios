# Parity noise floor (core-rebuild story 025)

Headroom ratio: 1.0 (a tolerance sits above its floor when floor x ratio < tolerance).

| metric | self-error (max over traces) | worst trace | AC-P2 tolerance | above floor |
|---|---|---|---|---|
| lap_time | 0.014778 | solo_castle_circuit_bike | rel 0.02 | yes |
| sector_splits | 1.109005 | solo_castle_circuit_bike | rel 0.03 | NO |
| top_speed | 0.0 | solo_castle_circuit_bike | rel 0.01 | yes |
| drift_boosts | 1 | solo_castle_circuit_bike | abs 1 | NO |
| takeoffs | 0.0 | solo_castle_circuit_bike | exact 0 | yes |
| landings | 0.0 | solo_castle_circuit_bike | exact 0 | yes |
| laps | 0.0 | solo_castle_circuit_bike | exact 0 | yes |
| stuck_intervals | 0.0 | solo_castle_circuit_bike | max 0 | yes |

## Pilot compensation (meta.json)

| trace | racing_ticks | guard_hold_ticks | steer_saturated_ticks | cross_track_rms_m |
|---|---|---|---|---|
| solo_castle_circuit_bike | 2713 | 3 | 1005 | 0.616777 |
| solo_castle_circuit_cart | 2589 | 0 | 869 | 0.313328 |
| solo_dungeon_depths_bike | 2364 | 0 | 859 | 0.352449 |
| solo_dungeon_depths_cart | 2341 | 0 | 811 | 0.177446 |

## solo_castle_circuit_bike

| metric | golden | run | error | within |
|---|---|---|---|---|
| lap_time | [43.983333] | [44.633333] | 0.014778 | yes |
| sector_splits | [4.5, 3.516667, 4.1, 6.5, 6.166667, 4.366667, 4.0, 4.016667, 3.516667, 3.883333] | [4.5, 7.416667, 4.1, 4.933333, 4.483333, 4.366667, 4.0, 4.016667, 3.516667, 3.9] | 1.109005 | NO |
| top_speed | 33.696 | 33.696 | 0.0 | yes |
| drift_boosts | {"1": [12, 1, 0]} | {"1": [11, 1, 0]} | 1 | yes |
| takeoffs | 1 | 1 | 0.0 | yes |
| landings | 1 | 1 | 0.0 | yes |
| laps | 1 | 1 | 0.0 | yes |
| stuck_intervals | 0 | 0 | 0.0 | yes |

## solo_castle_circuit_cart

| metric | golden | run | error | within |
|---|---|---|---|---|
| lap_time | [42.266667] | [42.5] | 0.005521 | yes |
| sector_splits | [4.383333, 3.866667, 4.15, 4.766667, 5.633333, 4.483333, 4.116667, 4.016667, 3.5, 4.016667] | [4.383333, 3.883333, 4.2, 4.766667, 5.633333, 4.483333, 4.116667, 4.033333, 3.5, 4.166667] | 0.037344 | NO |
| top_speed | 35.1 | 35.1 | 0.0 | yes |
| drift_boosts | {"1": [8, 0, 0]} | {"1": [8, 0, 0]} | 0.0 | yes |
| takeoffs | 1 | 1 | 0.0 | yes |
| landings | 1 | 1 | 0.0 | yes |
| laps | 1 | 1 | 0.0 | yes |
| stuck_intervals | 0 | 0 | 0.0 | yes |

## solo_dungeon_depths_bike

| metric | golden | run | error | within |
|---|---|---|---|---|
| lap_time | [38.6] | [38.783333] | 0.00475 | yes |
| sector_splits | [4.0, 3.866667, 4.183333, 3.1, 4.7, 4.133333, 3.65, 3.816667, 3.766667, 4.0] | [4.166667, 3.883333, 4.183333, 3.116667, 4.683333, 4.133333, 3.65, 3.833333, 3.75, 4.016667] | 0.041667 | NO |
| top_speed | 33.696 | 33.696 | 0.0 | yes |
| drift_boosts | {"1": [11, 0, 0]} | {"1": [11, 0, 0]} | 0.0 | yes |
| takeoffs | 0 | 0 | 0.0 | yes |
| landings | 0 | 0 | 0.0 | yes |
| laps | 1 | 1 | 0.0 | yes |
| stuck_intervals | 0 | 0 | 0.0 | yes |

## solo_dungeon_depths_cart

| metric | golden | run | error | within |
|---|---|---|---|---|
| lap_time | [38.316667] | [38.333333] | 0.000435 | yes |
| sector_splits | [4.116667, 3.916667, 4.116667, 3.283333, 4.15, 4.483333, 3.666667, 3.8, 3.65, 3.833333] | [4.116667, 3.933333, 4.116667, 3.316667, 4.15, 4.466667, 3.666667, 3.816667, 3.633333, 3.816667] | 0.010152 | yes |
| top_speed | 35.1 | 35.1 | 0.0 | yes |
| drift_boosts | {"1": [6, 0, 0]} | {"1": [6, 0, 0]} | 0.0 | yes |
| takeoffs | 0 | 0 | 0.0 | yes |
| landings | 0 | 0 | 0.0 | yes |
| laps | 1 | 1 | 0.0 | yes |
| stuck_intervals | 0 | 0 | 0.0 | yes |
