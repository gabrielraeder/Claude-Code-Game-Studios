#include "race/race_sim.h"

#include "core/dogworks_core.h"
#include "core/stage_clock.h"
#include "race/kart_ranking.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/error_macros.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>

#include <algorithm>
#include <cmath>
#include <cstring>
#include <limits>

using namespace godot;
namespace rl = dogworks::race;
namespace dk = dogworks::kart;

static_assert(rl::MAX_SLOTS <= dk::CONTACT_MAX_KARTS, "the contact solver holds every slot");
static_assert(rl::MAX_SLOTS <= dk::BUMP_PAIR_SLOTS, "the bump pair memory holds every other slot");

namespace {
/// Every built RaceSim, for `live_count()` and the hot-reload release. Touched only in create(), dispose(), the
/// destructor and release_all() (load time, main thread), never per tick.
std::vector<RaceSim *> &owners() {
	static std::vector<RaceSim *> list;
	return list;
}

} // namespace

// The small per-tick helpers (A4): tools/core_greps.sh scans this region like the stage region below.
// PER_TICK_BEGIN
namespace {
using dogworks::now_usec;

/// True when every one of `p_count` floats is finite.
bool all_finite(const float *p_values, int64_t p_count) {
	for (int64_t i = 0; i < p_count; i++) {
		if (!std::isfinite(p_values[i])) {
			return false;
		}
	}
	return true;
}

/// Reads a basis from three consecutive column vectors.
Basis basis_from(const float *p_columns) {
	return Basis(Vector3(p_columns[0], p_columns[1], p_columns[2]), Vector3(p_columns[3], p_columns[4], p_columns[5]), Vector3(p_columns[6], p_columns[7], p_columns[8]));
}
} // namespace
// PER_TICK_END

namespace {
/// Checks one setup key: present and of the Variant type `p_type`. Appends nothing and returns "" when fine.
String check_key(const Dictionary &p_dict, const String &p_key, Variant::Type p_type) {
	if (!p_dict.has(p_key)) {
		return String("setup.") + p_key + ": missing key";
	}
	const Variant value = p_dict.get(p_key, Variant());
	if (value.get_type() != p_type) {
		return String("setup.") + p_key + ": wrong type (expected " + Variant::get_type_name(p_type) + ", got " + Variant::get_type_name(value.get_type()) + ")";
	}
	return String();
}

/// The KartBody setup Dictionary of one slot. Load time only (allocates).
Dictionary body_packed(const Variant &p_vehicle, const Variant &p_config) {
	Dictionary packed;
	packed["vehicle"] = p_vehicle;
	packed["config"] = p_config;
	return packed;
}

/// The DriveState setup Dictionary of one slot. Load time only (allocates).
Dictionary drive_packed(const Variant &p_vehicle, const Variant &p_surfaces, bool p_mirror = false) {
	Dictionary packed;
	packed["vehicle"] = p_vehicle;
	packed["surfaces"] = p_surfaces;
	// Story 050 (story 020 owner decision): the course mirror flips the rubble wobble sign. Absent when false, so an
	// unmirrored setup is the same Dictionary as before.
	if (p_mirror) {
		packed["mirror"] = true;
	}
	return packed;
}

/// "" when the optional body keys of `p_packed` are absent or all valid, otherwise one message naming the key or the slot.
/// The wall table (`walls`, TD-020) is checked whole by KartBody::validate_wall_attrs and against every slot's vehicle by the
/// per-vehicle E-24 check set_wall_attrs runs, so create() never meets a set_wall_attrs refusal after it has built a body.
/// `p_roles` are the already validated slot roles. Load time only.
String body_setup_problem(const Dictionary &p_packed, const PackedInt32Array &p_roles) {
	const bool any = p_packed.has("slot_vehicles") || p_packed.has("config") || p_packed.has("surfaces") || p_packed.has("walls") || p_packed.has("query");
	if (!any) {
		return String();
	}
	String problem = check_key(p_packed, "slot_vehicles", Variant::ARRAY);
	if (problem.is_empty()) {
		problem = check_key(p_packed, "config", Variant::DICTIONARY);
	}
	if (problem.is_empty()) {
		problem = check_key(p_packed, "surfaces", Variant::DICTIONARY);
	}
	if (problem.is_empty()) {
		problem = check_key(p_packed, "walls", Variant::PACKED_FLOAT64_ARRAY);
	}
	if (problem.is_empty()) {
		problem = check_key(p_packed, "query", Variant::OBJECT);
	}
	if (!problem.is_empty()) {
		return problem + " (the body keys slot_vehicles, config, surfaces, walls and query come together)";
	}
	const Variant query_value = p_packed.get("query", Variant());
	Object *query_object = query_value.get_validated_object();
	CollisionQuery *query = Object::cast_to<CollisionQuery>(query_object);
	if (query == nullptr || !query->is_built()) {
		return "setup.query: must be a built CollisionQuery";
	}
	const Array vehicles = p_packed.get("slot_vehicles", Variant());
	if (vehicles.size() != p_roles.size()) {
		return String("setup.slot_vehicles: needs one entry per slot (") + String::num_int64(p_roles.size()) + "), got " + String::num_int64(vehicles.size());
	}
	const PackedFloat64Array walls = p_packed.get("walls", Variant());
	problem = KartBody::validate_wall_attrs(walls);
	if (!problem.is_empty()) {
		return String("setup.walls: ") + problem;
	}
	const Variant config = p_packed.get("config", Variant());
	const Variant surfaces = p_packed.get("surfaces", Variant());
	for (int64_t i = 0; i < vehicles.size(); i++) {
		const Variant vehicle = vehicles[i];
		const String where = String("setup.slot_vehicles[") + String::num_int64(i) + "]: ";
		if (p_roles[i] == rl::ROLE_REMOTE) {
			// Story 023 (owner 2026-12-04): null, or a vehicle that gives the remote kart its contact shape (no body is built).
			if (vehicle.get_type() == Variant::NIL) {
				continue;
			}
			if (vehicle.get_type() != Variant::DICTIONARY) {
				return where + String("a remote slot takes null or a VehicleStats.pack_native() Dictionary (its contact shape)");
			}
			problem = dk::parse_vehicle(vehicle, nullptr);
			if (!problem.is_empty()) {
				return where + problem;
			}
			continue;
		}
		if (vehicle.get_type() != Variant::DICTIONARY) {
			return where + String("must be a VehicleStats.pack_native() Dictionary");
		}
		problem = KartBody::validate_packed(body_packed(vehicle, config));
		if (problem.is_empty()) {
			problem = DriveState::validate_packed(drive_packed(vehicle, surfaces));
		}
		if (problem.is_empty()) {
			// The vehicle is valid here (KartBody::validate_packed parsed it), so parse_vehicle fills `params`.
			dk::VehicleParams params;
			dk::parse_vehicle(vehicle, &params);
			problem = KartBody::scrape_factor_problem_for(params, walls);
			if (!problem.is_empty()) {
				problem = String("setup.walls: ") + problem;
			}
		}
		if (!problem.is_empty()) {
			return where + problem;
		}
	}
	return String();
}
} // namespace

// Stage-order guard: refused in debug and release builds (ADR-0007 section 3), state untouched.
#define RS_GUARD_BUILT(m_name) ERR_FAIL_COND_MSG(!built, "RaceSim." m_name ": the object is not built (use RaceSim.create)")
#define RS_GUARD_PHASE(m_name, m_phase) ERR_FAIL_COND_MSG(phase != (m_phase), "RaceSim." m_name ": stage called out of order")

void RaceSim::_bind_methods() {
#define RS_CONST(m_name) ClassDB::bind_integer_constant(get_class_static(), StringName(), #m_name, rl::m_name)
	RS_CONST(SETUP_SCHEMA_VERSION);
	RS_CONST(MAX_SLOTS);
	RS_CONST(MAX_SEEDS);
	RS_CONST(MAX_EVENT_CAPACITY);
	RS_CONST(STAGE_BEGIN_TICK);
	RS_CONST(STAGE_APPLY_EVENTS);
	RS_CONST(STAGE_STEP_DRIVE);
	RS_CONST(STAGE_STEP_BODIES);
	RS_CONST(STAGE_SET_REMOTE);
	RS_CONST(STAGE_STEP_CONTACT);
	RS_CONST(STAGE_PROGRESS_ITEMS_HAZARDS);
	RS_CONST(STAGE_END_TICK);
	RS_CONST(STAGE_COUNT);
	RS_CONST(ROLE_LOCAL);
	RS_CONST(ROLE_BOT);
	RS_CONST(ROLE_REMOTE);
	RS_CONST(DRIVER_STRIDE);
	RS_CONST(DRIVER_STEER);
	RS_CONST(DRIVER_THROTTLE);
	RS_CONST(DRIVER_BRAKE);
	RS_CONST(DRIVER_DRIFT);
	RS_CONST(DRIVER_HOP);
	RS_CONST(DRIVER_ITEM_USE);
	RS_CONST(SNAP_STRIDE);
	RS_CONST(SNAP_POS);
	RS_CONST(SNAP_BASIS);
	RS_CONST(SNAP_VEL);
	RS_CONST(SNAP_SPEED);
	RS_CONST(SNAP_FLAGS);
	RS_CONST(SNAP_KNOCK);
	RS_CONST(SNAP_STATE);
	RS_CONST(SNAP_TICK);
	RS_CONST(SNAP_SURFACE);
	RS_CONST(SNAP_EVENTS);
	RS_CONST(SNAP_GROUNDED);
	RS_CONST(SNAP_SINKING);
	RS_CONST(SNAP_HOP_AIRBORNE);
	RS_CONST(SNAP_DRIFT_STATE);
	RS_CONST(SNAP_BOOST);
	RS_CONST(SNAP_SPIN);
	RS_CONST(SNAP_STEER);
	RS_CONST(SNAP_THROTTLE);
	RS_CONST(SNAP_FLAG_TELEPORTED);
	RS_CONST(SNAP_FLAG_BUMPED);
	RS_CONST(SNAP_FLAG_HELD);
	RS_CONST(SNAP_FLAG_CONTACT_ELIGIBLE);
	RS_CONST(REMOTE_STRIDE);
	RS_CONST(PLACE_STRIDE);
	RS_CONST(PROG_STRIDE);
	RS_CONST(PROG_DISTANCE);
	RS_CONST(PROG_LAP);
	RS_CONST(PROG_RANK);
	RS_CONST(PROG_FLAGS);
	RS_CONST(PROG_FLAG_MOVED);
	RS_CONST(PROG_FLAG_SAFE);
	RS_CONST(PROG_FLAG_FINISHED);
	RS_CONST(PROG_FLAG_NEW_LAP);
	RS_CONST(PROG_FLAG_CROSSING_REFUSED);
	RS_CONST(PROG_FLAG_REFUSED_WRAP);
	RS_CONST(PROG_FLAG_RESPAWNED);
	RS_CONST(LAP_STRIDE);
	RS_CONST(LAP_MAX_LAP);
	RS_CONST(LAP_FINISH_TICK);
	RS_CONST(LAP_START_TICK);
	RS_CONST(EVENT_HEADER_STRIDE);
	RS_CONST(EVENT_SLOT);
	RS_CONST(EVENT_KIND);
	RS_CONST(EVENT_PAYLOAD_OFFSET);
	RS_CONST(EVENT_KIND_KNOCK);
	RS_CONST(EVENT_KIND_PICKUP);
	RS_CONST(EVENT_KIND_ITEM_HIT);
	RS_CONST(EVENT_PAYLOAD_KNOCK);
	RS_CONST(EVENT_PAYLOAD_PICKUP);
	RS_CONST(EVENT_PAYLOAD_ITEM_HIT);
	RS_CONST(EVENT_PAYLOAD_MAX);
	RS_CONST(EVENT_KNOCK_X);
	RS_CONST(EVENT_KNOCK_Y);
	RS_CONST(EVENT_KNOCK_Z);
	RS_CONST(EVENT_KNOCK_STRENGTH);
	RS_CONST(EVENT_KNOCK_FROM);
	RS_CONST(EVENT_KNOCK_TICK);
	RS_CONST(EVENT_PICKUP_ITEM);
	RS_CONST(EVENT_ITEM_HIT_ITEM);
	RS_CONST(EVENT_ITEM_HIT_SOURCE);
#undef RS_CONST

	ClassDB::bind_static_method(get_class_static(), D_METHOD("validate_packed", "setup"), &RaceSim::validate_packed);
	ClassDB::bind_static_method(get_class_static(), D_METHOD("create", "setup"), &RaceSim::create);
	ClassDB::bind_static_method(get_class_static(), D_METHOD("live_count"), &RaceSim::live_count);
	ClassDB::bind_method(D_METHOD("is_built"), &RaceSim::is_built);
	ClassDB::bind_method(D_METHOD("dispose"), &RaceSim::dispose);

	ClassDB::bind_method(D_METHOD("begin_tick", "tick"), &RaceSim::begin_tick);
	ClassDB::bind_method(D_METHOD("apply_events", "headers", "payload"), &RaceSim::apply_events);
	ClassDB::bind_method(D_METHOD("step_drive", "driver_input_packed"), &RaceSim::step_drive);
	ClassDB::bind_method(D_METHOD("step_bodies"), &RaceSim::step_bodies);
	ClassDB::bind_method(D_METHOD("set_remote", "remote_snaps_packed", "contact_eligible_mask", "teleported_mask"), &RaceSim::set_remote, DEFVAL(0));
	ClassDB::bind_method(D_METHOD("step_contact"), &RaceSim::step_contact);
	ClassDB::bind_method(D_METHOD("step_progress_items_hazards"), &RaceSim::step_progress_items_hazards);
	ClassDB::bind_method(D_METHOD("end_tick"), &RaceSim::end_tick);
	ClassDB::bind_method(D_METHOD("place", "slot", "pose_packed"), &RaceSim::place);
	ClassDB::bind_method(D_METHOD("hold", "slot_mask"), &RaceSim::hold);

	ClassDB::bind_method(D_METHOD("snapshots"), &RaceSim::snapshots);
	ClassDB::bind_method(D_METHOD("progress"), &RaceSim::progress);
	ClassDB::bind_method(D_METHOD("stage_usec"), &RaceSim::stage_usec);
	ClassDB::bind_method(D_METHOD("event_headers"), &RaceSim::event_headers);
	ClassDB::bind_method(D_METHOD("event_payload"), &RaceSim::event_payload);
	ClassDB::bind_method(D_METHOD("event_count"), &RaceSim::event_count);
	ClassDB::bind_method(D_METHOD("events_overflowed"), &RaceSim::events_overflowed);
	ClassDB::bind_method(D_METHOD("snapshot_position", "slot"), &RaceSim::snapshot_position);
	ClassDB::bind_method(D_METHOD("snapshot_basis", "slot"), &RaceSim::snapshot_basis);
	ClassDB::bind_method(D_METHOD("snapshot_velocity", "slot"), &RaceSim::snapshot_velocity);
	ClassDB::bind_method(D_METHOD("snapshot_speed", "slot"), &RaceSim::snapshot_speed);
	ClassDB::bind_method(D_METHOD("snapshot_flags", "slot"), &RaceSim::snapshot_flags);
	ClassDB::bind_method(D_METHOD("progress_distance", "slot"), &RaceSim::progress_distance);
	ClassDB::bind_method(D_METHOD("progress_lap", "slot"), &RaceSim::progress_lap);
	ClassDB::bind_method(D_METHOD("progress_rank", "slot"), &RaceSim::progress_rank);

	ClassDB::bind_method(D_METHOD("slot_count"), &RaceSim::slot_count);
	ClassDB::bind_method(D_METHOD("slot_roles"), &RaceSim::slot_roles);
	ClassDB::bind_method(D_METHOD("local_slot_count"), &RaceSim::local_slot_count);
	ClassDB::bind_method(D_METHOD("event_capacity"), &RaceSim::event_capacity);
	ClassDB::bind_method(D_METHOD("consumer_count"), &RaceSim::consumer_count);
	ClassDB::bind_method(D_METHOD("consumer_seed", "consumer"), &RaceSim::consumer_seed);
	ClassDB::bind_method(D_METHOD("tick"), &RaceSim::tick);
	ClassDB::bind_method(D_METHOD("tick_time"), &RaceSim::tick_time);
	ClassDB::bind_method(D_METHOD("has_bodies"), &RaceSim::has_bodies);
	ClassDB::bind_method(D_METHOD("slot_grounded", "slot"), &RaceSim::slot_grounded);
	ClassDB::bind_method(D_METHOD("slot_surface_id", "slot"), &RaceSim::slot_surface_id);
	ClassDB::bind_method(D_METHOD("collision_usec"), &RaceSim::collision_usec);

	ClassDB::bind_method(D_METHOD("start_progress", "slot", "grid_index"), &RaceSim::start_progress);
	ClassDB::bind_method(D_METHOD("has_course"), &RaceSim::has_course);
	ClassDB::bind_method(D_METHOD("mark_resynced", "slot_mask", "next_tick"), &RaceSim::mark_resynced);
	ClassDB::bind_method(D_METHOD("is_mirrored"), &RaceSim::is_mirrored);
	ClassDB::bind_method(D_METHOD("course_lap_length"), &RaceSim::course_lap_length);
	ClassDB::bind_method(D_METHOD("configure_respawn", "packed"), &RaceSim::configure_respawn);
	ClassDB::bind_method(D_METHOD("configure_laps", "lap_count"), &RaceSim::configure_laps);
	ClassDB::bind_method(D_METHOD("lap_state"), &RaceSim::lap_state);
#ifdef DEBUG_ENABLED
	// Test seams: bound only in the debug DLL (LP 5, engine A6). The release DLL does not expose them.
	ClassDB::bind_method(D_METHOD("debug_emit_event", "slot", "kind", "payload"), &RaceSim::debug_emit_event);
	ClassDB::bind_method(D_METHOD("debug_write_progress", "slot", "field", "value"), &RaceSim::debug_write_progress);
	ClassDB::bind_method(D_METHOD("debug_drive_rows", "slot"), &RaceSim::debug_drive_rows);
	ClassDB::bind_method(D_METHOD("debug_start_rows", "slot"), &RaceSim::debug_start_rows);
	ClassDB::bind_method(D_METHOD("debug_integrated", "slot"), &RaceSim::debug_integrated);
	ClassDB::bind_method(D_METHOD("debug_bot_decisions", "slot"), &RaceSim::debug_bot_decisions);
	ClassDB::bind_method(D_METHOD("debug_progress_double", "slot", "field"), &RaceSim::debug_progress_double);
	ClassDB::bind_method(D_METHOD("debug_published_index"), &RaceSim::debug_published_index);
	ClassDB::bind_method(D_METHOD("debug_body", "slot"), &RaceSim::debug_body);
	ClassDB::bind_method(D_METHOD("debug_course_progress", "slot"), &RaceSim::debug_course_progress);
	ClassDB::bind_method(D_METHOD("debug_drive", "slot"), &RaceSim::debug_drive);
	ClassDB::bind_method(D_METHOD("debug_set_contact_state", "slot", "position", "velocity", "speed", "support_velocity"), &RaceSim::debug_set_contact_state);
	ClassDB::bind_method(D_METHOD("debug_set_remote_sample", "slot", "distance", "pose_tick"), &RaceSim::debug_set_remote_sample);
	ClassDB::bind_method(D_METHOD("debug_set_frozen", "slot", "frozen"), &RaceSim::debug_set_frozen);
	ClassDB::bind_method(D_METHOD("debug_set_broadphase", "enabled"), &RaceSim::debug_set_broadphase);
	ClassDB::bind_method(D_METHOD("debug_set_lap_length", "length"), &RaceSim::debug_set_lap_length);
	ClassDB::bind_method(D_METHOD("debug_contact_window"), &RaceSim::debug_contact_window);
	ClassDB::bind_method(D_METHOD("debug_contact_candidates"), &RaceSim::debug_contact_candidates);
	ClassDB::bind_method(D_METHOD("debug_contact_hits"), &RaceSim::debug_contact_hits);
	ClassDB::bind_method(D_METHOD("debug_contact_key", "slot"), &RaceSim::debug_contact_key);
	ClassDB::bind_method(D_METHOD("debug_set_relocate_fails", "fails"), &RaceSim::debug_set_relocate_fails);
	ClassDB::bind_method(D_METHOD("debug_respawn_state", "slot"), &RaceSim::debug_respawn_state);
	ClassDB::bind_method(D_METHOD("debug_probe_rays", "slot"), &RaceSim::debug_probe_rays);
#endif
}

