# TD-055 follow-up: secret_passage progress on Castle (investigation only; nothing changed)

Evidence: probe2_output.txt (td055b_probe_test.gd.txt, temporary test, removed after the run; HEAD c8e7ffe9, slot 0 on the
secret_passage scripted line, same setup as castle_laps_respawn_test.gd `_branch_run`). Tuning: progress_rate_cap 1.95,
progress_slack 0.03 (assets/data/core/course_tuning.tres).

## Geometry (probe2 header)
- Fork gate 130 (s 698.325, half-width 5.23 m), next [131, 245]; merge 147 (s 795.809). Lanes: lane 0 = (130,0),(131,0)..(146,0);
  lane 1 = (130,1),(245,0)..(252,0).
- Main gates 131-133 are 27 m wide (half 13.5). Gate 245 (s 707.733) is 2.8 m wide (half 1.414) with fwd (0.73, 0, -0.69),
  about 75 deg off main's fwd (-0.45, 0, -0.89). Gate 246 (s 716.992) 7.3 m wide, same heading as 245.

## Expected vs actual
- Raw s (CourseProgress.get_s) in branch sectors is exactly the ADR value: sector 247 at t~0 reads 726.56 (gate_s 726.253);
  sector 252 reads 784.4..794.1 (gate_s 783.607..merge 795.809). Native sector_s (native/src/course/course_tables.cpp:672) and
  pack_native (src/core/course/course_data.gd:297, gate_s packed unchanged; branch gate_s = s_main, course_builder.gd
  _place_gates) agree with ADR-0004 section 3 "gate_s ... On a branch it is s_main at the gate".
- The 13-18 m gap reported by probe 1 is the SMOOTHED distance (progress_distance) vs gate_s, not raw s. Measured lag raw - distance:
  21.36 m at tick 2124, peak 23.77 m at tick 2190 (sector 248), 14.3 m at the merge (tick 2310), 0 again by tick 2360 (gate 151).

## Root cause, tick by tick
1. Tick 2046: crossing fork gate 130, (130,0) and (130,1) both have outside 0; step 2 tie goes to the lowest link
   (course_tables.cpp:756 `beats`; ADR section 4 step 2 "Ties go to the lowest link index"), so the cursor takes main (130,0).
2. Ticks 2071-2121: cursor in main sector (131,0) with outside 0.000 every tick: the passage mouth lies inside main's 27 m corridor.
   Meanwhile the kart is laterally outside the 2.8 m sector (245,0) (outside 2.25 -> 0.03) and past gate 246's plane from tick ~2100.
   Step 2b's trigger needs C's outside > 0 (course_tables.cpp:1008 `!(r_e.outside > 0.0)` returns; ADR step 2b "Trigger: ... C's
   outside is > 0"), so no re-assignment. Raw s stalls at 703.3-704.2 and drifts back 0.9 m (the passage turns ~75 deg right,
   so the kart moves slightly backwards along main).
3. Tick 2122: the kart is behind gate 131's plane; step_backward to (130,0) (outside 0). Tick 2124: (130,0) outside 0.107 > 0,
   step 2b fires (course_tables.cpp:1006 lane_reassign). Candidates must be inside their span (0 <= t <= 1): (130,1) and (245,0)
   are past their end planes, (246,0) has t 0.875, outside 0 -> cursor to 246. Gate 245 is never the cursor and never crossed:
   step 2b crosses and credits nothing (ADR "No gate is crossed and nothing is credited"). 245 is not a key gate, so no lap effect.
4. Raw jumps 703.32 -> 725.10 (+21.8 m) in that tick; step 5 smooths it (ADR "distance is smoothed by step 5 as usual (not a snap)"),
   allow = 1.95 x 0.2 + 0.03 = 0.42 m/tick at the 12 m/s cap. Inside the passage raw s advances faster than 1.95 x moved in places
   (sector 248: 16.4 m of s over 6.0 m driven, 2.7x), so the lag grows to 23.8 m before it closes on main after the merge.

## Verdict
- Not a defect against ADR-0004: every step above is the ADR's rule (step 2 tie, step 2b trigger and "nothing credited", step 5
  "not a snap", section 3 gate_s). 245 is skipped because the scripted line enters the mouth while main's wide corridor still
  holds it, and step 2b only fires once the kart is already past gate 246's plane. It is not a link-order issue (130 -> [131, 245]
  -> 246 is intact) and not a pack_native issue.
- Consequences worth a design look (decide nothing here): (a) a kart taking the secret passage reads up to 23.8 m behind its raw
  position for ~3.9 s (ticks 2124-2360), which biases ranking against karts on main; (b) the distance drifts back 0.9 m while
  driving forward (back_run stays < wrong_way_distance 10); (c) the DIST_JUMP comment in castle_laps_respawn_test.gd ("at most
  about 1.85 m of main s to a metre") holds on average but not per sector (2.7x in sector 248).
- What a fix would touch, by option: data (Castle .blend gates at the mouth: narrower main gates 131-132 or a wider/re-angled 245,
  cf. TD-040; ADR section 4 rejected narrowing fork gates as fragile); an ADR-0004 proposal changing step 2b's trigger or allowing
  a bounded snap on re-assignment (native/src/course/course_tables.cpp lane_reassign/step_progress ~1006-1097; mutant C8 shows a
  plain snap makes 21.8 m one-tick jumps); or tuning progress_rate_cap (assets/data/core/course_tuning.tres; affects every track).
