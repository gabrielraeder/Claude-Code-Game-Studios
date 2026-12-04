@tool
class_name CourseGate
extends RefCounted
## One checkpoint gate read out of a CourseData by CourseData.checkpoint_into() (ADR-0004 section 3 and Key
## Interfaces). For tools, tests and the HUD; never used in per-tick loops. Core-rebuild story 028.
## [codeblock]
## var g: CourseGate = CourseGate.new()
## course.checkpoint_into(0, g)
## [/codeblock]

## Gate centre and frame: basis.x = right, basis.y = up, -basis.z = travel.
var xform: Transform3D = Transform3D.IDENTITY
## Half width (x) and half height (y), in metres.
var half: Vector2 = Vector2.ZERO
## Group id; 0 is the lap line.
var group: int = 0
## Lap-reference distance (m).
var s: float = 0.0
## Next-link gate indices, in authored order.
var next: PackedInt32Array = PackedInt32Array()
