# Story 051 Castle round-2 mutants: python mutate_r2.py <id> [check]  (exact sites; exit 1 when a site is not unique)
# C5: a branch key gate does not credit its key group (the gates off the main chain, link 0 from gate 0, with gate_key 1 get
#     a group no key list has, in the CourseData.pack_native that feeds the native judge; GDScript, no build).
# C5b: the last key group is never credited at the native judge (cross_forward), so every keyed lap is refused (native).
# C6: the branch-to-main distance mapping is offset by 5 m on every branch gate (gate_s of the gates off the main chain).
import sys
R = 'c:/writechoice/Claude-Code-Game-Studios/'
CHAIN = ('\tvar mut_main := {}{n}\tvar mut_g := 0{n}\twhile not mut_main.has(mut_g):{n}\t\tmut_main[mut_g] = true{n}'
         '\t\tmut_g = gate_next[gate_next_start[mut_g]]{n}')
RET = '\treturn {{{n}\t\t"schema_version": NATIVE_SCHEMA_VERSION,{n}\t\t"lap_length": lap_length,'
M = {
 'C5_branch_key_gate_not_credited': ('src/core/course/course_data.gd', [
   (RET, CHAIN + '\tvar mut_group: PackedInt32Array = gate_group.duplicate(){n}\tfor mut_i in mut_group.size():{n}'
         '\t\tif not mut_main.has(mut_i) and gate_key[mut_i] == 1:{n}\t\t\tmut_group[mut_i] = 100000 + mut_i{n}' + RET),
   ('\t\t"gate_group": gate_group.duplicate(),', '\t\t"gate_group": mut_group,')]),
 'C5b_last_key_group_never_credited': ('native/src/course/course_tables.cpp', [
   ('} else if (r_st.key_next < keys && grp == p_c.key_groups[(size_t)r_st.key_next]) {',
    '} else if (r_st.key_next < keys - 1 && grp == p_c.key_groups[(size_t)r_st.key_next]) {')]),
 'C6_branch_s_mapping_offset': ('src/core/course/course_data.gd', [
   (RET, CHAIN + '\tvar mut_s: PackedFloat32Array = gate_s.duplicate(){n}\tfor mut_i in mut_s.size():{n}'
         '\t\tif not mut_main.has(mut_i):{n}\t\t\tmut_s[mut_i] = minf(mut_s[mut_i] + 5.0, lap_length){n}' + RET),
   ('\t\t"gate_s": gate_s.duplicate(),', '\t\t"gate_s": mut_s,')]),
}
f, pairs = M[sys.argv[1]]
s = open(R + f, 'rb').read().decode('utf-8')
for a, b in pairs:
    for n in ('\r\n', '\n'):
        aa = a.replace('{n}', n).replace('{{', '{'); bb = b.replace('{n}', n).replace('{{', '{')
        if s.count(aa) == 1:
            break
    else:
        print('site count 0/2+ for', a[:60]); sys.exit(1)
    if len(sys.argv) > 2:
        print('site ok', a[:60]); continue
    s = s.replace(aa, bb)
if len(sys.argv) <= 2:
    open(R + f, 'wb').write(s.encode('utf-8'))
    print('applied', sys.argv[1], 'to', f)
