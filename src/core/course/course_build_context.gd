@tool
class_name CourseBuildContext
extends RefCounted
## What CourseBuilder.build() needs from outside Course Data (ADR-0004 section 14, v3.2 amendment; owner decision
## 2026-12-04, core-rebuild story 030): the surface registry (which surface ids are road ground, boost pads and
## trick ramps), the vehicles (the largest kart radius) and the movers (their pose curves, for swept volumes).
## The pipeline fills it from the SurfaceSet, the vehicle roster and TrackCollisionData.movers; tests build it in
## code. A missing piece gives NOT_ASSESSED for every line that needs it, never PASS. Holds references only:
## the builder never writes to it.
## [codeblock]
## var ctx: CourseBuildContext = CourseBuildContext.make(surface_set, [cart_stats, bike_stats], collision.movers)
## var result: CourseBuildResult = CourseBuilder.new().build(authoring, query, settings, ctx)
## [/codeblock]

## The surface registry; null = missing. Road ground is every SurfaceType flagged neutral (owner decision
## 2026-12-04).
var surfaces: SurfaceSet = null
## The vehicles that may race on the track; empty = missing. VehicleStats.radius (footprints, wall sweeps,
## mover and hazard clearance) and bump_radius / bump_half_length (grid spacing) are read.
var vehicles: Array[VehicleStats] = []
## The track's movers (MoverDef keys and period), solid or not.
var movers: Array[MoverDef] = []
## True once movers was set (an empty list then means "this track has no movers"); false = missing.
var movers_given: bool = false


## A context with every piece given. [param movers] may be empty (a track with no movers).
static func make(surface_set: SurfaceSet, vehicle_list: Array[VehicleStats], mover_list: Array[MoverDef]) -> CourseBuildContext:
	var ctx: CourseBuildContext = CourseBuildContext.new()
	ctx.surfaces = surface_set
	ctx.vehicles = vehicle_list
	ctx.movers = mover_list
	ctx.movers_given = true
	return ctx


## The largest VehicleStats.radius (m) over vehicles, or NAN when there is no vehicle or any entry is null or
## has a radius that is not finite and > 0.
func largest_kart_radius() -> float:
	if vehicles.is_empty():
		return NAN
	var out: float = 0.0
	for v in vehicles:
		if v == null or not (is_finite(v.radius) and v.radius > 0.0):
			return NAN
		out = maxf(out, v.radius)
	return out


## The largest VehicleStats.bump_radius (m) over vehicles (the kart-to-kart capsule's radius), or NAN when there
## is no vehicle or any entry is null or has a bump_radius that is not finite and > 0.
func largest_bump_radius() -> float:
	if vehicles.is_empty():
		return NAN
	var out: float = 0.0
	for v in vehicles:
		if v == null or not (is_finite(v.bump_radius) and v.bump_radius > 0.0):
			return NAN
		out = maxf(out, v.bump_radius)
	return out


## The largest VehicleStats.bump_half_length (m) over vehicles (half the distance between the capsule's end
## centres), or NAN when there is no vehicle or any entry is null or has a bump_half_length that is not finite
## and >= 0.
func largest_bump_half_length() -> float:
	if vehicles.is_empty():
		return NAN
	var out: float = 0.0
	for v in vehicles:
		if v == null or not (is_finite(v.bump_half_length) and v.bump_half_length >= 0.0):
			return NAN
		out = maxf(out, v.bump_half_length)
	return out
