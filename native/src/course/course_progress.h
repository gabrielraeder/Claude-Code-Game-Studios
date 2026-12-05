#pragma once
/// CourseProgress: one kart's course progress (core-rebuild story 031; ADR-0004 section 4 "State" and "Per-tick outputs",
/// ADR-0007 section 1 "Course runtime"). A state holder with read-only accessors: CourseRuntime.progress() and relocate()
/// update it. `.new()` gives a kart on lap 1 just past the line in sector (0, 0) with s = 0 and distance = 0; CourseRuntime.init_grid_progress
/// (story 032) places grid karts. It owns no server object, so it has no create() and no built flag.

#include "course/course_tables.h"

#include <godot_cpp/classes/ref_counted.hpp>

namespace godot {

class CourseProgress : public RefCounted {
	GDCLASS(CourseProgress, RefCounted)

public:
	/// C++ access for CourseRuntime (and RaceSim later).
	dogworks::course::ProgressState &state();
	/// C++ read access.
	const dogworks::course::ProgressState &state() const;

	/// GDScript: `get_gate() -> int`. The cursor's sector start gate.
	int64_t get_gate() const;
	/// GDScript: `get_link() -> int`. The cursor's link index from that gate.
	int64_t get_link() const;
	/// GDScript: `get_s() -> float`. Raw in-lap value from the sector (m).
	double get_s() const;
	/// GDScript: `get_distance() -> float`. Smoothed race distance (m), continuous across laps.
	double get_distance() const;
	/// GDScript: `get_lap() -> int`.
	int64_t get_lap() const;
	/// GDScript: `get_max_lap() -> int`. The highest lap reached (story 032).
	int64_t get_max_lap() const;
	/// GDScript: `get_key_next() -> int`. Index into key_groups of the next key group to cross.
	int64_t get_key_next() const;
	/// GDScript: `get_invalid_wraps() -> int`.
	int64_t get_invalid_wraps() const;
	/// GDScript: `get_rejected_crossings() -> int`.
	int64_t get_rejected_crossings() const;
	/// GDScript: `get_back_run() -> float`. Backward distance accumulated for the wrong-way rule (m).
	double get_back_run() const;
	/// GDScript: `get_forward_run() -> float`. Forward distance since the last backward step (m).
	double get_forward_run() const;
	/// GDScript: `is_wrong_way() -> bool`.
	bool is_wrong_way() const;
	/// GDScript: `is_off_course() -> bool`. While set, s and distance are held.
	bool is_off_course() const;
	/// GDScript: `get_safe_gate() -> int`. The cursor gate on the last tick the caller reported the kart safe.
	int64_t get_safe_gate() const;
	/// GDScript: `get_line_crossed() -> int`. Per tick: +1, -1 or 0.
	int64_t get_line_crossed() const;
	/// GDScript: `is_crossing_rejected() -> bool`. Per tick.
	bool is_crossing_rejected() const;
	/// GDScript: `was_new_lap() -> bool`. Per tick: a valid forward line crossing reached a lap above max_lap (story 032).
	bool was_new_lap() const;
	/// GDScript: `was_snapped() -> bool`. Per tick: distance was set to raw without smoothing.
	bool was_snapped() const;
	/// GDScript: `was_full_searched() -> bool`. Per tick: the off-course full search ran.
	bool was_full_searched() const;

protected:
	static void _bind_methods();

private:
	dogworks::course::ProgressState st;
};

} // namespace godot
