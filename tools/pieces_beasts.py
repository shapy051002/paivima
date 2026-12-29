#!/usr/bin/env python3
"""Bishop (hasti / elephant + palanquin) and rook (rokh / temple war chariot) builders.

Both pieces face +X (towards the opponent); +Y is up, the camera sits at +Z.
"""
from __future__ import annotations

import math

import numpy as np

from pv3d import (
    Model, T, S, Rx, Ry, Rz, box, compose, cone, extrude_y, extrude_z, frustum_box,
    lathe, mirror_x, ngon_prism, octa, sphere, tube,
)
from pieces_small import _spike


def _accent(active: bool, kind: str) -> str:
    return kind if active else "muted"


# ============================================================================ BISHOP
def _bishop_leg(m: Model, mat: str, x: float, z: float, top: float, rb: float = 0.098, rt: float = 0.082) -> None:
    prof = [
        (0.0, 0.0), (rb * 1.10, 0.0), (rb * 1.10, 0.042), (rb * 1.02, 0.062),
        (rb * 0.93, 0.088), (rt * 0.92, top * 0.62), (rt, top), (0.0, top),
    ]
    m.add(lathe(prof, n=8), mat, T(x, 0.0, z))
    # three toenails on the front of the foot
    for k in (-1, 0, 1):
        ang = k * 0.52
        m.add(sphere(0.030, segs=5, rings=3), "light",
              compose(T(x + rb * 1.02 * math.cos(ang), 0.036, z + rb * 1.02 * math.sin(ang)), S(0.8, 1.1, 0.9)))


def _bishop_tusk_white(m: Model, z: float) -> None:
    zn = z
    pts = [(0.455, 0.545, zn * 0.9), (0.56, 0.505, zn * 1.35), (0.68, 0.515, zn * 1.85), (0.785, 0.575, zn * 2.25), (0.85, 0.665, zn * 2.45)]
    m.add(tube(pts, [0.044, 0.041, 0.034, 0.025, 0.008], n=6, sub=2), "light")


def _bishop_tusk_black(m: Model, z: float) -> None:
    zn = z
    pts = [(0.455, 0.545, zn * 0.9), (0.55, 0.505, zn * 1.3), (0.635, 0.50, zn * 1.55)]
    m.add(tube(pts, [0.044, 0.036, 0.022], n=6, sub=2), "light")
    tip = np.array([0.635, 0.50, zn * 1.55])
    chain = [tuple(tip), (0.648, 0.42, zn * 1.62), (0.655, 0.33, zn * 1.66)]
    m.add(tube(chain, [0.011, 0.011, 0.011], n=4, sub=1), "dark")
    bc = np.array([0.658, 0.268, zn * 1.68])
    m.add(sphere(0.056, segs=7, rings=4), "dark", T(*bc))
    for d in ((1, 0, 0), (-1, 0, 0), (0, 1, 0), (0, -1, 0), (0, 0, 1), (0, 0, -1)):
        _spike(m, "dark", bc, np.array(d, dtype=float), 0.075, 0.024, sides=4)


