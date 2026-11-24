#pragma once
/// DriveState: the native drive stage of one kart (core-rebuild story 011; ADR-0003 section 3 as amended by ADR-0007,
/// Driving and Drift GDD sections 3.1.2, 3.1.6, 3.1.7 and 4). Per tick it reads the driver row, the body snapshot and the
/// floor surface in force, runs the speed law (cap, push, brake, coast, overspeed, surface drag, reverse limit) and
/// writes a native KartIntent. Steering, drift, hits, start and trick belong to stories 016 to 020; the slick tail is
/// story 020. The frozen control law in src/legacy/vehicle/kart_sim.gd is the reference; nothing is imported from it.
/// Slope gravity is not here: the body owns it (Driving and Drift AC-5).

#include "drive/surface_params.h"
#include "kart/kart_intent.h"
#include "kart/vehicle_params.h"

#include <godot_cpp/classes/ref.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <godot_cpp/variant/packed_string_array.hpp>
#include <godot_cpp/variant/string.hpp>
#include <godot_cpp/variant/vector3.hpp>

#include <cstdint>

namespace dogworks {
namespace drive {

/// Floats in the bound intent row returned by `get_intent_row()`: the KartIntent fields in declaration order.
constexpr int INTENT_ROW_STRIDE = 6;

/// What the drive stage reads from the body snapshot (ADR-0003 section 3: Driving reads KartSnapshot only).
struct DriveSnapshot {
	/// Signed speed along the heading after every body loss, m/s.
	double speed = 0.0;
	/// True while the body is grounded; in the air the speed law does not run (GDD 3.1.2).
	bool grounded = true;
	/// The body's up vector. Carried for the later steering and bank rules; the speed law never reads it (AC-5).
	godot::Vector3 up = godot::Vector3(0, 1, 0);
};

} // namespace drive
} // namespace dogworks

namespace godot {

/// One racer's drive state and speed law. Built with the bound static `create(packed)` (checked first by
/// `validate_packed(packed)`); `.new()` gives an unbuilt object whose bound methods refuse, except `dispose()` (silent
/// no-op) and `is_built()`. Main thread only. The packed Dictionary has exactly two keys: `vehicle`
/// (VehicleStats.pack_native()) and `surfaces` (SurfaceSet.pack_native()). The object owns no server object and no RID.
class DriveState : public RefCounted {
	GDCLASS(DriveState, RefCounted)

public:
	/// GDScript: `DriveState.validate_packed(packed: Dictionary) -> String`. "" when valid, otherwise a message naming the key.
	static String validate_packed(const Dictionary &p_packed);
	/// GDScript: `DriveState.create(packed: Dictionary) -> DriveState`. Null (with an error) when validation fails. Load time only.
	static Ref<DriveState> create(const Dictionary &p_packed);
	/// GDScript: `DriveState.surface_row_keys() -> PackedStringArray`. The packed surface row columns, in order; a test
	/// pin it against SurfaceType.NATIVE_ROW_KEYS. Allocates: load time and tests only.
	static PackedStringArray surface_row_keys();

	/// GDScript: `set_snapshot(speed: float, grounded: bool, up: Vector3) -> void`. The per-object stand-in for the body
	/// snapshot the production tick reads (tests only; RaceSim reads the body directly). Refuses a non-finite value.
	void set_snapshot(double p_speed, bool p_grounded, const Vector3 &p_up);
	/// GDScript: `drive(input_row: PackedFloat32Array, surface_id: int, dt: float) -> void`. One drive step: the driver row
	/// (race_layout.h DRIVER_*: steer, throttle, brake, drift, hop, item use), the surface id of the snapshot and the tick
	/// length. Writes the KartIntent read by the accessors below. Refuses (state untouched) on an unbuilt object, a wrong
	/// row size, a non-finite row value or dt, or a negative dt. dt = 0 changes no timer and no speed (GDD E-1).
	void drive(const PackedFloat32Array &p_input_row, int64_t p_surface_id, double p_dt);
	/// Native entry used by RaceSim (story 012): the same step on a row of DRIVER_STRIDE floats. Not bound. The caller
	/// guarantees the row holds DRIVER_STRIDE floats; a NaN row value reads as 0 and a non-finite or negative dt as 0 (no
	/// time passes). On an unbuilt or disposed object it does nothing. It never prints and never allocates.
	void drive_native(const float *p_row, int64_t p_surface_id, double p_dt);
	/// GDScript: `grant_boost(seconds: float) -> void`. boost_time = max(boost_time, seconds) (GDD 3.1.6, every source
	/// merges by max). Drift, start, trick and pad sources call it in stories 016 to 019.
	void grant_boost(double p_seconds);
	/// GDScript: `reset() -> void`. Clears boost, the snapshot and the intent (race start and respawn, GDD 3.2). The unknown
	/// surface counter is a debug count over the whole race: it survives a reset.
	void reset();
	/// GDScript: `clear_unknown_surface_count() -> void`. Sets the unknown surface counter to 0 (tests and debug tools).
	void clear_unknown_surface_count();

	/// The intent written by the last `drive`. Not bound.
	const dogworks::kart::KartIntent &get_intent() const { return intent; }

	/// GDScript: `dispose() -> void`. Drops the tables; clears `built`. Idempotent (silent no-op when not built).
	void dispose();
	/// GDScript: `is_built() -> bool`. Does not refuse.
	bool is_built() const { return built; }

	/// GDScript read accessors (test seams). Each refuses on an unbuilt object.
	double get_target_speed() const;
	double get_grip() const;
	double get_yaw_rate() const;
	double get_steer() const;
	double get_throttle() const;
	/// Seconds of boost left (after this tick's countdown).
	double get_boost_time() const;
	/// True while boost_time is above 0.
	bool is_boosting() const;
	/// Times drive() was given a surface id the table does not hold and read the road instead (GDD E-16). A debug counter.
	int64_t get_unknown_surface_count() const;
	/// GDScript: `get_intent_row() -> PackedFloat64Array`. The KartIntent fields in declaration order. Allocates: tests only.
	PackedFloat64Array get_intent_row() const;

	DriveState() = default;

protected:
	/// Binds the factory, the methods and the constants.
	static void _bind_methods();

private:
	/// True after a successful `create()`, false after `dispose()`.
	bool built = false;
	/// The vehicle values (build-time containers; per-tick code only reads them).
	dogworks::kart::VehicleParams vehicle;
	/// The floor surface table.
	dogworks::drive::SurfaceTable surfaces;
	/// The snapshot fields the speed law reads.
	dogworks::drive::DriveSnapshot snapshot;
	/// Seconds of boost left (GDD 3.1.6).
	double boost_time = 0.0;
	/// Count of unknown surface ids read as road.
	int64_t unknown_surface_count = 0;
	/// The last intent.
	dogworks::kart::KartIntent intent;
};

} // namespace godot
