#include "kart/kart_body.h"

#include "collision/collision_constants.h"
#include "core/dogworks_core.h"
#include "core/stage_clock.h"
#include "race/race_layout.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/error_macros.hpp>
#include <godot_cpp/core/math.hpp>
#include <godot_cpp/core/math_defs.hpp>
#include <godot_cpp/variant/variant.hpp>

#include <algorithm>
#include <cmath>

using namespace godot;
namespace dk = dogworks::kart;
namespace rl = dogworks::race;

namespace {
/// Returns "" when `p_packed` has `p_key` holding a Dictionary, otherwise a message naming the key. Load time only.
String dictionary_key_problem(const Dictionary &p_packed, const char *p_key) {
	const String key = String(p_key);
	if (!p_packed.has(key)) {
		return String("KartBody packed: key '") + key + "' is missing";
	}
	const Variant value = p_packed[key];
	if (value.get_type() != Variant::DICTIONARY) {
		return String("KartBody packed: key '") + key + "' must be a Dictionary";
	}
	return String();
}
} // namespace

// The per-tick helpers and the step (tools/core_greps.sh scans this region: no allocation, no print).
// PER_TICK_BEGIN
namespace {
/// A double precision 3-vector for the up and heading maths: float32 dot products near 1 lose the small angles that
/// the settled bank test needs, so the rotations run in double and are cast back once.
struct V3d {
	double x = 0.0;
	double y = 0.0;
	double z = 0.0;
};

V3d to_d(const Vector3 &p_v) {
	return V3d{ p_v.x, p_v.y, p_v.z };
}

Vector3 to_f(const V3d &p_v) {
	return Vector3((real_t)p_v.x, (real_t)p_v.y, (real_t)p_v.z);
}

double dot_d(const V3d &p_a, const V3d &p_b) {
	return p_a.x * p_b.x + p_a.y * p_b.y + p_a.z * p_b.z;
}

V3d cross_d(const V3d &p_a, const V3d &p_b) {
	return V3d{ p_a.y * p_b.z - p_a.z * p_b.y, p_a.z * p_b.x - p_a.x * p_b.z, p_a.x * p_b.y - p_a.y * p_b.x };
}

V3d scaled_d(const V3d &p_v, double p_s) {
	return V3d{ p_v.x * p_s, p_v.y * p_s, p_v.z * p_s };
}

V3d added_d(const V3d &p_a, const V3d &p_b) {
	return V3d{ p_a.x + p_b.x, p_a.y + p_b.y, p_a.z + p_b.z };
}

double length_d(const V3d &p_v) {
	return std::sqrt(dot_d(p_v, p_v));
}

/// Unit vector of `p_v`; `p_fallback` when it is shorter than `p_min`.
V3d unit_d(const V3d &p_v, double p_min, const V3d &p_fallback) {
	const double len = length_d(p_v);
	return len < p_min ? p_fallback : scaled_d(p_v, 1.0 / len);
}

/// Rodrigues rotation of `p_v` about the unit axis `p_k` by `p_angle`.
V3d rotate_d(const V3d &p_v, const V3d &p_k, double p_angle) {
	const double c = std::cos(p_angle);
	const double s = std::sin(p_angle);
	return added_d(added_d(scaled_d(p_v, c), scaled_d(cross_d(p_k, p_v), s)), scaled_d(p_k, dot_d(p_k, p_v) * (1.0 - c)));
}

/// A 3x3 matrix in double (rows, as Basis::rows), for the platform pose delta: the carry is composed in double so 600 ticks
/// on a rotating platform keep the radius (Kart Physics AC-16) without float32 drift.
struct M3d {
	double m[3][3] = { { 1.0, 0.0, 0.0 }, { 0.0, 1.0, 0.0 }, { 0.0, 0.0, 1.0 } };
};

M3d to_m3d(const Basis &p_b) {
	M3d r;
	for (int i = 0; i < 3; i++) {
		for (int j = 0; j < 3; j++) {
			r.m[i][j] = p_b.rows[i][j];
		}
	}
	return r;
}

V3d mul_d(const M3d &p_a, const V3d &p_v) {
	return V3d{ p_a.m[0][0] * p_v.x + p_a.m[0][1] * p_v.y + p_a.m[0][2] * p_v.z,
		p_a.m[1][0] * p_v.x + p_a.m[1][1] * p_v.y + p_a.m[1][2] * p_v.z,
		p_a.m[2][0] * p_v.x + p_a.m[2][1] * p_v.y + p_a.m[2][2] * p_v.z };
}

M3d mul_m(const M3d &p_a, const M3d &p_b) {
	M3d r;
	for (int i = 0; i < 3; i++) {
		for (int j = 0; j < 3; j++) {
			r.m[i][j] = p_a.m[i][0] * p_b.m[0][j] + p_a.m[i][1] * p_b.m[1][j] + p_a.m[i][2] * p_b.m[2][j];
		}
	}
	return r;
}

/// The true inverse (not the transpose): a float32 mover basis is orthonormal only to about 1e-7, and with the true inverse the
/// per-tick deltas telescope, so their product is exactly pose(t_n) x pose(t_0)^-1 and no scale error compounds. A singular
/// matrix (|det| <= POSE_DET_EPSILON; never a mover rotation) gives the identity.
M3d inverse_m(const M3d &p_a) {
	const double(&a)[3][3] = p_a.m;
	const double c00 = a[1][1] * a[2][2] - a[1][2] * a[2][1];
	const double c01 = a[1][2] * a[2][0] - a[1][0] * a[2][2];
	const double c02 = a[1][0] * a[2][1] - a[1][1] * a[2][0];
	const double det = a[0][0] * c00 + a[0][1] * c01 + a[0][2] * c02;
	M3d r;
	if (!(std::abs(det) > dk::POSE_DET_EPSILON)) {
		return r;
	}
	const double k = 1.0 / det;
	r.m[0][0] = c00 * k;
	r.m[0][1] = (a[0][2] * a[2][1] - a[0][1] * a[2][2]) * k;
	r.m[0][2] = (a[0][1] * a[1][2] - a[0][2] * a[1][1]) * k;
	r.m[1][0] = c01 * k;
	r.m[1][1] = (a[0][0] * a[2][2] - a[0][2] * a[2][0]) * k;
	r.m[1][2] = (a[0][2] * a[1][0] - a[0][0] * a[1][2]) * k;
	r.m[2][0] = c02 * k;
	r.m[2][1] = (a[0][1] * a[2][0] - a[0][0] * a[2][1]) * k;
	r.m[2][2] = (a[0][0] * a[1][1] - a[0][1] * a[1][0]) * k;
	return r;
}

/// The rigid pose delta D of a platform between two ticks: D x p = rot x (p - from) + to.
struct PoseDelta {
	M3d rot;
	V3d from;
	V3d to;
};

V3d delta_point(const PoseDelta &p_d, const V3d &p_p) {
	return added_d(mul_d(p_d.rot, added_d(p_p, scaled_d(p_d.from, -1.0))), p_d.to);
}

/// `p_v` minus its component along the unit `p_up`, as a unit vector; `p_fallback` when the projection is shorter than HEADING_EPSILON.
V3d project_unit(const V3d &p_v, const V3d &p_up, const V3d &p_fallback) {
	const V3d flat = added_d(p_v, scaled_d(p_up, -dot_d(p_v, p_up)));
	// The fallback is projected onto the up plane too (it was a heading of an earlier up); raw only if that also degenerates.
	const V3d fallback_flat = added_d(p_fallback, scaled_d(p_up, -dot_d(p_fallback, p_up)));
	return unit_d(flat, dk::HEADING_EPSILON, unit_d(fallback_flat, dk::HEADING_EPSILON, p_fallback));
}

/// Moves unit `p_up` toward unit `p_target` by the fraction `p_alpha` of the angle between them and carries `p_heading`
/// (perpendicular to `p_up`) through the same rotation, so it stays on the new up plane. When the two are opposite
/// (dot < UP_ANTIPARALLEL_DOT) the rotation is about the heading by `p_alpha` x PI and the heading is unchanged.
void smooth_rotation(const V3d &p_up, const V3d &p_target, const V3d &p_heading, double p_alpha, V3d &r_up, V3d &r_heading) {
	const double d = std::max(-1.0, std::min(1.0, dot_d(p_up, p_target)));
	r_up = p_up;
	r_heading = p_heading;
	if (d < dk::UP_ANTIPARALLEL_DOT) {
		// The slerp axis is undefined: rotate about the heading by the same fraction of PI (ADR-0003 section 4 step 7).
		r_up = rotate_d(p_up, unit_d(p_heading, dk::UP_PARALLEL_EPSILON, V3d{ 0.0, 0.0, -1.0 }), Math::PI * p_alpha);
		return;
	}
	const V3d axis = cross_d(p_up, p_target);
	const double sin_angle = length_d(axis);
	if (sin_angle > dk::UP_PARALLEL_EPSILON) {
		// atan2 keeps the angle exact for the tiny differences of a settled kart.
		const V3d unit_axis = scaled_d(axis, 1.0 / sin_angle);
		const double angle = std::atan2(sin_angle, d) * p_alpha;
		r_up = rotate_d(p_up, unit_axis, angle);
		r_heading = rotate_d(p_heading, unit_axis, angle);
	}
}

using dogworks::now_usec;

/// RAII stamp: adds the microseconds between its construction and destruction to `r_sink`. Put one around every CollisionQuery
/// call so the collision stage of story 012 covers the ground rays and the wall sweeps alike. Allocation-free.
struct CollisionStamp {
	double &sink;
	const double start;
	/// Also counts the call in `r_calls` (one stamp per CollisionQuery call, so the count is rays plus sweeps).
	CollisionStamp(double &r_sink, int64_t &r_calls) :
			sink(r_sink), start(now_usec()) {
		r_calls++;
	}
	/// Times without counting: the platform carry's mover_pose calls are collision time but neither a ray nor a sweep.
	explicit CollisionStamp(double &r_sink) :
			sink(r_sink), start(now_usec()) {}
	~CollisionStamp() { sink += now_usec() - start; }
	CollisionStamp(const CollisionStamp &) = delete;
	CollisionStamp &operator=(const CollisionStamp &) = delete;
};

/// Votes among the first `p_n` valid ids equal to `p_ids[p_i]`.
int votes_of(const int64_t *p_ids, int p_n, int64_t p_id) {
	int votes = 0;
	for (int i = 0; i < p_n; i++) {
		votes += p_ids[i] == p_id ? 1 : 0;
	}
	return votes;
}
} // namespace

