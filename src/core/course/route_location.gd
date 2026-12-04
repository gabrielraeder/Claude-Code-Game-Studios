@tool
class_name RouteLocation
extends RefCounted
## A caller-owned out-parameter: where a world point lies relative to a route (ADR-0004 section 6 and Key
## Interfaces). Filled by RouteCursor.locate() (a later story); allocated once by the caller and reused.
## Core-rebuild story 028.
## [codeblock]
## var where: RouteLocation = RouteLocation.new()  # once, then reused every call
## [/codeblock]

## Along (m) of the nearest point on the route.
var along: float = 0.0
## Signed lateral offset (m), positive to the right.
var lateral: float = 0.0
## Vertical offset (m) along the route's up.
var vertical: float = 0.0
## Distance (m) outside the road corridor; 0 when inside.
var outside: float = 0.0
## Index of the sample the location was found at.
var sample: int = 0