namespace {

// Story 050 (LP5): validate_packed split into one helper per key group; the checks and their order are unchanged.

/// The first key that is not a setup key, or "".
String unknown_key_problem(const Dictionary &p_packed) {
	const Array keys = p_packed.keys();
	for (int64_t i = 0; i < keys.size(); i++) {
		const Variant key = keys[i];
		const String name = key.get_type() == Variant::STRING || key.get_type() == Variant::STRING_NAME ? String(key) : String();
		if (name != "schema_version" && name != "slot_count" && name != "slot_roles" && name != "seeds" && name != "event_capacity" && name != "slot_vehicles" && name != "config" && name != "surfaces" && name != "walls" && name != "query" && name != "mirror" && name != "self_crossing" && name != "course") {
			return String("setup: unknown key ") + String(key);
		}
	}
	return String();
}

/// `schema_version`, `slot_count` and `slot_roles`.
String slots_setup_problem(const Dictionary &p_packed) {
	String problem = check_key(p_packed, "schema_version", Variant::INT);
	if (!problem.is_empty()) {
		return problem;
	}
	if ((int64_t)p_packed.get("schema_version", Variant()) != rl::SETUP_SCHEMA_VERSION) {
		return String("setup.schema_version: unsupported version ") + String::num_int64((int64_t)p_packed.get("schema_version", Variant())) + " (this build reads " + String::num_int64(rl::SETUP_SCHEMA_VERSION) + ")";
	}
	problem = check_key(p_packed, "slot_count", Variant::INT);
	if (!problem.is_empty()) {
		return problem;
	}
	const int64_t slot_count = (int64_t)p_packed.get("slot_count", Variant());
	if (slot_count < 1 || slot_count > rl::MAX_SLOTS) {
		return String("setup.slot_count: must be in 1..") + String::num_int64(rl::MAX_SLOTS) + ", got " + String::num_int64(slot_count);
	}
	problem = check_key(p_packed, "slot_roles", Variant::PACKED_INT32_ARRAY);
	if (!problem.is_empty()) {
		return problem;
	}
	const PackedInt32Array roles = p_packed.get("slot_roles", Variant());
	if (roles.size() != slot_count) {
		return String("setup.slot_roles: needs one role per slot (") + String::num_int64(slot_count) + "), got " + String::num_int64(roles.size());
	}
	for (int64_t i = 0; i < roles.size(); i++) {
		if (roles[i] < rl::ROLE_LOCAL || roles[i] > rl::ROLE_REMOTE) {
			return String("setup.slot_roles[") + String::num_int64(i) + "]: must be 0 (local), 1 (bot) or 2 (remote), got " + String::num_int64(roles[i]);
		}
	}
	return String();
}

/// `seeds` and `event_capacity`.
String capacity_setup_problem(const Dictionary &p_packed) {
	String problem = check_key(p_packed, "seeds", Variant::PACKED_INT64_ARRAY);
	if (!problem.is_empty()) {
		return problem;
	}
	const PackedInt64Array seeds = p_packed.get("seeds", Variant());
	if (seeds.size() < 1 || seeds.size() > rl::MAX_SEEDS) {
		return String("setup.seeds: needs 1..") + String::num_int64(rl::MAX_SEEDS) + " seeds, got " + String::num_int64(seeds.size());
	}
	problem = check_key(p_packed, "event_capacity", Variant::INT);
	if (!problem.is_empty()) {
		return problem;
	}
	const int64_t capacity = (int64_t)p_packed.get("event_capacity", Variant());
	if (capacity < 1 || capacity > rl::MAX_EVENT_CAPACITY) {
		return String("setup.event_capacity: must be in 1..") + String::num_int64(rl::MAX_EVENT_CAPACITY) + ", got " + String::num_int64(capacity);
	}
	return String();
}

/// Story 050: the optional course keys. `mirror` and `self_crossing` are bools; `course` is a built, configured
/// CourseRuntime and needs the body keys (stage 4 runs its progress on the bodies).
String course_setup_problem(const Dictionary &p_packed) {
	String problem;
	if (p_packed.has("mirror")) {
		problem = check_key(p_packed, "mirror", Variant::BOOL);
		if (!problem.is_empty()) {
			return problem;
		}
	}
	if (p_packed.has("self_crossing")) {
		problem = check_key(p_packed, "self_crossing", Variant::BOOL);
		if (!problem.is_empty()) {
			return problem;
		}
	}
	if (p_packed.has("course")) {
		problem = check_key(p_packed, "course", Variant::OBJECT);
		if (!problem.is_empty()) {
			return problem;
		}
		const Variant course_value = p_packed.get("course", Variant());
		CourseRuntime *course = Object::cast_to<CourseRuntime>(course_value.get_validated_object());
		if (course == nullptr || !course->is_built() || !course->is_configured()) {
			return "setup.course: must be a built CourseRuntime with its tuning loaded (reload_config)";
		}
		if (!p_packed.has("slot_vehicles")) {
			return "setup.course: needs the body keys (slot_vehicles, config, surfaces, walls, query)";
		}
		// Story 051: stage 7 ranks every slot of a course race with KartRanking, which orders at most the 12 grid karts.
		if ((int64_t)p_packed.get("slot_count", 0) > rl::MAX_RANKED) {
			// Story 051 revise (LP6): the limit in the message is the constant the condition uses.
			return String("setup.course: a course race has at most ") + String::num_int64(rl::MAX_RANKED) +
					" slots (KartRanking orders the grid)";
		}
	}
	return String();
}

} // namespace

String RaceSim::validate_packed(const Dictionary &p_packed) {
	String problem = unknown_key_problem(p_packed);
	if (problem.is_empty()) {
		problem = slots_setup_problem(p_packed);
	}
	if (problem.is_empty()) {
		problem = capacity_setup_problem(p_packed);
	}
	if (problem.is_empty()) {
		problem = body_setup_problem(p_packed, p_packed.get("slot_roles", Variant()));
	}
	if (problem.is_empty()) {
		problem = course_setup_problem(p_packed);
	}
	return problem;
}

Ref<RaceSim> RaceSim::create(const Dictionary &p_packed) {
	const String problem = validate_packed(p_packed);
	if (!problem.is_empty()) {
		ERR_FAIL_V_MSG(Ref<RaceSim>(), problem);
	}
	Ref<RaceSim> sim;
	sim.instantiate();
	sim->init_slots(p_packed);
	sim->init_buffers();
	sim->mirrored = p_packed.has("mirror") && (bool)p_packed.get("mirror", Variant());
	if (p_packed.has("slot_vehicles")) {
		// The sim is not yet registered or built if a step fails; its destructor disposes the bodies built so far.
		if (!sim->build_bodies(p_packed)) {
			return Ref<RaceSim>();
		}
		sim->configure_contact(p_packed);
		if (p_packed.has("course") && !sim->wire_course(p_packed)) {
			return Ref<RaceSim>();
		}
		sim->with_bodies = true;
	}
	owners().push_back(sim.ptr());
	sim->registered = true;
	sim->built = true;
	return sim;
}

void RaceSim::init_slots(const Dictionary &p_packed) {
	slot_count_ = (int64_t)p_packed.get("slot_count", Variant());
	capacity = (int64_t)p_packed.get("event_capacity", Variant());
	const PackedInt32Array role_values = p_packed.get("slot_roles", Variant());
	const PackedInt64Array seed_values = p_packed.get("seeds", Variant());
	roles.assign(role_values.ptr(), role_values.ptr() + role_values.size());
	slots.assign((size_t)slot_count_, SlotState());
	for (int32_t role : roles) {
		local_count += role == rl::ROLE_LOCAL ? 1 : 0;
		remote_count += role == rl::ROLE_REMOTE ? 1 : 0;
	}
	for (int64_t i = 0; i < seed_values.size(); i++) {
		seeds.push_back(seed_values[i]);
		Ref<RandomNumberGenerator> rng;
		rng.instantiate();
		rng->set_seed((uint64_t)seed_values[i]);
		rngs.push_back(rng);
	}
}