Vector3 KartBody::smooth_up(const Vector3 &p_up, const Vector3 &p_target, const Vector3 &p_heading, double p_alpha) {
	V3d out_up;
	V3d out_heading;
	smooth_rotation(to_d(p_up), to_d(p_target), to_d(p_heading), p_alpha, out_up, out_heading);
	return to_f(unit_d(out_up, dk::UP_PARALLEL_EPSILON, to_d(p_up)));
}

void KartBody::note_wall_contact(const Vector3 &p_n, int64_t p_attr, const Vector3 &p_wall_velocity, bool p_touch) {
	// Into-wall speed of the velocity relative to the wall (a mover's own velocity is not the kart's).
	// Story 022 (021 carry-over, owner 2026-12-04): while carried, `velocity` is relative to the platform, so the response reads the
	// world-frame velocity (velocity + support_velocity): a kart on a ferry hitting a quay. Off a mover it is `velocity` itself.
	const Vector3 rel = frame_velocity() - p_wall_velocity;
	const double into = -(double)rel.dot(p_n);
	if (!wall_contact) {
		wall_contact = true;
		wall_contact_normal = p_n;
		wall_contact_attr = p_attr;
		wall_first_into = into > 0.0 ? into : 0.0;
	}
	// A contact whose attribute is known counts as touching for the turnback; WALL_ATTR_NONE may carry a synthetic normal.
	if (p_attr != dogworks::WALL_ATTR_NONE && !turn_touch) {
		turn_touch = true;
		touch_normal = p_n;
	}
	// The wall response runs once per tick, on the first contact that moves into the wall (GDD E-2: none when into <= 0; E-6:
	// later contacts only slide). A resting contact along a wall does not use it up, so a wall ahead still gets its response.
	double factor = 1.0;
	if (!response_done && into > 0.0) {
		response_done = true;
		factor = respond_to_wall(p_n, p_attr, rel, into, p_touch);
	}
	// Remove at most the kart's own speed into the wall: a mover moving into a kart at rest must not become kart velocity
	// (that shove is knock, story 021 AC-17; GDD 3.1.6 item 3). For a static wall the two amounts are equal. The response
	// contact scales the removal by the rebound factor (ADR-0003 section 5: velocity -= n_h x into x factor).
	const double own_into = -(double)velocity.dot(p_n);
	const double removed = into < own_into ? into : own_into;
	if (removed > 0.0) {
		velocity += p_n * (real_t)(removed * factor);
	}
	// GDD 3.1.5 item 5 (story 021 carry-over): the knock component driving into the wall is removed on every wall contact, so a
	// shove toward a wall does not keep pressing the kart into it (n points out of the wall: into = -knock . n).
	const double knock_into = -(double)knock.dot(p_n);
	if (knock_into > 0.0) {
		knock += p_n * (real_t)knock_into;
	}
}

double KartBody::respond_to_wall(const Vector3 &p_n, int64_t p_attr, const Vector3 &p_rel, double p_into, bool p_touch) {
	// The attribute's multipliers (ADR-0002); WALL_ATTR_NONE and any id outside the table read the identity (the WallAttr
	// defaults). WALL_ATTR_NONE may come from the blocked-cast fallback, whose normal is minus the motion direction: such a
	// contact is never an impact, has no rebound beyond the removal and sets no turnback.
	const bool known = p_attr != dogworks::WALL_ATTR_NONE;
	const bool in_table = p_attr >= 0 && p_attr < (int64_t)wall_scrape_mult.size();
	const double scrape = in_table ? wall_scrape_mult[(size_t)p_attr] : 1.0;
	const double bounce = in_table ? wall_bounce_mult[(size_t)p_attr] : 1.0;

	// GDD 4.4: the incidence angle of the velocity (relative to the wall, on the up plane) to the wall tangent.
	const Vector3 flat = p_rel - up * p_rel.dot(up);
	const double ratio = p_into / std::max((double)flat.length(), dk::WALL_ANGLE_SPEED_EPSILON);
	double angle = Math::rad_to_deg(std::asin(std::max(0.0, std::min(1.0, ratio))));
	const double threshold = vehicle.wall_impact_threshold_angle;
	if (std::abs(angle - threshold) <= dk::WALL_ANGLE_SNAP_DEG) {
		angle = threshold;
	}
	wall_angle = angle;

	if (known && !p_touch && angle >= threshold && wall_cooldown <= 0.0) {
		// GDD 4.5: impact loss on a ramp from wall_impact_min_angle to wall_impact_max_angle; the slide and cooldown timers.
		const double t = std::max(0.0, std::min(1.0, (angle - vehicle.wall_impact_min_angle) / (vehicle.wall_impact_max_angle - vehicle.wall_impact_min_angle)));
		speed *= 1.0 - vehicle.wall_impact_max_speed_loss * t;
		wall_slide_time = vehicle.wall_impact_slide_time;
		wall_cooldown = vehicle.wall_hit_cooldown;
		events |= dk::EV_WALL_IMPACT;
	} else {
		// GDD 4.6: scrape drag; inside [wall_scrape_min_angle, wall_scrape_max_angle] the multiplier fades from
		// wall_scrape_friction_mult (at or below the threshold) back to 1 at wall_scrape_max_angle.
		double mult = 1.0;
		if (angle >= vehicle.wall_scrape_min_angle && angle <= vehicle.wall_scrape_max_angle) {
			const double fade = angle <= threshold ? 0.0 : (angle - threshold) / (vehicle.wall_scrape_max_angle - threshold);
			mult = Math::lerp(vehicle.wall_scrape_friction_mult, 1.0, std::max(0.0, std::min(1.0, fade)));
		}
		speed *= 1.0 - vehicle.wall_friction_drag * mult * scrape * DogworksCore::SIM_DT;
		events |= dk::EV_WALL_TOUCH;
	}
	if (!known) {
		return 1.0;
	}
	// GDD 4.8 / ADR-0003 P2: the turnback rate of this contact; the turnback itself runs after the wall phase.
	turn_from_response = true;
	turn_normal = p_n;
	turnback_rate = turnback_rate_for(angle);
	// ADR-0003 P1: rebound factor 1 + (bump_knockback - 1) x bounce (bounce 1: the frozen rebound; bounce 0: removal only),
	// clamped to [1, 2] (Track Collision C5 option B): a kart never leaves a wall faster than it hit it.
	// A touch (section 5 step 4) lists its velocity rule as "loses its into-wall component": no rebound.
	if (p_touch) {
		return 1.0;
	}
	const double rebound = 1.0 + (vehicle.bump_knockback - 1.0) * bounce;
	return std::max(dk::REBOUND_FACTOR_MIN, std::min(dk::REBOUND_FACTOR_MAX, rebound));
}

double KartBody::turnback_rate_for(double p_angle_deg) const {
	const double ratio = std::max(0.0, std::min(1.0, p_angle_deg / vehicle.wall_impact_max_angle));
	return Math::deg_to_rad(Math::lerp(vehicle.wall_turnback_min_rate, vehicle.wall_turnback_max_rate, ratio));
}

void KartBody::age_wall_timers(double p_dt) {
	wall_cooldown -= p_dt;
	if (wall_cooldown <= dk::WALL_TIMER_EPSILON) {
		wall_cooldown = 0.0;
	}
	wall_slide_time -= p_dt;
	if (wall_slide_time <= dk::WALL_TIMER_EPSILON) {
		wall_slide_time = 0.0;
	}
}

bool KartBody::apply_turnback(const Vector3 &p_up, double p_dt, Vector3 &r_heading) {
	// A touching tick without a response (into <= 0, e.g. resting along the wall) turns at the rate of angle 0.
	if (turn_touch && !turn_from_response) {
		turn_normal = touch_normal;
		turnback_rate = turnback_rate_for(0.0);
	}
	if (!turn_touch && wall_slide_time <= 0.0) {
		turnback_rate = 0.0;
		return false;
	}
	if (speed <= 0.0 || turnback_rate <= 0.0) {
		return false;
	}
	const V3d up_d = to_d(p_up);
	const V3d n_d = to_d(turn_normal);
	const V3d n_flat = added_d(n_d, scaled_d(up_d, -dot_d(n_d, up_d)));
	if (length_d(n_flat) < dk::HEADING_EPSILON) {
		return false;
	}
	// The wall tangent on the up plane closest to the heading (a head-on tie keeps up x n).
	V3d tangent = unit_d(cross_d(up_d, n_flat), dk::HEADING_EPSILON, n_flat);
	V3d h = to_d(r_heading);
	if (dot_d(tangent, h) < 0.0) {
		tangent = scaled_d(tangent, -1.0);
	}
	wall_tangent = to_f(tangent);
	const double remaining = std::atan2(dot_d(cross_d(h, tangent), up_d), dot_d(h, tangent));
	const double turn = std::min(std::abs(remaining), turnback_rate * p_dt);
	if (!(turn > 0.0)) {
		return false;
	}
	h = rotate_d(h, up_d, remaining < 0.0 ? -turn : turn);
	r_heading = to_f(project_unit(h, up_d, to_d(last_heading)));
	return true;
}

void KartBody::remove_into_wall(WallLoop &r_loop, const WallContact &p_c) {
	const double into = -(double)(r_loop.motion - p_c.wall_shift).dot(p_c.n_h);
	if (into > 0.0) {
		r_loop.motion += p_c.n_h * (real_t)into;
	}
}

void KartBody::note_unusable_face() {
	events |= dk::EV_WALL_FACE_UNUSABLE;
	unusable_face_count++;
}

bool KartBody::resolve_resting(WallLoop &r_loop, const WallContact &p_c, double p_depth) {
	// Resting contact (a flush touch reads as started_inside, depth about 0): no push-out, no event. The cast is blind from an
	// overlapped start, so the sweep start is moved clear of this wall; the motion (minus its into-wall part) is then swept again.
	if (!p_c.usable) {
		position += r_loop.motion;
		return true;
	}
	remove_into_wall(r_loop, p_c);
	note_wall_contact(p_c.n_h, p_c.hit->wall_attr, p_c.hit->collider_velocity);
	if (r_loop.motion.length() <= dk::WALL_MOTION_EPSILON) {
		position += r_loop.motion;
		return true;
	}
	const double clearance = dk::RESTING_CLEARANCE_SKINS * config.wall_skin;
	const double shift = p_depth + clearance;
	if (shift > 0.0) {
		r_loop.nudge += p_c.n_h * (real_t)shift;
	}
	r_loop.must_sweep = true;
	return false;
}

