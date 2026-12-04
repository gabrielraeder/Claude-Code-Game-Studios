#pragma once
/// DriveState: the native drive stage of one kart (core-rebuild story 011; ADR-0003 section 3 as amended by ADR-0007,
/// Driving and Drift GDD sections 3.1.2, 3.1.6, 3.1.7 and 4). Per tick it reads the driver row, the body snapshot and the
/// floor surface in force, runs the speed law (cap, push, brake, coast, overspeed, surface drag, reverse limit) and
/// writes a native KartIntent. Story 016 adds the drift start, charge, tiers, release and the drift yaw and grip (GDD
/// 3.1.3 to 3.1.5, 4.3, 4.4) and the grounded steering yaw outside a drift (GDD 4.3, owner 2026-12-03). Story 017 adds the
/// drift end conditions (the surface end with its `surface_drift_ends` counter, the end speed), the air yaw (GDD 4.8) and the
/// air drift (GDD 3.1.5, AC-10 to AC-13); hits and start are 018, trick and pads 019, the slick tail and rubble 020. The frozen control law in src/legacy/vehicle/kart_sim.gd is the reference; nothing is imported from it.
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

/// Drive event bits (`DriveState.get_drive_events()`), the native form of the frozen `drift_started` / `drift_ended`
/// signals (GDD 3.1.5). Local to DriveState: not the KartSnapshot event bits of ADR-0003 section 8, and never on the wire.
/// Each `drive()` step clears them first, so they hold the events of the last step only.
/// A drift started this step. Payload: `get_drift_started_dir()` (+1 left, -1 right).
constexpr int64_t DRIVE_EV_DRIFT_STARTED = 1 << 0;
/// A drift ended this step. Payload: `get_drift_ended_tier()` (0 to 3) and `get_drift_ended_boost()` (seconds paid, 0 at tier 0).
constexpr int64_t DRIVE_EV_DRIFT_ENDED = 1 << 1;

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
	/// GDScript: `reset() -> void`. Clears boost, the drift, the drive events, the snapshot and the intent (race start and
	/// respawn, GDD 3.2). The unknown
	/// surface counter is a debug count over the whole race: it survives a reset.
	void reset();
	/// GDScript: `clear_unknown_surface_count() -> void`. Sets the unknown surface counter to 0 (tests and debug tools).
	void clear_unknown_surface_count();
	/// GDScript: `clear_surface_drift_ends() -> void`. Sets the surface drift end counter to 0 (tests and debug tools).
	void clear_surface_drift_ends();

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
	/// True while a drift runs (after this step's start and release).
	bool is_drifting() const;
	/// The locked drift direction: +1 left, -1 right, 0 when not drifting.
	int64_t get_drift_dir() const;
	/// Charge seconds of the running drift (GDD 4.4: real seconds times the charge rate), 0 when not drifting.
	double get_drift_time() const;
	/// Tier of the running drift, 0 to 3: the count of drift_tier_times entries the charge has reached.
	int64_t get_drift_tier() const;
	/// Drifts ended with no boost because the surface in force did not allow drifting (GDD 3.1.5 end 1, E-9, E-10). A debug
	/// count over the whole race, like the unknown surface counter: it survives a reset.
	int64_t get_surface_drift_ends() const;
	/// The DRIVE_EV_* bits of the last `drive()` step.
	int64_t get_drive_events() const;
	/// DRIVE_EV_DRIFT_STARTED payload: the direction of the drift that started (+1 or -1). Kept until the next start or reset.
	int64_t get_drift_started_dir() const;
	/// DRIVE_EV_DRIFT_ENDED payload: the tier the drift paid (0 when it paid nothing). Kept until the next end or reset.
	int64_t get_drift_ended_tier() const;
	/// DRIVE_EV_DRIFT_ENDED payload: the boost seconds the drift paid (drift_boost_times[tier], 0.0 at tier 0).
	double get_drift_ended_boost() const;

	DriveState() = default;

protected:
	/// Binds the factory, the methods and the constants.
	static void _bind_methods();

