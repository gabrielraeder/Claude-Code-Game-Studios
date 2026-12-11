extends RefCounted
## Shared fork-lane fixtures (core-rebuild story 034, read and extended by story 069): the expected fork, merge and
## lane tables of ADR-0004 v3.5 section 4 "Lanes" (derived at load from the next links; nothing stored in CourseData).
## Story 034 checks the native derivation (the dogworks_core fork_lanes() binding) against them; story 069's
## GDScript CourseBuilder checks (`fork_lanes`, `lane_key_separation`) can use the same tables. Data only: no file
## I/O, no native class (and none named, so tools/core_greps.sh does not take this file for a native suite).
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

## Castle Circuit as built by tools/legacy_test_bake.gd (gate numbering of the oracle run of record,
## production/qa/evidence/core-rebuild-story-034/oracle/): three two-lane forks. The oracle writes the native table to
## summary.json tracks.castle_circuit.fork_lanes; generator_course_equivalence_test.gd compares it with this.
const CASTLE_CIRCUIT: Array = [
	{"fork": 29, "merge": 61, "lanes": [
			[Vector2i(29, 0), Vector2i(30, 0), Vector2i(31, 0), Vector2i(32, 0), Vector2i(33, 0), Vector2i(34, 0),
				Vector2i(35, 0), Vector2i(36, 0), Vector2i(37, 0), Vector2i(38, 0), Vector2i(39, 0), Vector2i(40, 0),
				Vector2i(41, 0), Vector2i(42, 0), Vector2i(43, 0), Vector2i(44, 0), Vector2i(45, 0), Vector2i(46, 0),
				Vector2i(47, 0), Vector2i(48, 0), Vector2i(49, 0), Vector2i(50, 0), Vector2i(51, 0), Vector2i(52, 0),
				Vector2i(53, 0), Vector2i(54, 0), Vector2i(55, 0), Vector2i(56, 0), Vector2i(57, 0), Vector2i(58, 0),
				Vector2i(59, 0), Vector2i(60, 0)],
			[Vector2i(29, 1), Vector2i(222, 0), Vector2i(223, 0), Vector2i(224, 0), Vector2i(225, 0), Vector2i(226, 0),
				Vector2i(227, 0), Vector2i(228, 0), Vector2i(229, 0), Vector2i(230, 0), Vector2i(231, 0), Vector2i(232, 0),
				Vector2i(233, 0), Vector2i(234, 0), Vector2i(235, 0), Vector2i(236, 0), Vector2i(237, 0), Vector2i(238, 0),
				Vector2i(239, 0), Vector2i(240, 0), Vector2i(241, 0), Vector2i(242, 0), Vector2i(243, 0), Vector2i(244, 0)],
	]},
	{"fork": 96, "merge": 117, "lanes": [
			[Vector2i(96, 0), Vector2i(97, 0), Vector2i(98, 0), Vector2i(99, 0), Vector2i(100, 0), Vector2i(101, 0),
				Vector2i(102, 0), Vector2i(103, 0), Vector2i(104, 0), Vector2i(105, 0), Vector2i(106, 0), Vector2i(107, 0),
				Vector2i(108, 0), Vector2i(109, 0), Vector2i(110, 0), Vector2i(111, 0), Vector2i(112, 0), Vector2i(113, 0),
				Vector2i(114, 0), Vector2i(115, 0), Vector2i(116, 0)],
			[Vector2i(96, 1), Vector2i(203, 0), Vector2i(204, 0), Vector2i(205, 0), Vector2i(206, 0), Vector2i(207, 0),
				Vector2i(208, 0), Vector2i(209, 0), Vector2i(210, 0), Vector2i(211, 0), Vector2i(212, 0), Vector2i(213, 0),
				Vector2i(214, 0), Vector2i(215, 0), Vector2i(216, 0), Vector2i(217, 0), Vector2i(218, 0), Vector2i(219, 0),
				Vector2i(220, 0), Vector2i(221, 0)],
	]},
	{"fork": 130, "merge": 147, "lanes": [
			[Vector2i(130, 0), Vector2i(131, 0), Vector2i(132, 0), Vector2i(133, 0), Vector2i(134, 0), Vector2i(135, 0),
				Vector2i(136, 0), Vector2i(137, 0), Vector2i(138, 0), Vector2i(139, 0), Vector2i(140, 0), Vector2i(141, 0),
				Vector2i(142, 0), Vector2i(143, 0), Vector2i(144, 0), Vector2i(145, 0), Vector2i(146, 0)],
			[Vector2i(130, 1), Vector2i(245, 0), Vector2i(246, 0), Vector2i(247, 0), Vector2i(248, 0), Vector2i(249, 0),
				Vector2i(250, 0), Vector2i(251, 0), Vector2i(252, 0)],
	]},
]

