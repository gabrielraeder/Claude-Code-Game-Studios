import sys
# usage: mutate.py FILE MUTANT_ID  (exact one-occurrence replacement)
M = {
 "M1_prog_lap_not_written": ("native/src/race/race_sim.cpp", "st.prog[rl::PROG_LAP] = (double)p->get_lap();", "(void)p;"),
 "M2_rank_reversed": ("native/src/race/race_sim.cpp", "slots[(size_t)order[r]].prog[rl::PROG_RANK] = (double)r;", "slots[(size_t)order[r]].prog[rl::PROG_RANK] = (double)(slot_count_ - 1 - r);"),
 "M3a_rank_skipped_on_tick_0": ("native/src/race/race_sim.cpp", "\trl::rank_karts(keys, slot_count_, order);\n", "\tif (current_tick == 0) {\n\t\treturn;\n\t}\n\trl::rank_karts(keys, slot_count_, order);\n"),
 "M3b_rank_skipped_on_odd_ticks": ("native/src/race/race_sim.cpp", "\trl::rank_karts(keys, slot_count_, order);\n", "\tif (current_tick % 2 == 1) {\n\t\treturn;\n\t}\n\trl::rank_karts(keys, slot_count_, order);\n"),
 "M4a_mirror_gates_not_reflected": ("src/core/course/course_data.gd", "\tout.gate_xform = mirror_poses(gate_xform)\n", "\tout.gate_xform = gate_xform.duplicate()\n"),
 "M4b_mirror_writes_the_cached_course": ("src/core/course/course_data.gd", "\tout.cannon_target_pose = mirror_poses(cannon_target_pose)\n\treturn out\n", "\tout.cannon_target_pose = mirror_poses(cannon_target_pose)\n\tgate_xform = out.gate_xform\n\treturn out\n"),
 "M5_over_12_refusal_removed": ("native/src/race/race_sim.cpp", "if ((int64_t)p_packed.get(\"slot_count\", 0) > rl::MAX_RANKED) {", "if (false) {"),
}
mid = sys.argv[1]
f, a, b = M[mid]
s = open(f, encoding="utf-8", newline="").read()
if s.count(a) == 0 and "\r\n" in s:
    a, b = a.replace("\n", "\r\n"), b.replace("\n", "\r\n")
assert s.count(a) == 1, (mid, s.count(a))
open(f, "w", encoding="utf-8", newline="").write(s.replace(a, b))
print("applied", mid, "to", f)
