#pragma once
/// Native copy of the tuning data (core-rebuild story 009; ADR-0007 section 2): the plain structs built from the
/// packed form of VehicleStats and KartPhysicsConfig (GDScript pack_native()). Native code never reads a Resource;
/// it reads these structs, filled once at build time by parse_vehicle and parse_config.
/// The key list below is the packed schema: it mirrors VehicleStats.NATIVE_FLOAT_KEYS in src/data/vehicle_stats.gd
/// (a test pins both against each other). The meaning and unit of every field is the doc comment of the same
/// name in that file; none is repeated here.

#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/string.hpp>
#include <godot_cpp/variant/vector3.hpp>

#include <cstdint>
#include <vector>

namespace dogworks {
namespace kart {

/// Schema version of VehicleStats.pack_native() (VehicleStats.NATIVE_SCHEMA_VERSION).
constexpr int64_t VEHICLE_SCHEMA_VERSION = 1;
/// Schema version of KartPhysicsConfig.pack_native() (KartPhysicsConfig.NATIVE_SCHEMA_VERSION). It changes only when the
/// packed layout breaks (a key renamed, removed or retyped, or a value's meaning changed). An added key does not bump it:
/// parse_config refuses a packed config with a missing or an unknown key, so a reader/data mismatch already fails at
/// load, naming the key (owner, story 070 close, 2026-12-14).
constexpr int64_t CONFIG_SCHEMA_VERSION = 1;
/// Fewest and most ground probe points (ADR-0002: at most 4 rays per kart; GDD: 2 to 4).
constexpr int64_t MIN_PROBE_POINTS = 2;
constexpr int64_t MAX_PROBE_POINTS = 4;
/// Floats per hit slowdown profile row: duration, min_speed_frac, decel_frac.
constexpr int HIT_PROFILE_STRIDE = 3;
/// Exactly this many hit slowdown profiles (light, medium, heavy).
constexpr int64_t HIT_PROFILE_COUNT = 3;
/// Exactly this many drift tiers (Driving and Drift GDD section 7); drift_boost_times has one more entry.
constexpr int64_t DRIFT_TIER_COUNT = 3;
/// Exactly this many start boost entries (no boost, then levels 1 to 3).
constexpr int64_t START_BOOST_COUNT = 4;
/// Most wall slide sweeps per tick (ADR-0002 budget, asserted at load).
constexpr int64_t MAX_SLIDE_SWEEPS = 3;
/// Largest ground_ray_retry_offset_m (m) parse_config accepts (owner, story 070 close, 2026-12-14). A format limit, not
/// tuning: the retry offset is a numeric guard and stays far below a real step. Same value as
/// KartPhysicsConfig.MAX_GROUND_RAY_RETRY_OFFSET_M.
constexpr double MAX_GROUND_RAY_RETRY_OFFSET_M = 0.01;
/// Largest wall incidence angle in degrees (GDD 4.4: 0 is parallel to the wall, 90 head-on). Pure geometry, not tuning:
/// the load check keeps wall_impact_max_angle and wall_scrape_max_angle at or below it (Kart Physics GDD section 7).
constexpr double WALL_ANGLE_MAX_DEG = 90.0;

/// Every scalar float key of the packed vehicle, in pack order. X(name) is expanded once per key.
#define DOGWORKS_VEHICLE_FLOAT_FIELDS(X) \
	X(max_speed) X(accel) X(brake) X(reverse_max) X(coast_drag) \
	X(reverse_accel_frac) X(overspeed_decel) X(turn_rate) X(full_steer_speed) X(high_speed_steer_damp) \
	X(grip) X(drift_grip) X(drift_min_speed) X(drift_start_steer) X(drift_end_speed_frac) \
	X(drift_yaw_base) X(drift_yaw_range) X(drift_charge_steer_bonus) X(boost_speed_mult) X(boost_accel_mult) \
	X(start_countdown_time) X(start_perfect_window) X(start_good_window) X(start_ok_window) X(start_stall_time) \
	X(start_message_time) X(spin_time) X(spin_drag) X(radius) X(bump_knockback) \
	X(bump_half_length) X(bump_radius) X(bump_push_mult) X(bump_speed_loss) X(bump_full_impact_speed) \
	X(bump_restitution) X(bump_knock_decay) X(bump_knock_max) X(bump_cooldown) X(wall_hit_cooldown) \
	X(wall_friction_drag) X(wall_scrape_min_angle) X(wall_scrape_max_angle) X(wall_scrape_friction_mult) X(wall_impact_threshold_angle) \
	X(wall_impact_min_angle) X(wall_impact_max_angle) X(wall_impact_max_speed_loss) X(wall_impact_slide_time) X(wall_slide_grip) \
	X(wall_turnback_min_rate) X(wall_turnback_max_rate) X(hit_immunity_time) X(ride_spring) X(ride_damping) \
	X(ride_max_target_speed) X(ride_max_gap) X(slope_gravity) X(bank_grip_gain) X(air_gravity) \
	X(air_takeoff_gap) X(air_yaw_accel) X(air_yaw_max) X(trick_window) X(trick_boost_time) \
	X(trick_min_airtime) X(bump_max_height_diff) X(probe_lift) X(ride_snap_margin) X(sweep_center_height) \
	X(up_smoothing) X(air_up_smoothing) X(hop_speed)

/// One hit slowdown profile (light, medium, heavy: index 0, 1, 2).
struct HitSlowdownRow {
	double duration = 0.0;
	double min_speed_frac = 0.0;
	double decel_frac = 0.0;
};

/// The vehicle data native code reads. Build-time containers only; per-tick code reads them and never grows them.
struct VehicleParams {
#define X(n) double n = 0.0;
	DOGWORKS_VEHICLE_FLOAT_FIELDS(X)
#undef X
	/// Seconds of charge time to reach tier 1, 2, 3 (ascending, first > 0).
	std::vector<double> drift_tier_times;
	/// Boost seconds by tier: index 0 is no tier, so size = drift_tier_times.size() + 1.
	std::vector<double> drift_boost_times;
	/// Start boost seconds by level: index 0 is no boost.
	std::vector<double> start_boost_times;
	/// Hit slowdown profiles, in the order of VehicleStats.hit_slowdown_profiles.
	std::vector<HitSlowdownRow> hit_slowdown_profiles;
	/// Kart-local ground ray points (MIN_PROBE_POINTS to MAX_PROBE_POINTS).
	std::vector<godot::Vector3> ground_probe_points;
};

/// The global kart physics values (KartPhysicsConfig). No per-vehicle feel values (ADR-0003 section 10).
struct KartConfigParams {
	int64_t slide_max_sweeps = 0;
	double wall_skin = 0.0;
	double max_depenetration_per_tick = 0.0;
	double broadphase_margin = 0.0;
	double bot_push_mult = 0.0;
	/// Offset (m) of the four retry casts after a ground-ray miss (ADR-0003 v7 sections 5 and 10). Finite, > 0 and
	/// <= MAX_GROUND_RAY_RETRY_OFFSET_M.
	double ground_ray_retry_offset_m = 0.0;
};

/// Checks a packed vehicle (VehicleStats.pack_native()): unknown keys, every key and Variant type, finite values and
/// the load rules (Driving and Drift AC-23 and E-23: exactly DRIFT_TIER_COUNT ascending tier times, boost times = tiers + 1
/// with index 0 exactly 0 and non-decreasing; drift_yaw_range < drift_yaw_base, Driving and Drift E-4; Kart Physics section 7 structural ranges, the wall angle orderings included:
/// 0 < wall_impact_max_angle <= WALL_ANGLE_MAX_DEG, wall_impact_min_angle < wall_impact_max_angle, and
/// 0 <= wall_scrape_min_angle <= wall_impact_threshold_angle < wall_scrape_max_angle <= WALL_ANGLE_MAX_DEG). Returns "" when valid,
/// otherwise a message naming the key. When `r_out` is not null it is filled from a valid packed vehicle (untouched
/// on a problem). Load-time only: it allocates.
godot::String parse_vehicle(const godot::Dictionary &p_packed, VehicleParams *r_out);

/// Checks a packed KartPhysicsConfig the same way (slide_max_sweeps 1 to MAX_SLIDE_SWEEPS, wall_skin > 0,
/// max_depenetration_per_tick > 0, broadphase_margin >= 0, bot_push_mult in [0, 1], ground_ray_retry_offset_m finite, > 0 and <= MAX_GROUND_RAY_RETRY_OFFSET_M). Load-time only.
godot::String parse_config(const godot::Dictionary &p_packed, KartConfigParams *r_out);

} // namespace kart
} // namespace dogworks
