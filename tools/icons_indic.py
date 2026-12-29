#!/usr/bin/env python3
"""Minimalist Indic-inspired 2D piece icons (brown / marble), 300x300 RGBA.

Keys follow the 2D sprite columns:
  pawn, knight, bishop_temporal, bishop, rook_spatial, rook,
  queen_both, queen_temporal, queen_spatial, queen, king
"""
from __future__ import annotations

import math

from icons_canvas import Canvas, PAL, leaf_pts, mirror, ribbon, spline, sym

OW = 13.0     # main outline stroke (centred on the edge: ~6.5 px outside)
OW2 = 10.0    # outline for smaller parts / weapons
DW = 6.5      # interior detail lines
EDGE = 4.5    # outline thickness around weapon shafts


# --------------------------------------------------------------------------- shared parts
def bell_body(c, cx, y_bot, y_top, hw_bot, hw_top, fill, line, ow=OW):
    """Flared pedestal -> narrow waist -> collar (the base of most pieces)."""
    k = y_bot - y_top
    right = [
        (cx + hw_top * 0.50, y_top),
        (cx + hw_top, y_top + 0.16 * k),
        (cx + hw_top * 0.72, y_top + 0.32 * k),
        (cx + hw_top * 0.56, y_top + 0.48 * k),
        (cx + hw_top * 0.64, y_top + 0.64 * k),
        (cx + hw_bot * 0.86, y_top + 0.80 * k),
        (cx + hw_bot, y_top + 0.93 * k),
        (cx + hw_bot * 0.84, y_bot),
        (cx + hw_bot * 0.50, y_bot + 2),
        (cx, y_bot + 3),
    ]
    c.blob(sym(right, cx), fill, line, ow, n=6)


def oline(c, pts, fill, line, w, ow=EDGE):
    """Stroke with a fill-coloured core and an outline of thickness ow on both sides."""
    c.line(pts, line, w + 2 * ow)
    c.line(pts, fill, w)


def spear(c, x, y_bot, y_tip, p, w=7.0, leaf_w=28.0, leaf_h=52.0, tilt=0.0):
    """Vertical spear; tip at y_tip, leaf blade starts at y_tip + leaf_h."""
    base = y_tip + leaf_h
    top = (x + tilt, y_tip)
    oline(c, [(x, y_bot), (x + tilt * 0.7, base - 8)], p["fill"], p["line"], w, EDGE)
    c.poly(leaf_pts(x + tilt, base, y_tip, leaf_w, notch=0), p["fill"], p["line"], OW2)
    c.line([(x + tilt, y_tip + 12), (x + tilt * 0.8, base - 14)], p["detail"], 4.5)


def talwar(c, spine_pts, widths, p, ow=OW2):
    """Curved sword blade lofted along spine_pts (list of (x, y)), half-widths `widths`."""
    pts = ribbon(spine_pts, widths)
    c.poly(pts, p["fill"], p["line"], ow)
    # fuller line down the middle
    mid = spline(spine_pts, False, 8)
    c.line(mid[4:-8], p["detail"], 4.0)


def hilt(c, guard_a, guard_b, grip_end, p, gw=8.0, gr=10.0):
    oline(c, [guard_a, guard_b], p["fill"], p["line"], gw, 4.5)
    c.disc(guard_a[0], guard_a[1], gw * 0.5 + 3, p["fill"], p["line"], 8.0)
    c.disc(guard_b[0], guard_b[1], gw * 0.5 + 3, p["fill"], p["line"], 8.0)
    oline(c, [((guard_a[0] + guard_b[0]) / 2, (guard_a[1] + guard_b[1]) / 2), grip_end], p["fill"], p["line"], 9.0, 4.5)
    c.disc(grip_end[0], grip_end[1], gr, p["fill"], p["line"], 9.0)


def teardrop(c, x, y, r, fill, line=None, ow=0.0, up=True):
    s = -1.0 if up else 1.0
    pts = [(x, y + s * r * 2.0), (x + r, y + s * r * 0.2), (x + r * 0.72, y + s * r * 0.95),
           (x, y + s * r * 1.25), (x - r * 0.72, y + s * r * 0.95), (x - r, y + s * r * 0.2)]
    c.blob(pts, fill, line, ow, n=6)


