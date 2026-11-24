#pragma once
/// KartBody: the native kart body, ground half (core-rebuild story 010; ADR-0003 sections 2, 4 and 5, ADR-0007).
/// Per tick it integrates the heading and speed (slope gravity, grip lerp), moves the kart, casts 2 to 4 ground rays
/// through the native CollisionQuery, runs one damped ride spring along up, and smooths up toward the ground normal
/// (then rebuilds the Basis from up and heading). The wall phase is a stub (stories 013 and 014), as are air and
/// landing (015), platforms (021), knock and contact (022). Takeoff is detected and the body then falls under its own
/// gravity vector; nothing re-grounds it yet.
///
/// CALLER CONTRACT (story 012 and RaceSim): (1) a body that takes off stays airborne until story 015 adds landing, so do
/// not wire KartBody into a race before story 015. (2) `events` accumulates: RaceSim calls `clear_events()` once per tick,
/// before `step` (after the end-of-tick snapshot, ADR-0003 section 4 step 12). (3) The guards in `step_intent` are
/// preconditions that RaceSim validates once at setup; they never fire in a correct run.

#include "collision/collision_query.h"
#include "collision/ground_hit.h"
#include "collision/query_cursor.h"
#include "kart/kart_intent.h"
#include "kart/vehicle_params.h"

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/basis.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <godot_cpp/variant/string.hpp>
#include <godot_cpp/variant/vector3.hpp>

#include <cstdint>

namespace dogworks {
namespace kart {

/// Event bits kept in the body (ADR-0003 section 8 table). Bits 0 to 6 are the wire bits; this story sets two.
constexpr int64_t EV_TOOK_OFF = 1 << 0;
constexpr int64_t EV_TELEPORTED = 1 << 5;
/// Floats in the bound intent row: yaw_rate, target_speed, grip, hop, steer, throttle (KartIntent order).
constexpr int INTENT_ROW_STRIDE = 6;
/// Dot product below which up and its target count as opposite (ADR-0003 UP_ANTIPARALLEL_DOT; a numeric guard).
constexpr double UP_ANTIPARALLEL_DOT = -0.9999;
/// Heading projection shorter than this falls back to `last_heading` (ADR-0001 section 3; a numeric guard).
constexpr double HEADING_EPSILON = 1e-4;
/// Cross product length below which up and target count as parallel (a numeric guard, not tuning).
constexpr double UP_PARALLEL_EPSILON = 1e-12;
/// Most ground rays (MAX_PROBE_POINTS, as an int for the member arrays).
constexpr int MAX_RAYS = 4;
static_assert(MAX_RAYS == MAX_PROBE_POINTS, "ray arrays hold one entry per probe point");

} // namespace kart
} // namespace dogworks

namespace godot {

/// One kart's body state and ground step. Built with the bound static `create(packed)` (checked first by
/// `validate_packed(packed)`); `.new()` gives an unbuilt object whose bound methods refuse, except `dispose()`
/// (silent no-op) and `is_built()`. Main thread only. The packed Dictionary has exactly two keys:
/// `vehicle` (VehicleStats.pack_native()) and `config` (KartPhysicsConfig.pack_native()).
/// The body owns one QueryCursor and four GroundHits (engine Resources held by Ref; the cursor is registered for the
/// SCENE-uninit release by its own class). The query is passed to every step and never kept.
class KartBody : public RefCounted {
	GDCLASS(KartBody, RefCounted)

public:
	/// GDScript: `KartBody.validate_packed(packed: Dictionary) -> String`. "" when valid, otherwise a message naming the key.
	static String validate_packed(const Dictionary &p_packed);
	/// GDScript: `KartBody.create(packed: Dictionary) -> KartBody`. Null (with an error) when validation fails. Load time only.
	static Ref<KartBody> create(const Dictionary &p_packed);
	/// GDScript: `KartBody.smooth_up(up, target, heading, alpha) -> Vector3`. Pure. Moves unit `up` toward unit `target` by
	/// the fraction `alpha` of the angle between them; when they are opposite (dot < UP_ANTIPARALLEL_DOT) it rotates `up`
	/// about unit `heading` by `alpha` x PI instead. The result is unit length. Allocation-free. A NaN input passes through
	/// as NaN (no check: callers hold finite state).
	static Vector3 smooth_up(const Vector3 &p_up, const Vector3 &p_target, const Vector3 &p_heading, double p_alpha);

