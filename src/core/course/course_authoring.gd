@tool
class_name CourseAuthoring
extends RefCounted
## The neutral authoring description CourseBuilder bakes (ADR-0004 section 14): gates, routes, respawns, grid
## poses, item boxes and areas, with no Blender or glTF in it. ADR-0005's pipeline fills it from the Course
## empties; tests build it in code. Poses are Godot Transform3Ds (ADR-0001 section 2): basis.x = right,
## basis.y = up, -basis.z = travel, scale 1. Authored kk_index values are unique but not necessarily
## contiguous; the builder maps each to its array position. No settings live here: they come from
## CourseBuildSettings. Core-rebuild story 029 (gates and respawns are read by story 029; routes beyond the
## main polyline, grid, boxes and areas by story 030).
## [codeblock]
## var a: CourseAuthoring = CourseAuthoring.new()
## a.add_gate(pose, 0, 0, 12.0, 4.0)                             # the line: kk_index 0, group 0
## a.add_gate(pose2, 1, 1, 12.0, 4.0, PackedInt32Array([0]), true) # next -> 0, a key gate
## a.add_route(&"main", CourseRoute.KIND_MAIN, points)
## [/codeblock]

## "Not authored" for an optional index (Gate.respawn).
const NONE: int = -1
## Area shape: an oriented box (pose and half_extents).
const AREA_SHAPE_BOX: int = 0
## Area shape: a vertical cylinder (pose origin, radius and half_height).
const AREA_SHAPE_CYLINDER: int = 1


## One checkpoint gate (ADR-0004 section 3; ADR-0005 section 2 `checkpoint` empty).
class Gate extends RefCounted:
	## Pose; origin on the road (the builder lifts it by height / 2).
	var pose: Transform3D = Transform3D.IDENTITY
	## Authored kk_index: unique, >= 0. The lowest is the start line.
	var index: int = 0
	## Group id (kk_group), >= 0; group 0 is the lap line.
	var group: int = 0
	## Quad width (kk_width, m), > 0.
	var width: float = 0.0
	## Quad height (kk_height, m), > 0.
	var height: float = 0.0
	## kk_next: next gates by kk_index, in authored order; empty = the default (the next kk_index, wrapping).
	var next: PackedInt32Array = PackedInt32Array()
	## kk_key: a key gate. Must agree across the group.
	var key: bool = false
	## kk_respawn: a respawn kk_index, or NONE for the default (the nearest respawn behind the gate).
	var respawn: int = -1


## One route (ADR-0004 section 14): an ordered polyline with header and per-point attributes.
class Route extends RefCounted:
	## Stable id from Blender (kk_route).
	var id: StringName = &""
	## CourseRoute.KIND_* (main, branch, cpu, item, cut).
	var kind: StringName = &""
	## The authored points, in order.
	var points: PackedVector3Array = PackedVector3Array()
	## kk_closed (main is treated as closed whether or not it is set).
	var closed: bool = false
	## Header kk_branch_type, for example &"shortcut".
	var branch_type: StringName = &""
	## Header minimum entry speed (m/s); 0 = none.
	var min_speed: float = 0.0
	## Header minimum entry boost; 0 = none.
	var min_boost: float = 0.0
	## Header lane count; 0 = no lanes.
	var lanes: int = 0
	## Per point: kk_hint_* bit overrides (CourseRoute.HINT_*); empty = none.
	var hint_flags: PackedInt32Array = PackedInt32Array()
	## Per point: kk_hint speed cap (m/s), 0 = none; empty = none.
	var speed_cap: PackedFloat32Array = PackedFloat32Array()


## One respawn pose (ADR-0005 section 2 `respawn` empty): origin on the ground, -Z = travel.
class Respawn extends RefCounted:
	## Pose.
	var pose: Transform3D = Transform3D.IDENTITY
	## Authored kk_index: unique, >= 0.
	var index: int = 0


## One grid pose (ADR-0004 section 10): exactly 12, slots 0 ... 11.
class GridPose extends RefCounted:
	## Pose.
	var pose: Transform3D = Transform3D.IDENTITY
	## Grid slot; 0 is pole position.
	var slot: int = 0


## One item box.
class ItemBox extends RefCounted:
	## Pose: origin on the ground.
	var pose: Transform3D = Transform3D.IDENTITY
	## Authored kk_index.
	var index: int = 0


## One area (ADR-0004 section 14; kk_type = area).
class Area extends RefCounted:
	## AREA_SHAPE_BOX or AREA_SHAPE_CYLINDER.
	var shape: int = 0
	## Pose: box centre and frame, or the cylinder's base centre.
	var pose: Transform3D = Transform3D.IDENTITY
	## Box half extents (m): x right, y up, z along -forward.
	var half_extents: Vector3 = Vector3.ZERO
	## Cylinder radius (m).
	var radius: float = 0.0
	## Cylinder half height (m).
	var half_height: float = 0.0
	## kk_area: &"hazard_static", &"hazard_speed_gated", &"cannon_trigger" or &"fall_boundary".
	var kind: StringName = &""
	## Kind-specific float (hazard_speed_gated: minimum crossing speed, m/s).
	var param: float = 0.0
	## Kind-specific int (cannon_trigger: cannon id; hazard_static: hazard binding id).
	var ref: int = 0


## The gates, in any order.
var gates: Array[Gate] = []
## The routes, in authored order.
var routes: Array[Route] = []
## The respawns, in any order.
var respawns: Array[Respawn] = []
## The grid poses, in any order.
var grid: Array[GridPose] = []
## The item boxes, in any order.
var item_boxes: Array[ItemBox] = []
## The areas, in authored order.
var areas: Array[Area] = []


## Appends and returns a gate. [param next] empty and [param respawn] NONE mean "use the default".
func add_gate(pose: Transform3D, index: int, group: int, width: float, height: float,
		next: PackedInt32Array = PackedInt32Array(), key: bool = false, respawn: int = NONE) -> Gate:
	var g: Gate = Gate.new()
	g.pose = pose
	g.index = index
	g.group = group
	g.width = width
	g.height = height
	g.next = next
	g.key = key
	g.respawn = respawn
	gates.append(g)
	return g


## Appends and returns a route of [param kind] through [param points] (header fields at their defaults).
func add_route(id: StringName, kind: StringName, points: PackedVector3Array) -> Route:
	var r: Route = Route.new()
	r.id = id
	r.kind = kind
	r.points = points
	routes.append(r)
	return r


## Appends and returns a respawn.
func add_respawn(pose: Transform3D, index: int) -> Respawn:
	var r: Respawn = Respawn.new()
	r.pose = pose
	r.index = index
	respawns.append(r)
	return r
