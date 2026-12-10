#include "drive/drive_state.h"

#include "race/race_layout.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/error_macros.hpp>
#include <godot_cpp/core/math_defs.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/variant.hpp>

#include <cmath>

using namespace godot;
namespace dd = dogworks::drive;
namespace dk = dogworks::kart;
namespace rl = dogworks::race;

static_assert(dd::INTENT_ROW_STRIDE == dk::KART_INTENT_FIELD_COUNT, "the bound intent row has one value per KartIntent field");

namespace {
/// Returns "" when `p_packed` has `p_key` holding a Dictionary, otherwise a message naming the key. Load time only.
String dictionary_key_problem(const Dictionary &p_packed, const char *p_key) {
	const String key = String(p_key);
	if (!p_packed.has(key)) {
		return String("DriveState packed: key '") + key + "' is missing";
	}
	const Variant value = p_packed[key];
	if (value.get_type() != Variant::DICTIONARY) {
		return String("DriveState packed: key '") + key + "' must be a Dictionary";
	}
	return String();
}
} // namespace

// The control law: speed, steering and drift (tools/core_greps.sh scans this region: no allocation, no print, and no
// numeric literal other than 0 and 1, Driving and Drift AC-21). Every tuning value comes from the vehicle or the surface table.
// PER_TICK_BEGIN
namespace {
/// `p_v` limited to [p_lo, p_hi]; NaN reads as 0 (no input), so a bad value never reaches the speed law.
double clamp_d(double p_v, double p_lo, double p_hi) {
	if (p_v != p_v) {
		return 0.0;
	}
	return p_v < p_lo ? p_lo : (p_v > p_hi ? p_hi : p_v);
}

/// `p_from` moved toward `p_to` by at most `p_delta` (GDScript move_toward).
double move_toward_d(double p_from, double p_to, double p_delta) {
	if (std::fabs(p_to - p_from) <= p_delta) {
		return p_to;
	}
	return p_from < p_to ? p_from + p_delta : p_from - p_delta;
}

/// `p_time` counted down by `p_dt`, floored at 0 (every DriveState timer).
double count_down_d(double p_time, double p_dt) {
	const double left = p_time - p_dt;
	return left > 0.0 ? left : 0.0;
}
} // namespace

void DriveState::drive_native(const float *p_row, int64_t p_surface_id, double p_dt) {
	// An unbuilt or disposed object has empty tables: do nothing (no print, no allocation).
	if (!built) {
		return;
	}
	// A non-finite or negative dt counts as no time passing (GDD E-1: dt = 0 changes nothing).
	const double dt = (std::isfinite(p_dt) && p_dt > 0.0) ? p_dt : 0.0;
	// The surface in force and the slick tail come first, before control (frozen tick order: `_update_surface`).
	const dd::SurfaceRow &surface = surface_in_force(p_surface_id, dt);
	// Control (GDD 3.1.1) is read at the start of the step, before this step's countdown (frozen order).
	const dd::DriveControls in = read_controls(p_row);
	// The since-hop timer runs before the drift (frozen tick order; story 019).
	track_hop_press(in.drift, dt);

	// Frozen tick order (GDD 3.1.5): the surface end (no pay), the drift start, then the paying ends (release, end speed,
	// control lost), all before the speed law, so a boost an end pays this step already sets this step's cap. The surface
	// end runs on every step, grounded or not: in the air the body keeps the last ground surface (GDD 3.1.7), so a drift
	// held into a jump ends on the first grounded step on mud (E-10). The hit end runs in hit() itself (story 018).
	// Clear the last step's events, then publish the ones a hit() raised since (story 018 review LP1).
	drive_events = pending_events;
	pending_events = 0;
	if (drifting && !surface.drift_allowed) {
		surface_drift_ends++;
		end_drift(false);
	}
	try_start_drift(in.steer, in.drift, surface);
	end_drift_if_released_or_slow(in.drift);
	const double speed = step_slowdown(step_speed(in.throttle, in.brake, surface, dt), dt);
	write_intent(step_yaw(in.steer, speed, surface, dt), in.steer, in.throttle, in.brake, speed, surface);
	// Charge every step while drifting, grounded or not, after the start: the start step charges too (frozen order).
	if (drifting) {
		charge_drift(in.steer, dt);
	}
	count_down_timers(dt);
	was_grounded = snapshot.grounded;
}

dd::DriveControls DriveState::read_controls(const float *p_row) const {
	// GDD 3.1.1: without control (spinning) steer, throttle and brake read 0; while stalled the throttle reads 0 and steer
	// and brake still work. The drift button is a level (held while its row value is above 0; a NaN reads as released),
	// read whatever the control: only the drift start tests control (frozen tick).
	const bool control = in_control();
	dd::DriveControls in;
	in.steer = control ? clamp_d(p_row[rl::DRIVER_STEER], -1.0, 1.0) : 0.0;
	in.throttle = control && stall_time <= 0.0 ? clamp_d(p_row[rl::DRIVER_THROTTLE], 0.0, 1.0) : 0.0;
	in.brake = control ? clamp_d(p_row[rl::DRIVER_BRAKE], 0.0, 1.0) : 0.0;
	in.drift = p_row[rl::DRIVER_DRIFT] > 0.0f;
	return in;
}

