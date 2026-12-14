#pragma once
/// Course progress in plain C++ (core-rebuild stories 031 and 032; ADR-0004 sections 3 and 4, ADR-0007 section 1 "Course runtime";
/// design/gdd/course-data.md 3.3.1, 3.3.3, 4.1, 4.3, 4.6, E12-E15, E17). No Godot class lives here: CourseRuntime holds one
/// CourseTables and one ProgressTuning, CourseProgress holds one ProgressState, and RaceSim (a later story) will hold one
/// ProgressState per slot and call `step_progress` from step_bodies() in slot order.
///
/// Packed inputs: `CourseData.pack_native()` (validate_course, load_course) and `CourseTuning.pack_native()` (validate_tuning,
/// load_tuning). Both run at load time only. `step_progress`, `relocate_progress`, `full_search` and `eval_sector` never
/// allocate and never print (the per-tick region of course_tables.cpp).

#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/string.hpp>
#include <godot_cpp/variant/transform3d.hpp>
#include <godot_cpp/variant/vector3.hpp>

#include <cstdint>
#include <vector>

namespace dogworks {
namespace course {

/// Schema version of `CourseData.pack_native()`; both sides assert it (ADR-0007 section 2).
/// Version 2 (story 032): the respawn and grid tables join the gate tables. Version 3 (story 054 Part A, the one bump shared
/// with story 053): every route table, route_kind and the item-box tables.
constexpr int64_t COURSE_SCHEMA_VERSION = 3;
/// route_kind codes (CourseRoute.KIND_CODE_*): 0 main, 1 branch, 2 cpu, 3 item, 4 cut. A format value.
constexpr int32_t ROUTE_KIND_MAIN = 0;
/// Number of route_kind codes; a packed kind is in [0, ROUTE_KIND_COUNT).
constexpr int32_t ROUTE_KIND_COUNT = 5;
/// span_kind of a fork or merge mouth (CourseRoute.SPAN_JUNCTION); its span_ref is a route index.
constexpr int32_t SPAN_JUNCTION = 7;
/// route_fork / route_merge (and, as -1.0, their along) when the route has none (CourseRoute.NO_ROUTE).
constexpr int32_t NO_ROUTE = -1;
/// Schema version of `CourseTuning.pack_native()`.
constexpr int64_t TUNING_SCHEMA_VERSION = 1;
/// Most gate crossings one progress update walks (ADR-0004 section 4 step 2; GDD E15). A safety bound, not tuning.
constexpr int MAX_SECTOR_STEPS = 8;
/// Links around the cursor gate, each taken either way, that an off-course kart's local search covers (ADR-0004 section 4
/// step 3).
constexpr int LOCAL_SEARCH_LINKS = 2;
/// The lap line's group id (CourseData.LAP_GROUP).
constexpr int32_t LAP_GROUP = 0;
/// Grid poses per course (CourseData.GRID_SLOTS; ADR-0004 section 10). A rule of the format.
constexpr int64_t GRID_SLOTS = 12;
/// A search recovery whose raw distance differs from the held distance by more than this fraction of lap_length came back on
/// the other side of the line (the frozen LapCounter's half-lap wrap test, `ds < -L/2` forward, `ds > L/2` backward). A rule,
/// not tuning (story 032, the story 031 L5 decision).
constexpr double LINE_JUMP_FRACTION = 0.5;
/// |d_a - d_b| at or below which a sector's fraction is undefined (the builder's is_zero_approx): such a sector is never a
/// candidate (outside is +inf). A numeric guard.
constexpr double FRACTION_EPSILON = 1e-5;
/// Largest |length - 1| a packed gate axis may have (the packer normalises). A numeric guard.
constexpr double AXIS_UNIT_TOLERANCE = 1e-3;
/// Length below which an interpolated gate axis is not renormalised (gate a's axis is used). A numeric guard.
constexpr double AXIS_LENGTH_EPSILON = 1e-12;
/// Floor (m) of s_tolerance: the float32 slack the loader allows when it compares a gate_s with lap_length, or a respawn's s
/// with the gate_s of a gate that uses it. A numeric guard (story 031's GATE_S_LAP_TOLERANCE and story 032's
/// RESPAWN_S_TOLERANCE, merged by the story 032 revise).
constexpr double S_TOLERANCE_FLOOR = 1e-3;
/// Float32 ulps of s that s_tolerance allows above the floor: 1e-3 m is under 2 ulps past 8192 m, where float32 gate_s
/// rounding alone exceeds it (story 032 revise E1). A numeric guard.
constexpr double S_TOLERANCE_ULPS = 4.0;

/// The gate tables of one course, copied from the packed CourseData at load time. Never read from a Variant per tick.
struct CourseTables {
	/// Number of gates.
	int64_t gate_count = 0;
	/// Lap length (m); s_b of a sector that ends on a group-0 gate counts as this.
	double lap_length = 0.0;
	/// Per gate, three doubles each: the lifted centre, unit right (basis.x), unit up (basis.y), unit travel normal (-basis.z).
	std::vector<double> origin;
	std::vector<double> right;
	std::vector<double> up;
	std::vector<double> fwd;
	/// Per gate: half width and half height (m).
	std::vector<double> half_w;
	std::vector<double> half_h;
	/// Per gate: lap-reference distance s (m).
	std::vector<double> s;
	/// Per gate: group id (0 is the lap line).
	std::vector<int32_t> group;
	/// Next and previous links in CSR form, as in CourseData (gate_count + 1 starts each).
	std::vector<int32_t> next_start;
	std::vector<int32_t> next;
	std::vector<int32_t> prev_start;
	std::vector<int32_t> prev;
	/// Key group ids in lap order, excluding group 0.
	std::vector<int32_t> key_groups;
	/// Per gate: the respawn it uses (story 032).
	std::vector<int32_t> gate_respawn;
	/// Per respawn: its pose (origin on the ground, basis as CourseData.respawn_pose), its baked sector and its fallback on main.
	std::vector<godot::Transform3D> respawn_pose;
	std::vector<int32_t> respawn_sector_gate;
	std::vector<int32_t> respawn_sector_link;
	std::vector<int32_t> respawn_fallback;
	/// Per grid slot (GRID_SLOTS): the pose origin and the baked sector, which ends on the line.
	std::vector<godot::Vector3> grid_origin;
	std::vector<int32_t> grid_sector_gate;
	std::vector<int32_t> grid_sector_link;
	/// Fork lanes (ADR-0004 v3.5 section 4 "Lanes", story 034), derived by load_course from the next links; nothing stored in
	/// CourseData. A sector id is its CSR index into `next` (next_start[gate] + link), so ascending ids are ascending
	/// (gate, link). Per sector id: its start gate.
	std::vector<int32_t> sector_gate;
	/// Per fork (a gate with two or more next links), ascending gate: the gate, its merge (the first gate every path from the
	/// fork reaches; -1 when no gate, a group-0 gate included, is reached by every path: no lanes) and its first lane index
	/// (fork_count + 1 starts; a fork with no merge has none).
	std::vector<int32_t> fork_gate;
	std::vector<int32_t> fork_merge;
	std::vector<int32_t> fork_lane_start;
	/// Per lane: its fork index (into fork_gate) and its sector ids, ascending (CSR, lane_count + 1 starts). Lane k of a fork
	/// is lane fork_lane_start[f] + k.
	std::vector<int32_t> lane_fork;
	std::vector<int32_t> lane_sector_start;
	std::vector<int32_t> lane_sector;
	/// Per sector id: every lane that contains it, ascending (CSR, sector_count + 1 starts). Empty for a sector on no lane.
	std::vector<int32_t> sector_lane_start;
	std::vector<int32_t> sector_lane;
	/// Routes (schema 3, story 054 Part A; ADR-0004 section 2 "CourseRoute", ADR-0007 section 1), copied from the route_* and
	/// span_* keys in CourseData.routes order. Each field below has the name of its packed key. Floats are doubles (the pack
	/// widens float32 exactly); vectors are three doubles per entry. Route queries take a route index.
	int64_t route_count = 0;
	/// The one route with route_kind ROUTE_KIND_MAIN (load_course; validate_course refuses anything but exactly one).
	int64_t main_route = -1;
	/// Per route: kind code, closed (0/1), fork and merge route (NO_ROUTE none), lane count.
	std::vector<int32_t> route_kind;
	std::vector<int32_t> route_closed;
	std::vector<int32_t> route_fork;
	std::vector<int32_t> route_merge;
	std::vector<int32_t> route_lane_count;
	/// Per route: length and sample spacing (m), fork and merge along (m, -1.0 none), entry minimum speed (m/s) and boost.
	std::vector<double> route_length;
	std::vector<double> route_spacing;
	std::vector<double> route_fork_along;
	std::vector<double> route_merge_along;
	std::vector<double> route_min_speed;
	std::vector<double> route_min_boost;
	/// CSR over samples (route_count + 1 starts): route r owns samples [route_sample_start[r], route_sample_start[r + 1]).
	std::vector<int32_t> route_sample_start;
	/// Per sample (all routes): position, unit tangent and unit up, three doubles each.
	std::vector<double> route_pos;
	std::vector<double> route_tangent;
	std::vector<double> route_up;
	/// Per sample: road and clearance widths (m), edge flags, lap-reference s (m), first span (local to the route).
	std::vector<double> route_half_left;
	std::vector<double> route_half_right;
	std::vector<double> route_clear_left;
	std::vector<double> route_clear_right;
	std::vector<int32_t> route_edge_flags;
	std::vector<double> route_s_main;
	std::vector<int32_t> route_span_next;
	/// CSR over lane offsets (route_count + 1 starts; lane_count x samples each), sample-major, left to right.
	std::vector<int32_t> route_lane_start;
	std::vector<double> route_lane_offset;
	/// CSR over CPU hints and speed caps (route_count + 1 starts; 0 or samples(r) entries each).
	std::vector<int32_t> route_hint_start;
	std::vector<int32_t> route_hint_flags;
	std::vector<int32_t> route_cap_start;
	std::vector<double> route_speed_cap;
	/// CSR over spans (route_count + 1 starts), then per span (all routes): along range, lateral range, value (doubles) and
	/// kind, ref, side.
	std::vector<int32_t> route_span_start;
	std::vector<double> span_from;
	std::vector<double> span_to;
	std::vector<double> span_lat_lo;
	std::vector<double> span_lat_hi;
	std::vector<double> span_value;
	std::vector<int32_t> span_kind;
	std::vector<int32_t> span_ref;
	std::vector<int32_t> span_side;
	/// Per item box (schema 3, story 053's keys): pose (box_origin, basis box_x, box_y, box_z as stored), route index, along (m).
	std::vector<godot::Transform3D> box_pose;
	std::vector<int32_t> box_route;
	std::vector<double> box_along;
};

/// The CourseTuning values (GDD section 7), copied at load or reload_config.
struct ProgressTuning {
	double progress_rate_cap = 0.0;
	double progress_slack = 0.0;
	int64_t offcourse_search_interval_ticks = 0;
	double wrong_way_distance = 0.0;
	double wrong_way_clear = 0.0;
	double lost_distance = 0.0;
	double locate_window_m = 0.0;
};

/// One kart's progress (ADR-0004 section 4 "State" and "Per-tick outputs"). The default is a kart on lap 1 just past the line,
/// in sector (0, 0) with s = 0 and distance = 0; `init_grid_progress` (lap 0 on the grid) and `relocate_progress` place karts.
struct ProgressState {
	/// The cursor: sector (gate, link) runs from gate `gate` to its `link`-th next gate.
	int64_t gate = 0;
	int64_t link = 0;
	/// Raw in-lap value from the sector (m).
	double s = 0.0;
	/// Smoothed race distance (m), continuous across laps.
	double distance = 0.0;
	int64_t lap = 1;
	/// The highest lap reached; a lap counts only the first time it is reached (frozen LapCounter.max_lap, GDD E1, AC13).
	int64_t max_lap = 1;
	int64_t key_next = 0;
	int64_t invalid_wraps = 0;
	/// key_next just before the latest refused forward line crossing; the backward crossing that undoes a refusal restores it,
	/// so a refused crossing undone by reversing credits no key (owner decision 2026-12-05, option (a) of the story 032 revise
	/// wiggle note). One field, by design: with stacked refusals (invalid_wraps > 1) the later save holds 0 (key_next is 0 after
	/// the first refusal), so undoing either restores 0, never more keys than the kart had. 0 on the grid; relocate keeps it.
	int64_t refused_key_next = 0;
	int64_t rejected_crossings = 0;
	/// Backward distance accumulated for the wrong-way rule (m).
	double back_run = 0.0;
	/// Forward distance since the last backward step (m); reaching wrong_way_clear resets back_run and clears wrong_way
	/// (story 031 reading of GDD 4.6 "passing wrong_way_clear", INTENT UNKNOWN there).
	double forward_run = 0.0;
	bool wrong_way = false;
	bool off_course = false;
	int64_t safe_gate = 0;
	/// Per tick: +1 (valid forward line crossing), -1 (backward line crossing that lowered the lap) or 0.
	int64_t line_crossed = 0;
	/// Per tick: a forward line crossing with a key group missing.
	bool crossing_rejected = false;
	/// Per tick: a valid forward line crossing reached a lap above max_lap (Lap & Position's "new lap"; story 032).
	bool new_lap = false;
	/// Per tick: distance was set to the raw value without smoothing (a snap event: rejected or backward line crossing, relocate).
	bool snapped = false;
	/// Per tick: this update ran the off-course full search (its slot's staggered tick).
	bool full_searched = false;
};

/// Fraction and outside distance of one sector at a point (ADR-0004 section 3, GDD 4.1, the builder's `_sector_of`).
struct SectorEval {
	/// (p - o_a) . fwd_a: >= 0 past gate a.
	double d_a = 0.0;
	/// (p - o_b) . fwd_b: <= 0 before gate b.
	double d_b = 0.0;
	/// d_a / (d_a - d_b) clamped to [0, 1]; when d_a - d_b <= 0 the plane side decides (1 past b, else 0).
	double t = 0.0;
	/// Lateral and vertical excess over the half extents at t, plus max(0, -d_a) + max(0, d_b) measured per plane.
	double outside = 0.0;
	/// d_b > 0: past gate b (crosses b forward).
	bool past_b = false;
	/// Not past b and d_a < 0: behind gate a (crosses a backward).
	bool behind_a = false;
};

/// "" when `p_packed` (CourseData.pack_native()) has every key with its type and usable values; else the first problem, naming
/// the key. Load time.
godot::String validate_course(const godot::Dictionary &p_packed);
/// The loader's float32 slack (m) for a comparison at s = `p_s`: max(S_TOLERANCE_FLOOR, S_TOLERANCE_ULPS x ulp32(|p_s|)).
/// Used by the gate_s <= lap_length and respawn s <= gate_s checks, so neither breaks on a long lap. Load time.
double s_tolerance(double p_s);
/// "" when every gate's respawn, and that respawn's fallback, gains no progress (see course_tables.cpp); else the problem.
/// Load time; validate_course runs it on loaded tables.
godot::String respawn_order_problem(const CourseTables &p_tables);
/// Copies a validated packed course into `r_tables`, then derives its fork lanes (derive_lanes). Load time only (allocates).
void load_course(const godot::Dictionary &p_packed, CourseTables &r_tables);
/// The fork-lane tables of `r_tables` from its next links and groups (ADR-0004 v3.5 section 4 "Lanes"): per fork F, its merge
/// M (the immediate post-dominator of F in the next-link graph, paths stopped at group-0 gates; the nearest gate in
/// breadth-first order from F that every such path reaches), and per link k the lane: every sector reachable from (F, k)
/// without starting at M (or at a group-0 gate). Deterministic; load time only (allocates).
void derive_lanes(CourseTables &r_tables);
/// "" when `p_packed` (CourseTuning.pack_native()) is usable; else the first problem, naming the key. Load time.
godot::String validate_tuning(const godot::Dictionary &p_packed);
/// Copies a validated packed tuning into `r_tuning`. Load time.
void load_tuning(const godot::Dictionary &p_packed, ProgressTuning &r_tuning);

/// True when (p_gate, p_link) is a sector of `p_tables`.
bool sector_valid(const CourseTables &p_tables, int64_t p_gate, int64_t p_link);
/// Fraction and outside distance of sector (p_gate, p_link) at `p_point` (x, y, z). The sector must be valid.
void eval_sector(const CourseTables &p_tables, int64_t p_gate, int64_t p_link, const double p_point[3], SectorEval &r_eval);
/// Full search over every sector: the smallest outside distance, ties to the lowest gate, then the lowest link (the builder's
/// `_sector_of`). Every search here (walk candidates, the off-course local and full searches) breaks ties by (gate, link)
/// explicitly, whatever order it evaluates in. Writes (-1, -1) and +inf when every sector is degenerate at the point.
void full_search(const CourseTables &p_tables, const godot::Vector3 &p_position, int64_t &r_gate, int64_t &r_link, double &r_outside);
/// Step 2b, lane re-assignment (ADR-0004 v3.5 section 4, story 034), on a cursor evaluated as `r_eval`: when the cursor's
/// sector C is on a lane, the point is inside C's span and C's outside is > 0, the in-span sector of the other lanes of every
/// fork whose lane holds C with the smallest outside, if strictly smaller than C's (ties: lowest fork gate, then lane, then
/// (gate, link)), becomes the cursor and `r_eval` its evaluation. No gate is crossed, nothing is credited. True when moved.
bool lane_reassign(const CourseTables &p_tables, ProgressState &r_state, const double p_point[3], SectorEval &r_eval);
/// One progress update (ADR-0004 section 4 steps 1-7, with step 2b) after the kart's body step. `p_moved` is the distance travelled this tick
/// (negative reads as 0), `p_safe` the caller's safe flag, `p_tick` and `p_slot` drive the staggered full search. A non-finite
/// position or moved holds the state (no change but the cleared per-tick outputs).
void step_progress(const CourseTables &p_tables, const ProgressTuning &p_tuning, ProgressState &r_state, const godot::Vector3 &p_position, double p_moved, bool p_safe, int64_t p_tick, int64_t p_slot);
/// Relocation (ADR-0004 section 4 "Relocation"): sets the cursor with no search, credits no crossing, keeps lap and key state,
/// clears off_course and snaps distance. False (state unchanged) on an invalid sector or a non-finite position.
bool relocate_progress(const CourseTables &p_tables, ProgressState &r_state, int64_t p_gate, int64_t p_link, const godot::Vector3 &p_position);
/// The respawn a kart uses (ADR-0004 section 9, GDD 3.3.5): gate_respawn[safe_gate], or that respawn's fallback on main when
/// `p_fallback`. -1 when safe_gate is not a gate of this course.
int64_t respawn_index(const CourseTables &p_tables, const ProgressState &p_state, bool p_fallback);
/// Respawn (story 032): `relocate_progress` to respawn_index's baked sector at its pose origin. Lap, max_lap and key state are
/// kept; no crossing is credited. False (state unchanged) when respawn_index is -1.
bool respawn_progress(const CourseTables &p_tables, ProgressState &r_state, bool p_fallback);
/// respawn_progress for a respawn index already looked up (`p_respawn` from respawn_index). False when it is out of range.
bool respawn_progress_at(const CourseTables &p_tables, ProgressState &r_state, int64_t p_respawn);
/// Relocation by search (story 032): `relocate_progress` to the full-search sector at `p_position` (ties as full_search). For
/// a teleport with no baked sector. False (state unchanged) on a non-finite position or when every sector is degenerate there.
bool relocate_search(const CourseTables &p_tables, ProgressState &r_state, const godot::Vector3 &p_position);
/// Grid setup (ADR-0004 section 10, GDD 3.1.5): a fresh state in grid slot p_slot's sector at its pose origin with lap 0,
/// max_lap 0, key_next = key_groups.size() and distance = s - lap_length, so the first forward line crossing gives lap 1.
/// False (state unchanged) when the slot is outside [0, GRID_SLOTS).
bool init_grid_progress(const CourseTables &p_tables, ProgressState &r_state, int64_t p_slot);

} // namespace course
} // namespace dogworks
