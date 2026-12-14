class_name KartPhysicsConfig
extends Resource
## Global kart physics values (ADR-0003 section 10; core-rebuild story 009). One instance:
## assets/data/core/kart_physics.tres. It holds no per-vehicle feel values: anything that could differ
## between the cart and the bike belongs in VehicleStats. Defaults equal the shipped values
## (design/gdd/kart-physics.md section 3.2). Plain data: read-only after load.

## Schema version of pack_native(); the native KartDataCheck asserts the same number
## (KartDataCheck.CONFIG_SCHEMA_VERSION). A format number, not tuning. It changes only when the packed layout breaks
## (a key renamed, removed or retyped, or a value's meaning changed). An added key does not bump it: the strict key
## check on both sides refuses a packed config with a missing or an unknown key, so old data with a new reader (or the
## reverse) already fails at load, naming the key (owner, story 070 close, 2026-12-14).
const NATIVE_SCHEMA_VERSION: int = 1
## Most wall slide sweeps per tick the ADR-0002 query budget allows; asserted at load. A format limit.
const MAX_SLIDE_SWEEPS: int = 3
## Largest ground_ray_retry_offset_m (meters) the load check accepts (owner, story 070 close, 2026-12-14). A format
## limit, not tuning: the retry offset is a numeric guard and must stay far below a real step. The native
## vehicle_params.h MAX_GROUND_RAY_RETRY_OFFSET_M holds the same value.
const MAX_GROUND_RAY_RETRY_OFFSET_M: float = 0.01

## Wall slide sweeps per tick, 1 to 3 (asserted at most 3 at load: ADR-0002 budget).
@export var slide_max_sweeps: int = 3
## Gap (meters) kept between the kart sphere and a wall after a slide. > 0, well under the vehicle radius.
@export var wall_skin: float = 0.02
## Most a kart is pushed out of an overlap in one tick (meters). > 0; at least the fastest mover speed times the tick.
@export var max_depenetration_per_tick: float = 0.25
## Extra course distance (meters) added to the kart-vs-kart broadphase window. >= 0. Debug cull only (story 050,
## 2026-12-11): the shipped contact stage tests every pair, and the window is read only under RaceSim.debug_set_broadphase(true).
@export var broadphase_margin: float = 2.0
## Push multiplier when the kart is a bot and the other is not: bots push humans less. In [0, 1].
## Forked from the frozen NetConfig (assets/data/net/net_config.tres).
@export var bot_push_mult: float = 0.35
## Offset (meters) of the four retry rays cast after a ground ray gets no usable hit, along the body's +right, -right,
## +forward and -forward axes (ADR-0003 v7 sections 5 and 10, story 070). Finite, > 0 and <= MAX_GROUND_RAY_RETRY_OFFSET_M
## (0.01). A numeric guard, not tuning: far
## above the float32 step at track coordinates, far below a real step.
@export var ground_ray_retry_offset_m: float = 0.001


## Plain data for the native core (ADR-0007 section 2): schema_version, slide_max_sweeps (int), then
## wall_skin, max_depenetration_per_tick, broadphase_margin, bot_push_mult, ground_ray_retry_offset_m (float), in that order.
## The native KartDataCheck.validate_config checks every key and type.
func pack_native() -> Dictionary:
	return {
		"schema_version": NATIVE_SCHEMA_VERSION,
		"slide_max_sweeps": slide_max_sweeps,
		"wall_skin": wall_skin,
		"max_depenetration_per_tick": max_depenetration_per_tick,
		"broadphase_margin": broadphase_margin,
		"bot_push_mult": bot_push_mult,
		"ground_ray_retry_offset_m": ground_ray_retry_offset_m,
	}


## The load check: "" when the data is usable, otherwise the first problem. The native
## KartDataCheck.validate_config(pack_native()) applies the same rules.
func layout_error() -> String:
	if slide_max_sweeps < 1 or slide_max_sweeps > MAX_SLIDE_SWEEPS:
		return "slide_max_sweeps is %d, expected 1 to %d" % [slide_max_sweeps, MAX_SLIDE_SWEEPS]
	if not (is_finite(wall_skin) and wall_skin > 0.0):
		return "wall_skin is %s (must be finite and > 0)" % wall_skin
	if not (is_finite(max_depenetration_per_tick) and max_depenetration_per_tick > 0.0):
		return "max_depenetration_per_tick is %s (must be finite and > 0)" % max_depenetration_per_tick
	if not (is_finite(broadphase_margin) and broadphase_margin >= 0.0):
		return "broadphase_margin is %s (must be finite and >= 0)" % broadphase_margin
	if not (bot_push_mult >= 0.0 and bot_push_mult <= 1.0):
		return "bot_push_mult is %s (must be in [0, 1])" % bot_push_mult
	if not (is_finite(ground_ray_retry_offset_m) and ground_ray_retry_offset_m > 0.0
			and ground_ray_retry_offset_m <= MAX_GROUND_RAY_RETRY_OFFSET_M):
		return "ground_ray_retry_offset_m is %s (must be finite, > 0 and <= %s)" % [ground_ray_retry_offset_m, MAX_GROUND_RAY_RETRY_OFFSET_M]
	return ""
