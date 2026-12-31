# full_compile.py -- full Quartus flow (map/fit/asm/sta) for applesnake_top.
# Usage: python tools/full_compile.py
# Runs each tool with stdout/stderr redirected to a log file (avoids pipe
# deadlocks / early-kill when the output is filtered).
import subprocess, sys, os, re, shutil

QUARTUS_BIN = os.environ.get("QUARTUS_BIN", "")
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PROJ = os.path.join(ROOT, "quartus")
NAME = "applesnake_top"

def run(tool, args):
    exe = os.path.join(QUARTUS_BIN, tool) if QUARTUS_BIN else (shutil.which(tool) or tool)
    cmd = [exe] + args
    print(">>>", " ".join(cmd), flush=True)
    log = os.path.join(PROJ, tool + ".log")
    with open(log, "w", encoding="utf-8", errors="replace") as fh:
        r = subprocess.run(cmd, cwd=PROJ, stdout=fh, stderr=subprocess.STDOUT)
    out = open(log, encoding="utf-8", errors="replace").read()
    return r.returncode, out

steps = [
    ("quartus_map",  ["--read_settings_files=on", "--write_settings_files=off", NAME]),
    ("quartus_fit",  ["--read_settings_files=on", "--write_settings_files=off", NAME]),
    ("quartus_asm",  ["--read_settings_files=on", "--write_settings_files=off", NAME]),
    ("quartus_sta",  [NAME]),   # 9.0 的 quartus_sta 不接受 settings-file 参数
]

ok = True
for tool, args in steps:
    rc, out = run(tool, args)
    errs = [l for l in out.splitlines()
            if l.strip().startswith("Error")]
    print("%s rc=%d errors=%d" % (tool, rc, len(errs)))
    for e in errs[:12]:
        print("   ", e)
    if rc != 0:
        ok = False
        break

# resource summary
rpt = os.path.join(PROJ, "output_files", NAME + ".fit.rpt")
if os.path.isfile(rpt):
    txt = open(rpt, encoding="utf-8", errors="replace").read()
    for line in txt.splitlines():
        s = line.strip()
        if "Total logic elements" in s or "Total registers" in s or \
           "Total pins" in s or "Total memory bits" in s:
            if s.startswith(";"):
                print("RES:", s[:140])

sta = os.path.join(PROJ, "output_files", NAME + ".sta.summary")
if os.path.isfile(sta):
    txt = open(sta, encoding="utf-8", errors="replace").read()
    print("STA:\n" + txt[:1200])

sof = os.path.join(PROJ, "output_files", NAME + ".sof")
print("SOF exists:", os.path.isfile(sof))
print("FULL COMPILE:", "OK" if ok else "FAILED")
sys.exit(0 if ok else 3)
