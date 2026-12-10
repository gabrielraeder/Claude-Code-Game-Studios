class_name RaceRules
extends Resource
## Race rules (design/gdd/lap-and-position.md section 7, O1): the default lap count and the offline post-finish delay. One
## shared instance, assets/data/core/race_rules.tres. RaceMain passes the lap count to RaceSim.configure_laps. Core-rebuild
## story 051 part 2.

## Resource path of the shared instance.
const CORE_PATH: String = "res://assets/data/core/race_rules.tres"

## Laps of a race when the race setup does not choose (owner 2026-12-10; safe range 1 - 9).
@export var default_lap_count: int = 4
## Offline pause (s) after the last kart finishes before the race ends (Lap & Position 3.7, F4; frozen solo_results_delay,
## ui_theme.tres:47; safe range 0.5 - 5 s). Read by Race Flow (story 057).
@export var offline_finish_linger: float = 1.5