def build_bishop(color: str, temporal: bool = True) -> Model:
    m = Model(color)
    white = color == "white"
    acc = _accent(temporal, "temp")

    # ---- barrel, rump, shoulders
    m.add(sphere(0.27, segs=10, rings=6), "body", compose(T(-0.055, 0.535, 0.0), S(1.24, 0.9, 0.86)))
    m.add(sphere(0.225, segs=10, rings=6), "body", compose(T(-0.27, 0.525, 0.0), S(0.95, 1.0, 0.9)))
    m.add(sphere(0.235, segs=10, rings=6), "body", compose(T(0.165, 0.56, 0.0), S(0.98, 0.98, 0.92)))

    # ---- four stout legs
    for x, z in ((0.225, 0.132), (0.225, -0.132), (-0.245, 0.132), (-0.245, -0.132)):
        _bishop_leg(m, "body", x, z, top=0.52)

    # ---- head
    m.add(sphere(0.205, segs=10, rings=6), "body", compose(T(0.375, 0.615, 0.0), S(1.0, 0.99, 0.94)))
    m.add(sphere(0.15, segs=8, rings=4), "body", compose(T(0.33, 0.69, 0.0), S(1.05, 0.72, 0.9)))
    for sz in (1.0, -1.0):
        m.add(sphere(0.021, segs=6, rings=3), "dark", T(0.452, 0.672, 0.162 * sz))

    # ---- ears (big flapping flaps)
    ear_poly = [(0.05, -0.09), (-0.07, -0.15), (-0.19, -0.09), (-0.235, 0.035), (-0.16, 0.145), (-0.04, 0.14), (0.05, 0.05)]
    inner_poly = [(0.02, -0.06), (-0.07, -0.105), (-0.155, -0.06), (-0.185, 0.03), (-0.125, 0.105), (-0.045, 0.095), (0.015, 0.035)]
    rim_path = [(-0.06, -0.145), (-0.19, -0.09), (-0.235, 0.035), (-0.16, 0.145), (-0.04, 0.14)]
    earM = compose(T(0.345, 0.655, 0.17), Ry(-14))
    for side in (1.0, -1.0):
        M = earM if side > 0 else mirror_x() @ earM
        m.add(extrude_z(ear_poly, -0.016, 0.016), "body", M)
        m.add(extrude_z(inner_poly, 0.016, 0.026), "dark", M)
        m.add(extrude_z(inner_poly, -0.026, -0.016), "dark", M)
        rim = [(x, y, 0.0) for x, y in rim_path]
        m.add(tube(rim, [0.016, 0.018, 0.018, 0.016, 0.012], n=5, sub=1), acc, M)
    # brow / forehead band
    m.add(frustum_box(0.715, 0.75, (0.30, 0.50, -0.135, 0.135), (0.345, 0.475, -0.115, 0.115)), acc)

    # ---- trunk, curling forward and up
    trunk = [
        (0.50, 0.585, 0.0), (0.585, 0.53, 0.0), (0.645, 0.445, 0.0), (0.70, 0.385, 0.0),
        (0.755, 0.40, 0.0), (0.785, 0.46, 0.0), (0.785, 0.535, 0.0), (0.755, 0.60, 0.0),
    ]
    m.add(tube(trunk, [0.095, 0.086, 0.074, 0.064, 0.056, 0.050, 0.044, 0.034], n=7, sub=2), "body")

    # ---- tusks
    for sz in (1.0, -1.0):
        if white:
            _bishop_tusk_white(m, 0.10 * sz)
        else:
            _bishop_tusk_black(m, 0.105 * sz)

    # ---- howdah (caparisoned seat on the back)
    m.add(frustum_box(0.665, 0.865, (-0.305, 0.205, -0.218, 0.218), (-0.225, 0.125, -0.165, 0.165)), "body")
    m.add(frustum_box(0.845, 0.895, (-0.235, 0.135, -0.172, 0.172), (-0.218, 0.118, -0.158, 0.158)), acc)
    # secondary trim ridge down the sides
    for sz in (1.0, -1.0):
        m.add(tube([(-0.29, 0.70, 0.19 * sz), (-0.19, 0.80, 0.165 * sz), (-0.06, 0.845, 0.148 * sz), (0.09, 0.855, 0.152 * sz)], 0.016, n=5, sub=1), acc)
    m.add(frustum_box(0.895, 0.925, (-0.215, 0.115, -0.156, 0.156), (-0.185, 0.085, -0.128, 0.128)), "body")

    # ---- palanquin spire: neck, cup, diamond finial, glowing orb
    sx = -0.055
    spire = [
        (0.12, 0.925), (0.095, 0.95), (0.062, 0.99), (0.05, 1.06), (0.05, 1.125),
        (0.095, 1.145), (0.10, 1.168), (0.058, 1.19), (0.042, 1.208),
    ]
    m.add(lathe(spire, n=10), "body", T(sx, 0.0, 0.0))
    m.add(ngon_prism(0.052, 0.046, 1.195, 1.215, n=10), "dark", T(sx, 0.0, 0.0))
    m.add(octa(0.078, sx=0.78, sy=1.35, sz=0.78), acc, T(sx, 1.305, 0.0))
    m.add(ngon_prism(0.036, 0.03, 1.40, 1.43, n=8), "dark", T(sx, 0.0, 0.0))
    m.add(sphere(0.042, segs=8, rings=5), acc, T(sx, 1.465, 0.0))
    return m


