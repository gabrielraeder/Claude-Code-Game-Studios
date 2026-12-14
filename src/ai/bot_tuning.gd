extends Resource
## Route-following gains of the new-core CPU racers (core-rebuild story 054; ADR-0004 sections 6-7; Course Data 3.3.6).
## Shared by every bot; per-character variety stays in BotPersonality (src/data/bot_personality.gd). The defaults are the
## story 051 test autopilot's Castle gains (tests/integration/race/race_autopilot.gd PROFILES, 2 clean Castle laps on
## 2026-12-11) converted to metres; the turn-ahead pair is not measured yet (story 055 tunes it on the 5-race bar).
## Preloaded by path: `const BotTuning = preload("res://src/ai/bot_tuning.gd")` (no class_name, no class cache refresh).
## [codeblock]
## var tuning := BotTuning.new()   # or a .tres once the bot data file lands
## var bots := CoreBotDriver.new(routes, main_index, tuning, bot_slots, personalities, race_seed)
## [/codeblock]

## Distance (m) ahead of the bot's along on its route that it steers at (autopilot look_ahead 10 samples x 1 m).
@export var look_ahead_m: float = 10.0
## Steer per radian of heading error, clamped to [-1, 1]; steer > 0 is left (Driving & Drift 3.1).
@export var steer_gain: float = 2.5
## Above this heading error (rad) to the look-ahead point, and above slow_speed, the bot lifts and brakes.
@export var slow_angle: float = 0.45
## Speed (m/s) above which slow_angle and turn_angle brake.
@export var slow_speed: float = 14.0
## Distance (m) ahead at which the route's travel direction is compared with the one under the bot.
@export var brake_look_m: float = 15.0
## Route turn (rad) between the bot's along and along + brake_look_m above which it brakes early (not measured yet).
@export var turn_angle: float = 0.9
## Half width (m) of the windowed nearest-sample search around the last sample (ADR-0004 section 6 locate_window_m).
@export var locate_window_m: float = 40.0
## Per branch_type weight on BotPersonality.shortcut_chance (frozen BotSet.branch_factor; missing type = 1.0).
@export var branch_factor: Dictionary = {}
