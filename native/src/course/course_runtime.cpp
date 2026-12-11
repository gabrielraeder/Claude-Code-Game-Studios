#include <limits>
#include "course/course_runtime.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/error_macros.hpp>

#include <cmath>

using namespace godot;
namespace dc = dogworks::course;

void CourseRuntime::_bind_methods() {
	ClassDB::bind_static_method(get_class_static(), D_METHOD("validate_packed", "packed"), &CourseRuntime::validate_packed);
	ClassDB::bind_static_method(get_class_static(), D_METHOD("create", "packed"), &CourseRuntime::create);
	ClassDB::bind_static_method(get_class_static(), D_METHOD("validate_config", "packed"), &CourseRuntime::validate_config);
	ClassDB::bind_method(D_METHOD("reload_config", "packed"), &CourseRuntime::reload_config);
	ClassDB::bind_method(D_METHOD("dispose"), &CourseRuntime::dispose);
	ClassDB::bind_method(D_METHOD("is_built"), &CourseRuntime::is_built);
	ClassDB::bind_method(D_METHOD("is_configured"), &CourseRuntime::is_configured);
	ClassDB::bind_method(D_METHOD("gate_count"), &CourseRuntime::gate_count);
	ClassDB::bind_method(D_METHOD("lap_length"), &CourseRuntime::lap_length);
	ClassDB::bind_method(D_METHOD("progress", "p", "position", "moved", "safe", "tick", "slot"), &CourseRuntime::progress);
	ClassDB::bind_method(D_METHOD("relocate", "p", "sector_gate", "sector_link", "position"), &CourseRuntime::relocate);
	ClassDB::bind_method(D_METHOD("relocate_search", "p", "position"), &CourseRuntime::relocate_search);
	ClassDB::bind_method(D_METHOD("respawn_index", "p", "fallback"), &CourseRuntime::respawn_index);
	ClassDB::bind_method(D_METHOD("respawn_pose", "p", "fallback"), &CourseRuntime::respawn_pose);
	ClassDB::bind_method(D_METHOD("respawn_sector", "p", "fallback"), &CourseRuntime::respawn_sector);
	ClassDB::bind_method(D_METHOD("respawn", "p", "fallback"), &CourseRuntime::respawn);
	ClassDB::bind_method(D_METHOD("init_grid_progress", "p", "slot"), &CourseRuntime::init_grid_progress);
	ClassDB::bind_method(D_METHOD("respawn_count"), &CourseRuntime::respawn_count);
	ClassDB::bind_static_method(get_class_static(), D_METHOD("s_tolerance", "s"), &CourseRuntime::s_tolerance);
	ClassDB::bind_method(D_METHOD("sector_of", "position"), &CourseRuntime::sector_of);
	ClassDB::bind_method(D_METHOD("sector_fraction", "gate", "link", "position"), &CourseRuntime::sector_fraction);
	ClassDB::bind_method(D_METHOD("sector_outside", "gate", "link", "position"), &CourseRuntime::sector_outside);
	ClassDB::bind_method(D_METHOD("fork_lanes"), &CourseRuntime::fork_lanes);
	ClassDB::bind_integer_constant(get_class_static(), StringName(), "COURSE_SCHEMA_VERSION", dc::COURSE_SCHEMA_VERSION);
	ClassDB::bind_integer_constant(get_class_static(), StringName(), "TUNING_SCHEMA_VERSION", dc::TUNING_SCHEMA_VERSION);
	ClassDB::bind_integer_constant(get_class_static(), StringName(), "MAX_SECTOR_STEPS", dc::MAX_SECTOR_STEPS);
	ClassDB::bind_integer_constant(get_class_static(), StringName(), "LOCAL_SEARCH_LINKS", dc::LOCAL_SEARCH_LINKS);
	ClassDB::bind_integer_constant(get_class_static(), StringName(), "GRID_SLOTS", dc::GRID_SLOTS);
}

String CourseRuntime::validate_packed(const Dictionary &p_packed) {
	return dc::validate_course(p_packed);
}

