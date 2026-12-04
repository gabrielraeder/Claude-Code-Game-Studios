#include "kart/kart_contact_solver.h"

#include "kart/kart_body.h"

#include <algorithm>
#include <cmath>

using godot::KartBody;
using godot::Ref;
using godot::Vector3;

namespace dogworks {
namespace kart {

void KartContactSolver::configure(double p_max_reach, double p_broadphase_margin, double p_bot_push_mult) {
	window_ = 2.0 * p_max_reach + p_broadphase_margin;
	bot_push_mult = p_bot_push_mult;
}

double KartContactSolver::window() const {
	return window_;
}

void KartContactSolver::set_broadphase(bool p_enabled) {
	broadphase = p_enabled;
}

void KartContactSolver::set_lap_length(double p_lap_length) {
	lap_length = p_lap_length > 0.0 && std::isfinite(p_lap_length) ? p_lap_length : 0.0;
}

int64_t KartContactSolver::candidates() const {
	return candidates_;
}

int64_t KartContactSolver::hits() const {
	return hits_;
}

// PER_TICK_BEGIN
namespace {
double dot3(const double a[3], const double b[3]) {
	return a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
}
double clamp01(double v) {
	return v < 0.0 ? 0.0 : (v > 1.0 ? 1.0 : v);
}
/// `p_v` with its component along unit `p_up` removed, normalised; zero when nothing is left.
Vector3 flat_unit(const Vector3 &p_v, const Vector3 &p_up) {
	const Vector3 flat = p_v - p_up * p_v.dot(p_up);
	const double len = flat.length();
	return len > CONTACT_NORMAL_EPSILON ? flat / (real_t)len : Vector3();
}
} // namespace

void KartContactSolver::closest_segment_points(const double p_p1[3], const double p_q1[3], const double p_p2[3], const double p_q2[3], double r_c1[3], double r_c2[3]) {
	double d1[3], d2[3], r[3];
	for (int k = 0; k < 3; k++) {
		d1[k] = p_q1[k] - p_p1[k];
		d2[k] = p_q2[k] - p_p2[k];
		r[k] = p_p1[k] - p_p2[k];
	}
	const double a = dot3(d1, d1);
	const double e = dot3(d2, d2);
	const double f = dot3(d2, r);
	double s = 0.0;
	double t = 0.0;
	if (a <= CONTACT_SEGMENT_EPSILON && e <= CONTACT_SEGMENT_EPSILON) {
		s = 0.0;
		t = 0.0;
	} else if (a <= CONTACT_SEGMENT_EPSILON) {
		t = clamp01(f / e);
	} else {
		const double c = dot3(d1, r);
		if (e <= CONTACT_SEGMENT_EPSILON) {
			s = clamp01(-c / a);
		} else {
			const double b = dot3(d1, d2);
			const double denom = a * e - b * b;
			s = denom > 0.0 ? clamp01((b * f - c * e) / denom) : 0.0;
			t = (b * s + f) / e;
			if (t < 0.0) {
				t = 0.0;
				s = clamp01(-c / a);
			} else if (t > 1.0) {
				t = 1.0;
				s = clamp01((b - c) / a);
			}
		}
	}
	for (int k = 0; k < 3; k++) {
		r_c1[k] = p_p1[k] + d1[k] * s;
		r_c2[k] = p_p2[k] + d2[k] * t;
	}
}

void KartContactSolver::begin() {
	count = 0;
	candidates_ = 0;
	hits_ = 0;
	pairs.fill(0);
}

void KartContactSolver::capture(int64_t p_slot, const KartBody &p_body, double p_distance, bool p_bot) {
	if (p_slot < 0 || p_slot >= CONTACT_MAX_KARTS || count >= CONTACT_MAX_KARTS) {
		return;
	}
	Kart &k = karts[(size_t)p_slot];
	const VehicleParams &v = p_body.vehicle_params();
	k.position = p_body.contact_position();
	k.up = p_body.contact_up();
	k.heading = flat_unit(p_body.contact_heading(), k.up);
	k.right = k.heading.cross(k.up);
	k.velocity = p_body.contact_velocity();
	k.half_length = v.bump_half_length;
	k.radius = v.bump_radius;
	k.push_mult = v.bump_push_mult;
	k.restitution = v.bump_restitution;
	k.max_height_diff = v.bump_max_height_diff;
	k.full_impact_speed = v.bump_full_impact_speed;
	k.bot = p_bot;
	k.key_valid = std::isfinite(p_distance);
	double key = k.key_valid ? p_distance : 0.0;
	if (k.key_valid && lap_length > 0.0) {
		key = std::fmod(key, lap_length);
		if (key < 0.0) {
			key += lap_length;
		}
	}
	k.key = key;
	order[(size_t)count] = p_slot;
	count++;
}

void KartContactSolver::mark(int64_t p_a, int64_t p_b) {
	const int64_t lo = p_a < p_b ? p_a : p_b;
	const int64_t hi = p_a < p_b ? p_b : p_a;
	pairs[(size_t)lo] |= (uint64_t)1 << hi;
}

uint64_t KartContactSolver::resolve(Ref<KartBody> *p_bodies) {
	// Broadphase (GDD 3.1.11, 4.17): insertion sort by (course distance, slot), then a sweep within the window, plus the wrap at
	// the lap end; a kart with invalid progress tests against all. With the broadphase off every captured pair is a candidate.
	for (int a = 1; a < count; a++) {
		const int64_t s = order[(size_t)a];
		int b = a - 1;
		while (b >= 0 && (karts[(size_t)order[(size_t)b]].key > karts[(size_t)s].key || (karts[(size_t)order[(size_t)b]].key == karts[(size_t)s].key && order[(size_t)b] > s))) {
			order[(size_t)b + 1] = order[(size_t)b];
			b--;
		}
		order[(size_t)b + 1] = s;
	}
	for (int a = 0; a < count; a++) {
		const Kart &ka = karts[(size_t)order[(size_t)a]];
		for (int b = a + 1; b < count; b++) {
			const Kart &kb = karts[(size_t)order[(size_t)b]];
			if (!broadphase || !ka.key_valid || !kb.key_valid || kb.key - ka.key <= window_) {
				mark(order[(size_t)a], order[(size_t)b]);
			} else if (ka.key_valid && kb.key_valid && lap_length > 0.0 && ka.key + lap_length - kb.key <= window_) {
				// Across the lap end: the front of the sorted list is close to its back.
				mark(order[(size_t)a], order[(size_t)b]);
			}
		}
	}
	// Narrow phase in ascending (i, j) slot order, against the captured (pre-contact) values only.
	uint64_t bumped = 0;
	for (int64_t i = 0; i < CONTACT_MAX_KARTS; i++) {
		uint64_t mask = pairs[(size_t)i];
		for (int64_t j = i + 1; mask != 0 && j < CONTACT_MAX_KARTS; j++) {
			if ((mask & ((uint64_t)1 << j)) == 0) {
				continue;
			}
			mask &= ~((uint64_t)1 << j);
			candidates_++;
			hits_ += resolve_pair(i, j, p_bodies, bumped) ? 1 : 0;
		}
	}
	return bumped;
}

bool KartContactSolver::resolve_pair(int64_t p_i, int64_t p_j, Ref<KartBody> *p_bodies, uint64_t &r_bumped) {
	const Kart &a = karts[(size_t)p_i];
	const Kart &b = karts[(size_t)p_j];
	// Vertical gate (GDD 3.1.11, P8 frozen rule): the separation along kart i's up against the smaller of the two values.
	const Vector3 up = a.up;
	const double h = (double)(b.position - a.position).dot(up);
	const double gate = std::min(a.max_height_diff, b.max_height_diff);
	if (std::abs(h) > gate) {
		return false;
	}
	// Segments on kart i's up plane: kart j's centre is brought onto that plane, so the distance and the normal are flat.
	const Vector3 bc = b.position - up * (real_t)h;
	const Vector3 bh = flat_unit(b.heading, up);
	const double p1[3] = { (double)a.position.x - (double)a.heading.x * a.half_length, (double)a.position.y - (double)a.heading.y * a.half_length, (double)a.position.z - (double)a.heading.z * a.half_length };
	const double q1[3] = { (double)a.position.x + (double)a.heading.x * a.half_length, (double)a.position.y + (double)a.heading.y * a.half_length, (double)a.position.z + (double)a.heading.z * a.half_length };
	const double p2[3] = { (double)bc.x - (double)bh.x * b.half_length, (double)bc.y - (double)bh.y * b.half_length, (double)bc.z - (double)bh.z * b.half_length };
	const double q2[3] = { (double)bc.x + (double)bh.x * b.half_length, (double)bc.y + (double)bh.y * b.half_length, (double)bc.z + (double)bh.z * b.half_length };
	double ca[3];
	double cb[3];
	closest_segment_points(p1, q1, p2, q2, ca, cb);
	double diff[3] = { ca[0] - cb[0], ca[1] - cb[1], ca[2] - cb[2] };
	const double along = diff[0] * up.x + diff[1] * up.y + diff[2] * up.z;
	for (int k = 0; k < 3; k++) {
		diff[k] -= along * (double)up[k];
	}
	const double dist = std::sqrt(dot3(diff, diff));
	const double reach = a.radius + b.radius;
	if (dist >= reach) {
		return false;
	}
	// GDD 4.14: n is the unit contact normal on the up plane, from b to a.
	// GDD E-22 (owner 2026-12-04): segments that cross or coincide fall back to the centres' offset on kart i's up plane, and
	// only centres that also coincide fall back to kart i's right axis.
	Vector3 n = a.right;
	if (dist > CONTACT_NORMAL_EPSILON) {
		n = Vector3((real_t)(diff[0] / dist), (real_t)(diff[1] / dist), (real_t)(diff[2] / dist));
	} else {
		const Vector3 centres = a.position - bc;
		const Vector3 flat = centres - up * centres.dot(up);
		const double flat_len = flat.length();
		if (flat_len > CONTACT_NORMAL_EPSILON) {
			n = flat / (real_t)flat_len;
		}
	}
	// Push weights (frozen _push_of): bump_push_mult, x bot_push_mult for a bot against a human.
	const double wa = a.push_mult * (a.bot && !b.bot ? bot_push_mult : 1.0);
	const double wb = b.push_mult * (b.bot && !a.bot ? bot_push_mult : 1.0);
	const double share_a = wb / std::max(wa + wb, CONTACT_WEIGHT_EPSILON);
	const double overlap = reach - dist;
	KartBody &body_a = *p_bodies[p_i].ptr();
	KartBody &body_b = *p_bodies[p_j].ptr();
	// Separation into pending_push (GDD 4.15), never position: it is swept with the next tick's motion.
	body_a.add_pending_push(n * (real_t)(overlap * share_a));
	body_b.add_pending_push(n * (real_t)(-overlap * (1.0 - share_a)));
	// Knock and speed loss only when closing (GDD 4.14), each kart with its own restitution and full-impact speed (P4 frozen).
	const double closing = (double)(a.velocity - b.velocity).dot(n);
	if (closing < 0.0) {
		const double strength_a = std::max(0.0, std::min(1.0, -closing / a.full_impact_speed));
		const double strength_b = std::max(0.0, std::min(1.0, -closing / b.full_impact_speed));
		if (body_a.take_bump(n * (real_t)(-closing * share_a * (1.0 + a.restitution)), strength_a)) {
			r_bumped |= (uint64_t)1 << p_i;
		}
		if (body_b.take_bump(n * (real_t)(closing * (1.0 - share_a) * (1.0 + b.restitution)), strength_b)) {
			r_bumped |= (uint64_t)1 << p_j;
		}
	}
	return true;
}
// PER_TICK_END

} // namespace kart
} // namespace dogworks