# ============================================================================ ROOK
def _wheel(m: Model, x: float, z: float, y: float = 0.118, r: float = 0.118) -> None:
    M = compose(T(x, y, z), Rx(90))
    m.add(ngon_prism(r, r, -0.034, 0.034, n=10), "dark", M)
    m.add(ngon_prism(r * 0.66, r * 0.66, -0.04, 0.04, n=8), "body", M)
    m.add(ngon_prism(r * 0.3, r * 0.3, -0.05, 0.05, n=6), "light", M)
    # spokes so the wheel reads as a wheel from the side
    for k in range(4):
        a = k * math.pi / 4.0
        m.add(box(0.0, 0.0, 0.0, r * 1.3, 0.028, 0.03), "dark", compose(M, Ry(0), Rz(math.degrees(a))))


def _chariot_horse(m: Model, z: float, acc: str, lead: float) -> None:
    # lead = 0 -> near horse, 1 -> far horse (slightly staggered stride)
    sx = 0.03 * lead
    m.add(sphere(0.135, segs=9, rings=6), "body", compose(T(0.45 + sx, 0.435, z), S(1.62, 1.0, 0.64)))
    m.add(sphere(0.125, segs=9, rings=5), "body", compose(T(0.565 + sx, 0.445, z), S(0.96, 1.0, 0.66)))
    m.add(sphere(0.128, segs=9, rings=5), "body", compose(T(0.335 + sx, 0.44, z), S(0.95, 1.0, 0.68)))
    # neck and head
    m.add(tube([(0.565 + sx, 0.50, z), (0.635 + sx, 0.575, z), (0.68 + sx, 0.655, z), (0.70 + sx, 0.70, z)],
               [(0.088, 0.072), (0.072, 0.062), (0.056, 0.05), (0.05, 0.046)], n=6, sub=2), "body")
    m.add(sphere(0.06, segs=8, rings=5), "body", compose(T(0.748 + sx, 0.665, z), Rz(-28), S(1.38, 0.92, 0.8)))
    m.add(sphere(0.044, segs=7, rings=4), "body", compose(T(0.822 + sx, 0.612, z), S(0.95, 0.9, 0.82)))
    for sz in (1.0, -1.0):
        _spike(m, "body", np.array([0.69 + sx, 0.73, z + 0.034 * sz]), np.array([-0.28, 0.92, 0.22 * sz]), 0.075, 0.024, sides=4)
        m.add(sphere(0.012, segs=5, rings=3), "dark", T(0.765 + sx, 0.682, z + 0.042 * sz))
    # spiky mane crest (accent when the spatial charge is live)
    n_locks = 6
    for i in range(n_locks):
        t = i / float(n_locks - 1)
        cx = 0.70 - 0.155 * t + sx
        cy = 0.745 - 0.185 * t
        d = np.array([-0.58 + 0.22 * t, 0.76, 0.16 if i % 2 == 0 else -0.16])
        _spike(m, acc, np.array([cx, cy, z]), d, 0.10 - 0.014 * i, 0.028, sides=4)
    # forelock
    _spike(m, acc, np.array([0.735 + sx, 0.71, z]), np.array([0.45, 0.55, 0.0]), 0.075, 0.024, sides=4)
    # harness: collar, girth, saddle cloth
    m.add(box(0.598 + sx, 0.475, z, 0.034, 0.19, 0.155), "dark", compose(T(0.0, 0.0, 0.0), Rx(0), Rz(0)))
    m.add(box(0.45 + sx, 0.435, z, 0.04, 0.295, 0.196), "dark")
    m.add(box(0.42 + sx, 0.565, z, 0.17, 0.024, 0.16), "light")
    # tail
    m.add(tube([(0.222 + sx, 0.45, z), (0.165 + sx, 0.405, z), (0.13 + sx, 0.31, z), (0.14 + sx, 0.20, z)],
               [0.036, 0.042, 0.032, 0.012], n=5, sub=2), "dark")
    # legs: 2 hind planted in stride, front near leg raised
    def leg(pts, hoof=True):
        m.add(tube(pts, [0.05, 0.038, 0.028, 0.034], n=5, sub=2), "body")
        hx, hy, hz = pts[-1]
        m.add(box(hx + 0.012, hy - 0.018, hz, 0.07, 0.046, 0.062), "dark")
    for sz in (1.0, -1.0):
        lz = z + 0.044 * sz
        # hind legs: near one back, far one forward
        if sz > 0:
            leg([(0.345 + sx, 0.37, lz), (0.30 + sx, 0.25, lz), (0.255 + sx, 0.12, lz), (0.245 + sx, 0.03, lz)])
        else:
            leg([(0.345 + sx, 0.37, lz), (0.365 + sx, 0.25, lz), (0.385 + sx, 0.11, lz), (0.40 + sx, 0.03, lz)])
        # front legs: near one raised/bent, far one straight
        if sz > 0:
            leg([(0.585 + sx, 0.38, lz), (0.645 + sx, 0.30, lz), (0.675 + sx, 0.215, lz), (0.725 + sx, 0.175, lz)])
        else:
            leg([(0.585 + sx, 0.38, lz), (0.605 + sx, 0.25, lz), (0.625 + sx, 0.11, lz), (0.64 + sx, 0.03, lz)])


