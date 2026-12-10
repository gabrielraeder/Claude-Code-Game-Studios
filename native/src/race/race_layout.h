#pragma once
/// RaceSim buffer layouts (core-rebuild story 068; ADR-0007 section 3). One definition for the C++ side. The GDScript
/// mirror is `src/core/race_layout.gd` (`RaceLayout`); a test pins both against the same literal numbers and against the
/// constants bound on `RaceSim`. The layouts are recorded in ADR-0003 Key Interfaces (amendment 2026-11-22, story 068).
/// Every value is a count of floats (or ints for the event headers) unless it says otherwise.

#include <cstdint>

namespace dogworks {
namespace race {

/// Setup dictionary schema version carried in `RaceSim.create(setup)` under the key `schema_version`.
constexpr int64_t SETUP_SCHEMA_VERSION = 1;
/// Most slots one race may hold (the contact mask is a 64-bit int; 32 keeps the sign bit clear).
constexpr int64_t MAX_SLOTS = 32;
/// Most per-consumer seeds in the setup data.
constexpr int64_t MAX_SEEDS = 64;
/// Largest event capacity (rows per tick) accepted at setup.
constexpr int64_t MAX_EVENT_CAPACITY = 4096;

/// Stage numbers, in call order (ADR-0007 section 3). Index into `stage_usec()`.
constexpr int STAGE_BEGIN_TICK = 0;
constexpr int STAGE_APPLY_EVENTS = 1;
constexpr int STAGE_STEP_DRIVE = 2;
constexpr int STAGE_STEP_BODIES = 3;
constexpr int STAGE_SET_REMOTE = 4;
constexpr int STAGE_STEP_CONTACT = 5;
constexpr int STAGE_PROGRESS_ITEMS_HAZARDS = 6;
constexpr int STAGE_END_TICK = 7;
/// Number of stage calls per tick (length of `stage_usec()`).
constexpr int STAGE_COUNT = 8;

/// Slot roles (`slot_roles` in the setup data), fixed at `create()`.
constexpr int ROLE_LOCAL = 0;
constexpr int ROLE_BOT = 1;
constexpr int ROLE_REMOTE = 2;

/// Driver row, one per LOCAL slot in slot order (`step_drive`): raw driver input, not KartIntent.
constexpr int DRIVER_STRIDE = 6;
constexpr int DRIVER_STEER = 0;
constexpr int DRIVER_THROTTLE = 1;
constexpr int DRIVER_BRAKE = 2;
constexpr int DRIVER_DRIFT = 3;
constexpr int DRIVER_HOP = 4;
constexpr int DRIVER_ITEM_USE = 5;

/// `snapshots()`: SNAP_STRIDE floats per slot, in slot order. Fields no system writes yet are zero.
/// Basis is three column vectors (x, y, z axes). Flags are a bitmask held in a float (exact below 2^24).
/// Amended 2026-11-24 (owner approved, story 010): stride 20 -> 22 with SNAP_SURFACE and SNAP_EVENTS appended; SNAP_TICK stays 19,
/// so the tick is no longer the last field.
/// Amended 2026-12-04 (owner decision, TD-024): stride 22 -> 30 with the eight VERSION 10 record fields appended (SNAP_GROUNDED
/// to SNAP_THROTTLE, in wire order). Fields 0 to 21 are unchanged. RaceSim writes them after contact (end_tick) and at place().
constexpr int SNAP_STRIDE = 30;
constexpr int SNAP_POS = 0;    ///< 3 floats: position
constexpr int SNAP_BASIS = 3;  ///< 9 floats: basis columns x, y, z
constexpr int SNAP_VEL = 12;   ///< 3 floats: velocity (platform-relative while carried, world-frame in the air; story 021)
constexpr int SNAP_SPEED = 15; ///< forward speed, after this tick's contact speed loss
constexpr int SNAP_FLAGS = 16; ///< bitmask of SNAP_FLAG_*
constexpr int SNAP_KNOCK = 17; ///< |knock| in m/s after this tick's contact (story 022; 0 for a remote slot or a sim without bodies)
constexpr int SNAP_STATE = 18; ///< drive state id (zero until story 011)
constexpr int SNAP_TICK = 19;  ///< tick number of this snapshot (-1 before the first tick)
constexpr int SNAP_SURFACE = 20; ///< surface id of the body (majority of the ground hits, kept while airborne, 0 at start; a float, exact below 2^24)
constexpr int SNAP_EVENTS = 21;  ///< the body's event bits since its last clear (ADR-0003 section 8: bits 0 to 6 wire, 8 to 11 local), exact below 2^24
constexpr int SNAP_GROUNDED = 22;     ///< 1.0 while the body is grounded, else 0.0 (KartBody grounded; ADR-0006 flags bit 0)
constexpr int SNAP_SINKING = 23;      ///< 1.0 while sinking, else 0.0. While FALLING or SINKING (Fall & Respawn FROZEN, story 051 part 2; ADR-0006 flags bit 1)
constexpr int SNAP_HOP_AIRBORNE = 24; ///< 1.0 while the body's flight is a hop, else 0.0 (KartBody hop_airborne; ADR-0006 flags bit 2)
constexpr int SNAP_DRIFT_STATE = 25;  ///< the DriveState drift int (ADR-0006 drift_state). Zero until Driving and Drift defines its packing
constexpr int SNAP_BOOST = 26;        ///< DriveState boost seconds remaining after this tick's countdown (ADR-0006 boost, unquantised)
constexpr int SNAP_SPIN = 27;         ///< DriveState spin seconds remaining after this tick's countdown (ADR-0006 spin, unquantised)
constexpr int SNAP_STEER = 28;        ///< KartIntent steer of this tick, after the control gating (ADR-0006 steer, unclamped)
constexpr int SNAP_THROTTLE = 29;     ///< KartIntent throttle minus brake of this tick, after the gating (ADR-0006 throttle, unclamped)
constexpr int SNAP_FLAG_TELEPORTED = 1;
constexpr int SNAP_FLAG_BUMPED = 2;
constexpr int SNAP_FLAG_HELD = 4;
constexpr int SNAP_FLAG_CONTACT_ELIGIBLE = 8;

/// `set_remote` row, one per REMOTE slot in slot order: the first REMOTE_STRIDE fields of a snapshot row
/// (position, basis, velocity, speed).
constexpr int REMOTE_STRIDE = 16;
/// `place` pose: position (3) then basis columns (9).
constexpr int PLACE_STRIDE = 12;

/// `progress()`: PROG_STRIDE floats per slot, in slot order.
constexpr int PROG_STRIDE = 4;
constexpr int PROG_DISTANCE = 0; ///< distance along the course
/// The RANKING lap, CourseProgress get_lap(): 0 on the grid, 1 after the first line crossing; a backward crossing lowers it
/// (story 051). Not laps completed: max_lap gets its own field when finish / HUD land, and lap events are edge-detected from
/// was_new_lap() in stage 7, never by diffing PROG_LAP. Remote slots: from their drawn-pose CourseProgress (story 056 may
/// replace it with the wire lap).
constexpr int PROG_LAP = 1;
constexpr int PROG_RANK = 2;     ///< 0-based rank (KartRanking, stage 7, story 051)
constexpr int PROG_FLAGS = 3;    ///< bitmask of PROG_FLAG_*
constexpr int PROG_FLAG_MOVED = 1;
constexpr int PROG_FLAG_SAFE = 2;
constexpr int PROG_FLAG_FINISHED = 4;   ///< set every tick from the finish tick on (Lap & Position 3.4; story 051 part 2)
/// Story 051 part 2 (Lap & Position GDD 3.3, O3; ADR-0003 v5 Key Interfaces): edges, set for one tick only.
constexpr int PROG_FLAG_NEW_LAP = 8;           ///< a valid forward line crossing raised max_lap this tick
constexpr int PROG_FLAG_CROSSING_REFUSED = 16; ///< a refused line crossing while no wrapped respawn is pending
constexpr int PROG_FLAG_REFUSED_WRAP = 32;     ///< a refused line crossing after a wrapped respawn (story 032 note: not a cheat)
constexpr int PROG_FLAG_RESPAWNED = 64;        ///< Fall & Respawn respawned the kart this tick (never for a remote slot)
/// `lap_state()`: LAP_STRIDE ints per slot, in slot order (Lap & Position GDD 3.8, O11; ADR-0007 v2.2 section 3).
constexpr int LAP_STRIDE = 3;
constexpr int LAP_MAX_LAP = 0;     ///< the highest lap reached (CourseProgress max_lap)
constexpr int LAP_FINISH_TICK = 1; ///< the tick of the finishing crossing, -1 while racing
constexpr int LAP_START_TICK = 2;  ///< the tick max_lap last rose, -1 on the grid
/// Schema version of RespawnTuning.pack_native(), checked by RaceSim.configure_respawn (ADR-0007 v2.2 section 3).
constexpr int RESPAWN_SCHEMA_VERSION = 1;
/// Largest lap count configure_laps accepts: max_lap reaches lap_count + 1 and the wire lap is a u8. A format bound, not tuning.
constexpr int MAX_LAP_COUNT = 254;

/// Event pair: `event_headers()` rows of EVENT_HEADER_STRIDE ints, and `event_payload()` floats.
/// A header row is slot, kind and the payload offset (a float index into `event_payload()`).
constexpr int EVENT_HEADER_STRIDE = 3;
constexpr int EVENT_SLOT = 0;
constexpr int EVENT_KIND = 1;
constexpr int EVENT_PAYLOAD_OFFSET = 2;
/// Event kinds and their payload (floats):
///  KNOCK    (6): knock impulse x, y, z (the victim's share, world frame), strength (0..1), from slot, pose tick. The same row
///                in both directions: an event `step_contact` emits for a remote victim, and a received bump `apply_events` applies
///                (header slot = the victim, `to_slot`). Amended 2026-12-04 (owner approved, story 023): 4 -> 6 floats; field 3 is the
///                strength ADR-0003 section 8 and the ADR-0006 BUMP carry (the victim applies its own bump_speed_loss), not a speed loss.
///  PICKUP   (1): item id (from the GDScript odds roll).
///  ITEM_HIT (2): item id, source slot (the hit confirmation).
constexpr int EVENT_KIND_KNOCK = 1;
constexpr int EVENT_KIND_PICKUP = 2;
constexpr int EVENT_KIND_ITEM_HIT = 3;
constexpr int EVENT_PAYLOAD_KNOCK = 6;
constexpr int EVENT_PAYLOAD_PICKUP = 1;
constexpr int EVENT_PAYLOAD_ITEM_HIT = 2;
/// Largest payload of any kind: the payload buffer holds capacity x this many floats.
constexpr int EVENT_PAYLOAD_MAX = 6;
/// Field offsets inside one event's payload, per kind (the meaning of each float).
constexpr int EVENT_KNOCK_X = 0;           ///< KNOCK: knock impulse x (m/s)
constexpr int EVENT_KNOCK_Y = 1;           ///< KNOCK: knock impulse y (m/s)
constexpr int EVENT_KNOCK_Z = 2;           ///< KNOCK: knock impulse z (m/s)
constexpr int EVENT_KNOCK_STRENGTH = 3;    ///< KNOCK: strength, closing / bump_full_impact_speed clamped to [0, 1]
constexpr int EVENT_KNOCK_FROM = 4;        ///< KNOCK: the slot of the kart that hit (a whole number; the max-merge key)
constexpr int EVENT_KNOCK_TICK = 5;        ///< KNOCK: the pose tick on the victim's timeline (a whole number, exact below 2^24)
constexpr int EVENT_PICKUP_ITEM = 0;       ///< PICKUP: item id
constexpr int EVENT_ITEM_HIT_ITEM = 0;     ///< ITEM_HIT: item id
constexpr int EVENT_ITEM_HIT_SOURCE = 1;   ///< ITEM_HIT: source slot
/// KNOCK pose ticks are in [0, EVENT_TICK_LIMIT): every whole number below 2^24 is exact in a float payload (story 023
/// revise, LP2). `apply_events` refuses a tick outside it; `step_contact` clamps the tick it emits into it. Native only.
constexpr int64_t EVENT_TICK_LIMIT = int64_t(1) << 24;

/// Payload float count of an event kind, or -1 for an unknown kind.
constexpr int payload_floats(int64_t p_kind) {
	return p_kind == EVENT_KIND_KNOCK ? EVENT_PAYLOAD_KNOCK : p_kind == EVENT_KIND_PICKUP ? EVENT_PAYLOAD_PICKUP : p_kind == EVENT_KIND_ITEM_HIT ? EVENT_PAYLOAD_ITEM_HIT : -1;
}

// The layout pins on the C++ side: changing a number here fails the build until the amendment and the mirror change.
static_assert(SETUP_SCHEMA_VERSION == 1 && MAX_SLOTS == 32 && STAGE_COUNT == 8, "setup/stage layout");
static_assert(DRIVER_STRIDE == 6 && DRIVER_ITEM_USE == 5, "driver row layout");
static_assert(SNAP_STRIDE == 30 && SNAP_BASIS == 3 && SNAP_VEL == 12 && SNAP_SPEED == 15 && SNAP_FLAGS == 16 && SNAP_TICK == 19 && SNAP_SURFACE == 20 && SNAP_EVENTS == 21, "snapshot layout");
static_assert(SNAP_GROUNDED == 22 && SNAP_SINKING == 23 && SNAP_HOP_AIRBORNE == 24 && SNAP_DRIFT_STATE == 25 && SNAP_BOOST == 26 && SNAP_SPIN == 27 && SNAP_STEER == 28 && SNAP_THROTTLE == 29, "snapshot layout, TD-024 fields");
static_assert(REMOTE_STRIDE == SNAP_SPEED + 1 && PLACE_STRIDE == 12, "remote and place layout");
static_assert(PROG_STRIDE == 4 && PROG_FLAGS == 3, "progress layout");
static_assert(EVENT_HEADER_STRIDE == 3 && EVENT_PAYLOAD_MAX == 6 && EVENT_PAYLOAD_KNOCK == 6 && payload_floats(EVENT_KIND_ITEM_HIT) == 2, "event layout");
static_assert(EVENT_PAYLOAD_MAX >= EVENT_PAYLOAD_KNOCK && EVENT_PAYLOAD_MAX >= EVENT_PAYLOAD_PICKUP && EVENT_PAYLOAD_MAX >= EVENT_PAYLOAD_ITEM_HIT, "payload buffer is wide enough for every kind");
static_assert(EVENT_KNOCK_STRENGTH == 3 && EVENT_KNOCK_FROM == 4 && EVENT_KNOCK_TICK + 1 == EVENT_PAYLOAD_KNOCK && EVENT_PICKUP_ITEM + 1 == EVENT_PAYLOAD_PICKUP && EVENT_ITEM_HIT_SOURCE + 1 == EVENT_PAYLOAD_ITEM_HIT, "payload fields fill their kind");
static_assert(MAX_SLOTS <= 62, "slot masks are non-negative 64-bit ints: slot bits stay below the sign bit");
static_assert(SNAP_GROUNDED == SNAP_EVENTS + 1 && SNAP_SINKING == SNAP_GROUNDED + 1 && SNAP_HOP_AIRBORNE == SNAP_SINKING + 1 && SNAP_DRIFT_STATE == SNAP_HOP_AIRBORNE + 1 && SNAP_BOOST == SNAP_DRIFT_STATE + 1 && SNAP_SPIN == SNAP_BOOST + 1 && SNAP_STEER == SNAP_SPIN + 1 && SNAP_THROTTLE == SNAP_STEER + 1 && SNAP_THROTTLE + 1 == SNAP_STRIDE, "TD-024 fields are contiguous and end the row");
static_assert(SNAP_SURFACE == SNAP_TICK + 1 && SNAP_EVENTS == SNAP_SURFACE + 1 && SNAP_VEL == SNAP_BASIS + 9 && SNAP_BASIS == SNAP_POS + 3 && SNAP_SPEED == SNAP_VEL + 3, "snapshot fields are contiguous");
static_assert(SNAP_FLAGS == SNAP_SPEED + 1 && SNAP_KNOCK == SNAP_FLAGS + 1 && SNAP_STATE == SNAP_KNOCK + 1 && SNAP_TICK == SNAP_STATE + 1, "snapshot tail is contiguous");
static_assert(PLACE_STRIDE == 3 + 9, "place pose is position then basis");
static_assert((SNAP_FLAG_TELEPORTED | SNAP_FLAG_BUMPED | SNAP_FLAG_HELD | SNAP_FLAG_CONTACT_ELIGIBLE) < (1 << 24), "flags stay exact in a float");
static_assert((PROG_FLAG_MOVED | PROG_FLAG_SAFE | PROG_FLAG_FINISHED | PROG_FLAG_NEW_LAP | PROG_FLAG_CROSSING_REFUSED | PROG_FLAG_REFUSED_WRAP | PROG_FLAG_RESPAWNED) < (1 << 24), "progress flags stay exact in a float");

} // namespace race
} // namespace dogworks