void DriveState::count_down_timers(double p_dt) {
	// One countdown per tick for each timer (GDD 3.1.6 boost; frozen tick end for spin, stall and hit immunity). The
	// slowdown timer counts in step_slowdown, on grounded steps only.
	boost_time = count_down_d(boost_time, p_dt);
	spin_time = count_down_d(spin_time, p_dt);
	stall_time = count_down_d(stall_time, p_dt);
	hit_immunity_time = count_down_d(hit_immunity_time, p_dt);
}

void DriveState::end_drift_if_released_or_slow(bool p_button) {
	// GDD 3.1.5 end 2 and 4.6: the end speed test is strict and reads the snapshot speed (before the speed law, as the
	// frozen tick does), grounded or not. Dropping below the end speed pays the tier (E-6). Control lost pays too (frozen
	// tick); hit() ends the drift without pay before any step sees the spin, so that branch does not fire today.
	if (!drifting) {
		return;
	}
	const bool slow = snapshot.speed < vehicle.drift_min_speed * vehicle.drift_end_speed_frac;
	if (!p_button || slow || !in_control()) {
		end_drift(true);
	}
}

double DriveState::step_slowdown(double p_speed, double p_dt) {
	// GDD 3.1.2 step 10, 4.10 (frozen `_update_speed`, so grounded only: the profile timer does not run in the air).
	if (!snapshot.grounded || slow_profile < 0 || slow_time <= 0.0) {
		return p_speed;
	}
	const dk::HitSlowdownRow &row = vehicle.hit_slowdown_profiles[(size_t)slow_profile];
	const double floor_speed = row.min_speed_frac * vehicle.max_speed;
	double speed = p_speed;
	if (speed > floor_speed) {
		const double slowed = speed - row.decel_frac * vehicle.max_speed * p_dt;
		speed = slowed > floor_speed ? slowed : floor_speed;
	}
	slow_time = count_down_d(slow_time, p_dt);
	if (slow_time <= 0.0) {
		slow_profile = -1;
	}
	return speed;
}

bool DriveState::hit_native() {
	// GDD 3.1.8, E-7, E-8 (frozen `hit`): ignored while spinning (the spin timer is not restarted).
	if (!built || spin_time > 0.0) {
		return false;
	}
	spin_time = vehicle.spin_time;
	if (drifting) {
		end_drift(false);
		// Story 018 review (LP1): the end happens outside a step, so it is also held as pending and published by the next
		// drive() step, whose event clear would otherwise drop it. The payload (tier 0, 0.0 s) is set by end_drift.
		pending_events |= dd::DRIVE_EV_DRIFT_ENDED;
	}
	boost_time = 0.0;
	return true;
}

void DriveState::apply_hit_slowdown_native(int64_t p_index) {
	// GDD 3.1.8, E-25: an index outside the profiles is ignored; a new profile replaces a running one (frozen). A profile
	// with no duration replaces it too (frozen: the timer is set to 0) but leaves no running profile (story 018 review LP2).
	if (!built || p_index < 0 || (size_t)p_index >= vehicle.hit_slowdown_profiles.size()) {
		return;
	}
	const double duration = vehicle.hit_slowdown_profiles[(size_t)p_index].duration;
	slow_time = duration > 0.0 ? duration : 0.0;
	slow_profile = duration > 0.0 ? p_index : -1;
}

void DriveState::apply_start_native(int64_t p_level, bool p_stalled) {
	// GDD 3.1.9, E-24, E-30 (frozen `apply_start`): level 1 to 3 merges by max; level 0 grants nothing; a level outside
	// start_boost_times is ignored and not recorded. The stall is independent of the level.
	if (!built) {
		return;
	}
	if (p_level >= 0 && (size_t)p_level < vehicle.start_boost_times.size()) {
		start_boost_level = p_level;
		const double seconds = vehicle.start_boost_times[(size_t)p_level];
		if (p_level > 0 && seconds > boost_time) {
			boost_time = seconds;
		}
	}
	if (p_stalled) {
		stall_time = vehicle.start_stall_time;
	}
}

void DriveState::start_hit_immunity_native() {
	if (built) {
		hit_immunity_time = vehicle.hit_immunity_time;
	}
}

double DriveState::step_yaw(double p_steer, double p_speed, const dd::SurfaceRow &p_surface, double p_dt) {
	// Yaw (GDD 3.1.3): in the air the air yaw (GDD 4.8), drifting or not (AC-12); grounded and drifting, the drift yaw;
	// grounded otherwise, the steering yaw at this step's speed (the frozen tick computes it after the speed update).
	if (!snapshot.grounded) {
		return air_yaw(p_steer, p_dt);
	}
	ground_yaw_rate = drifting ? drift_yaw(p_steer) : steer_yaw(p_steer, p_speed, p_surface);
	// The rubble wobble is added after the ground yaw is kept (story 017 note), so the air yaw seed never holds it.
	return ground_yaw_rate + rubble_wobble(p_speed, p_surface, p_dt);
}

double DriveState::rubble_wobble(double p_speed, const dd::SurfaceRow &p_surface, double p_dt) {
	// GDD 4.11, E-28 (frozen tick): the phase follows the distance driven (|v| x dt), never time or a random stream.
	const double v = std::fabs(p_speed);
	if (!(p_surface.bump_yaw > 0.0) || !(v > dd::WOBBLE_MIN_SPEED)) {
		return 0.0;
	}
	surface_phase += Math::TAU * p_surface.bump_cycles_per_m * v * p_dt;
	return wobble_sign * (p_surface.bump_yaw * std::sin(surface_phase));
}

