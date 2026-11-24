#pragma once
/// KartIntent: what Driving asks of a kart body for one tick (ADR-0003 section 3, as amended by ADR-0007: an internal
/// native struct, no longer a public type). Plain data: no heap and no engine container members, so it can sit in
/// a per-slot array sized at race setup and be rewritten every tick without allocating (ADR-0007 section 4).
/// Written by the drive stage (story 011), read by the body stage (story 010); only the body mutates body state.

#include <cstddef>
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

/// One entry of the KartIntent field table: the field name and its byte offset in the struct.
struct KartIntentField {
	/// Field name as in ADR-0003 section 3.
	const char *name;
	/// offsetof() of that member: naming a member that does not exist is a compile error.
	size_t offset;
};

/// Every KartIntent field in declaration order, bound as `KartDataCheck.intent_field_names()` so a test pins the list
/// against ADR-0003 section 3. The offsets tie each name to a real member of the struct.
inline constexpr KartIntentField KART_INTENT_FIELDS[] = {
	{ "yaw_rate", offsetof(KartIntent, yaw_rate) },
	{ "target_speed", offsetof(KartIntent, target_speed) },
	{ "grip", offsetof(KartIntent, grip) },
	{ "hop", offsetof(KartIntent, hop) },
	{ "steer", offsetof(KartIntent, steer) },
	{ "throttle", offsetof(KartIntent, throttle) },
};
/// Number of entries in KART_INTENT_FIELDS.
inline constexpr int KART_INTENT_FIELD_COUNT = 6;

static_assert(std::is_trivially_copyable<KartIntent>::value, "KartIntent is plain data (no heap, no engine containers)");
static_assert(std::is_standard_layout<KartIntent>::value, "KartIntent is plain data");
static_assert(sizeof(KART_INTENT_FIELDS) / sizeof(KART_INTENT_FIELDS[0]) == KART_INTENT_FIELD_COUNT, "field table size");
// The table covers the whole struct: five doubles and the hop flag (padded to a double). A member added to the struct
// without a table entry changes the size and fails here; the offsets must also climb in declaration order.
static_assert(sizeof(KartIntent) == KART_INTENT_FIELD_COUNT * sizeof(double), "a KartIntent member is missing from KART_INTENT_FIELDS");
static_assert(offsetof(KartIntent, yaw_rate) == 0 && offsetof(KartIntent, target_speed) == sizeof(double) && offsetof(KartIntent, grip) == 2 * sizeof(double) && offsetof(KartIntent, hop) == 3 * sizeof(double) && offsetof(KartIntent, steer) == 4 * sizeof(double) && offsetof(KartIntent, throttle) == 5 * sizeof(double), "fields stay in declaration order");

} // namespace kart
} // namespace dogworks
