#include "kart/kart_data_check.h"

#include "kart/kart_intent.h"
#include "kart/vehicle_params.h"

#include <godot_cpp/core/class_db.hpp>

using namespace godot;

void KartDataCheck::_bind_methods() {
	ClassDB::bind_static_method(get_class_static(), D_METHOD("validate_vehicle", "packed"), &KartDataCheck::validate_vehicle);
	ClassDB::bind_static_method(get_class_static(), D_METHOD("validate_config", "packed"), &KartDataCheck::validate_config);
	ClassDB::bind_static_method(get_class_static(), D_METHOD("vehicle_float_keys"), &KartDataCheck::vehicle_float_keys);
	ClassDB::bind_static_method(get_class_static(), D_METHOD("intent_field_names"), &KartDataCheck::intent_field_names);
	ClassDB::bind_integer_constant(get_class_static(), "", "VEHICLE_SCHEMA_VERSION", dogworks::kart::VEHICLE_SCHEMA_VERSION);
	ClassDB::bind_integer_constant(get_class_static(), "", "CONFIG_SCHEMA_VERSION", dogworks::kart::CONFIG_SCHEMA_VERSION);
	ClassDB::bind_integer_constant(get_class_static(), "", "MIN_PROBE_POINTS", dogworks::kart::MIN_PROBE_POINTS);
	ClassDB::bind_integer_constant(get_class_static(), "", "MAX_PROBE_POINTS", dogworks::kart::MAX_PROBE_POINTS);
	ClassDB::bind_integer_constant(get_class_static(), "", "MAX_SLIDE_SWEEPS", dogworks::kart::MAX_SLIDE_SWEEPS);
	ClassDB::bind_integer_constant(get_class_static(), "", "HIT_PROFILE_STRIDE", dogworks::kart::HIT_PROFILE_STRIDE);
	ClassDB::bind_integer_constant(get_class_static(), "", "HIT_PROFILE_COUNT", dogworks::kart::HIT_PROFILE_COUNT);
	ClassDB::bind_integer_constant(get_class_static(), "", "DRIFT_TIER_COUNT", dogworks::kart::DRIFT_TIER_COUNT);
	ClassDB::bind_integer_constant(get_class_static(), "", "START_BOOST_COUNT", dogworks::kart::START_BOOST_COUNT);
}

String KartDataCheck::validate_vehicle(const Dictionary &p_packed) {
	return dogworks::kart::parse_vehicle(p_packed, nullptr);
}

String KartDataCheck::validate_config(const Dictionary &p_packed) {
	return dogworks::kart::parse_config(p_packed, nullptr);
}

PackedStringArray KartDataCheck::vehicle_float_keys() {
	PackedStringArray keys;
#define X(n) keys.push_back(#n);
	DOGWORKS_VEHICLE_FLOAT_FIELDS(X)
#undef X
	return keys;
}

PackedStringArray KartDataCheck::intent_field_names() {
	PackedStringArray names;
	for (int i = 0; i < dogworks::kart::KART_INTENT_FIELD_COUNT; i++) {
		names.push_back(dogworks::kart::KART_INTENT_FIELDS[i].name);
	}
	return names;
}
