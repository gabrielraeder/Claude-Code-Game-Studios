#include "drive/surface_params.h"

#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/variant.hpp>

#include <cmath>
#include <utility>

using namespace godot;

namespace dogworks {
namespace drive {

namespace {

String inum(int64_t p_v) {
	return String::num_int64(p_v);
}

String num(double p_v) {
	return String::num(p_v);
}

/// "" when `p_d` holds `p_key` with Variant type `p_type`, otherwise the message naming the key.
String check_key(const Dictionary &p_d, const char *p_key, Variant::Type p_type) {
	const String key = String(p_key);
	if (!p_d.has(key)) {
		return String("surfaces key '") + key + "' is missing";
	}
	const Variant v = p_d[key];
	if (v.get_type() != p_type) {
		return String("surfaces key '") + key + "' has type " + Variant::get_type_name(v.get_type()) + ", expected " + Variant::get_type_name(p_type);
	}
	return String();
}

/// "" when `p_flag` is exactly 0 or 1, otherwise the message.
String check_flag(double p_flag, const char *p_name, int64_t p_id) {
	if (p_flag != 0.0 && p_flag != 1.0) {
		return String("surfaces id ") + inum(p_id) + " column '" + p_name + "' is " + num(p_flag) + " (a flag is 0 or 1)";
	}
	return String();
}

} // namespace

String parse_surfaces(const Dictionary &p_packed, SurfaceTable *r_out) {
	const Array keys = p_packed.keys();
	for (int64_t i = 0; i < keys.size(); i++) {
		const Variant key = keys[i];
		const bool is_text = key.get_type() == Variant::STRING;
		if (!is_text) {
			return String("surfaces: unknown key ") + String(key) + " (keys must be String, not StringName)";
		}
		if (String(key) != "schema_version" && String(key) != "ids" && String(key) != "rows") {
			return String("surfaces: unknown key ") + String(key);
		}
	}
	String problem = check_key(p_packed, "schema_version", Variant::INT);
	if (!problem.is_empty()) {
		return problem;
	}
	const int64_t version = p_packed["schema_version"];
	if (version != SURFACE_SCHEMA_VERSION) {
		return String("surfaces key 'schema_version' is ") + inum(version) + ", expected " + inum(SURFACE_SCHEMA_VERSION);
	}
	problem = check_key(p_packed, "ids", Variant::PACKED_INT32_ARRAY);
	if (problem.is_empty()) {
		problem = check_key(p_packed, "rows", Variant::PACKED_FLOAT64_ARRAY);
	}
	if (!problem.is_empty()) {
		return problem;
	}
	const PackedInt32Array ids = p_packed["ids"];
	const PackedFloat64Array rows = p_packed["rows"];
	if (ids.is_empty()) {
		return String("surfaces key 'ids' is empty (at least the road)");
	}
	if (rows.size() != ids.size() * SURFACE_ROW_STRIDE) {
		return String("surfaces key 'rows' has ") + inum(rows.size()) + " values, expected " + inum(ids.size() * SURFACE_ROW_STRIDE) + " (" + inum(ids.size()) + " ids of " + inum(SURFACE_ROW_STRIDE) + ")";
	}
	SurfaceTable out;
	out.index_of_id.assign((size_t)MAX_SURFACE_ID + 1, NO_SURFACE_ROW);
	for (int64_t i = 0; i < ids.size(); i++) {
		const int64_t id = ids[i];
		if (id < 0 || id > MAX_SURFACE_ID) {
			return String("surfaces key 'ids'[") + inum(i) + "] is " + inum(id) + ", expected 0 to " + inum(MAX_SURFACE_ID);
		}
		if (out.index_of_id[(size_t)id] != NO_SURFACE_ROW) {
			return String("surfaces key 'ids' repeats id ") + inum(id);
		}
		const double *r = rows.ptr() + i * SURFACE_ROW_STRIDE;
		for (int c = 0; c < SURFACE_ROW_STRIDE; c++) {
			if (!std::isfinite(r[c])) {
				return String("surfaces id ") + inum(id) + " column '" + SURFACE_ROW_KEYS[c] + "' is not finite";
			}
		}
		problem = check_flag(r[SURF_NEUTRAL], "neutral", id);
		if (problem.is_empty()) {
			problem = check_flag(r[SURF_DRIFT_ALLOWED], "drift_allowed", id);
		}
		if (problem.is_empty()) {
			problem = check_flag(r[SURF_BOOST_IGNORES], "boost_ignores", id);
		}
		if (!problem.is_empty()) {
			return problem;
		}
		const struct {
			int column;
			bool strictly_positive;
		} ranges[] = {
			{ SURF_MAX_SPEED_FRAC, true }, { SURF_GRIP_MULT, true }, { SURF_STEER_MULT, true }, { SURF_SURFACE_DECEL, true },
			{ SURF_DRAG, false }, { SURF_TAIL_TIME, false }, { SURF_BUMP_YAW, false }, { SURF_BUMP_CYCLES_PER_M, false }
		};
		for (const auto &range : ranges) {
			const double v = r[range.column];
			if (range.strictly_positive ? !(v > 0.0) : !(v >= 0.0)) {
				return String("surfaces id ") + inum(id) + " column '" + SURFACE_ROW_KEYS[range.column] + "' is " + num(v) + (range.strictly_positive ? " (must be > 0)" : " (must be >= 0)");
			}
		}
		SurfaceRow row;
		row.neutral = r[SURF_NEUTRAL] == 1.0;
		row.max_speed_frac = r[SURF_MAX_SPEED_FRAC];
		row.drag = r[SURF_DRAG];
		row.grip_mult = r[SURF_GRIP_MULT];
		row.steer_mult = r[SURF_STEER_MULT];
		row.drift_allowed = r[SURF_DRIFT_ALLOWED] == 1.0;
		row.surface_decel = r[SURF_SURFACE_DECEL];
		row.boost_ignores = r[SURF_BOOST_IGNORES] == 1.0;
		row.tail_time = r[SURF_TAIL_TIME];
		row.bump_yaw = r[SURF_BUMP_YAW];
		row.bump_cycles_per_m = r[SURF_BUMP_CYCLES_PER_M];
		out.index_of_id[(size_t)id] = (int16_t)out.rows.size();
		out.rows.push_back(row);
	}
	if (out.index_of_id[(size_t)ROAD_SURFACE_ID] == NO_SURFACE_ROW) {
		return String("surfaces key 'ids' has no id ") + inum(ROAD_SURFACE_ID) + " (the road)";
	}
	if (r_out != nullptr) {
		*r_out = std::move(out);
	}
	return String();
}

} // namespace drive
} // namespace dogworks
