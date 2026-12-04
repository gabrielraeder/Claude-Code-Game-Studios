# Parity noise floor (core-rebuild story 025)

| metric | self-error (max over traces) | worst trace | AC-P2 tolerance | above floor |
|---|---|---|---|---|
| lap_time | 0.006525 | solo_dungeon_depths_cart | rel 0.02 | yes |
| sector_splits | 0.056034 | solo_dungeon_depths_bike | rel 0.03 | NO |
| top_speed | 0.0 | solo_castle_circuit_bike | rel 0.01 | yes |
| drift_boosts | 2 | solo_dungeon_depths_bike | abs 1 | NO |
| takeoffs | 0.0 | solo_castle_circuit_bike | exact 0 | yes |
| landings | 0.0 | solo_castle_circuit_bike | exact 0 | yes |
| laps | 0.0 | solo_castle_circuit_bike | exact 0 | yes |
| stuck_intervals | 0.0 | solo_castle_circuit_bike | max 0 | yes |

## solo_castle_circuit_bike

| metric | golden | run | error | within |
|---|---|---|---|---|
| lap_time | [43.983333] | [44.066667] | 0.001895 | yes |
| sector_splits | [4.5, 3.516667, 4.1, 6.5, 6.166667, 4.366667, 4.0, 4.016667, 3.516667, 3.883333] | [4.5, 3.516667, 4.1, 6.55, 6.166667, 4.383333, 4.0, 4.033333, 3.5, 3.9] | 0.007692 | yes |
| top_speed | 33.696 | 33.696 | 0.0 | yes |
| drift_boosts | {"1": [12, 1, 0]} | {"1": [12, 1, 0]} | 0.0 | yes |
| takeoffs | 1 | 1 | 0.0 | yes |
| landings | 1 | 1 | 0.0 | yes |
| laps | 1 | 1 | 0.0 | yes |
| stuck_intervals | 0 | 0 | 0.0 | yes |

## solo_castle_circuit_cart

| metric | golden | run | error | within |
|---|---|---|---|---|
| lap_time | [42.266667] | [42.333333] | 0.001577 | yes |
| sector_splits | [4.383333, 3.866667, 4.15, 4.766667, 5.633333, 4.483333, 4.116667, 4.016667, 3.5, 4.016667] | [4.383333, 3.866667, 4.2, 4.766667, 5.65, 4.483333, 4.116667, 4.016667, 3.5, 4.016667] | 0.012048 | yes |
| top_speed | 35.1 | 35.1 | 0.0 | yes |
| drift_boosts | {"1": [8, 0, 0]} | {"1": [8, 0, 0]} | 0.0 | yes |
| takeoffs | 1 | 1 | 0.0 | yes |
| landings | 1 | 1 | 0.0 | yes |
| laps | 1 | 1 | 0.0 | yes |
| stuck_intervals | 0 | 0 | 0.0 | yes |

## solo_dungeon_depths_bike

| metric | golden | run | error | within |
|---|---|---|---|---|
| lap_time | [38.6] | [38.733333] | 0.003454 | yes |
| sector_splits | [4.0, 3.866667, 4.183333, 3.1, 4.7, 4.133333, 3.65, 3.816667, 3.766667, 4.0] | [3.983333, 4.083333, 4.283333, 3.1, 4.683333, 4.0, 3.633333, 3.833333, 3.75, 4.0] | 0.056034 | NO |
| top_speed | 33.696 | 33.696 | 0.0 | yes |
| drift_boosts | {"1": [11, 0, 0]} | {"1": [9, 1, 0]} | 2 | NO |
| takeoffs | 0 | 0 | 0.0 | yes |
| landings | 0 | 0 | 0.0 | yes |
| laps | 1 | 1 | 0.0 | yes |
| stuck_intervals | 0 | 0 | 0.0 | yes |

## solo_dungeon_depths_cart

| metric | golden | run | error | within |
|---|---|---|---|---|
| lap_time | [38.316667] | [38.066667] | 0.006525 | yes |
| sector_splits | [4.116667, 3.916667, 4.116667, 3.283333, 4.15, 4.483333, 3.666667, 3.8, 3.65, 3.833333] | [4.116667, 3.916667, 4.116667, 3.283333, 4.133333, 4.266667, 3.666667, 3.816667, 3.633333, 3.816667] | 0.048327 | NO |
| top_speed | 35.1 | 35.1 | 0.0 | yes |
| drift_boosts | {"1": [6, 0, 0]} | {"1": [7, 0, 0]} | 1 | yes |
| takeoffs | 0 | 0 | 0.0 | yes |
| landings | 0 | 0 | 0.0 | yes |
| laps | 1 | 1 | 0.0 | yes |
| stuck_intervals | 0 | 0 | 0.0 | yes |
