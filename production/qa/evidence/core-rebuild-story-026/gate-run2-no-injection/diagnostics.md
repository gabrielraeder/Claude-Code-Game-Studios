# New-kart parity diagnostics (core-rebuild story 026)

## Depenetrated guard events per track (ADR-0003 Risks)

| track | traces | depenetrated_ticks | depen_guard_ticks | depen_mover_ticks | depenetrated_count | depen_guard_count | unusable_face_count |
|---|---|---|---|---|---|---|---|
| castle_circuit | solo_castle_circuit_bike, solo_castle_circuit_cart | 2 | 0 | 0 | 2 | 0 | 0 |
| dungeon_depths | solo_dungeon_depths_bike, solo_dungeon_depths_cart | 0 | 0 | 0 | 0 | 0 | 0 |

## Bot traces' finish spread (advisory, not gating; ADR-0003 Validation Criteria)

| trace | karts | finished | laps | golden spread (s) | rebuilt |
|---|---|---|---|---|---|
| bots_castle_circuit | 12 | 7 | 1 | 3.050000 | not run: no rebuilt bots before stories 054-055 |
| bots_dungeon_depths | 12 | 7 | 1 | 2.366667 | not run: no rebuilt bots before stories 054-055 |
