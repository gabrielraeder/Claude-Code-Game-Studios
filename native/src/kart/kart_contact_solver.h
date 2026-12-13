#pragma once
/// KartContactSolver: kart-vs-kart contact (core-rebuild stories 022 and 023; ADR-0003 section 7,
/// ADR-0007 section 3 stage 6; GDD kart-physics 3.1.11, 4.14, 4.15, 4.17; AC-18 to AC-21, AC-25). Plain C++, not a Godot class:
/// RaceSim owns one and calls it from `step_contact()` only.
///
/// Per tick: `begin()`, then `capture()` for every kart that may take part (the pre-contact snapshot: pose, total velocity,
/// course distance), then `resolve()`. Every captured pair is a candidate (owner decision 2026-12-11, story 050: at Castle's
/// tight corners touching karts differ by up to 28 m in course distance, so a course-distance window misses real contacts; 66
/// pairs for 12 karts). The pairs are resolved in ascending (i, j) slot order against the captured values only, so an earlier
/// pair's effect never changes a later pair's geometry or closing speed. The course-distance window cull (sort by course
/// distance mod lap length, keep the pairs within `window()`) survives only as a debug seam, off unless `set_broadphase(true)`. Effects go to the bodies:
/// `pending_push` (never `position`), knock (capped) and the cooldown-gated speed loss (`KartBody::take_bump`).
///
/// Story 023 (ADR-0003 section 7, GDD 3.1.11; Kart Physics AC-22): remote karts are captured from their sampled pose and contact
/// shape (`capture_remote`). A pair of two remote karts is never a candidate. Against a remote kart the local kart takes the full
/// separation and only its own knock share; the remote kart's share, its strength, the local slot and the remote pose tick are
/// recorded as one bump event (`event_count`, `event_at`), which RaceSim emits for the remote owner. Knock on a local kart goes
/// through KartBody's max-merge per other slot. The caller captures only contact-eligible karts (FROZEN, held, STALE, EMPTY and
/// over-extrapolated karts are left out by RaceSim).

#include "kart/vehicle_params.h"

#include <godot_cpp/variant/basis.hpp>
#include <godot_cpp/variant/vector3.hpp>

#include <array>
#include <cstdint>

namespace godot {
class KartBody;
template <typename T>
class Ref;
} // namespace godot

namespace dogworks {
namespace kart {

/// Most karts one solver holds (RaceSim static_asserts its MAX_SLOTS against it). Pair masks are 64-bit.
constexpr int CONTACT_MAX_KARTS = 32;
/// GDD 4.14: share_a = w_b / max(w_a + w_b, CONTACT_WEIGHT_EPSILON). A numeric guard.
constexpr double CONTACT_WEIGHT_EPSILON = 1e-4;
/// Distance (m) below which a contact normal is undefined (GDD E-22, `dist < 0.0001`): the closest-point normal falls back to
/// the centres' offset on kart i's up plane, then to kart i's right axis. A numeric guard.
constexpr double CONTACT_NORMAL_EPSILON = 1e-4;
/// Squared segment length below which a segment counts as a point in the closest-point helper. A numeric guard.
constexpr double CONTACT_SEGMENT_EPSILON = 1e-12;
/// Most bump events one `resolve` records: one per pair (story 023).
constexpr int CONTACT_MAX_EVENTS = CONTACT_MAX_KARTS * (CONTACT_MAX_KARTS - 1) / 2;

/// One bump for a kart another PC owns (ADR-0003 section 7, the KartEvent bump; story 023). RaceSim writes it as a KNOCK event
/// row (race_layout.h): header slot `to_slot`, payload impulse, strength, `from_slot`, `tick`.
struct ContactBump {
	/// The remote victim's slot.
	int64_t to_slot = 0;
	/// The local kart that hit it.
	int64_t from_slot = 0;
	/// The tick of the remote record whose pose was sampled (the victim's timeline, ADR-0006 BUMP tick).
	int64_t tick = 0;
	/// The victim's knock share, n x closing x (1 - share) x (1 + bump_restitution_victim), world frame (m/s).
	godot::Vector3 impulse;
	/// closing / the victim's bump_full_impact_speed, clamped to [0, 1].
	double strength = 0.0;
};

/// The kart-vs-kart contact solver. Sized at construction (fixed arrays); no allocation anywhere.
class KartContactSolver {
public:
	/// Load time: the broadphase window W_bp = 2 x max_k(bump_half_length_k + bump_radius_k) + broadphase_margin (GDD 4.17;
	/// `p_max_reach` is the max over the race's vehicles) and bot_push_mult (KartPhysicsConfig).
	void configure(double p_max_reach, double p_broadphase_margin, double p_bot_push_mult);
	/// The broadphase window (m) set by `configure`; read by the debug cull only (story 050).
	double window() const;
	/// Debug seam (story 050, owner 2026-12-11): true re-enables the course-distance window cull, which the shipped solver no
	/// longer runs (it tests every captured pair). Off by default. Kept so tests can show what the cull would miss.
	/// Example (the RaceSim debug seam): `sim.debug_set_broadphase(true)  # cull by course distance, as before 2026-12-11`
	void set_broadphase(bool p_enabled);
	/// Load time (story 050, ADR-0003 section 7 item 4): true on a course whose path crosses itself (a figure eight). It only
	/// matters while the debug cull is on (`set_broadphase(true)`): the cull is then skipped. False by default.
	void set_self_crossing(bool p_self_crossing);
	/// Lap length (m) the course distance wraps at; 0 (the default, no course loaded) means no wrap.
	void set_lap_length(double p_lap_length);

