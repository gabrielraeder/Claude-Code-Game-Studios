#pragma once
/// KartDataCheck: the bound, static-only face of the kart tuning data validation (core-rebuild story 009).
/// GDScript calls `KartDataCheck.validate_vehicle(stats.pack_native())` and `validate_config(config.pack_native())`
/// (ADR-0007 section 2: plain data in, a message out). It runs the same C++ functions that the body and drive stages
/// will use to build their parameter structs (parse_vehicle, parse_config), so the check and the load cannot disagree.
/// It owns no state and no RID; there is nothing to dispose.

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_string_array.hpp>
#include <godot_cpp/variant/string.hpp>

namespace godot {

/// Static helpers over the packed kart data. `.new()` gives an object with no state; every method is static.
class KartDataCheck : public RefCounted {
	GDCLASS(KartDataCheck, RefCounted)

public:
	/// GDScript: `KartDataCheck.validate_vehicle(packed: Dictionary) -> String`. "" when `packed`
	/// (VehicleStats.pack_native()) is valid, otherwise a message that names the key (an unknown key, a missing or
	/// wrong-typed key, a non-finite value, drift_tier_times not ascending, drift_boost_times not tiers + 1 long,
	/// a probe point count outside 2 to 4, a wall angle out of the Kart Physics section 7 order).
	static String validate_vehicle(const Dictionary &p_packed);
	/// GDScript: `KartDataCheck.validate_config(packed: Dictionary) -> String`. The same for
	/// KartPhysicsConfig.pack_native() (slide_max_sweeps in 1 to 3, wall_skin > 0, max_depenetration_per_tick > 0,
	/// broadphase_margin >= 0, bot_push_mult in [0, 1]).
	static String validate_config(const Dictionary &p_packed);
	/// GDScript: `KartDataCheck.vehicle_float_keys() -> PackedStringArray`. The scalar float keys of the packed
	/// vehicle in pack order; a test pins it against VehicleStats.NATIVE_FLOAT_KEYS.
	static PackedStringArray vehicle_float_keys();
	/// GDScript: `KartDataCheck.intent_field_names() -> PackedStringArray`. The fields of the native KartIntent
	/// struct in declaration order (yaw_rate, target_speed, grip, hop, steer, throttle).
	static PackedStringArray intent_field_names();

protected:
	/// Binds the static methods and the schema constants.
	static void _bind_methods();
};

} // namespace godot
