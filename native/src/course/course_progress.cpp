#include "course/course_progress.h"

#include <godot_cpp/core/class_db.hpp>

using namespace godot;

void CourseProgress::_bind_methods() {
	ClassDB::bind_method(D_METHOD("get_gate"), &CourseProgress::get_gate);
	ClassDB::bind_method(D_METHOD("get_link"), &CourseProgress::get_link);
	ClassDB::bind_method(D_METHOD("get_s"), &CourseProgress::get_s);
	ClassDB::bind_method(D_METHOD("get_distance"), &CourseProgress::get_distance);
	ClassDB::bind_method(D_METHOD("get_lap"), &CourseProgress::get_lap);
	ClassDB::bind_method(D_METHOD("get_max_lap"), &CourseProgress::get_max_lap);
	ClassDB::bind_method(D_METHOD("get_key_next"), &CourseProgress::get_key_next);
	ClassDB::bind_method(D_METHOD("get_invalid_wraps"), &CourseProgress::get_invalid_wraps);
	ClassDB::bind_method(D_METHOD("get_rejected_crossings"), &CourseProgress::get_rejected_crossings);
	ClassDB::bind_method(D_METHOD("get_back_run"), &CourseProgress::get_back_run);
	ClassDB::bind_method(D_METHOD("get_forward_run"), &CourseProgress::get_forward_run);
	ClassDB::bind_method(D_METHOD("is_wrong_way"), &CourseProgress::is_wrong_way);
	ClassDB::bind_method(D_METHOD("is_off_course"), &CourseProgress::is_off_course);
	ClassDB::bind_method(D_METHOD("get_safe_gate"), &CourseProgress::get_safe_gate);
	ClassDB::bind_method(D_METHOD("get_line_crossed"), &CourseProgress::get_line_crossed);
	ClassDB::bind_method(D_METHOD("is_crossing_rejected"), &CourseProgress::is_crossing_rejected);
	ClassDB::bind_method(D_METHOD("was_new_lap"), &CourseProgress::was_new_lap);
	ClassDB::bind_method(D_METHOD("was_snapped"), &CourseProgress::was_snapped);
	ClassDB::bind_method(D_METHOD("was_full_searched"), &CourseProgress::was_full_searched);
}

dogworks::course::ProgressState &CourseProgress::state() {
	return st;
}

const dogworks::course::ProgressState &CourseProgress::state() const {
	return st;
}

int64_t CourseProgress::get_gate() const {
	return st.gate;
}

int64_t CourseProgress::get_link() const {
	return st.link;
}

double CourseProgress::get_s() const {
	return st.s;
}

double CourseProgress::get_distance() const {
	return st.distance;
}

int64_t CourseProgress::get_lap() const {
	return st.lap;
}

int64_t CourseProgress::get_max_lap() const {
	return st.max_lap;
}

int64_t CourseProgress::get_key_next() const {
	return st.key_next;
}

int64_t CourseProgress::get_invalid_wraps() const {
	return st.invalid_wraps;
}

int64_t CourseProgress::get_rejected_crossings() const {
	return st.rejected_crossings;
}

double CourseProgress::get_back_run() const {
	return st.back_run;
}

double CourseProgress::get_forward_run() const {
	return st.forward_run;
}

bool CourseProgress::is_wrong_way() const {
	return st.wrong_way;
}

bool CourseProgress::is_off_course() const {
	return st.off_course;
}

int64_t CourseProgress::get_safe_gate() const {
	return st.safe_gate;
}

int64_t CourseProgress::get_line_crossed() const {
	return st.line_crossed;
}

bool CourseProgress::is_crossing_rejected() const {
	return st.crossing_rejected;
}

bool CourseProgress::was_new_lap() const {
	return st.new_lap;
}

bool CourseProgress::was_snapped() const {
	return st.snapped;
}

bool CourseProgress::was_full_searched() const {
	return st.full_searched;
}
