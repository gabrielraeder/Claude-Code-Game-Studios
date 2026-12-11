# Story 069 D10 B3: the Castle mesh.slope face to the wall layer (blend source), first run

tools/legacy_blend_source.gd now also moves the ground faces hit by the mesh track_check's mesh.slope FAIL runs
(tools/track_check_mesh.gd slope_fail_runs, on the generator course) to walls_standard_slope, listed in
slope_walls (route and sample of the run) like the D9 I16 face. Unit tests: tests/unit/pipeline/legacy_blend_source_test.gd
(24/24, b3b_unit.txt). The run (run_s8b.sh.txt, run_of_record.sh with the lock, outputs copied here):

- blend source: MESH_SLOPE_RUN main sample 767 lateral -9.0 m, steep run 9.620 m tall; 2 faces moved:
  ground 29801 (D9, I16, main 759) and ground 30899 (road, Blender (-87.645, -148.075, 9.479), main 767).
- compare_waived: exit 0, RESULT PASS; mesh.slope PASS both sides (23394 hits, at most 22.1 deg); collision_vs_generator
  PASS with 2 moved faces.
- track_build: exit 1, TRACK_IMPORT RESULT FAIL 1 fail: I9 Wall normals, walls_standard_slope surface 0 triangle 1
  (the 767 face) faces away from every route (no route sample within 30.0 m and 5.0 m height in front of it).
  The moved face keeps the generator's winding (compare requires it), and as a wall it faces away from the road.
  Open: coordinator decision (see the story 069 hand-off). The working-tree .blend/.glb were put back to the D9 state.
- b3b_mesh.txt: mesh_track_check_test 27/29; the 2 red are the stale story-035 retained outputs (AC10 re-run).
