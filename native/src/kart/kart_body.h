#pragma once
/// KartBody: the native kart body (core-rebuild stories 010, 013, 014; ADR-0003 sections 2, 4 and 5, ADR-0007).
/// Per tick it integrates the heading and speed (slope gravity, grip lerp with the wall-slide clamp), moves the kart
/// through the wall slide loop (story 013) with the wall response on the first real contact (story 014: impact or
/// scrape on `speed`, rebound on `velocity`, turnback on the heading; GDD 3.1.5, 4.4 to 4.8), casts 2 to 4 ground rays
/// through the native CollisionQuery, runs one damped ride spring along up, and smooths up toward the ground normal
/// (then rebuilds the Basis from up and heading). Story 015: takeoff (no ray hit, or the gap above air_takeoff_gap), the hop
/// as an explicit takeoff (hop_speed > 0), ballistic air under the body's gravity vector, and the landing (gap <= 0: snap,
/// impact, along-up removal, speed) with EV_LANDED and its payload. Story 021 (ADR-0003 sections 6 and 9, GDD 3.1.6, 3.1.7 and
/// 3.1.12): a kart grounded on a mover is carried by the mover's pose delta (position inside the swept motion; heading, velocity
/// and the feed-forward contact point turned by it), the support velocity is folded into `velocity` once at takeoff and its
/// up-plane part taken out at a landing, and a mover moving into the kart shoves it through `knock` (capped at bump_knock_max,
/// added to the motion, decayed at step 8). Kart-vs-kart contact: story 022 (pending_push, take_bump); story 023 adds the
/// max-merge pair memory, received bumps (`apply_bump`, dropped before `last_teleport_tick`) and FROZEN mode (`set_frozen`).
///
/// CALLER CONTRACT (story 012 and RaceSim): (1) `events` accumulates: RaceSim calls `clear_events()` once per tick, before
/// `step` (after the end-of-tick snapshot, ADR-0003 section 4 step 12); the landing payload clears with it. (2) The guards in
/// `step_intent` are preconditions that RaceSim validates once at setup; they never fire in a correct run.

#include "collision/collision_constants.h"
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

#include <array>
#include <cstdint>
#include <vector>

