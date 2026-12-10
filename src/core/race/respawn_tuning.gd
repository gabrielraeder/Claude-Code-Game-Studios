class_name RespawnTuning
extends Resource
## Fall & Respawn tuning (design/gdd/fall-and-respawn.md section 7; ADR-0007 v2.2 section 3 "Race flow calls"). One shared
## instance, assets/data/core/respawn_tuning.tres; a per-track override is future work (GDD O11). RaceMain packs it with
## pack_native() into RaceSim.configure_respawn after create(). Core-rebuild story 051 part 2.
## [codeblock]
## var tuning: RespawnTuning = load(RespawnTuning.CORE_PATH) as RespawnTuning
## var problem: String = sim.configure_respawn(tuning.pack_native())  # "" = ok
## [/codeblock]

## Resource path of the shared instance.
const CORE_PATH: String = "res://assets/data/core/respawn_tuning.tres"
## Schema version of pack_native(); RaceSim.configure_respawn checks it (RESPAWN_SCHEMA_VERSION in race_layout.h).
const NATIVE_SCHEMA_VERSION: int = 1

## Depth (m) below the safe gate's respawn at which an off-course kart has fallen (GDD F1; owner 2026-12-10; legacy
## track_data.gd:110; safe range 1.0 - 5.0 m).
@export var fall_respawn_depth: float = 2.5
## Longest airborne off-course time (s) before a fall (GDD F1; owner 2026-12-10; legacy track_data.gd:112; safe range
## 0.8 - 2.0 s). Converted once to ticks, max(1, round(t / SIM_DT)) (GDD F2).
@export var fall_respawn_time: float = 1.2
## Time (s) a fall is shown before the respawn (GDD 3.4; owner 2026-12-10; legacy track_data.gd:115; safe range 0.5 - 1.5 s).
@export var fall_respawn_delay: float = 0.8
## Time (s) a sink lasts before the respawn (GDD 3.4; castle_circuit.tres:481; safe range 0.5 - 2.0 s). Used once Track
## Hazards calls in a sink.
@export var respawn_sink_time: float = 1.0
## Fraction of the vehicle's max_speed set on the respawn tick (GDD F4; castle_circuit.tres:482; safe range 0.0 - 0.5).
@export var respawn_speed_frac: float = 0.2609
## Item and hazard-hit protection (s) after a respawn, and the repeat window that takes the fallback respawn (GDD F4;
## castle_circuit.tres:483; safe range 1.0 - 5.0 s).
@export var respawn_immunity_time: float = 3.0
## Lowest Y (m) a falling kart is drawn at (GDD F3, O11; legacy ground_y, track_data.gd:81). Cosmetic, no timing effect.
@export var fall_floor_y: float = -0.05


## Plain data for RaceSim.configure_respawn (ADR-0007 v2.2 section 3). Keys: schema_version (int) and the seven float
## fields above, under their own names.
func pack_native() -> Dictionary:
	return {
		"schema_version": NATIVE_SCHEMA_VERSION,
		"fall_respawn_depth": fall_respawn_depth,
		"fall_respawn_time": fall_respawn_time,
		"fall_respawn_delay": fall_respawn_delay,
		"respawn_sink_time": respawn_sink_time,
		"respawn_speed_frac": respawn_speed_frac,
		"respawn_immunity_time": respawn_immunity_time,
		"fall_floor_y": fall_floor_y,
	}
