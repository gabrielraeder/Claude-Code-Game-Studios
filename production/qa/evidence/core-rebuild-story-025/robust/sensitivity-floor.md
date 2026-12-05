# Sensitivity floor (core-rebuild story 025)

Worst self-error per metric over the baseline run and the perturbed pilots (cue offsets +-1 tick,
tier_hold_ticks 0, release_lead_s 0, cross_gain +-30%).

| metric | worst self-error | run | AC-P2 tolerance | above floor (x1) | above floor (x2 headroom) |
|---|---|---|---|---|---|
| lap_time | 0.004338 | cue_plus1 | rel 0.02 | yes | yes |
| sector_splits | 0.029046 | cue_plus1 | rel 0.03 | yes | NO |
| top_speed | 0.0 | baseline | rel 0.01 | yes | yes |
| drift_boosts | 0.0 | baseline | abs 1 | yes | yes |
| takeoffs | 0.0 | baseline | exact 0 | yes | yes |
| landings | 0.0 | baseline | exact 0 | yes | yes |
| laps | 0.0 | baseline | exact 0 | yes | yes |
| stuck_intervals | 0.0 | baseline | max 0 | yes | yes |

## Per run

| run | lap_time | sector_splits | top_speed | drift_boosts | takeoffs | landings | laps | stuck_intervals |
|---|---|---|---|---|---|---|---|---|
| baseline | 0.001183 | 0.008032 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 |
| cross_down30 | 0.001577 | 0.008032 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 |
| cross_up30 | 0.001183 | 0.008032 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 |
| cue_minus1 | 0.001727 | 0.010638 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 |
| cue_plus1 | 0.004338 | 0.029046 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 |
| hold0 | 0.001183 | 0.008032 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 |
| release0 | 0.003031 | 0.008032 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 |

RESULT PASS