def build_rook(color: str, spatial: bool = True) -> Model:
    m = Model(color)
    acc = _accent(spatial, "spat")
    cx = -0.10

    # ---- four wheels + chassis
    for wx in (cx - 0.165, cx + 0.165):
        for wz in (0.245, -0.245):
            _wheel(m, wx, wz)
    for wx in (cx - 0.165, cx + 0.165):
        m.add(box(wx, 0.118, 0.0, 0.05, 0.05, 0.56), "dark")
    m.add(box(cx, 0.062, 0.0, 0.47, 0.045, 0.47), "dark")
    m.add(box(cx, 0.115, 0.0, 0.43, 0.07, 0.43), "body")
    m.add(frustum_box(0.15, 0.20, (cx - 0.17, cx + 0.17, -0.17, 0.17), (cx - 0.14, cx + 0.14, -0.14, 0.14)), "body")

    # ---- lower pavilion: four pillars and the hipped mid slab
    for px in (cx - 0.175, cx + 0.175):
        for pz in (0.175, -0.175):
            m.add(frustum_box(0.19, 0.585, (px - 0.033, px + 0.033, pz - 0.033, pz + 0.033), (px - 0.026, px + 0.026, pz - 0.026, pz + 0.026)), "body")
            m.add(box(px, 0.575, pz, 0.075, 0.03, 0.075), "dark")
    m.add(frustum_box(0.585, 0.635, (cx - 0.225, cx + 0.225, -0.225, 0.225), (cx - 0.185, cx + 0.185, -0.185, 0.185)), "dark")
    m.add(frustum_box(0.635, 0.685, (cx - 0.195, cx + 0.195, -0.195, 0.195), (cx - 0.155, cx + 0.155, -0.155, 0.155)), "body")

    # ---- upper pavilion: four slender posts and the terrace
    for px in (cx - 0.165, cx + 0.165):
        for pz in (0.165, -0.165):
            m.add(frustum_box(0.68, 0.925, (px - 0.03, px + 0.03, pz - 0.03, pz + 0.03), (px - 0.026, px + 0.026, pz - 0.026, pz + 0.026)), "body")
            m.add(box(px, 0.70, pz, 0.072, 0.028, 0.072), "dark")
    m.add(frustum_box(0.92, 0.955, (cx - 0.225, cx + 0.225, -0.225, 0.225), (cx - 0.215, cx + 0.215, -0.215, 0.215)), "dark")
    m.add(frustum_box(0.955, 0.99, (cx - 0.205, cx + 0.205, -0.205, 0.205), (cx - 0.195, cx + 0.195, -0.195, 0.195)), "body")

    # ---- battlements: corner merlons + mid-side merlons with glowing caps
    for px in (cx - 0.172, cx + 0.172):
        for pz in (0.172, -0.172):
            m.add(box(px, 1.02, pz, 0.10, 0.075, 0.10), "body")
            m.add(frustum_box(1.055, 1.078, (px - 0.054, px + 0.054, pz - 0.054, pz + 0.054), (px - 0.046, px + 0.046, pz - 0.046, pz + 0.046)), acc)
    for px, pz in ((cx - 0.205, 0.0), (cx + 0.205, 0.0), (cx, 0.205), (cx, -0.205)):
        m.add(box(px, 1.01, pz, 0.085, 0.06, 0.085), "body")
        m.add(frustum_box(1.04, 1.062, (px - 0.046, px + 0.046, pz - 0.046, pz + 0.046), (px - 0.038, px + 0.038, pz - 0.038, pz + 0.038)), acc)

    # ---- tent / pagoda dome (four-sided, concave tent profile)
    dome = [(0.262, 0.985), (0.292, 1.035), (0.300, 1.06), (0.242, 1.125), (0.160, 1.19), (0.080, 1.242), (0.0, 1.278)]
    m.add(lathe(dome, n=4, rot=math.pi / 4, cap_bottom=False, cap_top=False), acc, T(cx, 0.0, 0.0))
    # ribs along the four hips of the dome
    for ux in (-1.0, 1.0):
        for uz in (-1.0, 1.0):
            rib = [
                (cx + 0.214 * ux, 1.025, 0.214 * uz), (cx + 0.172 * ux, 1.125, 0.172 * uz),
                (cx + 0.113 * ux, 1.19, 0.113 * uz), (cx + 0.057 * ux, 1.242, 0.057 * uz), (cx, 1.279, 0.0),
            ]
            m.add(tube(rib, 0.013, n=4, sub=1, caps=False), "dark")
    m.add(ngon_prism(0.036, 0.03, 1.262, 1.30, n=8), "dark", T(cx, 0.0, 0.0))
    m.add(octa(0.048, sx=0.9, sy=1.15, sz=0.9), acc, T(cx, 1.335, 0.0))
    m.add(sphere(0.036, segs=7, rings=4), acc, T(cx, 1.405, 0.0))

    # ---- draught pole + traces to the two horses
    m.add(tube([(cx + 0.20, 0.26, 0.0), (cx + 0.36, 0.34, 0.0), (cx + 0.54, 0.41, 0.0)], [0.028, 0.025, 0.022], n=5, sub=1), "dark")
    for sz in (1.0, -1.0):
        m.add(tube([(cx + 0.21, 0.25, 0.10 * sz), (cx + 0.40, 0.34, 0.108 * sz), (0.50, 0.42, 0.112 * sz)], [0.02, 0.018, 0.016], n=5, sub=1), "dark")

    # ---- two horses in front
    _chariot_horse(m, 0.112, acc, 0.0)
    _chariot_horse(m, -0.112, acc, 1.0)
    return m
