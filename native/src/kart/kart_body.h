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
#include "collision/wall_hit.h"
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
/// Local-only event bits (ADR-0003 section 8 table; bits 8 and above never go on the wire, and the snapshot row carries none of
/// them). EV_DEPENETRATED (bit 8) is set by every push-out AND by the wall-top guard (the GDD says the guard sets "depenetrated
/// with the guard cause"); EV_DEPEN_GUARD (bit 9) adds the guard cause; EV_DEPEN_MOVER (bit 10) adds the cause "a mover overlapped
/// the kart". A static push-out is bit 8 alone. The ADR table lists bits 8 to 10 as separate causes; setting bit 8 with the cause
/// bit is this story's reading (a consumer counting "depenetrated" sees every kind, a cause bit tells them apart).
constexpr int64_t EV_DEPENETRATED = 1 << 8;
constexpr int64_t EV_DEPEN_GUARD = 1 << 9;
constexpr int64_t EV_DEPEN_MOVER = 1 << 10;
/// Local-only (bit 12; ADR-0003 reserves bit 11 for EV_UNSWEPT_OVERLAP): a sweep touched or blocked on a wall face whose horizontal
/// normal is below WALL_NORMAL_MIN (a floor-like face on the wall layer). The kart is stopped (blocked) or takes the touch without
/// a slide, and story 026 counts these per track (GDD E-9 and E-14: such a face should not exist on a baked track).
constexpr int64_t EV_WALL_FACE_UNUSABLE = 1 << 12;
/// Clearance (in wall_skin multiples) the sweep start of a resting contact is moved to from its wall, so the rest check at the start
/// no longer reports that wall. A numeric guard of the slide, not tuning.
constexpr double RESTING_CLEARANCE_SKINS = 2.0;
/// Horizontal part of a wall normal below which the contact is a wall top (ADR-0003 section 6 WALL_NORMAL_MIN; a numeric guard).
constexpr double WALL_NORMAL_MIN = 0.3;
/// Distance (m) between the sphere centre and the contact point below which the kart counts as over a wall top (a numeric guard).
constexpr double CONTACT_POINT_EPSILON = 1e-4;
/// Remaining slide motion (m) at or below which the slide loop ends (a numeric guard: nothing left to sweep).
constexpr double WALL_MOTION_EPSILON = 1e-6;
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

	/// "" when `place(p_position, p_basis)` would accept the pose, otherwise the reason ("the pose is not finite" or "the basis has no
	/// heading on its up plane"). Not bound. Shared by `place` and `RaceSim::place`, so a refusal never leaves one of them half done.
	/// Allocates a String only on a refusal; not for per-tick use.
	static String place_problem(const Vector3 &p_position, const Basis &p_basis);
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
	/// `p_row` holds SNAP_STRIDE floats; knock and drive state are written as 0; SNAP_SURFACE holds `get_surface_id()` and SNAP_EVENTS
	/// the event bits as floats (exact below 2^24). Not bound. Allocation-free.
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
	/// Wall phase read seams (story 013). Each refuses on an unbuilt body. The four counters below (cap hits, budget stops,
	/// depenetrated, guard) are monotonic since `create()`: `place()` does not reset them, and a race builds its bodies fresh, so
	/// they count per race. Story 026 reports them per track by reading them at the end of a run.
	/// CollisionQuery calls of the last step: ground rays plus wall sweeps (one stamp each). Reset at the start of every step.
	int64_t get_collision_calls() const;
	/// Sweeps the slide loop ran in the last tick (never more than slide_max_sweeps).
	int64_t get_wall_sweeps() const;
	/// Ticks (since create) in which the loop ended on the sweep cap with motion left over (the motion was dropped).
	int64_t get_wall_cap_hits() const;
	/// Ticks (since create) in which a push-out used the whole max_depenetration_per_tick budget and the loop stopped.
	int64_t get_push_budget_stops() const;
	/// Push-outs and guard events (since create): every sweep that set EV_DEPENETRATED.
	int64_t get_depenetrated_count() const;
	/// Wall-top guard events (since create), the subset of get_depenetrated_count() with the guard cause.
	int64_t get_depen_guard_count() const;
	/// Sweeps (since create) that touched or blocked on a face with |n_h| < WALL_NORMAL_MIN; each also sets EV_WALL_FACE_UNUSABLE.
	int64_t get_unusable_face_count() const;
	/// True when the last tick had a wall contact (blocking hit, touch or resting contact; not a guard event).
	bool has_wall_contact() const;
	/// Unit wall normal on the up plane of the FIRST contact of the last tick (zero without one).
	Vector3 get_wall_contact_normal() const;
	/// Wall attribute of the first contact of the last tick, passed through as the query reported it. WALL_ATTR_NONE (-1) means no
	/// usable shape index (the blocked-cast fallback also reports a synthetic normal, minus the motion direction). Story 013 does
	/// not look the attribute up, so it needs no default here and the slide treats such a normal like any other (it removes the
	/// whole into-wall motion: the kart is blocked). STORY 014 OWNS the substitution: it maps -1 to the default WallAttr entry
	/// before reading scrape drag or bounce, and treats the normal as unreliable for the response.
	int64_t get_wall_contact_attr() const;
	/// Speed (m/s, >= 0) of the velocity into the wall before the first contact removed it (story 014's response reads it).
	double get_wall_first_into() const;
	/// Last stepped tick (-1 before the first step).
	int64_t get_tick() const;
	/// GDScript: `snapshot_row() -> PackedFloat32Array`. The write_row() row as an array. Allocates: tests only.
	PackedFloat32Array snapshot_row() const;

	KartBody() = default;