void KartBody::resolve_guard(WallLoop &r_loop) {
	// Wall-top guard: no push, no wall response. The sweep would return the same overlap again, so the motion is taken whole.
	events |= dk::EV_DEPENETRATED | dk::EV_DEPEN_GUARD;
	depenetrated_count++;
	depen_guard_count++;
	position += r_loop.motion;
}

bool KartBody::push_out(WallLoop &r_loop, const WallContact &p_c, double p_depth) {
	const WallHit &h = *p_c.hit;
	// Push-out along n_h by d / (n . n_h) + skin, inside what is left of the per-tick budget. n . n_h = |n_flat| >= WALL_NORMAL_MIN.
	const double wanted = p_depth / p_c.n_flat_len + config.wall_skin;
	const double pushed = wanted < r_loop.push_left ? wanted : r_loop.push_left;
	position += p_c.n_h * (real_t)pushed;
	r_loop.push_left -= pushed;
	// The nudge belonged to a resting contact at the old position. The next sweep starts from the true position again: a kept nudge
	// would carry the sweep start (and so the safe point it ends at) up to 2 skins away from the sphere, into a second wall of a wedge.
	r_loop.nudge = Vector3();
	events |= dk::EV_DEPENETRATED | (h.collider_id != 0 ? dk::EV_DEPEN_MOVER : 0);
	depenetrated_count++;
	if (h.collider_id != 0) {
		// A mover that moved into the kart (ADR-0003 section 6, GDD 3.1.6 item 3, story 021 AC-17): the into-kart part of its
		// velocity along n_h is a shove, added to knock (capped), never to velocity (note_wall_contact removes at most the
		// kart's own into-wall speed).
		const double shove = (double)h.collider_velocity.dot(p_c.n_h);
		if (shove > 0.0) {
			add_knock(p_c.n_h * (real_t)shove);
		}
	}
	note_wall_contact(p_c.n_h, h.wall_attr, h.collider_velocity);
	if (wanted > pushed) {
		// The budget is spent: the kart may still overlap and the next tick continues; the motion is dropped.
		push_budget_stops++;
		return true;
	}
	remove_into_wall(r_loop, p_c);
	r_loop.must_sweep = true;
	return false;
}

bool KartBody::slide_blocked(WallLoop &r_loop, const WallContact &p_c) {
	// A blocking hit needs motion, but a motion at or below WALL_MOTION_EPSILON must not be divided by its length.
	const double len = r_loop.motion.length();
	if (len > dk::WALL_MOTION_EPSILON) {
		const double advance = std::max(p_c.hit->fraction * len - config.wall_skin, 0.0);
		const Vector3 dir = r_loop.motion / (real_t)len;
		position += dir * (real_t)advance;
		r_loop.motion -= dir * (real_t)advance;
	}
	if (!p_c.usable) {
		// No horizontal normal to slide along (a floor-like wall face): the kart is stopped here and the face is counted.
		note_unusable_face();
		return true;
	}
	note_wall_contact(p_c.n_h, p_c.hit->wall_attr, p_c.hit->collider_velocity);
	remove_into_wall(r_loop, p_c);
	return false;
}

bool KartBody::resolve_swept(WallLoop &r_loop, const WallContact &p_c) {
	if (p_c.hit->fraction >= 1.0) {
		// Touch: the full move, no slide; the velocity loses its into-wall part and the response runs as a scrape.
		position += r_loop.motion;
		if (p_c.usable) {
			note_wall_contact(p_c.n_h, p_c.hit->wall_attr, p_c.hit->collider_velocity, true);
		} else {
			note_unusable_face();
		}
		return true;
	}
	return slide_blocked(r_loop, p_c);
}

void KartBody::reset_wall_state() {
	wall_sweeps = 0;
	wall_contact = false;
	wall_contact_normal = Vector3();
	wall_contact_attr = dogworks::WALL_ATTR_NONE;
	wall_first_into = 0.0;
	wall_angle = 0.0;
	response_done = false;
	turn_touch = false;
	turn_from_response = false;
	touch_normal = Vector3();
}

void KartBody::classify_hit(const WallHit &p_hit, double p_dt, WallContact &r_c) const {
	r_c.hit = &p_hit;
	const Vector3 n_flat = p_hit.normal - up * p_hit.normal.dot(up);
	r_c.n_flat_len = n_flat.length();
	r_c.n_h = r_c.n_flat_len > 0.0 ? n_flat / (real_t)r_c.n_flat_len : Vector3();
	r_c.usable = r_c.n_flat_len >= dk::WALL_NORMAL_MIN;
	r_c.wall_shift = p_hit.collider_velocity * (real_t)p_dt;
}

void KartBody::lift_off_support(WallLoop &r_loop, const WallContact &p_c, const Vector3 &p_from, double p_up_dot) {
	// Lifting the start by s along up clears s x (n . up) along the contact normal: enough for the depth plus the clearance.
	const double depth = vehicle.radius - (double)(p_from - p_c.hit->point).dot(p_c.hit->normal);
	const double shift = (std::max(depth, 0.0) + dk::RESTING_CLEARANCE_SKINS * config.wall_skin) / p_up_dot;
	r_loop.lift += up * (real_t)shift;
	r_loop.must_sweep = true;
}

bool KartBody::resolve_overlap(WallLoop &r_loop, const WallContact &p_c, const Vector3 &p_from) {
	// The carried support first (story 021 revise F1/F2): its top is the kart's own platform, never a wall, so no depth test runs
	// on it (no push-out, guard, event, counter, response or shove). A side of the support is resolved like any wall.
	if (carried_id != 0 && p_c.hit->collider_id == carried_id) {
		const double up_dot = (double)p_c.hit->normal.dot(up);
		if (up_dot >= dk::SUPPORT_TOP_MIN_UP_DOT) {
			lift_off_support(r_loop, p_c, p_from, up_dot);
			return false;
		}
	}
	const double depth = vehicle.radius - (double)(p_from - p_c.hit->point).dot(p_c.hit->normal);
	if (depth <= config.wall_skin) {
		return resolve_resting(r_loop, p_c, depth);
	}
	if (!p_c.usable || (p_from - p_c.hit->point).length() < dk::CONTACT_POINT_EPSILON) {
		resolve_guard(r_loop);
		return true;
	}
	return push_out(r_loop, p_c, depth);
}

void KartBody::run_wall_phase(CollisionQuery &p_query, const Vector3 &p_motion, double p_dt, double p_t) {
	const int max_sweeps = (int)config.slide_max_sweeps;
	const Vector3 centre_offset = up * (real_t)vehicle.sweep_center_height;
	WallLoop loop;
	loop.motion = p_motion;
	loop.push_left = config.max_depenetration_per_tick;
	// A carried tick sweeps from RESTING_CLEARANCE_SKINS x wall_skin above the platform (story 021 revise F1): the support moves
	// exactly with the carry, so it never blocks the carried motion, and the cast is not blind to the walls (ADR-0002 probe F).
	if (carried_id != 0) {
		loop.lift = up * (real_t)(dk::RESTING_CLEARANCE_SKINS * config.wall_skin);
	}
	reset_wall_state();
	// The first sweep always runs (the rest check at `from` is unconditional, so a kart at rest is checked too), and so does the
	// retry after a push-out; after a blocking hit the loop goes on only while motion is left.
	while (loop.must_sweep || loop.motion.length() > dk::WALL_MOTION_EPSILON) {
		if (wall_sweeps >= max_sweeps) {
			// Cap reached: leftover motion is dropped and the kart stays at the last safe point (E-7).
			wall_cap_hits += loop.motion.length() > dk::WALL_MOTION_EPSILON ? 1 : 0;
			return;
		}
		loop.must_sweep = false;
		const Vector3 from = position + centre_offset + loop.nudge + loop.lift;
		wall_sweeps++;
		bool hit = false;
		{
			CollisionStamp stamp(collision_usec, collision_calls);
			hit = p_query.sweep_walls(cursor, from, from + loop.motion, vehicle.radius, p_t, wall_hit);
		}
		if (!hit) {
			position += loop.motion;
			return;
		}
		WallContact c;
		classify_hit(*wall_hit.ptr(), p_dt, c);
		if (c.hit->started_inside ? resolve_overlap(loop, c, from) : resolve_swept(loop, c)) {
			return;
		}
	}
	// The remaining motion is below WALL_MOTION_EPSILON: nothing left to sweep.
	position += loop.motion;
}

int KartBody::cast_rays(CollisionQuery &p_query, const Basis &p_pose, double p_t) {
	const double max_dist = vehicle.probe_lift + vehicle.air_takeoff_gap + vehicle.ride_snap_margin;
	const Vector3 dir = -up;
	const int count = (int)vehicle.ground_probe_points.size();
	// ADR-0003 v7 section 5: the retry offsets after a miss, body +right, -right, +forward, -forward in that order (the pose's
	// columns are right, up and back).
	const Vector3 right = p_pose.get_column(0);
	const Vector3 forward = -p_pose.get_column(2);
	const real_t retry_offset = (real_t)config.ground_ray_retry_offset_m;
	const Vector3 retry_offsets[GROUND_RETRY_CASTS] = { right * retry_offset, -right * retry_offset, forward * retry_offset, -forward * retry_offset };
#ifdef DEBUG_ENABLED
	// Story 070 (debug DLL only): the write-only ray record for RaceSim.debug_probe_rays; nothing in the step reads it.
	debug_rays.tick = tick + 1;
	debug_rays.count = count;
	debug_rays.dir = dir;
	debug_rays.max_dist = max_dist;
	debug_rays.t = p_t;
#endif
	int valid = 0;
	for (int i = 0; i < count; i++) {
		const Vector3 point = position + p_pose.xform(vehicle.ground_probe_points[i]);
		const Vector3 origin = point + up * (real_t)vehicle.probe_lift;
		// A miss leaves the hit untouched, and a SURFACE_NONE hit has no usable face: both count as a miss.
		bool hit = false;
		{
			CollisionStamp stamp(collision_usec, collision_calls);
			hit = p_query.cast_ground(cursor, origin, dir, max_dist, p_t, hits[i]);
		}
		hit_valid[i] = hit && hits[i]->surface_id != dogworks::SURFACE_NONE;
#ifdef DEBUG_ENABLED
		debug_rays.origin[i] = origin;
		debug_rays.hit[i] = hit;
		debug_rays.point[i] = hit ? hits[i]->point : Vector3();
		debug_rays.retried[i] = !hit_valid[i];
#endif
		// ADR-0003 v7 section 5 "Retry on a miss": only a ray with no usable hit is retried; a hit is never retried.
		if (!hit_valid[i]) {
			hit_valid[i] = retry_ground_ray(p_query, i, origin, dir, max_dist, p_t, retry_offsets);
		}
#ifdef DEBUG_ENABLED
		debug_rays.valid[i] = hit_valid[i];
		debug_rays.used[i] = hit_valid[i] ? hits[i]->point : Vector3();
#endif
		valid += hit_valid[i] ? 1 : 0;
	}
	return valid;
}

