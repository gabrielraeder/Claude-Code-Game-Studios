# Story 026 gate diagnosis: sector by sector

Classes: start = sector 1 (frozen start boost, RaceSim start logic is a stub); spin = a golden SPIN overlaps the golden sector (RaceSim hazards are stubs); pad = a golden boost onset the run lacks (RaceSim never calls DriveState.take_pad) overlaps it; kart = none of these (the rebuilt kart). Tolerance 0.03; story 025 limit 0.029046 (a kart-class error at or below tolerance + limit is inside the harness's own noise and is not attributed to the kart).

## solo_castle_circuit_bike

Missing golden boosts (t, s, seconds): [(43.07, 1096.8, 1.1)]; golden spins (from, to): [(16.47, 17.72), (19.07, 20.32)]

| sector | golden s | run s | rel error | class | verdict |
|---|---|---|---|---|---|
| 1 | 4.500 | 5.550 | 0.2333 | start | known gap (i) |
| 2 | 3.517 | 3.517 | 0.0000 | kart | within |
| 3 | 4.100 | 4.100 | 0.0000 | kart | within |
| 4 | 6.500 | 4.933 | 0.2410 | spin | known gap (i) |
| 5 | 6.167 | 4.467 | 0.2757 | spin | known gap (i) |
| 6 | 4.367 | 4.300 | 0.0153 | kart | within |
| 7 | 4.000 | 4.367 | 0.0917 | kart | KART (iii) |
| 8 | 4.017 | 4.000 | 0.0041 | kart | within |
| 9 | 3.517 | 3.533 | 0.0047 | kart | within |
| 10 | 3.883 | 4.367 | 0.1245 | pad | known gap (i) |

Lap time over kart-class sectors: golden 23.517 s, run 23.817 s, rel error 0.0128 (tolerance 0.02). Worst kart-class sector error 0.0917.

## solo_castle_circuit_cart

Missing golden boosts (t, s, seconds): [(41.55, 1099.3, 1.1)]; golden spins (from, to): [(17.93, 19.03)]

| sector | golden s | run s | rel error | class | verdict |
|---|---|---|---|---|---|
| 1 | 4.383 | 5.667 | 0.2928 | start | known gap (i) |
| 2 | 3.867 | 3.867 | 0.0000 | kart | within |
| 3 | 4.150 | 4.200 | 0.0120 | kart | within |
| 4 | 4.767 | 4.767 | 0.0000 | kart | within |
| 5 | 5.633 | 3.883 | 0.3107 | spin | known gap (i) |
| 6 | 4.483 | 4.450 | 0.0074 | kart | within |
| 7 | 4.117 | 4.283 | 0.0405 | kart | 025 limit band (ii) |
| 8 | 4.017 | 4.033 | 0.0041 | kart | within |
| 9 | 3.500 | 3.500 | 0.0000 | kart | within |
| 10 | 4.017 | 4.450 | 0.1079 | pad | known gap (i) |

Lap time over kart-class sectors: golden 28.900 s, run 29.100 s, rel error 0.0069 (tolerance 0.02). Worst kart-class sector error 0.0405.

## solo_dungeon_depths_bike

Missing golden boosts (t, s, seconds): [(11.4, 309.7, 0.8), (29.13, 808.6, 0.8), (36.18, 1010.6, 0.8)]; golden spins (from, to): []

| sector | golden s | run s | rel error | class | verdict |
|---|---|---|---|---|---|
| 1 | 4.000 | 5.150 | 0.2875 | start | known gap (i) |
| 2 | 3.867 | 3.983 | 0.0302 | kart | 025 limit band (ii) |
| 3 | 4.183 | 4.317 | 0.0319 | pad | known gap (i) |
| 4 | 3.100 | 3.317 | 0.0699 | pad | known gap (i) |
| 5 | 4.700 | 4.700 | 0.0000 | kart | within |
| 6 | 4.133 | 4.133 | 0.0000 | kart | within |
| 7 | 3.650 | 3.650 | 0.0000 | kart | within |
| 8 | 3.817 | 4.233 | 0.1092 | pad | known gap (i) |
| 9 | 3.767 | 3.750 | 0.0044 | kart | within |
| 10 | 4.000 | 4.417 | 0.1042 | pad | known gap (i) |

Lap time over kart-class sectors: golden 20.117 s, run 20.217 s, rel error 0.0050 (tolerance 0.02). Worst kart-class sector error 0.0302.

## solo_dungeon_depths_cart

Missing golden boosts (t, s, seconds): [(11.52, 309.9, 0.8), (29.32, 808.4, 0.8), (36.13, 1010.9, 0.8)]; golden spins (from, to): []

| sector | golden s | run s | rel error | class | verdict |
|---|---|---|---|---|---|
| 1 | 4.117 | 5.083 | 0.2348 | start | known gap (i) |
| 2 | 3.917 | 3.950 | 0.0085 | kart | within |
| 3 | 4.117 | 4.200 | 0.0202 | pad | within |
| 4 | 3.283 | 3.750 | 0.1421 | pad | known gap (i) |
| 5 | 4.150 | 4.183 | 0.0080 | kart | within |
| 6 | 4.483 | 4.483 | 0.0000 | kart | within |
| 7 | 3.667 | 3.667 | 0.0000 | kart | within |
| 8 | 3.800 | 4.217 | 0.1096 | pad | known gap (i) |
| 9 | 3.650 | 3.633 | 0.0046 | kart | within |
| 10 | 3.833 | 4.217 | 0.1000 | pad | known gap (i) |

Lap time over kart-class sectors: golden 19.867 s, run 19.917 s, rel error 0.0025 (tolerance 0.02). Worst kart-class sector error 0.0085.

## Summary

| trace | lap_time error (whole lap) | lap error over kart-class sectors | worst kart-class sector |
|---|---|---|---|
| solo_castle_circuit_bike | 0.0402 | 0.0128 | 0.0917 |
| solo_castle_circuit_cart | 0.0047 | 0.0069 | 0.0405 |
| solo_dungeon_depths_bike | 0.0548 | 0.0050 | 0.0302 |
| solo_dungeon_depths_cart | 0.0531 | 0.0025 | 0.0085 |
