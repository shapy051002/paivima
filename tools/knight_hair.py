#!/usr/bin/env python3
"""Horse mane and tail hair for the ashva (knight) pieces.

Hair is built from faceted, tapering `lock` blades lofted along smooth curves
and rooted on the real neck surface, so the mane reads as combed, flowing hair
rather than spikes:
  * marble knight: chunky windswept locks swept up and back along the crest
  * brown knight:  combed locks cascading down both flanks of the neck
  * both:          a long tail streaming off the rump and curling at the tips
"""
from __future__ import annotations

import math

import numpy as np

from pv3d import Model, _catmull, lock, tube

# mirrors the neck tube in build_knight(): control points + per-ring radii after sub=2
NECK_POINTS = [(0.10, 0.60, 0.0), (0.19, 0.72, 0.0), (0.265, 0.845, 0.0), (0.315, 0.915, 0.0)]
NECK_RADII = [0.12, 0.12, 0.10, 0.10, 0.08, 0.08, 0.068]


def _neck_stations():
    cs = _catmull(np.asarray(NECK_POINTS, dtype=float), 2)
    frames = []
    for i, c in enumerate(cs):
        tang = cs[min(i + 1, len(cs) - 1)] - cs[max(i - 1, 0)]
        tang = tang / np.linalg.norm(tang)
        right = np.cross(tang, np.array([0.0, 0.0, 1.0]))
        right /= np.linalg.norm(right)
        frames.append((c, NECK_RADII[i], right))
    return frames


_FRAMES = _neck_stations()


def neck_point(t: float, angle_deg: float, inset: float = 0.0) -> np.ndarray:
    """Point on the neck tube. t: 0 = poll (top of the neck), 1 = withers.

    angle 180 deg = dorsal ridge (crest), 90 deg = +Z flank, 115 deg = upper +Z flank.
    `inset` pulls the point towards the neck axis (0 = surface, 1 = axis).
    """
    n = len(_FRAMES) - 1
    x = (1.0 - min(max(float(t), 0.0), 1.0)) * n
    i = min(int(x), n - 1)
    f = x - i
    c0, r0, rt0 = _FRAMES[i]
    c1, r1, rt1 = _FRAMES[i + 1]
    c = c0 * (1.0 - f) + c1 * f
    r = (r0 * (1.0 - f) + r1 * f) * (1.0 - inset)
    right = rt0 * (1.0 - f) + rt1 * f
    a = math.radians(angle_deg)
    return c + right * (math.cos(a) * r) + np.array([0.0, 0.0, math.sin(a) * r])


def _crest_points(lift_first=(0.030, 0.020, 0.0)):
    pts = [neck_point(t, 180.0) for t in (0.0, 0.14, 0.30, 0.46, 0.62, 0.78, 0.92, 1.0)]
    pts[0] = pts[0] + np.asarray(lift_first, dtype=float)
    return [tuple(p) for p in pts]


# ============================================================================ UPWARD MANE (MARBLE)
def knight_mane_up(m: Model) -> None:
    """Chunky, combed locks swept up and back along the crest, like wind-blown hair.

    Locks near the poll lift forward and up like a windswept forelock; toward the
    withers they lie flatter and sweep further back.  Lengths alternate long/short
    and the tips flick back so the silhouette reads as flowing, combed hair.
    """
    m.add(tube(_crest_points(), [0.034, 0.044, 0.048, 0.048, 0.044, 0.040, 0.034, 0.028], n=6, sub=1), "dark")
    n = 13
    for k in range(n):
        t = 0.012 + 0.072 * k                                   # 0.012 .. 0.876 along the crest
        u = min(1.0, t / 0.90)
        # profile along the neck: medium at poll, fullest mid-neck, tapering to withers
        bell = 0.60 + 0.52 * math.sin(math.pi * (0.12 + 0.82 * u)) ** 0.8
        # rhythm: every other lock is a long swept one or a shorter upright one
        rhythm = 1.0 if k % 2 == 0 else 0.80
        L = bell * rhythm
        side = 1.0 if k % 2 == 0 else -1.0
        zo = 0.020 * side
        # near the poll locks stand tall and curl forward; near the withers they lie back
        lift_x = 0.040 * (1.0 - 0.75 * u)                       # forward lean at the root
        sweep = 0.86 + 0.42 * u                                 # backward reach grows down the neck
        tilt = 1.0 if k % 2 == 0 else 0.86                      # shorter locks stand a little steeper
        root = neck_point(t, 180.0, inset=0.16)
        pts = [
            root + np.array([0.020, -0.030, zo * 0.20]),
            root + np.array([0.026 + lift_x, 0.034 * L * tilt, zo * 0.70]),
            root + np.array([0.012 + lift_x * 1.25, 0.086 * L * tilt, zo * 1.05]),
            root + np.array([-0.026 * sweep, 0.128 * L * tilt, zo * 1.25]),
            root + np.array([-0.086 * sweep * L, 0.150 * L * tilt, zo * 1.10]),
            root + np.array([-0.150 * sweep * L, 0.152 * L * tilt, zo * 0.70]),
        ]
        w = [0.026, 0.042, 0.046, 0.040, 0.026, 0.003]          # out-of-plane bulge (Z)
        tk = [0.028 * L, 0.048 * L, 0.058 * L, 0.052 * L, 0.036 * L, 0.003]   # visible breadth (XY)
        m.add(lock(pts, w, tk, side=(0, 0, 1), smooth=2), "dark")
    # upright quiff rising between the ears, flicking back
    for sx, hs, fx in ((0.010, 1.0, 0.0), (-0.012, 0.80, -0.014), (0.030, 0.62, 0.012)):
        b = np.array([0.322, 0.952, sx])
        pts = [
            b + np.array([0.008, -0.022, 0.0]) * hs,
            b + np.array([0.024 + fx, 0.040, 0.004]) * hs,
            b + np.array([0.018 + fx, 0.086, 0.006]) * hs,
            b + np.array([-0.014 + fx, 0.118, 0.004]) * hs,
            b + np.array([-0.050 + fx, 0.124, 0.0]) * hs,
        ]
        m.add(lock(pts, [0.018, 0.026, 0.020, 0.012, 0.003], [0.020, 0.032, 0.026, 0.014, 0.003], smooth=2), "dark")


