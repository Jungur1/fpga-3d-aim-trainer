"""End-to-end game simulation of aim_top (FLICK mode) with CXXRTL.

The C++ driver (sim/main_game.cpp) plays like a person: finds the red target
in the TFT output, aims with the emulated keypad, fires with SW_B, then reads
back the Text LCD, 7-segment and UART log.  Screenshots: sim/build/*.png

  python tools/check_game.py
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import check_sim as C  # noqa: E402


def main():
    os.makedirs(C.BUILD, exist_ok=True)
    rtl = sorted("rtl/" + f for f in os.listdir(os.path.join(C.ROOT, "rtl")) if f.endswith(".v"))
    cc = os.path.join("sim", "build", "aim_top.cc")
    print("[aim_top] yosys -> CXXRTL ...", flush=True)
    C.run([C.find_yosys(), "-q", "-p",
           f"read_verilog -DSIM {' '.join(rtl)}; hierarchy -top aim_top; proc; flatten; "
           f"opt -fast; write_cxxrtl -O3 {cc}"], C.ROOT)
    exe = os.path.join(C.BUILD, "aim_top" + C.EXE)
    print("[aim_top] compiling with zig c++ ...", flush=True)
    C.run([sys.executable, "-m", "ziglang", "c++", "-O2", "-std=c++17", "-w",
           "-I", C.cxxrtl_include(), "-I", C.BUILD,
           os.path.join(C.ROOT, "sim", "main_game.cpp"), "-o", exe], C.ROOT)
    print("[aim_top] playing ...", flush=True)
    r = C.run([exe, C.BUILD], C.ROOT)
    print(r.stdout)
    try:
        from PIL import Image
        for name in ("shot_title", "shot_play"):
            p = os.path.join(C.BUILD, name + ".ppm")
            if os.path.exists(p):
                Image.open(p).save(os.path.join(C.BUILD, name + ".png"))
                print("screenshot:", os.path.normpath(os.path.join(C.BUILD, name + ".png")))
    except ImportError:
        pass


if __name__ == "__main__":
    main()
