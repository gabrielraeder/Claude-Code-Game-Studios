# Story 013 deliberate-break runs (one run each; a mutation is "caught" when at least one test fails)

| id | mutation | build | failing tests | verdict |
|---|---|---|---|---|
| M01 | usable uses > instead of >= WALL_NORMAL_MIN | ok | - | NOT CAUGHT: equivalent in practice (differs only at |n_h| exactly 0.3, which a float32 normal cannot hit; the 0.25 and 0.35 tests bracket the constant) |
| M02 | touch (fraction >= 1.0) treated as a block | ok | test_clear_cast_with_rest_hit_at_to_moves_the_full_motion | caught |
| M03 | push-out drops the + wall_skin term | ok | test_vertical_wall_0_3_inside_is_clear_within_two_ticks | caught |
| M04 | push-out budget reset per sweep (push_left refilled) | ok | run 1: none; after adding test_two_push_outs_in_one_tick_share_one_budget: test_two_push_outs_in_one_tick_share_one_budget | caught (second run) |
| M05 | push-out divides by 1 instead of n . n_h | ok | test_sloped_wall_45_degrees_0_3_inside_is_clear_within_two_ticks | caught |
| M06 | resting threshold depth <= 0 instead of <= wall_skin | ok | test_depth_just_below_the_skin_is_resting_and_just_above_is_pushed_out | caught |
| M07 | guard checked before resting (owner decision reversed) | ok | test_flush_wall_top_is_resting_not_a_guard_event | caught |
| M08a | WALL_NORMAL_MIN 0.2 | ok | test_face_with_horizontal_normal_0_25_is_a_wall_top_guard | caught |
| M08b | WALL_NORMAL_MIN 0.4 | ok | test_face_with_horizontal_normal_0_35_is_pushed_out | caught |
| M09 | blocked !usable branch removed | ok | test_blocked_on_a_floor_like_face_is_counted_and_stops_the_kart | caught |
| M10 | velocity into-wall removal deleted | ok | test_clear_cast_with_rest_hit_at_to_moves_the_full_motion | caught |
| M11 | collision stamp removed around sweep_walls | ok | test_collision_calls_equal_ground_rays_plus_wall_sweeps | caught |
| M12 | must_sweep = true removed after a push-out | ok | test_inner_corner_clears_in_two_push_out_sweeps | caught |
| M13 | budget stop (wanted > pushed) removed | ok | test_vertical_wall_0_3_inside_is_clear_within_two_ticks | caught |
| M14 | usable inverted | ok | test_collision_time_with_walls_is_positive_and_strictly_below_the_body_stage, test_wedge_reaches_the_cap_and_counts_it | caught |
| M15 | resting nudge removed (item 5 root fix) | ok | test_resting_contact_moving_away_takes_the_full_motion | caught |
| M16 | mover velocity clamp removed (removes the relative amount) | ok | test_mover_moving_into_a_kart_at_rest_does_not_become_kart_velocity | caught |

Sources restored; final rebuild and kart/race suites in restore.*.txt
