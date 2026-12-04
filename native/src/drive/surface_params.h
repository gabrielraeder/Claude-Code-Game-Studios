#pragma once
/// Native copy of the floor surface data (core-rebuild story 011; ADR-0007 section 2): the plain table built from the
/// packed form of a SurfaceSet (GDScript SurfaceSet.pack_native()). Native code never reads a Resource; the drive stage
/// reads this table, filled once at build time by parse_surfaces. The row layout below mirrors
/// SurfaceType.NATIVE_ROW_KEYS in src/data/surface_type.gd (a test pins both against each other). The meaning and unit
/// of every field is the doc comment of the same name in that file; none is repeated here.

#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/string.hpp>

#include <cstdint>
#include <vector>

namespace dogworks {
namespace drive {

/// Schema version of SurfaceSet.pack_native() (SurfaceSet.NATIVE_SCHEMA_VERSION).
constexpr int64_t SURFACE_SCHEMA_VERSION = 1;
/// Largest surface id: ids travel as a u8 on the ADR-0006 wire (SurfaceSet.MAX_ID). A format limit, not tuning.
constexpr int64_t MAX_SURFACE_ID = 255;
/// Id of the road, the surface used for an id the table does not hold (Driving and Drift E-16).
constexpr int64_t ROAD_SURFACE_ID = 0;
/// Marks an id with no row in SurfaceTable::index_of_id.
constexpr int16_t NO_SURFACE_ROW = -1;

/// Column of each field in one packed row (the order of SurfaceType.NATIVE_ROW_KEYS). Flags are 0.0 or 1.0.
constexpr int SURF_NEUTRAL = 0;
constexpr int SURF_MAX_SPEED_FRAC = 1;
constexpr int SURF_DRAG = 2;
constexpr int SURF_GRIP_MULT = 3;
constexpr int SURF_STEER_MULT = 4;
constexpr int SURF_DRIFT_ALLOWED = 5;
constexpr int SURF_SURFACE_DECEL = 6;
constexpr int SURF_BOOST_IGNORES = 7;
constexpr int SURF_TAIL_TIME = 8;
constexpr int SURF_BUMP_YAW = 9;
constexpr int SURF_BUMP_CYCLES_PER_M = 10;
/// Doubles per packed row.
constexpr int SURFACE_ROW_STRIDE = 11;

/// The names of the packed row columns, in column order (bound as `DriveState.surface_row_keys()`).
inline constexpr const char *SURFACE_ROW_KEYS[SURFACE_ROW_STRIDE] = {
	"neutral", "max_speed_frac", "drag", "grip_mult", "steer_mult", "drift_allowed",
	"surface_decel", "boost_ignores", "tail_time", "bump_yaw", "bump_cycles_per_m"
};

/// One surface kind's handling values (look and sound fields belong to presentation and are not packed).
struct SurfaceRow {
	/// No floor effect of its own (road, boost_pad, trick_ramp): the frozen "no surface" branch of DriveState's surface in
	/// force (GDD 3.1.7). A running slick tail counts down on a neutral row, and a neutral row's own tail_time is ignored.
	/// DriveState applies the rubble wobble on any row in force whose bump_yaw is above 0. SurfaceSet.load_checked rejects a
	/// neutral type whose tail_time, bump_yaw or bump_cycles_per_m (or any other NEUTRAL_FIELDS value) is not the default;
	/// parse_surfaces does not repeat that check, so a packed set must come from a load_checked SurfaceSet.
	bool neutral = false;
	double max_speed_frac = 1.0;
	double drag = 0.0;
	double grip_mult = 1.0;
	double steer_mult = 1.0;
	bool drift_allowed = true;
	double surface_decel = 0.0;
	bool boost_ignores = true;
	double tail_time = 0.0;
	double bump_yaw = 0.0;
	double bump_cycles_per_m = 0.0;
};

/// Every surface row, with a dense id index. Built once; per-tick code only reads it.
struct SurfaceTable {
	/// Rows in packed order.
	std::vector<SurfaceRow> rows;
	/// index_of_id[id] = position in `rows`, or NO_SURFACE_ROW. Size MAX_SURFACE_ID + 1.
	std::vector<int16_t> index_of_id;
};

/// Checks a packed surface set (SurfaceSet.pack_native()): unknown keys, every key and Variant type, finite values,
/// ids in 0..MAX_SURFACE_ID and unique, id 0 (road) present, flags 0 or 1, and the value ranges of SurfaceType
/// (max_speed_frac, grip_mult, steer_mult, surface_decel > 0; the rest >= 0). Returns "" when valid, otherwise a message
/// naming the key (and the surface id). When `r_out` is not null it is filled from a valid set (untouched on a problem).
/// Load-time only: it allocates.
godot::String parse_surfaces(const godot::Dictionary &p_packed, SurfaceTable *r_out);

} // namespace drive
} // namespace dogworks