double DriveState::air_yaw(double p_steer, double p_dt) {
	// GDD 4.8. The takeoff seed is the frozen `_take_off` clamp of the last ground yaw; the frozen kart seeds it at the end
	// of the last grounded tick, this stage on the first airborne step, before the same step's move: the same value.
	if (was_grounded) {
		air_yaw_rate = clamp_d(ground_yaw_rate, -vehicle.air_yaw_max, vehicle.air_yaw_max);
	}
	air_yaw_rate = move_toward_d(air_yaw_rate, p_steer * vehicle.air_yaw_max, vehicle.air_yaw_accel * p_dt);
	return air_yaw_rate;
}

void DriveState::write_intent(double p_yaw, double p_steer, double p_throttle, double p_brake, double p_speed, const dd::SurfaceRow &p_surface) {
	// Grip is the drift grip while drifting, else the vehicle grip, times the surface's; 0 in the air.
	intent.yaw_rate = p_yaw;
	intent.target_speed = p_speed;
	intent.grip = snapshot.grounded ? (drifting ? vehicle.drift_grip : vehicle.grip) * p_surface.grip_mult : 0.0;
	intent.hop = false;
	intent.steer = p_steer;
	intent.throttle = p_throttle - p_brake;
}

int16_t DriveState::surface_row_of(int64_t p_surface_id) {
	int16_t row_index = dd::NO_SURFACE_ROW;
	if (p_surface_id >= 0 && p_surface_id <= dd::MAX_SURFACE_ID) {
		row_index = surfaces.index_of_id[(size_t)p_surface_id];
	}
	if (row_index == dd::NO_SURFACE_ROW) {
		unknown_surface_count++;
		row_index = surfaces.index_of_id[(size_t)dd::ROAD_SURFACE_ID];
	}
	return row_index;
}

const dd::SurfaceRow &DriveState::surface_in_force(int64_t p_surface_id, double p_dt) {
	// GDD 3.1.7 (frozen `_update_surface`): the neutral flag stands for the frozen "no surface" branch.
	const int16_t under = surface_row_of(p_surface_id);
	const dd::SurfaceRow &row = surfaces.rows[(size_t)under];
	if (!row.neutral) {
		// A tailed surface (slick) restarts its tail every step; any other one ends a running tail at once (TD-004, E-13).
		tail_row = row.tail_time > 0.0 ? under : dd::NO_SURFACE_ROW;
		tail_time = row.tail_time > 0.0 ? row.tail_time : 0.0;
		return row;
	}
	// Road, boost_pad, trick_ramp (E-12, E-15): the tail counts down; while above 0 the tailed surface stays in force.
	tail_time = count_down_d(tail_time, p_dt);
	if (tail_time > 0.0 && tail_row != dd::NO_SURFACE_ROW) {
		return surfaces.rows[(size_t)tail_row];
	}
	tail_row = dd::NO_SURFACE_ROW;
	return row;
}

void DriveState::try_start_drift(double p_steer, bool p_button, const dd::SurfaceRow &p_surface) {
	// GDD 3.1.5: not drifting, grounded, button held (a level, E-3), |steer| > drift_start_steer and speed >
	// drift_min_speed (both strict, E-2), and a surface that allows drifting. The start reads the snapshot speed (before the
	// speed law), so a reversing kart never starts one (E-27). The steer test is made at float32 precision: the steer
	// arrives as a float32 row value, and a float32 0.3 is a hair above the double 0.3, so a double compare would start a
	// drift at steer 0.30. No drift starts without control (GDD 3.1.1; frozen `control and ...`). The control test is
	// defensive: without control the steer reads 0, which already fails the steer test (story 018 review LP4).
	if (drifting || !in_control() || !snapshot.grounded || !p_button || !p_surface.drift_allowed) {
		return;
	}
	if (!(std::fabs((float)p_steer) > (float)vehicle.drift_start_steer) || !(snapshot.speed > vehicle.drift_min_speed)) {
		return;
	}
	drifting = true;
	drift_dir = p_steer > 0.0 ? 1 : -1;
	drift_time = 0.0;
	drift_tier = 0;
	drive_events |= dd::DRIVE_EV_DRIFT_STARTED;
	ev_started_dir = drift_dir;
}