protected:
	/// Binds the factory, the methods and the constants.
	static void _bind_methods();

private:
	/// Loop state of one run_wall_phase: the remaining motion, the push-out budget left this tick and whether the next sweep
	/// must run even when no motion is left (the first sweep and the retry after a push-out).
	struct WallLoop {
		Vector3 motion;
		double push_left = 0.0;
		bool must_sweep = true;
		/// Offset of the sweep start from the real sphere centre: a resting contact moves the start clear of its wall so the
		/// cast is no longer blind (ADR-0002 probe F) and a second wall ahead is found. The kart itself is never moved by it.
		Vector3 nudge;
	};
	/// What the slide helpers need to know about the sweep's hit: its unit horizontal normal, whether that normal is usable
	/// (|n_h| >= WALL_NORMAL_MIN), and how far a moving wall moves this tick.
	struct WallContact {
		const WallHit *hit = nullptr;
		Vector3 n_h;
		double n_flat_len = 0.0;
		bool usable = false;
		Vector3 wall_shift;
	};
	/// Removes from `r_loop.motion` its into-wall part relative to the moving wall (the slide of a blocking hit and of a push-out retry).
	static void remove_into_wall(WallLoop &r_loop, const WallContact &p_c);
	/// Sets EV_WALL_FACE_UNUSABLE and counts the face (a sweep touched or blocked on a face with |n_h| < WALL_NORMAL_MIN).
	void note_unusable_face();
	/// started_inside with depth <= wall_skin: a resting contact. The motion loses its into-wall part; the sweep start is moved
	/// RESTING_CLEARANCE_SKINS x wall_skin clear of the wall (WallLoop::nudge) and the loop sweeps the rest, so a second wall ahead
	/// is found. Returns true when the loop ends (a face with no usable normal, or no motion left), false to sweep again.
	bool resolve_resting(WallLoop &r_loop, const WallContact &p_c, double p_depth);
	/// Wall-top guard: no push, no response; sets EV_DEPENETRATED | EV_DEPEN_GUARD and takes the motion whole. Always ends the loop.
	void resolve_guard(WallLoop &r_loop);
	/// Push-out of `p_depth` m inside what is left of the per-tick budget. Returns true when the budget is spent (loop ends, motion dropped).
	bool push_out(WallLoop &r_loop, const WallContact &p_c, double p_depth);
	/// A swept hit (touch or blocking). Returns true when the loop ends, false to sweep the remaining motion.
	bool resolve_swept(WallLoop &r_loop, const WallContact &p_c);
	/// Blocking hit: advance to the contact less wall_skin, then slide the remainder along the wall. Returns true when the loop ends.
	bool slide_blocked(WallLoop &r_loop, const WallContact &p_c);
	/// Zeroes the wall-phase read seams (sweep count and first-contact record) at the start of a tick's wall phase.
	void reset_wall_state();
	/// Fills `r_c` from a sweep hit: the unit horizontal normal on the up plane, its length, whether it is usable and the moving-wall shift.
	void classify_hit(const WallHit &p_hit, double p_dt, WallContact &r_c) const;
	/// A sweep that started inside a wall (the cast from `p_from` was blind): resting contact, wall-top guard or push-out by depth.
	/// Returns true when the loop ends.
	bool resolve_overlap(WallLoop &r_loop, const WallContact &p_c, const Vector3 &p_from);
	/// Step 4 (ADR-0003 sections 5 and 6): moves `position` by `p_motion` through the wall slide loop (at most slide_max_sweeps
	/// sweeps, started_inside handled inside it). Every CollisionQuery call is timed into `collision_usec`.
	void run_wall_phase(CollisionQuery &p_query, const Vector3 &p_motion, double p_dt, double p_t);
	/// Removes from the velocity its component into the wall (unit horizontal normal `p_n`, collider velocity `p_wall_velocity`)
	/// and records the first contact of the tick (normal, attribute, into-wall speed).
	void note_wall_contact(const Vector3 &p_n, int64_t p_attr, const Vector3 &p_wall_velocity);
	/// Casts the ground rays from the pose `p_pose` into the scratch arrays. Returns the hit count.
	int cast_rays(CollisionQuery &p_query, const Basis &p_pose, double p_t);

	bool built = false;
	dogworks::kart::VehicleParams vehicle;
	dogworks::kart::KartConfigParams config;
	Ref<QueryCursor> cursor;
	Ref<GroundHit> hits[dogworks::kart::MAX_RAYS];
	Ref<WallHit> wall_hit;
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
	int wall_sweeps = 0;
	int64_t wall_cap_hits = 0;
	int64_t push_budget_stops = 0;
	int64_t depenetrated_count = 0;
	int64_t depen_guard_count = 0;
	int64_t unusable_face_count = 0;
	bool wall_contact = false;
	Vector3 wall_contact_normal;
	int64_t wall_contact_attr = dogworks::WALL_ATTR_NONE;
	double wall_first_into = 0.0;
	/// Microseconds in CollisionQuery calls since the last `take_collision_usec()` (the story 012 stage stamp).
	double collision_usec = 0.0;
	/// CollisionQuery calls in the current step (rays plus sweeps).
	int64_t collision_calls = 0;
};

} // namespace godot