void RaceSim::init_buffers() {
	// Every buffer is sized and zero-filled here (ADR-0007 section 4: no allocation after build).
	for (int b = 0; b < 2; b++) {
		snap_buf[b].resize(slot_count_ * rl::SNAP_STRIDE);
		snap_buf[b].fill(0.0f);
		prog_buf[b].resize(slot_count_ * rl::PROG_STRIDE);
		prog_buf[b].fill(0.0f);
		lap_buf[b].resize(slot_count_ * rl::LAP_STRIDE);
		lap_buf[b].fill(0);
		for (int64_t s = 0; s < slot_count_; s++) {
			lap_buf[b].set(s * rl::LAP_STRIDE + rl::LAP_FINISH_TICK, -1);
			lap_buf[b].set(s * rl::LAP_STRIDE + rl::LAP_START_TICK, -1);
		}
		usec_buf[b].resize(rl::STAGE_COUNT);
		usec_buf[b].fill(0.0);
		head_buf[b].resize(capacity * rl::EVENT_HEADER_STRIDE);
		head_buf[b].fill(0);
		payload_buf[b].resize(capacity * rl::EVENT_PAYLOAD_MAX);
		payload_buf[b].fill(0.0f);
		write_snapshots(snap_buf[b].ptrw(), -1);
	}
}

bool RaceSim::build_bodies(const Dictionary &p_packed) {
	const Array vehicles = p_packed.get("slot_vehicles", Variant());
	const Variant config = p_packed.get("config", Variant());
	const Variant surfaces = p_packed.get("surfaces", Variant());
	const PackedFloat64Array walls = p_packed.get("walls", Variant());
	const Variant query_value = p_packed.get("query", Variant());
	Object *query_object = query_value.get_validated_object();
	query = Ref<CollisionQuery>(Object::cast_to<CollisionQuery>(query_object));
	bodies.resize((size_t)slot_count_);
	drives.resize((size_t)slot_count_);
	remote_shapes.resize((size_t)slot_count_);
	remote_has_shape.assign((size_t)slot_count_, 0);
	for (int64_t s = 0; s < slot_count_; s++) {
		const Variant vehicle = vehicles[s];
		if (roles[(size_t)s] == rl::ROLE_REMOTE) {
			// Story 023: a remote kart's contact shape (validate_packed already accepted the entry, so this parse fills it).
			if (vehicle.get_type() == Variant::DICTIONARY) {
				dk::parse_vehicle(vehicle, &remote_shapes[(size_t)s]);
				remote_has_shape[(size_t)s] = 1;
			}
			continue;
		}
		// One body and one drive state per slot, each started at the origin (the start grid places them).
		bodies[(size_t)s] = KartBody::create(body_packed(vehicle, config));
		drives[(size_t)s] = DriveState::create(drive_packed(vehicle, surfaces, mirrored));
		ERR_FAIL_COND_V_MSG(bodies[(size_t)s].is_null() || drives[(size_t)s].is_null(), false, "RaceSim.create: a slot's body or drive state could not be built");
		// The course wall table (TD-020). validate_packed already ran the checks set_wall_attrs runs (the table and this
		// slot's E-24), so this cannot refuse.
		bodies[(size_t)s]->set_wall_attrs(walls);
		drives[(size_t)s]->reset();
	}
	return true;
}

void RaceSim::configure_contact(const Dictionary &p_packed) {
	// Story 022: the contact solver's window (GDD 4.17, max over the race's bodies) and bot_push_mult (the config is shared).
	double reach = 0.0;
	const KartBody *any_body = nullptr;
	for (int64_t s = 0; s < slot_count_; s++) {
		if (bodies[(size_t)s].is_valid()) {
			const dk::VehicleParams &v = bodies[(size_t)s]->vehicle_params();
			reach = std::max(reach, v.bump_half_length + v.bump_radius);
			any_body = bodies[(size_t)s].ptr();
		} else if (remote_has_shape[(size_t)s] != 0) {
			// The window spans every kart that can take part (GDD 4.17), remote shapes included (story 023).
			const dk::VehicleParams &v = remote_shapes[(size_t)s];
			reach = std::max(reach, v.bump_half_length + v.bump_radius);
		}
	}
	if (any_body != nullptr) {
		contact.configure(reach, any_body->config_params().broadphase_margin, any_body->config_params().bot_push_mult);
	}
	// Story 050 (owner 2026-12-04, story 022 review O2): the debug cull's key wraps at the course lap length, and a
	// self-crossing course skips that cull (ADR-0003 section 7 item 4). The shipped stage tests every pair (owner 2026-12-11),
	// so both matter only under debug_set_broadphase(true). Without a course the key does not wrap.
	contact.set_self_crossing(p_packed.has("self_crossing") && (bool)p_packed.get("self_crossing", Variant()));
}

bool RaceSim::wire_course(const Dictionary &p_packed) {
	const Variant course_value = p_packed.get("course", Variant());
	course = Ref<CourseRuntime>(Object::cast_to<CourseRuntime>(course_value.get_validated_object()));
	contact.set_lap_length(course->lap_length());
	progress_states.resize((size_t)slot_count_);
	for (int64_t s = 0; s < slot_count_; s++) {
		// Story 050 (D4): remote slots get a CourseProgress too; it follows the drawn pose (remote_progress_update).
		if (bodies[(size_t)s].is_valid() || roles[(size_t)s] == rl::ROLE_REMOTE) {
			progress_states[(size_t)s].instantiate();
			// A known sector until place() or start_progress() puts the kart somewhere. Grid slot 0 is baked on every valid
			// course (LP6: checked, not assumed).
			ERR_FAIL_COND_V_MSG(!course->init_grid_progress(progress_states[(size_t)s], 0), false, "RaceSim.create: the course has no usable grid slot 0");
		}
	}
	return true;
}

int64_t RaceSim::live_count() {
	return (int64_t)owners().size();
}

void RaceSim::release_all() {
	const std::vector<RaceSim *> snapshot = owners();
	for (RaceSim *sim : snapshot) {
		sim->release_buffers();
		sim->built = false;
	}
}

void RaceSim::release_buffers() {
	if (registered) {
		std::vector<RaceSim *> &list = owners();
		list.erase(std::remove(list.begin(), list.end(), this), list.end());
		registered = false;
	}
	for (int b = 0; b < 2; b++) {
		snap_buf[b].clear();
		prog_buf[b].clear();
		lap_buf[b].clear();
		usec_buf[b].clear();
		head_buf[b].clear();
		payload_buf[b].clear();
	}
	// The bodies free their cursors; the query belongs to the caller, so only the reference is dropped.
	for (Ref<KartBody> &body : bodies) {
		if (body.is_valid()) {
			body->dispose();
		}
	}
	for (Ref<DriveState> &drive : drives) {
		if (drive.is_valid()) {
			drive->dispose();
		}
	}
	bodies.clear();
	progress_states.clear();
	course.unref();
	drives.clear();
	remote_shapes.clear();
	remote_has_shape.clear();
	query.unref();
	with_bodies = false;
	slots.clear();
	roles.clear();
	rngs.clear();
	seeds.clear();
}

bool RaceSim::is_built() const {
	return built;
}

void RaceSim::dispose() {
	if (!built) {
		return;
	}
	release_buffers();
	built = false;
}

RaceSim::~RaceSim() {
	release_buffers();
}

// PER_TICK_BEGIN
void RaceSim::write_snapshot_row(float *p_row, int64_t p_slot, int64_t p_tick) const {
	const SlotState &st = slots[(size_t)p_slot];
	p_row[rl::SNAP_POS + 0] = st.position.x;
	p_row[rl::SNAP_POS + 1] = st.position.y;
	p_row[rl::SNAP_POS + 2] = st.position.z;
	for (int c = 0; c < 3; c++) {
		const Vector3 col = st.basis.get_column(c);
		p_row[rl::SNAP_BASIS + c * 3 + 0] = col.x;
		p_row[rl::SNAP_BASIS + c * 3 + 1] = col.y;
		p_row[rl::SNAP_BASIS + c * 3 + 2] = col.z;
	}
	p_row[rl::SNAP_VEL + 0] = st.velocity.x;
	p_row[rl::SNAP_VEL + 1] = st.velocity.y;
	p_row[rl::SNAP_VEL + 2] = st.velocity.z;
	p_row[rl::SNAP_SPEED] = st.speed;
	int flags = 0;
	flags |= st.teleported_pending ? rl::SNAP_FLAG_TELEPORTED : 0;
	flags |= st.held ? rl::SNAP_FLAG_HELD : 0;
	flags |= st.contact_eligible ? rl::SNAP_FLAG_CONTACT_ELIGIBLE : 0;
	flags |= st.bumped ? rl::SNAP_FLAG_BUMPED : 0;
	p_row[rl::SNAP_FLAGS] = (float)flags;
	// Story 022 (owner decision 2026-12-04 asked for the slot to carry knock): |knock| in m/s, after contact.
	p_row[rl::SNAP_KNOCK] = with_bodies && roles[(size_t)p_slot] != rl::ROLE_REMOTE ? (float)bodies[(size_t)p_slot]->contact_knock().length() : 0.0f;
	p_row[rl::SNAP_STATE] = 0.0f;
	p_row[rl::SNAP_TICK] = (float)p_tick;
	p_row[rl::SNAP_SURFACE] = st.surface;
	// Story 023: EV_BUMPED (wire bit 4, ADR-0003 section 8) duplicates SNAP_FLAG_BUMPED: the same gate, set for a local contact
	// and for a received bump. The body's own bits are cleared before its step, so RaceSim adds it here.
	p_row[rl::SNAP_EVENTS] = st.bumped ? (float)((int64_t)st.events | dk::EV_BUMPED) : st.events;
	// TD-024 (owner decision 2026-12-04): the VERSION 10 record fields. Booleans are 1.0 / 0.0; times are seconds; steer and
	// throttle are the gated intent values. No quantisation here: SnapshotCodec quantises on write.
	p_row[rl::SNAP_GROUNDED] = st.grounded;
	// Fall & Respawn (story 051 part 2; ADR-0003 v5 section 8): 1 while FALLING or SINKING, for both.
	p_row[rl::SNAP_SINKING] = st.fr_state != FR_ACTIVE ? 1.0f : 0.0f;
	p_row[rl::SNAP_HOP_AIRBORNE] = st.hop_airborne;
	p_row[rl::SNAP_DRIFT_STATE] = 0.0f;
	float boost = 0.0f;
	float spin = 0.0f;
	float steer = 0.0f;
	float throttle = 0.0f;
	if (with_bodies && roles[(size_t)p_slot] != rl::ROLE_REMOTE) {
		const DriveState &drive = *drives[(size_t)p_slot].ptr();
		boost = (float)drive.get_boost_time();
		spin = (float)drive.get_spin_time();
		steer = (float)drive.get_intent().steer;
		throttle = (float)drive.get_intent().throttle;
	}
	p_row[rl::SNAP_BOOST] = boost;
	p_row[rl::SNAP_SPIN] = spin;
	p_row[rl::SNAP_STEER] = steer;
	p_row[rl::SNAP_THROTTLE] = throttle;
}

void RaceSim::write_snapshots(float *p_out, int64_t p_tick) const {
	for (int64_t s = 0; s < slot_count_; s++) {
		write_snapshot_row(p_out + s * rl::SNAP_STRIDE, s, p_tick);
	}
}

void RaceSim::project_progress(float *p_out) const {
	for (int64_t s = 0; s < slot_count_; s++) {
		for (int f = 0; f < rl::PROG_STRIDE; f++) {
			p_out[s * rl::PROG_STRIDE + f] = (float)slots[(size_t)s].prog[f];
		}
	}
}
// PER_TICK_END

// ---------------------------------------------------------------------------------------------------------------
// The per-tick code. tools/core_greps.sh scans the region below: no allocation, no String/Variant/Dictionary
// construction, no *_create( call and no random source (ADR-0007 section 4).
// PER_TICK_BEGIN
namespace {
/// Lap & Position 3.4 (story 051 part 2): the driver row a finished local slot reads, all zeros. A neutral row, not tuning.
const float ZERO_DRIVER_ROW[rl::DRIVER_STRIDE] = {};
} // namespace

void RaceSim::write_lap_state(int32_t *p_out) const {
	for (int64_t s = 0; s < slot_count_; s++) {
		const SlotState &st = slots[(size_t)s];
		p_out[s * rl::LAP_STRIDE + rl::LAP_MAX_LAP] = (int32_t)st.max_lap;
		p_out[s * rl::LAP_STRIDE + rl::LAP_FINISH_TICK] = (int32_t)st.finish_tick;
		p_out[s * rl::LAP_STRIDE + rl::LAP_START_TICK] = (int32_t)st.lap_start_tick;
	}
}

void RaceSim::begin_tick(int64_t p_tick) {
	RS_GUARD_BUILT("begin_tick");
	RS_GUARD_PHASE("begin_tick", 0);
	ERR_FAIL_COND_MSG(p_tick < 0, "RaceSim.begin_tick: the tick number must not be negative");
	ERR_FAIL_COND_MSG(p_tick <= current_tick, "RaceSim.begin_tick: the tick number must be greater than the last tick");
	// One refusal per tick, before any state changes (a disposed query would otherwise report from every body step).
	ERR_FAIL_COND_MSG(with_bodies && (query.is_null() || !query->is_built()), "RaceSim.begin_tick: the CollisionQuery of the setup was disposed before the RaceSim (dispose the RaceSim first)");
	const double start = now_usec();
	for (int i = 0; i < rl::STAGE_COUNT; i++) {
		usec_scratch[i] = 0.0;
	}
	current_tick = p_tick;
	current_t = (double)p_tick * DogworksCore::SIM_DT;
	hold_active = hold_pending;
	contact_mask = 0;
	collision_scratch = 0.0;
	for (int64_t s = 0; s < slot_count_; s++) {
		const bool was_held = slots[(size_t)s].held;
		slots[(size_t)s].held = ((hold_active >> s) & 1) != 0;
		if (was_held && !slots[(size_t)s].held && with_bodies && bodies[(size_t)s].is_valid()) {
			// Story 021 note (story 051 part 2): a released body carries the platform motion of the ticks it was held.
			bodies[(size_t)s]->resume_carry();
		}
		slots[(size_t)s].contact_eligible = false;
		slots[(size_t)s].progress_ran = false;
	}
	// Clear the working event buffer: the one tick N-2 published, which no refreshing consumer holds any more. Only the rows
	// it used are zeroed, and nothing is written when it is empty (no ptrw, so no detach).
	const int work = published ^ 1;
	if (event_rows[work] > 0) {
		std::memset(head_buf[work].ptrw(), 0, (size_t)(event_rows[work] * rl::EVENT_HEADER_STRIDE) * sizeof(int32_t));
		std::memset(payload_buf[work].ptrw(), 0, (size_t)payload_used[work] * sizeof(float));
	}
	event_rows[work] = 0;
	payload_used[work] = 0;
	phase = 1;
	record_stage(rl::STAGE_BEGIN_TICK, start);
}