# --------------------------------------------------------------------------- c0 PAWN (pyada)
def pawn(color):
    p = PAL[color]
    c = Canvas()
    f, l = p["fill"], p["line"]
    # weapon behind the figure, on the right
    if color == "marble":                                   # spear
        spear(c, 213, 270, 26, p, leaf_w=30, leaf_h=58)
    else:                                                   # curved sword
        talwar(c, [(200, 196), (206, 160), (221, 118), (238, 80), (249, 44)], [9, 10.5, 10.5, 8, 1.0], p)
        hilt(c, (184, 206), (216, 194), (178, 224), p)
    bell_body(c, 150, 272, 192, 59, 41, f, l)
    c.disc(150, 144, 33, f, l, OW)
    # collar bead line
    c.curve([(124, 198), (150, 205), (176, 198)], p["detail"], 5.0)
    # shield (dhal) in front on the left
    sx, sy = 99, 201
    c.ellipse(sx, sy, 27, 36, -12, f, l, OW)
    c.ring(sx - 1, sy, 10, p["detail"], 5.5)
    c.disc(sx - 1, sy, 3.6, p["detail"])
    return c


# --------------------------------------------------------------------------- c1 KNIGHT (ashva)
def _leaf_along(c, base, tip, w, p, ow=OW2):
    """Leaf-shaped spearhead growing from `base` (on the shaft) to `tip`."""
    bx, by = base
    tx, ty = tip
    dx, dy = tx - bx, ty - by
    ln = math.hypot(dx, dy) or 1.0
    nx, ny = -dy / ln, dx / ln
    m1 = (bx + dx * 0.30, by + dy * 0.30)
    m2 = (bx + dx * 0.78, by + dy * 0.78)
    pts = [(tx, ty), (m2[0] + nx * w * 0.5, m2[1] + ny * w * 0.5), (m1[0] + nx * w * 0.45, m1[1] + ny * w * 0.45),
           (bx + nx * w * 0.12, by + ny * w * 0.12), (bx - nx * w * 0.12, by - ny * w * 0.12),
           (m1[0] - nx * w * 0.45, m1[1] - ny * w * 0.45), (m2[0] - nx * w * 0.5, m2[1] - ny * w * 0.5)]
    c.poly(pts, p["fill"], p["line"], ow)
    c.line([(bx + dx * 0.24, by + dy * 0.24), (bx + dx * 0.64, by + dy * 0.64)], p["detail"], 4.0)


def _horse_head_pts():
    # right-facing horse head & neck, standing on a low plinth
    return [
        (188, 96), (212, 120), (240, 148), (262, 172), (270, 188), (258, 204), (232, 200), (208, 184),
        (196, 194), (190, 214), (196, 238), (216, 250), (222, 266), (206, 278), (176, 282), (150, 283),
        (124, 280), (96, 274), (86, 258), (100, 244), (116, 236), (122, 214), (118, 188), (112, 160),
        (108, 130), (116, 104), (136, 86), (156, 78), (174, 84),
    ]


def knight(color):
    p = PAL[color]
    c = Canvas()
    f, l = p["fill"], p["line"]
    # weapon behind the horse
    if color == "marble":                                   # diagonal spear, leaf aligned with the shaft
        oline(c, [(64, 272), (200, 68)], f, l, 7.5, EDGE)
        _leaf_along(c, (198, 71), (240, 14), 33, p)
    else:                                                   # curved sword behind
        talwar(c, [(92, 152), (82, 112), (80, 72), (94, 38), (118, 16)], [9, 10.5, 10.5, 8, 1.0], p)
        hilt(c, (76, 162), (110, 152), (74, 192), p)
    # mane scallops (behind the neck)
    for (mx, my, mr) in ((114, 172, 16), (115, 139, 17), (121, 106, 16)):
        c.disc(mx, my, mr, f, l, OW2)
    # horse silhouette
    c.poly(spline(_horse_head_pts(), True, n=8), f, l, OW)
    # ears
    c.poly([(128, 92), (135, 52), (158, 84)], f, l, OW2)
    c.poly([(148, 90), (162, 44), (186, 82)], f, l, OW2)
    # forehead ornament (chandrika), bridle line, eye, nostril
    teardrop(c, 179, 116, 7.5, p["detail"], up=False)
    c.curve([(205, 142), (197, 160), (207, 176)], p["detail"], 5.0)
    c.disc(199, 134, 4.2, l)
    c.disc(250, 186, 4.0, l)
    return c


