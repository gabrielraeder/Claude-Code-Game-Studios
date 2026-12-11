# Story 069 D11: Castle's mesh.slope drop face in walls_standard_wide

Coordinator decision D11 (a): the mesh.slope run's face (generator ground triangle 30899, main sample 767, lateral -9 m,
9.620 m tall) goes to `walls_standard_wide` (the mesh the I9 legacy waiver names) instead of `walls_standard_slope`.
The I16 face (ground 29801, main sample 759) stays in `walls_standard_slope`.

| File | What | Result |
|---|---|---|
| a_parse.txt, a_unit.txt | parse + tests/unit/pipeline/legacy_blend_source_test.gd | parse 0; 24/24, gdunit 0 |
| ../../core-rebuild-story-042/run_of_record/ | run_of_record.sh with the D11 blend source | blend_source 0, legacy_to_blend 0, track_build 0 (TRACK_IMPORT RESULT PASS 0 fail, 0 not assessed, 2503 warn), compare_waived 0, compare_shipped 1 (by design), audit 0, audit_planted 1 (by design) |
| a_laps.txt | tests/integration/race/castle_circuit_laps_test.gd on the new package | 3/3, gdunit 0 |
| cb_parse.txt, cb_test.txt | tests/integration/pipeline/castle_bootstrap_test.gd (AC2 PASS form, proposals Accepted) | 9/9, gdunit 0 |
| mut_d11.txt | mutant: run faces back in walls_standard_slope | killed (4 failures incl. test_mesh_slope_run_moves_the_steep_face_it_hit_and_names_its_sample) |
| i9_face.txt, i9_face.gd.txt | nearest front route sample of each moved face (I9 rule, package route samples every 1 m) | 30899: 69.515 m (<= the waiver's measured 70.511 m, value 70.6 unchanged); 29801: 10.039 m |
