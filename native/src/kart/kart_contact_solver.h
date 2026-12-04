#pragma once
/// KartContactSolver: kart-vs-kart contact between karts simulated on this PC (core-rebuild story 022; ADR-0003 section 7,
/// ADR-0007 section 3 stage 6; GDD kart-physics 3.1.11, 4.14, 4.15, 4.17; AC-18 to AC-21, AC-25). Plain C++, not a Godot class:
/// RaceSim owns one and calls it from `step_contact()` only.
///
/// Per tick: `begin()`, then `capture()` for every kart that may take part (the pre-contact snapshot: pose, total velocity,
/// course distance), then `resolve()`. The broadphase sorts the captured karts by course distance (mod lap length when one is
/// set) and keeps the pairs within `window()`; the pairs are then resolved in ascending (i, j) slot order against the captured
/// values only, so an earlier pair's effect never changes a later pair's geometry or closing speed. Effects go to the bodies:
/// `pending_push` (never `position`), knock (capped) and the cooldown-gated speed loss (`KartBody::take_bump`).
///
/// Out of scope here (story 023): remote karts, bump events, max-merge, freeze. Sinking and respawning karts do not exist yet.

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

/// The kart-vs-kart contact solver. Sized at construction (fixed arrays); no allocation anywhere.
class KartContactSolver {
public:
	/// Load time: the broadphase window W_bp = 2 x max_k(bump_half_length_k + bump_radius_k) + broadphase_margin (GDD 4.17;
	/// `p_max_reach` is the max over the race's vehicles) and bot_push_mult (KartPhysicsConfig).
	void configure(double p_max_reach, double p_broadphase_margin, double p_bot_push_mult);
	/// The broadphase window (m) set by `configure`.
	double window() const;
	/// Test seam: false makes `resolve` test every captured pair (the brute force the broadphase is checked against).
	void set_broadphase(bool p_enabled);
	/// Lap length (m) the course distance wraps at; 0 (the default, no course loaded) means no wrap.
	void set_lap_length(double p_lap_length);

	/// Per tick: forgets the captured karts and the counters.
	void begin();
	/// Per tick: captures slot `p_slot` from its body after the body step (the pre-contact snapshot). `p_distance` is the
	/// course distance; a non-finite one tests against every kart. `p_bot` marks a bot slot (bot_push_mult).
	void capture(int64_t p_slot, const godot::KartBody &p_body, double p_distance, bool p_bot);
	/// Per tick: broadphase, then the pairs in ascending (i, j) order. `p_bodies` is indexed by slot (every captured slot has a
	/// body). Returns a mask of the slots whose speed loss ran this tick (the `bumped` bit).
	uint64_t resolve(godot::Ref<godot::KartBody> *p_bodies);

	/// Pairs the last `resolve` tested in the narrow phase (after the broadphase).
	int64_t candidates() const;
	/// Pairs the last `resolve` found in contact.
	int64_t hits() const;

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
	};

	/// Marks the pair of slots `p_a`, `p_b` as a candidate (stored as lower slot -> bit of the higher).
	void mark(int64_t p_a, int64_t p_b);
	/// Narrow phase and response for slots `p_i` < `p_j`. True when they touch.
	bool resolve_pair(int64_t p_i, int64_t p_j, godot::Ref<godot::KartBody> *p_bodies, uint64_t &r_bumped);

	std::array<Kart, CONTACT_MAX_KARTS> karts{};
	std::array<uint64_t, CONTACT_MAX_KARTS> pairs{};
	/// Captured slots, in capture order, then sorted by (key, slot) by the broadphase.
	std::array<int64_t, CONTACT_MAX_KARTS> order{};
	int count = 0;
	double window_ = 0.0;
	double bot_push_mult = 1.0;
	double lap_length = 0.0;
	bool broadphase = true;
	int64_t candidates_ = 0;
	int64_t hits_ = 0;
};

} // namespace kart
} // namespace dogworks