bool KartBody::retry_ground_ray(CollisionQuery &p_query, int p_ray, const Vector3 &p_origin, const Vector3 &p_dir, double p_max_dist, double p_t, const Vector3 *p_offsets) {
	bool found = false;
	real_t best = 0.0;
	for (int k = 0; k < GROUND_RETRY_CASTS; k++) {
		bool hit = false;
		{
			CollisionStamp stamp(collision_usec, collision_calls);
			hit = p_query.cast_ground(cursor, p_origin + p_offsets[k], p_dir, p_max_dist, p_t, retry_hit);
		}
		if (!hit || retry_hit->surface_id == dogworks::SURFACE_NONE) {
			continue;
		}
		const real_t height = retry_hit->point.dot(up);
		// The highest along up; strict greater keeps the earlier offset on a tie.
		if (!found || height > best) {
			found = true;
			best = height;
			const Ref<GroundHit> previous = hits[p_ray];
			hits[p_ray] = retry_hit;
			retry_hit = previous;
		}
	}
	return found;
}

void KartBody::measure_contact(GroundContact &r_c) const {
	Vector3 mean_point;
	Vector3 normal_sum;
	double mean_height = 0.0;
	int64_t ids[dk::MAX_RAYS];
	double plane_dist_sq[dk::MAX_RAYS];
	int n = 0;
	int mask = 0;
	int nearest = -1;
	double nearest_dist_sq = 0.0;
	for (int i = 0; i < (int)vehicle.ground_probe_points.size(); i++) {
		if (!hit_valid[i]) {
			continue;
		}
		const GroundHit &hit = *hits[i].ptr();
		const Vector3 offset = hit.point - position;
		const Vector3 planar = offset - up * offset.dot(up);
		mean_point += hit.point;
		normal_sum += hit.normal;
		mean_height += (double)offset.dot(up);
		mask |= 1 << i;
		ids[n] = hit.surface_id;
		plane_dist_sq[n] = planar.length_squared();
		// Support: the hit nearest the centre of mass, ties to the lower probe index (strict less keeps the first).
		if (nearest < 0 || plane_dist_sq[n] < nearest_dist_sq) {
			nearest = i;
			nearest_dist_sq = plane_dist_sq[n];
		}
		n++;
	}
	mean_point /= (real_t)n;
	mean_height /= (double)n;
	r_c.mean_point = mean_point;
	r_c.normal = normal_sum.length_squared() > 0.0 ? normal_sum.normalized() : up;
	r_c.gap = -mean_height;
	r_c.mask = mask;

	// Surface: the majority; a tie goes to the lowest probe index among the tied kinds (GDD 3.1.8, E-15). The ids are stored in
	// probe order, so the first id whose kind has the most votes is the lowest index. (The support is the hit nearest the
	// centre of mass: a different question.)
	int best_votes = 0;
	for (int i = 0; i < n; i++) {
		best_votes = std::max(best_votes, votes_of(ids, n, ids[i]));
	}
	for (int i = 0; i < n; i++) {
		if (votes_of(ids, n, ids[i]) == best_votes) {
			r_c.surface = ids[i];
			break;
		}
	}
	r_c.support = hits[nearest]->collider_id;
	r_c.support_velocity = hits[nearest]->collider_velocity;
}

void KartBody::commit_contact(const GroundContact &p_c) {
	ground_normal = p_c.normal;
	surface_id = p_c.surface;
	support_id = p_c.support;
	support_velocity = p_c.support_velocity;
}

void KartBody::ride_spring(const GroundContact &p_c, double p_dt) {
	// Feed-forward: the change of the contact height along up since last tick over the SAME rays (a changed ray set would read
	// as a jump of the plane), clamped (frozen _ride_surface; the mesh form is "[inferred - confirm]").
	double target_rate = 0.0;
	if (has_prev_contact && p_c.mask == prev_hit_mask) {
		target_rate = (double)(p_c.mean_point - prev_contact_point).dot(up) / p_dt;
		target_rate = std::max(-vehicle.ride_max_target_speed, std::min(vehicle.ride_max_target_speed, target_rate));
	}
	prev_contact_point = p_c.mean_point;
	prev_hit_mask = p_c.mask;
	has_prev_contact = true;
	const double gap = p_c.gap;
	const double accel = vehicle.ride_spring * (0.0 - gap) + vehicle.ride_damping * (target_rate - ride_velocity);
	ride_velocity += accel * p_dt;
	double offset = gap + ride_velocity * p_dt;
	if (offset < 0.0) {
		offset = 0.0;
		ride_velocity = std::max(ride_velocity, target_rate);
	} else if (offset > vehicle.ride_max_gap) {
		offset = vehicle.ride_max_gap;
		ride_velocity = std::min(ride_velocity, target_rate);
	}
	position += up * (real_t)(offset - gap);
	// ride_offset is write-only inside the step: the spring input is the gap re-measured from the rays every tick, and the
	// position (not this field) carries the result. The field is the published offset (tests and visual consumers read it).
	ride_offset = offset;
}

void KartBody::leave_support(CollisionQuery &p_query, double p_t) {
	if (carried_id == 0 || left_carried) {
		return;
	}
	left_carried = true;
	CollisionStamp stamp(collision_usec);
	velocity += p_query.mover_point_velocity(carried_id, p_t, position);
}

void KartBody::take_off(CollisionQuery &p_query, double p_t) {
	grounded = false;
	air_time = 0.0;
	hop_airborne = false;
	events |= dk::EV_TOOK_OFF;
	has_prev_contact = false;
	prev_hit_mask = 0;
	// The kart keeps its velocity (GDD 3.1.9): the spring's rate along up is part of the motion it leaves with, so it is folded
	// into the velocity once (a hop's hop_speed leaves this way).
	velocity += up * (real_t)ride_velocity;
	// Leaving a mover (GDD 3.1.9, E-18; ADR-0003 section 9): the carried mover's point velocity is folded in once (the carry stops
	// with `grounded`, so it is never counted twice). Not carried (static ground, or a mover only reached this tick): nothing.
	leave_support(p_query, p_t);
}

void KartBody::hop_take_off(const GroundContact &p_c, double p_dt, CollisionQuery &p_query, double p_t) {
	// ADR-0003 section 3 (GDD P9 decided): ride_velocity = hop_speed and the kart takes off at once. For this tick only the
	// ride_max_gap ceiling is skipped (the floor at 0 stays); from the next tick the air path and the landing apply.
	ride_velocity = vehicle.hop_speed;
	const double offset = std::max(0.0, p_c.gap + ride_velocity * p_dt);
	position += up * (real_t)(offset - p_c.gap);
	ride_offset = offset;
	take_off(p_query, p_t);
	hop_airborne = true;
	events |= dk::EV_HOP_AIRBORNE;
}

void KartBody::land(const GroundContact &p_c) {
	// Snap to the plane (not swept: an overlap it makes resolves next tick as started_inside, ADR-0003 section 4 step 6).
	position += up * (real_t)(-p_c.gap);
	ride_offset = 0.0;
	ride_velocity = 0.0;
	// Impact: the into-ground speed relative to the support, along the new up (the landing contact normal).
	const Vector3 new_up = ground_normal;
	land_impact = std::max(0.0, -(double)(velocity - support_velocity).dot(new_up));
	// On a mover (GDD 3.1.9, E-17): the up-plane part of the support velocity is taken out (velocity is relative to the support,
	// and the carry resumes next tick), then the along-up part goes; speed is taken from this velocity after the basis rebuild.
	if (support_id != 0) {
		velocity -= support_velocity - new_up * support_velocity.dot(new_up);
	}
	velocity -= new_up * velocity.dot(new_up);
	land_airtime = air_time;
	land_hop_airborne = hop_airborne;
	air_time = 0.0;
	hop_airborne = false;
	grounded = true;
	events |= dk::EV_LANDED;
	prev_contact_point = p_c.mean_point;
	prev_hit_mask = p_c.mask;
	has_prev_contact = true;
}

void KartBody::carry_on_platform(CollisionQuery &p_query, double p_t, double p_from_t, Vector3 &r_heading) {
	Transform3D before;
	Transform3D now;
	{
		// The earlier pose first, so the query's pose cache is left at `p_t` for the sweeps and rays of this tick.
		CollisionStamp stamp(collision_usec);
		before = p_query.mover_pose(support_id, p_from_t);
		now = p_query.mover_pose(support_id, p_t);
	}
	PoseDelta d;
	d.rot = mul_m(to_m3d(now.basis), inverse_m(to_m3d(before.basis)));
	d.from = to_d(before.origin);
	d.to = to_d(now.origin);
	const V3d pos = to_d(position);
	carry = to_f(added_d(delta_point(d, pos), scaled_d(pos, -1.0)));
	r_heading = to_f(mul_d(d.rot, to_d(r_heading)));
	last_heading = to_f(mul_d(d.rot, to_d(last_heading)));
	velocity = to_f(mul_d(d.rot, to_d(velocity)));
	if (has_prev_contact) {
		prev_contact_point = to_f(delta_point(d, to_d(prev_contact_point)));
	}
}

Vector3 KartBody::contact_velocity() const {
	return frame_velocity() + knock;
}

void KartBody::add_pending_push(const Vector3 &p_push) {
	pending_push += p_push;
}

