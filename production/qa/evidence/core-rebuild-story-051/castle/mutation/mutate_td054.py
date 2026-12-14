# TD-054 native mutants on native/src/course/course_tables.cpp (applied and restored inside one godot.lock hold).
# C7: sector_s reads 5 m lower in every sector whose start gate is off the main chain (link 0 walked from gate 0).
# C8: a lane re-assignment (ADR-0004 v3.5 step 2b) snaps distance to raw instead of smoothing it ("not a snap").
import sys
R = 'c:/writechoice/Claude-Code-Game-Studios/native/src/course/course_tables.cpp'
M = {
 'C7_branch_sector_s_minus_5m': [(
  '\treturn s_a + (s_b - s_a) * p_t;\n}',
  '\tbool mut_main = false;\n\tint64_t mut_g = 0;\n\tfor (int64_t mut_n = 0; mut_n <= p_c.gate_count; ++mut_n) {\n'
  '\t\tif (mut_g == p_gate) {\n\t\t\tmut_main = true;\n\t\t\tbreak;\n\t\t}\n'
  '\t\tmut_g = p_c.next[(size_t)p_c.next_start[(size_t)mut_g]];\n\t\tif (mut_g == 0) {\n\t\t\tbreak;\n\t\t}\n\t}\n'
  '\treturn s_a + (s_b - s_a) * p_t - (mut_main ? 0.0 : 5.0);\n}')],
 'C8_lane_reassign_snaps': [(
  '\t\tif (lane_reassign(p_c, r_st, point, e)) {\n\t\t\theld = !(e.outside <= p_tuning.lost_distance);\n',
  '\t\tif (lane_reassign(p_c, r_st, point, e)) {\n\t\t\theld = !(e.outside <= p_tuning.lost_distance);\n\t\t\tsnap = true;\n')],
}
s = open(R, 'rb').read().decode('utf-8')
for a, b in M[sys.argv[1]]:
    if s.count(a) != 1:
        print('site count', s.count(a), 'for', a[:60]); sys.exit(1)
    if len(sys.argv) > 2:
        print('site ok', a[:60]); continue
    s = s.replace(a, b)
if len(sys.argv) <= 2:
    open(R, 'wb').write(s.encode('utf-8'))
    print('applied', sys.argv[1])
