"""Bit-accurate Python reference ("golden") model of the aim trainer graphics.

Every integer operation here mirrors the Verilog in ../rtl exactly, so the
RTL can be checked against it:
  * raycast_column()  <-> rtl/raycaster.v
  * project_target()  <-> rtl/sprite_proj.v
  * render_frame()    <-> rtl/render.v  (pixel colours)

Usage:
  python tools/golden_model.py                # renders sim/golden_frame.png
  python tools/golden_model.py --heading 300  # other view direction
"""
import argparse
import os

import gen_roms as R

HERE = os.path.dirname(os.path.abspath(__file__))
SIM = os.path.join(HERE, "..", "sim")

DD = [R.ddist(i) for i in range(1025)]
SQ = [R.sinq(i) for i in range(1025)]
ATAN = [R.atan_ofs(x) for x in range(800)]
COSO = [R.cos_ofs(x) for x in range(800)]

NUM = 568 * 1024          # focal length * 1.0 cell in Q10  -> 581632
PLAYER_X = 8 << 10        # player stands at (8.0, 8.0), Q5.10
PLAYER_Y = 8 << 10


# ---------------------------------------------------------------- arena map
def arena_cell(mx, my):
    """3-bit cell type of the 16x16 arena. 0 = empty. Mirrors rtl/arena_map.v"""
    if mx > 15 or my > 15:
        return 1
    if mx == 0 or mx == 15 or my == 0 or my == 15:
        return 1 + ((mx ^ my) & 1)          # alternating wall panels (1/2)
    if (mx in (2, 13)) and (my in (2, 13)):
        return 3                            # four pillars
    return 0


# ---------------------------------------------------------------- trig
def sin12(a):
    a &= 4095
    q, m = a >> 10, a & 1023
    if q == 0:
        return SQ[m]
    if q == 1:
        return SQ[1024 - m]
    if q == 2:
        return -SQ[m]
    return -SQ[1024 - m]


def cos12(a):
    return sin12(a + 1024)


