#pragma once
/// KartIntent: what Driving asks of a kart body for one tick (ADR-0003 section 3, as amended by ADR-0007: an internal
/// native struct, no longer a public type). Plain data: no Variant, no String, no Dictionary, no heap, so it can sit in
/// a per-slot array sized at race setup and be rewritten every tick without allocating (ADR-0007 section 4).
/// Written by the drive stage (story 011), read by the body stage (story 010); only the body mutates body state.

#include <type_traits>

namespace dogworks {
namespace kart {

/// One tick of driving intent. Scalars are double (ADR-0007 section 4). Every field is a value for this tick only.
struct KartIntent {
	/// Yaw rate in rad/s about the body's up. Driving picks the ground or the air rate from the snapshot.
	double yaw_rate = 0.0;
	/// Signed target speed in m/s along the heading.
	double target_speed = 0.0;
	/// Lateral grip rate in 1/s: the body lerps the velocity toward heading x speed at clamp(grip x dt, 0, 1).
	double grip = 0.0;
	/// Explicit hop takeoff request (ADR-0003 GDD P9). Acts only when the vehicle's hop_speed is above 0.
	bool hop = false;
	/// Steer in [-1, 1], passed through to the snapshot for audio and visuals.
	double steer = 0.0;
	/// Throttle minus brake in [-1, 1], passed through to the snapshot.
	double throttle = 0.0;

	/// Puts every field back to its neutral value (no turn, no speed target, no hop).
	void reset() { *this = KartIntent(); }
};

/// Field names of KartIntent in declaration order, bound as `KartDataCheck.intent_field_names()` so a test pins the
/// list against ADR-0003 section 3.
constexpr const char *KART_INTENT_FIELDS[] = { "yaw_rate", "target_speed", "grip", "hop", "steer", "throttle" };
/// Number of entries in KART_INTENT_FIELDS.
constexpr int KART_INTENT_FIELD_COUNT = 6;

static_assert(std::is_trivially_copyable<KartIntent>::value, "KartIntent is plain data (no heap, no Variant)");
static_assert(std::is_standard_layout<KartIntent>::value, "KartIntent is plain data");
static_assert(sizeof(KART_INTENT_FIELDS) / sizeof(KART_INTENT_FIELDS[0]) == KART_INTENT_FIELD_COUNT, "field name list");

} // namespace kart
} // namespace dogworks