Ref<CourseRuntime> CourseRuntime::create(const Dictionary &p_packed) {
	const String problem = dc::validate_course(p_packed);
	if (!problem.is_empty()) {
		ERR_FAIL_V_MSG(Ref<CourseRuntime>(), String("CourseRuntime.create: ") + problem);
	}
	Ref<CourseRuntime> runtime;
	runtime.instantiate();
	dc::load_course(p_packed, runtime->tables);
	runtime->built = true;
	return runtime;
}

String CourseRuntime::validate_config(const Dictionary &p_packed) {
	return dc::validate_tuning(p_packed);
}

String CourseRuntime::reload_config(const Dictionary &p_packed) {
	ERR_FAIL_COND_V_MSG(!built, String("the runtime is not built"), "CourseRuntime.reload_config: the runtime is not built (use CourseRuntime.create)");
	const String problem = dc::validate_tuning(p_packed);
	if (!problem.is_empty()) {
		return problem;
	}
	dc::load_tuning(p_packed, tuning);
	configured = true;
	return String();
}

void CourseRuntime::dispose() {
	tables = dc::CourseTables();
	tuning = dc::ProgressTuning();
	built = false;
	configured = false;
}

bool CourseRuntime::is_built() const {
	return built;
}

bool CourseRuntime::is_configured() const {
	return configured;
}

int64_t CourseRuntime::gate_count() const {
	ERR_FAIL_COND_V_MSG(!built, -1, "CourseRuntime.gate_count: the runtime is not built (use CourseRuntime.create)");
	return tables.gate_count;
}

double CourseRuntime::lap_length() const {
	ERR_FAIL_COND_V_MSG(!built, -1.0, "CourseRuntime.lap_length: the runtime is not built (use CourseRuntime.create)");
	return tables.lap_length;
}

void CourseRuntime::progress(const Ref<CourseProgress> &p_progress, const Vector3 &p_position, double p_moved, bool p_safe, int64_t p_tick, int64_t p_slot) {
	ERR_FAIL_COND_MSG(!built, "CourseRuntime.progress: the runtime is not built (use CourseRuntime.create)");
	ERR_FAIL_COND_MSG(!configured, "CourseRuntime.progress: no tuning (call reload_config with CourseTuning.pack_native())");
	ERR_FAIL_COND_MSG(p_progress.is_null(), "CourseRuntime.progress: the CourseProgress is null");
	const dc::ProgressState &st = p_progress->state();
	ERR_FAIL_COND_MSG(!dc::sector_valid(tables, st.gate, st.link), "CourseRuntime.progress: the progress cursor is not a sector of this course");
	dc::step_progress(tables, tuning, p_progress->state(), p_position, p_moved, p_safe, p_tick, p_slot);
}

bool CourseRuntime::relocate(const Ref<CourseProgress> &p_progress, int64_t p_sector_gate, int64_t p_sector_link, const Vector3 &p_position) {
	ERR_FAIL_COND_V_MSG(!built, false, "CourseRuntime.relocate: the runtime is not built (use CourseRuntime.create)");
	ERR_FAIL_COND_V_MSG(p_progress.is_null(), false, "CourseRuntime.relocate: the CourseProgress is null");
	ERR_FAIL_COND_V_MSG(!dc::relocate_progress(tables, p_progress->state(), p_sector_gate, p_sector_link, p_position), false,
			"CourseRuntime.relocate: the sector is not a sector of this course, or the position is not finite");
	return true;
}

bool CourseRuntime::relocate_search_quiet(const Ref<CourseProgress> &p_progress, const Vector3 &p_position) {
	if (!built || p_progress.is_null()) {
		return false;
	}
	return dc::relocate_search(tables, p_progress->state(), p_position);
}