void RaceSim::apply_events(const PackedInt32Array &p_headers, const PackedFloat32Array &p_payload) {
	RS_GUARD_BUILT("apply_events");
	RS_GUARD_PHASE("apply_events", 1);
	const int64_t header_count = p_headers.size();
	ERR_FAIL_COND_MSG(header_count % rl::EVENT_HEADER_STRIDE != 0, "RaceSim.apply_events: the headers are not whole rows of slot, kind, payload offset");
	const int64_t rows = header_count / rl::EVENT_HEADER_STRIDE;
	const int64_t payload_count = p_payload.size();
	const int32_t *h = rows > 0 ? p_headers.ptr() : nullptr;
	const float *pl = payload_count > 0 ? p_payload.ptr() : nullptr;
	const double start = now_usec();
	// First pass: validate every row, so a refused call has changed nothing.
	for (int64_t r = 0; r < rows; r++) {
		const int32_t *row = h + r * rl::EVENT_HEADER_STRIDE;
		const int count = rl::payload_floats(row[rl::EVENT_KIND]);
		ERR_FAIL_COND_MSG(row[rl::EVENT_SLOT] < 0 || row[rl::EVENT_SLOT] >= slot_count_, "RaceSim.apply_events: an event row names a slot out of range");
		ERR_FAIL_COND_MSG(count < 0, "RaceSim.apply_events: an event row has an unknown kind");
		ERR_FAIL_COND_MSG(row[rl::EVENT_PAYLOAD_OFFSET] < 0 || (int64_t)row[rl::EVENT_PAYLOAD_OFFSET] + count > payload_count, "RaceSim.apply_events: an event row reads past the payload");
		if (row[rl::EVENT_KIND] == rl::EVENT_KIND_KNOCK) {
			// Story 023: a received bump (race_layout.h KNOCK, 6 floats).
			const float *k = pl + row[rl::EVENT_PAYLOAD_OFFSET];
			ERR_FAIL_COND_MSG(!all_finite(k, rl::EVENT_PAYLOAD_KNOCK), "RaceSim.apply_events: a knock event holds a non-finite value");
			ERR_FAIL_COND_MSG(k[rl::EVENT_KNOCK_STRENGTH] < 0.0f || k[rl::EVENT_KNOCK_STRENGTH] > 1.0f, "RaceSim.apply_events: a knock event's strength is outside [0, 1]");
			const float from = k[rl::EVENT_KNOCK_FROM];
			ERR_FAIL_COND_MSG(from != std::floor(from) || from < 0.0f || from >= (float)slot_count_ || (int64_t)from == row[rl::EVENT_SLOT], "RaceSim.apply_events: a knock event's from slot is not another slot of this race");
			ERR_FAIL_COND_MSG(k[rl::EVENT_KNOCK_TICK] != std::floor(k[rl::EVENT_KNOCK_TICK]), "RaceSim.apply_events: a knock event's tick is not a whole number");
			// Checked as a float, before the int64 cast (story 023 revise, LP2).
			ERR_FAIL_COND_MSG(k[rl::EVENT_KNOCK_TICK] < 0.0f || k[rl::EVENT_KNOCK_TICK] >= (float)rl::EVENT_TICK_LIMIT, "RaceSim.apply_events: a knock event's tick is outside [0, 2^24)");
			ERR_FAIL_COND_MSG(with_bodies && bodies[(size_t)row[rl::EVENT_SLOT]].is_null(), "RaceSim.apply_events: a knock event names a slot with no body (a remote slot)");
			if (with_bodies) {
				// Story 023 revise, LP1: the squared length in double (no float overflow), against the victim's own bound.
				const double ix = k[rl::EVENT_KNOCK_X];
				const double iy = k[rl::EVENT_KNOCK_Y];
				const double iz = k[rl::EVENT_KNOCK_Z];
				const double len2 = ix * ix + iy * iy + iz * iz;
				const double limit = dk::BUMP_EVENT_IMPULSE_LIMIT_MULT * bodies[(size_t)row[rl::EVENT_SLOT]]->vehicle_params().bump_knock_max;
				ERR_FAIL_COND_MSG(!std::isfinite(len2) || len2 > limit * limit, "RaceSim.apply_events: a knock event's impulse is longer than 100 x the victim's bump_knock_max");
			}
		}
	}
	for (int64_t r = 0; r < rows; r++) {
		const int32_t *row = h + r * rl::EVENT_HEADER_STRIDE;
		hook_apply_event(row[rl::EVENT_SLOT], row[rl::EVENT_KIND], pl + row[rl::EVENT_PAYLOAD_OFFSET]);
	}
	phase = 2;
	record_stage(rl::STAGE_APPLY_EVENTS, start);
}

void RaceSim::step_drive(const PackedFloat32Array &p_driver_input_packed) {
	RS_GUARD_BUILT("step_drive");
	RS_GUARD_PHASE("step_drive", 2);
	const int64_t value_count = p_driver_input_packed.size();
	ERR_FAIL_COND_MSG(value_count % rl::DRIVER_STRIDE != 0, "RaceSim.step_drive: wrong row width (a driver row is DRIVER_STRIDE floats)");
	ERR_FAIL_COND_MSG(value_count / rl::DRIVER_STRIDE != local_count, "RaceSim.step_drive: wrong row count (one row per local slot)");
	const float *rows = value_count > 0 ? p_driver_input_packed.ptr() : nullptr;
	ERR_FAIL_COND_MSG(value_count > 0 && !all_finite(rows, value_count), "RaceSim.step_drive: a driver row holds a non-finite value");
	const double start = now_usec();
	int64_t next_row = 0;
	for (int64_t s = 0; s < slot_count_; s++) {
		const int32_t role = roles[(size_t)s];
		if (role == rl::ROLE_LOCAL) {
			const float *row = rows + next_row * rl::DRIVER_STRIDE;
			next_row++;
			if (slots[(size_t)s].finish_tick >= 0) {
				// Lap & Position 3.4: from the tick after its finish the kart reads an all-zero row and coasts under the coast drag.
				row = ZERO_DRIVER_ROW;
			}
			if (slots[(size_t)s].held) {
				hook_start_logic(s, row);
			} else {
				if (slots[(size_t)s].start_armed) {
					// Race start (story 050): GO is the first unheld tick after place(); this row counts as pressed at GO.
					track_start_input(s, row);
					decide_start(s);
				}
				hook_drive(s, row);
			}
		} else if (role == rl::ROLE_BOT) {
			// Start levels are decided for LOCAL slots only (story 050); bot starts come with story 054.
			hook_bot_decision(s);
		}
	}
	phase = 3;
	record_stage(rl::STAGE_STEP_DRIVE, start);
}

bool RaceSim::slot_is_stepped(int64_t p_slot) const {
	return roles[(size_t)p_slot] != rl::ROLE_REMOTE && !slots[(size_t)p_slot].held;
}

void RaceSim::step_bodies() {
	RS_GUARD_BUILT("step_bodies");
	RS_GUARD_PHASE("step_bodies", 3);
	const double start = now_usec();
	for (int64_t s = 0; s < slot_count_; s++) {
		if (!slot_is_stepped(s)) {
			continue;
		}
		hook_integrate_body(s);
		// Fall & Respawn 3.5 (O5): a FALLING or SINKING kart's CourseProgress is not updated (relocate resets it at the respawn).
		if (slots[(size_t)s].fr_state == FR_ACTIVE) {
			hook_progress_update(s);
		}
	}
	phase = 4;
	record_stage(rl::STAGE_STEP_BODIES, start);
}

void RaceSim::set_remote(const PackedFloat32Array &p_remote_snaps_packed, int64_t p_contact_eligible_mask, int64_t p_teleported_mask) {
	RS_GUARD_BUILT("set_remote");
	RS_GUARD_PHASE("set_remote", 4);
	const int64_t value_count = p_remote_snaps_packed.size();
	ERR_FAIL_COND_MSG(value_count % rl::REMOTE_STRIDE != 0, "RaceSim.set_remote: wrong row width (a remote row is REMOTE_STRIDE floats)");
	ERR_FAIL_COND_MSG(value_count / rl::REMOTE_STRIDE != remote_count, "RaceSim.set_remote: wrong row count (one row per remote slot)");
	ERR_FAIL_COND_MSG(p_contact_eligible_mask < 0 || (p_contact_eligible_mask >> slot_count_) != 0, "RaceSim.set_remote: the contact mask names a slot out of range");
	ERR_FAIL_COND_MSG(p_teleported_mask < 0 || (p_teleported_mask >> slot_count_) != 0, "RaceSim.set_remote: the teleported mask names a slot out of range");
	for (int64_t s = 0; s < slot_count_; s++) {
		ERR_FAIL_COND_MSG(((p_contact_eligible_mask >> s) & 1) != 0 && roles[(size_t)s] != rl::ROLE_REMOTE, "RaceSim.set_remote: the contact mask names a slot that is not remote");
		ERR_FAIL_COND_MSG(((p_teleported_mask >> s) & 1) != 0 && roles[(size_t)s] != rl::ROLE_REMOTE, "RaceSim.set_remote: the teleported mask names a slot that is not remote");
	}
	const float *rows = value_count > 0 ? p_remote_snaps_packed.ptr() : nullptr;
	ERR_FAIL_COND_MSG(value_count > 0 && !all_finite(rows, value_count), "RaceSim.set_remote: a remote pose holds a non-finite value");
	const double start = now_usec();
	int64_t next_row = 0;
	for (int64_t s = 0; s < slot_count_; s++) {
		if (roles[(size_t)s] != rl::ROLE_REMOTE) {
			continue;
		}
		// Copy into the native struct: nothing keeps a reference to the caller's array.
		const float *row = rows + next_row * rl::REMOTE_STRIDE;
		next_row++;
		SlotState &st = slots[(size_t)s];
		st.position = Vector3(row[rl::SNAP_POS], row[rl::SNAP_POS + 1], row[rl::SNAP_POS + 2]);
		st.basis = basis_from(row + rl::SNAP_BASIS);
		st.velocity = Vector3(row[rl::SNAP_VEL], row[rl::SNAP_VEL + 1], row[rl::SNAP_VEL + 2]);
		st.speed = row[rl::SNAP_SPEED];
		st.contact_eligible = ((p_contact_eligible_mask >> s) & 1) != 0;
		// Story 023: the pose tick is this tick (`debug_set_remote_sample` stands in for the sampled record's tick). Story 050
		// (D4): the key is the distance of the slot's own CourseProgress at the drawn pose, NaN off course or without a course.
		st.remote_pose_tick = current_tick;
		remote_progress_update(s, ((p_teleported_mask >> s) & 1) != 0);
	}
	contact_mask = p_contact_eligible_mask;
	phase = 5;
	record_stage(rl::STAGE_SET_REMOTE, start);
}

void RaceSim::step_contact() {
	RS_GUARD_BUILT("step_contact");
	RS_GUARD_PHASE("step_contact", 5);
	const double start = now_usec();
	hook_contact();
	phase = 6;
	record_stage(rl::STAGE_STEP_CONTACT, start);
}

void RaceSim::step_progress_items_hazards() {
	RS_GUARD_BUILT("step_progress_items_hazards");
	RS_GUARD_PHASE("step_progress_items_hazards", 6);
	const double start = now_usec();
	// ADR-0003 section 4 step 13: the air event copy runs first, in slot order, for the slots stepped this tick (story 019).
	if (with_bodies) {
		for (int64_t s = 0; s < slot_count_; s++) {
			if (slot_is_stepped(s)) {
				hook_air_events(s);
			}
		}
	}
	hook_progress_items_hazards();
	phase = 7;
	record_stage(rl::STAGE_PROGRESS_ITEMS_HAZARDS, start);
}

void RaceSim::end_tick() {
	RS_GUARD_BUILT("end_tick");
	RS_GUARD_PHASE("end_tick", 7);
	const double start = now_usec();
	const int work = published ^ 1;
	write_snapshots(snap_buf[work].ptrw(), current_tick);
	project_progress(prog_buf[work].ptrw());
	write_lap_state(lap_buf[work].ptrw());
	for (int64_t s = 0; s < slot_count_; s++) {
		slots[(size_t)s].teleported_pending = false;
		slots[(size_t)s].bumped = false;
		// A held slot (countdown) publishes the body events of `place` once, on the first published tick, then 0 while it stays
		// held (story 012 N2): a consumer that snaps on EV_TELEPORTED must not fire on every countdown tick.
		if (slots[(size_t)s].held) {
			slots[(size_t)s].events = 0.0f;
		}
	}
	// The stage-8 timer covers the snapshot and progress writes. The timer copy and the swap below are not in it.
	record_stage(rl::STAGE_END_TICK, start);
	double *usec = usec_buf[work].ptrw();
	for (int i = 0; i < rl::STAGE_COUNT; i++) {
		usec[i] = usec_scratch[i];
	}
	// Swap: the buffers just written become the published ones; the overflow flag follows the same swap. The event pair is
	// not touched here: it is cleared at begin_tick, on the buffer tick N-2 published (a consumer may still hold this one).
	collision_published = collision_scratch;
	overflow_published = overflow_now;
	overflow_now = false;
	published = work;
	phase = 0;
}

bool RaceSim::emit_event(int64_t p_slot, int64_t p_kind, const float *p_payload, int p_count) {
	const int work = published ^ 1;
	if (p_count < 0 || p_count > rl::EVENT_PAYLOAD_MAX) {
		return false;
	}
	if (event_rows[work] >= capacity || payload_used[work] + p_count > capacity * rl::EVENT_PAYLOAD_MAX) {
		overflow_now = true;
		return false;
	}
	int32_t *head = head_buf[work].ptrw() + event_rows[work] * rl::EVENT_HEADER_STRIDE;
	head[rl::EVENT_SLOT] = (int32_t)p_slot;
	head[rl::EVENT_KIND] = (int32_t)p_kind;
	head[rl::EVENT_PAYLOAD_OFFSET] = (int32_t)payload_used[work];
	float *payload = payload_buf[work].ptrw() + payload_used[work];
	for (int i = 0; i < p_count; i++) {
		payload[i] = p_payload[i];
	}
	payload_used[work] += p_count;
	event_rows[work] += 1;
	return true;
}