## Dungeon Depths as built by tools/legacy_test_bake.gd with its D14 checkpoint override (owner decision 2026-12-11:
## checkpoint index 1 on fork 36's gate, index 8 on the lava_gap merge gate; story 034 lanes/d14): fork 36 has three
## lanes (links 0, 1, 2), forks 83 and 143 two.
const DUNGEON_DEPTHS: Array = [
	{"fork": 36, "merge": 50, "lanes": [
			[Vector2i(36, 0), Vector2i(37, 0), Vector2i(38, 0), Vector2i(39, 0), Vector2i(40, 0), Vector2i(41, 0),
				Vector2i(42, 0), Vector2i(43, 0), Vector2i(44, 0), Vector2i(45, 0), Vector2i(46, 0), Vector2i(47, 0),
				Vector2i(48, 0), Vector2i(49, 0)],
			[Vector2i(36, 1), Vector2i(186, 0), Vector2i(187, 0), Vector2i(188, 0), Vector2i(189, 0), Vector2i(190, 0),
				Vector2i(191, 0), Vector2i(192, 0), Vector2i(193, 0), Vector2i(194, 0), Vector2i(195, 0), Vector2i(196, 0),
				Vector2i(197, 0), Vector2i(198, 0), Vector2i(199, 0), Vector2i(200, 0), Vector2i(201, 0)],
			[Vector2i(36, 2), Vector2i(202, 0), Vector2i(203, 0), Vector2i(204, 0), Vector2i(205, 0), Vector2i(206, 0),
				Vector2i(207, 0), Vector2i(208, 0), Vector2i(209, 0), Vector2i(210, 0), Vector2i(211, 0), Vector2i(212, 0),
				Vector2i(213, 0), Vector2i(214, 0), Vector2i(215, 0)],
	]},
	{"fork": 83, "merge": 108, "lanes": [
			[Vector2i(83, 0), Vector2i(84, 0), Vector2i(85, 0), Vector2i(86, 0), Vector2i(87, 0), Vector2i(88, 0),
				Vector2i(89, 0), Vector2i(90, 0), Vector2i(91, 0), Vector2i(92, 0), Vector2i(93, 0), Vector2i(94, 0),
				Vector2i(95, 0), Vector2i(96, 0), Vector2i(97, 0), Vector2i(98, 0), Vector2i(99, 0), Vector2i(100, 0),
				Vector2i(101, 0), Vector2i(102, 0), Vector2i(103, 0), Vector2i(104, 0), Vector2i(105, 0), Vector2i(106, 0),
				Vector2i(107, 0)],
			[Vector2i(83, 1), Vector2i(216, 0), Vector2i(217, 0), Vector2i(218, 0), Vector2i(219, 0), Vector2i(220, 0),
				Vector2i(221, 0), Vector2i(222, 0), Vector2i(223, 0), Vector2i(224, 0), Vector2i(225, 0), Vector2i(226, 0),
				Vector2i(227, 0), Vector2i(228, 0), Vector2i(229, 0)],
	]},
	{"fork": 143, "merge": 179, "lanes": [
			[Vector2i(143, 0), Vector2i(144, 0), Vector2i(145, 0), Vector2i(146, 0), Vector2i(147, 0), Vector2i(148, 0),
				Vector2i(149, 0), Vector2i(150, 0), Vector2i(151, 0), Vector2i(152, 0), Vector2i(153, 0), Vector2i(154, 0),
				Vector2i(155, 0), Vector2i(156, 0), Vector2i(157, 0), Vector2i(158, 0), Vector2i(159, 0), Vector2i(160, 0),
				Vector2i(161, 0), Vector2i(162, 0), Vector2i(163, 0), Vector2i(164, 0), Vector2i(165, 0), Vector2i(166, 0),
				Vector2i(167, 0), Vector2i(168, 0), Vector2i(169, 0), Vector2i(170, 0), Vector2i(171, 0), Vector2i(172, 0),
				Vector2i(173, 0), Vector2i(174, 0), Vector2i(175, 0), Vector2i(176, 0), Vector2i(177, 0), Vector2i(178, 0)],
			[Vector2i(143, 1), Vector2i(230, 0), Vector2i(231, 0), Vector2i(232, 0), Vector2i(233, 0), Vector2i(234, 0),
				Vector2i(235, 0), Vector2i(236, 0), Vector2i(237, 0), Vector2i(238, 0), Vector2i(239, 0), Vector2i(240, 0),
				Vector2i(241, 0), Vector2i(242, 0), Vector2i(243, 0), Vector2i(244, 0), Vector2i(245, 0), Vector2i(246, 0),
				Vector2i(247, 0), Vector2i(248, 0), Vector2i(249, 0), Vector2i(250, 0), Vector2i(251, 0), Vector2i(252, 0),
				Vector2i(253, 0), Vector2i(254, 0), Vector2i(255, 0), Vector2i(256, 0), Vector2i(257, 0), Vector2i(258, 0),
				Vector2i(259, 0)],
	]},
]

