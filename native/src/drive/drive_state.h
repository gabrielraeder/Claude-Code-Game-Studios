#pragma once
/// DriveState: the native drive stage of one kart (core-rebuild story 011; ADR-0003 section 3 as amended by ADR-0007,
/// Driving and Drift GDD sections 3.1.2, 3.1.6, 3.1.7 and 4). Per tick it reads the driver row, the body snapshot and the
/// floor surface in force, runs the speed law (cap, push, brake, coast, overspeed, surface drag, reverse limit) and
/// writes a native KartIntent. Story 016 adds the drift start, charge, tiers, release and the drift yaw and grip (GDD
/// 3.1.3 to 3.1.5, 4.3, 4.4) and the grounded steering yaw outside a drift (GDD 4.3, owner 2026-12-03). Story 017 adds the
/// drift end conditions (the surface end with its `surface_drift_ends` counter, the end speed), the air yaw (GDD 4.8) and the
/// air drift (GDD 3.1.5, AC-10 to AC-13). Story 018 adds the control gating (GDD 3.1.1: spin and stall), the spin hit, the hit
/// slowdown profiles, the hit immunity timer and the race start level (GDD 3.1.8, 3.1.9, 4.9, 4.10, AC-14 to AC-16). Story 019
/// adds the since-hop timer, the trick arm and pay from the step 13 air event copy, and the boost pads (GDD 3.1.6, 3.1.10,
/// E-11, E-20, E-31, E-32, AC-17, AC-18; ADR-0003 sections 3 and 4 step 13). Story 020 adds the surface in force with the
/// slick tail (GDD 3.1.7, TD-004, E-12 to E-15, AC-19) and the rubble wobble (GDD 4.11, E-28, AC-20). The frozen control law
/// in src/legacy/vehicle/kart_sim.gd is the reference; nothing is imported from it.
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
/// Each `drive()` step clears them first, so they hold the events of the last step only. A `hit()` that ends a drift sets
/// DRIVE_EV_DRIFT_ENDED (tier 0, 0.0 s) at once, outside a step, and also holds it as pending: the next `drive()` clears the
/// bits, then ORs the pending bits back in and clears them, so that step still reports the hit's end; the step after does
/// not (story 018 review LP1). A reset clears the pending bits. The trick and pad bits (story 019) are raised by the step 13
/// copies, outside a step, as pending bits only: the next `drive()` step reports them once.
/// A drift started this step. Payload: `get_drift_started_dir()` (+1 left, -1 right).
constexpr int64_t DRIVE_EV_DRIFT_STARTED = 1 << 0;
/// A drift ended this step. Payload: `get_drift_ended_tier()` (0 to 3) and `get_drift_ended_boost()` (seconds paid, 0 at tier 0).
constexpr int64_t DRIVE_EV_DRIFT_ENDED = 1 << 1;
/// A landing paid the trick boost (GDD 3.1.10; frozen `trick_boosted`). Raised by `take_air_events`, reported by the next
/// `drive()` step. No payload.
constexpr int64_t DRIVE_EV_TRICK_BOOSTED = 1 << 2;
/// The kart came onto a boost pad (GDD 3.1.6, E-20; frozen `pad_boosted`): the first grounded `take_pad` copy on a pad after a
/// grounded copy off one (or a reset). Reported by the next `drive()` step. No payload.
constexpr int64_t DRIVE_EV_PAD_BOOSTED = 1 << 3;

/// Speed (m/s) at or below which the rubble wobble neither applies nor advances its phase (GDD E-28: `|v| <= 0.001`). A
/// float guard against a standing kart, the frozen control law's EPSILON; not tuning, so it is not in the surface data.
constexpr double WOBBLE_MIN_SPEED = 0.001;

/// What the drive stage reads from the body snapshot (ADR-0003 section 3: Driving reads KartSnapshot only).
struct DriveSnapshot {
	/// Signed speed along the heading after every body loss, m/s.
	double speed = 0.0;
	/// True while the body is grounded; in the air the speed law does not run (GDD 3.1.2).
	bool grounded = true;
	/// The body's up vector. Carried for the later steering and bank rules; the speed law never reads it (AC-5).
	godot::Vector3 up = godot::Vector3(0, 1, 0);
};

