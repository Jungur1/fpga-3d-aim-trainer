"""Yosys 7-Series synthesis gate: runs `synth_xilinx` on the whole design and
fails if any latch is inferred or any latch primitive ends up in the netlist.
Prints the resource summary (LUT / FF / DSP48E1 / RAMB / MMCM).

  python -m pip install yowasp-yosys
  python tools/check_synth.py
"""
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import check_sim as C  # noqa: E402  (reuses find_yosys)

LATCH_CELLS = re.compile(r"^(LDCE|LDPE|LDC|LDP|\$_?D?LATCH\w*|\$dlatch\w*|\$_DLATCHSR\w*)$", re.I)


def main():
    rtl = sorted("rtl/" + f for f in os.listdir(os.path.join(C.ROOT, "rtl")) if f.endswith(".v"))
    os.makedirs(C.BUILD, exist_ok=True)
    log_rel, stat_rel = "sim/build/synth.log", "sim/build/synth_stat.txt"  # relative: yowasp sandbox
    log, stat = os.path.join(C.ROOT, log_rel), os.path.join(C.ROOT, stat_rel)
    script = (f"read_verilog {' '.join(rtl)}; synth_xilinx -family xc7 -top aim_top -flatten; "
              f"tee -o {stat_rel} stat")
    print("[synth] yosys synth_xilinx ...", flush=True)
    r = subprocess.run([C.find_yosys(), "-q", "-l", log_rel, "-p", script], cwd=C.ROOT,
                       capture_output=True, text=True)
    if r.returncode != 0:
        print(r.stdout[-4000:], r.stderr[-4000:])
        sys.exit("yosys failed")

    inferred = [l for l in open(log, errors="replace") if re.search(r"\bLatch inferred\b", l)]
    cells = {}
    for l in open(stat, errors="replace"):
        m = re.match(r"^\s+(\d+)\s+(\S+)\s*$", l)
        if m:
            cells[m.group(2)] = cells.get(m.group(2), 0) + int(m.group(1))
    latches = sum(n for c, n in cells.items() if LATCH_CELLS.match(c))
    luts = sum(n for c, n in cells.items() if re.fullmatch(r"LUT[1-6]", c))
    ffs = sum(n for c, n in cells.items() if re.fullmatch(r"FD[CPRS]E?", c))
    print(f"LUT={luts}  FF={ffs}  DSP48E1={cells.get('DSP48E1', 0)}  "
          f"RAMB36E1={cells.get('RAMB36E1', 0)}  RAMB18E1={cells.get('RAMB18E1', 0)}  "
          f"MMCM={cells.get('MMCME2_BASE', 0) + cells.get('MMCME2_ADV', 0)}  "
          f"latch cells={latches}  'Latch inferred' warnings={len(inferred)}")
    ok = latches == 0 and not inferred and luts > 0
    print("RESULT:", "PASS (0 latches)" if ok else "FAIL")
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
