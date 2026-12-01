"""PC-side shot logger for the aim trainer (DIP8 = on, USB-serial 115200 8N1).

Packet (8 bytes): A5 kind mode ms_hi ms_lo combo hits checksum
  kind: 0 miss, 1 hit, 2 reaction, 3 end

  python -m pip install pyserial matplotlib
  python tools/shot_log.py COM5            # Ctrl+C to stop -> CSV + histogram
"""
import csv
import sys
import time

MODES = ["FLICK", "GRID", "TRACK", "REACT"]
KINDS = ["miss", "hit", "reaction", "end"]


def main():
    if len(sys.argv) < 2:
        sys.exit("usage: python tools/shot_log.py COMx")
    import serial
    port = serial.Serial(sys.argv[1], 115200, timeout=0.1)
    rows, buf = [], bytearray()
    out = time.strftime("shots_%Y%m%d_%H%M%S.csv")
    print("listening on", sys.argv[1], "- Ctrl+C to finish")
    try:
        while True:
            buf += port.read(64)
            while len(buf) >= 8:
                if buf[0] != 0xA5:
                    buf.pop(0)
                    continue
                p = buf[:8]
                if (sum(p[1:7]) & 0xFF) != p[7]:
                    buf.pop(0)
                    continue
                del buf[:8]
                kind, mode, ms = p[1], p[2], (p[3] << 8) | p[4]
                row = dict(t=round(time.time(), 3), kind=KINDS[kind] if kind < 4 else kind,
                           mode=MODES[mode & 3], ms=ms, combo=p[5], hits=p[6])
                rows.append(row)
                print(row)
    except KeyboardInterrupt:
        pass
    if not rows:
        return
    with open(out, "w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0].keys()))
        w.writeheader()
        w.writerows(rows)
    print("saved", out)
    times = [r["ms"] for r in rows if r["kind"] in ("hit", "reaction")]
    if times:
        import matplotlib.pyplot as plt
        plt.hist(times, bins=20)
        plt.xlabel("time to hit (ms)")
        plt.ylabel("count")
        plt.title(f"{len(times)} hits, mean {sum(times) / len(times):.0f} ms")
        plt.savefig(out.replace(".csv", ".png"), dpi=120)
        print("saved", out.replace(".csv", ".png"))


if __name__ == "__main__":
    main()
