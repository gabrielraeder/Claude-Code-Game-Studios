extends RefCounted
## Fixtures for the native drive stage tests (core-rebuild story 011). Everything comes from the core vehicle forks and the
## core SurfaceSet; nothing is randomised. This file names no native class (the suite builds the native object and calls
## the native test guard); preload it from a test:
## [codeblock]
## const Fixtures = preload("res://tests/unit/drive/drive_fixtures.gd")
## var packed: Dictionary = Fixtures.packed(KartDataLoader.CART_PATH)
## [/codeblock]

## Surface id of the road in the core set.
const ROAD_ID: int = 0
## Seconds per tick (GDScript keeps its own copy of SIM_DT; the native one is separate).
const DT: float = 1.0 / 60.0


## The core SurfaceSet, checked by SurfaceSet.load_checked (null with an error when it is broken).
static func surface_set() -> SurfaceSet:
	return SurfaceSet.load_checked(SurfaceSet.CORE_PATH)


## The packed dictionary the native drive factory takes, for the vehicle file at [param vehicle_path] and the core surface set.
static func packed(vehicle_path: String) -> Dictionary:
	var stats: VehicleStats = KartDataLoader.load_vehicle(vehicle_path)
	return {"vehicle": stats.pack_native(), "surfaces": surface_set().pack_native()}


## The surface id of [param kind] in the core set.
static func surface_id(kind: StringName) -> int:
	return surface_set().type_of(kind).id


## One driver row (race_layout DRIVER_*: steer, throttle, brake, drift, hop, item use).
static func row(steer: float, throttle: float, brake: float) -> PackedFloat32Array:
	return PackedFloat32Array([steer, throttle, brake, 0.0, 0.0, 0.0])