namespace dogworks {
namespace kart {

/// Event bits kept in the body (ADR-0003 section 8 table). Bits 0 to 6 are the wire bits.
/// Wire bit 0: the kart left the ground this tick (no ray hit, the gap above air_takeoff_gap, or a hop).
constexpr int64_t EV_TOOK_OFF = 1 << 0;
/// Wire bit 1: the kart landed this tick. Payload: get_land_airtime(), get_land_impact(), get_land_hop_airborne() (the
/// snapshot row has no slots for them).
constexpr int64_t EV_LANDED = 1 << 1;
/// Wire bit 2: the tick's wall response was a scrape (a soft wall hit, a touch included). Payload: get_wall_angle().
constexpr int64_t EV_WALL_TOUCH = 1 << 2;
/// Wire bit 3: the tick's wall response was an impact (angle >= wall_impact_threshold_angle, cooldown clear; a hard wall hit).
/// Exclusive with EV_WALL_TOUCH within one tick. Payload: get_wall_angle().
constexpr int64_t EV_WALL_IMPACT = 1 << 3;
/// Wire bit 4 (ADR-0003 section 8): a bump's speed loss ran this tick (a local contact or a received bump; the same gate as
/// SNAP_FLAG_BUMPED, which it duplicates). RaceSim ORs it into the published row (story 023); the body's own bits never hold it.
constexpr int64_t EV_BUMPED = 1 << 4;
constexpr int64_t EV_TELEPORTED = 1 << 5;
/// Wire bit 6: the takeoff of this tick was a hop (ADR-0003 section 3, GDD P9); mirrors hop_airborne.
constexpr int64_t EV_HOP_AIRBORNE = 1 << 6;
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
/// Speed (m/s) below which the wall incidence angle divides by this instead (GDD 4.4 `max(|v|, eps)`; a numeric guard).
constexpr double WALL_ANGLE_SPEED_EPSILON = 1e-4;
/// Degrees within which an incidence angle counts as equal to wall_impact_threshold_angle, so a float32 velocity aimed at
/// exactly the threshold is an impact (`>=`, GDD P5). A numeric guard: float32 vectors carry about 1e-5 degrees of error.
constexpr double WALL_ANGLE_SNAP_DEG = 1e-4;
/// A wall timer (wall_cooldown, wall_slide_time) at or below this after aging is 0, so 30 ticks of 1/60 s clear a 0.5 s
/// cooldown exactly (a numeric guard against the accumulated rounding of dt, not tuning).
constexpr double WALL_TIMER_EPSILON = 1e-9;
/// Floats per row of the wall attribute table (`set_wall_attrs`): id, scrape_drag_mult, bounce_mult (WallAttrSet.pack_native()).
constexpr int WALL_ATTR_ROW_STRIDE = 3;
/// The range of the effective rebound factor k = 1 + (bump_knockback - 1) x bounce_mult (Track Collision GDD 4.3, open decision
/// C5 option B, owner 2026-12-03): k is clamped to [REBOUND_FACTOR_MIN, REBOUND_FACTOR_MAX]. Below 1 the kart would keep
/// moving into the wall; above 2 it would leave the wall faster than it hit it. A rule of the design (the GDD's k range), not tuning.
constexpr double REBOUND_FACTOR_MIN = 1.0;
constexpr double REBOUND_FACTOR_MAX = 2.0;
/// scrape_drag_mult at or above which a wall attribute row is refused (Track Collision GDD 4.2, E-24 and section 7: safe range
/// [0, 75), owner 2026-12-03: refuse at load). The scrape factor 1 - wall_friction_drag x m_angle x scrape_drag_mult x SIM_DT
/// is <= 0 from 1 / (0.8 x 1 x 1/60) = 75 with the shipped wall_friction_drag. The table check knows no vehicle, so it uses
/// the GDD's stated bound; `set_wall_attrs` also checks the body's own vehicle exactly (`scrape_factor_problem`). The GDD
/// rule as a number, not tuning: WallAttrSet.SCRAPE_DRAG_MULT_LIMIT holds the same value (a test pins both).
constexpr double WALL_SCRAPE_DRAG_MULT_LIMIT = 75.0;
/// Gap (m) above the contact plane at or below which an airborne kart lands (ADR-0003 section 5: "the gap reaches 0 or less").
/// A touchdown that is exact in real arithmetic must land on that tick: float32 positions leave about 1.5e-8 m in the AC-11
/// flight, which would delay the landing by a tick and add one tick of gravity to the impact. 0.1 mm, below anything visible;
/// a numeric guard, not tuning.
constexpr double LANDING_GAP_EPSILON = 1e-4;
/// Smallest up component (dot of the contact normal with up) of an overlap with the carried support that counts as its top
/// (flat or tilted) rather than its side (story 021 revise F1/F2). A numeric guard (about 72 degrees from up), not tuning.
constexpr double SUPPORT_TOP_MIN_UP_DOT = 0.3;
/// |det| at or below which a mover basis counts as singular in the carry's inverse (the delta is then the identity;
/// a mover rotation has det 1). A numeric guard, not tuning.
constexpr double POSE_DET_EPSILON = 1e-12;
/// Knock length (m/s) below which the decayed knock snaps to exactly zero at step 8 (owner decision 2026-12-04, story 021
/// follow-up): float32 decay alone stalls at the smallest subnormal and never reaches zero. 1 mm/s moves the kart about
/// 0.017 mm a tick, below anything visible. A numeric guard, not a tuning value.
constexpr double KNOCK_SNAP_SPEED = 1e-3;
/// Bump cooldown remainder (s) at or below which the timer snaps to zero when it ages (story 022): 18 x (1/60) taken from 0.3 s
/// leaves a float remainder, and the cooldown must clear on the 18th tick. A numeric guard, not a tuning value.
constexpr double BUMP_TIMER_EPSILON = 1e-9;
/// Slots the bump pair memory holds (story 023, GDD 4.16: one entry per other kart). static_asserts: equal to CONTACT_MAX_KARTS
/// in kart_contact_solver.cpp, and at least rl::MAX_SLOTS in race_sim.cpp.
constexpr int BUMP_PAIR_SLOTS = 32;
/// A received KNOCK whose impulse is longer than this many times the victim's bump_knock_max is refused by
/// RaceSim::apply_events (story 023 revise, LP1): a hostile or corrupt row could otherwise overflow the max-merge maths. A real
/// bump is closing x share x (1 + restitution), at most about 2 x 2 x top speed, far below 100 x bump_knock_max; the knock it
/// adds is still capped at bump_knock_max. A sanity bound, not a tuning value.
constexpr double BUMP_EVENT_IMPULSE_LIMIT_MULT = 100.0;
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
	/// GDScript: `KartBody.validate_wall_attrs(table: PackedFloat64Array) -> String`. "" when `table` (WallAttrSet.pack_native():
	/// WALL_ATTR_ROW_STRIDE floats per attribute, id then scrape_drag_mult then bounce_mult) is usable: a whole number of rows,
	/// every id a whole number in 0..255 and not repeated, both multipliers finite and >= 0, and scrape_drag_mult below
	/// WALL_SCRAPE_DRAG_MULT_LIMIT (Track Collision E-24). Otherwise the first problem. Load time only (allocates a String on a problem).
	static String validate_wall_attrs(const PackedFloat64Array &p_table);
	/// "" when every row of the table `p_table` (already accepted by `validate_wall_attrs`) keeps the GDD 4.2 scrape factor of
	/// the vehicle `p_vehicle` above 0, otherwise the first row's problem (Track Collision E-24 per vehicle: wall_friction_drag x
	/// max(1, wall_scrape_friction_mult) x scrape_drag_mult >= SIM_HZ). Not bound. The check `set_wall_attrs` runs on its own
	/// vehicle; `RaceSim` runs it per slot while it validates its setup, so `RaceSim.create` refuses before it builds anything
	/// (TD-020). Load time only (allocates a String on a problem).
	static String scrape_factor_problem_for(const dogworks::kart::VehicleParams &p_vehicle, const PackedFloat64Array &p_table);
	/// GDScript: `set_wall_attrs(table: PackedFloat64Array) -> void`. Load time only (call after `create()`, before the first step).
	/// Replaces the wall attribute table the wall response reads by the hit's `wall_attr` (ADR-0002): every id starts at the
	/// identity (scrape drag 1, bounce 1, the WallAttr defaults) and the rows of `table` overwrite theirs. A body that is never
	/// given a table treats every wall as the identity. Refuses (table unchanged) on an unbuilt body, a table that
	/// `validate_wall_attrs` rejects, or a row whose scrape_drag_mult makes this body's scrape factor <= 0 (E-24 computed from
	/// the body's own vehicle: wall_friction_drag x max(1, wall_scrape_friction_mult) x scrape_drag_mult >= SIM_HZ).
	/// Writes into storage sized at `create()`; it never grows.
	void set_wall_attrs(const PackedFloat64Array &p_table);
	/// GDScript: `step(intent_row: PackedFloat64Array, query: CollisionQuery, t: float) -> void`. One tick at SIM_DT.
	/// `intent_row` holds INTENT_ROW_STRIDE doubles in KartIntent order; `t` is the tick time passed to the query.
	/// Refuses (state untouched) on an unbuilt body, a wrong row size, a non-finite value or an unbuilt query.
	void step(const PackedFloat64Array &p_intent_row, const Ref<CollisionQuery> &p_query, double p_t);
	/// Native entry used by RaceSim (story 012): the same step with a ready KartIntent. Not bound.
	void step_intent(const dogworks::kart::KartIntent &p_intent, const Ref<CollisionQuery> &p_query, double p_t);
	/// Writes this body's snapshot row (race_layout.h SNAP_*: pose, velocity, speed, flags, tick) into `p_row`.
	/// `p_row` holds SNAP_STRIDE floats; knock and drive state are written as 0; SNAP_SURFACE holds `get_surface_id()` and SNAP_EVENTS
	/// the event bits as floats (exact below 2^24). SNAP_GROUNDED and SNAP_HOP_AIRBORNE hold `is_grounded()` and `is_hop_airborne()`
	/// as 1.0 / 0.0; SNAP_SINKING and the drive fields (SNAP_DRIFT_STATE to SNAP_THROTTLE) are written as 0 (TD-024: RaceSim owns
	/// them). Not bound. Allocation-free.
	void write_row(float *p_row) const;