## The stadium fixture of tests/integration/course/generator_course_equivalence_test.gd (fork at back-straight gate 31,
## branch gates 69-81, merge 43), checked in process there. Story 034 D6 moved the fixture's second checkpoint to the
## branch apex (0.45 -> 0.49 of the lap); its branch key gate no longer replaces a plain branch gate, so the branch has
## one gate more than before (69-80 then).
const FIXTURE_STADIUM: Array = [
	{"fork": 31, "merge": 43, "lanes": [
			[Vector2i(31, 0), Vector2i(32, 0), Vector2i(33, 0), Vector2i(34, 0), Vector2i(35, 0), Vector2i(36, 0),
				Vector2i(37, 0), Vector2i(38, 0), Vector2i(39, 0), Vector2i(40, 0), Vector2i(41, 0), Vector2i(42, 0)],
			[Vector2i(31, 1), Vector2i(69, 0), Vector2i(70, 0), Vector2i(71, 0), Vector2i(72, 0), Vector2i(73, 0),
				Vector2i(74, 0), Vector2i(75, 0), Vector2i(76, 0), Vector2i(77, 0), Vector2i(78, 0), Vector2i(79, 0),
				Vector2i(80, 0), Vector2i(81, 0)],
	]},
]


## [param table] (the native fork_lanes() result or a const above) with every lane as an Array of [gate, link] pairs, so two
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


## [param table] as read back from JSON (the oracle's summary.json tracks.<id>.fork_lanes, every number a float) in
## the as_plain shape, so it compares with as_plain(CONST) by is_equal.
static func plain_from_json(table: Array) -> Array:
	var out: Array = []
	for f: Dictionary in table:
		var lanes: Array = []
		for lane: Array in f["lanes"]:
			var l: Array = []
			for pair: Array in lane:
				l.append([int(pair[0]), int(pair[1])])
			lanes.append(l)
		out.append({"fork": int(f["fork"]), "merge": int(f["merge"]), "lanes": lanes})
	return out
