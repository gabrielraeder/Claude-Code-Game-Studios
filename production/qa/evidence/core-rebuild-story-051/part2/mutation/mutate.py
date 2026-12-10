import sys
# usage: mutate.py MUTANT_ID  (exact one-occurrence replacements)
RS = "native/src/race/race_sim.cpp"; KB = "native/src/kart/kart_body.cpp"
M = {
 "P1a_depth_trigger_on_course": [(RS, "\t\tif (!off) {\n\t\t\tcontinue;\n\t\t}\n", "")],
 "P1b_airtime_one_tick_late": [(RS, "st.air_ticks > fall_air_ticks)", "st.air_ticks > fall_air_ticks + 1)")],
 "P2_frozen_not_zeroed": [(KB, "\tif (frozen) {\n\t\tspeed = 0.0;\n\t\tvelocity = Vector3();\n\t\tknock = Vector3();\n\t\tpending_push = Vector3();\n\t}", "\tif (frozen) {\n\t}"),
                          (KB, "\t\tvelocity = Vector3();\n\t\tknock = Vector3();\n\t\tpending_push = Vector3();\n\t\t// Fall & Respawn F3", "\t\t// Fall & Respawn F3")],
 "P3_teleport_during_fall": [(RS, "\tst.air_ticks = 0;\n\t// F3:", "\tst.air_ticks = 0;\n\tst.teleported_pending = true;\n\t// F3:")],
 "P4_finish_input_not_cleared": [(RS, "\t\t\t\trow = ZERO_DRIVER_ROW;\n", "\t\t\t\t(void)ZERO_DRIVER_ROW;\n")],
 "P5_finish_tick_not_ranked": [(RS, "keys[s].finish_tick = st.finish_tick >= 0 ? st.finish_tick : rl::NOT_FINISHED;", "keys[s].finish_tick = rl::NOT_FINISHED;")],
 "P6_respawned_bit_not_set": [(RS, "\tst.tick_flags |= rl::PROG_FLAG_RESPAWNED;\n", "")],
 "P7_depth_zero_accepted": [(RS, "if (k == \"fall_respawn_depth\" && !(x > 0.0)) {", "if (false) {")],
 "P8_release_carries_one_tick_only": [(KB, "carry_resume && carry_from_t >= 0.0 ?", "false && carry_from_t >= 0.0 ?")],
}
mid = sys.argv[1]
for f, a, b in M[mid]:
    s = open(f, encoding="utf-8", newline="").read()
    assert s.count(a) == 1, (mid, f, s.count(a))
    open(f, "w", encoding="utf-8", newline="").write(s.replace(a, b))
print("applied", mid)