bool KartBody::take_bump(const Vector3 &p_knock, double p_strength, int64_t p_from) {
	// GDD 4.16 max-merge (story 023, owner 2026-12-04: local contacts too): only the part above the largest magnitude felt from
	// this kart within bump_cooldown is added, so a contact both PCs detect, or two karts that stay touching, is felt once.
	// A non-finite magnitude (an overflowing impulse) would turn knock into NaN: refused whole (story 023 revise, LP1).
	const double m = (double)p_knock.length();
	if (!std::isfinite(m)) {
		return false;
	}
	if (p_from >= 0 && p_from < dk::BUMP_PAIR_SLOTS) {
		double &already = pair_bump_mag[(size_t)p_from];
		if (m > already) {
			add_knock(p_knock * (real_t)((m - already) / m));
			// bump_cooldown 0 is a zero-length window: nothing to remember, and a timer of 0 would never age the entry out.
			if (vehicle.bump_cooldown > 0.0) {
				already = m;
				pair_bump_timer[(size_t)p_from] = vehicle.bump_cooldown;
			}
		}
	}
	if (bump_timer > 0.0) {
		return false;
	}
	speed *= 1.0 - vehicle.bump_speed_loss * p_strength;
	bump_timer = vehicle.bump_cooldown;
	return true;
}

bool KartBody::apply_bump(const Vector3 &p_knock, double p_strength, int64_t p_from, int64_t p_tick) {
	// ADR-0003 section 8: dropped while FROZEN, and when the pose it was detected against predates the last teleport.
	if (frozen || p_tick < last_teleport_tick) {
		return false;
	}
	return take_bump(p_knock, p_strength, p_from);
}

void KartBody::set_contact_state(const Vector3 &p_position, const Vector3 &p_velocity, double p_speed, const Vector3 &p_support_velocity) {
	position = p_position;
	velocity = p_velocity;
	speed = p_speed;
	support_velocity = p_support_velocity;
}

void KartBody::add_knock(const Vector3 &p_shove) {
	knock += p_shove;
	const double len = knock.length();
	if (len > vehicle.bump_knock_max) {
		knock *= (real_t)(vehicle.bump_knock_max / len);
	}
}

/// The tick's heading in double (TD-021): step 3.1 sets it, the turnback may replace it and step 7 carries it with up.
struct KartBody::StepHeading {
	V3d d;
};

void KartBody::step_frozen(double p_dt) {
	speed = 0.0;
	velocity = Vector3();
	knock = Vector3();
	pending_push = Vector3();
	// Fall & Respawn F3 (story 051 part 2; ADR-0003 v5 section 8): a fall is this FROZEN step's own motion, no teleport.
	if (falling) {
		fall_speed += vehicle.air_gravity * p_dt;
		if ((double)position.y > fall_floor_y) {
			position.y = (float)std::max(fall_floor_y, (double)position.y - fall_speed * p_dt);
		}
	}
	tick += 1;
}

Vector3 KartBody::begin_carry(CollisionQuery &p_query, double p_t) {
	Vector3 start_heading = -basis.get_column(2);
	carry = Vector3();
	carried_id = grounded ? support_id : 0;
	left_carried = false;
	// No carry for a tick before SIM_DT (story 021 revise F4): its window would start before t = 0, which the pose curve wraps
	// to the loop's end.
	// Story 021 note (story 051 part 2): the first step after a release (resume_carry: a RaceSim hold ended, or set_frozen(false)
	// without a place) carries from the last pose time this body evaluated, so the ticks it sat out are carried at once; every
	// other step keeps the window p_t - SIM_DT exactly as before.
	const double carry_from = carry_resume && carry_from_t >= 0.0 ? carry_from_t : p_t - DogworksCore::SIM_DT;
	carry_resume = false;
	carry_from_t = p_t;
	if (carried_id != 0 && p_t >= DogworksCore::SIM_DT) {
		carry_on_platform(p_query, p_t, carry_from, start_heading);
	}
	return start_heading;
}

Vector3 KartBody::turn_heading(const Vector3 &p_start_heading, double p_yaw_rate, double p_dt, StepHeading &r_heading) {
	const V3d up_d = to_d(up);
	V3d heading_d = project_unit(to_d(p_start_heading), up_d, to_d(last_heading));
	heading_d = rotate_d(heading_d, up_d, p_yaw_rate * p_dt);
	heading_d = project_unit(heading_d, up_d, to_d(last_heading));
	r_heading.d = heading_d;
	const Vector3 heading = to_f(heading_d);
	last_heading = heading;
	return heading;
}

Basis KartBody::pose_for(const Vector3 &p_heading) const {
	return Basis(up.cross(-p_heading), up, -p_heading);
}

void KartBody::integrate(const dk::KartIntent &p_intent, const Vector3 &p_heading, double p_dt) {
	if (grounded) {
		const Vector3 gravity_dir = gravity.length_squared() > 0.0 ? gravity.normalized() : Vector3();
		speed = p_intent.target_speed + vehicle.slope_gravity * (double)gravity_dir.dot(p_heading) * p_dt;
		// GDD 4.2: while the post-impact slide runs, the grip is clamped to wall_slide_grip (wall physics, ADR-0003 section 3).
		const double grip = wall_slide_time > 0.0 ? std::min(p_intent.grip, vehicle.wall_slide_grip) : p_intent.grip;
		applied_grip = grip;
		const double blend = std::max(0.0, std::min(1.0, grip * p_dt));
		velocity = velocity + (p_heading * (real_t)speed - velocity) * (real_t)blend;
		velocity -= up * velocity.dot(up);
	} else {
		velocity += gravity * (real_t)p_dt;
		air_time += p_dt;
		applied_grip = 0.0;
	}
}

void KartBody::age_bump_timers(double p_dt) {
	// Story 022: the bump cooldown ages with the wall timers. A numeric guard snaps the float remainder of 18 x (1/60) to zero.
	if (bump_timer > 0.0) {
		bump_timer = bump_timer - p_dt > dk::BUMP_TIMER_EPSILON ? bump_timer - p_dt : 0.0;
	}
	// Story 023: the max-merge pair memory ages with it; an entry whose bump_cooldown window has run out is clear (GDD 4.16).
	for (int k = 0; k < dk::BUMP_PAIR_SLOTS; k++) {
		if (pair_bump_timer[(size_t)k] > 0.0) {
			const double left = pair_bump_timer[(size_t)k] - p_dt;
			pair_bump_timer[(size_t)k] = left > dk::BUMP_TIMER_EPSILON ? left : 0.0;
			if (pair_bump_timer[(size_t)k] == 0.0) {
				pair_bump_mag[(size_t)k] = 0.0;
			}
		}
	}
}

Vector3 KartBody::propose_motion(double p_dt) {
	Vector3 motion = velocity * (real_t)p_dt;
	if (knock != Vector3()) {
		motion += knock * (real_t)p_dt;
	}
	// Story 022: the separation from last tick's contact is swept with this motion (never written to position), then cleared.
	if (pending_push != Vector3()) {
		motion += pending_push;
		pending_push = Vector3();
	}
	if (carry != Vector3()) {
		motion += carry;
	}
	return motion;
}

void KartBody::turn_back(const Vector3 &p_heading, double p_dt, StepHeading &r_heading, Basis &r_pose) {
	Vector3 turned = p_heading;
	if (apply_turnback(up, p_dt, turned)) {
		r_heading.d = to_d(turned);
		last_heading = turned;
		r_pose = pose_for(turned);
	}
}

void KartBody::ride_or_take_off(const GroundContact &p_c, bool p_hop, CollisionQuery &p_query, double p_dt, double p_t) {
	if (p_c.gap > vehicle.air_takeoff_gap) {
		take_off(p_query, p_t);
	} else if (p_hop && vehicle.hop_speed > 0.0) {
		hop_take_off(p_c, p_dt, p_query, p_t);
	} else {
		ride_spring(p_c, p_dt);
	}
}

bool KartBody::contact_phase(bool p_hop, CollisionQuery &p_query, double p_dt, double p_t, Vector3 &r_target_up) {
	GroundContact contact;
	measure_contact(contact);
	if (grounded) {
		commit_contact(contact);
		r_target_up = ground_normal;
		// A grounded support switch away from the carried mover (story 021 revise F3; GDD E-18): its velocity is folded in once,
		// so a kart whose support passes to the ground below an edge before the takeoff keeps the platform's motion.
		if (support_id != carried_id) {
			leave_support(p_query, p_t);
		}
		// Step 6: the takeoff test on the gap above the contact plane, then the hop (an explicit takeoff, ADR-0003 section 3,
		// GDD P9), otherwise the damped spring along up. A takeoff by gap wins over a hop pressed on the same tick.
		ride_or_take_off(contact, p_hop, p_query, p_dt, p_t);
		return false;
	}
	if (contact.gap <= dk::LANDING_GAP_EPSILON) {
		// Landing (ADR-0003 section 5): airborne and the gap reached 0 or less (within LANDING_GAP_EPSILON). The contact (surface,
		// support, normal) is taken on this tick, so a landing on mud reads mud at once (Track Collision AC-5).
		commit_contact(contact);
		r_target_up = ground_normal;
		land(contact);
		return true;
	}
	// Airborne with the gap still above 0: surface, support and ground normal are kept (the surface of the last ground).
	return false;
}

bool KartBody::ground_phase(bool p_hop, CollisionQuery &p_query, const Basis &p_pose, double p_dt, double p_t, Vector3 &r_target_up, double &r_up_rate) {
	r_target_up = up;
	r_up_rate = vehicle.up_smoothing;
	ray_hits = cast_rays(p_query, p_pose, p_t);
	bool landed_now = false;
	if (ray_hits > 0) {
		landed_now = contact_phase(p_hop, p_query, p_dt, p_t, r_target_up);
	} else if (grounded) {
		// No ray hits (GDD E-13): a grounded kart takes off. A hop pressed on this tick does nothing more.
		take_off(p_query, p_t);
	}
	if (!grounded) {
		// Airborne (from before this tick or taking off now): up eases toward -gravity at the air rate; surface, support and
		// ground normal stay as they were. No gravity means no target: up stays.
		r_up_rate = vehicle.air_up_smoothing;
		r_target_up = gravity.length_squared() > 0.0 ? -gravity.normalized() : up;
	}
	return landed_now;
}

Vector3 KartBody::smooth_pose(const Vector3 &p_target_up, double p_up_rate, const StepHeading &p_heading, double p_dt) {
	const double alpha = 1.0 - std::exp(-p_up_rate * p_dt);
	V3d smoothed_up_d;
	V3d carried_heading_d;
	smooth_rotation(to_d(up), to_d(p_target_up), p_heading.d, alpha, smoothed_up_d, carried_heading_d);
	up = to_f(unit_d(smoothed_up_d, dk::UP_PARALLEL_EPSILON, to_d(up)));
	const Vector3 flat_heading = to_f(project_unit(carried_heading_d, to_d(up), to_d(last_heading)));
	last_heading = flat_heading;
	basis = pose_for(flat_heading);
	return flat_heading;
}