double DriveState::step_speed(double p_throttle, double p_brake, const dd::SurfaceRow &p_surface, double p_dt) const {
	double speed = snapshot.speed;
	// In the air none of the speed law runs: planar speed is kept (GDD 3.1.2). Slope gravity is the body's (AC-5).
	if (!snapshot.grounded) {
		return speed;
	}
	// Cap (GDD 4.1): a boost replaces the base term; the surface cap is lifted while boosting on a boost_ignores surface.
	const bool boosting = boost_time > 0.0;
	const double base_cap = boosting ? vehicle.max_speed * vehicle.boost_speed_mult : vehicle.max_speed;
	const double surface_cap = vehicle.max_speed * p_surface.max_speed_frac;
	const bool surface_capped = p_surface.max_speed_frac < 1.0 && !(boosting && p_surface.boost_ignores);
	const double cap = surface_capped && surface_cap < base_cap ? surface_cap : base_cap;
	const bool cap_is_surface = surface_capped && cap >= surface_cap;
	// Push only raises speed toward the cap and never past it; a boost pushes regardless of throttle.
	const double push = boosting ? vehicle.accel * vehicle.boost_accel_mult : vehicle.accel * p_throttle;
	if (push > 0.0 && speed < cap) {
		const double pushed = speed + push * p_dt;
		speed = pushed < cap ? pushed : cap;
	}
	if (p_brake > 0.0) {
		speed -= (speed > 0.0 ? vehicle.brake * p_brake : vehicle.accel * vehicle.reverse_accel_frac * p_brake) * p_dt;
	}
	if (p_throttle <= 0.0 && p_brake <= 0.0 && !boosting) {
		speed = move_toward_d(speed, 0.0, vehicle.coast_drag * p_dt);
	}
	if (speed > cap) {
		speed = move_toward_d(speed, cap, (cap_is_surface ? p_surface.surface_decel : vehicle.overspeed_decel) * p_dt);
	}
	if (p_surface.drag > 0.0 && !(boosting && p_surface.boost_ignores)) {
		speed *= std::exp(-p_surface.drag * p_dt);
	}
	speed = speed > -vehicle.reverse_max ? speed : -vehicle.reverse_max;
	// Spin drag (GDD 3.1.2 step 9, 4.9), after the reverse limit as in the frozen `_update_speed`.
	if (spin_time > 0.0) {
		speed *= std::exp(-vehicle.spin_drag * p_dt);
	}
	return speed;
}

double DriveState::drift_yaw(double p_steer) const {
	// GDD 4.4: always into the locked direction, because the load check keeps drift_yaw_range below drift_yaw_base (E-4).
	const double dir = (double)drift_dir;
	return dir * (vehicle.drift_yaw_base + vehicle.drift_yaw_range * clamp_d(p_steer * dir, -1.0, 1.0));
}

double DriveState::steer_yaw(double p_steer, double p_speed, const dd::SurfaceRow &p_surface) const {
	// GDD 4.3: steering ramps in to full by full_steer_speed and loses up to high_speed_steer_damp of it at max_speed; it is
	// inverted while reversing (E-27: the damp term reads 0 there). A NaN ratio (a zero speed over a zero data value) reads 0.
	const double low_speed = clamp_d(std::fabs(p_speed) / vehicle.full_steer_speed, 0.0, 1.0);
	const double damp = 1.0 - vehicle.high_speed_steer_damp * clamp_d(p_speed / vehicle.max_speed, 0.0, 1.0);
	const double sign = p_speed >= 0.0 ? 1.0 : -1.0;
	return p_steer * vehicle.turn_rate * low_speed * damp * sign * p_surface.steer_mult;
}

void DriveState::charge_drift(double p_steer, double p_dt) {
	// GDD 4.4: charge_rate = 1 + drift_charge_steer_bonus x max(steer x dir, 0); the tier is the count of drift_tier_times
	// entries reached (ascending, checked at load).
	const double into = p_steer * (double)drift_dir;
	drift_time += p_dt * (1.0 + vehicle.drift_charge_steer_bonus * (into > 0.0 ? into : 0.0));
	int64_t tier = 0;
	for (size_t i = 0; i < vehicle.drift_tier_times.size(); i++) {
		if (drift_time >= vehicle.drift_tier_times[i]) {
			tier = (int64_t)i + 1;
		}
	}
	drift_tier = tier;
}

void DriveState::end_drift(bool p_pay) {
	const int64_t tier = p_pay ? drift_tier : 0;
	double seconds = 0.0;
	if (tier > 0 && (size_t)tier < vehicle.drift_boost_times.size()) {
		seconds = vehicle.drift_boost_times[(size_t)tier];
		boost_time = seconds > boost_time ? seconds : boost_time;
	}
	drifting = false;
	drift_dir = 0;
	drift_time = 0.0;
	drift_tier = 0;
	drive_events |= dd::DRIVE_EV_DRIFT_ENDED;
	ev_ended_tier = tier;
	ev_ended_boost = seconds;
}

void DriveState::track_hop_press(bool p_button, double p_dt) {
	// GDD 3.1.10, E-11 (frozen tick: `_since_hop` moves only while grounded; `_prev_drift_btn` always). No press on record
	// stands for the frozen INF: it never arms.
	if (snapshot.grounded) {
		if (p_button && !prev_drift_button) {
			hop_pressed = true;
			since_hop = 0.0;
		} else if (hop_pressed) {
			since_hop += p_dt;
		}
	}
	prev_drift_button = p_button;
}

void DriveState::take_air_events_native(bool p_took_off, bool p_landed, double p_airtime, double p_impact, bool p_hop_airborne) {
	if (!built) {
		return;
	}
	// Takeoff first (frozen `_take_off`, kart_sim.gd:916): the window test is inclusive.
	if (p_took_off) {
		trick_armed = hop_pressed && since_hop <= vehicle.trick_window;
	}
	if (!p_landed) {
		return;
	}
	land_airtime = p_airtime;
	land_impact = p_impact;
	land_hop_airborne = p_hop_airborne;
	// Landing (frozen `_land`, :931): the airtime test is inclusive; a hop-only flight never counts (ADR-0003 section 3).
	if (trick_armed && !p_hop_airborne && p_airtime >= vehicle.trick_min_airtime) {
		boost_time = vehicle.trick_boost_time > boost_time ? vehicle.trick_boost_time : boost_time;
		pending_events |= dd::DRIVE_EV_TRICK_BOOSTED;
	}
	// Every landing disarms and forgets the press (frozen `_trick_pending = false`, `_since_hop = INF`; E-32).
	trick_armed = false;
	hop_pressed = false;
}