# --------------------------------------------------------------------------- c2/c3 BISHOP (hasti)
def bishop(color, temporal: bool):
    p = PAL[color]
    c = Canvas()
    f, l, d = p["fill"], p["line"], p["detail"]
    # ---- far legs (behind the body)
    for lx in (102, 160):
        c.round_rect(lx - 17, 236, lx + 17, 278, 7, f, l, OW2)
    # ---- elephant body (faces right): rounded back, two near legs
    body = [
        (64, 282), (58, 252), (54, 206), (66, 172), (92, 154), (130, 148), (176, 150), (200, 170),
        (206, 198), (200, 224), (194, 240), (194, 262), (190, 282), (164, 284), (158, 262), (154, 240),
        (130, 240), (124, 262), (120, 282), (94, 284), (88, 262), (84, 238), (72, 236), (68, 258), (66, 280),
    ]
    c.poly(spline(body, True, n=8), f, l, OW)
    # tail
    c.curve([(56, 176), (42, 196), (40, 224)], l, 12.0)
    c.curve([(56, 176), (42, 196), (40, 224)], f, 4.5)
    # ---- head (dome), ear flap, eye
    head = [(190, 180), (214, 166), (240, 168), (256, 184), (258, 210), (244, 230), (218, 236), (196, 224), (184, 200)]
    c.poly(spline(head, True, n=8), f, l, OW)
    ear = [(188, 166), (212, 158), (230, 172), (232, 198), (216, 218), (192, 210), (178, 188)]
    c.blob(ear, f, l, OW2, n=7)
    c.curve([(194, 178), (208, 174), (217, 189)], d, 5.0)
    c.disc(242, 190, 4.2, l)
    # ---- trunk: raised high like a temple elephant's salutation, curling in at the tip
    tr = spline([(244, 180), (260, 170), (272, 152), (276, 130), (268, 112), (252, 108), (240, 118)], False, 8)
    c.line(tr, l, 26.0)
    c.line(tr, f, 13.0)
    c.disc(240, 118, 9.0, f, l, 8.0)
    c.curve([(268, 140), (262, 122), (248, 118)], d, 4.5)
    if color == "brown":
        # huge artificial tusks sweeping forward and up in front of the face
        tusks = [
            ([(232, 210), (256, 216), (278, 200), (288, 170), (290, 136)], [13, 13, 11.5, 8, 1.5]),
            ([(226, 222), (250, 226), (270, 212), (281, 184), (284, 154)], [11, 11, 9.5, 6.5, 1.5]),
        ]
        for spine, wid in tusks:
            c.poly(ribbon(spine, wid), f, l, OW2)
            c.curve(spine[:4], d, 4.0)
    else:
        # two slender ivory tusks + hanging spikes under the palanquin rim
        tusks = [
            ([(234, 214), (256, 220), (276, 208), (285, 184), (286, 166)], [9, 8.5, 7, 4.5, 1.2]),
            ([(228, 224), (250, 228), (268, 216), (277, 194), (279, 176)], [8, 7.5, 6, 4, 1.2]),
        ]
        for spine, wid in tusks:
            c.poly(ribbon(spine, wid), f, l, OW2)
        for sx in (98, 124, 150, 176):
            c.poly([(sx - 10, 174), (sx + 10, 174), (sx, 206)], f, l, OW2)
    # ---- howdah (palanquin box) + bishop-mitre spire + orb
    c.round_rect(84, 128, 196, 166, 12, f, l, OW)
    c.round_rect(74, 156, 206, 176, 9, f, l, OW)             # flared rim
    n = 5 if color == "marble" else 4
    for i in range(n):                                       # rim studs
        x = 92 + (196 - 92) * i / float(n - 1)
        c.disc(x, 166, 5.0, d)
    # spire: bulbous mitre with ogee point
    spire = [(140, 54), (158, 72), (176, 96), (180, 118), (166, 134), (114, 134), (100, 118), (104, 96), (122, 72)]
    c.poly(spline(spire, True, n=8), f, l, OW)
    c.curve([(140, 70), (140, 100), (140, 128)], d, 5.0)     # mitre crease
    c.orb(140, 40, 14.5, "temp" if temporal else None, f, l)
    return c.translate(-6, 0)


