@tool
class_name LoadedTrack
extends RefCounted
## One track as TrackLoader.load_track hands it out (ADR-0005 section 6 and Key Interfaces; ADR-0001 section 7):
## the checked CollisionQuery, the CourseData and the TrackCollisionData it was built from (both mirrored
## copies when [member mirrored] is true), the visual scene, and the cached TrackPackage they came from, which
## is never modified. Core-rebuild story 040.
##
## The owner calls [method dispose] at track unload (it frees the query's server objects). Main thread only,
## like the query. No theme field yet: the theme comes from the TrackDef catalog (ADR-0005 section 1), which
## does not exist yet.
## [codeblock]
## var track: LoadedTrack = LoadedTrack.new()
## var err: Error = TrackLoader.new().load_track(&"castle", race_config.mirror, track)
## if err != OK:
##     push_error(track.problem)  # names the reason, e.g. "re-import res://assets/tracks/core/castle/castle.glb"
##     return
## add_child(track.instantiate_visual())
## # ... at track unload:
## track.dispose()
## [/codeblock]

const _Package = preload("res://src/pipeline/track_package.gd")
const _CollisionData = preload("res://src/core/collision/track_collision_data.gd")
const _CourseData = preload("res://src/core/course/course_data.gd")

## Name of the Node3D [method instantiate_visual] wraps the imported scene in (scale.x = -1 when mirrored).
const VISUAL_ROOT_NAME: StringName = &"TrackVisual"

## The track id that was asked for.
var track_id: StringName = &""
## True when the mirror was applied at load (ADR-0001 section 7).
var mirrored: bool = false
## The res:// path of the package that was loaded.
var package_path: String = ""
## The res:// path of the source .glb (the path a "re-import" message names).
var source_glb: String = ""
## The cached package as loaded (shared through the resource cache): read it, never modify it.
var package: _Package = null
## The collision the query was built from: the package's own when not mirrored, otherwise a mirrored copy.
var collision: _CollisionData = null
## The course data: the package's own when not mirrored, otherwise a mirrored copy.
var course: _CourseData = null
## The checked query (CollisionBootCheck.checked_query); null on a refusal. Freed by [method dispose].
var query: CollisionQuery = null
## The imported visual scene of the track (the package's visual_scene).
var visual: PackedScene = null
## "" on success, otherwise the named reason of the refusal.
var problem: String = ""


## A new Node3D named VISUAL_ROOT_NAME holding an instance of [member visual], with scale.x = -1 when the
## track is mirrored (ADR-0001 section 7: the visual root is mirrored, text on signs reads reversed). null when
## there is no visual scene. The caller owns the returned node.
## [codeblock]
## var root: Node3D = track.instantiate_visual()
## if root != null:
##     world.add_child(root)
## [/codeblock]
func instantiate_visual() -> Node3D:
	if visual == null:
		return null
	var root: Node3D = Node3D.new()
	root.name = VISUAL_ROOT_NAME
	if mirrored:
		root.scale = Vector3(-1.0, 1.0, 1.0)
	root.add_child(visual.instantiate())
	return root


## Frees the query's bodies, shapes and space and drops every reference (the package stays cached). Safe to
## call twice. Call it at track unload.
## [codeblock]
## track.dispose()
## [/codeblock]
func dispose() -> void:
	if query != null:
		query.dispose()
	query = null
	package = null
	collision = null
	course = null
	visual = null