void RaceSim::record_stage(int p_stage, double p_start_usec) {
	usec_scratch[p_stage] = now_usec() - p_start_usec;
}

/// Hook, stage 2: applies one received event. Story 023: a KNOCK is a received bump (ADR-0003 section 8), dropped for a held
/// slot (held karts sit out of contact) and by the body while FROZEN or before its last teleport tick; otherwise max-merge
/// knock and the cooldown-gated speed loss, and the slot's speed is refreshed so this tick's drive reads it. Item hits: story 031.
void RaceSim::hook_apply_event(int64_t p_slot, int64_t p_kind, const float *p_payload) {
	if (p_kind != rl::EVENT_KIND_KNOCK || !with_bodies) {
		return;
	}
	SlotState &st = slots[(size_t)p_slot];
	if (st.held) {
		return;
	}
	KartBody &body = *bodies[(size_t)p_slot].ptr();
	const Vector3 impulse(p_payload[rl::EVENT_KNOCK_X], p_payload[rl::EVENT_KNOCK_Y], p_payload[rl::EVENT_KNOCK_Z]);
	if (body.apply_bump(impulse, p_payload[rl::EVENT_KNOCK_STRENGTH], (int64_t)p_payload[rl::EVENT_KNOCK_FROM], (int64_t)p_payload[rl::EVENT_KNOCK_TICK])) {
		st.bumped = true;
		// Only an applied bump changed the speed (story 023 revise, LP3).
		st.speed = (float)body.contact_speed();
	}
}
/// Hook, stage 3: `drive()` for a local slot. Filled by stories 009, 011 and 016-020.
void RaceSim::hook_drive(int64_t p_slot, const float *p_row) {
	slots[(size_t)p_slot].drive_rows += 1;
	if (!with_bodies) {
		return;
	}
	// The wiring contract (story 011 review): the drive stage reads the body's speed, grounded flag and up, and takes the
	// body's surface id as an argument, on the same tick, before it computes the intent.
	const KartBody &body = *bodies[(size_t)p_slot].ptr();
	DriveState &drive = *drives[(size_t)p_slot].ptr();
	drive.set_snapshot(body.get_speed(), body.is_grounded(), body.get_up());
	drive.drive_native(p_row, body.get_surface_id(), DogworksCore::SIM_DT);
}
/// Hook, stage 3: DriveState start logic for a held slot (start boost, Driving & Drift 3.1.9). Filled by stories 016 to 020; story 011 is the speed law only.
void RaceSim::hook_start_logic(int64_t p_slot, const float *p_row) {
	slots[(size_t)p_slot].start_rows += 1;
	if (slots[(size_t)p_slot].start_armed) {
		slots[(size_t)p_slot].start_held = true;
		track_start_input(p_slot, p_row);
	}
}

void RaceSim::track_start_input(int64_t p_slot, const float *p_row) {
	SlotState &st = slots[(size_t)p_slot];
	// Accelerate is a throttle above 0 (the driver row's DRIVER_THROTTLE, 0..1).
	const bool down = p_row[rl::DRIVER_THROTTLE] > 0.0f;
	if (down && !st.throttle_down) {
		st.press_tick = current_tick;
	}
	st.throttle_down = down;
}

void RaceSim::decide_start(int64_t p_slot) {
	SlotState &st = slots[(size_t)p_slot];
	const bool was_held = st.start_held;
	st.start_armed = false;
	st.start_held = false;
	// A slot that was never held since place() had no countdown: no start decision (tests and debug placement drive at once).
	if (!was_held || !with_bodies) {
		return;
	}
	// Driving & Drift 3.1.9: the level from when accelerate was last pressed, if it is still held at GO; pressed and held
	// earlier than the ok window is a stall; not held at GO is level 0. Windows compare in whole ticks (a window of w s
	// admits floor(w / SIM_DT + 1e-9) ticks), so 0.15 s is exactly 9 ticks and not lost to rounding.
	int64_t level = 0;
	bool stalled = false;
	if (st.throttle_down && st.press_tick >= 0) {
		const dk::VehicleParams &v = bodies[(size_t)p_slot]->vehicle_params();
		const int64_t elapsed = current_tick - st.press_tick;
		const double hz = (double)DogworksCore::SIM_HZ;
		if (elapsed <= (int64_t)std::floor(v.start_perfect_window * hz + 1e-9)) {
			level = 3;
		} else if (elapsed <= (int64_t)std::floor(v.start_good_window * hz + 1e-9)) {
			level = 2;
		} else if (elapsed <= (int64_t)std::floor(v.start_ok_window * hz + 1e-9)) {
			level = 1;
		} else {
			stalled = true;
		}
	}
	drives[(size_t)p_slot]->apply_start_native(level, stalled);
}
/// Hook, stage 3: native bot decisions and bot item use. Filled by story 054.
void RaceSim::hook_bot_decision(int64_t p_slot) {
	slots[(size_t)p_slot].bot_decisions += 1;
}
/// Hook, stage 4: body integration (wall slide, ground cast, suspension, basis, timers). Filled by stories 010, 013-015 and 021.
void RaceSim::hook_integrate_body(int64_t p_slot) {
	slots[(size_t)p_slot].integrated += 1;
	if (!with_bodies) {
		return;
	}
	KartBody &body = *bodies[(size_t)p_slot].ptr();
	// Events accumulate and are never auto-cleared: clear once per tick, before the step (story 010 review).
	body.clear_events();
	const Vector3 before = body.get_position();
	body.step_intent(drives[(size_t)p_slot]->get_intent(), query, current_t);
	collision_scratch += body.take_collision_usec();
	float row[rl::SNAP_STRIDE];
	body.write_row(row);
	take_body_row(p_slot, row);
	slots[(size_t)p_slot].moved = (double)(body.get_position() - before).length();
}

/// Reads the pose, velocity, speed, surface, events, grounded and hop_airborne fields of a body row into the slot. The flags,
/// knock, state and drive fields of the row are not read: RaceSim owns the snapshot flags (teleported, held, contact eligible)
/// and reads the drive fields from the DriveState.
void RaceSim::take_body_row(int64_t p_slot, const float *p_row) {
	SlotState &st = slots[(size_t)p_slot];
	st.position = Vector3(p_row[rl::SNAP_POS], p_row[rl::SNAP_POS + 1], p_row[rl::SNAP_POS + 2]);
	st.basis = basis_from(p_row + rl::SNAP_BASIS);
	st.velocity = Vector3(p_row[rl::SNAP_VEL], p_row[rl::SNAP_VEL + 1], p_row[rl::SNAP_VEL + 2]);
	st.speed = p_row[rl::SNAP_SPEED];
	st.surface = p_row[rl::SNAP_SURFACE];
	st.events = p_row[rl::SNAP_EVENTS];
	st.grounded = p_row[rl::SNAP_GROUNDED];
	st.hop_airborne = p_row[rl::SNAP_HOP_AIRBORNE];
}
/// Hook, stage 4: CourseProgress update for the slot just stepped. Filled by the progress stories (051-053).
void RaceSim::hook_progress_update(int64_t p_slot) {
	if (course.is_null()) {
		return;
	}
	// Story 050: the CourseProgress cursor update (ADR-0004 section 4) after the slot's body step; the grounded flag is the
	// "safe" report (respawn rules are story 051). PROG_DISTANCE is the continuous race distance (negative on the grid, lap
	// length added per lap); the debug contact cull reduces it modulo the lap length (ADR-0003 v6). Laps and rank stay with story 051.
	SlotState &st = slots[(size_t)p_slot];
	const Ref<CourseProgress> &p = progress_states[(size_t)p_slot];
	double moved = st.moved;
	if (st.progress_lost) {
		// place() could not relocate the cursor: retry the search quietly (a per-tick path never prints); until it succeeds the
		// slot keeps PROG_DISTANCE and broadphase_key returns NaN. A found cursor gets one step at the pose (moved 0).
		if (!relocate_quiet(p_slot, st.position)) {
			return;
		}
		st.progress_lost = false;
		moved = 0.0;
	}
	course->progress(p, st.position, moved, st.grounded > 0.5f, current_tick, p_slot);
	st.progress_ran = true;
	st.prog[rl::PROG_DISTANCE] = p->get_distance();
}
bool RaceSim::relocate_quiet(int64_t p_slot, const Vector3 &p_position) {
#ifdef DEBUG_ENABLED
	if (debug_relocate_fails) {
		return false;
	}
#endif
	return course->relocate_search_quiet(progress_states[(size_t)p_slot], p_position);
}
double RaceSim::broadphase_key(int64_t p_slot) const {
	const double distance = slots[(size_t)p_slot].prog[rl::PROG_DISTANCE];
	if (course.is_null()) {
		return distance;
	}
	// Story 050, deviation D5 (proposal docs/architecture/proposals/adr-0003-s7-off-course-contact-key.md): an off-course
	// CourseProgress holds s and distance, so its key can be metres away from the kart; unkeyed, it is tested against every kart.
	const Ref<CourseProgress> &p = progress_states[(size_t)p_slot];
	if (p.is_null() || slots[(size_t)p_slot].progress_lost || p->is_off_course()) {
		return std::numeric_limits<double>::quiet_NaN();
	}
	return distance;
}

void RaceSim::remote_progress_update(int64_t p_slot, bool p_teleported) {
	SlotState &st = slots[(size_t)p_slot];
	st.remote_key = std::numeric_limits<double>::quiet_NaN();
	if (course.is_null() || progress_states[(size_t)p_slot].is_null() || !st.contact_eligible) {
		// An ineligible remote is not captured; it is relocated by search when it is eligible again.
		st.remote_tracked = false;
		return;
	}
	const Ref<CourseProgress> &p = progress_states[(size_t)p_slot];
	if (!st.remote_tracked || p_teleported) {
		// First eligible sample or a teleport: no continuity with the last pose. relocate_search clears off_course, so one
		// step at the same pose (moved 0) applies the lost-distance rule before the key is read.
		st.remote_tracked = relocate_quiet(p_slot, st.position);
		if (st.remote_tracked) {
			course->progress(p, st.position, 0.0, false, current_tick, p_slot);
		}
	} else {
		course->progress(p, st.position, (double)(st.position - st.remote_prev_position).length(), false, current_tick, p_slot);
	}
	st.remote_prev_position = st.position;
	if (st.remote_tracked && !p->is_off_course()) {
		st.remote_key = p->get_distance();
	}
}