/// One step's driver controls after the control gating of GDD 3.1.1 (story 018): steer, throttle and brake read 0 while
/// spinning, the throttle reads 0 while stalled. The drift button is a level, read as is.
struct DriveControls {
	double steer = 0.0;
	double throttle = 0.0;
	double brake = 0.0;
	bool drift = false;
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
	/// length. While airborne the caller passes the last ground surface id (GDD 3.1.7: the body keeps it); the slick tail
	/// counts down or restarts on whatever id is passed, grounded or not. Writes the KartIntent read by the accessors below. Refuses (state untouched) on an unbuilt object, a wrong
	/// row size, a non-finite row value or dt, or a negative dt. dt = 0 changes no timer and no speed (GDD E-1).
	void drive(const PackedFloat32Array &p_input_row, int64_t p_surface_id, double p_dt);
	/// Native entry used by RaceSim (story 012): the same step on a row of DRIVER_STRIDE floats. Not bound. The caller
	/// guarantees the row holds DRIVER_STRIDE floats and passes the last ground surface id while airborne (as `drive`); a NaN row value reads as 0 and a non-finite or negative dt as 0 (no
	/// time passes). On an unbuilt or disposed object it does nothing. It never prints and never allocates.
	void drive_native(const float *p_row, int64_t p_surface_id, double p_dt);
	/// GDScript: `grant_boost(seconds: float) -> void`. boost_time = max(boost_time, seconds) (GDD 3.1.6, every source
	/// merges by max). Drift, start, trick and pad sources call it in stories 016 to 019.
	void grant_boost(double p_seconds);
	/// GDScript: `hit() -> bool`. The spin hit (GDD 3.1.8, E-7, E-8; frozen `hit`): false and nothing changes while already
	/// spinning; otherwise spin_time = VehicleStats.spin_time, a running drift ends with no boost (DRIVE_EV_DRIFT_ENDED, tier
	/// 0), boost_time = 0, and true. While spinning there is no control (GDD 3.1.1) and spin drag applies (GDD 4.9). It does
	/// not start the hit immunity: the hit source checks and starts that (GDD 3.1.8). Callers: story 053 (items), hazards.
	bool hit();
	/// GDScript: `apply_hit_slowdown(index: int) -> void`. Starts hit slowdown profile `index` (0 light, 1 medium, 2 heavy;
	/// GDD 3.1.8, 4.10): for its duration, grounded speed above min_speed_frac x max_speed falls at decel_frac x max_speed
	/// m/s^2, never below that floor. A new profile replaces a running one; a profile whose duration is 0 stops a running one
	/// and leaves none (profile reads -1). An index outside the profiles is ignored (E-25).
	void apply_hit_slowdown(int64_t p_index);
	/// GDScript: `apply_start(level: int, stalled: bool) -> void`. The race start result decided at GO (GDD 3.1.9; frozen
	/// `apply_start`): a level 1 to 3 merges start_boost_times[level] into boost_time by max; level 0 grants nothing; a level
	/// outside start_boost_times is ignored and not recorded (E-24). `stalled` sets stall_time = start_stall_time (E-30).
	void apply_start(int64_t p_level, bool p_stalled);
	/// GDScript: `start_hit_immunity() -> void`. Sets the hit immunity timer to VehicleStats.hit_immunity_time (frozen
	/// `start_hit_immunity`). Driving keeps and counts the timer; the hit source checks it (GDD 3.1.8).
	void start_hit_immunity();
	/// Native entries of the four calls above (story 018), for RaceSim and the item stage (story 053). Not bound. Same rules;
	/// on an unbuilt or disposed object they do nothing (hit_native returns false). They never print and never allocate.
	bool hit_native();
	void apply_hit_slowdown_native(int64_t p_index);
	void apply_start_native(int64_t p_level, bool p_stalled);
	void start_hit_immunity_native();
	/// GDScript: `take_air_events(took_off: bool, landed: bool, airtime: float, impact: float, hop_airborne: bool) -> void`.
	/// The step 13 copy of the body's air events into the drive state (ADR-0003 section 3 and section 4 step 13: the only path
	/// by which air events reach Driving; RaceSim makes it in stage 7). The takeoff is applied first: it arms the trick when the
	/// drift button's last grounded rising edge came at most trick_window seconds before (inclusive; frozen `_take_off`). The
	/// landing then pays boost_time = max(boost_time, trick_boost_time) when the trick is armed, the flight was not a hop-only
	/// flight (`hop_airborne`, ADR-0003 section 3) and airtime >= trick_min_airtime (inclusive; frozen `_land`), raising
	/// DRIVE_EV_TRICK_BOOSTED; every landing disarms the trick and forgets the press, so a trick pays once (E-32). The landing
	/// payload is kept (`get_last_land_*`); no drive rule reads the impact today. When `landed` is true it refuses a non-finite
	/// or negative airtime or impact (state untouched); when `landed` is false the two values are not read and not checked.
	void take_air_events(bool p_took_off, bool p_landed, double p_airtime, double p_impact, bool p_hop_airborne);
	/// GDScript: `take_pad(grounded: bool, on_pad: bool, seconds: float) -> void`. The step 13 pad test result (ADR-0003
	/// section 3; GDD 3.1.6, E-20; frozen pad test): grounded on a pad, boost_time = max(boost_time, seconds) on every call,
	/// and DRIVE_EV_PAD_BOOSTED on the first one after a grounded call off a pad; grounded off a pad, the on-pad flag clears.
	/// Airborne, nothing changes (no refresh; the on-pad flag is kept, as the frozen tick returns before its pad test). The
	/// pad duration comes from the caller (GDD open decision D5). When `on_pad` is true it refuses a non-finite or negative
	/// `seconds` (state untouched); when `on_pad` is false `seconds` is not read and not checked.
	void take_pad(bool p_grounded, bool p_on_pad, double p_seconds);
	/// Native entries of the two copies above (story 019), for RaceSim stage 7. Not bound. Same rules; the caller passes
	/// finite values (a NaN airtime never pays). On an unbuilt or disposed object they do nothing; never print or allocate.
	void take_air_events_native(bool p_took_off, bool p_landed, double p_airtime, double p_impact, bool p_hop_airborne);
	void take_pad_native(bool p_grounded, bool p_on_pad, double p_seconds);
	/// GDScript: `reset() -> void`. The race start and respawn event (GDD 3.2). Clears boost, the drift and the drive
	/// events, the spin, stall, slowdown and hit immunity timers, the start level, the trick and pad state, the slick tail
	/// (TD-004, E-14), the rubble phase, the air yaw state, the snapshot and the intent. The unknown surface and surface
	/// drift end counters are debug counts over the whole race: they survive a reset.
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
	/// Seconds of spin left (after this tick's countdown); no control while above 0 (GDD 3.1.1).
	double get_spin_time() const;
	/// Seconds of start stall left (after this tick's countdown); the throttle reads 0 while above 0 (GDD 3.1.1).
	double get_stall_time() const;
	/// Seconds of the running hit slowdown left (counted on grounded steps only, as the frozen `_update_speed`).
	double get_slowdown_time() const;
	/// Index of the running hit slowdown profile, -1 when none runs.
	int64_t get_slowdown_profile() const;
	/// Seconds of hit immunity left (after this tick's countdown).
	double get_hit_immunity_time() const;
	/// True while the hit immunity timer is above 0 (frozen `is_hit_immune`).
	bool is_hit_immune() const;
	/// The start level the last `apply_start` recorded (0 to 3; 0 after a reset). For logs and the HUD.
	int64_t get_start_boost_level() const;
	/// True while a trick is armed: set at a takeoff copy inside trick_window, cleared at the next landing copy or a reset.
	bool is_trick_armed() const;
	/// The payload of the last landing copy (airtime s, impact m/s, hop_airborne); 0 / false after a reset.
	double get_last_land_airtime() const;
	double get_last_land_impact() const;
	bool get_last_land_hop_airborne() const;
	/// Seconds of slick tail left (GDD 3.1.7): set to the surface's tail_time on every step on a surface with a tail,
	/// counted down on a neutral surface, 0 on any other surface or after a reset.
	double get_surface_tail_time() const;
	/// The rubble wobble phase, radians (GDD 4.11, frozen `surface_phase`): advanced by TAU x bump_cycles_per_m x |v| x dt
	/// on grounded steps on a surface with bump_yaw above 0, so it follows the distance driven. 0 after a reset.
	double get_surface_phase() const;
	/// GDScript: `get_wobble_sign() -> float`. +1.0, or -1.0 when the setup's optional `mirror` key was true (a mirrored course:
	/// GDD 4.11 `yaw_rate -= bump_yaw x sin(phase)`, story 020 owner decision 2026-12-04; wired by story 050). Fixed at create().
	double get_wobble_sign() const;