void KartBody::decay_knock(double p_dt) {
	if (knock != Vector3()) {
		knock *= (real_t)std::exp(-vehicle.bump_knock_decay * p_dt);
		if ((double)knock.length() < dk::KNOCK_SNAP_SPEED) {
			knock = Vector3();
		}
	}
}

// The guards in step_intent are preconditions: RaceSim validates the query, the cursor and the finite intent at setup, so in a
// correct run they never fire. They are not debug-only (the same input behaves the same in every build).
// TD-021: each step phase is a named helper below, called in the order of ADR-0003 section 5 (the step numbers are its).
void KartBody::step_intent(const dk::KartIntent &p_intent, const Ref<CollisionQuery> &p_query, double p_t) {
	ERR_FAIL_COND_MSG(!built, "KartBody.step: the object is not built (use KartBody.create)");
	ERR_FAIL_COND_MSG(p_query.is_null() || !p_query->is_built(), "KartBody.step: the query is not built");
	ERR_FAIL_COND_MSG(cursor.is_null() || !cursor->is_built(), "KartBody.step: the query cursor is not built");
	constexpr double dt = DogworksCore::SIM_DT;
	collision_calls = 0;
	if (frozen) {
		step_frozen(dt); // ADR-0003 section 8: no integration and no queries; the tick still counts.
		return;
	}
	CollisionQuery &query = *p_query.ptr();
	// Step 3.4 carry first (story 021): the mover's pose delta turns the heading and the velocity before the yaw and grip use them.
	const Vector3 start_heading = begin_carry(query, p_t);
	StepHeading heading_d; // Step 3.1: the heading turned about up by yaw_rate x dt.
	const Vector3 heading = turn_heading(start_heading, p_intent.yaw_rate, dt, heading_d);
	Basis pose = pose_for(heading);
	integrate(p_intent, heading, dt); // Steps 3.2 and 3.3.
	// Step 8 timers, aged between the grip clamp that read them and the wall phase that may set them (GDD 4.2, AC-2, AC-4).
	age_wall_timers(dt);
	age_bump_timers(dt);
	// Step 4: the wall slide loop moves the kart by the step 3.4 motion (story 013), then the turnback turns the rays' pose.
	run_wall_phase(query, propose_motion(dt), dt, p_t);
	turn_back(heading, dt, heading_d, pose);
	Vector3 target_up; // Steps 5 and 6: rays, contact, takeoff, hop, spring or landing; the target up of step 7.
	double up_rate = 0.0;
	const bool landed_now = ground_phase(p_intent.hop, query, pose, dt, p_t, target_up, up_rate);
	const Vector3 flat_heading = smooth_pose(target_up, up_rate, heading_d, dt); // Step 7.
	if (landed_now) {
		// Landing, last part: `speed` is taken after the along-up removal (land()), from the heading the tick publishes, so the
		// snapshot's speed equals velocity . heading exactly (Kart Physics AC-11).
		speed = (double)velocity.dot(flat_heading);
	}
	decay_knock(dt); // Step 8: knock decay and snap (GDD 4.13).
	tick += 1; // Step 9.
}

void KartBody::write_row(float *p_row) const {
	const Vector3 x = basis.get_column(0);
	const Vector3 y = basis.get_column(1);
	const Vector3 z = basis.get_column(2);
	static_assert(sizeof(real_t) == sizeof(float), "write_row copies real_t into float32 row slots; a double-precision build needs casts");
	const float values[rl::SNAP_STRIDE] = { (float)position.x, (float)position.y, (float)position.z, (float)x.x, (float)x.y, (float)x.z,
		(float)y.x, (float)y.y, (float)y.z, (float)z.x, (float)z.y, (float)z.z,
		(float)velocity.x, (float)velocity.y, (float)velocity.z, (float)speed,
		(float)((events & dk::EV_TELEPORTED) != 0 ? rl::SNAP_FLAG_TELEPORTED : 0), (float)knock.length(), 0.0f, (float)tick,
		(float)surface_id, (float)events,
		// TD-024: the body-owned record fields. Sinking and the drive fields (drift state, boost, spin, steer, throttle) are not
		// the body's: 0 here, RaceSim writes them into the published row.
		grounded ? 1.0f : 0.0f, 0.0f, hop_airborne ? 1.0f : 0.0f, 0.0f, 0.0f, 0.0f, 0.0f, 0.0f };
	static_assert(rl::SNAP_STRIDE == 30, "write_row lists every snapshot field: update the initialiser with the layout");
	for (int i = 0; i < rl::SNAP_STRIDE; i++) {
		p_row[i] = values[i];
	}
}
/// Story 051 part 2: called by RaceSim stage 7 (per tick, allocation-free, no print; RaceSim only holds built bodies).
void KartBody::start_fall(double p_fall_speed, double p_floor_y) {
	set_frozen(true);
	falling = true;
	fall_speed = std::max(0.0, p_fall_speed);
	fall_floor_y = p_floor_y;
}
void KartBody::set_heading_speed(double p_speed) {
	speed = p_speed;
	velocity = last_heading * (float)p_speed;
}
// PER_TICK_END

void KartBody::step(const PackedFloat64Array &p_intent_row, const Ref<CollisionQuery> &p_query, double p_t) {
	ERR_FAIL_COND_MSG(!built, "KartBody.step: the object is not built (use KartBody.create)");
	ERR_FAIL_COND_MSG(p_intent_row.size() != dk::INTENT_ROW_STRIDE, "KartBody.step: the intent row must hold INTENT_ROW_STRIDE values");
	const double *row = p_intent_row.ptr();
	for (int i = 0; i < dk::INTENT_ROW_STRIDE; i++) {
		ERR_FAIL_COND_MSG(!std::isfinite(row[i]), "KartBody.step: the intent row holds a non-finite value");
	}
	ERR_FAIL_COND_MSG(!std::isfinite(p_t), "KartBody.step: t is not finite");
	dk::KartIntent intent;
	intent.yaw_rate = row[0];
	intent.target_speed = row[1];
	intent.grip = row[2];
	intent.hop = row[3] != 0.0;
	intent.steer = row[4];
	intent.throttle = row[5];
	step_intent(intent, p_query, p_t);
}

String KartBody::validate_packed(const Dictionary &p_packed) {
	const Array keys = p_packed.keys();
	for (int64_t i = 0; i < keys.size(); i++) {
		const Variant key = keys[i];
		const bool is_name = key.get_type() == Variant::STRING || key.get_type() == Variant::STRING_NAME;
		if (!is_name || (String(key) != "vehicle" && String(key) != "config")) {
			return String("KartBody packed: unknown key ") + String(key);
		}
	}
	String problem = dictionary_key_problem(p_packed, "vehicle");
	if (problem.is_empty()) {
		problem = dictionary_key_problem(p_packed, "config");
	}
	if (!problem.is_empty()) {
		return problem;
	}
	problem = dk::parse_vehicle(p_packed["vehicle"], nullptr);
	if (problem.is_empty()) {
		problem = dk::parse_config(p_packed["config"], nullptr);
	}
	return problem;
}

Ref<KartBody> KartBody::create(const Dictionary &p_packed) {
	const String problem = validate_packed(p_packed);
	if (!problem.is_empty()) {
		ERR_FAIL_V_MSG(Ref<KartBody>(), problem);
	}
	Ref<KartBody> body;
	body.instantiate();
	dk::parse_vehicle(p_packed["vehicle"], &body->vehicle);
	dk::parse_config(p_packed["config"], &body->config);
	body->cursor.instantiate();
	ERR_FAIL_COND_V_MSG(!body->cursor->is_built(), Ref<KartBody>(), "KartBody.create: the query cursor could not be built (physics server missing)");
	for (int i = 0; i < dk::MAX_RAYS; i++) {
		body->hits[i].instantiate();
	}
	body->retry_hit.instantiate();
	body->wall_hit.instantiate();
	// The wall attribute table, identity (the WallAttr defaults) for every id until set_wall_attrs() fills it.
	body->wall_scrape_mult.assign((size_t)dogworks::MAX_ID + 1, 1.0);
	body->wall_bounce_mult.assign((size_t)dogworks::MAX_ID + 1, 1.0);
	// The default gravity vector is -world_up x air_gravity (ADR-0003 section 2); world up is the +Y axis of the world.
	body->gravity = Vector3(0, 1, 0) * (real_t)-body->vehicle.air_gravity;
	body->basis = Basis();
	body->built = true;
	return body;
}

String KartBody::place_problem(const Vector3 &p_position, const Basis &p_basis) {
	const Vector3 y = p_basis.get_column(1);
	if (!p_position.is_finite() || !y.is_finite() || !p_basis.get_column(2).is_finite() || y.length_squared() == 0.0) {
		return "the pose is not finite";
	}
	const Vector3 heading = -p_basis.get_column(2);
	const Vector3 flat = heading - y.normalized() * heading.dot(y.normalized());
	if (flat.length() < dk::HEADING_EPSILON) {
		return "the basis has no heading on its up plane";
	}
	return String();
}