void DriveState::take_pad_native(bool p_grounded, bool p_on_pad, double p_seconds) {
	// GDD 3.1.6, E-20 (frozen pad test): airborne, no refresh and the on-pad flag is kept.
	if (!built || !p_grounded) {
		return;
	}
	if (p_on_pad) {
		boost_time = p_seconds > boost_time ? p_seconds : boost_time;
		if (!on_pad) {
			pending_events |= dd::DRIVE_EV_PAD_BOOSTED;
		}
	}
	on_pad = p_on_pad;
}
// PER_TICK_END

String DriveState::validate_packed(const Dictionary &p_packed) {
	const Array keys = p_packed.keys();
	for (int64_t i = 0; i < keys.size(); i++) {
		const Variant key = keys[i];
		if (key.get_type() != Variant::STRING) {
			return String("DriveState packed: unknown key ") + String(key) + " (keys must be String, not StringName)";
		}
		if (String(key) != "vehicle" && String(key) != "surfaces" && String(key) != "mirror") {
			return String("DriveState packed: unknown key ") + String(key);
		}
	}
	String problem = dictionary_key_problem(p_packed, "vehicle");
	if (problem.is_empty()) {
		problem = dictionary_key_problem(p_packed, "surfaces");
	}
	if (problem.is_empty() && p_packed.has("mirror") && p_packed["mirror"].get_type() != Variant::BOOL) {
		// Story 050: the optional mirror flag (story 020 owner decision 2026-12-04).
		problem = "DriveState packed: mirror must be a bool";
	}
	if (!problem.is_empty()) {
		return problem;
	}
	const Dictionary vehicle_packed = p_packed["vehicle"];
	const Dictionary surfaces_packed = p_packed["surfaces"];
	problem = dk::parse_vehicle(vehicle_packed, nullptr);
	if (!problem.is_empty()) {
		return problem;
	}
	return dd::parse_surfaces(surfaces_packed, nullptr);
}

Ref<DriveState> DriveState::create(const Dictionary &p_packed) {
	const String problem = validate_packed(p_packed);
	if (!problem.is_empty()) {
		ERR_FAIL_V_MSG(Ref<DriveState>(), problem);
	}
	Ref<DriveState> state;
	state.instantiate();
	// Validation ran first (validate_packed above), so the two parses below see known-good data and their return values are not checked.
	const Dictionary vehicle_packed = p_packed["vehicle"];
	const Dictionary surfaces_packed = p_packed["surfaces"];
	dk::parse_vehicle(vehicle_packed, &state->vehicle);
	dd::parse_surfaces(surfaces_packed, &state->surfaces);
	// GDD 4.11 (story 020 owner decision 2026-12-04): on a mirrored course the rubble wobble's sign flips. Exactly +1 or -1,
	// so the unmirrored wobble is unchanged bit for bit and the mirrored one is its exact negation.
	state->wobble_sign = (p_packed.has("mirror") && (bool)p_packed["mirror"]) ? -1.0 : 1.0;
	state->built = true;
	return state;
}

PackedStringArray DriveState::surface_row_keys() {
	PackedStringArray keys;
	for (int i = 0; i < dd::SURFACE_ROW_STRIDE; i++) {
		keys.push_back(dd::SURFACE_ROW_KEYS[i]);
	}
	return keys;
}

void DriveState::set_snapshot(double p_speed, bool p_grounded, const Vector3 &p_up) {
	ERR_FAIL_COND_MSG(!built, "DriveState.set_snapshot: the object is not built (use DriveState.create)");
	ERR_FAIL_COND_MSG(!std::isfinite(p_speed) || !p_up.is_finite(), "DriveState.set_snapshot: the snapshot is not finite");
	snapshot.speed = p_speed;
	snapshot.grounded = p_grounded;
	snapshot.up = p_up;
}

void DriveState::drive(const PackedFloat32Array &p_input_row, int64_t p_surface_id, double p_dt) {
	ERR_FAIL_COND_MSG(!built, "DriveState.drive: the object is not built (use DriveState.create)");
	ERR_FAIL_COND_MSG(p_input_row.size() != rl::DRIVER_STRIDE, "DriveState.drive: the driver row must hold DRIVER_STRIDE floats");
	ERR_FAIL_COND_MSG(!std::isfinite(p_dt) || p_dt < 0.0, "DriveState.drive: dt must be finite and >= 0");
	const float *row = p_input_row.ptr();
	for (int i = 0; i < rl::DRIVER_STRIDE; i++) {
		ERR_FAIL_COND_MSG(!std::isfinite(row[i]), "DriveState.drive: the driver row is not finite");
	}
	drive_native(row, p_surface_id, p_dt);
}

void DriveState::grant_boost(double p_seconds) {
	ERR_FAIL_COND_MSG(!built, "DriveState.grant_boost: the object is not built (use DriveState.create)");
	ERR_FAIL_COND_MSG(!std::isfinite(p_seconds), "DriveState.grant_boost: seconds must be finite");
	boost_time = p_seconds > boost_time ? p_seconds : boost_time;
}

