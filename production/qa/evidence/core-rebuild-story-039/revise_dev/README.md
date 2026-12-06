# Story 039 revise, dev runs (2026-12-05)

- `blender/make_fixtures_regenerated.log`: `tools/blender/make_fixtures.py` (Blender 5.3 headless, the story 037
  command) after the fix: a respawn 15 m behind each gate, grid rows 4 m apart. Its output replaced the four
  committed fixtures and `fixtures.json` in `tests/integration/pipeline/fixtures/`.
- `main_project_import.txt`, `integration_pipeline_fixtures2.txt`: the main project reimported, then
  tests/integration/pipeline 98/98 on the regenerated fixtures (story 037's reproduce and round-trip tests
  included). The run before the reimport (stale imported scenes; 116 failures in
  exporter_round_trip_test.gd) was superseded and deleted with the owner's approval on 2026-12-05.
- `fixture_import_dev1/`: `scripts/runfix5.sh` on HEAD ff10c83f with the regenerated fixtures: asymmetric_track,
  far_vertex and mover_track PASS I1-I16 and bake a package (first and both forced imports); two forced
  reimports give byte-identical binary packages; the binary package's .glb dependency uid equals the
  `.glb.import` uid. Superseded by the gate run in `gates_revise/fixture_import/`.
- `scripts/`: the run script and helpers (`.gd.txt` are SceneTree scripts renamed so the project does not load
  them); `expect.py` holds the per-track expectation.
