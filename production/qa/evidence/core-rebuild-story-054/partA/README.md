# Story 054 Part A evidence (2026-12-14): course pack schema 3

Spec: `docs/architecture/proposals/adr-0007-s3-native-bots.md` Part A and `adr-0007-s3-native-items.md` section A (owner
accepted 2026-12-14; ADR-0007 v2.3). One course schema bump, 2 -> 3, landed whole: every `CourseRoute` field except `id`,
`kind` and `branch_type` (CSR over routes, floats widened to double), story 053's `route_kind` and `box_*` keys.

## What changed

- `src/core/course/course_data.gd`: `NATIVE_SCHEMA_VERSION` 3; `pack_native()` appends `_pack_routes_into()` (37 keys, in
  `NATIVE_ROUTE_KEYS` order) and `_pack_boxes_into()` (6 keys); static `widened()` (float32 -> PackedFloat64Array, exact).
  No `main_route` key. A null route packs kind -1 (refused).
- `src/core/course/course_route.gd`: `KIND_CODE_MAIN..KIND_CODE_CUT` (0..4), `KIND_CODE_UNKNOWN` (-1), `kind_code_of()`.
- `native/src/course/course_tables.{h,cpp}`: `COURSE_SCHEMA_VERSION` 3, `ROUTE_KIND_MAIN`, `ROUTE_KIND_COUNT`,
  `SPAN_JUNCTION`, `NO_ROUTE`; `CourseTables` gains the route and box tables (sized at load, no per-tick allocation);
  `validate_course` checks every new key and type, then `routes_problem` (per-route sizes, kind in 0..4, exactly one main,
  lane count >= 0, fork/merge -1 with along -1.0 or a route with along in [0, that route's length + s_tolerance], the five
  CSR start arrays, per-sample sizes, lanes = lane_count x samples, hints and caps 0 or samples, span sizes, span_next in
  0..spans(r), JUNCTION span_ref a route, box_* one length, box_route a route); `load_routes` copies them and sets
  `main_route` from the one kind-0 route. Every refusal names its key.
- `native/src/course/course_runtime.{h,cpp}`: bound `route_count()`, `main_route()`, `route_field(route, key)`,
  `box_count()`, `box_field(box, key)` (tools and tests; allocate; refuse when unbuilt, out of range or an unknown key) and
  constants `ROUTE_KIND_MAIN`, `ROUTE_KIND_COUNT`. Route queries take a route index.
- Tests: `tests/unit/course/route_pack_fixtures.gd` (new: five routes, one per kind, three boxes);
  `tests/unit/course/course_route_pack_test.gd` (new, 9 tests: round trip of every route field widened, CSR layout,
  mirrored pack, zero boxes, kind codes, main index, no/two mains and unknown kind, 30 CSR/lane/hint/cap/span/junction/box
  refusal cases, refusals of the new bound methods); `course_progress_test.gd` (ring and straight fixtures carry the
  routes; key/type pin extended to 68 keys; every one of the 43 new keys refused when missing and when of the wrong type;
  `step()` advances the tick before the progress call, see mutant G3); `course_laps_respawn_test.gd` (schema pin 3; 7
  route/box refusal cases).

## Calls made that the spec did not state

- Fork/merge along upper bound uses the existing float32 slack `s_tolerance(length)`, as the gate_s check does.
- A route with no fork/merge must carry along exactly -1.0 (the CourseRoute "none" value).
- Native read-back API: `route_field` / `box_field` keyed by the packed key names (one call per table, CSR slice per route)
  instead of one accessor per field; ADR-0004's `route_sample`/`spans_ahead`/`along_for_s` stay for the stories that use them.
- `route_kind` codes live in `CourseRoute` (`KIND_CODE_*`, `kind_code_of`); the native side binds `ROUTE_KIND_MAIN` and
  `ROUTE_KIND_COUNT` and a test pins them equal.
- No finiteness or unit-vector checks on route values (the spec lists structural checks only).

## Gates (`gates2`, one godot.lock hold 16:42-17:25, work applied then restored and native rebuilt at HEAD)

- `logs/build_native_tail.txt`, `logs/build_native_check.txt`: build exit 0, --check PASS.
- `logs/parse_check.txt`: exit 0 on the 6 changed/new .gd files.
- `logs/unit.txt` (trimmed): tests/unit --continue, 1732 cases, 0 failures; `test_scripted_run_matches_the_golden_hash_of_this_machine` PASSED (golden 49451054...6226 unchanged).
- `logs/integration_kart.txt` 9/0; `logs/integration_race.txt` (trimmed) 68 cases, 0 failures, 2 skipped (Castle courses load under schema 3).
- `logs/integration_course.txt`: 56 cases, 71 failures, ALL "stale evidence": story 034 lanes evidence
  (generator_course_equivalence_test, `tools/course_equivalence.gd` stamps `native/src/course/*` and `src/core/course/*.gd`)
  and story 035 mesh track-check evidence (mesh_track_check_test, the "builder" stamp hashes `src/core/course/*.gd`).
  The owner allowed re-recording both (2026-12-14); they are re-recorded after the feat commit, in their own `test:` commit.
- `logs/core_greps.txt` exit 0; `logs/native_exit_safety.txt` exit 0.
- `logs/regression.txt`, `logs/regression/`: 10/11 PASS; sole FAIL the expected track_check_mesh castle_circuit mesh.slope
  route main sample 767; trace compare vs golden PASS; item_net and net_stress passed first time in gates2 (net_stress had a
  one-off "Unable to send packet" log error in gates1).
- Story 042 run of record (castle_bootstrap/castle_import_rules) also goes stale: `src/core/course/*.gd` is in
  `tools/legacy_blend_compare.gd` INPUT_GLOBS. Owner allowed that re-record (and 071's); it follows in its own `test:` commit.

## Mutants

`mutants.txt`: 18 named mutants, all killed (G3 by a hang, N3 by a crash: without the box length check the loader reads
past the end of an array). G4 first survived; the fixture now gives the item route caps and no hints.

ANSI colour codes are stripped from every log; full logs stay in the session scratchpad (s054/partA/gates2/).
