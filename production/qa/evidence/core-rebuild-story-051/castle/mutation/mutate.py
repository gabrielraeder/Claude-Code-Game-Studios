# Story 051 Castle mutants: python mutate.py <id>  (exact single-site replacements; exit 1 when the site is not unique)
import sys
R = 'c:/writechoice/Claude-Code-Game-Studios/'
M = {
 'C1_key_groups_ignored_at_the_line': ('native/src/course/course_tables.cpp',
   'if (r_st.key_next == (int64_t)p_c.key_groups.size()) {', 'if (true) {'),
 'C2_wrapped_refusal_labelled_as_cheat': ('native/src/race/race_sim.cpp',
   'flags |= st.wrapped_pending ? rl::PROG_FLAG_REFUSED_WRAP : rl::PROG_FLAG_CROSSING_REFUSED;', 'flags |= rl::PROG_FLAG_CROSSING_REFUSED;'),
 'C3_mirror_writes_the_cached_poses': ('src/core/course/course_data.gd',
   '\tvar out: Array[Transform3D] = []\r\n\tfor t in poses:\r\n\t\tout.append(mirror_pose(t))\r\n\treturn out',
   '\tfor i in poses.size():\r\n\t\tposes[i] = mirror_pose(poses[i])\r\n\treturn poses'),
 'C4_rank_written_as_order': ('native/src/race/race_sim.cpp',
   'slots[(size_t)order[r]].prog[rl::PROG_RANK] = (double)r;', 'slots[(size_t)r].prog[rl::PROG_RANK] = (double)order[r];'),
}
f, a, b = M[sys.argv[1]]
s = open(R + f, encoding='utf-8', newline='').read()
if len(sys.argv) > 2:
    print(sys.argv[1], "sites", s.count(a)); sys.exit(0)
if s.count(a) != 1:
    print('site count', s.count(a)); sys.exit(1)
open(R + f, 'w', encoding='utf-8', newline='').write(s.replace(a, b))
print('applied', sys.argv[1], 'to', f)