void KartBody::place(const Vector3 &p_position, const Basis &p_basis) {
	ERR_FAIL_COND_MSG(!built, "KartBody.place: the object is not built (use KartBody.create)");
	const String problem = place_problem(p_position, p_basis);
	ERR_FAIL_COND_MSG(!problem.is_empty(), String("KartBody.place: ") + problem);
	const Vector3 y = p_basis.get_column(1);
	const Vector3 heading = -p_basis.get_column(2);
	const Vector3 flat = heading - y.normalized() * heading.dot(y.normalized());
	position = p_position;
	up = y.normalized();
	last_heading = flat.normalized();
	basis = Basis(up.cross(-last_heading), up, -last_heading);
	ground_normal = up;
	velocity = Vector3();
	support_velocity = Vector3();
	knock = Vector3();
	carry = Vector3();
	pending_push = Vector3();
	bump_timer = 0.0;
	// Story 023 (ADR-0003 section 8): a teleport clears the pair memory and marks the next step's tick as the teleport tick
	// (RaceSim overwrites it with the race tick).
	pair_bump_mag.fill(0.0);
	pair_bump_timer.fill(0.0);
	last_teleport_tick = tick + 1;
	carried_id = 0;
	carry_from_t = -1.0;
	carry_resume = false;
	left_carried = false;
	speed = 0.0;
	ride_offset = 0.0;
	ride_velocity = 0.0;
	air_time = 0.0;
	hop_airborne = false;
	land_airtime = 0.0;
	land_impact = 0.0;
	land_hop_airborne = false;
	grounded = true;
	has_prev_contact = false;
	prev_hit_mask = 0;
	ray_hits = 0;
	for (int i = 0; i < dk::MAX_RAYS; i++) {
		hit_valid[i] = false;
	}
	wall_sweeps = 0;
	wall_contact = false;
	wall_contact_normal = Vector3();
	wall_contact_attr = dogworks::WALL_ATTR_NONE;
	wall_first_into = 0.0;
	// A teleport clears the wall response state (timers, turnback); the attribute table is track data and is kept.
	wall_cooldown = 0.0;
	wall_slide_time = 0.0;
	turnback_rate = 0.0;
	wall_tangent = Vector3();
	turn_normal = Vector3();
	wall_angle = 0.0;
	applied_grip = 0.0;
	response_done = false;
	turn_touch = false;
	turn_from_response = false;
	touch_normal = Vector3();
	surface_id = 0;
	support_id = 0;
	events = dk::EV_TELEPORTED;
}

void KartBody::set_gravity(const Vector3 &p_gravity) {
	ERR_FAIL_COND_MSG(!built, "KartBody.set_gravity: the object is not built (use KartBody.create)");
	ERR_FAIL_COND_MSG(!p_gravity.is_finite(), "KartBody.set_gravity: the gravity is not finite");
	gravity = p_gravity;
}

String KartBody::validate_wall_attrs(const PackedFloat64Array &p_table) {
	if (p_table.size() % dk::WALL_ATTR_ROW_STRIDE != 0) {
		return String("KartBody wall attrs: ") + String::num_int64(p_table.size()) + String(" floats is not a whole number of rows of ") + String::num_int64(dk::WALL_ATTR_ROW_STRIDE);
	}
	std::vector<bool> seen((size_t)dogworks::MAX_ID + 1, false);
	for (int64_t i = 0; i < p_table.size(); i += dk::WALL_ATTR_ROW_STRIDE) {
		const String where = String("KartBody wall attrs: row ") + String::num_int64(i / dk::WALL_ATTR_ROW_STRIDE);
		const double id = p_table[i];
		if (!std::isfinite(id) || id != std::floor(id) || id < 0.0 || id > (double)dogworks::MAX_ID) {
			return where + String(" has id ") + String::num(id) + String(", not a whole number in 0..") + String::num_int64(dogworks::MAX_ID);
		}
		if (seen[(size_t)id]) {
			return where + String(" repeats id ") + String::num_int64((int64_t)id);
		}
		seen[(size_t)id] = true;
		const double scrape = p_table[i + 1];
		const double bounce = p_table[i + 2];
		if (!std::isfinite(scrape) || scrape < 0.0) {
			return where + String(" has scrape_drag_mult ") + String::num(scrape) + String(" (must be finite and >= 0)");
		}
		if (!(scrape < dk::WALL_SCRAPE_DRAG_MULT_LIMIT)) {
			return where + String(" has scrape_drag_mult ") + String::num(scrape) + String(" (must be below ") + String::num(dk::WALL_SCRAPE_DRAG_MULT_LIMIT) + String(": Track Collision E-24, the scrape speed factor would be <= 0)");
		}
		if (!std::isfinite(bounce) || bounce < 0.0) {
			return where + String(" has bounce_mult ") + String::num(bounce) + String(" (must be finite and >= 0)");
		}
	}
	return String();
}

String KartBody::scrape_factor_problem(const PackedFloat64Array &p_table) const {
	return scrape_factor_problem_for(vehicle, p_table);
}

String KartBody::scrape_factor_problem_for(const dk::VehicleParams &p_vehicle, const PackedFloat64Array &p_table) {
	const double worst_angle_mult = std::max(1.0, p_vehicle.wall_scrape_friction_mult);
	for (int64_t i = 0; i < p_table.size(); i += dk::WALL_ATTR_ROW_STRIDE) {
		const double scrape = p_table[i + 1];
		if (p_vehicle.wall_friction_drag * worst_angle_mult * scrape >= (double)DogworksCore::SIM_HZ) {
			return String("KartBody wall attrs: row ") + String::num_int64(i / dk::WALL_ATTR_ROW_STRIDE) + String(" has scrape_drag_mult ") + String::num(scrape) + String(", which makes this vehicle's scrape speed factor <= 0 (Track Collision E-24)");
		}
	}
	return String();
}

void KartBody::set_wall_attrs(const PackedFloat64Array &p_table) {
	ERR_FAIL_COND_MSG(!built, "KartBody.set_wall_attrs: the object is not built (use KartBody.create)");
	String problem = validate_wall_attrs(p_table);
	if (problem.is_empty()) {
		problem = scrape_factor_problem(p_table);
	}
	ERR_FAIL_COND_MSG(!problem.is_empty(), String("KartBody.set_wall_attrs: ") + problem);
	std::fill(wall_scrape_mult.begin(), wall_scrape_mult.end(), 1.0);
	std::fill(wall_bounce_mult.begin(), wall_bounce_mult.end(), 1.0);
	for (int64_t i = 0; i < p_table.size(); i += dk::WALL_ATTR_ROW_STRIDE) {
		const size_t id = (size_t)p_table[i];
		wall_scrape_mult[id] = p_table[i + 1];
		wall_bounce_mult[id] = p_table[i + 2];
	}
}

void KartBody::dispose() {
	if (!built) {
		return;
	}
	built = false;
	cursor.unref();
	wall_hit.unref();
	for (int i = 0; i < dk::MAX_RAYS; i++) {
		hits[i].unref();
		hit_valid[i] = false;
	}
	retry_hit.unref();
}

#define KB_GUARD(m_name, m_ret) ERR_FAIL_COND_V_MSG(!built, m_ret, "KartBody." m_name ": the object is not built (use KartBody.create)")

Vector3 KartBody::get_position() const { KB_GUARD("position", Vector3()); return position; }
Basis KartBody::get_basis() const { KB_GUARD("basis", Basis()); return basis; }
Vector3 KartBody::get_up() const { KB_GUARD("up", Vector3()); return up; }
Vector3 KartBody::get_heading() const { KB_GUARD("heading", Vector3()); return -basis.get_column(2); }
Vector3 KartBody::get_velocity() const { KB_GUARD("velocity", Vector3()); return velocity; }
Vector3 KartBody::get_gravity() const { KB_GUARD("gravity", Vector3()); return gravity; }
double KartBody::get_speed() const { KB_GUARD("speed", 0.0); return speed; }
double KartBody::get_ride_offset() const { KB_GUARD("ride_offset", 0.0); return ride_offset; }
double KartBody::get_ride_velocity() const { KB_GUARD("ride_velocity", 0.0); return ride_velocity; }
bool KartBody::is_grounded() const { KB_GUARD("grounded", false); return grounded; }
int64_t KartBody::get_surface_id() const { KB_GUARD("surface_id", 0); return surface_id; }
int64_t KartBody::get_support_id() const { KB_GUARD("support_id", 0); return support_id; }
Vector3 KartBody::get_support_velocity() const { KB_GUARD("support_velocity", Vector3()); return support_velocity; }
Vector3 KartBody::get_knock() const { KB_GUARD("knock", Vector3()); return knock; }
Vector3 KartBody::get_carry() const { KB_GUARD("carry", Vector3()); return carry; }
Vector3 KartBody::get_pending_push() const { KB_GUARD("pending_push", Vector3()); return pending_push; }
double KartBody::get_bump_cooldown() const { KB_GUARD("bump_cooldown", 0.0); return bump_timer; }
double KartBody::get_pair_bump_mag(int64_t p_from) const {
	KB_GUARD("pair_bump_mag", 0.0);
	return p_from >= 0 && p_from < dk::BUMP_PAIR_SLOTS ? pair_bump_mag[(size_t)p_from] : 0.0;
}
int64_t KartBody::get_last_teleport_tick() const { KB_GUARD("last_teleport_tick", -1); return last_teleport_tick; }
bool KartBody::is_frozen() const { KB_GUARD("frozen", false); return frozen; }
void KartBody::set_frozen(bool p_frozen) {
	ERR_FAIL_COND_MSG(!built, "KartBody.set_frozen: the object is not built (use KartBody.create)");
	if (frozen && !p_frozen) {
		// Story 021 note: a FROZEN body released without a place carries from its last evaluated pose time.
		carry_resume = true;
	}
	frozen = p_frozen;
	if (!frozen) {
		falling = false;
		fall_speed = 0.0;
	}
	if (frozen) {
		speed = 0.0;
		velocity = Vector3();
		knock = Vector3();
		pending_push = Vector3();
	}
}
Vector3 KartBody::get_ground_normal() const { KB_GUARD("ground_normal", Vector3()); return ground_normal; }
int64_t KartBody::get_events() const { KB_GUARD("events", 0); return events; }
int64_t KartBody::get_ray_hit_count() const { KB_GUARD("ray_hit_count", 0); return ray_hits; }
int64_t KartBody::get_collision_calls() const { KB_GUARD("collision_calls", 0); return collision_calls; }
int64_t KartBody::get_unusable_face_count() const { KB_GUARD("unusable_face_count", 0); return unusable_face_count; }
int64_t KartBody::get_wall_sweeps() const { KB_GUARD("wall_sweeps", 0); return wall_sweeps; }
int64_t KartBody::get_wall_cap_hits() const { KB_GUARD("wall_cap_hits", 0); return wall_cap_hits; }
int64_t KartBody::get_push_budget_stops() const { KB_GUARD("push_budget_stops", 0); return push_budget_stops; }
int64_t KartBody::get_depenetrated_count() const { KB_GUARD("depenetrated_count", 0); return depenetrated_count; }
int64_t KartBody::get_depen_guard_count() const { KB_GUARD("depen_guard_count", 0); return depen_guard_count; }
bool KartBody::has_wall_contact() const { KB_GUARD("wall_contact", false); return wall_contact; }
Vector3 KartBody::get_wall_contact_normal() const { KB_GUARD("wall_contact_normal", Vector3()); return wall_contact_normal; }
int64_t KartBody::get_wall_contact_attr() const { KB_GUARD("wall_contact_attr", dogworks::WALL_ATTR_NONE); return wall_contact_attr; }
double KartBody::get_wall_first_into() const { KB_GUARD("wall_first_into", 0.0); return wall_first_into; }
double KartBody::get_wall_cooldown() const { KB_GUARD("wall_cooldown", 0.0); return wall_cooldown; }
double KartBody::get_wall_slide_time() const { KB_GUARD("wall_slide_time", 0.0); return wall_slide_time; }
double KartBody::get_turnback_rate() const { KB_GUARD("turnback_rate", 0.0); return turnback_rate; }
Vector3 KartBody::get_wall_tangent() const { KB_GUARD("wall_tangent", Vector3()); return wall_tangent; }
double KartBody::get_wall_angle() const { KB_GUARD("wall_angle", 0.0); return wall_angle; }
double KartBody::get_applied_grip() const { KB_GUARD("applied_grip", 0.0); return applied_grip; }
int64_t KartBody::get_tick() const { KB_GUARD("tick", -1); return tick; }
double KartBody::get_air_time() const { KB_GUARD("air_time", 0.0); return air_time; }
bool KartBody::is_hop_airborne() const { KB_GUARD("hop_airborne", false); return hop_airborne; }
double KartBody::get_land_airtime() const { KB_GUARD("land_airtime", 0.0); return land_airtime; }
double KartBody::get_land_impact() const { KB_GUARD("land_impact", 0.0); return land_impact; }
bool KartBody::get_land_hop_airborne() const { KB_GUARD("land_hop_airborne", false); return land_hop_airborne; }