# --------------------------------------------------------------------------- c4/c5 ROOK (rath chariot)
def rook(color, spatial: bool):
    p = PAL[color]
    c = Canvas()
    f, l, d = p["fill"], p["line"], p["detail"]
    # ---- horse pulling the chariot (right side)
    hp = [
        (232, 160), (250, 150), (262, 158), (266, 174), (280, 186), (286, 200), (278, 212), (262, 208),
        (252, 200), (244, 212), (252, 234), (268, 244), (262, 256), (238, 254), (226, 236), (214, 230),
        (200, 236), (196, 222), (212, 204), (218, 178),
    ]
    c.poly(spline(hp, True, n=8), f, l, OW2)
    c.disc(274, 198, 3.6, l)
    # pole + yoke
    oline(c, [(172, 232), (226, 232)], f, l, 7.0, 4.5)
    # ---- tower (3-merlon rook battlement)
    tower = [
        (88, 190), (88, 116), (88, 98), (112, 98), (112, 116), (126, 116), (126, 98), (154, 98), (154, 116),
        (168, 116), (168, 98), (192, 98), (192, 116), (192, 190),
    ]
    c.poly(tower, f, l, OW)
    # cornice under the battlements
    c.round_rect(80, 128, 200, 146, 6, f, l, OW2)
    # temple doorway inlay
    door = [(118, 186), (118, 160), (122, 150), (130, 146), (138, 150), (142, 160), (142, 186)]
    c.poly(spline(door, True, n=6), d)
    # ---- cart platform below the tower
    c.round_rect(70, 186, 210, 232, 16, f, l, OW)
    # wheel (cart wheel with hub and spokes)
    wx, wy, wr = 120, 246, 33
    c.disc(wx, wy, wr, f, l, OW)
    c.ring(wx, wy, wr - 12, d, 5.0)
    c.disc(wx, wy, 8.5, f, l, 7.0)
    for ang in (0, 60, 120):
        a = math.radians(ang + 20)
        c.line([(wx - math.cos(a) * (wr - 13), wy - math.sin(a) * (wr - 13)), (wx + math.cos(a) * (wr - 13), wy + math.sin(a) * (wr - 13))], d, 4.5)
    # ---- orb above the middle merlon
    c.orb(140, 68, 17.0, "spat" if spatial else None, f, l)
    return c


# --------------------------------------------------------------------------- c6-c9 QUEEN (rani / mantri)
def _queen_crown(c, cx, band_y, scale, p, temp: bool, spat: bool):
    """Three-peaked crown with a marble on each corner (left = temporal green, right = spatial violet)."""
    f, l = p["fill"], p["line"]
    s = scale
    band_top, band_bot = band_y, band_y + 22 * s
    hw = 34 * s
    # crown body: band with three peaks
    pts = [
        (cx - hw, band_bot), (cx - hw, band_top),
        (cx - hw - 2 * s, band_top - 22 * s), (cx - hw + 10 * s, band_top - 6 * s),
        (cx - 16 * s, band_top - 4 * s), (cx, band_top - 30 * s), (cx + 16 * s, band_top - 4 * s),
        (cx + hw - 10 * s, band_top - 6 * s), (cx + hw + 2 * s, band_top - 22 * s), (cx + hw, band_top),
        (cx + hw, band_bot),
    ]
    c.blob(pts, f, l, OW2, n=5)
    # band jewel line
    c.curve([(cx - hw + 12 * s, band_bot - 9 * s), (cx, band_bot - 5 * s), (cx + hw - 12 * s, band_bot - 9 * s)], p["detail"], 5.0)
    # corner + centre marbles
    c.orb(cx, band_top - 37 * s, 9.5 * s, None, f, l, 7.5)
    c.orb(cx - hw - 4 * s, band_top - 27 * s, 11.5 * s, "temp" if temp else None, f, l, 7.5)
    c.orb(cx + hw + 4 * s, band_top - 27 * s, 11.5 * s, "spat" if spat else None, f, l, 7.5)


