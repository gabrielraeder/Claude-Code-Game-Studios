import sys,subprocess,re,os
d,GB=sys.argv[1],sys.argv[2]
env=dict(os.environ); env["KART_CONSTS_FILE"]=os.path.abspath("tools/core_greps_kart_consts.txt").replace("\\","/")
mini=open(d+"/mini.sh",encoding="utf-8").read()
out=subprocess.run([GB,d+"/mini.sh"],capture_output=True,text=True,env=env).stdout
open(d+"/baseline2_out.txt","w",encoding="utf-8").write(out)
res=["BASELINE2 (49 cases) FAIL=%d PASS=%d" % (len(re.findall(r"^FAIL native_negative greps_kart",out,re.M)),len(re.findall(r"^PASS native_negative greps_kart",out,re.M)))]
mp=d+"/G28_inblk_not_reset_per_file.sh"
hp=d+"/G28b_harness.sh"; open(hp,"w",encoding="utf-8",newline="").write(mini.replace("bash tools/core_greps.sh","bash '"+mp+"'"))
out=subprocess.run([GB,hp],capture_output=True,text=True,env=env).stdout
open(d+"/G28b_out.txt","w",encoding="utf-8").write(out)
f=re.findall(r"^FAIL native_negative (greps_kart_\w+)",out,re.M)
res.append("G28_inblk_not_reset_per_file (re-run with greps_kart_unclosed_comment_next_file) %s failed=%s" % ("KILLED" if f else "SURVIVED", ",".join(f)))
open(d+"/summary_g28.txt","w").write("\n".join(res)+"\n"); print("\n".join(res))
