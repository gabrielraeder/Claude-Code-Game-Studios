import sys
# usage: mutate.py MUTANT_ID  (exact one-occurrence replacement, CRLF-aware)
F = "native/src/race/race_sim.cpp"
M = {
 "R1_remote_slot_lap_not_written": ("\t\t\tst.prog[rl::PROG_LAP] = (double)p->get_lap();\n\t\t\tst.prog[rl::PROG_DISTANCE] = p->get_distance();\n",
                                    "\t\t\tst.prog[rl::PROG_DISTANCE] = p->get_distance();\n"),
 "R2_lap_key_ignored_in_ranking": ("keys[s].lap = (int64_t)st.prog[rl::PROG_LAP];", "keys[s].lap = 0;"),
 "R3_lap_over_distance_reversed": ("keys[s].lap = (int64_t)st.prog[rl::PROG_LAP];\n\t\tkeys[s].distance = st.prog[rl::PROG_DISTANCE];",
                                   "keys[s].lap = (int64_t)st.prog[rl::PROG_DISTANCE];\n\t\tkeys[s].distance = st.prog[rl::PROG_LAP];"),
 "R4_over_12_message_limit_wrong": ("String::num_int64(rl::MAX_RANKED)", "String::num_int64(rl::MAX_RANKED + 1)"),
}
mid = sys.argv[1]
a, b = M[mid]
s = open(F, encoding="utf-8", newline="").read()
if s.count(a) == 0 and "\r\n" in s:
    a, b = a.replace("\n", "\r\n"), b.replace("\n", "\r\n")
assert s.count(a) == 1, (mid, s.count(a))
open(F, "w", encoding="utf-8", newline="").write(s.replace(a, b))
print("applied", mid, "to", F)
