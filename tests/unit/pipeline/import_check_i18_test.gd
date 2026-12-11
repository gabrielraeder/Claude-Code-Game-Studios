extends GdUnitTestSuite
## I18 sector coverage and metric (core-rebuild story 069 AC6; ADR-0005 section 5 I18 v3.4, ADR-0003 section 7 v5).
## So far: the data test of the I18 bound. The fixture cases of check_i18_sector_metric join this file with the check.

const Limits = preload("res://src/pipeline/track_import_limits.gd")
const PostImport = preload("res://src/pipeline/track_post_import.gd")
const KART_PHYSICS_PATH: String = "res://assets/data/core/kart_physics.tres"


## Max reach of the shipped core vehicles: the largest bump_half_length + bump_radius (ADR-0003 section 7 step 3).
func _max_reach(vehicles: Array) -> float:
	var reach: float = 0.0
	for v: Object in vehicles:
		reach = maxf(reach, float(v.get("bump_half_length")) + float(v.get("bump_radius")))
	return reach


func test_sector_metric_bounds_times_twice_max_reach_fit_the_contact_window() -> void:
	# Arrange: the contact window is 2 x max reach + broadphase_margin (ADR-0003 section 7 step 3, 4.7 m today).
	var limits: Limits = load(Limits.CORE_PATH) as Limits
	var physics: Resource = load(KART_PHYSICS_PATH)
	var vehicles: Array = PostImport.load_vehicles()
	assert_array(vehicles).is_not_empty()
	var reach: float = _max_reach(vehicles)
	# Act
	var window: float = 2.0 * reach + float(physics.get("broadphase_margin"))
	# Assert: s may run sector_metric_max (FAIL bound) or sector_edge_metric_warn (WARN bound) units per metre.
	assert_float(limits.sector_metric_max * 2.0 * reach).is_less_equal(window)
	assert_float(limits.sector_edge_metric_warn * 2.0 * reach).is_less_equal(window)