	/// GDScript: `place(position, basis) -> void`. Puts the body at a pose: grounded, velocity, speed, spring state and
	/// contact memory cleared, surface id 0, event bits reset to teleported. The gravity vector is kept.
	void place(const Vector3 &p_position, const Basis &p_basis);
	/// GDScript: `set_gravity(gravity: Vector3) -> void`. The per-body gravity vector (default -world_up x air_gravity).
	void set_gravity(const Vector3 &p_gravity);
	/// GDScript: `step(intent_row: PackedFloat64Array, query: CollisionQuery, t: float) -> void`. One tick at SIM_DT.
	/// `intent_row` holds INTENT_ROW_STRIDE doubles in KartIntent order; `t` is the tick time passed to the query.
	/// Refuses (state untouched) on an unbuilt body, a wrong row size, a non-finite value or an unbuilt query.
	void step(const PackedFloat64Array &p_intent_row, const Ref<CollisionQuery> &p_query, double p_t);
	/// Native entry used by RaceSim (story 012): the same step with a ready KartIntent. Not bound.
	void step_intent(const dogworks::kart::KartIntent &p_intent, const Ref<CollisionQuery> &p_query, double p_t);
	/// Writes this body's snapshot row (race_layout.h SNAP_*: pose, velocity, speed, flags, tick) into `p_row`.
	/// `p_row` holds SNAP_STRIDE floats; knock and drive state are written as 0. Not bound. Allocation-free.
	void write_row(float *p_row) const;

	/// GDScript: `dispose() -> void`. Drops the cursor and hits; clears `built`. Idempotent (silent no-op when not built).
	void dispose();
	/// GDScript: `is_built() -> bool`. True while the body is built and its query cursor is still alive (a hot reload
	/// that released the cursor makes this false). Does not refuse.
	bool is_built() const { return built && cursor.is_valid() && cursor->is_built(); }

	/// GDScript read accessors (test seams and snapshots). Each refuses on an unbuilt body.
	Vector3 get_position() const;
	Basis get_basis() const;
	Vector3 get_up() const;
	Vector3 get_heading() const;
	Vector3 get_velocity() const;
	Vector3 get_gravity() const;
	double get_speed() const;
	double get_ride_offset() const;
	double get_ride_velocity() const;
	bool is_grounded() const;
	/// Majority surface id of the last grounded hits; kept while airborne; starts at 0 (road).
	int64_t get_surface_id() const;
	/// Collider id of the support (0 static ground, otherwise a mover id).
	int64_t get_support_id() const;
	/// The contact normal of the last tick with a hit (the up target).
	Vector3 get_ground_normal() const;
	/// Event bits since the last `clear_events()` (EV_* constants).
	int64_t get_events() const;
	/// GDScript: `clear_events() -> void`.
	void clear_events();
	/// Rays that hit last tick.
	int64_t get_ray_hit_count() const;
	/// Microseconds spent inside the CollisionQuery calls since the last call of this method, then resets the sum to 0.
	/// Not bound. RaceSim reads it once per body step to report collision as its own stage (story 012). Allocation-free.
	double take_collision_usec() {
		const double usec = collision_usec;
		collision_usec = 0.0;
		return usec;
	}
	/// Last stepped tick (-1 before the first step).
	int64_t get_tick() const;
	/// GDScript: `snapshot_row() -> PackedFloat32Array`. The write_row() row as an array. Allocates: tests only.
	PackedFloat32Array snapshot_row() const;

	KartBody() = default;

protected:
	/// Binds the factory, the methods and the constants.
	static void _bind_methods();

private:
	/// Casts the ground rays from the pose `p_pose` into the scratch arrays. Returns the hit count.
	int cast_rays(CollisionQuery &p_query, const Basis &p_pose, double p_t);

	bool built = false;
	dogworks::kart::VehicleParams vehicle;
	dogworks::kart::KartConfigParams config;
	Ref<QueryCursor> cursor;
	Ref<GroundHit> hits[dogworks::kart::MAX_RAYS];
	bool hit_valid[dogworks::kart::MAX_RAYS] = { false, false, false, false };

	Vector3 position;
	Basis basis;
	Vector3 up = Vector3(0, 1, 0);
	Vector3 gravity;
	Vector3 velocity;
	Vector3 ground_normal = Vector3(0, 1, 0);
	Vector3 last_heading = Vector3(0, 0, -1);
	Vector3 support_velocity;
	Vector3 prev_contact_point;
	bool has_prev_contact = false;
	/// Bit i set when ray i hit last tick (the feed-forward compares the same ray set only).
	int prev_hit_mask = 0;
	double speed = 0.0;
	double ride_offset = 0.0;
	double ride_velocity = 0.0;
	double air_time = 0.0;
	bool grounded = true;
	int64_t surface_id = 0;
	int64_t support_id = 0;
	int64_t events = 0;
	int64_t tick = -1;
	int ray_hits = 0;
	/// Microseconds in CollisionQuery calls since the last `take_collision_usec()` (the story 012 stage stamp).
	double collision_usec = 0.0;
};

} // namespace godot