/// Hook, stage 6: kart-vs-kart contact (stories 022 and 023).
void RaceSim::hook_contact() {
	if (!with_bodies) {
		return;
	}
	// Story 022: local and bot karts stepped this tick (held karts sit out). The pre-contact snapshot is the body state after
	// stage 4; the debug-cull key is the CourseProgress distance of record (shipped contact ignores it, ADR-0003 v6). Story 023: FROZEN bodies sit out too, and every
	// contact-eligible remote kart with a contact shape is captured at its sampled pose, keyed by the distance at that pose.
	contact.begin();
	for (int64_t s = 0; s < slot_count_; s++) {
		SlotState &st = slots[(size_t)s];
		st.contact_key = std::numeric_limits<double>::quiet_NaN();
		if (roles[(size_t)s] == rl::ROLE_REMOTE) {
			if (st.contact_eligible && remote_has_shape[(size_t)s] != 0) {
				st.contact_key = st.remote_key;
				contact.capture_remote(s, st.position, st.basis, st.velocity, remote_shapes[(size_t)s], st.contact_key, st.remote_pose_tick);
			}
		} else if (slot_is_stepped(s) && !bodies[(size_t)s]->contact_frozen()) {
			st.contact_key = broadphase_key(s);
			contact.capture(s, *bodies[(size_t)s].ptr(), st.contact_key, roles[(size_t)s] == rl::ROLE_BOT);
		}
	}
	const uint64_t bumped = contact.resolve(bodies.data());
	// Story 023: one KNOCK event per bump for a remote kart, in pair order (sending them is story 048).
	for (int e = 0; e < contact.event_count(); e++) {
		const dk::ContactBump &b = contact.event_at(e);
		float payload[rl::EVENT_PAYLOAD_KNOCK];
		payload[rl::EVENT_KNOCK_X] = b.impulse.x;
		payload[rl::EVENT_KNOCK_Y] = b.impulse.y;
		payload[rl::EVENT_KNOCK_Z] = b.impulse.z;
		payload[rl::EVENT_KNOCK_STRENGTH] = (float)b.strength;
		payload[rl::EVENT_KNOCK_FROM] = (float)b.from_slot;
		// The receiver refuses a tick outside [0, EVENT_TICK_LIMIT) (story 023 revise, LP2): clamped here, so a row this emits is
		// always accepted. 2^24 ticks is 77 hours at 60 Hz.
		payload[rl::EVENT_KNOCK_TICK] = (float)std::max<int64_t>(0, std::min<int64_t>(b.tick, rl::EVENT_TICK_LIMIT - 1));
		emit_event(b.to_slot, rl::EVENT_KIND_KNOCK, payload, rl::EVENT_PAYLOAD_KNOCK);
	}
	for (int64_t s = 0; s < slot_count_; s++) {
		if (((bumped >> s) & 1) != 0) {
			slots[(size_t)s].speed = (float)bodies[(size_t)s]->contact_speed();
			slots[(size_t)s].bumped = true;
		}
	}
}
/// Hook, stage 7: ranking, laps, respawn, items in flight, hazards. Story 051 fills laps and ranking; respawn, items and
/// hazards wait for their GDDs and stories 052-053.
/// Order (story 051 revise, LP review): a respawn decided in this tick relocates the kart and overwrites PROG_DISTANCE (as
/// place() does), so the respawn step must run BEFORE hook_laps_and_ranking in this hook, never after it: the ranking of a
/// tick is taken on the distances that tick ends with.
void RaceSim::hook_progress_items_hazards() {
	if (course.is_null()) {
		return;
	}
	// Story 051 part 2: Fall & Respawn first, then laps and ranking (fall-and-respawn.md 3.2), so a respawn's distance ranks.
	if (with_bodies && respawn_configured) {
		hook_fall_and_respawn();
	}
	hook_laps_and_ranking();
}
void RaceSim::hook_laps_and_ranking() {
	// Story 051 (Course Data AC10; ADR-0004 section 5): PROG_LAP is the RANKING lap, CourseProgress get_lap() (0 on the grid,
	// +1 per valid forward line crossing; a refused crossing keeps it; a backward crossing lowers it). It is not laps
	// completed: max_lap gets its own field when finish or the HUD needs it, and lap events are edge-detected here from
	// was_new_lap() (stage 4 ran earlier this tick), never by diffing PROG_LAP.
	// Remote slots (story 051 revise, coordinator decision 1): lap and distance come from the slot's own CourseProgress on the
	// drawn pose (remote_progress_update, story 050 D4), the same as a local kart. An untracked or off-course remote keeps its
	// last lap and distance. Story 056 may replace this with the lap and distance received on the wire.
	// Stale distance (LP5): a local or bot slot with progress_lost (no cursor after place()) keeps its last PROG_DISTANCE and
	// ranks on it until the search finds the kart again; the debug contact cull treats the same slot as unkeyed (NaN).
	rl::RankKey keys[rl::MAX_RANKED];
	int32_t order[rl::MAX_RANKED];
	for (int64_t s = 0; s < slot_count_; s++) {
		SlotState &st = slots[(size_t)s];
		const Ref<CourseProgress> &p = progress_states[(size_t)s];
		// Story 051 part 2 (Lap & Position 3.3, 3.4): the PROG_FLAG edges and the finish. The edges are read only when the slot's
		// CourseProgress ran this tick (held, FROZEN or lost slots keep last tick's per-tick flags in the cursor).
		int flags = st.tick_flags;
		st.tick_flags = 0;
		if (roles[(size_t)s] != rl::ROLE_REMOTE) {
			if (p.is_valid()) {
				const int64_t lap = p->get_lap();
				if (st.progress_ran) {
					const bool new_lap = p->was_new_lap();
					const bool refused = p->is_crossing_rejected();
					if (refused) {
						// Exactly one of 16 and 32 (O3): after a wrapped respawn the refusal is by design, not a cheat (story 032 note).
						flags |= st.wrapped_pending ? rl::PROG_FLAG_REFUSED_WRAP : rl::PROG_FLAG_CROSSING_REFUSED;
					}
					if (refused || new_lap || lap > (int64_t)st.prog[rl::PROG_LAP]) {
						// The next forward line crossing clears the label (fall-and-respawn.md 3.6 step 9, O13).
						st.wrapped_pending = false;
					}
					if (new_lap) {
						flags |= rl::PROG_FLAG_NEW_LAP;
						st.lap_start_tick = current_tick;
					}
				}
				st.prog[rl::PROG_LAP] = (double)lap;
				st.max_lap = p->get_max_lap();
			}
		} else if (p.is_valid() && st.remote_tracked && !p->is_off_course()) {
			// Remote (O4): NEW_LAP from the drawn-pose CourseProgress stepped in this tick's set_remote; never 16, 32 or 64.
			st.prog[rl::PROG_LAP] = (double)p->get_lap();
			st.prog[rl::PROG_DISTANCE] = p->get_distance();
			if (p->was_new_lap()) {
				flags |= rl::PROG_FLAG_NEW_LAP;
				st.lap_start_tick = current_tick;
			}
			st.max_lap = p->get_max_lap();
		}
		// F1: finished on the tick max_lap reaches lap_count + 1; set once, never reverts (L5, L6).
		if (lap_count > 0 && st.finish_tick < 0 && st.max_lap >= lap_count + 1) {
			st.finish_tick = current_tick;
		}
		if (st.finish_tick >= 0) {
			flags |= rl::PROG_FLAG_FINISHED;
		}
		st.prog[rl::PROG_FLAGS] = (double)flags;
		// ADR-0004 section 5 v3.5: finished karts first by finish tick, then slot (KartRanking).
		keys[s].finish_tick = st.finish_tick >= 0 ? st.finish_tick : rl::NOT_FINISHED;
		keys[s].lap = (int64_t)st.prog[rl::PROG_LAP];
		keys[s].distance = st.prog[rl::PROG_DISTANCE];
		keys[s].slot = s;
	}
	// KartRanking (story 033), every tick, allocation-free: PROG_RANK is the 0-based place, ties to the lower slot.
	rl::rank_karts(keys, slot_count_, order);
	for (int64_t r = 0; r < slot_count_; r++) {
		slots[(size_t)order[r]].prog[rl::PROG_RANK] = (double)r;
	}
}
void RaceSim::hook_fall_and_respawn() {
	// fall-and-respawn.md 3.2, per simulated slot in slot order: immunity countdown, the out-of-play step, then the fall check.
	for (int64_t s = 0; s < slot_count_; s++) {
		if (roles[(size_t)s] == rl::ROLE_REMOTE || progress_states[(size_t)s].is_null()) {
			continue;
		}
		SlotState &st = slots[(size_t)s];
		const Ref<CourseProgress> &p = progress_states[(size_t)s];
		if (st.immunity_ticks > 0) {
			st.immunity_ticks -= 1;
		}
		if (st.fr_state != FR_ACTIVE) {
			st.out_ticks -= 1;
			if (st.out_ticks <= 0) {
				respawn_slot(s);
			}
			continue;
		}
		// O4: a held kart is never checked. A slot with no cursor (progress_lost) has no off-course state or safe gate to test.
		if (st.held || st.progress_lost) {
			st.air_ticks = 0;
			continue;
		}
		// F1, O2: the airtime counter runs while airborne and off course, and resets otherwise.
		const bool off = p->is_off_course();
		st.air_ticks = (st.grounded < 0.5f && off) ? st.air_ticks + 1 : 0;
		if (!off) {
			continue;
		}
		Transform3D pose;
		int64_t gate = -1;
		int64_t link = -1;
		if (!course->respawn_target_quiet(p, false, pose, gate, link)) {
			continue;
		}
		// F1 (O1): the depth test only off course; both comparisons strict. World Y (ADR-0001 Y-up).
		if ((double)pose.origin.y - (double)st.position.y > fall_depth || st.air_ticks > fall_air_ticks) {
			start_fall(s);
		}
	}
}

void RaceSim::start_fall(int64_t p_slot) {
	SlotState &st = slots[(size_t)p_slot];
	KartBody &body = *bodies[(size_t)p_slot].ptr();
	st.fr_state = FR_FALLING;
	st.out_ticks = fall_delay_ticks;
	// 3.4 step 5: a fall inside the last respawn's immunity takes the fallback respawn (O9).
	st.repeat_sink = st.immunity_ticks > 0;
	st.gate_sink = false;
	st.air_ticks = 0;
	// F3: v_fall(0) = max(0, -velocity . up_world), world up +Y (O7); the drop is the FROZEN body's own step (ADR-0003 v5 s8).
	body.start_fall(std::max(0.0, -(double)st.velocity.y), fall_floor_y);
	// 3.4 step 4: drift ended without its boost, boost and trick cleared (DriveState reset, the respawn event of GDD 3.2).
	drives[(size_t)p_slot]->reset();
	float row[rl::SNAP_STRIDE];
	body.write_row(row);
	take_body_row(p_slot, row);
}

void RaceSim::respawn_slot(int64_t p_slot) {
	SlotState &st = slots[(size_t)p_slot];
	const Ref<CourseProgress> &p = progress_states[(size_t)p_slot];
	const bool fallback = st.repeat_sink || st.gate_sink;
	const int64_t safe = p->get_safe_gate();
	Transform3D pose;
	int64_t gate = -1;
	int64_t link = -1;
	if (!course->respawn_target_quiet(p, fallback, pose, gate, link) || !course->relocate_quiet(p, gate, link, pose.origin)) {
		// Cannot happen on a loaded course (the safe gate is a gate of it): stay out of play and retry next tick.
		st.out_ticks = 1;
		return;
	}
	// 3.6 step 9 (O13): a respawn whose s lies past the safe gate's gate_s is behind the line across the wrap.
	const double gs = course->gate_s(safe);
	st.wrapped_pending = p->get_s() > gs + CourseRuntime::s_tolerance(gs);
	KartBody &body = *bodies[(size_t)p_slot].ptr();
	body.set_frozen(false);
	// The respawn event (ADR-0003 section 8): velocity, knock, pending_push, spring, support and pair memory cleared.
	body.place(pose.origin, pose.basis);
	body.set_last_teleport_tick(current_tick);
	// F4: speed = respawn_speed_frac x max_speed along the respawn's forward.
	body.set_heading_speed(respawn_speed_frac * body.vehicle_params().max_speed);
	drives[(size_t)p_slot]->reset();
	float row[rl::SNAP_STRIDE];
	body.write_row(row);
	take_body_row(p_slot, row);
	st.moved = 0.0;
	st.teleported_pending = true;
	st.fr_state = FR_ACTIVE;
	st.out_ticks = 0;
	st.immunity_ticks = immunity_ticks_n;
	st.respawn_count += 1;
	st.air_ticks = 0;
	st.tick_flags |= rl::PROG_FLAG_RESPAWNED;
	st.prog[rl::PROG_DISTANCE] = p->get_distance();
}

void RaceSim::hook_air_events(int64_t p_slot) {
	// The caller checked with_bodies. The body's events were cleared before this tick's step (hook_integrate_body), so these are this tick's bits.
	const KartBody &body = *bodies[(size_t)p_slot].ptr();
	const int64_t events = body.get_events();
	drives[(size_t)p_slot]->take_air_events_native((events & dk::EV_TOOK_OFF) != 0, (events & dk::EV_LANDED) != 0,
			body.get_land_airtime(), body.get_land_impact(), body.get_land_hop_airborne());
}
// PER_TICK_END
// ---------------------------------------------------------------------------------------------------------------

void RaceSim::place(int64_t p_slot, const PackedFloat32Array &p_pose_packed) {
	RS_GUARD_BUILT("place");
	ERR_FAIL_COND_MSG(phase != 0, "RaceSim.place: allowed only between end_tick and the next begin_tick");
	ERR_FAIL_INDEX_MSG(p_slot, slot_count_, "RaceSim.place: slot out of range");
	ERR_FAIL_COND_MSG(roles[(size_t)p_slot] == rl::ROLE_REMOTE, "RaceSim.place: a remote slot has no body");
	ERR_FAIL_COND_MSG(p_pose_packed.size() != rl::PLACE_STRIDE, "RaceSim.place: the pose is PLACE_STRIDE floats (position, basis columns)");
	const float *pose = p_pose_packed.ptr();
	ERR_FAIL_COND_MSG(!all_finite(pose, rl::PLACE_STRIDE), "RaceSim.place: the pose holds a non-finite value");
	SlotState &st = slots[(size_t)p_slot];
	if (with_bodies) {
		// Refuse what the body would refuse, before any state changes (one shared check).
		const Basis wanted = basis_from(pose + 3);
		const String problem = KartBody::place_problem(Vector3(pose[0], pose[1], pose[2]), wanted);
		ERR_FAIL_COND_MSG(!problem.is_empty(), String("RaceSim.place: ") + problem);
		if (st.fr_state != FR_ACTIVE) {
			// Story 051 part 2: a grid or debug place ends a fall or sink without a respawn.
			bodies[(size_t)p_slot]->set_frozen(false);
		}
		bodies[(size_t)p_slot]->place(Vector3(pose[0], pose[1], pose[2]), wanted);
		// Story 023 (ADR-0003 section 8): the teleport tick on the race timeline is the first tick after this place (the one whose
		// snapshot carries `teleported`); a received bump detected against an earlier pose is dropped.
		bodies[(size_t)p_slot]->set_last_teleport_tick(current_tick + 1);
		// Race start and respawn reset the drive state (story 012 criterion 2).
		drives[(size_t)p_slot]->reset();
		if (course.is_valid()) {
			// Keep the cursor on a sector of this course at the new pose (start_progress then sets the grid state). A failed search
			// (no usable sector there) leaves the cursor stale: the slot is unkeyed (NaN) until a search succeeds (story 050 LP3).
			st.progress_lost = !relocate_quiet(p_slot, Vector3(pose[0], pose[1], pose[2]));
			if (!st.progress_lost) {
				st.prog[rl::PROG_DISTANCE] = progress_states[(size_t)p_slot]->get_distance();
			}
		}
		float row[rl::SNAP_STRIDE];
		bodies[(size_t)p_slot]->write_row(row);
		take_body_row(p_slot, row);
	} else {
		st.position = Vector3(pose[0], pose[1], pose[2]);
		st.basis = basis_from(pose + 3);
	}
	st.velocity = Vector3();
	st.speed = 0.0f;
	st.teleported_pending = true;
	st.fr_state = FR_ACTIVE;
	st.out_ticks = 0;
	st.air_ticks = 0;
	// Story 050: arm the race start; it is decided at the first unheld drive row after a held one (Driving & Drift 3.1.9).
	st.start_armed = true;
	st.start_held = false;
	st.throttle_down = false;
	st.press_tick = -1;
	// Write the slot's row into the published snapshot now (between ticks only), so snapshots() shows the pose and the
	// teleported flag before the next tick. A consumer holding the array keeps the old row (one copy is paid; the start grid
	// is not a per-tick path). The row's tick field keeps the published tick.
	const int64_t row_tick = (int64_t)snap_buf[published].ptr()[p_slot * rl::SNAP_STRIDE + rl::SNAP_TICK];
	write_snapshot_row(snap_buf[published].ptrw() + p_slot * rl::SNAP_STRIDE, p_slot, row_tick);
}

bool RaceSim::start_progress(int64_t p_slot, int64_t p_grid_index) {
	ERR_FAIL_COND_V_MSG(!built, false, "RaceSim.start_progress: the object is not built");
	ERR_FAIL_COND_V_MSG(phase != 0, false, "RaceSim.start_progress: allowed only between end_tick and the next begin_tick");
	ERR_FAIL_INDEX_V_MSG(p_slot, slot_count_, false, "RaceSim.start_progress: slot out of range");
	ERR_FAIL_COND_V_MSG(course.is_null(), false, "RaceSim.start_progress: the setup has no course");
	ERR_FAIL_COND_V_MSG(roles[(size_t)p_slot] == rl::ROLE_REMOTE || progress_states[(size_t)p_slot].is_null(), false, "RaceSim.start_progress: a remote slot has no grid progress");
	if (!course->init_grid_progress(progress_states[(size_t)p_slot], p_grid_index)) {
		return false;
	}
	SlotState &st = slots[(size_t)p_slot];
	st.progress_lost = false;
	st.prog[rl::PROG_DISTANCE] = progress_states[(size_t)p_slot]->get_distance();
	// Story 051 part 2: a grid start resets the lap_state() fields and the wrapped-respawn label.
	st.max_lap = 0;
	st.finish_tick = -1;
	st.lap_start_tick = -1;
	st.wrapped_pending = false;
	return true;
}

