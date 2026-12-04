@tool
class_name RouteSample
extends RefCounted
## A caller-owned out-parameter: a route's tables interpolated at one along (ADR-0004 section 6 and Key
## Interfaces). Filled by CourseRuntime.route_sample() (a later story); allocated once by the caller and
## reused, never per call. Core-rebuild story 028.
## [codeblock]
## var sample: RouteSample = RouteSample.new()  # once, then reused every call
## [/codeblock]

## Position on the line.
var position: Vector3 = Vector3.ZERO
## Unit travel direction (lerped, renormalised).
var tangent: Vector3 = Vector3.ZERO
## Unit up direction (lerped, renormalised).
var up: Vector3 = Vector3.ZERO
## Unit right direction, tangent x up.
var right: Vector3 = Vector3.ZERO
## Lateral distance (m) to the end of the road surface on the left.
var half_left: float = 0.0
## Lateral distance (m) to the end of the road surface on the right.
var half_right: float = 0.0
## Lateral distance (m) to the first wall or drop on the left, within the scan range.
var clear_left: float = 0.0
## Lateral distance (m) to the first wall or drop on the right, within the scan range.
var clear_right: float = 0.0
## CourseRoute.EDGE_* bits of the nearest preceding sample (left nibble bits 0-3, right bits 4-7).
var edge_flags: int = 0
## Lap-reference distance (m).
var s_main: float = 0.0