bool DriveState::hit() {
	ERR_FAIL_COND_V_MSG(!built, false, "DriveState.hit: the object is not built (use DriveState.create)");
	return hit_native();
}

void DriveState::apply_hit_slowdown(int64_t p_index) {
	ERR_FAIL_COND_MSG(!built, "DriveState.apply_hit_slowdown: the object is not built (use DriveState.create)");
	apply_hit_slowdown_native(p_index);
}

void DriveState::apply_start(int64_t p_level, bool p_stalled) {
	ERR_FAIL_COND_MSG(!built, "DriveState.apply_start: the object is not built (use DriveState.create)");
	apply_start_native(p_level, p_stalled);
}

void DriveState::start_hit_immunity() {
	ERR_FAIL_COND_MSG(!built, "DriveState.start_hit_immunity: the object is not built (use DriveState.create)");
	start_hit_immunity_native();
}

void DriveState::take_air_events(bool p_took_off, bool p_landed, double p_airtime, double p_impact, bool p_hop_airborne) {
	ERR_FAIL_COND_MSG(!built, "DriveState.take_air_events: the object is not built (use DriveState.create)");
	// The payload is read only with a landing (story 019 review LP3).
	ERR_FAIL_COND_MSG(p_landed && (!std::isfinite(p_airtime) || p_airtime < 0.0), "DriveState.take_air_events: airtime must be finite and >= 0");
	ERR_FAIL_COND_MSG(p_landed && (!std::isfinite(p_impact) || p_impact < 0.0), "DriveState.take_air_events: impact must be finite and >= 0");
	take_air_events_native(p_took_off, p_landed, p_airtime, p_impact, p_hop_airborne);
}

void DriveState::take_pad(bool p_grounded, bool p_on_pad, double p_seconds) {
	ERR_FAIL_COND_MSG(!built, "DriveState.take_pad: the object is not built (use DriveState.create)");
	// The pad time is read only on a pad (story 019 review LP3).
	ERR_FAIL_COND_MSG(p_on_pad && (!std::isfinite(p_seconds) || p_seconds < 0.0), "DriveState.take_pad: seconds must be finite and >= 0");
	take_pad_native(p_grounded, p_on_pad, p_seconds);
}

void DriveState::reset() {
	ERR_FAIL_COND_MSG(!built, "DriveState.reset: the object is not built (use DriveState.create)");
	boost_time = 0.0;
	clear_drift();
	clear_air();
	clear_hits();
	clear_trick_and_pad();
	clear_surface_state();
	snapshot = dd::DriveSnapshot();
	intent.reset();
}

void DriveState::clear_drift() {
	drifting = false;
	drift_dir = 0;
	drift_time = 0.0;
	drift_tier = 0;
	drive_events = 0;
	ev_started_dir = 0;
	ev_ended_tier = 0;
	ev_ended_boost = 0.0;
}

void DriveState::clear_air() {
	air_yaw_rate = 0.0;
	ground_yaw_rate = 0.0;
	was_grounded = true;
}

void DriveState::clear_hits() {
	pending_events = 0;
	spin_time = 0.0;
	stall_time = 0.0;
	slow_time = 0.0;
	slow_profile = -1;
	hit_immunity_time = 0.0;
	start_boost_level = 0;
}

void DriveState::clear_trick_and_pad() {
	hop_pressed = false;
	since_hop = 0.0;
	prev_drift_button = false;
	trick_armed = false;
	on_pad = false;
	land_airtime = 0.0;
	land_impact = 0.0;
	land_hop_airborne = false;
}

void DriveState::clear_surface_state() {
	tail_row = dd::NO_SURFACE_ROW;
	tail_time = 0.0;
	surface_phase = 0.0;
}

void DriveState::clear_surface_drift_ends() {
	ERR_FAIL_COND_MSG(!built, "DriveState.clear_surface_drift_ends: the object is not built (use DriveState.create)");
	surface_drift_ends = 0;
}

void DriveState::clear_unknown_surface_count() {
	ERR_FAIL_COND_MSG(!built, "DriveState.clear_unknown_surface_count: the object is not built (use DriveState.create)");
	unknown_surface_count = 0;
}

void DriveState::dispose() {
	if (!built) {
		return;
	}
	built = false;
	clear_drift();
	clear_air();
	clear_hits();
	clear_trick_and_pad();
	clear_surface_state();
	vehicle = dk::VehicleParams();
	surfaces = dd::SurfaceTable();
}

#define DS_GUARD(m_name, m_ret) ERR_FAIL_COND_V_MSG(!built, m_ret, "DriveState." m_name ": the object is not built (use DriveState.create)")

double DriveState::get_target_speed() const { DS_GUARD("get_target_speed", 0.0); return intent.target_speed; }
double DriveState::get_grip() const { DS_GUARD("get_grip", 0.0); return intent.grip; }
double DriveState::get_yaw_rate() const { DS_GUARD("get_yaw_rate", 0.0); return intent.yaw_rate; }
double DriveState::get_steer() const { DS_GUARD("get_steer", 0.0); return intent.steer; }
double DriveState::get_throttle() const { DS_GUARD("get_throttle", 0.0); return intent.throttle; }
double DriveState::get_boost_time() const { DS_GUARD("get_boost_time", 0.0); return boost_time; }
bool DriveState::is_boosting() const { DS_GUARD("is_boosting", false); return boost_time > 0.0; }
int64_t DriveState::get_unknown_surface_count() const { DS_GUARD("get_unknown_surface_count", 0); return unknown_surface_count; }

