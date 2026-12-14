# Story 054 evidence (partial, 2026-12-14)

Status: unit layer only. The story is NOT complete. Bot slots do not drive in RaceSim yet: `step_drive` takes rows for
local slots only and `hook_bot_decision` only counts. Where bot decisions run (native, as ADR-0007 section 1 says, or
GDScript `src/ai/` through a new RaceSim seam) is a coordinator decision.

| File | What |
|---|---|
| parse_check.txt | parse check of src/ai/bot_driver.gd, src/ai/bot_tuning.gd, tests/unit/ai/bot_route_following_test.gd |
| unit_ai.txt | gdUnit res://tests/unit/ai --continue: 11 cases, 0 failures |
| mutants.txt | M1-M10 on src/ai/bot_driver.gd, each killed by the named test (file restored after each) |
| core_greps.txt | tools/core_greps.sh: the story-028 rule "no CollisionQuery reference under src/ai/" now scans src/ai and passes |

Mutants: M1 steer sign flipped; M2 turn-ahead brake removed; M3 branch min_speed ignored; M4 plan ignored (always
enter); M5 MOVER span never refuses; M6 no merge at branch end; M7 race seed not in the plan hash; M8 entry never
switches route; M9 always brakes; M10 unseeded randi() added to the plan roll.