	// ---- Kart-vs-kart contact (story 022; ADR-0003 section 7). Not bound: KartContactSolver and RaceSim call them. Per tick. ----

	/// The vehicle values the contact solver reads (bump_*).
	const dogworks::kart::VehicleParams &vehicle_params() const { return vehicle; }
	/// The global config values (broadphase_margin, bot_push_mult) RaceSim gives the contact solver at create().
	const dogworks::kart::KartConfigParams &config_params() const { return config; }
	/// Pre-contact pose for the solver: position, up and heading (minus basis z) after the body step.
	Vector3 contact_position() const { return position; }
	Vector3 contact_up() const { return up; }
	Vector3 contact_heading() const { return -basis.get_column(2); }
	/// Knock and speed for RaceSim's per-tick path (no built guard: RaceSim only holds built bodies).
	Vector3 contact_knock() const { return knock; }
	double contact_speed() const { return speed; }
	/// Total world velocity for the closing speed (GDD 3.1.11, 4.14): velocity + knock, plus support_velocity while grounded
	/// (velocity is then relative to the support; story 021 carry-over, owner 2026-12-04). support_velocity is zero on static ground.
	Vector3 contact_velocity() const;
	/// Adds a separation share to `pending_push` (GDD 4.15): swept with the next tick's motion, never written to position.
	void add_pending_push(const Vector3 &p_push);
	/// A bump (GDD 3.1.7, 4.14; frozen _take_bump): adds `p_knock` to knock (capped at bump_knock_max) and, when the bump
	/// cooldown is clear, applies speed *= 1 - bump_speed_loss x `p_strength` and restarts the cooldown. True when the speed loss ran
	/// (the `bumped` bit).
	/// Story 023: the knock goes through the max-merge per other slot `p_from` (GDD 4.16; ADR-0003 section 7, the frozen
	/// `_take_bump`): with m = |p_knock| and already = the pair memory of `p_from`, only when m > already is
	/// p_knock x (m - already) / m added (then capped), the memory set to m and its timer to bump_cooldown. A `p_from` outside
	/// 0..BUMP_PAIR_SLOTS-1 adds no knock. The speed loss is gated by the bump cooldown alone, as before. With bump_cooldown 0
	/// (no window) nothing is remembered. A non-finite |p_knock| changes nothing and returns false.
	bool take_bump(const Vector3 &p_knock, double p_strength, int64_t p_from);
	/// A received bump event (ADR-0003 section 8, start of tick only; story 023). Dropped (false, nothing changes) while FROZEN or
	/// when `p_tick` < `last_teleport_tick`; otherwise `take_bump`. True when the speed loss ran (the `bumped` bit). Not bound:
	/// RaceSim::apply_events calls it.
	bool apply_bump(const Vector3 &p_knock, double p_strength, int64_t p_from, int64_t p_tick);
	/// Sets `last_teleport_tick` on the caller's timeline (RaceSim: the first race tick after a `place`). Not bound.
	void set_last_teleport_tick(int64_t p_tick) { last_teleport_tick = p_tick; }
	/// True while FROZEN, for the per-tick path (no built guard: RaceSim only holds built bodies).
	bool contact_frozen() const { return frozen; }
	/// Fall & Respawn (story 051 part 2; ADR-0003 v5 section 8): FROZEN mode with a fall. Each FROZEN step then adds
	/// air_gravity x SIM_DT to the downward speed (starting at max(0, `p_fall_speed`)) and moves the position down by it, X and
	/// Z held, stopping at `p_floor_y`; a body already at or below the floor keeps its height (it is never raised). No
	/// teleport. `set_frozen(false)` ends it. Not bound: RaceSim stage 7 only.
	void start_fall(double p_fall_speed, double p_floor_y);
	/// Fall & Respawn respawn (story 051 part 2, GDD F4): speed = `p_speed`, velocity = heading x `p_speed`. Not bound.
	void set_heading_speed(double p_speed);
	/// Story 021 note (story 051 part 2): the body sat out ticks (a RaceSim hold ended); its next step carries the platform
	/// from the last pose time it evaluated instead of from p_t - SIM_DT. No effect after a place. Not bound: RaceSim only.
	void resume_carry() { carry_resume = true; }
	/// Test seam for RaceSim.debug_set_contact_state: overwrites position, velocity, speed and support_velocity between the body
	/// step and the contact stage. Never called by the production tick.
	void set_contact_state(const Vector3 &p_position, const Vector3 &p_velocity, double p_speed, const Vector3 &p_support_velocity);
	/// GDScript: `get_pending_push() -> Vector3`. Separation (m) waiting for the next step's motion (story 022); cleared by the step.
	Vector3 get_pending_push() const;
	/// GDScript: `get_bump_cooldown() -> float`. Seconds left before a bump's speed loss can run again (bump_cooldown, story 022).
	double get_bump_cooldown() const;
	/// GDScript: `get_pair_bump_mag(from_slot: int) -> float`. The largest knock magnitude (m/s) felt from `from_slot` within
	/// bump_cooldown (the max-merge memory, story 023); 0 once its timer has run out, after `place` and for a slot out of range.
	double get_pair_bump_mag(int64_t p_from) const;
	/// GDScript: `get_last_teleport_tick() -> int`. The tick of the last teleport on the caller's timeline: `place` sets it to
	/// the body's next step tick, and RaceSim to the next race tick. A received bump with an earlier pose tick is dropped.
	int64_t get_last_teleport_tick() const;
	/// GDScript: `set_frozen(frozen: bool) -> void`. FROZEN mode (ADR-0003 section 8, GDD P6): Fall and Respawn only (RaceSim
	/// exposes it to tests as `debug_set_frozen`). Setting it zeroes speed, velocity, knock and pending_push; while it is set
	/// the step runs no integration and no queries and holds those four at zero, the contact stage skips the kart and received
	/// bumps are dropped. Clearing it changes nothing else (the respawn's `place` follows).
	void set_frozen(bool p_frozen);
	/// GDScript: `is_frozen() -> bool`.
	bool is_frozen() const;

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
	/// Point velocity of the support at the contact (zero on static ground); kept while airborne (story 021).
	Vector3 get_support_velocity() const;
	/// Bump knock and mover shove on the up plane (m/s; ADR-0003 section 2). Added to the motion every tick, decayed by
	/// exp(-bump_knock_decay x dt) at step 8 and snapped to exactly zero there once its length is below KNOCK_SNAP_SPEED,
	/// length capped at bump_knock_max whenever it is added to (story 021: the mover shove).
	Vector3 get_knock() const;
	/// Displacement (m) the platform carry added to the last tick's motion (zero when the tick started off a mover). A test seam.
	Vector3 get_carry() const;
	/// The contact normal of the last tick with a hit (the up target).
	Vector3 get_ground_normal() const;
	/// Event bits since the last `clear_events()` (EV_* constants).
	int64_t get_events() const;
	/// GDScript: `clear_events() -> void`.
	void clear_events();
	/// Rays that hit last tick.
	int64_t get_ray_hit_count() const;
#ifdef DEBUG_ENABLED
	/// Story 070 (AC2; owner scope change 2026-12-13): the ground rays the last `cast_rays` cast, exactly as it cast them.
	/// Debug DLL only. `cast_rays` writes it and nothing in the simulation reads it (a write-only record: no branch, no
	/// allocation, fixed arrays). `tick` is the tick the casting step publishes (`get_tick()` right after that step); a step
	/// that casts no rays (FROZEN) leaves the record as it was, so `tick` then trails `get_tick()`.
	struct DebugRayRecord {
		int64_t tick = -1;
		int count = 0;
		Vector3 dir;
		double max_dist = 0.0;
		double t = 0.0;
		/// Per ray: the cast origin, the raw cast_ground result, the kart's own use of it (hit and a usable surface), the hit point
		/// (zero without a hit).
		Vector3 origin[dogworks::kart::MAX_RAYS];
		bool hit[dogworks::kart::MAX_RAYS] = { false, false, false, false };
		bool valid[dogworks::kart::MAX_RAYS] = { false, false, false, false };
		Vector3 point[dogworks::kart::MAX_RAYS];
		/// Per ray (ADR-0003 v7 section 5): whether the four retry casts ran (the first ray gave no usable hit), and the hit point
		/// the kart uses (the first ray's, or the highest retry's; zero when the probe has no usable hit).
		bool retried[dogworks::kart::MAX_RAYS] = { false, false, false, false };
		Vector3 used[dogworks::kart::MAX_RAYS];
	};
	/// Not bound: read by `RaceSim::debug_probe_rays` (the bound seam). Example (C++, debug DLL):
	///     const KartBody::DebugRayRecord &r = body->debug_ray_record();  // r.origin[0] is ray 0's cast origin
	const DebugRayRecord &debug_ray_record() const { return debug_rays; }
#endif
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
	/// Wall response state (story 014; ADR-0003 section 2 table). Each refuses on an unbuilt body.
	/// Seconds left of the impact cooldown: an impact needs it at 0. Set to wall_hit_cooldown by an impact; ages by dt every
	/// tick after the integration and before the wall phase.
	double get_wall_cooldown() const;
	/// Seconds left of the post-impact slide: while > 0 at the integration the grip is clamped to wall_slide_grip and the
	/// turnback keeps running. Set to wall_impact_slide_time by an impact; ages with the cooldown.
	double get_wall_slide_time() const;
	/// Turnback rate (rad/s) of the last tick: lerp(wall_turnback_min_rate, wall_turnback_max_rate, clamp(angle / wall_impact_max_angle, 0, 1)),
	/// set on a contact tick, kept while only the slide time runs, 0 on a tick with neither.
	double get_turnback_rate() const;
	/// Unit wall tangent on the up plane closest to the heading that the last turnback turned toward (zero before any).
	Vector3 get_wall_tangent() const;
	/// Incidence angle (degrees, 0 parallel, 90 head-on) of this tick's wall response; 0 on a tick without one. The payload of
	/// EV_WALL_TOUCH and EV_WALL_IMPACT (the snapshot row has no slot for it yet).
	double get_wall_angle() const;
	/// Grip rate (1/s) the last grounded integration applied: intent.grip, clamped to wall_slide_grip while the slide time runs;
	/// 0 after an airborne tick. A test seam for Kart Physics AC-5.
	double get_applied_grip() const;
	/// Last stepped tick (-1 before the first step).
	int64_t get_tick() const;
	/// Air state and landing payload (story 015; ADR-0003 sections 2 and 8). Each refuses on an unbuilt body.
	/// Seconds since the takeoff while airborne (counts every airborne integration, the landing tick included); 0 on the ground.
	double get_air_time() const;
	/// True while the flight was started by a hop (EV_HOP_AIRBORNE); false on the ground and after any other takeoff.
	bool is_hop_airborne() const;
	/// EV_LANDED payload: the air time of the flight that ended (s). Kept until clear_events() or place().
	double get_land_airtime() const;
	/// EV_LANDED payload: the into-ground speed (m/s, >= 0) relative to the support along the landing contact normal.
	double get_land_impact() const;
	/// EV_LANDED payload: hop_airborne of the flight that ended (a hop-only flight never counts as trick airtime).
	bool get_land_hop_airborne() const;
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
		/// Offset of the sweep start along up off the carried support (story 021 revise F1): RESTING_CLEARANCE_SKINS x wall_skin from
		/// the start of a carried tick, raised further by an overlap with the support's top. Unlike `nudge`, a push-out keeps it.
		Vector3 lift;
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
	/// An overlap with the carried support's top (story 021 revise F1/F2; ADR-0003 section 9: a platform cannot carry the kart
	/// through a wall): a resting contact with the kart's own platform. No push-out, no event, no counter, no response, no shove;
	/// the sweep start is lifted clear of it along up and the motion is swept again (inside the slide_max_sweeps cap).
	void lift_off_support(WallLoop &r_loop, const WallContact &p_c, const Vector3 &p_from, double p_up_dot);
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
	/// and records the first contact of the tick (normal, attribute, into-wall speed). The first contact of the tick that moves
	/// into the wall (into > 0) runs the wall response first (`respond_to_wall`); its removal is scaled by the rebound factor.
	/// `p_touch` marks a touch (fraction == 1.0), whose response is always a scrape (ADR-0003 section 5 step 4).
	void note_wall_contact(const Vector3 &p_n, int64_t p_attr, const Vector3 &p_wall_velocity, bool p_touch = false);
	/// The wall response of ADR-0003 section 5 step 3 (GDD 3.1.5, 4.4 to 4.8) for a contact with into-wall speed `p_into` > 0 and
	/// relative velocity `p_rel`: impact or scrape on `speed`, the event, the timers and the turnback rate. Returns the rebound
	/// factor 1 + (bump_knockback - 1) x bounce, clamped to [REBOUND_FACTOR_MIN, REBOUND_FACTOR_MAX] (C5), that the caller scales
	/// the removal by (1 for a touch and for a WALL_ATTR_NONE contact).
	double respond_to_wall(const Vector3 &p_n, int64_t p_attr, const Vector3 &p_rel, double p_into, bool p_touch);
	/// "" when every row of the valid `p_table` keeps this body's GDD 4.2 scrape factor above 0, otherwise the first row's problem.
	/// m_angle is at most max(1, wall_scrape_friction_mult), so the factor is <= 0 when wall_friction_drag x that x
	/// scrape_drag_mult >= SIM_HZ (the product form of x SIM_DT >= 1, exact for the shipped 0.8 x 75). Load time only.
	String scrape_factor_problem(const PackedFloat64Array &p_table) const;
	/// Turnback rate (rad/s) for the incidence angle `p_angle_deg` (GDD 4.8).
	double turnback_rate_for(double p_angle_deg) const;
	/// Ages wall_cooldown and wall_slide_time by `p_dt` (to 0 at or below WALL_TIMER_EPSILON).
	void age_wall_timers(double p_dt);
	/// Turnback (ADR-0003 section 5 step 3): after the wall phase, turns `r_heading` about `p_up` toward the wall tangent by at most
	/// turnback_rate x dt while touching a wall or while the slide time runs, with speed > 0. Returns true when it turned.
	bool apply_turnback(const Vector3 &p_up, double p_dt, Vector3 &r_heading);
	/// The contact of the tick's valid ground hits (ADR-0003 section 5): mean hit point, contact normal, gap above the plane along
	/// up, majority surface, support (the hit nearest the centre of mass) and the mask of the rays that hit.
	struct GroundContact {
		Vector3 mean_point;
		Vector3 normal;
		double gap = 0.0;
		int64_t surface = 0;
		int64_t support = 0;
		Vector3 support_velocity;
		int mask = 0;
	};
	/// Measures the contact of the valid hits into `r_c`. Needs at least one valid hit. Changes no state.
	void measure_contact(GroundContact &r_c) const;
	/// Takes the contact as the ground state: ground normal, surface id, support id and support velocity.
	void commit_contact(const GroundContact &p_c);
	/// Step 6 grounded: the damped ride spring along up with the feed-forward, clamped to [0, ride_max_gap].
	void ride_spring(const GroundContact &p_c, double p_dt);
	/// Takeoff (ADR-0003 section 5): airborne, air time 0, EV_TOOK_OFF, the spring rate folded into the velocity along up, and
	/// `leave_support` (the carried mover's velocity, once).
	void take_off(CollisionQuery &p_query, double p_t);
	/// The hop (ADR-0003 section 3): ride_velocity = hop_speed, the spring move without the ceiling clamp, then take_off() with
	/// hop_airborne and EV_HOP_AIRBORNE.
	void hop_take_off(const GroundContact &p_c, double p_dt, CollisionQuery &p_query, double p_t);
	/// Leaving the carried mover (GDD E-18, ADR-0003 section 9; story 021 revise F3): on a tick that started carried, folds the
	/// mover's point velocity at `position` (mover_point_velocity(carried_id, t, position), exact for a turning mover) into
	/// `velocity` once per tick. Called at a takeoff and when the grounded support switches away from the carried mover.
	void leave_support(CollisionQuery &p_query, double p_t);
	/// Landing (ADR-0003 section 5): snap to the plane, impact, along-up removal, EV_LANDED with its payload. The caller has
	/// committed the contact and takes `speed` after the basis rebuild.
	void land(const GroundContact &p_c);
	/// Casts the ground rays from the pose `p_pose` into the scratch arrays. Returns the hit count.
	int cast_rays(CollisionQuery &p_query, const Basis &p_pose, double p_t);
	/// Retry casts after a ground-ray miss (ADR-0003 v7 section 5 "Retry on a miss").
	static constexpr int GROUND_RETRY_CASTS = 4;
	/// Casts ray `p_ray` again from `p_origin` plus each of the GROUND_RETRY_CASTS `p_offsets` (body +right, -right, +forward,
	/// -forward times ground_ray_retry_offset_m, in that order) along `p_dir`, `p_max_dist` long at pose time `p_t`, and leaves
	/// the highest usable hit along up in `hits[p_ray]`; a tie keeps the earlier offset. Returns whether any retry gave a usable
	/// hit (false leaves the probe without contact, as before v7). Per tick: no allocation, no state but `hits` and `retry_hit`.
	/// Example (inside cast_rays): `hit_valid[i] = retry_ground_ray(p_query, i, origin, dir, max_dist, p_t, retry_offsets);`
	bool retry_ground_ray(CollisionQuery &p_query, int p_ray, const Vector3 &p_origin, const Vector3 &p_dir, double p_max_dist, double p_t, const Vector3 *p_offsets);
	/// Platform carry (story 021; ADR-0003 section 9, GDD 3.1.12). Called at the start of a step of a kart grounded on a mover
	/// (support_id != 0): with D = mover_pose(support, t) x mover_pose(support, t - SIM_DT)^-1, evaluated in double, it stores
	/// D x position - position in `carry` (the caller adds it to the swept motion), and turns `r_heading`, `last_heading`,
	/// `velocity` and the feed-forward's previous contact point by D (the contact point is a point on the platform, so the
	/// ride spring reads the plane's motion relative to the carried kart). Precondition: `support_id` is a mover of `p_query`
	/// (it came from that query's ground hit).
	void carry_on_platform(CollisionQuery &p_query, double p_t, double p_from_t, Vector3 &r_heading);
	/// The tick's heading in double (step 3.1, the turnback, step 7). Defined in kart_body.cpp next to its double maths.
	struct StepHeading;
	/// The step phases of `step_intent` (TD-021), called once per tick in this order. Per tick: no allocation, no print.
	/// FROZEN step (ADR-0003 section 8, story 023): speed, velocity, knock and pending_push held at zero, no integration and
	/// no queries; a fall (story 051 part 2, F3) moves down at fall_speed to fall_floor_y. The tick still counts.
	/// Example (inside step_intent): `if (frozen) { step_frozen(dt); return; }`
	void step_frozen(double p_dt);
	/// Step 3.4 carry first (story 021, ADR-0003 section 9): clears `carry`, takes the carried support and the carry window
	/// (p_t - SIM_DT, or the last evaluated pose time after a release) and runs `carry_on_platform` on a mover from t >= SIM_DT.
	/// Returns the start heading, turned by the mover. Example: `const Vector3 start_heading = begin_carry(query, p_t);`
	Vector3 begin_carry(CollisionQuery &p_query, double p_t);
	/// Step 3.1: turns `p_start_heading` about up by p_yaw_rate x p_dt in double, projected on the up plane; stores the double
	/// heading in `r_heading`, sets `last_heading` and returns the float heading.
	/// Example: `const Vector3 heading = turn_heading(start_heading, p_intent.yaw_rate, dt, heading_d);`
	Vector3 turn_heading(const Vector3 &p_start_heading, double p_yaw_rate, double p_dt, StepHeading &r_heading);
	/// The kart pose for `p_heading` on the current `up`: Basis(up x -heading, up, -heading). Example: `basis = pose_for(h);`
	Basis pose_for(const Vector3 &p_heading) const;
	/// Steps 3.2 and 3.3: grounded, speed from the intent plus slope gravity and the velocity blended toward heading x speed at
	/// the grip (clamped to wall_slide_grip while the slide runs), along-up part removed; airborne, gravity and air time.
	/// Example: `integrate(p_intent, heading, dt);`
	void integrate(const dogworks::kart::KartIntent &p_intent, const Vector3 &p_heading, double p_dt);
	/// Step 8 bump timers, aged with the wall timers: bump_timer (story 022; snapped to 0 at BUMP_TIMER_EPSILON, the float
	/// remainder of 18 x 1/60) and the max-merge pair memory (story 023, GDD 4.16; an entry that runs out is cleared).
	/// Example: `age_wall_timers(dt); age_bump_timers(dt);`
	void age_bump_timers(double p_dt);
	/// Step 3.4: the proposed motion (velocity + knock) x dt + pending_push + carry. Knock and carry are added only when present
	/// (a run without them computes what it did before, signed zeros included); pending_push (story 022) is consumed here.
	/// Example: `run_wall_phase(query, propose_motion(dt), dt, p_t);`
	Vector3 propose_motion(double p_dt);
	/// Turnback (ADR-0003 section 5 step 3, GDD P2) after the wall phase: when `apply_turnback` turns `p_heading`, the turned
	/// heading replaces `r_heading`, `last_heading` and `r_pose` (the rays use the turned pose).
	/// Example: `turn_back(heading, dt, heading_d, pose);`
	void turn_back(const Vector3 &p_heading, double p_dt, StepHeading &r_heading, Basis &r_pose);
	/// Step 6 grounded: the takeoff by gap, else the hop when pressed and hop_speed > 0 (ADR-0003 section 3, GDD P9), else the
	/// ride spring. A takeoff by gap wins over a hop pressed on the same tick.
	/// Example: `ride_or_take_off(contact, p_hop, p_query, p_dt, p_t);`
	void ride_or_take_off(const GroundContact &p_c, bool p_hop, CollisionQuery &p_query, double p_dt, double p_t);
	/// Step 5 with hits: measures the contact; grounded, commits it (target up = ground normal), folds a support switch away
	/// from the carried mover (story 021 F3) and runs step 6; airborne with gap <= LANDING_GAP_EPSILON, commits and lands.
	/// Returns true on a landing. Example: `landed_now = contact_phase(p_hop, p_query, p_dt, p_t, r_target_up);`
	bool contact_phase(bool p_hop, CollisionQuery &p_query, double p_dt, double p_t, Vector3 &r_target_up);
	/// Steps 5 and 6: the target up starts at up with up_smoothing, the ground rays are cast from `p_pose` (airborne too),
	/// `contact_phase` runs on hits, a grounded kart without hits takes off (GDD E-13); airborne, the target is -gravity (up
	/// without gravity) at air_up_smoothing. Returns true on a landing.
	/// Example: `const bool landed_now = ground_phase(p_intent.hop, query, pose, dt, p_t, target_up, up_rate);`
	bool ground_phase(bool p_hop, CollisionQuery &p_query, const Basis &p_pose, double p_dt, double p_t, Vector3 &r_target_up, double &r_up_rate);
	/// Step 7: up eases toward `p_target_up` by 1 - exp(-rate x dt) (antiparallel guard in smooth_rotation), carrying the double
	/// heading; the basis is rebuilt and the published (flattened) heading returned.
	/// Example: `const Vector3 flat_heading = smooth_pose(target_up, up_rate, heading_d, dt);`
	Vector3 smooth_pose(const Vector3 &p_target_up, double p_up_rate, const StepHeading &p_heading, double p_dt);
	/// Step 8 knock decay (GDD 4.13): knock x exp(-bump_knock_decay x dt), snapped to exactly zero below KNOCK_SNAP_SPEED.
	/// Example: `decay_knock(dt);`
	void decay_knock(double p_dt);
	/// Adds `p_shove` to `knock` and caps its length at bump_knock_max (GDD 3.1.7, 4.13).
	void add_knock(const Vector3 &p_shove);
	/// The velocity in the frame walls and karts see (story 022 review LP6): while grounded, `velocity` is relative to the support,
	/// so the support's point velocity is added (zero on static ground). One definition for the wall response and the contact
	/// closing speed; during the wall phase `grounded` and the support are still the ones the tick started on.
	Vector3 frame_velocity() const { return grounded ? velocity + support_velocity : velocity; }

