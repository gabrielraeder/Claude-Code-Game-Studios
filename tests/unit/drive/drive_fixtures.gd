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
## A surface id the core set does not hold (in range, so it reads as road and is counted).
const UNKNOWN_ID: int = 150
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


## The packed dictionary with the surface entries in reverse order (ids and rows together): the id-to-row mapping must not
## depend on the order or on the ids being contiguous.
static func packed_reversed(vehicle_path: String) -> Dictionary:
	var result: Dictionary = packed(vehicle_path)
	var surfaces: Dictionary = result["surfaces"]
	var ids: PackedInt32Array = surfaces["ids"]
	var rows: PackedFloat64Array = surfaces["rows"]
	var stride: int = SurfaceType.NATIVE_ROW_KEYS.size()
	var new_ids: PackedInt32Array = PackedInt32Array()
	var new_rows: PackedFloat64Array = PackedFloat64Array()
	for i in range(ids.size() - 1, -1, -1):
		new_ids.append(ids[i])
		new_rows.append_array(rows.slice(i * stride, (i + 1) * stride))
	surfaces["ids"] = new_ids
	surfaces["rows"] = new_rows
	return result


## The packed dictionary with the ids in [param id_map] (old id -> new id) replaced; other ids are kept.
static func packed_remapped(vehicle_path: String, id_map: Dictionary) -> Dictionary:
	var result: Dictionary = packed(vehicle_path)
	var ids: PackedInt32Array = result["surfaces"]["ids"]
	for i in ids.size():
		if id_map.has(ids[i]):
			ids[i] = id_map[ids[i]]
	result["surfaces"]["ids"] = ids
	return result


## The packed dictionary with one column of one surface kind changed ([param key] is a SurfaceType.NATIVE_ROW_KEYS entry).
static func packed_with_column(vehicle_path: String, kind: StringName, key: String, value: float) -> Dictionary:
	var result: Dictionary = packed(vehicle_path)
	var ids: PackedInt32Array = result["surfaces"]["ids"]
	var rows: PackedFloat64Array = result["surfaces"]["rows"]
	var at: int = ids.find(surface_id(kind))
	rows[at * SurfaceType.NATIVE_ROW_KEYS.size() + SurfaceType.NATIVE_ROW_KEYS.find(key)] = value
	result["surfaces"]["rows"] = rows
	return result
