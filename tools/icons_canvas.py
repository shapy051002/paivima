#!/usr/bin/env python3
"""Tiny vector-on-raster canvas for the minimalist 2D piece icons.

All coordinates are authored in a 300x300 "design space" (origin top-left, y down)
and rasterised at 4x supersampling before being downsampled with Lanczos, which
gives clean anti-aliased flat shapes, strokes and soft glows using only Pillow.
"""
from __future__ import annotations

import math

from PIL import Image, ImageDraw, ImageFilter

SIZE = 300
SS = 4

# --------------------------------------------------------------------------- palette (sRGB 0..255)
INK = (34, 24, 20)
PAL = {
    "brown": {
        "fill": (124, 60, 45),
        "line": (38, 18, 13),
        "detail": (240, 214, 172),
    },
    "marble": {
        "fill": (238, 231, 217),
        "line": (36, 28, 25),
        "detail": (36, 28, 25),
    },
}
GLOW = {
    "temp": {"core": (74, 228, 122), "hi": (214, 255, 228), "halo": (86, 240, 140), "ring": (16, 112, 58)},
    "spat": {"core": (180, 106, 255), "hi": (236, 218, 255), "halo": (192, 142, 255), "ring": (92, 42, 166)},
}


# --------------------------------------------------------------------------- geometry helpers
def _catmull(p0, p1, p2, p3, t):
    t2, t3 = t * t, t * t * t
    return (
        0.5 * ((2 * p1[0]) + (-p0[0] + p2[0]) * t + (2 * p0[0] - 5 * p1[0] + 4 * p2[0] - p3[0]) * t2 + (-p0[0] + 3 * p1[0] - 3 * p2[0] + p3[0]) * t3),
        0.5 * ((2 * p1[1]) + (-p0[1] + p2[1]) * t + (2 * p0[1] - 5 * p1[1] + 4 * p2[1] - p3[1]) * t2 + (-p0[1] + 3 * p1[1] - 3 * p2[1] + p3[1]) * t3),
    )


def spline(pts, closed: bool = False, n: int = 10):
    """Catmull-Rom spline through pts -> dense polyline."""
    m = len(pts)
    out = []
    if closed:
        for i in range(m):
            p0, p1, p2, p3 = pts[(i - 1) % m], pts[i], pts[(i + 1) % m], pts[(i + 2) % m]
            for k in range(n):
                out.append(_catmull(p0, p1, p2, p3, k / float(n)))
    else:
        for i in range(m - 1):
            p0, p1, p2, p3 = pts[max(i - 1, 0)], pts[i], pts[i + 1], pts[min(i + 2, m - 1)]
            for k in range(n):
                out.append(_catmull(p0, p1, p2, p3, k / float(n)))
        out.append(pts[-1])
    return out


def mirror(pts, cx: float):
    return [(2 * cx - x, y) for x, y in pts]


def sym(pts_right, cx: float):
    """Close a symmetric outline from its right-hand points (top -> bottom)."""
    return list(pts_right) + [(2 * cx - x, y) for x, y in reversed(pts_right)]


def ellipse_pts(cx, cy, rx, ry, rot_deg: float = 0.0, n: int = 72):
    a = math.radians(rot_deg)
    ca, sa = math.cos(a), math.sin(a)
    pts = []
    for i in range(n):
        th = 2 * math.pi * i / n
        x, y = rx * math.cos(th), ry * math.sin(th)
        pts.append((cx + x * ca - y * sa, cy + x * sa + y * ca))
    return pts


def rrect_pts(x0, y0, x1, y1, r):
    r = min(r, abs(x1 - x0) / 2.0, abs(y1 - y0) / 2.0)
    pts = []
    corners = [(x1 - r, y0 + r, -90), (x1 - r, y1 - r, 0), (x0 + r, y1 - r, 90), (x0 + r, y0 + r, 180)]
    for cx, cy, a0 in corners:
        for k in range(9):
            a = math.radians(a0 + 90.0 * k / 8.0)
            pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    return pts


def leaf_pts(x, y_base, y_tip, w, notch: float = 0.0):
    """Spear / leaf blade pointing up; base at y_base, tip at y_tip (y_tip < y_base)."""
    mid = y_base + (y_tip - y_base) * 0.30
    pts = [(x, y_tip), (x + w * 0.5, mid), (x + w * 0.42, y_base - 4), (x, y_base), (x - w * 0.42, y_base - 4), (x - w * 0.5, mid)]
    if notch > 0:
        pts = [(x, y_tip), (x + w * 0.5, mid), (x + w * 0.45, y_base - notch), (x + w * 0.2, y_base - 2), (x, y_base - notch * 0.7),
               (x - w * 0.2, y_base - 2), (x - w * 0.45, y_base - notch), (x - w * 0.5, mid)]
    return pts


