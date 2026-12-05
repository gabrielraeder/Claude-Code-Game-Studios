#pragma once
/// KartRanking: the race order of the karts (core-rebuild story 033; ADR-0004 section 5 "Ranking", design/gdd/course-data.md
/// 3.3.4; ADR-0007 section 1 puts ranking in the native per-tick core). Lap & Position (Feature layer) owns it; it reads
/// CourseProgress only, plus Lap & Position's own finish ticks. Order: finished karts first by finish tick, then the rest by
/// lap (descending), then distance (descending); every tie goes to the lower RacerRegistry slot. The wrong-way flag plays no
/// part: a wrong-way kart ranks by its lap and distance like any other.
/// The lap key (the story 033 criterion) is a guard: `distance` is continuous across laps, so lap and distance agree except
/// around a refused line crossing (the kart keeps its lap, so it ranks behind a kart that earned the lap) and on wire values
/// where the two disagree. ADR-0004 section 5 says distance only; an amendment was proposed to the owner on 2026-12-05.
/// `rank_karts` is the allocation-free rule RaceSim's stage 7 calls; the bound static `rank` is the tools and tests entry.

#include "course/course_tables.h"

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_int64_array.hpp>

#include <cstdint>

namespace dogworks::race {

/// Most karts one ranking orders (the grid size, ADR-0004 section 10).
constexpr int64_t MAX_RANKED = dogworks::course::GRID_SLOTS;
/// finish_tick value of a kart still racing.
constexpr int64_t NOT_FINISHED = -1;

/// One kart's ranking inputs. `slot` is its RacerRegistry slot (the tie-break).
struct RankKey {
	int64_t finish_tick = NOT_FINISHED;
	int64_t lap = 0;
	double distance = 0.0;
	int64_t slot = 0;
};

/// True when `a` ranks ahead of `b` (the order in the file comment). A strict total order for distinct slots and finite
/// distances. Allocation-free.
bool ranks_ahead(const RankKey &a, const RankKey &b);

/// Writes the slots of `keys[0 .. count)` into `out_order` (leader first). Insertion sort: count is at most MAX_RANKED.
/// `keys[i].slot` must equal i (the array index is the RacerRegistry slot); the slot is the final tie-break.
/// Allocation-free and deterministic (no randomness, no time, no hash container).
void rank_karts(const RankKey *keys, int64_t count, int32_t *out_order);

} // namespace dogworks::race

namespace godot {

class KartRanking : public RefCounted {
	GDCLASS(KartRanking, RefCounted)

public:
	/// GDScript: `KartRanking.rank(progress: Array, finish_tick: PackedInt64Array) -> PackedInt32Array`. progress[i] is the
	/// CourseProgress of slot i; finish_tick[i] is slot i's finish tick, or -1 while it races. Returns the slots, leader first.
	/// Tools and tests only (it allocates the result); in the race RaceSim calls `rank_karts`. Refuses (empty array, with an
	/// error) when the sizes differ, there are more than MAX_RANKED karts, an element is not a CourseProgress, a finish tick
	/// is below -1, or a distance is not finite.
	static PackedInt32Array rank(const Array &p_progress, const PackedInt64Array &p_finish_tick);
	/// GDScript: `KartRanking.rank_values(finish_tick: PackedInt64Array, lap: PackedInt64Array, distance: PackedFloat64Array)
	/// -> PackedInt32Array`. The same rule over plain values: the remote karts' path (ADR-0004 section 5 ranks them from the
	/// wire's lap and distance) and the tests'. Index i is slot i. Allocates; refuses like `rank` (sizes, count, finish tick,
	/// non-finite distance).
	static PackedInt32Array rank_values(const PackedInt64Array &p_finish_tick, const PackedInt64Array &p_lap,
			const PackedFloat64Array &p_distance);

protected:
	static void _bind_methods();

private:
	/// Ranks `keys[0 .. n)` into a new array (tools and tests path; allocates).
	static PackedInt32Array ranked(const dogworks::race::RankKey *p_keys, int64_t p_n);
};

} // namespace godot
