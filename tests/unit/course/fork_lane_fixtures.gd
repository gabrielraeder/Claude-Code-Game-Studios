extends RefCounted
## Shared fork-lane fixtures (core-rebuild story 034, read and extended by story 069): the expected fork, merge and
## lane tables of ADR-0004 v3.5 section 4 "Lanes" (derived at load from the next links; nothing stored in CourseData).
## Story 034 checks the native derivation (CourseRuntime.fork_lanes()) against them; story 069's GDScript CourseBuilder
## checks (`fork_lanes`, `lane_key_separation`) can use the same tables. Data only: no file I/O, no native class.
##
## Rules the tables encode (native/src/course/course_tables.cpp derive_lanes; the choices the ADR leaves open are marked):
## - A fork is a gate with two or more next links. Its merge is the first gate, in breadth-first order of the next links
##   from the fork, that every path from the fork reaches; paths stop at group-0 gates. Choice not in the ADR: a group-0
##   gate may itself be the merge when every path reaches it (case MERGE_AT_LINE); a fork none of whose candidates is
##   reached by every path has merge -1 and no lanes (the `fork_lanes` WARN).
## - Lane k is every sector reachable from sector (fork, k) without starting at the merge or at a group-0 gate.
## - Sectors are Vector2i(gate, link), ascending; lanes are in link order; forks in ascending gate order.
## [codeblock]
## const FL = preload("res://tests/unit/course/fork_lane_fixtures.gd")
## assert_array(FL.as_plain(runtime.fork_lanes())).is_equal(FL.as_plain(FL.RING))
## [/codeblock]

## The story 031 ring (tests/unit/course/course_progress_test.gd ring_course): gates 0-7 on a circle, fork at gate 2
## (links 3 and branch gate 8), merge at gate 4.
const RING: Array = [
	{"fork": 2, "merge": 4, "lanes": [[Vector2i(2, 0), Vector2i(3, 0)], [Vector2i(2, 1), Vector2i(8, 0)]]},
]

## Graph-only cases (no geometry): `next` per gate, `group` per gate, and the expected table. For a GDScript derivation
## that works on the link graph alone; the native derivation is checked on built courses (RING, the real tracks).
## NESTED: fork 1 (links 2 and 5) merges at 5 (link 1 goes straight there); its lane 0 holds the whole of fork 2 (links 3
## and 4, merging at 5), so those sectors are on a lane of both forks.
const NESTED: Dictionary = {
	"next": [[1], [2, 5], [3, 4], [5], [5], [6], [0]],
	"group": [0, 1, 2, 3, 3, 4, 5],
	"forks": [
		{"fork": 1, "merge": 5, "lanes": [[Vector2i(1, 0), Vector2i(2, 0), Vector2i(2, 1), Vector2i(3, 0), Vector2i(4, 0)],
				[Vector2i(1, 1)]]},
		{"fork": 2, "merge": 5, "lanes": [[Vector2i(2, 0), Vector2i(3, 0)], [Vector2i(2, 1), Vector2i(4, 0)]]},
	],
}
## MERGE_AT_LINE: the two roads of fork 1 meet only at the line gate 0 (a group-0 merge).
const MERGE_AT_LINE: Dictionary = {
	"next": [[1], [2, 3], [0], [0]],
	"group": [0, 1, 2, 2],
	"forks": [{"fork": 1, "merge": 0, "lanes": [[Vector2i(1, 0), Vector2i(2, 0)], [Vector2i(1, 1), Vector2i(3, 0)]]}],
}
## NO_MERGE: fork 1's roads end at two different line gates (0 and 4, both group 0): no merge, no lanes (WARN fork_lanes).
const NO_MERGE: Dictionary = {
	"next": [[1], [2, 3], [0], [4], [1]],
	"group": [0, 1, 2, 2, 0],
	"forks": [{"fork": 1, "merge": -1, "lanes": []}],
}


## [param table] (CourseRuntime.fork_lanes() or a const above) with every lane as an Array of [gate, link] pairs, so two
## tables compare with is_equal whatever their element types.
static func as_plain(table: Array) -> Array:
	var out: Array = []
	for f: Dictionary in table:
		var lanes: Array = []
		for lane: Array in f["lanes"]:
			var l: Array = []
			for v: Vector2i in lane:
				l.append([v.x, v.y])
			lanes.append(l)
		out.append({"fork": int(f["fork"]), "merge": int(f["merge"]), "lanes": lanes})
	return out
