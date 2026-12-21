"""
Runs every testbench in this folder with Icarus Verilog and prints a summary.

Install Icarus Verilog once (https://bleyer.org/icarus on Windows), then from
the repository root:    python sim/run_all.py
Run one testbench:      python sim/run_all.py tb_rz_uart
"""
import glob
import os
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SIM = os.path.join(ROOT, "sim")
BUILD = os.path.join(SIM, "build")          # .vvp and .vcd files go here
RTL = sorted(glob.glob(os.path.join(ROOT, "rtl", "*", "*.v")))

names = sys.argv[1:] or sorted(
    os.path.splitext(os.path.basename(f))[0] for f in glob.glob(os.path.join(SIM, "tb_*.v")))
os.makedirs(BUILD, exist_ok=True)

results = []
for name in names:
    vvp = os.path.join(BUILD, name + ".vvp")
    build = subprocess.run(["iverilog", "-g2012", "-s", name, "-o", vvp,
                            os.path.join(SIM, name + ".v")] + RTL,
                           capture_output=True, text=True)
    if build.returncode != 0:
        print(build.stderr)
        results.append((name, "BUILD ERROR"))
        continue
    run = subprocess.run(["vvp", "-n", vvp], cwd=BUILD, capture_output=True, text=True)
    lines = [l for l in run.stdout.splitlines() if l.startswith(("PASS", "FAIL"))]
    print(f"{name}: " + (lines[-1] if lines else "no result line"))
    results.append((name, "PASS" if lines and lines[-1].startswith("PASS") else "FAIL"))

passed = sum(r == "PASS" for _, r in results)
print(f"\n{passed} of {len(results)} testbenches passed")
sys.exit(0 if passed == len(results) else 1)
