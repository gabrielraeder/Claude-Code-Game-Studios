HEAD 56f30055c782f6b523b8f41a49b8f516e96c52e2 (mutants applied to the working copy of tools/legacy_test_bake.gd one at a time inside the Godot lock, restored before release; git diff of the file is empty after the pass)
Suite: tests/integration/course/generator_course_equivalence_test.gd (stops at the first failing test). Baseline: gates/integration_course.txt (the fixture tests below pass unmutated).

| Mutant | Change | Killer (first failing test) | Log |
|---|---|---|---|
| M1 | branch key gate takes its own odd group, not the main key group | test_fixture_course_builds_with_no_fail_or_not_assessed (key_coverage FAIL); also aimed at test_fixture_branch_key_gate_shares_the_main_key_group | mutant_0.txt |
| M2 | vertex gates up to 2.5 m before the line (no grid-clear stretch) | test_fixture_main_line_drive_follows_frozen_s (CourseRuntime.validate_packed: grid sector does not end on the line) | mutant_1.txt |
| M3 | gate travel axis reversed | test_fixture_course_builds_with_no_fail_or_not_assessed | mutant_2.txt |
| M4 | branch gate frozen s not scaled by span / length | test_fixture_gate_s_matches_the_frozen_linear_mapping | mutant_3.txt |
| M5 | fork gate does not link to the branch | test_fixture_course_builds_with_no_fail_or_not_assessed | mutant_4.txt |
| M6 | respawns placed ahead of the gate | test_fixture_course_builds_with_no_fail_or_not_assessed | mutant_5.txt |

6 / 6 killed. Not killable in-process (the real-track behaviour is only in the retained oracle run): the mouth-vertex insertion (_main_route_points) - removing it gave the Dungeon hall_left / hall_right parent cycle FAIL in scratch run oracle1.
