"""Builds the PC virtual board (../../aim_trainer_pc/index.html) from
tools/pc_sim_template.html, embedding the exact ROM tables used by the RTL.

  python tools/build_pc_sim.py
"""
import json
import os

import gen_roms as R

HERE = os.path.dirname(os.path.abspath(__file__))
OUT_DIR = os.path.normpath(os.path.join(HERE, "..", "..", "aim_trainer_pc"))


def main():
    tables = {
        "DD": [R.ddist(i) for i in range(1025)],
        "SQ": [R.sinq(i) for i in range(1025)],
        "AT": [R.atan_ofs(x) for x in range(800)],
        "CO": [R.cos_ofs(x) for x in range(800)],
    }
    with open(os.path.join(HERE, "pc_sim_template.html"), encoding="utf-8") as f:
        html = f.read()
    html = html.replace("/*__TABLES__*/", json.dumps(tables, separators=(",", ":")))
    os.makedirs(OUT_DIR, exist_ok=True)
    out = os.path.join(OUT_DIR, "index.html")
    with open(out, "w", encoding="utf-8", newline="\n") as f:
        f.write(html)
    print("wrote", out)


if __name__ == "__main__":
    main()
