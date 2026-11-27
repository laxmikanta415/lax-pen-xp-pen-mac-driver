"""Builds NIB_REPLAY scripts for testing Nib without touching the tablet.

Coordinates are screen points on the main display. They are converted to tablet units with the
same mapping the driver uses (aspect ratio kept, tablet trimmed and centred).
"""
import math


class Replay:
    TAB_W, TAB_H, MAX_P = 50800, 31750, 8191

    def __init__(self, screen_w, screen_h):
        self.w, self.h = screen_w, screen_h
        aspect = screen_w / screen_h
        if self.TAB_W / self.TAB_H > aspect:
            aw = self.TAB_H * aspect
            self.area = ((self.TAB_W - aw) / 2, 0, aw, self.TAB_H)
        else:
            ah = self.TAB_W / aspect
            self.area = (0, (self.TAB_H - ah) / 2, self.TAB_W, ah)
        self.lines = []

    def tablet(self, sx, sy):
        ax, ay, aw, ah = self.area
        return int(ax + sx / (self.w - 1) * aw), int(ay + sy / (self.h - 1) * ah)

    def report(self, sx, sy, pressure=0.0, lower=False, upper=False, tilt=(0, 0)):
        x, y = self.tablet(sx, sy)
        p = int(max(0, min(1, pressure)) * self.MAX_P)
        status = 0xA0 | (1 if p > 0 else 0) | (2 if lower else 0) | (4 if upper else 0)
        b = [0x02, status, x & 255, x >> 8, y & 255, y >> 8, p & 255, p >> 8, tilt[0] & 255, tilt[1] & 255, 0, 0]
        self.lines.append("report " + " ".join(f"{v:02x}" for v in b))
        self.lines.append("wait 4")

    def wait(self, ms):
        self.lines.append(f"wait {ms}")

    def mark(self, name, settle_ms=1500):
        """Prints a mark, then pauses so a screenshot taken at the mark shows this exact state."""
        self.lines.append(f"mark {name}")
        self.wait(settle_ms)

    def hover(self, sx, sy, frames=10):
        for _ in range(frames):
            self.report(sx, sy)

    def leave(self):
        self.lines.append("report 02 c0 00 00 00 00 00 00 00 00 00 00")
        self.wait(30)

    def stroke(self, points, pressure=0.5):
        """points: list of (x, y) or (x, y, pressure). Interpolated to about 1 point per sample."""
        dense = []
        for (a, b) in zip(points, points[1:]):
            pa = a[2] if len(a) > 2 else pressure
            pb = b[2] if len(b) > 2 else pressure
            n = max(1, int(math.hypot(b[0] - a[0], b[1] - a[1]) / 1.5))
            for i in range(n):
                t = i / n
                dense.append((a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, pa + (pb - pa) * t))
        last = points[-1]
        dense.append((last[0], last[1], last[2] if len(last) > 2 else pressure))
        self.hover(dense[0][0], dense[0][1], 4)
        for x, y, p in dense:
            self.report(x, y, p)
        self.hover(dense[-1][0], dense[-1][1], 4)

    def key(self, index, hold_ms=60):
        self.lines.append(f"report 02 f0 {1 << index:02x} 00 00 00 00 00 00 00 00 00")
        self.wait(hold_ms)
        self.lines.append("report 02 f0 00 00 00 00 00 00 00 00 00 00")
        self.wait(150)

    def key_down(self, index):
        self.lines.append(f"report 02 f0 {1 << index:02x} 00 00 00 00 00 00 00 00 00")

    def keys_up(self):
        self.lines.append("report 02 f0 00 00 00 00 00 00 00 00 00 00")

    def handwriting(self, fixture, start_line, left, top, scale=1.0):
        """Replays real recorded handwriting, moved so its top-left lands at (left, top) on screen."""
        samples = []
        with open(fixture) as f:
            for line in f.readlines()[start_line:]:
                parts = line.split()
                if len(parts) < 12 or parts[1] != "VND" or parts[3][0] not in "ac":
                    continue
                b = [int(v, 16) for v in parts[2:]]
                if b[1] == 0xC0:
                    continue
                samples.append((b[2] | b[3] << 8, b[4] | b[5] << 8, (b[6] | b[7] << 8) / self.MAX_P))
        xs = [s[0] for s in samples if s[2] > 0]
        ys = [s[1] for s in samples if s[2] > 0]
        ax, ay, aw, ah = self.area
        pts_per_unit = (self.w - 1) / aw
        for x, y, p in samples:
            sx = left + (x - min(xs)) * pts_per_unit * scale
            sy = top + (y - min(ys)) * pts_per_unit * scale
            self.report(sx, sy, p)

    def save(self, path):
        with open(path, "w") as f:
            f.write("\n".join(self.lines) + "\n")
