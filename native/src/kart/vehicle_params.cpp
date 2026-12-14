#include "kart/vehicle_params.h"

#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>
#include <godot_cpp/variant/variant.hpp>

#include <cmath>
#include <utility>

using namespace godot;

namespace dogworks {
namespace kart {

namespace {

String inum(int64_t p_v) {
	return String::num_int64(p_v);
}

String num(double p_v) {
	return String::num(p_v);
}

/// "" when `p_d` holds `p_key` with Variant type `p_type`, otherwise the message naming the key.
String check_key(const Dictionary &p_d, const String &p_where, const char *p_key, Variant::Type p_type) {
	const String key = String(p_key);
	if (!p_d.has(key)) {
		return p_where + String(" key '") + key + "' is missing";
	}
	const Variant v = p_d[key];
	if (v.get_type() != p_type) {
		return p_where + String(" key '") + key + "' has type " + Variant::get_type_name(v.get_type()) + ", expected " + Variant::get_type_name(p_type);
	}
	return String();
}

/// "" when every key of `p_d` is a string that `p_is_known` accepts, otherwise the message naming the first other key.
String check_no_unknown_keys(const Dictionary &p_d, const String &p_where, bool (*p_is_known)(const String &)) {
	const Array keys = p_d.keys();
	for (int64_t i = 0; i < keys.size(); i++) {
		const Variant key = keys[i];
		// Only String keys: pack_native() builds its dictionaries with String keys, so a StringName key is a foreign key.
		const bool is_name = key.get_type() == Variant::STRING;
		if (!is_name || !p_is_known(String(key))) {
			return p_where + String(": unknown key ") + String(key);
		}
	}
	return String();
}

bool is_known_vehicle_key(const String &p_key) {
	if (p_key == "schema_version" || p_key == "drift_tier_times" || p_key == "drift_boost_times" || p_key == "start_boost_times" || p_key == "hit_slowdown_profiles" || p_key == "ground_probe_points") {
		return true;
	}
#define X(n) \
	if (p_key == #n) { \
		return true; \
	}
	DOGWORKS_VEHICLE_FLOAT_FIELDS(X)
#undef X
	return false;
}

bool is_known_config_key(const String &p_key) {
	return p_key == "schema_version" || p_key == "slide_max_sweeps" || p_key == "wall_skin" || p_key == "max_depenetration_per_tick" || p_key == "broadphase_margin" || p_key == "bot_push_mult" || p_key == "ground_ray_retry_offset_m";
}

/// Copies a PackedFloat32Array into doubles; returns the message for the first non-finite entry, "" when all are finite.
String copy_finite(const PackedFloat32Array &p_in, const char *p_key, std::vector<double> &r_out) {
	r_out.clear();
	r_out.reserve((size_t)p_in.size());
	for (int64_t i = 0; i < p_in.size(); i++) {
		const double v = p_in[i];
		if (!std::isfinite(v)) {
			return String("vehicle key '") + p_key + "'[" + inum(i) + "] is not finite";
		}
		r_out.push_back(v);
	}
	return String();
}

} // namespace

String parse_vehicle(const Dictionary &p_packed, VehicleParams *r_out) {
	const String where = "vehicle";
	String problem = check_no_unknown_keys(p_packed, where, is_known_vehicle_key);
	if (!problem.is_empty()) {
		return problem;
	}
	problem = check_key(p_packed, where, "schema_version", Variant::INT);
	if (!problem.is_empty()) {
		return problem;
	}
	const int64_t version = p_packed["schema_version"];
	if (version != VEHICLE_SCHEMA_VERSION) {
		return where + String(" key 'schema_version' is ") + inum(version) + ", expected " + inum(VEHICLE_SCHEMA_VERSION);
	}
	VehicleParams out;
#define X(n) \
	problem = check_key(p_packed, where, #n, Variant::FLOAT); \
	if (!problem.is_empty()) { \
		return problem; \
	} \
	out.n = p_packed[#n]; \
	if (!std::isfinite(out.n)) { \
		return where + String(" key '" #n "' is not finite"); \
	}
	DOGWORKS_VEHICLE_FLOAT_FIELDS(X)
#undef X
	const struct {
		const char *key;
		Variant::Type type;
	} array_keys[] = {
		{ "drift_tier_times", Variant::PACKED_FLOAT32_ARRAY },
		{ "drift_boost_times", Variant::PACKED_FLOAT32_ARRAY },
		{ "start_boost_times", Variant::PACKED_FLOAT32_ARRAY },
		{ "hit_slowdown_profiles", Variant::PACKED_FLOAT32_ARRAY },
		{ "ground_probe_points", Variant::PACKED_VECTOR3_ARRAY },
	};
	for (const auto &k : array_keys) {
		problem = check_key(p_packed, where, k.key, k.type);
		if (!problem.is_empty()) {
			return problem;
		}
	}
	problem = copy_finite(p_packed["drift_tier_times"], "drift_tier_times", out.drift_tier_times);
	if (problem.is_empty()) {
		problem = copy_finite(p_packed["drift_boost_times"], "drift_boost_times", out.drift_boost_times);
	}
	if (problem.is_empty()) {
		problem = copy_finite(p_packed["start_boost_times"], "start_boost_times", out.start_boost_times);
	}
	if (!problem.is_empty()) {
		return problem;
	}
	// Driving and Drift AC-23: ascending tier times, one boost entry per tier plus the "no tier" entry.
	const std::vector<double> &tiers = out.drift_tier_times;
	if (tiers.empty()) {
		return where + String(" key 'drift_tier_times' is empty (at least one tier)");
	}
	if (!(tiers[0] > 0.0)) {
		return where + String(" key 'drift_tier_times'[0] is ") + num(tiers[0]) + " (tier times are > 0)";
	}
	for (size_t i = 1; i < tiers.size(); i++) {
		if (!(tiers[i] > tiers[i - 1])) {
			return where + String(" key 'drift_tier_times'[") + inum((int64_t)i) + "] is not after [" + inum((int64_t)i - 1) + "] (tier times ascend)";
		}
	}
	if (out.drift_boost_times.size() != tiers.size() + 1) {
		return where + String(" key 'drift_boost_times' has ") + inum((int64_t)out.drift_boost_times.size()) + " entries, expected " + inum((int64_t)tiers.size() + 1) + " (tiers + 1)";
	}
	if ((int64_t)tiers.size() != DRIFT_TIER_COUNT) {
		return where + String(" key 'drift_tier_times' has ") + inum((int64_t)tiers.size()) + " entries, expected " + inum(DRIFT_TIER_COUNT) + " (3 tiers)";
	}
	// Driving and Drift E-23: index 0 is "no tier" and pays exactly 0, every entry >= 0, non-decreasing.
	const std::vector<double> &boosts = out.drift_boost_times;
	if (boosts[0] != 0.0) {
		return where + String(" key 'drift_boost_times'[0] is ") + num(boosts[0]) + " (index 0 is no tier and pays 0.0)";
	}
	for (size_t i = 1; i < boosts.size(); i++) {
		if (boosts[i] < 0.0) {
			return where + String(" key 'drift_boost_times'[") + inum((int64_t)i) + "] is " + num(boosts[i]) + " (>= 0)";
		}
		if (boosts[i] < boosts[i - 1]) {
			return where + String(" key 'drift_boost_times'[") + inum((int64_t)i) + "] is below [" + inum((int64_t)i - 1) + "] (non-decreasing)";
		}
	}
	// Driving and Drift E-4 and section 7 (story 016, owner 2026-12-03): drift_yaw_range below drift_yaw_base keeps every
	// drift turning into its locked direction (AC-9 "never the opposite sign").
	if (!(out.drift_yaw_range < out.drift_yaw_base)) {
		return where + String(" key 'drift_yaw_range' is ") + num(out.drift_yaw_range) + ", not below 'drift_yaw_base' " + num(out.drift_yaw_base) + " (a drift must turn into its direction)";
	}
	// Kart Physics GDD section 7 structural ranges.
	if (!(out.radius > 0.0)) {
		return where + String(" key 'radius' is ") + num(out.radius) + " (> 0)";
	}
	if (!(out.sweep_center_height > 0.0)) {
		return where + String(" key 'sweep_center_height' is ") + num(out.sweep_center_height) + " (> 0)";
	}
	if (!(out.probe_lift >= 0.0)) {
		return where + String(" key 'probe_lift' is ") + num(out.probe_lift) + " (>= 0)";
	}
	if (!(out.ride_snap_margin >= 0.0)) {
		return where + String(" key 'ride_snap_margin' is ") + num(out.ride_snap_margin) + " (>= 0)";
	}
	if (!(out.up_smoothing > 0.0)) {
		return where + String(" key 'up_smoothing' is ") + num(out.up_smoothing) + " (> 0)";
	}
	if (!(out.air_up_smoothing > 0.0)) {
		return where + String(" key 'air_up_smoothing' is ") + num(out.air_up_smoothing) + " (> 0)";
	}
	if (!(out.ride_max_gap > 0.0)) {
		return where + String(" key 'ride_max_gap' is ") + num(out.ride_max_gap) + " (> 0)";
	}
	if (!(out.ride_max_gap < out.air_takeoff_gap)) {
		return where + String(" key 'ride_max_gap' is ") + num(out.ride_max_gap) + ", not below air_takeoff_gap " + num(out.air_takeoff_gap);
	}
	// Kart Physics GDD section 7 wall angle orderings (story 014 revision, owner 2026-12-03). The impact ramp divides by
	// max - min and the turnback ratio by max; the scrape fade divides by wall_scrape_max_angle - wall_impact_threshold_angle.
	if (!(out.wall_impact_max_angle > 0.0)) {
		return where + String(" key 'wall_impact_max_angle' is ") + num(out.wall_impact_max_angle) + " (> 0: the turnback ratio divides by it)";
	}
	// Kart Physics GDD section 7 bump ranges (story 022 review, engine item 1): the contact maths divides by
	// bump_full_impact_speed, sizes the capsule from bump_half_length and bump_radius, and weights the push by bump_push_mult.
	const struct {
		const char *key;
		double value;
	} positive[] = {
		{ "bump_half_length", out.bump_half_length }, { "bump_radius", out.bump_radius }, { "bump_push_mult", out.bump_push_mult },
		{ "bump_full_impact_speed", out.bump_full_impact_speed }, { "bump_max_height_diff", out.bump_max_height_diff },
		{ "bump_knock_max", out.bump_knock_max }, { "bump_knock_decay", out.bump_knock_decay },
	};
	for (const auto &entry : positive) {
		if (!(entry.value > 0.0)) {
			return where + String(" key '") + entry.key + "' is " + num(entry.value) + " (> 0)";
		}
	}
	if (!(out.bump_speed_loss >= 0.0 && out.bump_speed_loss <= 1.0)) {
		return where + String(" key 'bump_speed_loss' is ") + num(out.bump_speed_loss) + " (in [0, 1])";
	}
	if (!(out.bump_restitution >= 0.0 && out.bump_restitution <= 1.0)) {
		return where + String(" key 'bump_restitution' is ") + num(out.bump_restitution) + " (in [0, 1])";
	}
	if (!(out.bump_cooldown >= 0.0)) {
		return where + String(" key 'bump_cooldown' is ") + num(out.bump_cooldown) + " (>= 0)";
	}
	if (!(out.wall_impact_min_angle < out.wall_impact_max_angle)) {
		return where + String(" key 'wall_impact_min_angle' is ") + num(out.wall_impact_min_angle) + ", not below wall_impact_max_angle " + num(out.wall_impact_max_angle);
	}
	if (!(out.wall_impact_max_angle <= WALL_ANGLE_MAX_DEG)) {
		return where + String(" key 'wall_impact_max_angle' is ") + num(out.wall_impact_max_angle) + " (<= " + num(WALL_ANGLE_MAX_DEG) + ")";
	}
	if (!(out.wall_scrape_min_angle >= 0.0)) {
		return where + String(" key 'wall_scrape_min_angle' is ") + num(out.wall_scrape_min_angle) + " (>= 0)";
	}
	if (!(out.wall_scrape_min_angle <= out.wall_impact_threshold_angle)) {
		return where + String(" key 'wall_scrape_min_angle' is ") + num(out.wall_scrape_min_angle) + ", above wall_impact_threshold_angle " + num(out.wall_impact_threshold_angle);
	}
	if (!(out.wall_scrape_max_angle > out.wall_impact_threshold_angle)) {
		return where + String(" key 'wall_scrape_max_angle' is ") + num(out.wall_scrape_max_angle) + ", not above wall_impact_threshold_angle " + num(out.wall_impact_threshold_angle);
	}
	if (!(out.wall_scrape_max_angle <= WALL_ANGLE_MAX_DEG)) {
		return where + String(" key 'wall_scrape_max_angle' is ") + num(out.wall_scrape_max_angle) + " (<= " + num(WALL_ANGLE_MAX_DEG) + ")";
	}
	if (out.start_boost_times.size() != (size_t)START_BOOST_COUNT) {
		return where + String(" key 'start_boost_times' has ") + inum((int64_t)out.start_boost_times.size()) + " entries, expected " + inum(START_BOOST_COUNT) + " (no boost, then levels 1 to 3)";
	}
	const PackedFloat32Array rows = p_packed["hit_slowdown_profiles"];
	if (rows.size() != HIT_PROFILE_STRIDE * HIT_PROFILE_COUNT) {
		return where + String(" key 'hit_slowdown_profiles' has ") + inum(rows.size()) + " floats, expected " + inum(HIT_PROFILE_STRIDE * HIT_PROFILE_COUNT) + " (" + inum(HIT_PROFILE_COUNT) + " profiles of " + inum(HIT_PROFILE_STRIDE) + ")";
	}
	out.hit_slowdown_profiles.clear();
	for (int64_t i = 0; i < rows.size(); i += HIT_PROFILE_STRIDE) {
		HitSlowdownRow row;
		row.duration = rows[i];
		row.min_speed_frac = rows[i + 1];
		row.decel_frac = rows[i + 2];
		if (!std::isfinite(row.duration) || !std::isfinite(row.min_speed_frac) || !std::isfinite(row.decel_frac)) {
			return where + String(" key 'hit_slowdown_profiles' profile ") + inum(i / HIT_PROFILE_STRIDE) + " is not finite";
		}
		if (row.duration < 0.0) {
			return where + String(" key 'hit_slowdown_profiles' profile ") + inum(i / HIT_PROFILE_STRIDE) + " has duration " + num(row.duration) + " (>= 0)";
		}
		if (row.min_speed_frac < 0.0 || row.min_speed_frac > 1.0) {
			return where + String(" key 'hit_slowdown_profiles' profile ") + inum(i / HIT_PROFILE_STRIDE) + " has min_speed_frac " + num(row.min_speed_frac) + " (in [0, 1])";
		}
		if (row.decel_frac < 0.0) {
			return where + String(" key 'hit_slowdown_profiles' profile ") + inum(i / HIT_PROFILE_STRIDE) + " has decel_frac " + num(row.decel_frac) + " (>= 0)";
		}
		out.hit_slowdown_profiles.push_back(row);
	}
	const PackedVector3Array points = p_packed["ground_probe_points"];
	if (points.size() < MIN_PROBE_POINTS || points.size() > MAX_PROBE_POINTS) {
		return where + String(" key 'ground_probe_points' has ") + inum(points.size()) + " points, expected " + inum(MIN_PROBE_POINTS) + " to " + inum(MAX_PROBE_POINTS);
	}
	out.ground_probe_points.clear();
	for (int64_t i = 0; i < points.size(); i++) {
		if (!points[i].is_finite()) {
			return where + String(" key 'ground_probe_points'[") + inum(i) + "] is not finite";
		}
		out.ground_probe_points.push_back(points[i]);
	}
	if (r_out != nullptr) {
		*r_out = std::move(out);
	}
	return String();
}

String parse_config(const Dictionary &p_packed, KartConfigParams *r_out) {
	const String where = "config";
	String problem = check_no_unknown_keys(p_packed, where, is_known_config_key);
	if (!problem.is_empty()) {
		return problem;
	}
	problem = check_key(p_packed, where, "schema_version", Variant::INT);
	if (!problem.is_empty()) {
		return problem;
	}
	const int64_t version = p_packed["schema_version"];
	if (version != CONFIG_SCHEMA_VERSION) {
		return where + String(" key 'schema_version' is ") + inum(version) + ", expected " + inum(CONFIG_SCHEMA_VERSION);
	}
	problem = check_key(p_packed, where, "slide_max_sweeps", Variant::INT);
	if (!problem.is_empty()) {
		return problem;
	}
	const char *float_keys[] = { "wall_skin", "max_depenetration_per_tick", "broadphase_margin", "bot_push_mult", "ground_ray_retry_offset_m" };
	for (const char *k : float_keys) {
		problem = check_key(p_packed, where, k, Variant::FLOAT);
		if (!problem.is_empty()) {
			return problem;
		}
	}
	KartConfigParams out;
	out.slide_max_sweeps = p_packed["slide_max_sweeps"];
	out.wall_skin = p_packed["wall_skin"];
	out.max_depenetration_per_tick = p_packed["max_depenetration_per_tick"];
	out.broadphase_margin = p_packed["broadphase_margin"];
	out.bot_push_mult = p_packed["bot_push_mult"];
	out.ground_ray_retry_offset_m = p_packed["ground_ray_retry_offset_m"];
	if (out.slide_max_sweeps < 1 || out.slide_max_sweeps > MAX_SLIDE_SWEEPS) {
		return where + String(" key 'slide_max_sweeps' is ") + inum(out.slide_max_sweeps) + ", expected 1 to " + inum(MAX_SLIDE_SWEEPS);
	}
	if (!(out.wall_skin > 0.0) || !std::isfinite(out.wall_skin)) {
		return where + String(" key 'wall_skin' is ") + num(out.wall_skin) + String(" (must be finite and > 0)");
	}
	if (!(out.max_depenetration_per_tick > 0.0) || !std::isfinite(out.max_depenetration_per_tick)) {
		return where + String(" key 'max_depenetration_per_tick' is ") + num(out.max_depenetration_per_tick) + String(" (must be finite and > 0)");
	}
	if (!(out.broadphase_margin >= 0.0) || !std::isfinite(out.broadphase_margin)) {
		return where + String(" key 'broadphase_margin' is ") + num(out.broadphase_margin) + String(" (must be finite and >= 0)");
	}
	if (!(out.bot_push_mult >= 0.0 && out.bot_push_mult <= 1.0)) {
		return where + String(" key 'bot_push_mult' is ") + num(out.bot_push_mult) + String(" (must be in [0, 1])");
	}
	if (!(out.ground_ray_retry_offset_m > 0.0 && out.ground_ray_retry_offset_m <= MAX_GROUND_RAY_RETRY_OFFSET_M) || !std::isfinite(out.ground_ray_retry_offset_m)) {
		return where + String(" key 'ground_ray_retry_offset_m' is ") + num(out.ground_ray_retry_offset_m) + String(" (must be finite, > 0 and <= ") + num(MAX_GROUND_RAY_RETRY_OFFSET_M) + String(")");
	}
	if (r_out != nullptr) {
		*r_out = out;
	}
	return String();
}

} // namespace kart
} // namespace dogworks