# ---------------------------------------------------------------- raycaster
def raycast_column(x, hd, px=PLAYER_X, py=PLAYER_Y):
    a = (hd + ATAN[x]) & 4095
    cosv = COSO[x]
    q, m = a >> 10, a & 1023
    mi = 1024 - m
    sxp = q in (0, 3)
    syp = q in (0, 1)
    if (q & 1) == 0:
        dX, dY = DD[m], DD[mi]
    else:
        dX, dY = DD[mi], DD[m]
    fx, fy = px & 1023, py & 1023
    mx, my = (px >> 10) & 31, (py >> 10) & 31
    sideX = (((1024 - fx) if sxp else fx) * dX) >> 10
    sideY = (((1024 - fy) if syp else fy) * dY) >> 10
    steps = 0
    while True:
        if sideX < sideY:
            dist = sideX
            sideX += dX
            mx = (mx + 1) & 31 if sxp else (mx - 1) & 31
            side = 0
        else:
            dist = sideY
            sideY += dY
            my = (my + 1) & 31 if syp else (my - 1) & 31
            side = 1
        steps += 1
        cell = arena_cell(mx, my)
        if cell or steps >= 63:
            typ = cell if cell else 1
            break
    perp = (dist * cosv) >> 12
    if perp == 0:
        perp = 1
    h = min(NUM // perp, 480)
    return h, side, typ


# ---------------------------------------------------------------- sprites
def project_target(act, phi, d, z, hd, hor, rq):
    """Returns dict(vis, cx, cy, r2, ht). Mirrors rtl/sprite_proj.v"""
    out = dict(vis=0, cx=0, cy=0, r2=0, ht=0)
    al = (phi - hd) & 4095
    s, c = sin12(al), cos12(al)
    depth = (d * c) >> 14
    side = (d * s) >> 14
    if not act or depth < 256:
        return out
    k = min(NUM // depth, 2047)
    offx = (side * k) >> 10
    r = (rq * k) >> 10
    offy = ((512 - z) * k) >> 10
    cx = 400 + offx
    cy = 240 + hor + offy
    vis = r > 0 and (cx + r >= 0) and (cx - r < 800)
    out.update(vis=int(vis), cx=cx, cy=cy, r2=r * r, ht=k)
    return out


# ---------------------------------------------------------------- colours
WALL_BASE = {1: (176, 176, 196), 2: (140, 156, 196), 3: (210, 150, 80)}


def pixel_colour(x, y, col, sprites, hor, overlay=0):
    """col = (h, side, typ) of column x. Mirrors rtl/render.v stage 3."""
    ax, ay = abs(x - 400), abs(y - 240)
    if ((ay <= 1 and 4 <= ax <= 12) or (ax <= 1 and 4 <= ay <= 12)):
        return (60, 255, 60)
    if overlay == 1:
        return (150, 20, 20)
    if overlay == 2:
        return (20, 160, 40)
    h, side, typ = col
    best, bht, binner, bcore = -1, -1, False, False
    for t, sp in enumerate(sprites):
        dx, dy = x - sp["cx"], y - sp["cy"]
        if abs(dx) > 1023 or abs(dy) > 1023:
            continue
        d2 = dx * dx + dy * dy
        if sp["vis"] and sp.get("show", 1) and d2 <= sp["r2"] and sp["ht"] > h:
            if sp["ht"] > bht:
                best, bht = t, sp["ht"]
                binner = d2 <= (sp["r2"] >> 2)
                bcore = d2 <= (sp["r2"] >> 4)
    if best >= 0:
        if bcore:
            return (230, 40, 40)
        return (255, 255, 255) if binner else (230, 40, 40)
    hc = 240 + hor
    top = hc - (h >> 1)
    bot = hc + (h >> 1)
    if y < top:
        g = y >> 4
        return (28 + g, 32 + g, 44 + g)
    if y >= bot:
        dyf = y - hc
        s = min(dyf, 255) >> 2
        return (50 + s, 42 + s, 34 + (s >> 1))
    f = min(255, 80 + h)
    if side:
        f = f - (f >> 2)
    br, bg, bb = WALL_BASE.get(typ, (200, 200, 200))
    return ((br * f) >> 8, (bg * f) >> 8, (bb * f) >> 8)


def render_frame(hd, hor, targets, rq=256, overlay=0):
    cols = [raycast_column(x, hd) for x in range(800)]
    sprites = [project_target(*t, hd, hor, rq) for t in targets]
    try:
        from PIL import Image
    except ImportError:
        Image = None
    img = [[pixel_colour(x, y, cols[x], sprites, hor, overlay) for x in range(800)]
           for y in range(480)]
    return cols, sprites, img, Image


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--heading", type=int, default=0)
    ap.add_argument("--hor", type=int, default=0)
    args = ap.parse_args()
    # three example targets: (act, phi, d(Q10), z(Q10))
    targets = [(1, args.heading + 120, 3584, 512),
               (1, args.heading - 200, 5120, 380),
               (1, args.heading + 30, 6144, 700)]
    cols, sprites, img, Image = render_frame(args.heading, args.hor, targets)
    os.makedirs(SIM, exist_ok=True)
    with open(os.path.join(SIM, "golden_cols.txt"), "w") as f:
        for x, (h, side, typ) in enumerate(cols):
            f.write(f"{x} {h} {side} {typ}\n")
    print("center column h =", cols[400][0])
    for t, s in enumerate(sprites):
        print(f"target {t}: {s}")
    if Image:
        im = Image.new("RGB", (800, 480))
        im.putdata([p for row in img for p in row])
        out = os.path.join(SIM, "golden_frame.png")
        im.save(out)
        print("wrote", os.path.normpath(out))


if __name__ == "__main__":
    main()