void KartBody::clear_events() {
	ERR_FAIL_COND_MSG(!built, "KartBody.clear_events: the object is not built (use KartBody.create)");
	events = 0;
	// The landing payload goes with its bit (ADR-0003 section 8): cleared together.
	land_airtime = 0.0;
	land_impact = 0.0;
	land_hop_airborne = false;
}

PackedFloat32Array KartBody::snapshot_row() const {
	PackedFloat32Array row;
	ERR_FAIL_COND_V_MSG(!built, row, "KartBody.snapshot_row: the object is not built (use KartBody.create)");
	row.resize(rl::SNAP_STRIDE);
	write_row(row.ptrw());
	return row;
}

void KartBody::_bind_methods() {
	ClassDB::bind_static_method(get_class_static(), D_METHOD("validate_packed", "packed"), &KartBody::validate_packed);
	ClassDB::bind_static_method(get_class_static(), D_METHOD("create", "packed"), &KartBody::create);
	ClassDB::bind_static_method(get_class_static(), D_METHOD("smooth_up", "up", "target", "heading", "alpha"), &KartBody::smooth_up);
	ClassDB::bind_method(D_METHOD("place", "position", "basis"), &KartBody::place);
	ClassDB::bind_method(D_METHOD("set_gravity", "gravity"), &KartBody::set_gravity);
	ClassDB::bind_static_method(get_class_static(), D_METHOD("validate_wall_attrs", "table"), &KartBody::validate_wall_attrs);
	ClassDB::bind_method(D_METHOD("set_wall_attrs", "table"), &KartBody::set_wall_attrs);
	ClassDB::bind_method(D_METHOD("step", "intent_row", "query", "t"), &KartBody::step);
	ClassDB::bind_method(D_METHOD("dispose"), &KartBody::dispose);
	ClassDB::bind_method(D_METHOD("is_built"), &KartBody::is_built);
	ClassDB::bind_method(D_METHOD("get_position"), &KartBody::get_position);
	ClassDB::bind_method(D_METHOD("get_basis"), &KartBody::get_basis);
	ClassDB::bind_method(D_METHOD("get_up"), &KartBody::get_up);
	ClassDB::bind_method(D_METHOD("get_heading"), &KartBody::get_heading);
	ClassDB::bind_method(D_METHOD("get_velocity"), &KartBody::get_velocity);
	ClassDB::bind_method(D_METHOD("get_gravity"), &KartBody::get_gravity);
	ClassDB::bind_method(D_METHOD("get_speed"), &KartBody::get_speed);
	ClassDB::bind_method(D_METHOD("get_ride_offset"), &KartBody::get_ride_offset);
	ClassDB::bind_method(D_METHOD("get_ride_velocity"), &KartBody::get_ride_velocity);
	ClassDB::bind_method(D_METHOD("is_grounded"), &KartBody::is_grounded);
	ClassDB::bind_method(D_METHOD("get_surface_id"), &KartBody::get_surface_id);
	ClassDB::bind_method(D_METHOD("get_support_id"), &KartBody::get_support_id);
	ClassDB::bind_method(D_METHOD("get_support_velocity"), &KartBody::get_support_velocity);
	ClassDB::bind_method(D_METHOD("get_knock"), &KartBody::get_knock);
	ClassDB::bind_method(D_METHOD("get_carry"), &KartBody::get_carry);
	ClassDB::bind_method(D_METHOD("get_pending_push"), &KartBody::get_pending_push);
	ClassDB::bind_method(D_METHOD("get_bump_cooldown"), &KartBody::get_bump_cooldown);
	ClassDB::bind_method(D_METHOD("get_pair_bump_mag", "from_slot"), &KartBody::get_pair_bump_mag);
	ClassDB::bind_method(D_METHOD("get_last_teleport_tick"), &KartBody::get_last_teleport_tick);
	ClassDB::bind_method(D_METHOD("set_frozen", "frozen"), &KartBody::set_frozen);
	ClassDB::bind_method(D_METHOD("is_frozen"), &KartBody::is_frozen);
	ClassDB::bind_method(D_METHOD("get_ground_normal"), &KartBody::get_ground_normal);
	ClassDB::bind_method(D_METHOD("get_events"), &KartBody::get_events);
	ClassDB::bind_method(D_METHOD("clear_events"), &KartBody::clear_events);
	ClassDB::bind_method(D_METHOD("get_ray_hit_count"), &KartBody::get_ray_hit_count);
	ClassDB::bind_method(D_METHOD("get_tick"), &KartBody::get_tick);
	ClassDB::bind_method(D_METHOD("get_collision_calls"), &KartBody::get_collision_calls);
	ClassDB::bind_method(D_METHOD("get_unusable_face_count"), &KartBody::get_unusable_face_count);
	ClassDB::bind_method(D_METHOD("get_wall_sweeps"), &KartBody::get_wall_sweeps);
	ClassDB::bind_method(D_METHOD("get_wall_cap_hits"), &KartBody::get_wall_cap_hits);
	ClassDB::bind_method(D_METHOD("get_push_budget_stops"), &KartBody::get_push_budget_stops);
	ClassDB::bind_method(D_METHOD("get_depenetrated_count"), &KartBody::get_depenetrated_count);
	ClassDB::bind_method(D_METHOD("get_depen_guard_count"), &KartBody::get_depen_guard_count);
	ClassDB::bind_method(D_METHOD("has_wall_contact"), &KartBody::has_wall_contact);
	ClassDB::bind_method(D_METHOD("get_wall_contact_normal"), &KartBody::get_wall_contact_normal);
	ClassDB::bind_method(D_METHOD("get_wall_contact_attr"), &KartBody::get_wall_contact_attr);
	ClassDB::bind_method(D_METHOD("get_wall_first_into"), &KartBody::get_wall_first_into);
	ClassDB::bind_method(D_METHOD("get_wall_cooldown"), &KartBody::get_wall_cooldown);
	ClassDB::bind_method(D_METHOD("get_wall_slide_time"), &KartBody::get_wall_slide_time);
	ClassDB::bind_method(D_METHOD("get_turnback_rate"), &KartBody::get_turnback_rate);
	ClassDB::bind_method(D_METHOD("get_wall_tangent"), &KartBody::get_wall_tangent);
	ClassDB::bind_method(D_METHOD("get_wall_angle"), &KartBody::get_wall_angle);
	ClassDB::bind_method(D_METHOD("get_applied_grip"), &KartBody::get_applied_grip);
	ClassDB::bind_method(D_METHOD("get_air_time"), &KartBody::get_air_time);
	ClassDB::bind_method(D_METHOD("is_hop_airborne"), &KartBody::is_hop_airborne);
	ClassDB::bind_method(D_METHOD("get_land_airtime"), &KartBody::get_land_airtime);
	ClassDB::bind_method(D_METHOD("get_land_impact"), &KartBody::get_land_impact);
	ClassDB::bind_method(D_METHOD("get_land_hop_airborne"), &KartBody::get_land_hop_airborne);
	ClassDB::bind_method(D_METHOD("snapshot_row"), &KartBody::snapshot_row);
	ClassDB::bind_integer_constant(get_class_static(), "", "EV_TOOK_OFF", dk::EV_TOOK_OFF);
	ClassDB::bind_integer_constant(get_class_static(), "", "EV_LANDED", dk::EV_LANDED);
	ClassDB::bind_integer_constant(get_class_static(), "", "EV_HOP_AIRBORNE", dk::EV_HOP_AIRBORNE);
	ClassDB::bind_integer_constant(get_class_static(), "", "EV_TELEPORTED", dk::EV_TELEPORTED);
	ClassDB::bind_integer_constant(get_class_static(), "", "EV_BUMPED", dk::EV_BUMPED);
	ClassDB::bind_integer_constant(get_class_static(), "", "EV_WALL_TOUCH", dk::EV_WALL_TOUCH);
	ClassDB::bind_integer_constant(get_class_static(), "", "EV_WALL_IMPACT", dk::EV_WALL_IMPACT);
	ClassDB::bind_integer_constant(get_class_static(), "", "WALL_ATTR_ROW_STRIDE", dk::WALL_ATTR_ROW_STRIDE);
	ClassDB::bind_integer_constant(get_class_static(), "", "EV_DEPENETRATED", dk::EV_DEPENETRATED);
	ClassDB::bind_integer_constant(get_class_static(), "", "EV_DEPEN_GUARD", dk::EV_DEPEN_GUARD);
	ClassDB::bind_integer_constant(get_class_static(), "", "EV_DEPEN_MOVER", dk::EV_DEPEN_MOVER);
	ClassDB::bind_integer_constant(get_class_static(), "", "EV_WALL_FACE_UNUSABLE", dk::EV_WALL_FACE_UNUSABLE);
	ClassDB::bind_integer_constant(get_class_static(), "", "INTENT_ROW_STRIDE", dk::INTENT_ROW_STRIDE);
}
