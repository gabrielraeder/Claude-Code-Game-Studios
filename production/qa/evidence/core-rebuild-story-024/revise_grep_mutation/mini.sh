set -u; ROOT="$(pwd)"; fails=0; OUT="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/s024/gmut2/out"; TMP="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/s024/gmut2/tmp_$$"; mkdir -p "$TMP" "$OUT"
case_run() {
	local name="$1" want="$2" rx="$3" out rc
	shift 3
	out="$("$@" 2>&1)"; rc=$?
	printf '%s\n' "$out" > "$OUT/$name.txt"
	if [ "$rc" = "$want" ] && printf '%s' "$out" | grep -qE "$rx"; then
		echo "PASS native_negative $name (exit $rc, output matches '$rx')"
	else
		echo "FAIL native_negative $name (exit $rc, wanted $want; pattern '$rx'; see $OUT/$name.txt)"
		printf '%s\n' "$out" | head -4 | cut -c1-200 | sed 's/^/    /'
		fails=$((fails + 1))
	fi
}
G="$TMP/greps"
mk_tree() {  # name registered(1/0) suite_text
	local d="$G/$1"
	mkdir -p "$d/native/src/collision" "$d/tests/unit/native" "$d/src/core"
	# Story 067: the per-tick-region rule FAILS on a tree with no region, so every scratch tree carries an empty one.
	printf '// PER_TICK_BEGIN
// PER_TICK_END
' > "$d/native/src/collision/stub.cpp"
	# Story 011: the drive rules FAIL on a tree with no drive region, so every scratch tree carries an empty one.
	mkdir -p "$d/native/src/drive"
	printf '// PER_TICK_BEGIN
void DriveState::drive_native(const float *p_row) {}
// PER_TICK_END
' > "$d/native/src/drive/stub.cpp"
	# Story 024: the kart rules FAIL on a tree without native/src/kart or src/core/kart, so every scratch tree carries a kart
	# region with KartBody::step_intent and KartContactSolver::resolve, and a placeholder script.
	mkdir -p "$d/native/src/kart" "$d/src/core/kart"
	printf '// PER_TICK_BEGIN\nvoid KartBody::step_intent() {}\nuint64_t KartContactSolver::resolve() {}\n// PER_TICK_END\n' > "$d/native/src/kart/stub.cpp"
	printf 'extends RefCounted\n' > "$d/src/core/kart/placeholder.gd"
	# Story 068: the race-stage rule FAILS on a tree without race_sim.cpp, so every scratch tree carries one with all eight stages in a region.
	mkdir -p "$d/native/src/race"
	{ printf '// PER_TICK_BEGIN\n'; for st in begin_tick apply_events step_drive step_bodies set_remote step_contact step_progress_items_hazards end_tick write_snapshots write_snapshot_row project_progress; do printf 'void RaceSim::%s() {}\n' "$st"; done; printf '// PER_TICK_END\n'; printf '// PER_TICK_BEGIN\ndouble now_usec() {}\nbool all_finite() {}\nBasis basis_from() {}\n// PER_TICK_END\n'; printf 'ClassDB::bind_method(D_METHOD("debug_emit_event", "slot"), &RaceSim::x);\n'; } > "$d/native/src/race/race_sim.cpp"
	# Story 009: the autoload rule FAILS without a project.godot, so every scratch tree carries one with no autoload.
	printf '[application]\nconfig/name="scratch"\n' > "$d/project.godot"
	# Story 028: the course rule FAILS on a tree without src/core/course/, so every scratch tree carries a placeholder there.
	mkdir -p "$d/src/core/course"
	printf 'extends RefCounted\n' > "$d/src/core/course/placeholder.gd"
	if [ "$2" = 1 ]; then printf 'GDREGISTER_CLASS(DogworksCore);\n' > "$d/native/src/register_types.cpp"; fi
	if [ "$2" = 0 ]; then printf '// nothing registered\n' > "$d/native/src/register_types.cpp"; fi
	if [ -n "$3" ]; then printf '%b' "$3" > "$d/tests/unit/native/x_test.gd"; fi
}
mk_tree empty_list 0 'extends GdUnitTestSuite\nfunc test_x() -> void:\n\tvar n: int = DogworksCore.sim_hz()\n'
mk_tree no_register_file 2 ''
mk_tree no_suites 1 ''
mk_tree comment_only 1 'extends GdUnitTestSuite\n# native_test_guard is called elsewhere: DogworksCore\nfunc before() -> void:\n\tpass\nfunc test_x() -> void:\n\tvar n: int = DogworksCore.sim_hz()\n'
mk_tree name_only 1 'extends GdUnitTestSuite\nconst _GUARD = preload("res://tests/unit/native/native_test_guard.gd")\nfunc test_x() -> void:\n\tvar n: int = DogworksCore.sim_hz()\n'
mk_tree real_call 1 'extends GdUnitTestSuite\nconst _GUARD = preload("res://tests/unit/native/native_test_guard.gd")\nfunc before() -> void:\n\tassert_str(_GUARD.problem()).is_empty()\nfunc test_x() -> void:\n\tvar n: int = DogworksCore.sim_hz()\n'
# Story 024 (Kart Physics AC-27): the kart rules over native/src/kart and src/core/kart. Each plant FAILS its own rule; comment-only
# mentions, the geometry forms the literal rule skips, the allowlisted axis line and helper, a listed constexpr, an accessor outside
# a region and const / @export lines PASS (exit 0: the clean real_call tree plus the plant).
kplant() {  # name relpath content(%b): a copy of the real_call tree plus one planted file
	mkdir -p "$G/$1"; cp -R "$G/real_call/." "$G/$1/"
	mkdir -p "$(dirname "$G/$1/$2")"; printf '%b' "$3" > "$G/$1/$2"
}
K_PATHS="FAIL no src/legacy, src/gameplay or src/networking reference in the kart code"
K_AXIS="FAIL no world-up or world-down constant"
K_RAND="FAIL no randf, randi or other random source in the kart code"
K_DELTA="FAIL no delta in the kart code"
K_GEOM="FAIL no Dictionary constructor or get_closest_points_between_segments in the kart code"
K_LIT="FAIL no numeric tuning literal and no Dictionary in the kart per-tick code"
K_OUT="FAIL every KartBody / KartContactSolver method outside a PER_TICK region"
K_CONST="FAIL every numeric constexpr in the native/src/kart headers is listed"
kplant kart_legacy_cpp native/src/kart/plant.h '#include "src/legacy/vehicle/kart_sim.h"\n'
kplant kart_networking_gd src/core/kart/plant.gd 'extends RefCounted\nconst N = preload("res://src/networking/net.gd")\n'
kplant kart_gameplay_cpp native/src/kart/plant.cpp 'const char *p = "res://src/gameplay/kart.gd";\n'
kplant kart_relative_path_cpp native/src/kart/plant.h '#include "../legacy/kart_sim.h"\n'
kplant kart_relative_path_gd src/core/kart/plant.gd 'extends RefCounted\nconst N = preload("../networking/net.gd")\n'
kplant kart_down_cpp native/src/kart/plant.cpp 'Vector3 g = Vector3(0.0f, -1.0f, 0.0f);\n'
kplant kart_down_static_cpp native/src/kart/plant.cpp 'Vector3 g = Vector3::DOWN;\n'
kplant kart_down_gd src/core/kart/plant.gd 'extends RefCounted\nvar d: Vector3 = Vector3.DOWN\n'
kplant kart_up_cpp native/src/kart/plant.cpp 'Vector3 u = Vector3::UP;\n'
kplant kart_up_literal_cpp native/src/kart/plant.cpp 'Vector3 u = Vector3(0, 1, 0);\n'
kplant kart_up_gd src/core/kart/plant.gd 'extends RefCounted\nvar u: Vector3 = Vector3.UP\n'
kplant kart_axis_allowlisted native/src/kart/plant.cpp 'void f() { body->gravity = Vector3(0, 1, 0) * (real_t)-g; }\n'
kplant kart_rand_cpp native/src/kart/plant.cpp 'double r = randf();\n'
kplant kart_rand_include native/src/kart/plant.h '#include <random>\n'
kplant kart_rand_gd src/core/kart/plant.gd 'extends RefCounted\nvar r: int = randi()\n'
kplant kart_randf_gd src/core/kart/plant.gd 'extends RefCounted\nvar r: float = randf()\n'
kplant kart_randomize_gd src/core/kart/plant.gd 'extends RefCounted\nfunc f() -> void:\n\trandomize()\n'
kplant kart_rand_from_seed_gd src/core/kart/plant.gd 'extends RefCounted\nfunc f(s: int) -> Array:\n\treturn rand_from_seed(s)\n'
kplant kart_pick_random_gd src/core/kart/plant.gd 'extends RefCounted\nfunc f(a: Array) -> Variant:\n\treturn a.pick_random()\n'
kplant kart_shuffle_gd src/core/kart/plant.gd 'extends RefCounted\nfunc f(a: Array) -> void:\n\ta.shuffle()\n'
kplant kart_rng_gd src/core/kart/plant.gd 'extends RefCounted\nvar g: RandomNumberGenerator = null\n'
kplant kart_block_comment_then_code_cpp native/src/kart/plant.cpp '/* x */ double r = randf();\n'
kplant kart_unclosed_comment_next_file native/src/kart/a_open.h '/* a comment left open at the end of the file\n'
printf 'double r = randf();\n' > "$G/kart_unclosed_comment_next_file/native/src/kart/b_rand.cpp"
kplant kart_delta_cpp native/src/kart/plant.cpp 'void f(double delta) {}\n'
kplant kart_p_delta_cpp native/src/kart/plant.cpp 'void f(double p_delta) {}\n'
kplant kart_delta_time_name_cpp native/src/kart/plant.cpp 'double delta_time = 0.0;\n'
kplant kart_delta_time_cpp native/src/kart/plant.cpp 'double d = get_physics_process_delta_time();\n'
kplant kart_delta_gd src/core/kart/plant.gd 'extends RefCounted\nfunc f(delta: float) -> void:\n\tpass\n'
kplant kart_deltatime_gd src/core/kart/plant.gd 'extends RefCounted\nvar deltaTime: float = 0.0\n'
kplant kart_star_deref_cpp native/src/kart/plant.cpp 'void f(double *out) {\n\t*out = delta;\n}\n'
kplant kart_delta_point_allowed native/src/kart/plant.cpp 'void f() { V3d p = delta_point(d, q); }\n'
kplant kart_closest_cpp native/src/kart/plant.cpp 'void f() { Geometry3D::get_singleton()->get_closest_points_between_segments(a, b, c, d); }\n'
kplant kart_closest_gd src/core/kart/plant.gd 'extends RefCounted\nfunc f(a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:\n\tGeometry3D.get_closest_points_between_segments(a, b, c, d)\n'
kplant kart_dict_gd src/core/kart/plant.gd 'extends RefCounted\nvar d: Dictionary = Dictionary()\n'
kplant kart_literal_cpp native/src/kart/plant.cpp '// PER_TICK_BEGIN\nvoid f() { double x = 0.5; }\n// PER_TICK_END\n'
kplant kart_literal_exp_cpp native/src/kart/plant.cpp '// PER_TICK_BEGIN\nvoid f() { double x = 1e-4; }\n// PER_TICK_END\n'
kplant kart_dict_region_cpp native/src/kart/plant.cpp '// PER_TICK_BEGIN\nvoid f() { Dictionary d; }\n// PER_TICK_END\n'
kplant kart_literal_gd src/core/kart/plant.gd 'extends RefCounted\nfunc f() -> float:\n\treturn 2.5\n'
kplant kart_step_outside native/src/kart/stub.cpp '// PER_TICK_BEGIN\nuint64_t KartContactSolver::resolve() {}\n// PER_TICK_END\nvoid KartBody::step_intent() {}\n'
kplant kart_method_outside native/src/kart/plant.cpp 'void KartBody::apply_push() {}\n'
kplant kart_accessor_outside native/src/kart/plant.cpp 'int64_t KartBody::get_x() const { return 0; }\n'
kplant kart_unlisted_constexpr native/src/kart/plant.h 'constexpr double NEW_TUNING = 2.5;\n'
kplant kart_listed_constexpr native/src/kart/plant.h 'constexpr double HEADING_EPSILON = 1e-4;\n'
kplant kart_comment_only native/src/kart/plant.h '// src/legacy/ Vector3::DOWN Vector3(0, -1, 0) randf() delta get_closest_points_between_segments 0.5\n'
printf '# Vector3.DOWN randf() delta src/networking Dictionary() 2.5\n' > "$G/kart_comment_only/src/core/kart/comment.gd"
kplant kart_block_comment_only native/src/kart/plant.h '/*\n randf() delta Vector3::UP\n src/legacy/ 2.5\n*/\nint x;\n'
kplant kart_geometry_forms native/src/kart/plant.cpp '// PER_TICK_BEGIN\nvoid f(const Basis &b, double s) {\n\tdouble m[3][3];\n\tfor (int i = 0; i < 3; i++) { m[i][2] = 0.0; }\n\tVector3 z = b.get_column(2);\n\tstatic_assert(sizeof(double) == 8, "x");\n\tdouble t = s * -1.0;\n}\n// PER_TICK_END\n'
kplant kart_gd_const_export src/core/kart/plant.gd 'extends Resource\nconst V: int = 7\n@export var w: float = 0.02\n'
mkdir -p "$G/kart_none"; (cd "$G/real_call" && tar cf - --exclude=./native/src/kart .) | (cd "$G/kart_none" && tar xf -)
case_run greps_kart_legacy_cpp 1 "$K_PATHS" bash tools/core_greps.sh "$G/kart_legacy_cpp"
case_run greps_kart_networking_gd 1 "$K_PATHS" bash tools/core_greps.sh "$G/kart_networking_gd"
case_run greps_kart_gameplay_cpp 1 "$K_PATHS" bash tools/core_greps.sh "$G/kart_gameplay_cpp"
case_run greps_kart_relative_path_cpp 1 "$K_PATHS" bash tools/core_greps.sh "$G/kart_relative_path_cpp"
case_run greps_kart_relative_path_gd 1 "$K_PATHS" bash tools/core_greps.sh "$G/kart_relative_path_gd"
case_run greps_kart_down_cpp 1 "$K_AXIS" bash tools/core_greps.sh "$G/kart_down_cpp"
case_run greps_kart_down_static_cpp 1 "$K_AXIS" bash tools/core_greps.sh "$G/kart_down_static_cpp"
case_run greps_kart_down_gd 1 "$K_AXIS" bash tools/core_greps.sh "$G/kart_down_gd"
case_run greps_kart_up_cpp 1 "$K_AXIS" bash tools/core_greps.sh "$G/kart_up_cpp"
case_run greps_kart_up_literal_cpp 1 "$K_AXIS" bash tools/core_greps.sh "$G/kart_up_literal_cpp"
case_run greps_kart_up_gd 1 "$K_AXIS" bash tools/core_greps.sh "$G/kart_up_gd"
case_run greps_kart_axis_allowlisted_pass 0 "PASS no world-up or world-down constant" bash tools/core_greps.sh "$G/kart_axis_allowlisted"
case_run greps_kart_rand_cpp 1 "$K_RAND" bash tools/core_greps.sh "$G/kart_rand_cpp"
case_run greps_kart_rand_include 1 "$K_RAND" bash tools/core_greps.sh "$G/kart_rand_include"
case_run greps_kart_rand_gd 1 "$K_RAND" bash tools/core_greps.sh "$G/kart_rand_gd"
case_run greps_kart_randf_gd 1 "$K_RAND" bash tools/core_greps.sh "$G/kart_randf_gd"
case_run greps_kart_randomize_gd 1 "$K_RAND" bash tools/core_greps.sh "$G/kart_randomize_gd"
case_run greps_kart_rand_from_seed_gd 1 "$K_RAND" bash tools/core_greps.sh "$G/kart_rand_from_seed_gd"
case_run greps_kart_pick_random_gd 1 "$K_RAND" bash tools/core_greps.sh "$G/kart_pick_random_gd"
case_run greps_kart_shuffle_gd 1 "$K_RAND" bash tools/core_greps.sh "$G/kart_shuffle_gd"
case_run greps_kart_rng_gd 1 "$K_RAND" bash tools/core_greps.sh "$G/kart_rng_gd"
case_run greps_kart_block_comment_then_code_cpp 1 "$K_RAND" bash tools/core_greps.sh "$G/kart_block_comment_then_code_cpp"
case_run greps_kart_unclosed_comment_next_file 1 "$K_RAND" bash tools/core_greps.sh "$G/kart_unclosed_comment_next_file"
case_run greps_kart_delta_cpp 1 "$K_DELTA" bash tools/core_greps.sh "$G/kart_delta_cpp"
case_run greps_kart_p_delta_cpp 1 "$K_DELTA" bash tools/core_greps.sh "$G/kart_p_delta_cpp"
case_run greps_kart_delta_time_name_cpp 1 "$K_DELTA" bash tools/core_greps.sh "$G/kart_delta_time_name_cpp"
case_run greps_kart_delta_time_cpp 1 "$K_DELTA" bash tools/core_greps.sh "$G/kart_delta_time_cpp"
case_run greps_kart_delta_gd 1 "$K_DELTA" bash tools/core_greps.sh "$G/kart_delta_gd"
case_run greps_kart_deltatime_gd 1 "$K_DELTA" bash tools/core_greps.sh "$G/kart_deltatime_gd"
case_run greps_kart_star_deref_cpp 1 "$K_DELTA" bash tools/core_greps.sh "$G/kart_star_deref_cpp"
case_run greps_kart_delta_point_allowed_pass 0 "PASS no delta in the kart code" bash tools/core_greps.sh "$G/kart_delta_point_allowed"
case_run greps_kart_closest_cpp 1 "$K_GEOM" bash tools/core_greps.sh "$G/kart_closest_cpp"
case_run greps_kart_closest_gd 1 "$K_GEOM" bash tools/core_greps.sh "$G/kart_closest_gd"
case_run greps_kart_dict_gd 1 "$K_GEOM" bash tools/core_greps.sh "$G/kart_dict_gd"
case_run greps_kart_literal_cpp 1 "$K_LIT" bash tools/core_greps.sh "$G/kart_literal_cpp"
case_run greps_kart_literal_exp_cpp 1 "$K_LIT" bash tools/core_greps.sh "$G/kart_literal_exp_cpp"
case_run greps_kart_dict_region_cpp 1 "$K_LIT" bash tools/core_greps.sh "$G/kart_dict_region_cpp"
case_run greps_kart_literal_gd 1 "$K_LIT" bash tools/core_greps.sh "$G/kart_literal_gd"
case_run greps_kart_step_intent_outside 1 "step_intent and KartContactSolver::resolve must each be defined once inside a PER_TICK region" bash tools/core_greps.sh "$G/kart_step_outside"
case_run greps_kart_method_outside_region 1 "$K_OUT" bash tools/core_greps.sh "$G/kart_method_outside"
case_run greps_kart_accessor_outside_region_pass 0 "PASS every KartBody / KartContactSolver method outside a PER_TICK region" bash tools/core_greps.sh "$G/kart_accessor_outside"
case_run greps_kart_unlisted_constexpr 1 "$K_CONST" bash tools/core_greps.sh "$G/kart_unlisted_constexpr"
case_run greps_kart_listed_constexpr_pass 0 "PASS every numeric constexpr in the native/src/kart headers is listed" bash tools/core_greps.sh "$G/kart_listed_constexpr"
case_run greps_kart_missing_allowlist_fails 1 "FAIL every numeric constexpr .*NOT RUN: the allowlist" env KART_CONSTS_FILE="$G/no_such_allowlist.txt" bash tools/core_greps.sh "$G/real_call"
case_run greps_kart_comment_only_pass 0 "PASS no delta in the kart code" bash tools/core_greps.sh "$G/kart_comment_only"
case_run greps_kart_block_comment_only_pass 0 "PASS no randf, randi or other random source in the kart code" bash tools/core_greps.sh "$G/kart_block_comment_only"
case_run greps_kart_geometry_forms_pass 0 "PASS no numeric tuning literal and no Dictionary in the kart per-tick code" bash tools/core_greps.sh "$G/kart_geometry_forms"
case_run greps_kart_const_export_pass 0 "PASS no numeric tuning literal and no Dictionary in the kart per-tick code" bash tools/core_greps.sh "$G/kart_gd_const_export"
case_run greps_kart_missing_dir_fails 1 "FAIL no delta in the kart code .*NOT RUN" bash tools/core_greps.sh "$G/kart_none"
echo "fails=$fails"
