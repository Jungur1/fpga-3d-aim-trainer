"""RTL-vs-model check: renders rows of a frame with the real Verilog (via Yosys
CXXRTL + Zig's clang) and compares every pixel and the target projection with
the bit-accurate Python model in golden_model.py.

  python -m pip install yowasp-yosys ziglang      (once)
  python tools/check_sim.py --heading 0 --rows 80
"""
import argparse
import os
import shutil
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, ".."))
BUILD = os.path.join(ROOT, "sim", "build")
EXE = ".exe" if os.name == "nt" else ""
sys.path.insert(0, HERE)
import golden_model as G  # noqa: E402


def find_yosys():
    exe = shutil.which("yowasp-yosys") or shutil.which("yosys")
    if exe:
        return exe
    cand = os.path.join(os.path.dirname(sys.executable), "Scripts", "yowasp-yosys.exe")
    if os.path.exists(cand):
        return cand
    sys.exit("yosys not found: python -m pip install yowasp-yosys")


def cxxrtl_include():
    import yowasp_yosys
    return os.path.join(os.path.dirname(yowasp_yosys.__file__), "share", "include",
                        "backends", "cxxrtl", "runtime")


def run(cmd, cwd):
    r = subprocess.run(cmd, cwd=cwd, capture_output=True, text=True)
    if r.returncode != 0:
        print(r.stdout[-4000:], r.stderr[-4000:])
        sys.exit("failed: " + " ".join(cmd[:3]))
    return r


def build_and_run(top, tb_file, driver, chparams, ncyc, out_name):
    os.makedirs(BUILD, exist_ok=True)
    rtl = sorted("rtl/" + f for f in os.listdir(os.path.join(ROOT, "rtl")) if f.endswith(".v"))
    cc = os.path.join("sim", "build", top + ".cc")
    chp = " ".join(f"-set {k} {v}" for k, v in chparams.items())
    script = (f"read_verilog -DSIM {' '.join(rtl)} {tb_file}; "
              + (f"chparam {chp} {top}; " if chp else "")
              + f"hierarchy -top {top}; proc; flatten; opt -fast; write_cxxrtl -O3 {cc}")
    print(f"[{top}] yosys -> CXXRTL ...", flush=True)
    run([find_yosys(), "-q", "-p", script], ROOT)
    exe = os.path.join(BUILD, top + EXE)
    print(f"[{top}] compiling with zig c++ ...", flush=True)
    run([sys.executable, "-m", "ziglang", "c++", "-O2", "-std=c++17", "-w",
         "-I", cxxrtl_include(), "-I", BUILD,
         os.path.join(ROOT, "sim", driver), "-o", exe], ROOT)
    out = os.path.join(BUILD, out_name)
    print(f"[{top}] simulating {ncyc} cycles ...", flush=True)
    run([exe, str(ncyc), out], ROOT)
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--heading", type=int, default=0)
    ap.add_argument("--hor", type=int, default=0)
    ap.add_argument("--y0", type=int, default=200)
    ap.add_argument("--rows", type=int, default=80)
    args = ap.parse_args()
    hd = args.heading & 4095
    hor = args.hor

    out = build_and_run("tb_frame", "sim/tb_frame.v", "main_frame.cpp",
                        {"HD": hd, "HOR": hor & 1023, "Y0": args.y0, "NROWS": args.rows},
                        100000 + 800 * args.rows + 50, f"pixels_{hd}_{hor}.txt")

    targets = [(1, hd + 120, 3584, 512), (1, hd - 200, 5120, 380), (1, hd + 30, 6144, 700)]
    sprites = [G.project_target(*t, hd, hor, 256) for t in targets]
    cols = [G.raycast_column(x, hd) for x in range(800)]

    pixels, meta = {}, {}
    with open(out) as f:
        for line in f:
            p = line.split()
            if p[0].isalpha():
                meta[p[0]] = int(p[1])
            else:
                x, y, r, g, b = map(int, p)
                pixels.setdefault((x, y), (r, g, b))

    def s16(v):
        return v - 65536 if v & 0x8000 else v

    ok = True
    vis = sum(s["vis"] << i for i, s in enumerate(sprites))
    rcx = [s16((meta["CX"] >> (16 * i)) & 0xFFFF) for i in range(3)]
    rcy = [s16((meta["CY"] >> (16 * i)) & 0xFFFF) for i in range(3)]
    pcx = [s["cx"] for s in sprites]
    pcy = [s["cy"] for s in sprites]
    print(f"targets  RTL vis={meta['VIS']:03b} cx={rcx} cy={rcy}")
    print(f"targets  PY  vis={vis:03b} cx={pcx} cy={pcy}")
    if meta["VIS"] != vis or [c for c, s in zip(rcx, sprites) if s["vis"]] != [c for c, s in zip(pcx, sprites) if s["vis"]]:
        ok = False
    print(f"centre column height RTL {meta['CH']}  PY {cols[400][0]}")
    ok &= meta["CH"] == cols[400][0]

    bad = 0
    for (x, y), got in sorted(pixels.items()):
        exp = G.pixel_colour(x, y, cols[x], sprites, hor)
        if got != exp:
            bad += 1
            if bad <= 10:
                print("  mismatch", (x, y), "rtl", got, "py", exp)
    print(f"pixels compared: {len(pixels)} (expected {800 * args.rows}), mismatches: {bad}")
    ok &= bad == 0 and len(pixels) == 800 * args.rows
    print("RESULT:", "PASS" if ok else "FAIL")
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