PackedFloat64Array DriveState::get_intent_row() const {
	DS_GUARD("get_intent_row", PackedFloat64Array());
	PackedFloat64Array row;
	row.push_back(intent.yaw_rate);
	row.push_back(intent.target_speed);
	row.push_back(intent.grip);
	row.push_back(intent.hop ? 1.0 : 0.0);
	row.push_back(intent.steer);
	row.push_back(intent.throttle);
	return row;
}

bool DriveState::is_drifting() const { DS_GUARD("is_drifting", false); return drifting; }
int64_t DriveState::get_drift_dir() const { DS_GUARD("get_drift_dir", 0); return drift_dir; }
double DriveState::get_drift_time() const { DS_GUARD("get_drift_time", 0.0); return drift_time; }
int64_t DriveState::get_drift_tier() const { DS_GUARD("get_drift_tier", 0); return drift_tier; }
int64_t DriveState::get_surface_drift_ends() const { DS_GUARD("get_surface_drift_ends", 0); return surface_drift_ends; }
int64_t DriveState::get_drive_events() const { DS_GUARD("get_drive_events", 0); return drive_events; }
int64_t DriveState::get_drift_started_dir() const { DS_GUARD("get_drift_started_dir", 0); return ev_started_dir; }
int64_t DriveState::get_drift_ended_tier() const { DS_GUARD("get_drift_ended_tier", 0); return ev_ended_tier; }
double DriveState::get_drift_ended_boost() const { DS_GUARD("get_drift_ended_boost", 0.0); return ev_ended_boost; }
double DriveState::get_spin_time() const { DS_GUARD("get_spin_time", 0.0); return spin_time; }
double DriveState::get_stall_time() const { DS_GUARD("get_stall_time", 0.0); return stall_time; }
double DriveState::get_slowdown_time() const { DS_GUARD("get_slowdown_time", 0.0); return slow_time; }
int64_t DriveState::get_slowdown_profile() const { DS_GUARD("get_slowdown_profile", -1); return slow_profile; }
double DriveState::get_hit_immunity_time() const { DS_GUARD("get_hit_immunity_time", 0.0); return hit_immunity_time; }
bool DriveState::is_hit_immune() const { DS_GUARD("is_hit_immune", false); return hit_immunity_time > 0.0; }
int64_t DriveState::get_start_boost_level() const { DS_GUARD("get_start_boost_level", 0); return start_boost_level; }
bool DriveState::is_trick_armed() const { DS_GUARD("is_trick_armed", false); return trick_armed; }
double DriveState::get_last_land_airtime() const { DS_GUARD("get_last_land_airtime", 0.0); return land_airtime; }
double DriveState::get_last_land_impact() const { DS_GUARD("get_last_land_impact", 0.0); return land_impact; }
bool DriveState::get_last_land_hop_airborne() const { DS_GUARD("get_last_land_hop_airborne", false); return land_hop_airborne; }
double DriveState::get_surface_tail_time() const { DS_GUARD("get_surface_tail_time", 0.0); return tail_time; }
double DriveState::get_surface_phase() const { DS_GUARD("get_surface_phase", 0.0); return surface_phase; }
double DriveState::get_wobble_sign() const { DS_GUARD("get_wobble_sign", 0.0); return wobble_sign; }

#undef DS_GUARD

