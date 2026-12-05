import sys, subprocess, re, os
d, GB = sys.argv[1], sys.argv[2]
src = open("tools/core_greps.sh", encoding="utf-8", newline="").read()
A = src.index("# Story 024 (Kart Physics AC-27"); B = src.index("# Story 037 (ADR-0005")
pre, blk, post = src[:A], src[A:B], src[B:]
mini = open(d + "/mini.sh", encoding="utf-8").read()
def R(old, new, count=1):
    def f(b):
        assert b.count(old) >= count, ("anchor", old[:60], b.count(old))
        if count == 0: return b.replace(old, new)
        i = -1
        for _ in range(count): i = b.index(old, i + 1)
        return b[:i] + new + b[i + len(old):]
    return f
def ALL(old, new):
    def f(b):
        assert old in b, ("anchor", old[:60]); return b.replace(old, new)
    return f
def drop_scan(prefix, n):
    def f(b):
        L = b.split("\n"); i = [k for k, l in enumerate(L) if l.startswith(prefix)][0]; return "\n".join(L[:i] + L[i + n:])
    return f
def set_var(name, val):
    def f(b):
        L = b.split("\n"); i = [k for k, l in enumerate(L) if l.startswith(name + "=")][0]; L[i] = name + "=" + val; return "\n".join(L)
    return f