	bool built = false;
	dogworks::kart::VehicleParams vehicle;
	dogworks::kart::KartConfigParams config;
	Ref<QueryCursor> cursor;
	Ref<GroundHit> hits[dogworks::kart::MAX_RAYS];
	/// Story 070 (ADR-0003 v7 section 5): the scratch hit of the retry casts after a ground-ray miss. Built with `hits`; a retry
	/// that is the best so far swaps it with the probe's hit (Ref copies, no allocation per tick).
	Ref<GroundHit> retry_hit;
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
	/// Bump knock and mover shove (story 021), on the up plane.
	Vector3 knock;
	/// Platform carry displacement of the current tick (zero off a mover).
	Vector3 carry;
	/// Kart-vs-kart separation (story 022) swept with the next tick's motion, then cleared. Never written to position.
	/// Not capped (owner 2026-12-04, story 022 review O3): it goes through the wall slide loop, so it cannot pass a wall, and
	/// one tick's overlaps bound it.
	Vector3 pending_push;
	/// Seconds left of bump_cooldown (story 022): the speed loss and the bumped bit wait for it to reach 0.
	double bump_timer = 0.0;
	/// Max-merge pair memory (story 023, GDD 4.16): per other slot, the largest knock magnitude felt from it and the seconds left
	/// of its bump_cooldown window. Aged in `age_bump_timers` with bump_timer; an entry whose timer runs out is cleared to 0. `place`
	/// clears all of them.
	std::array<double, dogworks::kart::BUMP_PAIR_SLOTS> pair_bump_mag{};
	std::array<double, dogworks::kart::BUMP_PAIR_SLOTS> pair_bump_timer{};
	/// Tick of the last teleport (ADR-0003 section 8): received bumps with an earlier pose tick are dropped. -1 before any place.
	int64_t last_teleport_tick = -1;
	/// FROZEN mode (ADR-0003 section 8, GDD P6), set by `set_frozen` only.
	bool frozen = false;
	/// FROZEN with a fall (start_fall): the downward speed (m/s) and the floor height (m).
	bool falling = false;
	double fall_speed = 0.0;
	double fall_floor_y = 0.0;
	/// Story 021 note (story 051 part 2): the pose time of the last non-FROZEN step; -1 after place or before any step.
	double carry_from_t = -1.0;
	/// The next step carries from carry_from_t (set by resume_carry and by set_frozen(false); cleared by that step and place).
	bool carry_resume = false;
	/// Mover the current tick started grounded on (0 when it started airborne or on static ground); set at the start of the step.
	int64_t carried_id = 0;
	/// The carried mover's velocity has been folded into `velocity` this tick (leave_support runs once per tick).
	bool left_carried = false;
	Vector3 prev_contact_point;
	bool has_prev_contact = false;
	/// Bit i set when ray i hit last tick (the feed-forward compares the same ray set only).
	int prev_hit_mask = 0;
	double speed = 0.0;
	double ride_offset = 0.0;
	double ride_velocity = 0.0;
	double air_time = 0.0;
	/// This flight was started by a hop alone (ADR-0003 section 2); never counts as trick airtime.
	bool hop_airborne = false;
	/// EV_LANDED payload (ADR-0003 section 8), cleared with the event bits.
	double land_airtime = 0.0;
	double land_impact = 0.0;
	bool land_hop_airborne = false;
	bool grounded = true;
	int64_t surface_id = 0;
	int64_t support_id = 0;
	int64_t events = 0;
	int64_t tick = -1;
	int ray_hits = 0;
#ifdef DEBUG_ENABLED
	/// Story 070: the write-only record of the last cast_rays (debug DLL only; see DebugRayRecord).
	DebugRayRecord debug_rays;
#endif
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
	/// Wall response state (story 014). Timers in seconds, the rate in rad/s, the angle in degrees.
	double wall_cooldown = 0.0;
	double wall_slide_time = 0.0;
	double turnback_rate = 0.0;
	Vector3 wall_tangent;
	double wall_angle = 0.0;
	double applied_grip = 0.0;
	/// Horizontal wall normal the turnback turns along (kept while only the slide time runs; zero before any contact).
	Vector3 turn_normal;
	/// Per-tick flags: the response ran; a contact with a usable attribute was touched (and its normal).
	bool response_done = false;
	bool turn_touch = false;
	bool turn_from_response = false;
	Vector3 touch_normal;
	/// Scrape drag and bounce multipliers by wall attribute id (0..MAX_ID), sized at create(), identity until set_wall_attrs().
	std::vector<double> wall_scrape_mult;
	std::vector<double> wall_bounce_mult;
	/// Microseconds in CollisionQuery calls since the last `take_collision_usec()` (the story 012 stage stamp).
	double collision_usec = 0.0;
	/// CollisionQuery calls in the current step (rays plus sweeps).
	int64_t collision_calls = 0;
};

} // namespace godot
