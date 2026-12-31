# qmap_check.py -- Quartus analysis_and_elaboration gate
# Usage: python tools/qmap_check.py <modulename>   (file rtl/<modulename>.v must exist)
# Gates: exit 0 = elaborate clean; exit 2 = file missing; exit 3 = compile fails.
import subprocess, sys, os, glob, shutil

QUARTUS_BIN = os.environ.get("QUARTUS_BIN", "")
WORK = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))  # snake_fpga root
BUILD = os.path.join(WORK, "build")
TOP = sys.argv[1] if len(sys.argv) > 1 else ""
SRC = os.path.join(WORK, "rtl", TOP + ".v")

if not TOP or not os.path.isfile(SRC):
    print("ERROR: rtl/%s.v not found" % TOP)
    sys.exit(2)

os.makedirs(BUILD, exist_ok=True)
proj = os.path.join(BUILD, "chk_" + TOP)
os.makedirs(proj, exist_ok=True)
qsf = os.path.join(proj, "chk_%s.qsf" % TOP)
rtl_dir = os.path.join(WORK, "rtl")
with open(qsf, "w") as f:
    f.write("set_global_assignment -name FAMILY \"Cyclone III\"\n")
    f.write("set_global_assignment -name DEVICE EP3C55F484I7\n")
    for v in sorted(glob.glob(os.path.join(rtl_dir, "*.v"))):
        f.write("set_global_assignment -name VERILOG_FILE %s\n" % v.replace("\\", "/"))
    f.write("set_global_assignment -name TOP_LEVEL_ENTITY %s\n" % TOP)

qmap = os.path.join(QUARTUS_BIN, "quartus_map") if QUARTUS_BIN else (shutil.which("quartus_map") or "quartus_map")
cmd = [qmap, "--analysis_and_elaboration",
       "--read_settings_files=on", "--write_settings_files=off",
       "chk_" + TOP]
print(" ".join(cmd))
r = subprocess.run(cmd, cwd=proj, capture_output=True, text=True,
                   encoding="gbk", errors="replace")
out = (r.stdout or "") + (r.stderr or "")
open(os.path.join(proj, "run.log"), "w", encoding="utf-8").write(out)

for line in out.splitlines():
    ls = line.strip()
    if ls.startswith("Error") or ls.startswith("Critical Warning"):
        print(line)
print("---- tail ----")
print("\n".join(out.splitlines()[-5:]))
print("quartus_map exit=%d" % r.returncode)
sys.exit(0 if r.returncode == 0 else 3)