axis_lit = r"|Vector3[[:space:]]*\([[:space:]]*\+?0(\.0*)?[fF]?[[:space:]]*,[[:space:]]*-?[[:space:]]*1(\.0*)?[fF]?[[:space:]]*,[[:space:]]*\+?0(\.0*)?[fF]?[[:space:]]*\)'"
gd_rand = r"'(^|[^A-Za-z0-9_])(randf|randi|randomize|rand_from_seed|pick_random)|\.shuffle[[:space:]]*\(|RandomNumberGenerator'"
cpp_rand = r"'(^|[^A-Za-z0-9_])(randf|randi|randf_range|randi_range|rand|srand|rand_from_seed|randomize|pick_random)[[:space:]]*\(|Math::random|#include[[:space:]]*<random>|RandomNumberGenerator|\.shuffle[[:space:]]*\('"
lit = r'if (tok != "0" && tok != "1" && tok != "0.0" && tok != "1.0") print FILENAME ":" FNR ": literal "'
M = [
 ("G1_path_rule_removed", drop_scan('kart_scan "no src/legacy', 3), "greps_kart_legacy_cpp, _networking_gd, _gameplay_cpp, _relative_path_*"),
 ("G2_cpp_axis_literal_form_dropped", R(axis_lit, "'"), "greps_kart_down_cpp, greps_kart_up_literal_cpp"),
 ("G3_delta_time_call_dropped", ALL("|get_(physics_)?process_delta_time'", "'"), "(expected EQUIVALENT: _delta in the name already matches the p?_?delta form)"),
 ("G4a_cpp_literal_check_off", R(lit, 'if (0) print FILENAME ":" FNR ": literal "', 1), "greps_kart_literal_cpp, greps_kart_literal_exp_cpp"),
 ("G4b_gd_literal_check_off", R(lit, 'if (0) print FILENAME ":" FNR ": literal "', 2), "greps_kart_literal_gd"),
 ("G5_region_cover_check_off", R('if [ "$cover" != "1 1" ]; then', 'if false; then'), "greps_kart_step_intent_outside"),
 ("G6_missing_dir_check_off", R('if [ ! -d "$kart_native" ] || [ ! -d "$kart_gd" ]; then', 'if false; then'), "greps_kart_missing_dir_fails"),
 ("G7_region_dictionary_check_off", R(r'if (line ~ /(^|[^A-Za-z0-9_])Dictionary([^A-Za-z0-9_]|$)/) print', 'if (0) print'), "greps_kart_dict_region_cpp"),
 ("G8_cpp_rand_forms_dropped", R(cpp_rand, "'Math::random'"), "greps_kart_rand_cpp, greps_kart_rand_include"),
 ("G9_geometry_skip_too_broad", R(r'gsub(/\[[0-9]+\]/, "[]", line)', r'gsub(/[0-9.]+/, "0", line)'), "greps_kart_literal_cpp, greps_kart_literal_exp_cpp"),
 ("G10_relative_path_dropped", ALL("|(\\.\\./|/)(legacy|gameplay|networking)/'", "'"), "greps_kart_relative_path_cpp, greps_kart_relative_path_gd"),
 ("G11_gd_up_dropped", R(r"'Vector3\.(DOWN|UP)([^A-Za-z0-9_]|$)'", r"'Vector3\.DOWN([^A-Za-z0-9_]|$)'"), "greps_kart_up_gd"),
 ("G12_cpp_up_static_dropped", R(r"'Vector3(\.|::)(DOWN|UP)", r"'Vector3(\.|::)(DOWN)"), "greps_kart_up_cpp"),
 ("G13_cpp_up_literal_sign_required", R(r",[[:space:]]*-?[[:space:]]*1(\.0*)?", r",[[:space:]]*-[[:space:]]*1(\.0*)?"), "greps_kart_up_literal_cpp"),
 ("G14_axis_allowlist_too_broad", set_var("KART_AXIS_ALLOW", r"'Vector3\(0, 1, 0\)'"), "greps_kart_up_literal_cpp"),
 ("G15_axis_allowlist_emptied", set_var("KART_AXIS_ALLOW", "''"), "greps_kart_axis_allowlisted_pass"),
 ("G16_gd_randf_dropped", R(gd_rand, gd_rand.replace("(randf|randi|", "(randi|")), "greps_kart_randf_gd"),
 ("G17_gd_randomize_dropped", R(gd_rand, gd_rand.replace("|randomize|", "|")), "greps_kart_randomize_gd"),
 ("G18_gd_rand_from_seed_dropped", R(gd_rand, gd_rand.replace("|rand_from_seed|", "|")), "greps_kart_rand_from_seed_gd"),
 ("G19_gd_pick_random_dropped", R(gd_rand, gd_rand.replace("|pick_random)", ")")), "greps_kart_pick_random_gd"),
 ("G20_gd_shuffle_dropped", R(gd_rand, gd_rand.replace(r"|\.shuffle[[:space:]]*\(", "")), "greps_kart_shuffle_gd"),
 ("G21_gd_rng_dropped", R(gd_rand, gd_rand.replace("|RandomNumberGenerator'", "'")), "greps_kart_rng_gd"),
 ("G22_delta_prefix_form_reverted", ALL("'(^|[^A-Za-z0-9])p?_?delta", "'(^|[^A-Za-z0-9_])delta"), "greps_kart_p_delta_cpp"),
 ("G23_delta_allow_too_broad", set_var("KART_DELTA_ALLOW", "'delta'"), "greps_kart_delta_cpp, _p_delta_cpp, _delta_time_name_cpp, _star_deref_cpp"),
 ("G24_gd_closest_dropped", R(r"'(^|[^A-Za-z0-9_])Dictionary[[:space:]]*\(|get_closest_points_between_segments'", r"'(^|[^A-Za-z0-9_])Dictionary[[:space:]]*\('"), "greps_kart_closest_gd"),
 ("G25_block_comment_drops_rest_of_line", R('if (cpp && d == "/*") { inblk = 1; i += 2; continue }', 'if (cpp && d == "/*") break'), "greps_kart_block_comment_then_code_cpp, greps_kart_block_comment_only_pass"),
 ("G26_strings_not_tracked", R('if (c == "\\"" || c == "\\047") { instr = 1; q = c }', 'if (0) { instr = 1; q = c }'), "greps_kart_gameplay_cpp (the // in res:// would end the line)"),
 ("G27_star_lines_dropped", R('{ code = strip($0, ENVIRON["KS_CPP"] + 0);', '/^[[:space:]]*\\*/ { next } { code = strip($0, ENVIRON["KS_CPP"] + 0);'), "greps_kart_star_deref_cpp"),
 ("G28_inblk_not_reset_per_file", R("\t\tFNR == 1 { inblk = 0 }\n\t\t{ code = strip($0, ENVIRON", "\t\t{ code = strip($0, ENVIRON"), "(expected SURVIVOR unless a plant leaves a block comment open at file end)"),
 ("G29_constexpr_listed_check_off", R('name !~ ENVIRON["KS_LISTED"]', '0'), "greps_kart_unlisted_constexpr"),
 ("G30_constexpr_list_matches_all", R('KS_LISTED="^(${listed:-NONE_LISTED})$"', 'KS_LISTED="."'), "greps_kart_unlisted_constexpr"),
 ("G31_missing_allowlist_check_off", R('if [ ! -f "$KART_CONSTS" ]; then', 'if false; then'), "greps_kart_missing_allowlist_fails"),
 ("G32_outside_rule_off", R('if (m !~ ENVIRON["KS_ALLOW"]) print', 'if (0) print'), "greps_kart_method_outside_region"),
 ("G33_outside_allow_too_broad", set_var("KART_OUTSIDE_ALLOW", "'.'"), "greps_kart_method_outside_region"),
 ("G34_outside_allow_accessor_dropped", lambda b: R("validate_[a-z_]+|get_[a-z_]+|", "validate_[a-z_]+|")(b), "greps_kart_accessor_outside_region_pass"),
]
env = dict(os.environ); env["KART_CONSTS_FILE"] = os.path.abspath("tools/core_greps_kart_consts.txt").replace("\\", "/")
summ = open(d + "/summary.txt", "w", encoding="utf-8")
out = subprocess.run([GB, d + "/mini.sh"], capture_output=True, text=True, env=env).stdout
open(d + "/baseline_out.txt", "w", encoding="utf-8").write(out)
summ.write("BASELINE kart cases FAIL=%d PASS=%d\n" % (len(re.findall(r"^FAIL native_negative greps_kart", out, re.M)), len(re.findall(r"^PASS native_negative greps_kart", out, re.M))))
for mid, f, killer in M:
    try: mb = f(blk)
    except AssertionError as e:
        summ.write("%s NOT_APPLIED %s\n" % (mid, e)); continue
    if mb == blk: summ.write("%s NOT_APPLIED (no change)\n" % mid); continue
    mp = d + "/" + mid + ".sh"
    open(mp, "w", encoding="utf-8", newline="").write(pre + mb + post)
    hp = d + "/" + mid + "_harness.sh"
    open(hp, "w", encoding="utf-8", newline="").write(mini.replace("bash tools/core_greps.sh", "bash '" + mp + "'"))
    out = subprocess.run([GB, hp], capture_output=True, text=True, env=env).stdout
    open(d + "/" + mid + "_out.txt", "w", encoding="utf-8").write(out)
    failed = re.findall(r"^FAIL native_negative (greps_kart_\w+)", out, re.M)
    summ.write("%s %s intended=%s failed=%s\n" % (mid, "KILLED" if failed else "SURVIVED", killer, ",".join(failed))); summ.flush()
summ.close()
print(open(d + "/summary.txt").read())