def queen(color, temp: bool, spat: bool):
    p = PAL[color]
    c = Canvas()
    f, l, d = p["fill"], p["line"], p["detail"]
    if color == "brown":
        # ---------------- rani: seated on a high-backed throne
        # throne back
        c.round_rect(84, 120, 216, 236, 26, f, l, OW)
        c.round_rect(100, 134, 200, 236, 16, f, l, 8.0) if False else None
        c.curve([(100, 214), (100, 152), (116, 136), (150, 132)], d, 5.0)
        c.curve([(200, 214), (200, 152), (184, 136), (150, 132)], d, 5.0)
        # seat + base
        bell_body(c, 150, 274, 236, 66, 58, f, l)
        c.round_rect(76, 222, 224, 248, 12, f, l, OW)
        # figure: hair, torso, arms resting on armrests, sari-skirt over the seat
        c.disc(150, 128, 23, f, l, OW2)                      # head
        c.disc(150, 108, 13, f, l, OW2)                      # bun behind crown
        fig = [
            (124, 156), (112, 174), (100, 200), (100, 222), (118, 232), (150, 236), (182, 232), (200, 222),
            (200, 200), (188, 174), (176, 156), (150, 148),
        ]
        c.poly(spline(fig, True, n=8), f, l, OW)
        # armrest pads
        c.round_rect(70, 204, 108, 224, 9, f, l, OW2)
        c.round_rect(192, 204, 230, 224, 9, f, l, OW2)
        # detail: neckline, waist sash, skirt folds
        c.curve([(134, 160), (150, 169), (166, 160)], d, 5.0)
        c.curve([(134, 196), (150, 190), (166, 196)], d, 5.0)
        c.curve([(150, 192), (150, 216)], d, 5.0)
        c.curve([(128, 214), (134, 230)], d, 5.0)
        c.curve([(172, 214), (166, 230)], d, 5.0)
        _queen_crown(c, 150, 100, 0.86, p, temp, spat)
    else:
        # ---------------- mantri: standing in a flared angrakha, hands joined at the waist
        c.disc(150, 122, 23, f, l, OW2)                      # head
        body = [
            (126, 150), (112, 164), (104, 184), (118, 194), (132, 190), (130, 198),
            (122, 220), (94, 264), (106, 272), (150, 276), (194, 272), (206, 264), (178, 220), (170, 198),
            (168, 190), (182, 194), (196, 184), (188, 164), (174, 150), (150, 144),
        ]
        c.poly(spline(body, True, n=7), f, l, OW)
        # jutti shoes peeking under the hem
        for sx in (128, 172):
            c.round_rect(sx - 15, 268, sx + 15, 285, 7, f, l, OW2)
        # re-draw the hem lip over the shoes
        c.curve([(96, 264), (108, 272), (150, 277), (192, 272), (204, 264)], l, OW)
        c.curve([(96, 265), (108, 273), (150, 278), (192, 273), (204, 265)], f, 2.0) if False else None
        # detail: angrakha wrap, waist knot, tassels, skirt folds
        c.curve([(132, 152), (150, 172), (168, 194)], d, 5.0)
        c.curve([(168, 152), (158, 166), (150, 174)], d, 5.0)
        c.curve([(130, 197), (150, 201), (170, 197)], d, 5.0)
        c.disc(150, 204, 7.0, f, l, 7.0)
        c.curve([(146, 209), (141, 232)], d, 5.0)
        c.curve([(154, 209), (159, 232)], d, 5.0)
        c.curve([(120, 222), (110, 258)], d, 5.0)
        c.curve([(180, 222), (190, 258)], d, 5.0)
        _queen_crown(c, 150, 94, 0.86, p, temp, spat)
    return c


# --------------------------------------------------------------------------- c10 KING
def _bust(c, p, base_y=282):
    f, l, d = p["fill"], p["line"], p["detail"]
    body = [
        (84, base_y), (80, 262), (94, 242), (122, 230), (134, 214), (132, 196), (124, 176), (128, 156),
        (172, 156), (176, 176), (168, 196), (166, 214), (178, 230), (206, 242), (220, 262), (216, base_y),
        (150, base_y + 2),
    ]
    c.poly(spline(body, True, n=8), f, l, OW)
    c.round_rect(96, base_y - 14, 204, base_y + 2, 8, f, l, OW2) if False else None


