class_name KartDataLoader
extends RefCounted
## The load path of the core kart data (core-rebuild story 009; Driving and Drift AC-23). It loads a VehicleStats or
## KartPhysicsConfig from assets/data/core/ and rejects data that fails either side of the check: the GDScript
## layout_error() and the native KartDataCheck on pack_native(). It names a native class, so it loads after the
## native boot check (ADR-0007 section 4); no autoload uses it.
## [codeblock]
## var stats: VehicleStats = KartDataLoader.load_vehicle(KartDataLoader.CART_PATH)
## [/codeblock]

## The core fork of the armored cart (never the frozen assets/data/vehicles/ file: ADR-0001 section 9).
const CART_PATH: String = "res://assets/data/core/vehicles/armored_cart.tres"
## The core fork of the war bike.
const BIKE_PATH: String = "res://assets/data/core/vehicles/war_bike.tres"
## The global kart physics values.
const CONFIG_PATH: String = "res://assets/data/core/kart_physics.tres"


## "" when [param stats] passes both checks, otherwise the first problem (the GDScript check first).
static func vehicle_problem(stats: VehicleStats) -> String:
	if stats == null:
		return "vehicle data is null"
	var problem: String = stats.layout_error()
	if problem.is_empty():
		problem = KartDataCheck.validate_vehicle(stats.pack_native())
	return problem


## "" when [param config] passes both checks, otherwise the first problem.
static func config_problem(config: KartPhysicsConfig) -> String:
	if config == null:
		return "kart physics config is null"
	var problem: String = config.layout_error()
	if problem.is_empty():
		problem = KartDataCheck.validate_config(config.pack_native())
	return problem


## "" when [param stats] and [param config] fit together, otherwise the first problem. The one pairing rule is
## wall_skin < radius (Kart Physics GDD section 7: the skin is well under the vehicle radius). GDScript only: no native
## class holds both yet, so the native side has no pair check. Each argument is also checked on its own by
## vehicle_problem() and config_problem(); this one does not repeat that.
static func pair_problem(stats: VehicleStats, config: KartPhysicsConfig) -> String:
	if stats == null or config == null:
		return "vehicle or kart physics config is null"
	if not (config.wall_skin < stats.radius):
		return "wall_skin %s is not below the vehicle radius %s" % [config.wall_skin, stats.radius]
	return ""


## Loads a VehicleStats; null (with an error naming the file and the problem) when it is missing, of the wrong type
## or rejected by vehicle_problem(). With a non-null [param config] it is also rejected by pair_problem().
static func load_vehicle(path: String, config: KartPhysicsConfig = null) -> VehicleStats:
	var stats: VehicleStats = load(path) as VehicleStats
	if stats == null:
		push_error("KartDataLoader: %s is not a VehicleStats" % path)
		return null
	var problem: String = vehicle_problem(stats)
	if problem.is_empty() and config != null:
		problem = pair_problem(stats, config)
	if not problem.is_empty():
		push_error("KartDataLoader: %s rejected: %s" % [path, problem])
		return null
	return stats


## Loads the KartPhysicsConfig; null (with an error) when it is missing, of the wrong type or rejected.
static func load_config(path: String = CONFIG_PATH) -> KartPhysicsConfig:
	var config: KartPhysicsConfig = load(path) as KartPhysicsConfig
	if config == null:
		push_error("KartDataLoader: %s is not a KartPhysicsConfig" % path)
		return null
	var problem: String = config_problem(config)
	if not problem.is_empty():
		push_error("KartDataLoader: %s rejected: %s" % [path, problem])
		return null
	return config
