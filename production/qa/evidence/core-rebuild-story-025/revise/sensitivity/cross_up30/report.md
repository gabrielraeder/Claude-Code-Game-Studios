# Parity noise floor (core-rebuild story 025)

Headroom ratio: 1.0 (a tolerance sits above its floor when floor x ratio < tolerance).

| metric | self-error (max over traces) | worst trace | AC-P2 tolerance | above floor |
|---|---|---|---|---|
| lap_time | 0.003886 | solo_dungeon_depths_bike | rel 0.02 | yes |
| sector_splits | 0.032258 | solo_dungeon_depths_bike | rel 0.03 | NO |
| top_speed | 0.0 | solo_castle_circuit_bike | rel 0.01 | yes |
| drift_boosts | 1 | solo_dungeon_depths_bike | abs 1 | NO |
| takeoffs | 0.0 | solo_castle_circuit_bike | exact 0 | yes |
| landings | 0.0 | solo_castle_circuit_bike | exact 0 | yes |
| laps | 0.0 | solo_castle_circuit_bike | exact 0 | yes |
| stuck_intervals | 0.0 | solo_castle_circuit_bike | max 0 | yes |

## Pilot compensation (meta.json)

| trace | racing_ticks | guard_hold_ticks | steer_saturated_ticks | cross_track_rms_m |
|---|---|---|---|---|
| solo_castle_circuit_bike | 2675 | 0 | 811 | 0.084205 |
| solo_castle_circuit_cart | 2578 | 0 | 793 | 0.072466 |
| solo_dungeon_depths_bike | 2343 | 1 | 564 | 0.178193 |
| solo_dungeon_depths_cart | 2340 | 0 | 733 | 0.054834 |

## solo_castle_circuit_bike

| metric | golden | run | error | within |
|---|---|---|---|---|
| lap_time | [43.983333] | [44.016667] | 0.000758 | yes |
| sector_splits | [4.5, 3.516667, 4.1, 6.5, 6.166667, 4.366667, 4.0, 4.016667, 3.516667, 3.883333] | [4.5, 3.516667, 4.1, 6.533333, 6.166667, 4.366667, 3.983333, 4.016667, 3.516667, 3.9] | 0.005128 | yes |
| top_speed | 33.696 | 33.696 | 0.0 | yes |
| drift_boosts | {"1": [12, 1, 0]} | {"1": [12, 1, 0]} | 0.0 | yes |
| takeoffs | 1 | 1 | 0.0 | yes |
| landings | 1 | 1 | 0.0 | yes |
| laps | 1 | 1 | 0.0 | yes |
| stuck_intervals | 0 | 0 | 0.0 | yes |

## solo_castle_circuit_cart

| metric | golden | run | error | within |
|---|---|---|---|---|
| lap_time | [42.266667] | [42.316667] | 0.001183 | yes |
| sector_splits | [4.383333, 3.866667, 4.15, 4.766667, 5.633333, 4.483333, 4.116667, 4.016667, 3.5, 4.016667] | [4.383333, 3.866667, 4.2, 4.75, 5.65, 4.483333, 4.116667, 4.016667, 3.5, 4.016667] | 0.012048 | yes |
| top_speed | 35.1 | 35.1 | 0.0 | yes |
| drift_boosts | {"1": [8, 0, 0]} | {"1": [8, 0, 0]} | 0.0 | yes |
| takeoffs | 1 | 1 | 0.0 | yes |
| landings | 1 | 1 | 0.0 | yes |
| laps | 1 | 1 | 0.0 | yes |
| stuck_intervals | 0 | 0 | 0.0 | yes |

## solo_dungeon_depths_bike

| metric | golden | run | error | within |
|---|---|---|---|---|
| lap_time | [38.6] | [38.45] | 0.003886 | yes |
| sector_splits | [4.0, 3.866667, 4.183333, 3.1, 4.7, 4.133333, 3.65, 3.816667, 3.766667, 4.0] | [3.983333, 3.883333, 4.183333, 3.116667, 4.683333, 4.0, 3.633333, 3.833333, 3.75, 4.0] | 0.032258 | NO |
| top_speed | 33.696 | 33.696 | 0.0 | yes |
| drift_boosts | {"1": [11, 0, 0]} | {"1": [10, 1, 0]} | 1 | yes |
| takeoffs | 0 | 0 | 0.0 | yes |
| landings | 0 | 0 | 0.0 | yes |
| laps | 1 | 1 | 0.0 | yes |
| stuck_intervals | 0 | 0 | 0.0 | yes |

## solo_dungeon_depths_cart

| metric | golden | run | error | within |
|---|---|---|---|---|
| lap_time | [38.316667] | [38.316667] | 0.0 | yes |
| sector_splits | [4.116667, 3.916667, 4.116667, 3.283333, 4.15, 4.483333, 3.666667, 3.8, 3.65, 3.833333] | [4.116667, 3.916667, 4.116667, 3.3, 4.133333, 4.483333, 3.666667, 3.816667, 3.633333, 3.833333] | 0.005076 | yes |
| top_speed | 35.1 | 35.1 | 0.0 | yes |
| drift_boosts | {"1": [6, 0, 0]} | {"1": [6, 0, 0]} | 0.0 | yes |
| takeoffs | 0 | 0 | 0.0 | yes |
| landings | 0 | 0 | 0.0 | yes |
| laps | 1 | 1 | 0.0 | yes |
| stuck_intervals | 0 | 0 | 0.0 | yes |
