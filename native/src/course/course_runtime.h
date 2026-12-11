#pragma once
/// CourseRuntime: the run-time course (core-rebuild stories 031 and 032; ADR-0004 sections 4, 5, 9 and 10 and Key Interfaces as
/// amended by ADR-0007, ADR-0007 section 1 "Course runtime"). Built with the bound static `create(CourseData.pack_native())`;
/// the progress tuning comes from `reload_config(CourseTuning.pack_native())` (ADR-0007 section 2). Story 031 covers the gate
/// tables and the progress rule (sector cursor, smoothing, wrong way, off course, relocate); story 032 adds the lap rule's
/// max_lap, the respawn tables and respawn, relocate by search and grid setup. Routes and item-box poses are added by the
/// stories that need them. `progress` and `relocate` are bound for unit tests; in the race they run inside RaceSim.
/// `.new()` gives an unbuilt runtime whose bound methods refuse. No server objects, so no RID registry.

#include "course/course_progress.h"
#include "course/course_tables.h"

#include <godot_cpp/classes/ref.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/string.hpp>
#include <godot_cpp/variant/transform3d.hpp>
#include <godot_cpp/variant/vector2i.hpp>
#include <godot_cpp/variant/vector3.hpp>

namespace godot {

class CourseRuntime : public RefCounted {
	GDCLASS(CourseRuntime, RefCounted)

public:
	/// GDScript: `CourseRuntime.validate_packed(packed: Dictionary) -> String`. "" when `CourseData.pack_native()` output is
	/// usable; else the first problem, naming the key.
	static String validate_packed(const Dictionary &p_packed);
	/// GDScript: `CourseRuntime.create(packed: Dictionary) -> CourseRuntime`. Same validation; null (with an error) on failure.
	/// The runtime is built but has no tuning until `reload_config`.
	static Ref<CourseRuntime> create(const Dictionary &p_packed);
	/// GDScript: `CourseRuntime.validate_config(packed: Dictionary) -> String`. "" when `CourseTuning.pack_native()` output is usable.
	static String validate_config(const Dictionary &p_packed);
	/// GDScript: `reload_config(packed: Dictionary) -> String`. Applies the tuning; "" on success, else the problem (the previous
	/// tuning stays). Refuses on an unbuilt runtime.
	String reload_config(const Dictionary &p_packed);
	/// GDScript: `dispose() -> void`. Drops the tables and the tuning; idempotent and silent on an unbuilt runtime.
	void dispose();
	/// GDScript: `is_built() -> bool`. Does not refuse.
	bool is_built() const;
	/// GDScript: `is_configured() -> bool`. True after a successful reload_config. Does not refuse.
	bool is_configured() const;
	/// GDScript: `gate_count() -> int`. -1 (refused) when unbuilt.
	int64_t gate_count() const;
	/// GDScript: `lap_length() -> float`. -1.0 (refused) when unbuilt.
	double lap_length() const;
	/// GDScript: `progress(p: CourseProgress, position: Vector3, moved: float, safe: bool, tick: int, slot: int) -> void`.
	/// One update of `p` after the kart's body step (ADR-0004 section 4). `tick` and `slot` stagger the off-course full search:
	/// it runs on ticks where (tick + slot) mod offcourse_search_interval_ticks == 0. Refuses when unbuilt, without tuning, on a
	/// null `p`, or when `p`'s cursor is not a sector of this course.
	void progress(const Ref<CourseProgress> &p_progress, const Vector3 &p_position, double p_moved, bool p_safe, int64_t p_tick, int64_t p_slot);
	/// GDScript: `relocate(p: CourseProgress, sector_gate: int, sector_link: int, position: Vector3) -> bool`. Respawn and teleport
	/// (ADR-0004 section 4 "Relocation"): sets the cursor with no search, credits nothing, keeps lap and key state, snaps distance.
	/// False (refused) when unbuilt, on a null `p`, an invalid sector or a non-finite position.
	bool relocate(const Ref<CourseProgress> &p_progress, int64_t p_sector_gate, int64_t p_sector_link, const Vector3 &p_position);
	/// GDScript: `relocate_search(p: CourseProgress, position: Vector3) -> bool`. A teleport with no baked sector (story 032):
	/// relocate to the full-search sector at `position`, keeping lap and key state. False (refused) when unbuilt, on a null
	/// `p` or a non-finite position, or when every sector is degenerate there.
	bool relocate_search(const Ref<CourseProgress> &p_progress, const Vector3 &p_position);
	/// C++ only (not bound; story 050 LP3): `relocate_search` without printing, for per-tick callers (RaceSim). False when
	/// unbuilt, on a null `p`, or when the search finds no usable sector at `position`; the cursor is then unchanged.
	bool relocate_search_quiet(const Ref<CourseProgress> &p_progress, const Vector3 &p_position);
	/// C++ only (story 051 part 2, RaceSim stage 7): respawn_index without printing. False when unbuilt, on a null `p` or a
	/// foreign safe gate; otherwise the respawn's pose and baked sector.
	bool respawn_target_quiet(const Ref<CourseProgress> &p_progress, bool p_fallback, Transform3D &r_pose, int64_t &r_gate, int64_t &r_link) const;
	/// C++ only (story 051 part 2): relocate without printing; false when refused (the cursor is then unchanged).
	bool relocate_quiet(const Ref<CourseProgress> &p_progress, int64_t p_sector_gate, int64_t p_sector_link, const Vector3 &p_position);
	/// C++ only (story 051 part 2): gate `p_gate`'s lap-reference s (m); NaN when unbuilt or out of range.
	double gate_s(int64_t p_gate) const;
	/// GDScript: `respawn_index(p: CourseProgress, fallback: bool) -> int`. The respawn `p` uses (ADR-0004 section 9, GDD
	/// 3.3.5): gate_respawn[safe_gate], or its fallback on main. -1 (refused) when unbuilt, on a null `p` or a foreign safe gate.
	int64_t respawn_index(const Ref<CourseProgress> &p_progress, bool p_fallback) const;
	/// GDScript: `respawn_pose(p: CourseProgress, fallback: bool) -> Transform3D`. The pose of respawn_index (origin on the
	/// ground, +Y up, -Z travel). Transform3D() (refused) as respawn_index refuses.
	Transform3D respawn_pose(const Ref<CourseProgress> &p_progress, bool p_fallback) const;
	/// GDScript: `respawn_sector(p: CourseProgress, fallback: bool) -> Vector2i`. The baked (gate, link) of respawn_index.
	/// (-1, -1) (refused) as respawn_index refuses.
	Vector2i respawn_sector(const Ref<CourseProgress> &p_progress, bool p_fallback) const;
	/// GDScript: `respawn(p: CourseProgress, fallback: bool) -> bool`. Relocates `p` to respawn_index's sector at its pose
	/// origin: no crossing credited, lap, max_lap and key state kept, distance snapped. False (refused) as respawn_index.
	bool respawn(const Ref<CourseProgress> &p_progress, bool p_fallback);
	/// GDScript: `init_grid_progress(p: CourseProgress, slot: int) -> bool`. Resets `p` to grid slot `slot` (0 is pole):
	/// lap 0, max_lap 0, every key counted, distance = s - lap_length; the first forward line crossing gives lap 1 (ADR-0004
	/// section 10). False (refused) when unbuilt, on a null `p` or a slot outside [0, GRID_SLOTS).
	bool init_grid_progress(const Ref<CourseProgress> &p_progress, int64_t p_slot);
	/// GDScript: `respawn_count() -> int`. -1 (refused) when unbuilt.
	int64_t respawn_count() const;
	/// GDScript: `CourseRuntime.s_tolerance(s: float) -> float`. Tools and tests: the loader's float32 slack (m) at s, as used by
	/// the gate_s <= lap_length and respawn s <= gate_s checks: max(1e-3, 4 ulp32(|s|)).
	static double s_tolerance(double p_s);
	/// GDScript: `sector_of(position: Vector3) -> Vector2i`. Tools and tests: the full search (gate, link) with the smallest
	/// outside distance, the builder's `_sector_of` rule. (-1, -1) when every sector is degenerate there, or refused when
	/// unbuilt or the position is not finite.
	Vector2i sector_of(const Vector3 &p_position) const;
	/// GDScript: `sector_fraction(gate: int, link: int, position: Vector3) -> float`. Tools and tests: t in [0, 1] (GDD 4.1).
	/// -1.0 (refused) when unbuilt, on an invalid sector or a non-finite position.
	double sector_fraction(int64_t p_gate, int64_t p_link, const Vector3 &p_position) const;
	/// GDScript: `sector_outside(gate: int, link: int, position: Vector3) -> float`. Tools and tests: the outside distance (m),
	/// measured per plane (GDD 4.1). -1.0 (refused) when unbuilt, on an invalid sector or a non-finite position.
	double sector_outside(int64_t p_gate, int64_t p_link, const Vector3 &p_position) const;
	/// GDScript: `fork_lanes() -> Array`. Tools and tests (story 034): the fork-lane table derived at load (ADR-0004 v3.5
	/// section 4 "Lanes"), one Dictionary per fork in ascending gate order: `fork` (gate), `merge` (gate, -1 when no merge is
	/// reached before group 0) and `lanes` (one Array per next link, each the lane's sectors as Vector2i(gate, link) ascending;
	/// empty when merge is -1). An empty Array (refused) when unbuilt. Allocates: not for per-tick callers.
	Array fork_lanes() const;

protected:
	static void _bind_methods();

private:
	/// respawn_index with the refusals named after the bound method the caller used.
	int64_t respawn_lookup(const Ref<CourseProgress> &p_progress, bool p_fallback, const char *p_method) const;

	bool built = false;
	bool configured = false;
	dogworks::course::CourseTables tables;
	dogworks::course::ProgressTuning tuning;
};

} // namespace godot