	/// Per tick: forgets the captured karts and the counters.
	void begin();
	/// Per tick: captures slot `p_slot` from its body after the body step (the pre-contact snapshot). `p_distance` is the
	/// course distance (the debug cull's key; a non-finite one is tested against every kart). `p_bot` marks a bot slot.
	void capture(int64_t p_slot, const godot::KartBody &p_body, double p_distance, bool p_bot);
	/// Per tick (story 023): captures remote slot `p_slot` at its sampled pose (`p_basis` column y is up, minus column z the
	/// heading), its velocity (total world velocity as received) and the contact shape of `p_vehicle`. `p_distance` is the course
	/// distance sampled at that pose (non-finite: tested against every kart); `p_pose_tick` is the sampled record's tick, carried
	/// into any bump this kart receives. A remote kart counts as a human for bot_push_mult (its role is not known here).
	void capture_remote(int64_t p_slot, const godot::Vector3 &p_position, const godot::Basis &p_basis, const godot::Vector3 &p_velocity, const VehicleParams &p_vehicle, double p_distance, int64_t p_pose_tick);
	/// Per tick: every captured pair (except two remote karts; the debug cull when enabled), in ascending (i, j) slot order. `p_bodies` is indexed by slot (every captured local slot has a
	/// body). Returns a mask of the slots whose speed loss ran this tick (the `bumped` bit).
	uint64_t resolve(godot::Ref<godot::KartBody> *p_bodies);

	/// Pairs the last `resolve` tested in the narrow phase (every captured pair but remote-remote; fewer under the debug cull).
	int64_t candidates() const;
	/// Pairs the last `resolve` found in contact.
	int64_t hits() const;
	/// Bump events the last `resolve` recorded for remote karts (story 023).
	int event_count() const;
	/// Bump event `p_index` (0 <= p_index < event_count()) of the last `resolve`.
	const ContactBump &event_at(int p_index) const;

	/// Closest points between segments [p1, q1] and [p2, q2] (Ericson, Real-Time Collision Detection 5.1.9), in double.
	/// Writes the two points. Allocation-free; the GDScript-side Geometry3D helper allocates (ADR-0003 engine notes).
	static void closest_segment_points(const double p_p1[3], const double p_q1[3], const double p_p2[3], const double p_q2[3], double r_c1[3], double r_c2[3]);

private:
	/// One captured kart: the pre-contact snapshot and the vehicle values the pair maths reads.
	struct Kart {
		godot::Vector3 position;
		godot::Vector3 up;
		godot::Vector3 heading;
		godot::Vector3 right;
		/// Total world velocity: velocity + knock + support_velocity while carried (GDD 3.1.11, story 021 carry-over).
		godot::Vector3 velocity;
		double half_length = 0.0;
		double radius = 0.0;
		double push_mult = 0.0;
		double restitution = 0.0;
		double max_height_diff = 0.0;
		double full_impact_speed = 0.0;
		double key = 0.0;
		bool key_valid = true;
		bool bot = false;
		/// Simulated on this PC (has a body); false for a remote kart (story 023).
		bool local = true;
		/// The sampled record's tick of a remote kart (story 023).
		int64_t pose_tick = 0;
	};
	/// Records one bump for remote slot `p_to` from local slot `p_from` (dropped past CONTACT_MAX_EVENTS, which one pair each cannot reach).
	void record(int64_t p_to, int64_t p_from, int64_t p_tick, const godot::Vector3 &p_impulse, double p_strength);
	/// Fills the shape fields of `r_kart` from `p_vehicle` and its key from `p_distance`.
	void fill(Kart &r_kart, const VehicleParams &p_vehicle, double p_distance) const;

	/// Marks the pair of slots `p_a`, `p_b` as a candidate (stored as lower slot -> bit of the higher).
	void mark(int64_t p_a, int64_t p_b);
	/// Shipped pairing (story 050): marks every captured pair but two remote karts, without reordering `order`.
	void mark_all_pairs();
	/// Debug cull (`set_broadphase(true)`): sorts `order` by (key, slot) and marks the pairs within `window()` or across the lap end.
	void cull_pairs();
	/// Resolves the marked pairs in ascending (i, j) slot order; returns the bumped-slot mask.
	uint64_t narrow_phase(godot::Ref<godot::KartBody> *p_bodies);
	/// Narrow phase and response for slots `p_i` < `p_j`. True when they touch.
	bool resolve_pair(int64_t p_i, int64_t p_j, godot::Ref<godot::KartBody> *p_bodies, uint64_t &r_bumped);

	std::array<Kart, CONTACT_MAX_KARTS> karts{};
	std::array<uint64_t, CONTACT_MAX_KARTS> pairs{};
	/// Captured slots, in capture order (sorted by (key, slot) only under the debug cull).
	std::array<int64_t, CONTACT_MAX_KARTS> order{};
	int count = 0;
	double window_ = 0.0;
	double bot_push_mult = 1.0;
	double lap_length = 0.0;
	/// The debug course-distance cull (`set_broadphase`); false in the shipped solver (owner 2026-12-11).
	bool broadphase = false;
	bool self_crossing = false;
	int64_t candidates_ = 0;
	int64_t hits_ = 0;
	std::array<ContactBump, CONTACT_MAX_EVENTS> events_{};
	int event_count_ = 0;
};

} // namespace kart
} // namespace dogworks