bool CourseRuntime::respawn_target_quiet(const Ref<CourseProgress> &p_progress, bool p_fallback, Transform3D &r_pose, int64_t &r_gate, int64_t &r_link) const {
	if (!built || p_progress.is_null()) {
		return false;
	}
	const int64_t r = dc::respawn_index(tables, p_progress->state(), p_fallback);
	if (r < 0) {
		return false;
	}
	r_pose = tables.respawn_pose[(size_t)r];
	r_gate = tables.respawn_sector_gate[(size_t)r];
	r_link = tables.respawn_sector_link[(size_t)r];
	return true;
}

bool CourseRuntime::relocate_quiet(const Ref<CourseProgress> &p_progress, int64_t p_sector_gate, int64_t p_sector_link, const Vector3 &p_position) {
	if (!built || p_progress.is_null()) {
		return false;
	}
	return dc::relocate_progress(tables, p_progress->state(), p_sector_gate, p_sector_link, p_position);
}

double CourseRuntime::gate_s(int64_t p_gate) const {
	if (!built || p_gate < 0 || p_gate >= tables.gate_count) {
		return std::numeric_limits<double>::quiet_NaN();
	}
	return tables.s[(size_t)p_gate];
}

bool CourseRuntime::relocate_search(const Ref<CourseProgress> &p_progress, const Vector3 &p_position) {
	ERR_FAIL_COND_V_MSG(!built, false, "CourseRuntime.relocate_search: the runtime is not built (use CourseRuntime.create)");
	ERR_FAIL_COND_V_MSG(p_progress.is_null(), false, "CourseRuntime.relocate_search: the CourseProgress is null");
	ERR_FAIL_COND_V_MSG(!dc::relocate_search(tables, p_progress->state(), p_position), false,
			"CourseRuntime.relocate_search: the position is not finite, or no sector is usable there");
	return true;
}

int64_t CourseRuntime::respawn_lookup(const Ref<CourseProgress> &p_progress, bool p_fallback, const char *p_method) const {
	ERR_FAIL_COND_V_MSG(!built, -1, String("CourseRuntime.") + p_method + ": the runtime is not built (use CourseRuntime.create)");
	ERR_FAIL_COND_V_MSG(p_progress.is_null(), -1, String("CourseRuntime.") + p_method + ": the CourseProgress is null");
	const int64_t r = dc::respawn_index(tables, p_progress->state(), p_fallback);
	ERR_FAIL_COND_V_MSG(r < 0, -1, String("CourseRuntime.") + p_method + ": the progress safe gate is not a gate of this course");
	return r;
}

int64_t CourseRuntime::respawn_index(const Ref<CourseProgress> &p_progress, bool p_fallback) const {
	return respawn_lookup(p_progress, p_fallback, "respawn_index");
}

Transform3D CourseRuntime::respawn_pose(const Ref<CourseProgress> &p_progress, bool p_fallback) const {
	const int64_t r = respawn_lookup(p_progress, p_fallback, "respawn_pose");
	return r < 0 ? Transform3D() : tables.respawn_pose[(size_t)r];
}

Vector2i CourseRuntime::respawn_sector(const Ref<CourseProgress> &p_progress, bool p_fallback) const {
	const int64_t r = respawn_lookup(p_progress, p_fallback, "respawn_sector");
	return r < 0 ? Vector2i(-1, -1) : Vector2i(tables.respawn_sector_gate[(size_t)r], tables.respawn_sector_link[(size_t)r]);
}

bool CourseRuntime::respawn(const Ref<CourseProgress> &p_progress, bool p_fallback) {
	const int64_t r = respawn_lookup(p_progress, p_fallback, "respawn");
	return r >= 0 && dc::respawn_progress_at(tables, p_progress->state(), r);
}

double CourseRuntime::s_tolerance(double p_s) {
	return dc::s_tolerance(p_s);
}

