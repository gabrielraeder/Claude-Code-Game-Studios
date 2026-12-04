extends GdUnitTestSuite
## Core-rebuild story 030: CourseBuilder routes, spans, respawn and grid checks (ADR-0004 sections 2, 3, 9, 10,
## 13, 14; design/gdd/course-data.md AC2, AC6-AC9). Fixture courses come from course_builder_fixtures.gd. No file
## I/O except the shipped settings instance, no randomness.
##
## Owner decision 2026-12-04: four CourseBuildSettings fields (respawn_drop_max_m, first_corner_min_m,
## first_corner_angle_deg, grid_spacing_margin_m), tested here first.

## The owner's values (story 030 Implementation Notes, 2026-12-04): boundary values, the exact number is the point.
const OWNER_RESPAWN_DROP_MAX_M: float = 40.0
const OWNER_FIRST_CORNER_MIN_M: float = 60.0
const OWNER_FIRST_CORNER_ANGLE_DEG: float = 15.0
const OWNER_GRID_SPACING_MARGIN_M: float = 0.5
## first_corner_angle_deg's open range ends (degrees).
const ANGLE_LOW_END: float = 0.0
const ANGLE_HIGH_END: float = 180.0


# --- settings (owner decision 2026-12-04) -------------------------------------------------------

func test_settings_defaults_and_the_shipped_tres_hold_the_owner_values() -> void:
	# Arrange
	var shipped: CourseBuildSettings = load(CourseBuildSettings.CORE_PATH) as CourseBuildSettings
	var defaults: CourseBuildSettings = CourseBuildSettings.new()
	# Assert
	assert_object(shipped).is_not_null()
	for s in [shipped, defaults]:
		assert_float(s.respawn_drop_max_m).is_equal(OWNER_RESPAWN_DROP_MAX_M)
		assert_float(s.first_corner_min_m).is_equal(OWNER_FIRST_CORNER_MIN_M)
		assert_float(s.first_corner_angle_deg).is_equal(OWNER_FIRST_CORNER_ANGLE_DEG)
		assert_float(s.grid_spacing_margin_m).is_equal(OWNER_GRID_SPACING_MARGIN_M)
		assert_str(", ".join(s.validate())).is_empty()


func test_settings_validate_names_each_new_field_when_unusable() -> void:
	# Arrange: one unusable value per new field
	var cases: Dictionary = {
		&"respawn_drop_max_m": 0.0,
		&"first_corner_min_m": NAN,
		&"grid_spacing_margin_m": -0.25,
		&"first_corner_angle_deg": ANGLE_HIGH_END,
	}
	for field in cases:
		var s: CourseBuildSettings = CourseBuildSettings.new()
		s.set(field, cases[field])
		# Act
		var problems: PackedStringArray = s.validate()
		# Assert: exactly one problem, naming the field
		assert_int(problems.size()).override_failure_message("%s: %s" % [field, problems]).is_equal(1)
		assert_str("\n".join(problems)).contains(String(field))


func test_settings_first_corner_angle_range_is_open_and_margin_may_be_zero() -> void:
	# Arrange
	var s: CourseBuildSettings = CourseBuildSettings.new()
	# Act / Assert: 0 and 180 are outside, a margin of 0 is allowed
	s.first_corner_angle_deg = ANGLE_LOW_END
	assert_str("\n".join(s.validate())).contains("first_corner_angle_deg")
	s.first_corner_angle_deg = OWNER_FIRST_CORNER_ANGLE_DEG
	s.grid_spacing_margin_m = 0.0
	assert_str(", ".join(s.validate())).is_empty()