def _cross(c, cx, top, mid, bot, half, w, p, round_tips=True):
    """Upright cross finial (top of the post at `top`, cross-bar centre at `mid`, joins at `bot`)."""
    f, l = p["fill"], p["line"]
    pts = [
        (cx - w, top + w * 1.1), (cx, top), (cx + w, top + w * 1.1), (cx + w * 0.62, top + w * 1.5),
        (cx + w * 0.62, mid - w), (cx + half, mid - w), (cx + half, mid + w), (cx + w * 0.62, mid + w),
        (cx + w * 0.62, bot), (cx - w * 0.62, bot), (cx - w * 0.62, mid + w), (cx - half, mid + w),
        (cx - half, mid - w), (cx - w * 0.62, mid - w), (cx - w * 0.62, top + w * 1.5),
    ]
    c.poly(pts, f, l, OW2)


def king(color):
    p = PAL[color]
    c = Canvas()
    f, l, d = p["fill"], p["line"], p["detail"]
    _bust(c, p)
    if color == "brown":
        # ---------------- maharaja: large tiered mukut crown with a cross finial
        c.disc(150, 174, 30, f, l, OW)                       # head
        # curled moustache
        c.curve([(128, 186), (140, 192), (150, 188)], d, 5.5)
        c.curve([(172, 186), (160, 192), (150, 188)], d, 5.5)
        c.curve([(130, 192), (122, 188), (124, 181)], d, 5.5)
        c.curve([(170, 192), (178, 188), (176, 181)], d, 5.5)
        # crown band
        c.round_rect(104, 132, 196, 160, 10, f, l, OW)
        c.curve([(114, 146), (150, 152), (186, 146)], d, 5.0)
        # mukut tiers
        tier1 = [(108, 134), (104, 116), (118, 104), (136, 108), (150, 96), (164, 108), (182, 104), (196, 116), (192, 134), (150, 140)]
        c.poly(spline(tier1, True, n=6), f, l, OW)
        tier2 = [(126, 106), (126, 88), (140, 80), (150, 70), (160, 80), (174, 88), (174, 106), (150, 112)]
        c.poly(spline(tier2, True, n=6), f, l, OW)
        c.curve([(132, 92), (150, 98), (168, 92)], d, 4.5)
        # finial + cross
        c.disc(150, 68, 11, f, l, OW2)
        _cross(c, 150, 14, 36, 58, 19, 7.6, p)
    else:
        # ---------------- raja: wrapped turban with an upright cross-shaped feather
        c.disc(150, 172, 30, f, l, OW)                       # head
        # beard + moustache
        beard = [(130, 180), (150, 190), (170, 180), (174, 198), (162, 214), (150, 220), (138, 214), (126, 198)]
        c.blob(beard, f, l, OW2, n=6)
        # turban wraps
        turban = [(106, 150), (100, 126), (112, 104), (132, 88), (150, 82), (168, 88), (188, 104), (200, 126), (194, 150), (172, 160), (150, 163), (128, 160)]
        c.poly(spline(turban, True, n=8), f, l, OW)
        c.curve([(108, 130), (140, 138), (176, 126), (196, 112)], d, 5.5)
        c.curve([(114, 106), (146, 112), (180, 100)], d, 5.5)
        # kalgi jewel at the front of the turban
        teardrop(c, 150, 134, 8.5, f, l, 7.0, up=True)
        # upright cross feather / plume
        _cross(c, 150, 14, 38, 76, 20, 8.6, p)
    return c


# --------------------------------------------------------------------------- dispatch
def build(color: str, key: str, state=None) -> Canvas:
    if key == "pawn":
        return pawn(color)
    if key == "knight":
        return knight(color)
    if key == "bishop_temporal":
        return bishop(color, True)
    if key == "bishop":
        return bishop(color, False)
    if key == "rook_spatial":
        return rook(color, True)
    if key == "rook":
        return rook(color, False)
    if key.startswith("queen"):
        st = key[6:]
        return queen(color, st in ("both", "temporal"), st in ("both", "spatial"))
    if key == "king":
        return king(color)
    raise ValueError("unknown key: %s" % key)