bool CourseRuntime::init_grid_progress(const Ref<CourseProgress> &p_progress, int64_t p_slot) {
	ERR_FAIL_COND_V_MSG(!built, false, "CourseRuntime.init_grid_progress: the runtime is not built (use CourseRuntime.create)");
	ERR_FAIL_COND_V_MSG(p_progress.is_null(), false, "CourseRuntime.init_grid_progress: the CourseProgress is null");
	ERR_FAIL_COND_V_MSG(!dc::init_grid_progress(tables, p_progress->state(), p_slot), false,
			"CourseRuntime.init_grid_progress: the slot is outside [0, GRID_SLOTS)");
	return true;
}

int64_t CourseRuntime::respawn_count() const {
	ERR_FAIL_COND_V_MSG(!built, -1, "CourseRuntime.respawn_count: the runtime is not built (use CourseRuntime.create)");
	return (int64_t)tables.respawn_pose.size();
}

Vector2i CourseRuntime::sector_of(const Vector3 &p_position) const {
	ERR_FAIL_COND_V_MSG(!built, Vector2i(-1, -1), "CourseRuntime.sector_of: the runtime is not built (use CourseRuntime.create)");
	ERR_FAIL_COND_V_MSG(!p_position.is_finite(), Vector2i(-1, -1), "CourseRuntime.sector_of: the position is not finite");
	int64_t gate = -1;
	int64_t link = -1;
	double outside = 0.0;
	dc::full_search(tables, p_position, gate, link, outside);
	return Vector2i((int32_t)gate, (int32_t)link);
}

double CourseRuntime::sector_fraction(int64_t p_gate, int64_t p_link, const Vector3 &p_position) const {
	ERR_FAIL_COND_V_MSG(!built, -1.0, "CourseRuntime.sector_fraction: the runtime is not built (use CourseRuntime.create)");
	ERR_FAIL_COND_V_MSG(!dc::sector_valid(tables, p_gate, p_link), -1.0, "CourseRuntime.sector_fraction: not a sector of this course");
	ERR_FAIL_COND_V_MSG(!p_position.is_finite(), -1.0, "CourseRuntime.sector_fraction: the position is not finite");
	const double point[3] = { (double)p_position.x, (double)p_position.y, (double)p_position.z };
	dc::SectorEval e;
	dc::eval_sector(tables, p_gate, p_link, point, e);
	return e.t;
}

double CourseRuntime::sector_outside(int64_t p_gate, int64_t p_link, const Vector3 &p_position) const {
	ERR_FAIL_COND_V_MSG(!built, -1.0, "CourseRuntime.sector_outside: the runtime is not built (use CourseRuntime.create)");
	ERR_FAIL_COND_V_MSG(!dc::sector_valid(tables, p_gate, p_link), -1.0, "CourseRuntime.sector_outside: not a sector of this course");
	ERR_FAIL_COND_V_MSG(!p_position.is_finite(), -1.0, "CourseRuntime.sector_outside: the position is not finite");
	const double point[3] = { (double)p_position.x, (double)p_position.y, (double)p_position.z };
	dc::SectorEval e;
	dc::eval_sector(tables, p_gate, p_link, point, e);
	return e.outside;
}

Array CourseRuntime::fork_lanes() const {
	Array out;
	ERR_FAIL_COND_V_MSG(!built, out, "CourseRuntime.fork_lanes: the runtime is not built (use CourseRuntime.create)");
	for (size_t f = 0; f < tables.fork_gate.size(); ++f) {
		Array lanes;
		for (int32_t lane = tables.fork_lane_start[f]; lane < tables.fork_lane_start[f + 1]; ++lane) {
			Array sectors;
			for (int32_t j = tables.lane_sector_start[(size_t)lane]; j < tables.lane_sector_start[(size_t)lane + 1]; ++j) {
				const int32_t sec = tables.lane_sector[(size_t)j];
				const int32_t gate = tables.sector_gate[(size_t)sec];
				sectors.push_back(Vector2i(gate, sec - tables.next_start[(size_t)gate]));
			}
			lanes.push_back(sectors);
		}
		Dictionary d;
		d["fork"] = tables.fork_gate[f];
		d["merge"] = tables.fork_merge[f];
		d["lanes"] = lanes;
		out.push_back(d);
	}
	return out;
}
