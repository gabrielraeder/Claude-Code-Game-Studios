# Sensitivity floor (core-rebuild story 025 revise)

Worst self-error per metric over the baseline run and the perturbed pilots (cue offsets +-1 tick,
tier_hold_ticks 0, release_lead_s 0, cross_gain +-30%).

| metric | worst self-error | run | AC-P2 tolerance | above floor |
|---|---|---|---|---|
| lap_time | 0.021599 | cue_minus1 | rel 0.02 | NO |
| sector_splits | 1.123223 | cue_minus1 | rel 0.03 | NO |
| top_speed | 0.0 | baseline | rel 0.01 | yes |
| drift_boosts | 2.0 | cue_minus1 | abs 1 | NO |
| takeoffs | 0.0 | baseline | exact 0 | yes |
| landings | 0.0 | baseline | exact 0 | yes |
| laps | 0.0 | baseline | exact 0 | yes |
| stuck_intervals | 0.0 | baseline | max 0 | yes |

## Per run

| run | lap_time | sector_splits | top_speed | drift_boosts | takeoffs | landings | laps | stuck_intervals |
|---|---|---|---|---|---|---|---|---|
| baseline | 0.001516 | 0.012048 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 |
| cross_down30 | 0.00341 | 0.010811 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 |
| cross_up30 | 0.003886 | 0.032258 | 0.0 | 1 | 0.0 | 0.0 | 0.0 | 0.0 |
| cue_minus1 | 0.021599 | 1.123223 | 0.0 | 2 | 0.0 | 0.0 | 0.0 | 0.0 |
| cue_plus1 | 0.014778 | 1.109005 | 0.0 | 1 | 0.0 | 0.0 | 0.0 | 0.0 |
| hold0 | 0.001516 | 0.012048 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 |
| release0 | 0.00609 | 0.048327 | 0.0 | 1 | 0.0 | 0.0 | 0.0 | 0.0 |

RESULT FAIL