void RaceSim::mark_resynced(int64_t p_slot_mask, int64_t p_next_tick) {
	RS_GUARD_BUILT("mark_resynced");
	ERR_FAIL_COND_MSG(phase != 0, "RaceSim.mark_resynced: allowed only between end_tick and the next begin_tick");
	ERR_FAIL_COND_MSG(p_slot_mask < 0 || (p_slot_mask >> slot_count_) != 0, "RaceSim.mark_resynced: the mask names a slot out of range");
	ERR_FAIL_COND_MSG(p_next_tick <= current_tick, "RaceSim.mark_resynced: next_tick must be after the last tick run (the jump target + 1)");
	for (int64_t s = 0; s < slot_count_; s++) {
		ERR_FAIL_COND_MSG(((p_slot_mask >> s) & 1) != 0 && roles[(size_t)s] == rl::ROLE_REMOTE, "RaceSim.mark_resynced: the mask names a remote slot");
	}
	for (int64_t s = 0; s < slot_count_; s++) {
		if (((p_slot_mask >> s) & 1) == 0) {
			continue;
		}
		slots[(size_t)s].teleported_pending = true;
		if (with_bodies) {
			// The first tick after the jump (ADR-0003 section 8), not the last tick run + 1: ticks in between were skipped.
			bodies[(size_t)s]->set_last_teleport_tick(p_next_tick);
		}
	}
}

bool RaceSim::has_course() const {
	ERR_FAIL_COND_V_MSG(!built, false, "RaceSim.has_course: the object is not built");
	return course.is_valid();
}

bool RaceSim::is_mirrored() const {
	ERR_FAIL_COND_V_MSG(!built, false, "RaceSim.is_mirrored: the object is not built");
	return mirrored;
}

double RaceSim::course_lap_length() const {
	ERR_FAIL_COND_V_MSG(!built, 0.0, "RaceSim.course_lap_length: the object is not built");
	return course.is_valid() ? course->lap_length() : 0.0;
}

namespace {
/// configure_respawn's float keys (RespawnTuning.pack_native(), fall-and-respawn.md section 7).
const char *const RESPAWN_FLOAT_KEYS[] = { "fall_respawn_depth", "fall_respawn_time", "fall_respawn_delay", "respawn_sink_time",
	"respawn_speed_frac", "respawn_immunity_time", "fall_floor_y" };
constexpr int RESPAWN_FLOAT_KEY_COUNT = 7;

/// GDD F2: N(t) = max(1, round(t / SIM_DT)). Load time.
int64_t seconds_to_ticks(double p_seconds) {
	return std::max<int64_t>(1, (int64_t)std::llround(p_seconds / DogworksCore::SIM_DT));
}

/// The refusal of a configure_respawn packed form, naming the key; empty when usable. Load time.
String respawn_problem(const Dictionary &p_packed) {
	const String head = "RaceSim.configure_respawn: ";
	const Array keys = p_packed.keys();
	for (int64_t i = 0; i < keys.size(); i++) {
		if (keys[i].get_type() != Variant::STRING && keys[i].get_type() != Variant::STRING_NAME) {
			return head + String("a key is not a String");
		}
		const String k = keys[i];
		bool known = k == "schema_version";
		for (int j = 0; j < RESPAWN_FLOAT_KEY_COUNT; j++) {
			known = known || k == RESPAWN_FLOAT_KEYS[j];
		}
		if (!known) {
			return head + String("unknown key '") + k + String("'");
		}
	}
	if (!p_packed.has("schema_version")) {
		return head + String("missing key 'schema_version'");
	}
	const Variant version = p_packed.get("schema_version", Variant());
	if (version.get_type() != Variant::INT) {
		return head + String("'schema_version' is not an int");
	}
	if ((int64_t)version != rl::RESPAWN_SCHEMA_VERSION) {
		return head + String("'schema_version' is ") + String::num_int64((int64_t)version) + String(", expected ") + String::num_int64(rl::RESPAWN_SCHEMA_VERSION);
	}
	for (int j = 0; j < RESPAWN_FLOAT_KEY_COUNT; j++) {
		const String k = RESPAWN_FLOAT_KEYS[j];
		if (!p_packed.has(k)) {
			return head + String("missing key '") + k + String("'");
		}
		const Variant v = p_packed.get(k, Variant());
		if (v.get_type() != Variant::FLOAT) {
			return head + String("'") + k + String("' is not a float");
		}
		const double x = v;
		if (!std::isfinite(x)) {
			return head + String("'") + k + String("' is not finite");
		}
		if (k == "fall_respawn_depth" && !(x > 0.0)) {
			return head + String("'") + k + String("' must be > 0");
		}
		if (k != "fall_floor_y" && k != "fall_respawn_depth" && x < 0.0) {
			return head + String("'") + k + String("' must be >= 0");
		}
	}
	return String();
}
} // namespace

String RaceSim::configure_respawn(const Dictionary &p_packed) {
	ERR_FAIL_COND_V_MSG(!built, "RaceSim.configure_respawn: the object is not built", "RaceSim.configure_respawn: the object is not built");
	ERR_FAIL_COND_V_MSG(phase != 0, "RaceSim.configure_respawn: allowed only between end_tick and the next begin_tick", "RaceSim.configure_respawn: allowed only between end_tick and the next begin_tick");
	const String problem = respawn_problem(p_packed);
	ERR_FAIL_COND_V_MSG(!problem.is_empty(), problem, problem);
	fall_depth = (double)p_packed.get("fall_respawn_depth", Variant());
	fall_air_ticks = seconds_to_ticks((double)p_packed.get("fall_respawn_time", Variant()));
	fall_delay_ticks = seconds_to_ticks((double)p_packed.get("fall_respawn_delay", Variant()));
	sink_ticks = seconds_to_ticks((double)p_packed.get("respawn_sink_time", Variant()));
	immunity_ticks_n = seconds_to_ticks((double)p_packed.get("respawn_immunity_time", Variant()));
	respawn_speed_frac = (double)p_packed.get("respawn_speed_frac", Variant());
	fall_floor_y = (double)p_packed.get("fall_floor_y", Variant());
	respawn_configured = true;
	return String();
}

String RaceSim::configure_laps(int64_t p_lap_count) {
	ERR_FAIL_COND_V_MSG(!built, "RaceSim.configure_laps: the object is not built", "RaceSim.configure_laps: the object is not built");
	ERR_FAIL_COND_V_MSG(phase != 0, "RaceSim.configure_laps: allowed only between end_tick and the next begin_tick", "RaceSim.configure_laps: allowed only between end_tick and the next begin_tick");
	if (p_lap_count < 1 || p_lap_count > rl::MAX_LAP_COUNT) {
		const String problem = "RaceSim.configure_laps: 'lap_count' is " + String::num_int64(p_lap_count) + ", must be 1.." + String::num_int64(rl::MAX_LAP_COUNT);
		ERR_PRINT(problem);
		return problem;
	}
	lap_count = p_lap_count;
	return String();
}

void RaceSim::hold(int64_t p_slot_mask) {
	RS_GUARD_BUILT("hold");
	ERR_FAIL_COND_MSG(phase != 0, "RaceSim.hold: allowed only between end_tick and the next begin_tick");
	ERR_FAIL_COND_MSG(p_slot_mask < 0 || (p_slot_mask >> slot_count_) != 0, "RaceSim.hold: the mask names a slot out of range");
	for (int64_t s = 0; s < slot_count_; s++) {
		ERR_FAIL_COND_MSG(((p_slot_mask >> s) & 1) != 0 && roles[(size_t)s] == rl::ROLE_REMOTE, "RaceSim.hold: a remote slot has no body to hold");
	}
	hold_pending = p_slot_mask;
}

PackedFloat32Array RaceSim::snapshots() const {
	ERR_FAIL_COND_V_MSG(!built, PackedFloat32Array(), "RaceSim.snapshots: the object is not built");
	return snap_buf[published];
}

PackedFloat32Array RaceSim::progress() const {
	ERR_FAIL_COND_V_MSG(!built, PackedFloat32Array(), "RaceSim.progress: the object is not built");
	return prog_buf[published];
}

PackedInt32Array RaceSim::lap_state() const {
	ERR_FAIL_COND_V_MSG(!built, PackedInt32Array(), "RaceSim.lap_state: the object is not built");
	return lap_buf[published];
}

PackedFloat64Array RaceSim::stage_usec() const {
	ERR_FAIL_COND_V_MSG(!built, PackedFloat64Array(), "RaceSim.stage_usec: the object is not built");
	return usec_buf[published];
}

PackedInt32Array RaceSim::event_headers() const {
	ERR_FAIL_COND_V_MSG(!built, PackedInt32Array(), "RaceSim.event_headers: the object is not built");
	return head_buf[published];
}

PackedFloat32Array RaceSim::event_payload() const {
	ERR_FAIL_COND_V_MSG(!built, PackedFloat32Array(), "RaceSim.event_payload: the object is not built");
	return payload_buf[published];
}

int64_t RaceSim::event_count() const {
	ERR_FAIL_COND_V_MSG(!built, 0, "RaceSim.event_count: the object is not built");
	return event_rows[published];
}

bool RaceSim::events_overflowed() const {
	ERR_FAIL_COND_V_MSG(!built, false, "RaceSim.events_overflowed: the object is not built");
	return overflow_now || overflow_published;
}

Vector3 RaceSim::snapshot_position(int64_t p_slot) const {
	ERR_FAIL_COND_V_MSG(!built, Vector3(), "RaceSim.snapshot_position: the object is not built");
	ERR_FAIL_INDEX_V_MSG(p_slot, slot_count_, Vector3(), "RaceSim.snapshot_position: slot out of range");
	const float *row = snap_buf[published].ptr() + p_slot * rl::SNAP_STRIDE;
	return Vector3(row[rl::SNAP_POS], row[rl::SNAP_POS + 1], row[rl::SNAP_POS + 2]);
}

Basis RaceSim::snapshot_basis(int64_t p_slot) const {
	ERR_FAIL_COND_V_MSG(!built, Basis(), "RaceSim.snapshot_basis: the object is not built");
	ERR_FAIL_INDEX_V_MSG(p_slot, slot_count_, Basis(), "RaceSim.snapshot_basis: slot out of range");
	return basis_from(snap_buf[published].ptr() + p_slot * rl::SNAP_STRIDE + rl::SNAP_BASIS);
}

Vector3 RaceSim::snapshot_velocity(int64_t p_slot) const {
	ERR_FAIL_COND_V_MSG(!built, Vector3(), "RaceSim.snapshot_velocity: the object is not built");
	ERR_FAIL_INDEX_V_MSG(p_slot, slot_count_, Vector3(), "RaceSim.snapshot_velocity: slot out of range");
	const float *row = snap_buf[published].ptr() + p_slot * rl::SNAP_STRIDE;
	return Vector3(row[rl::SNAP_VEL], row[rl::SNAP_VEL + 1], row[rl::SNAP_VEL + 2]);
}

double RaceSim::snapshot_speed(int64_t p_slot) const {
	ERR_FAIL_COND_V_MSG(!built, 0.0, "RaceSim.snapshot_speed: the object is not built");
	ERR_FAIL_INDEX_V_MSG(p_slot, slot_count_, 0.0, "RaceSim.snapshot_speed: slot out of range");
	return snap_buf[published].ptr()[p_slot * rl::SNAP_STRIDE + rl::SNAP_SPEED];
}

int64_t RaceSim::snapshot_flags(int64_t p_slot) const {
	ERR_FAIL_COND_V_MSG(!built, 0, "RaceSim.snapshot_flags: the object is not built");
	ERR_FAIL_INDEX_V_MSG(p_slot, slot_count_, 0, "RaceSim.snapshot_flags: slot out of range");
	return (int64_t)snap_buf[published].ptr()[p_slot * rl::SNAP_STRIDE + rl::SNAP_FLAGS];
}

double RaceSim::progress_distance(int64_t p_slot) const {
	ERR_FAIL_COND_V_MSG(!built, 0.0, "RaceSim.progress_distance: the object is not built");
	ERR_FAIL_INDEX_V_MSG(p_slot, slot_count_, 0.0, "RaceSim.progress_distance: slot out of range");
	return prog_buf[published].ptr()[p_slot * rl::PROG_STRIDE + rl::PROG_DISTANCE];
}

int64_t RaceSim::progress_lap(int64_t p_slot) const {
	ERR_FAIL_COND_V_MSG(!built, 0, "RaceSim.progress_lap: the object is not built");
	ERR_FAIL_INDEX_V_MSG(p_slot, slot_count_, 0, "RaceSim.progress_lap: slot out of range");
	return (int64_t)prog_buf[published].ptr()[p_slot * rl::PROG_STRIDE + rl::PROG_LAP];
}

int64_t RaceSim::progress_rank(int64_t p_slot) const {
	ERR_FAIL_COND_V_MSG(!built, 0, "RaceSim.progress_rank: the object is not built");
	ERR_FAIL_INDEX_V_MSG(p_slot, slot_count_, 0, "RaceSim.progress_rank: slot out of range");
	return (int64_t)prog_buf[published].ptr()[p_slot * rl::PROG_STRIDE + rl::PROG_RANK];
}

int64_t RaceSim::slot_count() const {
	ERR_FAIL_COND_V_MSG(!built, 0, "RaceSim.slot_count: the object is not built");
	return slot_count_;
}

PackedInt32Array RaceSim::slot_roles() const {
	ERR_FAIL_COND_V_MSG(!built, PackedInt32Array(), "RaceSim.slot_roles: the object is not built");
	PackedInt32Array out;
	out.resize((int64_t)roles.size());
	for (size_t i = 0; i < roles.size(); i++) {
		out[(int64_t)i] = roles[i];
	}
	return out;
}

int64_t RaceSim::local_slot_count() const {
	ERR_FAIL_COND_V_MSG(!built, 0, "RaceSim.local_slot_count: the object is not built");
	return local_count;
}

int64_t RaceSim::event_capacity() const {
	ERR_FAIL_COND_V_MSG(!built, 0, "RaceSim.event_capacity: the object is not built");
	return capacity;
}

