#include "course/course_tables.h"

#include <godot_cpp/variant/packed_float32_array.hpp>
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

} // namespace

String validate_course(const Dictionary &p_packed) {
	struct Key {
		const char *name;
		Variant::Type type;
	};
	const Key keys[] = {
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
	};
	for (const Key &k : keys) {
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
	const PackedVector3Array origin = p_packed["gate_origin"];
	const PackedVector3Array right = p_packed["gate_right"];
	const PackedVector3Array up = p_packed["gate_up"];
	const PackedVector3Array fwd = p_packed["gate_fwd"];
	const PackedVector2Array half = p_packed["gate_half"];
	const PackedFloat32Array s = p_packed["gate_s"];
	const PackedInt32Array group = p_packed["gate_group"];
	const int64_t gates = origin.size();
	if (gates < 2) {
		return String("packed key 'gate_origin' has ") + inum(gates) + " gates, expected at least 2";
	}
	const struct {
		const char *name;
		int64_t size;
	} sizes[] = { { "gate_right", right.size() }, { "gate_up", up.size() }, { "gate_fwd", fwd.size() }, { "gate_half", half.size() }, { "gate_s", s.size() }, { "gate_group", group.size() } };
	for (const auto &entry : sizes) {
		if (entry.size != gates) {
			return String("packed key '") + entry.name + "' has " + inum(entry.size) + " entries for " + inum(gates) + " gates";
		}
	}
	for (int64_t g = 0; g < gates; ++g) {
		if (!finite_vec(origin[g])) {
			return String("packed key 'gate_origin'[") + inum(g) + "] is not finite";
		}
		if (!unit_vec(right[g]) || !unit_vec(up[g]) || !unit_vec(fwd[g])) {
			return String("packed key 'gate_right', 'gate_up' or 'gate_fwd'[") + inum(g) + "] is not a unit vector";
		}
		if (!std::isfinite((double)half[g].x) || !std::isfinite((double)half[g].y) || half[g].x <= 0.0f || half[g].y <= 0.0f) {
			return String("packed key 'gate_half'[") + inum(g) + "] is not finite and > 0";
		}
		if (!std::isfinite((double)s[g]) || (double)s[g] < 0.0 || (double)s[g] > lap) {
			return String("packed key 'gate_s'[") + inum(g) + "] is outside [0, lap_length]";
		}
		if (group[g] < 0) {
			return String("packed key 'gate_group'[") + inum(g) + "] is negative";
		}
	}
	if (group[0] != LAP_GROUP) {
		return String("packed key 'gate_group'[0] is ") + inum(group[0]) + ", expected the lap group 0";
	}
	const PackedInt32Array next_start = p_packed["gate_next_start"];
	const PackedInt32Array next = p_packed["gate_next"];
	const PackedInt32Array prev_start = p_packed["gate_prev_start"];
	const PackedInt32Array prev = p_packed["gate_prev"];
	String problem = csr_problem(next_start, next, gates, "gate_next", true);
	if (!problem.is_empty()) {
		return problem;
	}
	problem = csr_problem(prev_start, prev, gates, "gate_prev", false);
	if (!problem.is_empty()) {
		return problem;
	}
	for (int64_t a = 0; a < gates; ++a) {
		for (int64_t i = next_start[a]; i < next_start[a + 1]; ++i) {
			if (!csr_contains(prev_start, prev, next[i], a)) {
				return String("packed key 'gate_prev' lacks gate ") + inum(a) + " before gate " + inum(next[i]);
			}
		}
		for (int64_t i = prev_start[a]; i < prev_start[a + 1]; ++i) {
			if (!csr_contains(next_start, next, prev[i], a)) {
				return String("packed key 'gate_prev' names gate ") + inum(prev[i]) + " before gate " + inum(a) + " but 'gate_next' does not link them";
			}
		}
	}
	const PackedInt32Array keys_packed = p_packed["key_groups"];
	for (int64_t i = 0; i < keys_packed.size(); ++i) {
		if (keys_packed[i] <= LAP_GROUP) {
			return String("packed key 'key_groups'[") + inum(i) + "] is " + inum(keys_packed[i]) + ", expected a group id > 0";
		}
	}
	return String();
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

/// The lap rule (ADR-0004 section 5) for a forward crossing of gate p_gate.
inline void cross_forward(const CourseTables &p_c, ProgressState &r_st, int64_t p_gate, bool &r_snap) {
	const int64_t keys = (int64_t)p_c.key_groups.size();
	const int32_t grp = p_c.group[(size_t)p_gate];
	if (grp == LAP_GROUP) {
		if (r_st.key_next == keys) {
			r_st.lap += 1;
			r_st.line_crossed = 1;
		} else {
			r_st.rejected_crossings += 1;
			r_st.invalid_wraps += 1;
			r_st.crossing_rejected = true;
			r_snap = true;
		}
		r_st.key_next = 0;
	} else if (r_st.key_next < keys && grp == p_c.key_groups[(size_t)r_st.key_next]) {
		r_st.key_next += 1;
	}
}

/// The lap rule (ADR-0004 section 5) for a backward crossing of gate p_gate.
inline void cross_backward(const CourseTables &p_c, ProgressState &r_st, int64_t p_gate, bool &r_snap) {
	const int64_t keys = (int64_t)p_c.key_groups.size();
	const int32_t grp = p_c.group[(size_t)p_gate];
	if (grp == LAP_GROUP) {
		if (r_st.invalid_wraps > 0) {
			r_st.invalid_wraps -= 1;
		} else {
			r_st.lap -= 1;
			r_st.line_crossed = -1;
		}
		r_st.key_next = keys;
		r_snap = true;
	} else if (r_st.key_next > 0 && grp == p_c.key_groups[(size_t)(r_st.key_next - 1)]) {
		r_st.key_next -= 1;
	}
}

/// The best sector seen by a search: smallest outside, the first one evaluated on a tie.
struct Best {
	int64_t gate = -1;
	int64_t link = -1;
	SectorEval eval;
	bool found = false;
};

inline void consider_gate(const CourseTables &p_c, int64_t p_gate, const double p_point[3], Best &r_best) {
	const int64_t links = link_count(p_c, p_gate);
	for (int64_t k = 0; k < links; ++k) {
		SectorEval e;
		eval_sector(p_c, p_gate, k, p_point, e);
		if (!r_best.found || e.outside < r_best.eval.outside) {
			r_best.gate = p_gate;
			r_best.link = k;
			r_best.eval = e;
			r_best.found = true;
		}
	}
}

/// The sectors of p_gate and of the gates up to p_depth links from it, along next links (p_forward) or previous links.
void search_around(const CourseTables &p_c, int64_t p_gate, int p_depth, bool p_forward, const double p_point[3], Best &r_best) {
	consider_gate(p_c, p_gate, p_point, r_best);
	if (p_depth <= 0) {
		return;
	}
	const int32_t *start = p_forward ? p_c.next_start.data() : p_c.prev_start.data();
	const int32_t *links = p_forward ? p_c.next.data() : p_c.prev.data();
	for (int64_t i = start[p_gate]; i < start[p_gate + 1]; ++i) {
		search_around(p_c, links[i], p_depth - 1, p_forward, p_point, r_best);
	}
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

} // namespace

bool sector_valid(const CourseTables &p_tables, int64_t p_gate, int64_t p_link) {
	return p_gate >= 0 && p_gate < p_tables.gate_count && p_link >= 0 && p_link < link_count(p_tables, p_gate);
}

void eval_sector(const CourseTables &p_c, int64_t p_gate, int64_t p_link, const double p_point[3], SectorEval &r_eval) {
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

void step_progress(const CourseTables &p_c, const ProgressTuning &p_tuning, ProgressState &r_st, const Vector3 &p_position, double p_moved, bool p_safe, int64_t p_tick, int64_t p_slot) {
	r_st.line_crossed = 0;
	r_st.crossing_rejected = false;
	r_st.snapped = false;
	r_st.full_searched = false;
	if (!std::isfinite((double)p_position.x) || !std::isfinite((double)p_position.y) || !std::isfinite((double)p_position.z) || !std::isfinite(p_moved)) {
		return;
	}
	const double moved = p_moved > 0.0 ? p_moved : 0.0;
	const double point[3] = { (double)p_position.x, (double)p_position.y, (double)p_position.z };
	const double prev = r_st.distance;
	const double lost = p_tuning.lost_distance;
	bool held = false;
	bool snap = false;
	SectorEval e;
	if (r_st.off_course) {
		// Step 3, later ticks: the sectors up to LOCAL_SEARCH_LINKS links around the cursor, then the full search on this
		// slot's staggered tick. Neither credits a gate it skipped.
		Best best;
		search_around(p_c, r_st.gate, LOCAL_SEARCH_LINKS, true, point, best);
		search_around(p_c, r_st.gate, LOCAL_SEARCH_LINKS, false, point, best);
		if (!(best.found && best.eval.outside <= lost)) {
			const int64_t n = p_tuning.offcourse_search_interval_ticks;
			if (((p_tick + p_slot) % n + n) % n == 0) {
				r_st.full_searched = true;
				for (int64_t g = 0; g < p_c.gate_count; ++g) {
					consider_gate(p_c, g, point, best);
				}
			}
		}
		if (best.found && best.eval.outside <= lost) {
			r_st.gate = best.gate;
			r_st.link = best.link;
			r_st.off_course = false;
			e = best.eval;
		} else {
			held = true;
		}
	} else {
		// Steps 1-2: the fraction of the cursor's sector, then forward or backward crossings, each to the candidate with the
		// smallest outside (ties to the lowest link). A candidate beyond lost_distance is not crossed: the kart is off course.
		eval_sector(p_c, r_st.gate, r_st.link, point, e);
		bool lost_now = false;
		for (int step = 0; step < MAX_SECTOR_STEPS; ++step) {
			if (e.past_b) {
				const int64_t b = sector_end(p_c, r_st.gate, r_st.link);
				Best cand;
				consider_gate(p_c, b, point, cand);
				// The distance past the candidate's own end gate is left out: the walk crosses that gate next.
				if (!(cand.found && cand.eval.outside - (cand.eval.d_b > 0.0 ? cand.eval.d_b : 0.0) <= lost)) {
					lost_now = true;
					break;
				}
				cross_forward(p_c, r_st, b, snap);
				r_st.gate = cand.gate;
				r_st.link = cand.link;
				e = cand.eval;
			} else if (e.behind_a) {
				const int64_t a = r_st.gate;
				Best cand;
				for (int64_t i = p_c.prev_start[(size_t)a]; i < p_c.prev_start[(size_t)a + 1]; ++i) {
					const int64_t p = p_c.prev[(size_t)i];
					const int64_t links = link_count(p_c, p);
					for (int64_t k = 0; k < links; ++k) {
						if (sector_end(p_c, p, k) != a) {
							continue;
						}
						SectorEval pe;
						eval_sector(p_c, p, k, point, pe);
						if (!cand.found || pe.outside < cand.eval.outside) {
							cand.gate = p;
							cand.link = k;
							cand.eval = pe;
							cand.found = true;
						}
					}
				}
				// The distance behind the candidate's start gate is left out: the walk crosses that gate next.
				if (!(cand.found && cand.eval.outside - (cand.eval.d_a < 0.0 ? -cand.eval.d_a : 0.0) <= lost)) {
					lost_now = true;
					break;
				}
				cross_backward(p_c, r_st, a, snap);
				r_st.gate = cand.gate;
				r_st.link = cand.link;
				e = cand.eval;
			} else {
				break;
			}
		}
		// Step 3: beyond lost_distance the kart is off course; s and distance are held and nothing more is credited.
		if (lost_now || !(e.outside <= lost)) {
			r_st.off_course = true;
			held = true;
		}
	}
	if (!held || snap) {
		// Steps 4-5: raw progress, then the smoothed distance (snap on a rejected or backward line crossing).
		r_st.s = sector_s(p_c, r_st.gate, r_st.link, e.t);
		const double raw = raw_distance(p_c, r_st);
		if (snap) {
			r_st.distance = raw;
			r_st.snapped = true;
		} else {
			const double allow = p_tuning.progress_rate_cap * moved + p_tuning.progress_slack;
			double delta = raw - prev;
			delta = delta < -allow ? -allow : (delta > allow ? allow : delta);
			r_st.distance = prev + delta;
		}
	}
	// Step 6: wrong way from the distance change; a snap tick and a held tick add nothing.
	if (!held && !snap) {
		wrong_way_update(p_tuning, r_st, r_st.distance - prev);
	}
	// Step 7: the safe gate.
	if (p_safe) {
		r_st.safe_gate = r_st.gate;
	}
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
	r_st.full_searched = false;
	r_st.s = sector_s(p_c, p_gate, p_link, e.t);
	r_st.distance = raw_distance(p_c, r_st);
	r_st.snapped = true;
	return true;
}
// PER_TICK_END

} // namespace course
} // namespace dogworks