	DriveState() = default;

protected:
	/// Binds the factory, the methods and the constants.
	static void _bind_methods();

private:
	// Per-tick helpers of drive_native (story 016 review: no function over about 40 lines). None prints or allocates.
	/// The row index of `p_surface_id`; an id the table does not hold reads as road and is counted (GDD E-16).
	int16_t surface_row_of(int64_t p_surface_id);
	/// The surface row in force this step (GDD 3.1.7, TD-004; frozen `_update_surface`): a surface that is not neutral is in
	/// force and sets the slick tail (tail_time > 0) or clears it (tail_time = 0); on a neutral surface (road, boost_pad,
	/// trick_ramp, an unknown id) the tail counts down by `p_dt` and the tailed surface stays in force while it is above 0.
	/// It reads only the id passed, grounded or not: in the air the caller passes the last ground id (GDD 3.1.7).
	const dogworks::drive::SurfaceRow &surface_in_force(int64_t p_surface_id, double p_dt);
	/// The drift start gate (GDD 3.1.5); starts the drift and sets DRIVE_EV_DRIFT_STARTED when every test passes.
	void try_start_drift(double p_steer, bool p_button, const dogworks::drive::SurfaceRow &p_surface);
	/// The driver row after the control gating (GDD 3.1.1): steer, throttle and brake 0 while spinning, throttle 0 while
	/// stalled, each clamped to its range (a NaN reads 0).
	dogworks::drive::DriveControls read_controls(const float *p_row) const;
	/// True while not spinning (GDD 3.1.1 control; frozen `can_drive` without the sink, which is Fall and Respawn's).
	bool in_control() const { return spin_time <= 0.0; }
	/// The grounded speed law (GDD 3.1.2 steps 2 to 9, 4.1, 4.2, spin drag 4.9) from the snapshot speed; returns the new
	/// speed. In the air it returns the snapshot speed unchanged.
	double step_speed(double p_throttle, double p_brake, const dogworks::drive::SurfaceRow &p_surface, double p_dt) const;
	/// The hit slowdown (GDD 3.1.2 step 10, 4.10) on this step's speed, grounded steps only: speed above the profile floor
	/// drops at the profile rate, never below the floor (E-26: already below, no change); the profile timer counts down here.
	double step_slowdown(double p_speed, double p_dt);
	/// Counts every per-tick timer down by `p_dt` once, floored at 0: boost, spin, stall, hit immunity (frozen tick end).
	void count_down_timers(double p_dt);
	/// The drift ends of GDD 3.1.5 that pay: the button released, the snapshot speed below drift_min_speed x
	/// drift_end_speed_frac (strict, GDD 4.6, E-6), or control lost (frozen; unreachable while `hit()` is the only spin
	/// source, since it ends the drift itself). The surface end (no pay) runs before the start in drive_native.
	void end_drift_if_released_or_slow(bool p_button);
	/// This step's yaw rate: the drift or steering yaw when grounded (kept as the last ground yaw, then the rubble wobble is
	/// added, so the air yaw takeoff seed never holds the wobble; story 017 note), the air yaw otherwise.
	double step_yaw(double p_steer, double p_speed, const dogworks::drive::SurfaceRow &p_surface, double p_dt);
	/// The air yaw (GDD 4.8): on the first airborne step after a grounded one it starts from the last ground yaw clamped to
	/// +/- air_yaw_max (frozen `_take_off`), then each step moves toward steer x air_yaw_max by air_yaw_accel x dt. A drift
	/// in the air uses it too, not the drift yaw (AC-12).
	double air_yaw(double p_steer, double p_dt);
	/// The rubble wobble (GDD 4.11, E-28; grounded steps only): when the surface's bump_yaw is above 0 and |p_speed| is above
	/// WOBBLE_MIN_SPEED, the phase advances by TAU x bump_cycles_per_m x |p_speed| x p_dt (distance, never time or a random
	/// stream) and the result is bump_yaw x sin(phase); otherwise 0 and the phase holds.
	double rubble_wobble(double p_speed, const dogworks::drive::SurfaceRow &p_surface, double p_dt);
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
	/// `p_pay` true for the release and the end speed, false for the surface end (story 017) and the hit (story 018).
	void end_drift(bool p_pay);
	/// Clears the drift fields and the drive event bits and payloads (reset, dispose).
	void clear_drift();
	/// Clears the air yaw state: no air yaw, no last ground yaw, grounded (reset, dispose; frozen `reset_to`).
	void clear_air();
	/// Clears the hit and start state: spin, stall, slowdown, hit immunity, start level (reset, dispose; frozen `reset_to`).
	void clear_hits();
	/// The since-hop timer (GDD 3.1.10, E-11, E-31; frozen tick): while grounded, the drift button's rising edge restarts it
	/// at 0 and any other step adds `p_dt`; in the air it holds. The previous button is kept grounded or not, so a press in
	/// the air is not an edge on the ground.
	void track_hop_press(bool p_button, double p_dt);
	/// Clears the trick and pad state: the press, the timer, the arm, the previous button, the on-pad flag and the landing
	/// payload (reset, dispose; frozen `reset_to`).
	void clear_trick_and_pad();
	/// Clears the slick tail and the rubble phase (reset, dispose; TD-004, E-14, GDD 3.2).
	void clear_surface_state();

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
	/// Hit and start state (GDD 3.2, story 018): spin, stall, slowdown and hit immunity seconds left, the running slowdown
	/// profile index (-1 when none) and the recorded start level.
	/// DRIVE_EV_* bits raised outside a step (a hit's drift end), published by the next drive() step (story 018 review LP1).
	int64_t pending_events = 0;
	double spin_time = 0.0;
	double stall_time = 0.0;
	double slow_time = 0.0;
	int64_t slow_profile = -1;
	double hit_immunity_time = 0.0;
	int64_t start_boost_level = 0;
	/// Trick and pad state (GDD 3.2, story 019): whether a grounded drift press is on record since the last landing and the
	/// seconds since it (frozen `_since_hop`, INF when none), the previous drift button, the trick arm, the on-pad flag, and
	/// the last landing payload.
	bool hop_pressed = false;
	double since_hop = 0.0;
	bool prev_drift_button = false;
	bool trick_armed = false;
	bool on_pad = false;
	double land_airtime = 0.0;
	double land_impact = 0.0;
	bool land_hop_airborne = false;
	/// Surface state (GDD 3.2, story 020): the row index of the tailed surface (NO_SURFACE_ROW when none), its seconds left,
	/// and the rubble wobble phase in radians.
	int16_t tail_row = dogworks::drive::NO_SURFACE_ROW;
	double tail_time = 0.0;
	double surface_phase = 0.0;
	/// +1.0, or -1.0 on a mirrored course (the `mirror` key of create()). Multiplies the rubble wobble only, never the ground yaw.
	double wobble_sign = 1.0;
	/// DRIVE_EV_* bits of the last step, and their payloads.
	int64_t drive_events = 0;
	int64_t ev_started_dir = 0;
	int64_t ev_ended_tier = 0;
	double ev_ended_boost = 0.0;
	/// The last intent.
	dogworks::kart::KartIntent intent;
};

} // namespace godot