int64_t RaceSim::consumer_count() const {
	ERR_FAIL_COND_V_MSG(!built, 0, "RaceSim.consumer_count: the object is not built");
	return (int64_t)rngs.size();
}

int64_t RaceSim::consumer_seed(int64_t p_consumer) const {
	ERR_FAIL_COND_V_MSG(!built, 0, "RaceSim.consumer_seed: the object is not built");
	ERR_FAIL_INDEX_V_MSG(p_consumer, (int64_t)seeds.size(), 0, "RaceSim.consumer_seed: consumer out of range");
	return seeds[(size_t)p_consumer];
}

int64_t RaceSim::tick() const {
	ERR_FAIL_COND_V_MSG(!built, 0, "RaceSim.tick: the object is not built");
	return current_tick;
}

double RaceSim::tick_time() const {
	ERR_FAIL_COND_V_MSG(!built, 0.0, "RaceSim.tick_time: the object is not built");
	return current_t;
}

bool RaceSim::has_bodies() const {
	ERR_FAIL_COND_V_MSG(!built, false, "RaceSim.has_bodies: the object is not built");
	return with_bodies;
}

bool RaceSim::slot_grounded(int64_t p_slot) const {
	ERR_FAIL_COND_V_MSG(!built, false, "RaceSim.slot_grounded: the object is not built");
	ERR_FAIL_INDEX_V_MSG(p_slot, slot_count_, false, "RaceSim.slot_grounded: slot out of range");
	ERR_FAIL_COND_V_MSG(!with_bodies || bodies[(size_t)p_slot].is_null(), false, "RaceSim.slot_grounded: the slot has no body");
	return bodies[(size_t)p_slot]->is_grounded();
}

int64_t RaceSim::slot_surface_id(int64_t p_slot) const {
	ERR_FAIL_COND_V_MSG(!built, 0, "RaceSim.slot_surface_id: the object is not built");
	ERR_FAIL_INDEX_V_MSG(p_slot, slot_count_, 0, "RaceSim.slot_surface_id: slot out of range");
	ERR_FAIL_COND_V_MSG(!with_bodies || bodies[(size_t)p_slot].is_null(), 0, "RaceSim.slot_surface_id: the slot has no body");
	return bodies[(size_t)p_slot]->get_surface_id();
}

double RaceSim::collision_usec() const {
	ERR_FAIL_COND_V_MSG(!built, 0.0, "RaceSim.collision_usec: the object is not built");
	return collision_published;
}

Ref<KartBody> RaceSim::debug_body(int64_t p_slot) const {
	ERR_FAIL_COND_V_MSG(!built, Ref<KartBody>(), "RaceSim.debug_body: the object is not built");
	ERR_FAIL_INDEX_V_MSG(p_slot, slot_count_, Ref<KartBody>(), "RaceSim.debug_body: slot out of range");
	return with_bodies ? bodies[(size_t)p_slot] : Ref<KartBody>();
}

Ref<CourseProgress> RaceSim::debug_course_progress(int64_t p_slot) const {
	ERR_FAIL_COND_V_MSG(!built, Ref<CourseProgress>(), "RaceSim.debug_course_progress: the object is not built");
	ERR_FAIL_INDEX_V_MSG(p_slot, slot_count_, Ref<CourseProgress>(), "RaceSim.debug_course_progress: slot out of range");
	return course.is_valid() ? progress_states[(size_t)p_slot] : Ref<CourseProgress>();
}

void RaceSim::debug_set_contact_state(int64_t p_slot, const Vector3 &p_position, const Vector3 &p_velocity, double p_speed, const Vector3 &p_support_velocity) {
	ERR_FAIL_COND_MSG(!built, "RaceSim.debug_set_contact_state: the object is not built");
	ERR_FAIL_COND_MSG(phase != 5, "RaceSim.debug_set_contact_state: allowed only between set_remote and step_contact");
	ERR_FAIL_INDEX_MSG(p_slot, slot_count_, "RaceSim.debug_set_contact_state: slot out of range");
	ERR_FAIL_COND_MSG(!with_bodies || bodies[(size_t)p_slot].is_null(), "RaceSim.debug_set_contact_state: the slot has no body");
	bodies[(size_t)p_slot]->set_contact_state(p_position, p_velocity, p_speed, p_support_velocity);
	SlotState &st = slots[(size_t)p_slot];
	st.position = p_position;
	st.velocity = p_velocity;
	st.speed = (float)p_speed;
}

void RaceSim::debug_set_remote_sample(int64_t p_slot, double p_distance, int64_t p_pose_tick) {
	ERR_FAIL_COND_MSG(!built, "RaceSim.debug_set_remote_sample: the object is not built");
	ERR_FAIL_COND_MSG(phase != 5, "RaceSim.debug_set_remote_sample: allowed only between set_remote and step_contact");
	ERR_FAIL_INDEX_MSG(p_slot, slot_count_, "RaceSim.debug_set_remote_sample: slot out of range");
	ERR_FAIL_COND_MSG(roles[(size_t)p_slot] != rl::ROLE_REMOTE, "RaceSim.debug_set_remote_sample: the slot is not remote");
	slots[(size_t)p_slot].remote_key = p_distance;
	slots[(size_t)p_slot].remote_pose_tick = p_pose_tick;
}

void RaceSim::debug_set_frozen(int64_t p_slot, bool p_frozen) {
	ERR_FAIL_COND_MSG(!built, "RaceSim.debug_set_frozen: the object is not built");
	ERR_FAIL_COND_MSG(phase != 0, "RaceSim.debug_set_frozen: allowed only between end_tick and the next begin_tick");
	ERR_FAIL_INDEX_MSG(p_slot, slot_count_, "RaceSim.debug_set_frozen: slot out of range");
	ERR_FAIL_COND_MSG(!with_bodies || bodies[(size_t)p_slot].is_null(), "RaceSim.debug_set_frozen: the slot has no body");
	bodies[(size_t)p_slot]->set_frozen(p_frozen);
}

void RaceSim::debug_set_broadphase(bool p_enabled) {
	ERR_FAIL_COND_MSG(!built, "RaceSim.debug_set_broadphase: the object is not built");
	contact.set_broadphase(p_enabled);
}

void RaceSim::debug_set_lap_length(double p_length) {
	ERR_FAIL_COND_MSG(!built, "RaceSim.debug_set_lap_length: the object is not built");
	contact.set_lap_length(p_length);
}

double RaceSim::debug_contact_window() const {
	ERR_FAIL_COND_V_MSG(!built, 0.0, "RaceSim.debug_contact_window: the object is not built");
	return contact.window();
}

int64_t RaceSim::debug_contact_candidates() const {
	ERR_FAIL_COND_V_MSG(!built, 0, "RaceSim.debug_contact_candidates: the object is not built");
	return contact.candidates();
}

int64_t RaceSim::debug_contact_hits() const {
	ERR_FAIL_COND_V_MSG(!built, 0, "RaceSim.debug_contact_hits: the object is not built");
	return contact.hits();
}

void RaceSim::debug_set_relocate_fails(bool p_fails) {
	ERR_FAIL_COND_MSG(!built, "RaceSim.debug_set_relocate_fails: the object is not built");
#ifdef DEBUG_ENABLED
	debug_relocate_fails = p_fails;
#endif
}

double RaceSim::debug_contact_key(int64_t p_slot) const {
	ERR_FAIL_COND_V_MSG(!built, 0.0, "RaceSim.debug_contact_key: the object is not built");
	ERR_FAIL_INDEX_V_MSG(p_slot, slot_count_, 0.0, "RaceSim.debug_contact_key: slot out of range");
	return slots[(size_t)p_slot].contact_key;
}

Ref<DriveState> RaceSim::debug_drive(int64_t p_slot) const {
	ERR_FAIL_COND_V_MSG(!built, Ref<DriveState>(), "RaceSim.debug_drive: the object is not built");
	ERR_FAIL_INDEX_V_MSG(p_slot, slot_count_, Ref<DriveState>(), "RaceSim.debug_drive: slot out of range");
	return with_bodies ? drives[(size_t)p_slot] : Ref<DriveState>();
}

bool RaceSim::debug_emit_event(int64_t p_slot, int64_t p_kind, const PackedFloat32Array &p_payload) {
	ERR_FAIL_COND_V_MSG(!built, false, "RaceSim.debug_emit_event: the object is not built");
	ERR_FAIL_COND_V_MSG(phase == 0, false, "RaceSim.debug_emit_event: allowed only inside a tick");
	ERR_FAIL_INDEX_V_MSG(p_slot, slot_count_, false, "RaceSim.debug_emit_event: slot out of range");
	const int count = rl::payload_floats(p_kind);
	ERR_FAIL_COND_V_MSG(count < 0, false, "RaceSim.debug_emit_event: unknown kind");
	ERR_FAIL_COND_V_MSG(p_payload.size() != count, false, "RaceSim.debug_emit_event: the payload size does not fit the kind");
	return emit_event(p_slot, p_kind, p_payload.ptr(), count);
}

void RaceSim::debug_write_progress(int64_t p_slot, int64_t p_field, double p_value) {
	ERR_FAIL_COND_MSG(!built, "RaceSim.debug_write_progress: the object is not built");
	ERR_FAIL_COND_MSG(phase == 0, "RaceSim.debug_write_progress: allowed only inside a tick");
	ERR_FAIL_INDEX_MSG(p_slot, slot_count_, "RaceSim.debug_write_progress: slot out of range");
	ERR_FAIL_INDEX_MSG(p_field, rl::PROG_STRIDE, "RaceSim.debug_write_progress: field out of range");
	slots[(size_t)p_slot].prog[p_field] = p_value;
}

int64_t RaceSim::debug_drive_rows(int64_t p_slot) const {
	ERR_FAIL_COND_V_MSG(!built, 0, "RaceSim.debug_drive_rows: the object is not built");
	ERR_FAIL_INDEX_V_MSG(p_slot, slot_count_, 0, "RaceSim.debug_drive_rows: slot out of range");
	return slots[(size_t)p_slot].drive_rows;
}

int64_t RaceSim::debug_start_rows(int64_t p_slot) const {
	ERR_FAIL_COND_V_MSG(!built, 0, "RaceSim.debug_start_rows: the object is not built");
	ERR_FAIL_INDEX_V_MSG(p_slot, slot_count_, 0, "RaceSim.debug_start_rows: slot out of range");
	return slots[(size_t)p_slot].start_rows;
}

int64_t RaceSim::debug_integrated(int64_t p_slot) const {
	ERR_FAIL_COND_V_MSG(!built, 0, "RaceSim.debug_integrated: the object is not built");
	ERR_FAIL_INDEX_V_MSG(p_slot, slot_count_, 0, "RaceSim.debug_integrated: slot out of range");
	return slots[(size_t)p_slot].integrated;
}

int64_t RaceSim::debug_bot_decisions(int64_t p_slot) const {
	ERR_FAIL_COND_V_MSG(!built, 0, "RaceSim.debug_bot_decisions: the object is not built");
	ERR_FAIL_INDEX_V_MSG(p_slot, slot_count_, 0, "RaceSim.debug_bot_decisions: slot out of range");
	return slots[(size_t)p_slot].bot_decisions;
}

double RaceSim::debug_progress_double(int64_t p_slot, int64_t p_field) const {
	ERR_FAIL_COND_V_MSG(!built, 0.0, "RaceSim.debug_progress_double: the object is not built");
	ERR_FAIL_INDEX_V_MSG(p_slot, slot_count_, 0.0, "RaceSim.debug_progress_double: slot out of range");
	ERR_FAIL_INDEX_V_MSG(p_field, rl::PROG_STRIDE, 0.0, "RaceSim.debug_progress_double: field out of range");
	return slots[(size_t)p_slot].prog[p_field];
}

PackedInt32Array RaceSim::debug_respawn_state(int64_t p_slot) const {
	ERR_FAIL_COND_V_MSG(!built, PackedInt32Array(), "RaceSim.debug_respawn_state: the object is not built");
	ERR_FAIL_INDEX_V_MSG(p_slot, slot_count_, PackedInt32Array(), "RaceSim.debug_respawn_state: slot out of range");
	const SlotState &st = slots[(size_t)p_slot];
	PackedInt32Array out;
	out.push_back(st.fr_state);
	out.push_back((int32_t)st.out_ticks);
	out.push_back((int32_t)st.immunity_ticks);
	out.push_back((int32_t)st.air_ticks);
	out.push_back(st.wrapped_pending ? 1 : 0);
	out.push_back((int32_t)st.respawn_count);
	out.push_back(st.repeat_sink ? 1 : 0);
	return out;
}

Dictionary RaceSim::debug_probe_rays(int64_t p_slot) const {
	ERR_FAIL_COND_V_MSG(!built, Dictionary(), "RaceSim.debug_probe_rays: the object is not built");
	ERR_FAIL_INDEX_V_MSG(p_slot, slot_count_, Dictionary(), "RaceSim.debug_probe_rays: slot out of range");
	Dictionary out;
#ifdef DEBUG_ENABLED
	if (!with_bodies || bodies[(size_t)p_slot].is_null()) {
		return out;
	}
	const KartBody &body = *bodies[(size_t)p_slot].ptr();
	const KartBody::DebugRayRecord &r = body.debug_ray_record();
	if (r.tick < 0 || r.count <= 0) {
		return out;
	}
	PackedVector3Array origins;
	PackedVector3Array points;
	PackedByteArray hit;
	PackedByteArray valid;
	PackedByteArray retried;
	PackedVector3Array used;
	for (int i = 0; i < r.count; i++) {
		origins.push_back(r.origin[i]);
		points.push_back(r.point[i]);
		hit.push_back(r.hit[i] ? 1 : 0);
		valid.push_back(r.valid[i] ? 1 : 0);
		retried.push_back(r.retried[i] ? 1 : 0);
		used.push_back(r.used[i]);
	}
	out["tick"] = r.tick;
	out["fresh"] = r.tick == body.get_tick();
	out["dir"] = r.dir;
	out["max_dist"] = r.max_dist;
	out["t"] = r.t;
	out["origins"] = origins;
	out["hit"] = hit;
	out["valid"] = valid;
	out["points"] = points;
	out["retried"] = retried;
	out["used"] = used;
#endif
	return out;
}

int64_t RaceSim::debug_published_index() const {
	ERR_FAIL_COND_V_MSG(!built, 0, "RaceSim.debug_published_index: the object is not built");
	return published;
}