# ============================================================================ DOWNWARD MANE (BROWN)
def knight_mane_down(m: Model) -> None:
    """Combed locks cascading down both flanks of the neck, with a forelock over the brow."""
    m.add(tube(_crest_points((0.026, 0.016, 0.0)), [0.034, 0.044, 0.050, 0.052, 0.050, 0.046, 0.038, 0.030], n=6, sub=1), "hair")
    per_side = 6
    for side in (1.0, -1.0):
        for k in range(per_side):
            u = k / float(per_side - 1)                         # 0 = poll end, 1 = withers end
            stagger = 0.035 if side < 0 else 0.0
            t = min(0.95, 0.045 + 0.70 * u + stagger)
            root = neck_point(t, 112.0 * side, inset=0.03)
            # longest locks fall from the poll/mid neck, shorter toward the withers
            drop = (0.325 - 0.105 * u) * (1.0 if k % 2 == 0 else 0.90)
            wave = 0.022 * (1.0 if (k + (0 if side > 0 else 1)) % 2 == 0 else -1.0)
            pts = [
                root + np.array([0.008, 0.012, side * 0.004]),
                root + np.array([0.024 + wave * 0.6, -0.20 * drop, side * 0.020]),
                root + np.array([0.010 - wave, -0.42 * drop, side * 0.034]),
                root + np.array([-0.012 + wave * 0.65, -0.64 * drop, side * 0.046]),
                root + np.array([-0.002 - wave * 0.5, -0.86 * drop, side * 0.050]),
                root + np.array([-0.030 + wave * 0.3, -1.00 * drop, side * 0.042]),
            ]
            w = [0.022, 0.040, 0.048, 0.044, 0.032, 0.003]
            tk = [0.026, 0.046, 0.058, 0.050, 0.034, 0.003]
            m.add(lock(pts, w, tk, side=(0, 0, 1), smooth=2), "hair")
    # combed forelock falling over the brow between the ears
    for sx, hs in ((0.013, 1.0), (-0.014, 0.88), (0.0, 0.72)):
        b = np.array([0.335, 0.948, sx])
        pts = [
            b + np.array([-0.006, 0.022, 0.0]) * hs,
            b + np.array([0.030, 0.012, 0.004]) * hs,
            b + np.array([0.066, -0.026, 0.006]) * hs,
            b + np.array([0.084, -0.080, 0.004]) * hs,
        ]
        m.add(lock(pts, [0.018, 0.026, 0.022, 0.003], [0.022, 0.034, 0.028, 0.003], smooth=2), "hair")


# ============================================================================ TAIL
def knight_tail(m: Model) -> None:
    """Overlapping faceted strands streaming off the rump, falling and curling at the tips."""
    #            dz,     length scale, sway
    strands = [(0.0, 1.0, 0.0), (0.042, 0.94, 0.012), (-0.042, 0.94, -0.012), (0.074, 0.82, 0.026), (-0.074, 0.82, -0.026)]
    for dz, sc, sway in strands:
        pts = [
            (-0.228, 0.505, dz * 0.45),
            (-0.308, 0.520, dz * 0.95),
            (-0.392, 0.482, dz * 1.15),
            (-0.452 + sway * 0.4, 0.398, dz * 1.15),
            (-0.482 + sway, 0.300, dz * 1.05),
            (-0.478 + sway * 1.2, 0.196 + (1.0 - sc) * 0.30, dz * 0.90),
            (-0.452 + sway * 1.5, 0.124 + (1.0 - sc) * 0.46, dz * 0.70),
            (-0.398 + sway * 1.4, 0.092 + (1.0 - sc) * 0.52, dz * 0.50),
        ]
        w = [0.024, 0.038, 0.046, 0.044, 0.036, 0.028, 0.016, 0.003]
        tk = [0.028, 0.044, 0.052, 0.050, 0.042, 0.032, 0.018, 0.003]
        m.add(lock(pts, w, tk, side=(0, 0, 1), smooth=2), "hair")