void DriveState::_bind_methods() {
	ClassDB::bind_static_method(get_class_static(), D_METHOD("validate_packed", "packed"), &DriveState::validate_packed);
	ClassDB::bind_static_method(get_class_static(), D_METHOD("create", "packed"), &DriveState::create);
	ClassDB::bind_static_method(get_class_static(), D_METHOD("surface_row_keys"), &DriveState::surface_row_keys);
	ClassDB::bind_method(D_METHOD("set_snapshot", "speed", "grounded", "up"), &DriveState::set_snapshot);
	ClassDB::bind_method(D_METHOD("drive", "input_row", "surface_id", "dt"), &DriveState::drive);
	ClassDB::bind_method(D_METHOD("grant_boost", "seconds"), &DriveState::grant_boost);
	ClassDB::bind_method(D_METHOD("hit"), &DriveState::hit);
	ClassDB::bind_method(D_METHOD("apply_hit_slowdown", "index"), &DriveState::apply_hit_slowdown);
	ClassDB::bind_method(D_METHOD("apply_start", "level", "stalled"), &DriveState::apply_start);
	ClassDB::bind_method(D_METHOD("start_hit_immunity"), &DriveState::start_hit_immunity);
	ClassDB::bind_method(D_METHOD("take_air_events", "took_off", "landed", "airtime", "impact", "hop_airborne"), &DriveState::take_air_events);
	ClassDB::bind_method(D_METHOD("take_pad", "grounded", "on_pad", "seconds"), &DriveState::take_pad);
	ClassDB::bind_method(D_METHOD("reset"), &DriveState::reset);
	ClassDB::bind_method(D_METHOD("clear_unknown_surface_count"), &DriveState::clear_unknown_surface_count);
	ClassDB::bind_method(D_METHOD("clear_surface_drift_ends"), &DriveState::clear_surface_drift_ends);
	ClassDB::bind_method(D_METHOD("dispose"), &DriveState::dispose);
	ClassDB::bind_method(D_METHOD("is_built"), &DriveState::is_built);
	ClassDB::bind_method(D_METHOD("get_target_speed"), &DriveState::get_target_speed);
	ClassDB::bind_method(D_METHOD("get_grip"), &DriveState::get_grip);
	ClassDB::bind_method(D_METHOD("get_yaw_rate"), &DriveState::get_yaw_rate);
	ClassDB::bind_method(D_METHOD("get_steer"), &DriveState::get_steer);
	ClassDB::bind_method(D_METHOD("get_throttle"), &DriveState::get_throttle);
	ClassDB::bind_method(D_METHOD("get_boost_time"), &DriveState::get_boost_time);
	ClassDB::bind_method(D_METHOD("is_boosting"), &DriveState::is_boosting);
	ClassDB::bind_method(D_METHOD("get_unknown_surface_count"), &DriveState::get_unknown_surface_count);
	ClassDB::bind_method(D_METHOD("get_intent_row"), &DriveState::get_intent_row);
	ClassDB::bind_method(D_METHOD("is_drifting"), &DriveState::is_drifting);
	ClassDB::bind_method(D_METHOD("get_drift_dir"), &DriveState::get_drift_dir);
	ClassDB::bind_method(D_METHOD("get_drift_time"), &DriveState::get_drift_time);
	ClassDB::bind_method(D_METHOD("get_drift_tier"), &DriveState::get_drift_tier);
	ClassDB::bind_method(D_METHOD("get_surface_drift_ends"), &DriveState::get_surface_drift_ends);
	ClassDB::bind_method(D_METHOD("get_drive_events"), &DriveState::get_drive_events);
	ClassDB::bind_method(D_METHOD("get_drift_started_dir"), &DriveState::get_drift_started_dir);
	ClassDB::bind_method(D_METHOD("get_drift_ended_tier"), &DriveState::get_drift_ended_tier);
	ClassDB::bind_method(D_METHOD("get_drift_ended_boost"), &DriveState::get_drift_ended_boost);
	ClassDB::bind_method(D_METHOD("get_spin_time"), &DriveState::get_spin_time);
	ClassDB::bind_method(D_METHOD("get_stall_time"), &DriveState::get_stall_time);
	ClassDB::bind_method(D_METHOD("get_slowdown_time"), &DriveState::get_slowdown_time);
	ClassDB::bind_method(D_METHOD("get_slowdown_profile"), &DriveState::get_slowdown_profile);
	ClassDB::bind_method(D_METHOD("get_hit_immunity_time"), &DriveState::get_hit_immunity_time);
	ClassDB::bind_method(D_METHOD("is_hit_immune"), &DriveState::is_hit_immune);
	ClassDB::bind_method(D_METHOD("get_start_boost_level"), &DriveState::get_start_boost_level);
	ClassDB::bind_method(D_METHOD("is_trick_armed"), &DriveState::is_trick_armed);
	ClassDB::bind_method(D_METHOD("get_last_land_airtime"), &DriveState::get_last_land_airtime);
	ClassDB::bind_method(D_METHOD("get_last_land_impact"), &DriveState::get_last_land_impact);
	ClassDB::bind_method(D_METHOD("get_last_land_hop_airborne"), &DriveState::get_last_land_hop_airborne);
	ClassDB::bind_method(D_METHOD("get_surface_tail_time"), &DriveState::get_surface_tail_time);
	ClassDB::bind_method(D_METHOD("get_surface_phase"), &DriveState::get_surface_phase);
	ClassDB::bind_method(D_METHOD("get_wobble_sign"), &DriveState::get_wobble_sign);
	ClassDB::bind_integer_constant(get_class_static(), "", "INTENT_ROW_STRIDE", dd::INTENT_ROW_STRIDE);
	ClassDB::bind_integer_constant(get_class_static(), "", "DRIVER_STRIDE", rl::DRIVER_STRIDE);
	ClassDB::bind_integer_constant(get_class_static(), "", "SURFACE_ROW_STRIDE", dd::SURFACE_ROW_STRIDE);
	ClassDB::bind_integer_constant(get_class_static(), "", "SURFACE_SCHEMA_VERSION", dd::SURFACE_SCHEMA_VERSION);
	ClassDB::bind_integer_constant(get_class_static(), "", "MAX_SURFACE_ID", dd::MAX_SURFACE_ID);
	ClassDB::bind_integer_constant(get_class_static(), "", "ROAD_SURFACE_ID", dd::ROAD_SURFACE_ID);
	ClassDB::bind_integer_constant(get_class_static(), "", "DRIVE_EV_DRIFT_STARTED", dd::DRIVE_EV_DRIFT_STARTED);
	ClassDB::bind_integer_constant(get_class_static(), "", "DRIVE_EV_DRIFT_ENDED", dd::DRIVE_EV_DRIFT_ENDED);
	ClassDB::bind_integer_constant(get_class_static(), "", "DRIVE_EV_TRICK_BOOSTED", dd::DRIVE_EV_TRICK_BOOSTED);
	ClassDB::bind_integer_constant(get_class_static(), "", "DRIVE_EV_PAD_BOOSTED", dd::DRIVE_EV_PAD_BOOSTED);
}