def ribbon(pts, widths, n: int = 8):
    """Closed outline of a variable-width ribbon following a smooth path through pts."""
    P = spline(pts, False, n)
    m = len(widths)
    left, right = [], []
    for i, pt in enumerate(P):
        t = i / float(len(P) - 1) * (m - 1)
        j = min(int(t), m - 2)
        f = t - j
        hw = widths[j] * (1 - f) + widths[j + 1] * f
        a, b = P[max(i - 1, 0)], P[min(i + 1, len(P) - 1)]
        tx, ty = b[0] - a[0], b[1] - a[1]
        ln = math.hypot(tx, ty) or 1.0
        nx, ny = -ty / ln, tx / ln
        left.append((pt[0] + nx * hw, pt[1] + ny * hw))
        right.append((pt[0] - nx * hw, pt[1] - ny * hw))
    return left + right[::-1]


class Canvas:
    def __init__(self, ss: int = SS, size: int = SIZE):
        self.ss = ss
        self.size = size
        self.img = Image.new("RGBA", (size * ss, size * ss), (0, 0, 0, 0))
        self.d = ImageDraw.Draw(self.img)

    # ---- coordinate helpers
    def _p(self, pts):
        s = self.ss
        return [(float(x) * s, float(y) * s) for x, y in pts]

    def _col(self, c, alpha=255):
        if len(c) == 4:
            return c
        return (c[0], c[1], c[2], alpha)

    # ---- primitives
    def _stroke(self, pts, color, w, closed: bool):
        s = self.ss
        P = self._p(pts)
        if closed:
            P = P + [P[0]]
        ww = max(1, int(round(w * s)))
        self.d.line(P, fill=self._col(color), width=ww, joint="curve")
        r = ww / 2.0
        for (x, y) in P:
            self.d.ellipse((x - r, y - r, x + r, y + r), fill=self._col(color))

    def poly(self, pts, fill, outline=None, ow: float = 0.0):
        P = self._p(pts)
        if fill is not None:
            self.d.polygon(P, fill=self._col(fill))
        if outline is not None and ow > 0:
            self._stroke(pts, outline, ow, True)

    def disc(self, cx, cy, r, fill, outline=None, ow: float = 0.0):
        self.ellipse(cx, cy, r, r, 0, fill, outline, ow)

    def ellipse(self, cx, cy, rx, ry, rot, fill, outline=None, ow: float = 0.0):
        pts = ellipse_pts(cx, cy, rx, ry, rot)
        self.poly(pts, fill, outline, ow)

    def ring(self, cx, cy, r, color, w):
        ro, ri = r + w / 2.0, r - w / 2.0
        outer = ellipse_pts(cx, cy, ro, ro)
        inner = list(reversed(ellipse_pts(cx, cy, ri, ri)))
        self.poly(outer + inner, color)

    def line(self, pts, color, w):
        self._stroke(pts, color, w, False)

    def curve(self, pts, color, w, n: int = 10):
        self._stroke(spline(pts, False, n), color, w, False)

    def blob(self, pts, fill, outline=None, ow: float = 0.0, n: int = 10):
        """Closed smooth blob through control points."""
        self.poly(spline(pts, True, n), fill, outline, ow)

    def round_rect(self, x0, y0, x1, y1, r, fill, outline=None, ow: float = 0.0):
        self.poly(rrect_pts(x0, y0, x1, y1, r), fill, outline, ow)

    # ---- glow orb
    def orb(self, cx, cy, r, kind, base_fill, base_line, ow: float = 8.0):
        """Small power marble. kind: 'temp' | 'spat' | None (base colour)."""
        if kind is None:
            self.disc(cx, cy, r, base_fill, base_line, ow * 0.8)
            return
        g = GLOW[kind]
        halo = Image.new("RGBA", self.img.size, (0, 0, 0, 0))
        hd = ImageDraw.Draw(halo)
        s = self.ss
        for rad, alpha in ((r * 2.5, 30), (r * 2.0, 46), (r * 1.6, 74), (r * 1.28, 110)):
            rr = rad * s
            hd.ellipse((cx * s - rr, cy * s - rr, cx * s + rr, cy * s + rr), fill=self._col(g["halo"], alpha))
        halo = halo.filter(ImageFilter.GaussianBlur(radius=2.2 * s))
        self.img.alpha_composite(halo)
        self.d = ImageDraw.Draw(self.img)
        self.disc(cx, cy, r + 1.5, g["ring"])
        self.disc(cx, cy, r - 1.0, g["core"])
        self.disc(cx - r * 0.28, cy - r * 0.30, r * 0.34, g["hi"])

    def translate(self, dx: float, dy: float = 0.0):
        out = Canvas(self.ss, self.size)
        out.img.paste(self.img, (int(round(dx * self.ss)), int(round(dy * self.ss))))
        return out

    def save(self, path: str):
        out = self.img.resize((self.size, self.size), Image.LANCZOS)
        out.save(path, "PNG")
        return out
