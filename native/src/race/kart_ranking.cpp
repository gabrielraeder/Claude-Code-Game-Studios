#include "race/kart_ranking.h"

#include "course/course_progress.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/error_macros.hpp>

#include <cmath>

namespace dogworks::race {

bool ranks_ahead(const RankKey &a, const RankKey &b) {
	const bool a_done = a.finish_tick != NOT_FINISHED;
	const bool b_done = b.finish_tick != NOT_FINISHED;
	if (a_done != b_done) {
		return a_done;
	}
	if (a_done) {
		if (a.finish_tick != b.finish_tick) {
			return a.finish_tick < b.finish_tick;
		}
		return a.slot < b.slot;
	}
	if (a.lap != b.lap) {
		return a.lap > b.lap;
	}
	if (a.distance != b.distance) {
		return a.distance > b.distance;
	}
	return a.slot < b.slot;
}

// keys[i].slot must equal i: the sort works on indices and the tie-break reads slot, so the two must name the same kart.
void rank_karts(const RankKey *keys, int64_t count, int32_t *out_order) {
	for (int64_t i = 0; i < count; i++) {
		int64_t j = i;
		while (j > 0 && ranks_ahead(keys[i], keys[out_order[j - 1]])) {
			out_order[j] = out_order[j - 1];
			j--;
		}
		out_order[j] = static_cast<int32_t>(i);
	}
	for (int64_t i = 0; i < count; i++) {
		out_order[i] = static_cast<int32_t>(keys[out_order[i]].slot);
	}
}

} // namespace dogworks::race

using namespace godot;

void KartRanking::_bind_methods() {
	ClassDB::bind_static_method(get_class_static(), D_METHOD("rank", "progress", "finish_tick"), &KartRanking::rank);
	ClassDB::bind_static_method(get_class_static(), D_METHOD("rank_values", "finish_tick", "lap", "distance"),
			&KartRanking::rank_values);
}

PackedInt32Array KartRanking::rank(const Array &p_progress, const PackedInt64Array &p_finish_tick) {
	using dogworks::race::MAX_RANKED;
	using dogworks::race::NOT_FINISHED;
	using dogworks::race::RankKey;
	const int64_t n = p_progress.size();
	ERR_FAIL_COND_V_MSG(p_finish_tick.size() != n, PackedInt32Array(), "KartRanking.rank: progress and finish_tick sizes differ.");
	ERR_FAIL_COND_V_MSG(n > MAX_RANKED, PackedInt32Array(), "KartRanking.rank: more karts than MAX_RANKED (12).");
	RankKey keys[MAX_RANKED];
	for (int64_t i = 0; i < n; i++) {
		Object *obj = p_progress[i];
		const CourseProgress *p = Object::cast_to<CourseProgress>(obj);
		ERR_FAIL_NULL_V_MSG(p, PackedInt32Array(), "KartRanking.rank: an element of progress is not a CourseProgress.");
		ERR_FAIL_COND_V_MSG(p_finish_tick[i] < NOT_FINISHED, PackedInt32Array(), "KartRanking.rank: a finish tick is below -1.");
		ERR_FAIL_COND_V_MSG(!std::isfinite(p->state().distance), PackedInt32Array(), "KartRanking.rank: a distance is not finite.");
		keys[i].finish_tick = p_finish_tick[i];
		keys[i].lap = p->state().lap;
		keys[i].distance = p->state().distance;
		keys[i].slot = i;
	}
	return ranked(keys, n);
}

PackedInt32Array KartRanking::rank_values(const PackedInt64Array &p_finish_tick, const PackedInt64Array &p_lap,
		const PackedFloat64Array &p_distance) {
	using dogworks::race::MAX_RANKED;
	using dogworks::race::NOT_FINISHED;
	using dogworks::race::RankKey;
	const int64_t n = p_finish_tick.size();
	ERR_FAIL_COND_V_MSG(p_lap.size() != n || p_distance.size() != n, PackedInt32Array(),
			"KartRanking.rank_values: finish_tick, lap and distance sizes differ.");
	ERR_FAIL_COND_V_MSG(n > MAX_RANKED, PackedInt32Array(), "KartRanking.rank_values: more karts than MAX_RANKED (12).");
	RankKey keys[MAX_RANKED];
	for (int64_t i = 0; i < n; i++) {
		ERR_FAIL_COND_V_MSG(p_finish_tick[i] < NOT_FINISHED, PackedInt32Array(), "KartRanking.rank_values: a finish tick is below -1.");
		ERR_FAIL_COND_V_MSG(!std::isfinite(p_distance[i]), PackedInt32Array(), "KartRanking.rank_values: a distance is not finite.");
		keys[i].finish_tick = p_finish_tick[i];
		keys[i].lap = p_lap[i];
		keys[i].distance = p_distance[i];
		keys[i].slot = i;
	}
	return ranked(keys, n);
}

PackedInt32Array KartRanking::ranked(const dogworks::race::RankKey *p_keys, int64_t p_n) {
	PackedInt32Array out;
	out.resize(p_n);
	if (p_n == 0) {
		return out;
	}
	int32_t order[dogworks::race::MAX_RANKED];
	dogworks::race::rank_karts(p_keys, p_n, order);
	int32_t *w = out.ptrw();
	for (int64_t i = 0; i < p_n; i++) {
		w[i] = order[i];
	}
	return out;
}