private:
	// Per-tick helpers of drive_native (story 016 review: no function over about 40 lines). None prints or allocates.
	/// The surface row in force for `p_surface_id`; an id the table does not hold reads as road and is counted (GDD E-16).
	const dogworks::drive::SurfaceRow &surface_in_force(int64_t p_surface_id);
	/// The drift start gate (GDD 3.1.5); starts the drift and sets DRIVE_EV_DRIFT_STARTED when every test passes.
	void try_start_drift(double p_steer, bool p_button, const dogworks::drive::SurfaceRow &p_surface);
	/// The grounded speed law (GDD 3.1.2 steps 2 to 8, 4.1, 4.2) from the snapshot speed; returns the new speed. In the air
	/// it returns the snapshot speed unchanged.
	double step_speed(double p_throttle, double p_brake, const dogworks::drive::SurfaceRow &p_surface, double p_dt) const;
	/// The drift ends of GDD 3.1.5 that pay: the button released, or the snapshot speed below drift_min_speed x
	/// drift_end_speed_frac (strict, GDD 4.6, E-6). The surface end (no pay) runs before the start in drive_native.
	void end_drift_if_released_or_slow(bool p_button);
	/// This step's yaw rate: the drift or steering yaw when grounded (kept as the last ground yaw), the air yaw otherwise.
	double step_yaw(double p_steer, double p_speed, const dogworks::drive::SurfaceRow &p_surface, double p_dt);
	/// The air yaw (GDD 4.8): on the first airborne step after a grounded one it starts from the last ground yaw clamped to
	/// +/- air_yaw_max (frozen `_take_off`), then each step moves toward steer x air_yaw_max by air_yaw_accel x dt. A drift
	/// in the air uses it too, not the drift yaw (AC-12).
	double air_yaw(double p_steer, double p_dt);
	/// The drift yaw rate (GDD 4.4) for the locked direction. No steer_mult.
	double drift_yaw(double p_steer) const;
	/// The grounded steering yaw rate outside a drift (GDD 4.3) at speed `p_speed`, times the surface's steer_mult.
	double steer_yaw(double p_steer, double p_speed, const dogworks::drive::SurfaceRow &p_surface) const;
	/// Writes this step's KartIntent: yaw `p_yaw`, target speed `p_speed`, grip, no hop, and the steer and throttle minus
	/// brake pass-through.
	void write_intent(double p_yaw, double p_steer, double p_throttle, double p_brake, double p_speed, const dogworks::drive::SurfaceRow &p_surface);
	/// Adds this step's drift charge (GDD 4.4) and recounts the tier.
	void charge_drift(double p_steer, double p_dt);
	/// Ends the running drift (frozen `_end_drift`, GDD 3.1.5 "Pay"): when `p_pay` and the tier is 1 or more, boost_time =
	/// max(boost_time, drift_boost_times[tier]); clears the drift; sets DRIVE_EV_DRIFT_ENDED with the tier and seconds paid.
	/// `p_pay` true for the release and the end speed, false for the surface end (story 017; the hit end is story 018).
	void end_drift(bool p_pay);
	/// Clears the drift fields and the drive event bits and payloads (reset, dispose).
	void clear_drift();
	/// Clears the air yaw state: no air yaw, no last ground yaw, grounded (reset, dispose; frozen `reset_to`).
	void clear_air();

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
	/// Count of drifts the surface in force ended (GDD 3.1.5 end 1).
	int64_t surface_drift_ends = 0;
	/// Air yaw state (GDD 4.8): the running air yaw rate, the yaw rate of the last grounded step, and whether the last step
	/// was grounded (a takeoff is a grounded step followed by an airborne one).
	double air_yaw_rate = 0.0;
	double ground_yaw_rate = 0.0;
	bool was_grounded = true;
	/// Drift state (GDD 3.2, ADR-0003 section 3): running, locked direction (+1 left, -1 right, 0 when not drifting),
	/// charge seconds and tier.
	bool drifting = false;
	int64_t drift_dir = 0;
	double drift_time = 0.0;
	int64_t drift_tier = 0;
	/// DRIVE_EV_* bits of the last step, and their payloads.
	int64_t drive_events = 0;
	int64_t ev_started_dir = 0;
	int64_t ev_ended_tier = 0;
	double ev_ended_boost = 0.0;
	/// The last intent.
	dogworks::kart::KartIntent intent;
};

} // namespace godot
