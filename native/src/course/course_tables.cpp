#include "course/course_tables.h"

#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>
#include <godot_cpp/variant/variant.hpp>

#include <cmath>
#include <limits>

using namespace godot;

namespace dogworks {
namespace course {

namespace {

String inum(int64_t p_value) {
	return String::num_int64(p_value);
}

/// "" when `p_d` has `p_key` with Variant type `p_type`; else the problem, naming the key.
String key_problem(const Dictionary &p_d, const char *p_key, Variant::Type p_type) {
	const String key = String(p_key);
	if (!p_d.has(key)) {
		return String("packed key '") + key + "' is missing";
	}
	const Variant v = p_d[key];
	if (v.get_type() != p_type) {
		return String("packed key '") + key + "' has type " + Variant::get_type_name(v.get_type()) + ", expected " + Variant::get_type_name(p_type);
	}
	return String();
}

bool finite_vec(const Vector3 &p_v) {
	return std::isfinite((double)p_v.x) && std::isfinite((double)p_v.y) && std::isfinite((double)p_v.z);
}

bool unit_vec(const Vector3 &p_v) {
	const double len = std::sqrt((double)p_v.x * p_v.x + (double)p_v.y * p_v.y + (double)p_v.z * p_v.z);
	return finite_vec(p_v) && std::fabs(len - 1.0) <= AXIS_UNIT_TOLERANCE;
}

/// "" when (p_start, p_links) is a CSR link table over `p_gates` gates; `p_need_link` refuses a gate without links.
String csr_problem(const PackedInt32Array &p_start, const PackedInt32Array &p_links, int64_t p_gates, const char *p_name, bool p_need_link) {
	const String name = String(p_name);
	if (p_start.size() != p_gates + 1) {
		return String("packed key '") + name + "_start' has " + inum(p_start.size()) + " entries, expected " + inum(p_gates + 1);
	}
	if (p_start[0] != 0) {
		return String("packed key '") + name + "_start' does not begin at 0";
	}
	for (int64_t g = 0; g < p_gates; ++g) {
		if (p_start[g + 1] < p_start[g]) {
			return String("packed key '") + name + "_start' decreases at gate " + inum(g);
		}
		if (p_need_link && p_start[g + 1] == p_start[g]) {
			return String("packed key '") + name + "' gives gate " + inum(g) + " no link";
		}
	}
	if (p_start[p_gates] != p_links.size()) {
		return String("packed key '") + name + "_start' ends at " + inum(p_start[p_gates]) + " but '" + name + "' has " + inum(p_links.size()) + " entries";
	}
	for (int64_t i = 0; i < p_links.size(); ++i) {
		if (p_links[i] < 0 || p_links[i] >= p_gates) {
			return String("packed key '") + name + "'[" + inum(i) + "] is " + inum(p_links[i]) + ", outside [0, " + inum(p_gates) + ")";
		}
	}
	return String();
}

bool csr_contains(const PackedInt32Array &p_start, const PackedInt32Array &p_links, int64_t p_from, int64_t p_to) {
	for (int64_t i = p_start[p_from]; i < p_start[p_from + 1]; ++i) {
		if (p_links[i] == p_to) {
			return true;
		}
	}
	return false;
}

/// "" when no gate links to itself and no gate names one next gate twice (a duplicate would make two sectors identical).
String next_link_problem(const PackedInt32Array &p_start, const PackedInt32Array &p_next, int64_t p_gates) {
	for (int64_t g = 0; g < p_gates; ++g) {
		for (int64_t i = p_start[g]; i < p_start[g + 1]; ++i) {
			if (p_next[i] == g) {
				return String("packed key 'gate_next' links gate ") + inum(g) + " to itself";
			}
			for (int64_t j = p_start[g]; j < i; ++j) {
				if (p_next[j] == p_next[i]) {
					return String("packed key 'gate_next' names gate ") + inum(p_next[i]) + " twice after gate " + inum(g);
				}
			}
		}
	}
	return String();
}

/// "" when every next link has its previous link and every previous link its next link.
String link_agreement_problem(const PackedInt32Array &p_next_start, const PackedInt32Array &p_next, const PackedInt32Array &p_prev_start, const PackedInt32Array &p_prev, int64_t p_gates) {
	for (int64_t a = 0; a < p_gates; ++a) {
		for (int64_t i = p_next_start[a]; i < p_next_start[a + 1]; ++i) {
			if (!csr_contains(p_prev_start, p_prev, p_next[i], a)) {
				return String("packed key 'gate_prev' lacks gate ") + inum(a) + " before gate " + inum(p_next[i]);
			}
		}
		for (int64_t i = p_prev_start[a]; i < p_prev_start[a + 1]; ++i) {
			if (!csr_contains(p_next_start, p_next, p_prev[i], a)) {
				return String("packed key 'gate_prev' names gate ") + inum(p_prev[i]) + " before gate " + inum(a) + " but 'gate_next' does not link them";
			}
		}
	}
	return String();
}

/// One packed course key and its Variant type.
struct CourseKey {
	const char *name;
	Variant::Type type;
};

/// Every key of CourseData.pack_native(), in packing order.
const CourseKey COURSE_KEYS[] = {
	{ "schema_version", Variant::INT },
	{ "lap_length", Variant::FLOAT },
	{ "gate_origin", Variant::PACKED_VECTOR3_ARRAY },
	{ "gate_right", Variant::PACKED_VECTOR3_ARRAY },
	{ "gate_up", Variant::PACKED_VECTOR3_ARRAY },
	{ "gate_fwd", Variant::PACKED_VECTOR3_ARRAY },
	{ "gate_half", Variant::PACKED_VECTOR2_ARRAY },
	{ "gate_s", Variant::PACKED_FLOAT32_ARRAY },
	{ "gate_group", Variant::PACKED_INT32_ARRAY },
	{ "gate_next_start", Variant::PACKED_INT32_ARRAY },
	{ "gate_next", Variant::PACKED_INT32_ARRAY },
	{ "gate_prev_start", Variant::PACKED_INT32_ARRAY },
	{ "gate_prev", Variant::PACKED_INT32_ARRAY },
	{ "key_groups", Variant::PACKED_INT32_ARRAY },
	{ "gate_respawn", Variant::PACKED_INT32_ARRAY },
	{ "respawn_origin", Variant::PACKED_VECTOR3_ARRAY },
	{ "respawn_x", Variant::PACKED_VECTOR3_ARRAY },
	{ "respawn_y", Variant::PACKED_VECTOR3_ARRAY },
	{ "respawn_z", Variant::PACKED_VECTOR3_ARRAY },
	{ "respawn_sector_gate", Variant::PACKED_INT32_ARRAY },
	{ "respawn_sector_link", Variant::PACKED_INT32_ARRAY },
	{ "respawn_fallback", Variant::PACKED_INT32_ARRAY },
	{ "grid_origin", Variant::PACKED_VECTOR3_ARRAY },
	{ "grid_sector_gate", Variant::PACKED_INT32_ARRAY },
	{ "grid_sector_link", Variant::PACKED_INT32_ARRAY },
	// Schema 3 (story 054 Part A): the routes, CSR over routes, floats widened to double.
	{ "route_closed", Variant::PACKED_INT32_ARRAY },
	{ "route_length", Variant::PACKED_FLOAT64_ARRAY },
	{ "route_spacing", Variant::PACKED_FLOAT64_ARRAY },
	{ "route_fork", Variant::PACKED_INT32_ARRAY },
	{ "route_merge", Variant::PACKED_INT32_ARRAY },
	{ "route_fork_along", Variant::PACKED_FLOAT64_ARRAY },
	{ "route_merge_along", Variant::PACKED_FLOAT64_ARRAY },
	{ "route_min_speed", Variant::PACKED_FLOAT64_ARRAY },
	{ "route_min_boost", Variant::PACKED_FLOAT64_ARRAY },
	{ "route_lane_count", Variant::PACKED_INT32_ARRAY },
	{ "route_sample_start", Variant::PACKED_INT32_ARRAY },
	{ "route_pos", Variant::PACKED_VECTOR3_ARRAY },
	{ "route_tangent", Variant::PACKED_VECTOR3_ARRAY },
	{ "route_up", Variant::PACKED_VECTOR3_ARRAY },
	{ "route_half_left", Variant::PACKED_FLOAT64_ARRAY },
	{ "route_half_right", Variant::PACKED_FLOAT64_ARRAY },
	{ "route_clear_left", Variant::PACKED_FLOAT64_ARRAY },
	{ "route_clear_right", Variant::PACKED_FLOAT64_ARRAY },
	{ "route_edge_flags", Variant::PACKED_INT32_ARRAY },
	{ "route_s_main", Variant::PACKED_FLOAT64_ARRAY },
	{ "route_span_next", Variant::PACKED_INT32_ARRAY },
	{ "route_lane_start", Variant::PACKED_INT32_ARRAY },
	{ "route_lane_offset", Variant::PACKED_FLOAT64_ARRAY },
	{ "route_hint_start", Variant::PACKED_INT32_ARRAY },
	{ "route_hint_flags", Variant::PACKED_INT32_ARRAY },
	{ "route_cap_start", Variant::PACKED_INT32_ARRAY },
	{ "route_speed_cap", Variant::PACKED_FLOAT64_ARRAY },
	{ "route_span_start", Variant::PACKED_INT32_ARRAY },
	{ "span_from", Variant::PACKED_FLOAT64_ARRAY },
	{ "span_to", Variant::PACKED_FLOAT64_ARRAY },
	{ "span_lat_lo", Variant::PACKED_FLOAT64_ARRAY },
	{ "span_lat_hi", Variant::PACKED_FLOAT64_ARRAY },
	{ "span_value", Variant::PACKED_FLOAT64_ARRAY },
	{ "span_kind", Variant::PACKED_INT32_ARRAY },
	{ "span_ref", Variant::PACKED_INT32_ARRAY },
	{ "span_side", Variant::PACKED_INT32_ARRAY },
	// Schema 3 (story 053's keys, landed whole here): the route kind and the item boxes.
	{ "route_kind", Variant::PACKED_INT32_ARRAY },
	{ "box_origin", Variant::PACKED_VECTOR3_ARRAY },
	{ "box_x", Variant::PACKED_VECTOR3_ARRAY },
	{ "box_y", Variant::PACKED_VECTOR3_ARRAY },
	{ "box_z", Variant::PACKED_VECTOR3_ARRAY },
	{ "box_route", Variant::PACKED_INT32_ARRAY },
	{ "box_along", Variant::PACKED_FLOAT64_ARRAY },
};

/// The key and Variant type checks, the schema version and lap_length.
String course_keys_problem(const Dictionary &p_packed) {
	for (const CourseKey &k : COURSE_KEYS) {
		const String problem = key_problem(p_packed, k.name, k.type);
		if (!problem.is_empty()) {
			return problem;
		}
	}
	const int64_t version = p_packed["schema_version"];
	if (version != COURSE_SCHEMA_VERSION) {
		return String("packed key 'schema_version' is ") + inum(version) + ", expected " + inum(COURSE_SCHEMA_VERSION);
	}
	const double lap = p_packed["lap_length"];
	if (!std::isfinite(lap) || lap <= 0.0) {
		return String("packed key 'lap_length' is ") + String::num(lap) + ", expected a finite value > 0";
	}
	return String();
}

String gate_values_problem(const Dictionary &p_packed, int64_t p_gates);

/// The per-gate tables: equal sizes (at least 2 gates), then gate_values_problem. Writes the gate count.

String gate_tables_problem(const Dictionary &p_packed, int64_t &r_gates) {
	const PackedVector3Array origin = p_packed["gate_origin"];
	const PackedVector3Array right = p_packed["gate_right"];
	const PackedVector3Array up = p_packed["gate_up"];
	const PackedVector3Array fwd = p_packed["gate_fwd"];
	const PackedVector2Array half = p_packed["gate_half"];
	const PackedFloat32Array s = p_packed["gate_s"];
	const PackedInt32Array group = p_packed["gate_group"];
	r_gates = origin.size();
	if (r_gates < 2) {
		return String("packed key 'gate_origin' has ") + inum(r_gates) + " gates, expected at least 2";
	}
	const struct {
		const char *name;
		int64_t size;
	} sizes[] = { { "gate_right", right.size() }, { "gate_up", up.size() }, { "gate_fwd", fwd.size() }, { "gate_half", half.size() }, { "gate_s", s.size() }, { "gate_group", group.size() } };
	for (const auto &entry : sizes) {
		if (entry.size != r_gates) {
			return String("packed key '") + entry.name + "' has " + inum(entry.size) + " entries for " + inum(r_gates) + " gates";
		}
	}
	return gate_values_problem(p_packed, r_gates);
}

/// Per gate: finite centre, unit axes, positive half extents, s in [0, lap_length] (with the float32 tolerance), a
/// non-negative group; gate 0 on the lap line. Sizes are checked already.
String gate_values_problem(const Dictionary &p_packed, int64_t p_gates) {
	const double lap = p_packed["lap_length"];
	const PackedVector3Array origin = p_packed["gate_origin"];
	const PackedVector3Array right = p_packed["gate_right"];
	const PackedVector3Array up = p_packed["gate_up"];
	const PackedVector3Array fwd = p_packed["gate_fwd"];
	const PackedVector2Array half = p_packed["gate_half"];
	const PackedFloat32Array s = p_packed["gate_s"];
	const PackedInt32Array group = p_packed["gate_group"];
	for (int64_t g = 0; g < p_gates; ++g) {
		if (!finite_vec(origin[g])) {
			return String("packed key 'gate_origin'[") + inum(g) + "] is not finite";
		}
		if (!unit_vec(right[g]) || !unit_vec(up[g]) || !unit_vec(fwd[g])) {
			return String("packed key 'gate_right', 'gate_up' or 'gate_fwd'[") + inum(g) + "] is not a unit vector";
		}
		if (!std::isfinite((double)half[g].x) || !std::isfinite((double)half[g].y) || half[g].x <= 0.0f || half[g].y <= 0.0f) {
			return String("packed key 'gate_half'[") + inum(g) + "] is not finite and > 0";
		}
		if (!std::isfinite((double)s[g]) || (double)s[g] < 0.0 || (double)s[g] > lap + s_tolerance(lap)) {
			return String("packed key 'gate_s'[") + inum(g) + "] is outside [0, lap_length]";
		}
		if (group[g] < 0) {
			return String("packed key 'gate_group'[") + inum(g) + "] is negative";
		}
	}
	return group[0] == LAP_GROUP ? String() : String("packed key 'gate_group'[0] is ") + inum(group[0]) + ", expected the lap group 0";
}

/// The link tables: CSR shape, no self or duplicate next link, next and previous links in agreement.
String links_problem(const Dictionary &p_packed, int64_t p_gates) {
	const PackedInt32Array next_start = p_packed["gate_next_start"];
	const PackedInt32Array next = p_packed["gate_next"];
	const PackedInt32Array prev_start = p_packed["gate_prev_start"];
	const PackedInt32Array prev = p_packed["gate_prev"];
	String problem = csr_problem(next_start, next, p_gates, "gate_next", true);
	if (problem.is_empty()) {
		problem = csr_problem(prev_start, prev, p_gates, "gate_prev", false);
	}
	if (problem.is_empty()) {
		problem = next_link_problem(next_start, next, p_gates);
	}
	if (problem.is_empty()) {
		problem = link_agreement_problem(next_start, next, prev_start, prev, p_gates);
	}
	return problem;
}

/// Every key group id is > 0 and is the group of some gate.
String key_groups_problem(const Dictionary &p_packed) {
	const PackedInt32Array keys = p_packed["key_groups"];
	const PackedInt32Array group = p_packed["gate_group"];
	for (int64_t i = 0; i < keys.size(); ++i) {
		if (keys[i] <= LAP_GROUP) {
			return String("packed key 'key_groups'[") + inum(i) + "] is " + inum(keys[i]) + ", expected a group id > 0";
		}
		if (!group.has(keys[i])) {
			return String("packed key 'key_groups'[") + inum(i) + "] is group " + inum(keys[i]) + ", which no gate has";
		}
	}
	return String();
}

/// True when (p_gate, p_link) is a sector of the packed link table (validated already).
bool packed_sector_ok(const PackedInt32Array &p_next_start, int64_t p_gates, int64_t p_gate, int64_t p_link) {
	return p_gate >= 0 && p_gate < p_gates && p_link >= 0 && p_link < (int64_t)p_next_start[p_gate + 1] - (int64_t)p_next_start[p_gate];
}

/// The respawn table sizes (story 032): at least one respawn, and every per-respawn key as long as respawn_origin.
String respawn_sizes_problem(const Dictionary &p_packed) {
	const PackedVector3Array origin = p_packed["respawn_origin"];
	const PackedVector3Array bx = p_packed["respawn_x"];
	const PackedVector3Array by = p_packed["respawn_y"];
	const PackedVector3Array bz = p_packed["respawn_z"];
	const PackedInt32Array sg = p_packed["respawn_sector_gate"];
	const PackedInt32Array sl = p_packed["respawn_sector_link"];
	const PackedInt32Array fb = p_packed["respawn_fallback"];
	const int64_t n = origin.size();
	if (n < 1) {
		return String("packed key 'respawn_origin' has no respawn, expected at least 1");
	}
	const struct {
		const char *name;
		int64_t size;
	} sizes[] = { { "respawn_x", bx.size() }, { "respawn_y", by.size() }, { "respawn_z", bz.size() }, { "respawn_sector_gate", sg.size() }, { "respawn_sector_link", sl.size() }, { "respawn_fallback", fb.size() } };
	for (const auto &entry : sizes) {
		if (entry.size != n) {
			return String("packed key '") + entry.name + "' has " + inum(entry.size) + " entries for " + inum(n) + " respawns";
		}
	}
	return String();
}

/// Per respawn (sizes checked): finite pose, a valid sector, and a fallback in range that is its own fallback (a fallback is a
/// main respawn, so a fallback never loops). That it lies on main is checked at bake (story 030's track_check); this check is
/// structural only.
String respawn_rows_problem(const Dictionary &p_packed, int64_t p_gates) {
	const PackedInt32Array next_start = p_packed["gate_next_start"];
	const PackedVector3Array origin = p_packed["respawn_origin"];
	const PackedVector3Array bx = p_packed["respawn_x"];
	const PackedVector3Array by = p_packed["respawn_y"];
	const PackedVector3Array bz = p_packed["respawn_z"];
	const PackedInt32Array sg = p_packed["respawn_sector_gate"];
	const PackedInt32Array sl = p_packed["respawn_sector_link"];
	const PackedInt32Array fb = p_packed["respawn_fallback"];
	const int64_t n = origin.size();
	for (int64_t r = 0; r < n; ++r) {
		if (!finite_vec(origin[r]) || !finite_vec(bx[r]) || !finite_vec(by[r]) || !finite_vec(bz[r])) {
			return String("packed key 'respawn_origin' or a respawn axis[") + inum(r) + "] is not finite";
		}
		if (!packed_sector_ok(next_start, p_gates, sg[r], sl[r])) {
			return String("packed key 'respawn_sector_gate'/'respawn_sector_link'[") + inum(r) + "] is not a sector";
		}
		if (fb[r] < 0 || fb[r] >= n || fb[fb[r]] != fb[r]) {
			return String("packed key 'respawn_fallback'[") + inum(r) + "] is not a respawn that is its own fallback";
		}
	}
	return String();
}

/// gate_respawn: one entry per gate, each a respawn index.
String gate_respawn_problem(const Dictionary &p_packed, int64_t p_gates) {
	const PackedInt32Array gate_respawn = p_packed["gate_respawn"];
	const PackedVector3Array origin = p_packed["respawn_origin"];
	const int64_t n = origin.size();
	if (gate_respawn.size() != p_gates) {
		return String("packed key 'gate_respawn' has ") + inum(gate_respawn.size()) + " entries for " + inum(p_gates) + " gates";
	}
	for (int64_t g = 0; g < p_gates; ++g) {
		if (gate_respawn[g] < 0 || gate_respawn[g] >= n) {
			return String("packed key 'gate_respawn'[") + inum(g) + "] is " + inum(gate_respawn[g]) + ", outside the respawns";
		}
	}
	return String();
}

/// The grid tables (story 032): exactly GRID_SLOTS finite origins, each in a valid sector that ends on a group-0 gate (every
/// grid pose is behind the line, so the first forward line crossing gives lap 1).
String grid_tables_problem(const Dictionary &p_packed, int64_t p_gates) {
	const PackedInt32Array next_start = p_packed["gate_next_start"];
	const PackedInt32Array next = p_packed["gate_next"];
	const PackedInt32Array group = p_packed["gate_group"];
	const PackedVector3Array origin = p_packed["grid_origin"];
	const PackedInt32Array sg = p_packed["grid_sector_gate"];
	const PackedInt32Array sl = p_packed["grid_sector_link"];
	if (origin.size() != GRID_SLOTS || sg.size() != GRID_SLOTS || sl.size() != GRID_SLOTS) {
		return String("packed key 'grid_origin', 'grid_sector_gate' or 'grid_sector_link' has ") + inum(origin.size()) + ", " + inum(sg.size()) + ", " + inum(sl.size()) + " entries, expected " + inum(GRID_SLOTS);
	}
	for (int64_t k = 0; k < GRID_SLOTS; ++k) {
		if (!finite_vec(origin[k])) {
			return String("packed key 'grid_origin'[") + inum(k) + "] is not finite";
		}
		if (!packed_sector_ok(next_start, p_gates, sg[k], sl[k])) {
			return String("packed key 'grid_sector_gate'/'grid_sector_link'[") + inum(k) + "] is not a sector";
		}
		if (group[next[next_start[sg[k]] + sl[k]]] != LAP_GROUP) {
			return String("packed key 'grid_sector_gate'[") + inum(k) + "]: the sector does not end on the line (group 0)";
		}
	}
	return String();
}

/// One packed key's name and entry count, for the equal-size checks.
struct KeySize {
	const char *name;
	int64_t size;
};

/// "" when every entry of `p_sizes` has `p_expected` entries; else the first that does not, naming its key and `p_what`.
template <size_t N>
String sizes_problem(const KeySize (&p_sizes)[N], int64_t p_expected, const char *p_what) {
	for (const KeySize &entry : p_sizes) {
		if (entry.size != p_expected) {
			return String("packed key '") + entry.name + "' has " + inum(entry.size) + " entries for " + inum(p_expected) + " " + p_what;
		}
	}
	return String();
}

/// "" when `p_start` is a CSR start array over `p_routes` routes for a data array of `p_data_size` entries: routes + 1
/// entries, starting at 0, non-decreasing, ending at the data size (schema 3).
String route_csr_problem(const PackedInt32Array &p_start, int64_t p_routes, int64_t p_data_size, const char *p_start_key, const char *p_data_key) {
	const String key = String(p_start_key);
	if (p_start.size() != p_routes + 1) {
		return String("packed key '") + key + "' has " + inum(p_start.size()) + " entries, expected " + inum(p_routes + 1) + " (routes + 1)";
	}
	if (p_start[0] != 0) {
		return String("packed key '") + key + "' does not begin at 0";
	}
	for (int64_t r = 0; r < p_routes; ++r) {
		if (p_start[r + 1] < p_start[r]) {
			return String("packed key '") + key + "' decreases at route " + inum(r);
		}
	}
	if (p_start[p_routes] != p_data_size) {
		return String("packed key '") + key + "' ends at " + inum(p_start[p_routes]) + " but '" + p_data_key + "' has " + inum(p_data_size) + " entries";
	}
	return String();
}

/// "" when route `p_index` (NO_ROUTE or a route) and its along agree: -1.0 with NO_ROUTE, else in [0, length of that route]
/// with the float32 slack s_tolerance. `p_route_key` and `p_along_key` name the keys.
String junction_problem(int64_t p_r, int32_t p_index, double p_along, const PackedFloat64Array &p_length, const char *p_route_key, const char *p_along_key) {
	const int64_t routes = p_length.size();
	if (p_index == NO_ROUTE) {
		return p_along == -1.0 ? String() : String("packed key '") + p_along_key + "'[" + inum(p_r) + "] is " + String::num(p_along) + ", expected -1.0 (no route)";
	}
	if (p_index < 0 || p_index >= routes) {
		return String("packed key '") + p_route_key + "'[" + inum(p_r) + "] is " + inum(p_index) + ", expected -1 or a route in [0, " + inum(routes) + ")";
	}
	const double len = p_length[p_index];
	if (!std::isfinite(p_along) || p_along < 0.0 || p_along > len + s_tolerance(len)) {
		return String("packed key '") + p_along_key + "'[" + inum(p_r) + "] is " + String::num(p_along) + ", outside [0, length] of route " + inum(p_index);
	}
	return String();
}

/// The per-route header keys (schema 3): one entry per route (route_kind's size is the route count), every kind in
/// [0, ROUTE_KIND_COUNT), exactly one main (ADR-0004 section 2), lane counts >= 0, forks and merges with their along.
/// Writes the route count.
String route_header_problem(const Dictionary &p_packed, int64_t &r_routes) {
	const PackedInt32Array kind = p_packed["route_kind"];
	const PackedInt32Array closed = p_packed["route_closed"];
	const PackedFloat64Array length = p_packed["route_length"];
	const PackedFloat64Array spacing = p_packed["route_spacing"];
	const PackedInt32Array fork = p_packed["route_fork"];
	const PackedInt32Array merge = p_packed["route_merge"];
	const PackedFloat64Array fork_along = p_packed["route_fork_along"];
	const PackedFloat64Array merge_along = p_packed["route_merge_along"];
	const PackedFloat64Array min_speed = p_packed["route_min_speed"];
	const PackedFloat64Array min_boost = p_packed["route_min_boost"];
	const PackedInt32Array lane_count = p_packed["route_lane_count"];
	r_routes = kind.size();
	const KeySize sizes[] = { { "route_closed", closed.size() }, { "route_length", length.size() }, { "route_spacing", spacing.size() }, { "route_fork", fork.size() }, { "route_merge", merge.size() }, { "route_fork_along", fork_along.size() }, { "route_merge_along", merge_along.size() }, { "route_min_speed", min_speed.size() }, { "route_min_boost", min_boost.size() }, { "route_lane_count", lane_count.size() } };
	String problem = sizes_problem(sizes, r_routes, "routes (the size of 'route_kind')");
	if (!problem.is_empty()) {
		return problem;
	}
	int64_t mains = 0;
	for (int64_t r = 0; r < r_routes; ++r) {
		if (kind[r] < 0 || kind[r] >= ROUTE_KIND_COUNT) {
			return String("packed key 'route_kind'[") + inum(r) + "] is " + inum(kind[r]) + ", outside [0, " + inum(ROUTE_KIND_COUNT) + ")";
		}
		mains += kind[r] == ROUTE_KIND_MAIN ? 1 : 0;
		if (lane_count[r] < 0) {
			return String("packed key 'route_lane_count'[") + inum(r) + "] is negative";
		}
	}
	if (mains != 1) {
		return String("packed key 'route_kind' has ") + inum(mains) + " routes of kind 0 (main), expected exactly 1";
	}
	for (int64_t r = 0; r < r_routes; ++r) {
		problem = junction_problem(r, fork[r], fork_along[r], length, "route_fork", "route_fork_along");
		if (problem.is_empty()) {
			problem = junction_problem(r, merge[r], merge_along[r], length, "route_merge", "route_merge_along");
		}
		if (!problem.is_empty()) {
			return problem;
		}
	}
	return String();
}

/// The per-sample keys (schema 3): route_sample_start is CSR over route_pos, and every per-sample key has route_pos's size.
String route_samples_problem(const Dictionary &p_packed, int64_t p_routes) {
	const PackedInt32Array start = p_packed["route_sample_start"];
	const PackedVector3Array pos = p_packed["route_pos"];
	String problem = route_csr_problem(start, p_routes, pos.size(), "route_sample_start", "route_pos");
	if (!problem.is_empty()) {
		return problem;
	}
	const KeySize sizes[] = {
		{ "route_tangent", ((PackedVector3Array)p_packed["route_tangent"]).size() },
		{ "route_up", ((PackedVector3Array)p_packed["route_up"]).size() },
		{ "route_half_left", ((PackedFloat64Array)p_packed["route_half_left"]).size() },
		{ "route_half_right", ((PackedFloat64Array)p_packed["route_half_right"]).size() },
		{ "route_clear_left", ((PackedFloat64Array)p_packed["route_clear_left"]).size() },
		{ "route_clear_right", ((PackedFloat64Array)p_packed["route_clear_right"]).size() },
		{ "route_edge_flags", ((PackedInt32Array)p_packed["route_edge_flags"]).size() },
		{ "route_s_main", ((PackedFloat64Array)p_packed["route_s_main"]).size() },
		{ "route_span_next", ((PackedInt32Array)p_packed["route_span_next"]).size() },
	};
	return sizes_problem(sizes, pos.size(), "samples (the size of 'route_pos')");
}

/// The lane, hint and cap tables (schema 3): CSR over routes; route r holds lane_count[r] x samples(r) lane offsets, and 0 or
/// samples(r) hint and cap entries. Sample CSR checked already.
String route_lanes_problem(const Dictionary &p_packed, int64_t p_routes) {
	const PackedInt32Array samples = p_packed["route_sample_start"];
	const PackedInt32Array lane_count = p_packed["route_lane_count"];
	const PackedInt32Array lane_start = p_packed["route_lane_start"];
	const PackedInt32Array hint_start = p_packed["route_hint_start"];
	const PackedInt32Array cap_start = p_packed["route_cap_start"];
	String problem = route_csr_problem(lane_start, p_routes, ((PackedFloat64Array)p_packed["route_lane_offset"]).size(), "route_lane_start", "route_lane_offset");
	if (problem.is_empty()) {
		problem = route_csr_problem(hint_start, p_routes, ((PackedInt32Array)p_packed["route_hint_flags"]).size(), "route_hint_start", "route_hint_flags");
	}
	if (problem.is_empty()) {
		problem = route_csr_problem(cap_start, p_routes, ((PackedFloat64Array)p_packed["route_speed_cap"]).size(), "route_cap_start", "route_speed_cap");
	}
	if (!problem.is_empty()) {
		return problem;
	}
	for (int64_t r = 0; r < p_routes; ++r) {
		const int64_t n = (int64_t)samples[r + 1] - (int64_t)samples[r];
		const int64_t lanes = (int64_t)lane_start[r + 1] - (int64_t)lane_start[r];
		if (lanes != (int64_t)lane_count[r] * n) {
			return String("packed key 'route_lane_start' gives route ") + inum(r) + " " + inum(lanes) + " lane offsets, expected route_lane_count " + inum(lane_count[r]) + " x " + inum(n) + " samples";
		}
		const int64_t hints = (int64_t)hint_start[r + 1] - (int64_t)hint_start[r];
		if (hints != 0 && hints != n) {
			return String("packed key 'route_hint_start' gives route ") + inum(r) + " " + inum(hints) + " hint entries, expected 0 or " + inum(n);
		}
		const int64_t caps = (int64_t)cap_start[r + 1] - (int64_t)cap_start[r];
		if (caps != 0 && caps != n) {
			return String("packed key 'route_cap_start' gives route ") + inum(r) + " " + inum(caps) + " speed caps, expected 0 or " + inum(n);
		}
	}
	return String();
}

/// The span tables (schema 3): route_span_start is CSR over span_from, every per-span key has span_from's size, every
/// route_span_next is in [0, spans(r)] of its route, and a JUNCTION span's span_ref is a route index.
String route_spans_problem(const Dictionary &p_packed, int64_t p_routes) {
	const PackedInt32Array samples = p_packed["route_sample_start"];
	const PackedInt32Array span_start = p_packed["route_span_start"];
	const PackedInt32Array span_next = p_packed["route_span_next"];
	const PackedFloat64Array from = p_packed["span_from"];
	const PackedInt32Array kind = p_packed["span_kind"];
	const PackedInt32Array ref = p_packed["span_ref"];
	String problem = route_csr_problem(span_start, p_routes, from.size(), "route_span_start", "span_from");
	if (!problem.is_empty()) {
		return problem;
	}
	const KeySize sizes[] = {
		{ "span_to", ((PackedFloat64Array)p_packed["span_to"]).size() },
		{ "span_lat_lo", ((PackedFloat64Array)p_packed["span_lat_lo"]).size() },
		{ "span_lat_hi", ((PackedFloat64Array)p_packed["span_lat_hi"]).size() },
		{ "span_value", ((PackedFloat64Array)p_packed["span_value"]).size() },
		{ "span_kind", kind.size() },
		{ "span_ref", ref.size() },
		{ "span_side", ((PackedInt32Array)p_packed["span_side"]).size() },
	};
	problem = sizes_problem(sizes, from.size(), "spans (the size of 'span_from')");
	if (!problem.is_empty()) {
		return problem;
	}
	for (int64_t r = 0; r < p_routes; ++r) {
		const int64_t spans = (int64_t)span_start[r + 1] - (int64_t)span_start[r];
		for (int64_t i = samples[r]; i < samples[r + 1]; ++i) {
			if (span_next[i] < 0 || span_next[i] > spans) {
				return String("packed key 'route_span_next'[") + inum(i) + "] is " + inum(span_next[i]) + ", outside [0, " + inum(spans) + "] for route " + inum(r);
			}
		}
	}
	for (int64_t k = 0; k < kind.size(); ++k) {
		if (kind[k] == SPAN_JUNCTION && (ref[k] < 0 || ref[k] >= p_routes)) {
			return String("packed key 'span_ref'[") + inum(k) + "] is " + inum(ref[k]) + " on a JUNCTION span, expected a route in [0, " + inum(p_routes) + ")";
		}
	}
	return String();
}

/// The item-box tables (schema 3, story 053's keys): every box_* key of one length, each box_route a route index.
String box_tables_problem(const Dictionary &p_packed, int64_t p_routes) {
	const PackedVector3Array origin = p_packed["box_origin"];
	const PackedInt32Array route = p_packed["box_route"];
	const KeySize sizes[] = {
		{ "box_x", ((PackedVector3Array)p_packed["box_x"]).size() },
		{ "box_y", ((PackedVector3Array)p_packed["box_y"]).size() },
		{ "box_z", ((PackedVector3Array)p_packed["box_z"]).size() },
		{ "box_route", route.size() },
		{ "box_along", ((PackedFloat64Array)p_packed["box_along"]).size() },
	};
	const String problem = sizes_problem(sizes, origin.size(), "boxes (the size of 'box_origin')");
	if (!problem.is_empty()) {
		return problem;
	}
	for (int64_t b = 0; b < route.size(); ++b) {
		if (route[b] < 0 || route[b] >= p_routes) {
			return String("packed key 'box_route'[") + inum(b) + "] is " + inum(route[b]) + ", outside [0, " + inum(p_routes) + ")";
		}
	}
	return String();
}

/// Every route and box check of schema 3, in order (route_header_problem first: the others need the route count).
String routes_problem(const Dictionary &p_packed) {
	int64_t routes = 0;
	String problem = route_header_problem(p_packed, routes);
	if (problem.is_empty()) {
		problem = route_samples_problem(p_packed, routes);
	}
	if (problem.is_empty()) {
		problem = route_lanes_problem(p_packed, routes);
	}
	if (problem.is_empty()) {
		problem = route_spans_problem(p_packed, routes);
	}
	if (problem.is_empty()) {
		problem = box_tables_problem(p_packed, routes);
	}
	return problem;
}

void copy_f64(const PackedFloat64Array &p_src, std::vector<double> &r_dst) {
	r_dst.assign((size_t)p_src.size(), 0.0);
	for (int64_t i = 0; i < p_src.size(); ++i) {
		r_dst[(size_t)i] = p_src[i];
	}
}

void copy_vec3(const PackedVector3Array &p_src, std::vector<double> &r_dst) {
	r_dst.assign((size_t)p_src.size() * 3, 0.0);
	for (int64_t i = 0; i < p_src.size(); ++i) {
		r_dst[(size_t)(3 * i)] = (double)p_src[i].x;
		r_dst[(size_t)(3 * i + 1)] = (double)p_src[i].y;
		r_dst[(size_t)(3 * i + 2)] = (double)p_src[i].z;
	}
}

void copy_int(const PackedInt32Array &p_src, std::vector<int32_t> &r_dst) {
	r_dst.assign((size_t)p_src.size(), 0);
	for (int64_t i = 0; i < p_src.size(); ++i) {
		r_dst[(size_t)i] = p_src[i];
	}
}

/// Copies the validated schema-3 route and box keys into `r_tables` (load_course; load time, allocates). main_route is the one
/// route of kind ROUTE_KIND_MAIN.
void load_routes(const Dictionary &p_packed, CourseTables &r_tables) {
	copy_int(p_packed["route_kind"], r_tables.route_kind);
	r_tables.route_count = (int64_t)r_tables.route_kind.size();
	r_tables.main_route = -1;
	for (int64_t r = 0; r < r_tables.route_count; ++r) {
		if (r_tables.route_kind[(size_t)r] == ROUTE_KIND_MAIN) {
			r_tables.main_route = r;
		}
	}
	copy_int(p_packed["route_closed"], r_tables.route_closed);
	copy_f64(p_packed["route_length"], r_tables.route_length);
	copy_f64(p_packed["route_spacing"], r_tables.route_spacing);
	copy_int(p_packed["route_fork"], r_tables.route_fork);
	copy_int(p_packed["route_merge"], r_tables.route_merge);
	copy_f64(p_packed["route_fork_along"], r_tables.route_fork_along);
	copy_f64(p_packed["route_merge_along"], r_tables.route_merge_along);
	copy_f64(p_packed["route_min_speed"], r_tables.route_min_speed);
	copy_f64(p_packed["route_min_boost"], r_tables.route_min_boost);
	copy_int(p_packed["route_lane_count"], r_tables.route_lane_count);
	copy_int(p_packed["route_sample_start"], r_tables.route_sample_start);
	copy_vec3(p_packed["route_pos"], r_tables.route_pos);
	copy_vec3(p_packed["route_tangent"], r_tables.route_tangent);
	copy_vec3(p_packed["route_up"], r_tables.route_up);
	copy_f64(p_packed["route_half_left"], r_tables.route_half_left);
	copy_f64(p_packed["route_half_right"], r_tables.route_half_right);
	copy_f64(p_packed["route_clear_left"], r_tables.route_clear_left);
	copy_f64(p_packed["route_clear_right"], r_tables.route_clear_right);
	copy_int(p_packed["route_edge_flags"], r_tables.route_edge_flags);
	copy_f64(p_packed["route_s_main"], r_tables.route_s_main);
	copy_int(p_packed["route_span_next"], r_tables.route_span_next);
	copy_int(p_packed["route_lane_start"], r_tables.route_lane_start);
	copy_f64(p_packed["route_lane_offset"], r_tables.route_lane_offset);
	copy_int(p_packed["route_hint_start"], r_tables.route_hint_start);
	copy_int(p_packed["route_hint_flags"], r_tables.route_hint_flags);
	copy_int(p_packed["route_cap_start"], r_tables.route_cap_start);
	copy_f64(p_packed["route_speed_cap"], r_tables.route_speed_cap);
	copy_int(p_packed["route_span_start"], r_tables.route_span_start);
	copy_f64(p_packed["span_from"], r_tables.span_from);
	copy_f64(p_packed["span_to"], r_tables.span_to);
	copy_f64(p_packed["span_lat_lo"], r_tables.span_lat_lo);
	copy_f64(p_packed["span_lat_hi"], r_tables.span_lat_hi);
	copy_f64(p_packed["span_value"], r_tables.span_value);
	copy_int(p_packed["span_kind"], r_tables.span_kind);
	copy_int(p_packed["span_ref"], r_tables.span_ref);
	copy_int(p_packed["span_side"], r_tables.span_side);
	const PackedVector3Array b_origin = p_packed["box_origin"];
	const PackedVector3Array b_x = p_packed["box_x"];
	const PackedVector3Array b_y = p_packed["box_y"];
	const PackedVector3Array b_z = p_packed["box_z"];
	r_tables.box_pose.assign((size_t)b_origin.size(), Transform3D());
	for (int64_t b = 0; b < b_origin.size(); ++b) {
		r_tables.box_pose[(size_t)b] = Transform3D(Basis(b_x[b], b_y[b], b_z[b]), b_origin[b]);
	}
	copy_int(p_packed["box_route"], r_tables.box_route);
	copy_f64(p_packed["box_along"], r_tables.box_along);
}

} // namespace

double s_tolerance(double p_s) {
	const float f = (float)std::fabs(p_s);
	const double ulp = (double)std::nextafter(f, std::numeric_limits<float>::infinity()) - (double)f;
	const double scaled = S_TOLERANCE_ULPS * ulp;
	return std::isfinite(scaled) && scaled > S_TOLERANCE_FLOOR ? scaled : S_TOLERANCE_FLOOR;
}

String validate_course(const Dictionary &p_packed) {
	String problem = course_keys_problem(p_packed);
	if (!problem.is_empty()) {
		return problem;
	}
	int64_t gates = 0;
	problem = gate_tables_problem(p_packed, gates);
	if (!problem.is_empty()) {
		return problem;
	}
	problem = links_problem(p_packed, gates);
	if (!problem.is_empty()) {
		return problem;
	}
	problem = key_groups_problem(p_packed);
	if (problem.is_empty()) {
		problem = respawn_sizes_problem(p_packed);
	}
	if (problem.is_empty()) {
		problem = respawn_rows_problem(p_packed, gates);
	}
	if (problem.is_empty()) {
		problem = gate_respawn_problem(p_packed, gates);
	}
	if (problem.is_empty()) {
		problem = grid_tables_problem(p_packed, gates);
	}
	if (problem.is_empty()) {
		problem = routes_problem(p_packed);
	}
	if (!problem.is_empty()) {
		return problem;
	}
	// The respawn order needs the sector evaluation, so it runs on loaded tables (load time; allocates).
	CourseTables tables;
	load_course(p_packed, tables);
	return respawn_order_problem(tables);
}

void load_course(const Dictionary &p_packed, CourseTables &r_tables) {
	const PackedVector3Array origin = p_packed["gate_origin"];
	const PackedVector2Array half = p_packed["gate_half"];
	const PackedFloat32Array s = p_packed["gate_s"];
	r_tables.gate_count = origin.size();
	r_tables.lap_length = p_packed["lap_length"];
	copy_vec3(origin, r_tables.origin);
	copy_vec3(p_packed["gate_right"], r_tables.right);
	copy_vec3(p_packed["gate_up"], r_tables.up);
	copy_vec3(p_packed["gate_fwd"], r_tables.fwd);
	r_tables.half_w.assign((size_t)r_tables.gate_count, 0.0);
	r_tables.half_h.assign((size_t)r_tables.gate_count, 0.0);
	r_tables.s.assign((size_t)r_tables.gate_count, 0.0);
	for (int64_t g = 0; g < r_tables.gate_count; ++g) {
		r_tables.half_w[(size_t)g] = (double)half[g].x;
		r_tables.half_h[(size_t)g] = (double)half[g].y;
		r_tables.s[(size_t)g] = (double)s[g];
	}
	copy_int(p_packed["gate_group"], r_tables.group);
	copy_int(p_packed["gate_next_start"], r_tables.next_start);
	copy_int(p_packed["gate_next"], r_tables.next);
	copy_int(p_packed["gate_prev_start"], r_tables.prev_start);
	copy_int(p_packed["gate_prev"], r_tables.prev);
	copy_int(p_packed["key_groups"], r_tables.key_groups);
	copy_int(p_packed["gate_respawn"], r_tables.gate_respawn);
	const PackedVector3Array r_origin = p_packed["respawn_origin"];
	const PackedVector3Array r_x = p_packed["respawn_x"];
	const PackedVector3Array r_y = p_packed["respawn_y"];
	const PackedVector3Array r_z = p_packed["respawn_z"];
	r_tables.respawn_pose.assign((size_t)r_origin.size(), Transform3D());
	for (int64_t r = 0; r < r_origin.size(); ++r) {
		r_tables.respawn_pose[(size_t)r] = Transform3D(Basis(r_x[r], r_y[r], r_z[r]), r_origin[r]);
	}
	copy_int(p_packed["respawn_sector_gate"], r_tables.respawn_sector_gate);
	copy_int(p_packed["respawn_sector_link"], r_tables.respawn_sector_link);
	copy_int(p_packed["respawn_fallback"], r_tables.respawn_fallback);
	const PackedVector3Array g_origin = p_packed["grid_origin"];
	r_tables.grid_origin.assign((size_t)g_origin.size(), Vector3());
	for (int64_t k = 0; k < g_origin.size(); ++k) {
		r_tables.grid_origin[(size_t)k] = g_origin[k];
	}
	copy_int(p_packed["grid_sector_gate"], r_tables.grid_sector_gate);
	copy_int(p_packed["grid_sector_link"], r_tables.grid_sector_link);
	load_routes(p_packed, r_tables);
	derive_lanes(r_tables);
}

namespace {

/// True when some path from p_fork, never entering p_avoid, reaches a path end: a group-0 gate other than the start, or a
/// gate with no next link. Load time (allocates).
bool path_escapes(const CourseTables &p_c, int64_t p_fork, int64_t p_avoid) {
	std::vector<char> seen((size_t)p_c.gate_count, 0);
	std::vector<int64_t> stack;
	stack.push_back(p_fork);
	seen[(size_t)p_fork] = 1;
	while (!stack.empty()) {
		const int64_t g = stack.back();
		stack.pop_back();
		const int64_t first = p_c.next_start[(size_t)g];
		const int64_t last = p_c.next_start[(size_t)g + 1];
		if (g != p_fork && (p_c.group[(size_t)g] == LAP_GROUP || first == last)) {
			return true;
		}
		for (int64_t i = first; i < last; ++i) {
			const int64_t n = p_c.next[(size_t)i];
			if (n != p_avoid && !seen[(size_t)n]) {
				seen[(size_t)n] = 1;
				stack.push_back(n);
			}
		}
	}
	return false;
}

/// The merge of fork p_fork (ADR-0004 v3.5 section 4 "Lanes"): the first gate, in breadth-first order of the next links from
/// p_fork (paths stopped at group-0 gates), that every such path reaches; -1 when none. The immediate post-dominator is the
/// first post-dominator any path meets, so it has the fewest links from the fork. Load time (allocates).
int64_t merge_of(const CourseTables &p_c, int64_t p_fork) {
	std::vector<char> seen((size_t)p_c.gate_count, 0);
	std::vector<int64_t> order;
	order.push_back(p_fork);
	seen[(size_t)p_fork] = 1;
	for (size_t q = 0; q < order.size(); ++q) {
		const int64_t g = order[q];
		if (g != p_fork) {
			if (!path_escapes(p_c, p_fork, g)) {
				return g;
			}
			if (p_c.group[(size_t)g] == LAP_GROUP) {
				continue;
			}
		}
		for (int64_t i = p_c.next_start[(size_t)g]; i < p_c.next_start[(size_t)g + 1]; ++i) {
			const int64_t n = p_c.next[(size_t)i];
			if (!seen[(size_t)n]) {
				seen[(size_t)n] = 1;
				order.push_back(n);
			}
		}
	}
	return -1;
}

} // namespace

void derive_lanes(CourseTables &r_c) {
	const int64_t sectors = (int64_t)r_c.next.size();
	r_c.sector_gate.assign((size_t)sectors, 0);
	for (int64_t g = 0; g < r_c.gate_count; ++g) {
		for (int64_t i = r_c.next_start[(size_t)g]; i < r_c.next_start[(size_t)g + 1]; ++i) {
			r_c.sector_gate[(size_t)i] = (int32_t)g;
		}
	}
	r_c.fork_gate.clear();
	r_c.fork_merge.clear();
	r_c.fork_lane_start.assign(1, 0);
	r_c.lane_fork.clear();
	r_c.lane_sector_start.assign(1, 0);
	r_c.lane_sector.clear();
	std::vector<std::vector<int32_t>> per_sector((size_t)sectors);
	for (int64_t f = 0; f < r_c.gate_count; ++f) {
		const int64_t first = r_c.next_start[(size_t)f];
		const int64_t links = r_c.next_start[(size_t)f + 1] - first;
		if (links < 2) {
			continue;
		}
		const int64_t merge = merge_of(r_c, f);
		const int32_t fork_index = (int32_t)r_c.fork_gate.size();
		r_c.fork_gate.push_back((int32_t)f);
		r_c.fork_merge.push_back((int32_t)merge);
		for (int64_t k = 0; merge >= 0 && k < links; ++k) {
			const int32_t lane = (int32_t)r_c.lane_fork.size();
			std::vector<char> in_lane((size_t)sectors, 0);
			std::vector<int64_t> stack;
			stack.push_back(first + k);
			in_lane[(size_t)(first + k)] = 1;
			while (!stack.empty()) {
				const int64_t sec = stack.back();
				stack.pop_back();
				const int64_t b = r_c.next[(size_t)sec];
				if (b == merge || r_c.group[(size_t)b] == LAP_GROUP) {
					continue;
				}
				for (int64_t i = r_c.next_start[(size_t)b]; i < r_c.next_start[(size_t)b + 1]; ++i) {
					if (!in_lane[(size_t)i]) {
						in_lane[(size_t)i] = 1;
						stack.push_back(i);
					}
				}
			}
			r_c.lane_fork.push_back(fork_index);
			for (int64_t sec = 0; sec < sectors; ++sec) {
				if (in_lane[(size_t)sec]) {
					r_c.lane_sector.push_back((int32_t)sec);
					per_sector[(size_t)sec].push_back(lane);
				}
			}
			r_c.lane_sector_start.push_back((int32_t)r_c.lane_sector.size());
		}
		r_c.fork_lane_start.push_back((int32_t)r_c.lane_fork.size());
	}
	r_c.sector_lane_start.assign(1, 0);
	r_c.sector_lane.clear();
	for (int64_t sec = 0; sec < sectors; ++sec) {
		for (int32_t lane : per_sector[(size_t)sec]) {
			r_c.sector_lane.push_back(lane);
		}
		r_c.sector_lane_start.push_back((int32_t)r_c.sector_lane.size());
	}
}

String validate_tuning(const Dictionary &p_packed) {
	String problem = key_problem(p_packed, "schema_version", Variant::INT);
	if (!problem.is_empty()) {
		return problem;
	}
	const int64_t version = p_packed["schema_version"];
	if (version != TUNING_SCHEMA_VERSION) {
		return String("packed key 'schema_version' is ") + inum(version) + ", expected " + inum(TUNING_SCHEMA_VERSION);
	}
	const char *floats[] = { "progress_rate_cap", "progress_slack", "wrong_way_distance", "wrong_way_clear", "lost_distance", "locate_window_m" };
	for (const char *name : floats) {
		problem = key_problem(p_packed, name, Variant::FLOAT);
		if (!problem.is_empty()) {
			return problem;
		}
		const double v = p_packed[String(name)];
		if (!std::isfinite(v) || v <= 0.0) {
			return String("packed key '") + name + "' is " + String::num(v) + ", expected a finite value > 0";
		}
	}
	problem = key_problem(p_packed, "offcourse_search_interval_ticks", Variant::INT);
	if (!problem.is_empty()) {
		return problem;
	}
	const int64_t interval = p_packed["offcourse_search_interval_ticks"];
	if (interval < 1) {
		return String("packed key 'offcourse_search_interval_ticks' is ") + inum(interval) + ", expected >= 1";
	}
	return String();
}

void load_tuning(const Dictionary &p_packed, ProgressTuning &r_tuning) {
	r_tuning.progress_rate_cap = p_packed["progress_rate_cap"];
	r_tuning.progress_slack = p_packed["progress_slack"];
	r_tuning.offcourse_search_interval_ticks = p_packed["offcourse_search_interval_ticks"];
	r_tuning.wrong_way_distance = p_packed["wrong_way_distance"];
	r_tuning.wrong_way_clear = p_packed["wrong_way_clear"];
	r_tuning.lost_distance = p_packed["lost_distance"];
	r_tuning.locate_window_m = p_packed["locate_window_m"];
}

// PER_TICK_BEGIN
namespace {

inline double dot3(const double *p_a, const double *p_b) {
	return p_a[0] * p_b[0] + p_a[1] * p_b[1] + p_a[2] * p_b[2];
}

inline double clamp01(double p_t) {
	return p_t < 0.0 ? 0.0 : (p_t > 1.0 ? 1.0 : p_t);
}

/// Lerp of two unit axes at t, renormalised (the builder's normalized().lerp(...).normalized()).
inline void lerp_axis(const double *p_a, const double *p_b, double p_t, double r_out[3]) {
	for (int i = 0; i < 3; ++i) {
		r_out[i] = p_a[i] + (p_b[i] - p_a[i]) * p_t;
	}
	const double len = std::sqrt(dot3(r_out, r_out));
	if (len > AXIS_LENGTH_EPSILON) {
		for (int i = 0; i < 3; ++i) {
			r_out[i] /= len;
		}
	} else {
		for (int i = 0; i < 3; ++i) {
			r_out[i] = p_a[i];
		}
	}
}

inline int64_t link_count(const CourseTables &p_c, int64_t p_gate) {
	return (int64_t)p_c.next_start[(size_t)p_gate + 1] - (int64_t)p_c.next_start[(size_t)p_gate];
}

inline int64_t sector_end(const CourseTables &p_c, int64_t p_gate, int64_t p_link) {
	return (int64_t)p_c.next[(size_t)((int64_t)p_c.next_start[(size_t)p_gate] + p_link)];
}

/// s of sector (p_gate, p_link) at fraction p_t (ADR-0004 section 4 step 4): s_b counts as lap_length when b is in group 0.
inline double sector_s(const CourseTables &p_c, int64_t p_gate, int64_t p_link, double p_t) {
	const int64_t b = sector_end(p_c, p_gate, p_link);
	const double s_a = p_c.s[(size_t)p_gate];
	const double s_b = p_c.group[(size_t)b] == LAP_GROUP ? p_c.lap_length : p_c.s[(size_t)b];
	return s_a + (s_b - s_a) * p_t;
}

/// raw = (lap - 1) x lap_length + s (ADR-0004 section 4 step 5). The group-0 wrap allowance (ADR-0004 section 9, v3.3): in a
/// sector that ends on the line, a kart whose key state is "just past the line" (key_next == 0 with key groups present, as
/// after a forward line crossing or a relocate there) reads s - lap_length, so a respawn behind the line gains no progress.
inline double raw_distance(const CourseTables &p_c, const ProgressState &p_st) {
	const int64_t b = sector_end(p_c, p_st.gate, p_st.link);
	const bool wrapped = p_c.group[(size_t)b] == LAP_GROUP && !p_c.key_groups.empty() && p_st.key_next == 0;
	return (double)(p_st.lap - 1) * p_c.lap_length + p_st.s - (wrapped ? p_c.lap_length : 0.0);
}

/// The lap rule (ADR-0004 section 5, GDD 3.3.2) for a forward line crossing: with every key crossed the lap counts, and a lap
/// above max_lap is a new lap (frozen LapCounter: "a lap only counts the first time it is reached"); with a key missing the
/// crossing is refused and snaps. Either way key_next restarts at 0.
inline void line_forward(const CourseTables &p_c, ProgressState &r_st, bool &r_snap) {
	if (r_st.key_next == (int64_t)p_c.key_groups.size()) {
		r_st.lap += 1;
		r_st.line_crossed = 1;
		if (r_st.lap > r_st.max_lap) {
			r_st.max_lap = r_st.lap;
			r_st.new_lap = true;
		}
	} else {
		r_st.refused_key_next = r_st.key_next;
		r_st.rejected_crossings += 1;
		r_st.invalid_wraps += 1;
		r_st.crossing_rejected = true;
		r_snap = true;
	}
	r_st.key_next = 0;
}

/// The lap rule for a backward line crossing, then a snap. Undoing a refused crossing restores the key state saved at the refusal
/// (refused_key_next; owner decision 2026-12-05, option (a)), so reversing over the line and crossing it again earns no lap
/// until the missed key is crossed. Otherwise the lap is lowered (max_lap stays) and key_next becomes key_groups.size()
/// (every key of the previous lap counts as crossed), as in the frozen LapCounter.
inline void line_backward(const CourseTables &p_c, ProgressState &r_st, bool &r_snap) {
	if (r_st.invalid_wraps > 0) {
		r_st.invalid_wraps -= 1;
		r_st.key_next = r_st.refused_key_next;
	} else {
		r_st.lap -= 1;
		r_st.line_crossed = -1;
		r_st.key_next = (int64_t)p_c.key_groups.size();
	}
	r_snap = true;
}

/// The lap rule (ADR-0004 section 5) for a forward crossing of gate p_gate.
inline void cross_forward(const CourseTables &p_c, ProgressState &r_st, int64_t p_gate, bool &r_snap) {
	const int64_t keys = (int64_t)p_c.key_groups.size();
	const int32_t grp = p_c.group[(size_t)p_gate];
	if (grp == LAP_GROUP) {
		line_forward(p_c, r_st, r_snap);
	} else if (r_st.key_next < keys && grp == p_c.key_groups[(size_t)r_st.key_next]) {
		r_st.key_next += 1;
	}
}

/// The lap rule (ADR-0004 section 5) for a backward crossing of gate p_gate.
inline void cross_backward(const CourseTables &p_c, ProgressState &r_st, int64_t p_gate, bool &r_snap) {
	const int32_t grp = p_c.group[(size_t)p_gate];
	if (grp == LAP_GROUP) {
		line_backward(p_c, r_st, r_snap);
	} else if (r_st.key_next > 0 && grp == p_c.key_groups[(size_t)(r_st.key_next - 1)]) {
		r_st.key_next -= 1;
	}
}

/// The best sector seen by a search.
struct Best {
	int64_t gate = -1;
	int64_t link = -1;
	SectorEval eval;
	bool found = false;
};

/// True when sector (p_gate, p_link) evaluated as p_e beats p_best: a smaller outside, or an equal one at a lower gate, then
/// a lower link (the builder's `_sector_of` order, whatever order a search evaluates in; GDD E14).
inline bool beats(const SectorEval &p_e, int64_t p_gate, int64_t p_link, const Best &p_best) {
	if (!p_best.found) {
		return true;
	}
	if (p_e.outside != p_best.eval.outside) {
		return p_e.outside < p_best.eval.outside;
	}
	return p_gate != p_best.gate ? p_gate < p_best.gate : p_link < p_best.link;
}

inline void consider_sector(const CourseTables &p_c, int64_t p_gate, int64_t p_link, const double p_point[3], Best &r_best) {
	SectorEval e;
	eval_sector(p_c, p_gate, p_link, p_point, e);
	if (beats(e, p_gate, p_link, r_best)) {
		r_best.gate = p_gate;
		r_best.link = p_link;
		r_best.eval = e;
		r_best.found = true;
	}
}

inline void consider_gate(const CourseTables &p_c, int64_t p_gate, const double p_point[3], Best &r_best) {
	const int64_t links = link_count(p_c, p_gate);
	for (int64_t k = 0; k < links; ++k) {
		consider_sector(p_c, p_gate, k, p_point, r_best);
	}
}

/// The sectors of p_gate and of every gate up to p_depth links from it, each link taken either way (next or previous), so a
/// sibling sector at a fork or a merge (prev of next, next of prev) is "around" the cursor too (story 031 revise).
void search_around(const CourseTables &p_c, int64_t p_gate, int p_depth, const double p_point[3], Best &r_best) {
	consider_gate(p_c, p_gate, p_point, r_best);
	if (p_depth <= 0) {
		return;
	}
	for (int64_t i = p_c.next_start[(size_t)p_gate]; i < p_c.next_start[(size_t)p_gate + 1]; ++i) {
		search_around(p_c, p_c.next[(size_t)i], p_depth - 1, p_point, r_best);
	}
	for (int64_t i = p_c.prev_start[(size_t)p_gate]; i < p_c.prev_start[(size_t)p_gate + 1]; ++i) {
		search_around(p_c, p_c.prev[(size_t)i], p_depth - 1, p_point, r_best);
	}
}

/// Step 2, one forward crossing of the cursor's end gate b, to b's sector with the smallest outside. False (nothing crossed)
/// when that candidate is beyond lost_distance, not counting its distance past its own end gate, which the walk crosses next.
bool step_forward(const CourseTables &p_c, double p_lost, ProgressState &r_st, const double p_point[3], SectorEval &r_e, bool &r_snap) {
	const int64_t b = sector_end(p_c, r_st.gate, r_st.link);
	Best cand;
	consider_gate(p_c, b, p_point, cand);
	if (!(cand.found && cand.eval.outside - (cand.eval.d_b > 0.0 ? cand.eval.d_b : 0.0) <= p_lost)) {
		return false;
	}
	cross_forward(p_c, r_st, b, r_snap);
	r_st.gate = cand.gate;
	r_st.link = cand.link;
	r_e = cand.eval;
	return true;
}

/// Step 2, one backward crossing of the cursor's start gate a, to the sector ending at a with the smallest outside. False when
/// that candidate is beyond lost_distance, not counting its distance behind its own start gate.
bool step_backward(const CourseTables &p_c, double p_lost, ProgressState &r_st, const double p_point[3], SectorEval &r_e, bool &r_snap) {
	const int64_t a = r_st.gate;
	Best cand;
	for (int64_t i = p_c.prev_start[(size_t)a]; i < p_c.prev_start[(size_t)a + 1]; ++i) {
		const int64_t p = p_c.prev[(size_t)i];
		const int64_t links = link_count(p_c, p);
		for (int64_t k = 0; k < links; ++k) {
			if (sector_end(p_c, p, k) == a) {
				consider_sector(p_c, p, k, p_point, cand);
			}
		}
	}
	if (!(cand.found && cand.eval.outside - (cand.eval.d_a < 0.0 ? -cand.eval.d_a : 0.0) <= p_lost)) {
		return false;
	}
	cross_backward(p_c, r_st, a, r_snap);
	r_st.gate = cand.gate;
	r_st.link = cand.link;
	r_e = cand.eval;
	return true;
}

/// Steps 1-3 for a kart on course: the cursor's fraction, then up to MAX_SECTOR_STEPS crossings. True when the kart is now
/// off course (a candidate beyond lost_distance, or the final sector's outside beyond it).
bool walk_sectors(const CourseTables &p_c, double p_lost, ProgressState &r_st, const double p_point[3], SectorEval &r_e, bool &r_snap) {
	eval_sector(p_c, r_st.gate, r_st.link, p_point, r_e);
	for (int step = 0; step < MAX_SECTOR_STEPS; ++step) {
		bool crossed = false;
		if (r_e.past_b) {
			crossed = step_forward(p_c, p_lost, r_st, p_point, r_e, r_snap);
		} else if (r_e.behind_a) {
			crossed = step_backward(p_c, p_lost, r_st, p_point, r_e, r_snap);
		} else {
			break;
		}
		if (!crossed) {
			return true;
		}
	}
	return !(r_e.outside <= p_lost);
}

/// Step 3 for a kart already off course: the sectors up to LOCAL_SEARCH_LINKS links around the cursor, then the full search
/// on this slot's staggered tick. Neither credits a gate it skipped. True when found (cursor moved, r_e its evaluation).
bool off_course_search(const CourseTables &p_c, const ProgressTuning &p_tuning, ProgressState &r_st, const double p_point[3], int64_t p_tick, int64_t p_slot, SectorEval &r_e) {
	Best best;
	search_around(p_c, r_st.gate, LOCAL_SEARCH_LINKS, p_point, best);
	if (!(best.found && best.eval.outside <= p_tuning.lost_distance)) {
		const int64_t n = p_tuning.offcourse_search_interval_ticks;
		if (((p_tick + p_slot) % n + n) % n == 0) {
			r_st.full_searched = true;
			for (int64_t g = 0; g < p_c.gate_count; ++g) {
				consider_gate(p_c, g, p_point, best);
			}
		}
	}
	if (!(best.found && best.eval.outside <= p_tuning.lost_distance)) {
		return false;
	}
	r_st.gate = best.gate;
	r_st.link = best.link;
	r_st.off_course = false;
	r_e = best.eval;
	return true;
}

/// The story 031 L5 decision (story 032): a search recovery credits no gate it skipped, but when the recovered sector's raw
/// distance (read with the current lap and key state, the group-0 wrap allowance included) differs from the held distance by
/// more than LINE_JUMP_FRACTION x lap_length, the kart came back on the other side of the line, and the line rule runs once in
/// that direction (the frozen LapCounter's half-lap wrap test). Forward with every key crossed before the kart got lost counts
/// the lap; with a key missing it is refused (an illegal jump earns nothing; recoverable as any refused crossing); backward
/// lowers the lap or undoes a refusal. Without it lap and key_next would stay stale and smoothing would drag distance a lap.
void recovery_line_rule(const CourseTables &p_c, ProgressState &r_st, const SectorEval &p_e, double p_prev, bool &r_snap) {
	r_st.s = sector_s(p_c, r_st.gate, r_st.link, p_e.t);
	const double jump = raw_distance(p_c, r_st) - p_prev;
	const double half = LINE_JUMP_FRACTION * p_c.lap_length;
	if (jump < -half) {
		line_forward(p_c, r_st, r_snap);
	} else if (jump > half) {
		line_backward(p_c, r_st, r_snap);
	}
}

/// Steps 4-5: raw progress from the cursor's sector, then the smoothed distance (snap on a rejected or backward line crossing).
void smooth_distance(const CourseTables &p_c, const ProgressTuning &p_tuning, ProgressState &r_st, const SectorEval &p_e, double p_prev, double p_moved, bool p_snap) {
	r_st.s = sector_s(p_c, r_st.gate, r_st.link, p_e.t);
	const double raw = raw_distance(p_c, r_st);
	if (p_snap) {
		r_st.distance = raw;
		r_st.snapped = true;
		return;
	}
	const double allow = p_tuning.progress_rate_cap * p_moved + p_tuning.progress_slack;
	double delta = raw - p_prev;
	delta = delta < -allow ? -allow : (delta > allow ? allow : delta);
	r_st.distance = p_prev + delta;
}

/// The wrong-way rule (ADR-0004 section 4 step 6, GDD 4.6) for a distance change p_delta.
inline void wrong_way_update(const ProgressTuning &p_tuning, ProgressState &r_st, double p_delta) {
	if (p_delta < 0.0) {
		r_st.back_run -= p_delta;
		r_st.forward_run = 0.0;
	} else if (p_delta > 0.0) {
		r_st.back_run = r_st.back_run > p_delta ? r_st.back_run - p_delta : 0.0;
		r_st.forward_run += p_delta;
		if (r_st.forward_run >= p_tuning.wrong_way_clear) {
			r_st.back_run = 0.0;
			r_st.wrong_way = false;
		}
	}
	if (r_st.back_run >= p_tuning.wrong_way_distance) {
		r_st.wrong_way = true;
	}
}

/// Steps 6-7: wrong way from the distance change (a snap tick and a held tick add nothing), then the safe gate.
void finish_tick(const ProgressTuning &p_tuning, ProgressState &r_st, double p_prev, bool p_held, bool p_snap, bool p_safe) {
	if (!p_held && !p_snap) {
		wrong_way_update(p_tuning, r_st, r_st.distance - p_prev);
	}
	if (p_safe) {
		r_st.safe_gate = r_st.gate;
	}
}

} // namespace

bool sector_valid(const CourseTables &p_tables, int64_t p_gate, int64_t p_link) {
	return p_gate >= 0 && p_gate < p_tables.gate_count && p_link >= 0 && p_link < link_count(p_tables, p_gate);
}

void eval_sector(const CourseTables &p_c, int64_t p_gate, int64_t p_link, const double p_point[3], SectorEval &r_eval) {
	// Bit-reproducible only under the pinned float flags: MSVC /fp:precise does not contract a * b + c into an FMA here; a
	// build that contracts would move the last bits (ADR-0007 section 4, same-machine determinism).
	const int64_t b = sector_end(p_c, p_gate, p_link);
	const double *o_a = p_c.origin.data() + 3 * p_gate;
	const double *o_b = p_c.origin.data() + 3 * b;
	const double rel_a[3] = { p_point[0] - o_a[0], p_point[1] - o_a[1], p_point[2] - o_a[2] };
	const double rel_b[3] = { p_point[0] - o_b[0], p_point[1] - o_b[1], p_point[2] - o_b[2] };
	r_eval.d_a = dot3(rel_a, p_c.fwd.data() + 3 * p_gate);
	r_eval.d_b = dot3(rel_b, p_c.fwd.data() + 3 * b);
	r_eval.past_b = r_eval.d_b > 0.0;
	r_eval.behind_a = !r_eval.past_b && r_eval.d_a < 0.0;
	const double denom = r_eval.d_a - r_eval.d_b;
	if (std::fabs(denom) <= FRACTION_EPSILON) {
		r_eval.t = r_eval.past_b ? 1.0 : 0.0;
		r_eval.outside = std::numeric_limits<double>::infinity();
		return;
	}
	// With gates that are not parallel a point past both planes gives d_a - d_b < 0 and a negative t, which is not "behind a":
	// the plane side decides, and the distance beyond [0, 1] is measured per plane (story 030 carry-over).
	const double t = denom > 0.0 ? clamp01(r_eval.d_a / denom) : (r_eval.past_b ? 1.0 : 0.0);
	r_eval.t = t;
	double o[3];
	for (int i = 0; i < 3; ++i) {
		o[i] = o_a[i] + (o_b[i] - o_a[i]) * t;
	}
	double right[3];
	double up[3];
	lerp_axis(p_c.right.data() + 3 * p_gate, p_c.right.data() + 3 * b, t, right);
	lerp_axis(p_c.up.data() + 3 * p_gate, p_c.up.data() + 3 * b, t, up);
	const double hw = p_c.half_w[(size_t)p_gate] + (p_c.half_w[(size_t)b] - p_c.half_w[(size_t)p_gate]) * t;
	const double hh = p_c.half_h[(size_t)p_gate] + (p_c.half_h[(size_t)b] - p_c.half_h[(size_t)p_gate]) * t;
	const double rel[3] = { p_point[0] - o[0], p_point[1] - o[1], p_point[2] - o[2] };
	const double lateral = std::fabs(dot3(rel, right));
	const double vertical = std::fabs(dot3(rel, up));
	double outside = (lateral > hw ? lateral - hw : 0.0) + (vertical > hh ? vertical - hh : 0.0);
	outside += (r_eval.d_a < 0.0 ? -r_eval.d_a : 0.0) + (r_eval.d_b > 0.0 ? r_eval.d_b : 0.0);
	r_eval.outside = outside;
}

void full_search(const CourseTables &p_tables, const Vector3 &p_position, int64_t &r_gate, int64_t &r_link, double &r_outside) {
	const double point[3] = { (double)p_position.x, (double)p_position.y, (double)p_position.z };
	Best best;
	for (int64_t g = 0; g < p_tables.gate_count; ++g) {
		consider_gate(p_tables, g, point, best);
	}
	if (best.found && std::isfinite(best.eval.outside)) {
		r_gate = best.gate;
		r_link = best.link;
		r_outside = best.eval.outside;
	} else {
		r_gate = -1;
		r_link = -1;
		r_outside = std::numeric_limits<double>::infinity();
	}
}

bool lane_reassign(const CourseTables &p_c, ProgressState &r_st, const double p_point[3], SectorEval &r_e) {
	// Trigger: inside C's span (a kart past an end plane is a crossing, step 2) with a lateral or vertical excess.
	if (r_e.past_b || r_e.behind_a || !(r_e.outside > 0.0)) {
		return false;
	}
	const int64_t current = (int64_t)p_c.next_start[(size_t)r_st.gate] + r_st.link;
	const int64_t m0 = p_c.sector_lane_start[(size_t)current];
	const int64_t m1 = p_c.sector_lane_start[(size_t)current + 1];
	double best_outside = r_e.outside;
	int64_t best = -1;
	SectorEval best_e;
	int64_t last_fork = -1;
	// C's lanes are ascending, and a fork's lanes are contiguous, so each enclosing fork comes up once, in ascending gate
	// order; its lanes and their sectors are ascending too, so the first strictly smaller outside wins every tie.
	for (int64_t m = m0; m < m1; ++m) {
		const int64_t fork = p_c.lane_fork[(size_t)p_c.sector_lane[(size_t)m]];
		if (fork == last_fork) {
			continue;
		}
		last_fork = fork;
		for (int64_t lane = p_c.fork_lane_start[(size_t)fork]; lane < p_c.fork_lane_start[(size_t)fork + 1]; ++lane) {
			bool holds_current = false;
			for (int64_t j = m0; j < m1; ++j) {
				holds_current = holds_current || p_c.sector_lane[(size_t)j] == lane;
			}
			if (holds_current) {
				continue;
			}
			for (int64_t j = p_c.lane_sector_start[(size_t)lane]; j < p_c.lane_sector_start[(size_t)lane + 1]; ++j) {
				const int64_t sec = p_c.lane_sector[(size_t)j];
				const int64_t gate = p_c.sector_gate[(size_t)sec];
				SectorEval e;
				eval_sector(p_c, gate, sec - (int64_t)p_c.next_start[(size_t)gate], p_point, e);
				if (!e.past_b && !e.behind_a && e.outside < best_outside) {
					best_outside = e.outside;
					best = sec;
					best_e = e;
				}
			}
		}
	}
	if (best < 0) {
		return false;
	}
	r_st.gate = p_c.sector_gate[(size_t)best];
	r_st.link = best - (int64_t)p_c.next_start[(size_t)r_st.gate];
	r_e = best_e;
	return true;
}

void step_progress(const CourseTables &p_c, const ProgressTuning &p_tuning, ProgressState &r_st, const Vector3 &p_position, double p_moved, bool p_safe, int64_t p_tick, int64_t p_slot) {
	r_st.line_crossed = 0;
	r_st.crossing_rejected = false;
	r_st.new_lap = false;
	r_st.snapped = false;
	r_st.full_searched = false;
	if (!std::isfinite((double)p_position.x) || !std::isfinite((double)p_position.y) || !std::isfinite((double)p_position.z) || !std::isfinite(p_moved)) {
		return;
	}
	const double moved = p_moved > 0.0 ? p_moved : 0.0;
	const double point[3] = { (double)p_position.x, (double)p_position.y, (double)p_position.z };
	const double prev = r_st.distance;
	bool held = false;
	bool snap = false;
	SectorEval e;
	if (r_st.off_course) {
		// Step 2b runs whether or not the kart is off course: a kart held off course on one lane but inside another lane's
		// corridor is recovered here, with no search and nothing credited. Otherwise step 3's searches run as before.
		eval_sector(p_c, r_st.gate, r_st.link, point, e);
		// lane_reassign moves the cursor to X even when X's outside is still beyond lost_distance: the kart then stays off
		// course, s and distance stay held, and step 3's searches run from X.
		if (lane_reassign(p_c, r_st, point, e) && e.outside <= p_tuning.lost_distance) {
			r_st.off_course = false;
		} else {
			held = !off_course_search(p_c, p_tuning, r_st, point, p_tick, p_slot, e);
			if (!held) {
				recovery_line_rule(p_c, r_st, e, prev, snap);
			}
		}
	} else {
		held = walk_sectors(p_c, p_tuning.lost_distance, r_st, point, e, snap);
		// Step 2b after the walk; off course (step 3) is then judged on the re-assigned sector's outside.
		if (lane_reassign(p_c, r_st, point, e)) {
			held = !(e.outside <= p_tuning.lost_distance);
		}
		r_st.off_course = held;
	}
	// An off-course tick holds s and distance, even when the walk snapped on a crossing before it got lost (story 031 revise).
	if (!held) {
		smooth_distance(p_c, p_tuning, r_st, e, prev, moved, snap);
	}
	finish_tick(p_tuning, r_st, prev, held, snap, p_safe);
}

bool relocate_progress(const CourseTables &p_c, ProgressState &r_st, int64_t p_gate, int64_t p_link, const Vector3 &p_position) {
	if (!sector_valid(p_c, p_gate, p_link) || !std::isfinite((double)p_position.x) || !std::isfinite((double)p_position.y) || !std::isfinite((double)p_position.z)) {
		return false;
	}
	const double point[3] = { (double)p_position.x, (double)p_position.y, (double)p_position.z };
	SectorEval e;
	eval_sector(p_c, p_gate, p_link, point, e);
	r_st.gate = p_gate;
	r_st.link = p_link;
	r_st.off_course = false;
	r_st.line_crossed = 0;
	r_st.crossing_rejected = false;
	r_st.new_lap = false;
	r_st.full_searched = false;
	// A relocated kart starts the wrong-way rule afresh (story 031 revise; kept by story 032 for respawn and grid).
	r_st.back_run = 0.0;
	r_st.forward_run = 0.0;
	r_st.wrong_way = false;
	r_st.s = sector_s(p_c, p_gate, p_link, e.t);
	r_st.distance = raw_distance(p_c, r_st);
	r_st.snapped = true;
	return true;
}

int64_t respawn_index(const CourseTables &p_c, const ProgressState &p_st, bool p_fallback) {
	if (p_st.safe_gate < 0 || p_st.safe_gate >= p_c.gate_count) {
		return -1;
	}
	const int64_t r = p_c.gate_respawn[(size_t)p_st.safe_gate];
	return p_fallback ? (int64_t)p_c.respawn_fallback[(size_t)r] : r;
}

bool respawn_progress(const CourseTables &p_c, ProgressState &r_st, bool p_fallback) {
	return respawn_progress_at(p_c, r_st, respawn_index(p_c, r_st, p_fallback));
}

bool respawn_progress_at(const CourseTables &p_c, ProgressState &r_st, int64_t p_respawn) {
	if (p_respawn < 0 || (size_t)p_respawn >= p_c.respawn_pose.size()) {
		return false;
	}
	const size_t r = (size_t)p_respawn;
	return relocate_progress(p_c, r_st, p_c.respawn_sector_gate[r], p_c.respawn_sector_link[r], p_c.respawn_pose[r].origin);
}

bool relocate_search(const CourseTables &p_c, ProgressState &r_st, const Vector3 &p_position) {
	if (!p_position.is_finite()) {
		return false;
	}
	int64_t gate = -1;
	int64_t link = -1;
	double outside = 0.0;
	full_search(p_c, p_position, gate, link, outside);
	return gate >= 0 && relocate_progress(p_c, r_st, gate, link, p_position);
}

bool init_grid_progress(const CourseTables &p_c, ProgressState &r_st, int64_t p_slot) {
	if (p_slot < 0 || p_slot >= GRID_SLOTS || (size_t)p_slot >= p_c.grid_origin.size()) {
		return false;
	}
	const int64_t gate = p_c.grid_sector_gate[(size_t)p_slot];
	const int64_t link = p_c.grid_sector_link[(size_t)p_slot];
	if (!sector_valid(p_c, gate, link)) {
		return false;
	}
	ProgressState fresh;
	fresh.gate = gate;
	fresh.link = link;
	fresh.lap = 0;
	fresh.max_lap = 0;
	fresh.key_next = (int64_t)p_c.key_groups.size();
	fresh.safe_gate = gate;
	if (!relocate_progress(p_c, fresh, gate, link, p_c.grid_origin[(size_t)p_slot])) {
		return false;
	}
	r_st = fresh;
	return true;
}

// PER_TICK_END

namespace {

/// Raw in-lap s (m) of sector (p_gate, p_link) at `p_point`. Load time (the respawn order check); the sector must be valid.
double sector_s_at(const CourseTables &p_c, int64_t p_gate, int64_t p_link, const double p_point[3]) {
	SectorEval e;
	eval_sector(p_c, p_gate, p_link, p_point, e);
	return sector_s(p_c, p_gate, p_link, e.t);
}

} // namespace

/// Respawn order (story 032; ADR-0004 section 9 bake invariants, GDD 3.1.4, AC6): for every gate, its respawn and that
/// respawn's fallback never gain progress: a gate in group 0 uses a respawn whose sector ends on the line (behind it, the
/// wrapped default respawn), and any other gate one whose s is at most its gate_s. Load time.
String respawn_order_problem(const CourseTables &p_c) {
	for (int64_t g = 0; g < p_c.gate_count; ++g) {
		int64_t r = p_c.gate_respawn[(size_t)g];
		for (int pass = 0; pass < 2; ++pass) {
			const int64_t sg = p_c.respawn_sector_gate[(size_t)r];
			const int64_t sl = p_c.respawn_sector_link[(size_t)r];
			const int64_t end = (int64_t)p_c.next[(size_t)((int64_t)p_c.next_start[(size_t)sg] + sl)];
			if (p_c.group[(size_t)g] == LAP_GROUP) {
				if (p_c.group[(size_t)end] != LAP_GROUP) {
					return String("packed key 'gate_respawn'[") + inum(g) + "]: respawn " + inum(r) + " of a line gate is not behind the line (its sector does not end on group 0)";
				}
			} else {
				const Vector3 o = p_c.respawn_pose[(size_t)r].origin;
				const double point[3] = { (double)o.x, (double)o.y, (double)o.z };
				const double s = sector_s_at(p_c, sg, sl, point);
				if (s > p_c.s[(size_t)g] + s_tolerance(p_c.s[(size_t)g])) {
					return String("packed key 'gate_respawn'[") + inum(g) + "]: respawn " + inum(r) + " (s " + String::num(s) + ") is ahead of the gate (s " + String::num(p_c.s[(size_t)g]) + ")";
				}
			}
			r = p_c.respawn_fallback[(size_t)r];
		}
	}
	return String();
}

} // namespace course
} // namespace dogworks
