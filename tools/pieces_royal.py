#!/usr/bin/env python3
"""Queen / king builders.

The queen and king face +Z (towards the viewer):
  * white queen = mantri: standing in a flared angrakha, hands joined at the waist
  * brown queen = rani: seated on a high-backed semi-throne, left hand in her hair
  * white king  = raja: seated on a low slab throne, curled moustache + beard, turban with cross
  * brown king  = ancient Indian king on a tall throne, tiered mukut with cross finial

`temp` / `spat` switch the temporal (green, piece's left / +X) and
spatial (violet, piece's right / -X) marbles between glowing and spent.
"""
from __future__ import annotations

import math

import numpy as np

from pv3d import (
    Model, T, S, Rx, Ry, Rz, box, compose, cone, extrude_y, extrude_z, frustum_box,
    lathe, mirror_x, ngon_prism, octa, sphere, tube,
)


def _gem(active: bool, kind: str) -> str:
    return kind if active else "muted"


def _shoe(m: Model, mat: str, x: float, y: float, z: float, length: float = 0.19, width: float = 0.085, curl: float = 0.075, splay: float = 0.0) -> None:
    """Mughal jutti: a low shoe pointing +Z with an upturned, curled toe."""
    M = compose(T(x, y, z), Ry(splay))
    if curl > 0.0:
        # raised heel-to-toe body
        m.add(frustum_box(-0.028, 0.032, (-width * 0.5, width * 0.5, -length * 0.5, length * 0.5),
                          (-width * 0.40, width * 0.40, -length * 0.42, length * 0.38)), mat, M)
        m.add(tube([(0.0, 0.012, length * 0.34), (0.0, 0.022, length * 0.48), (0.0, 0.055, length * 0.54), (0.0, 0.095, length * 0.52)],
                   [width * 0.30, width * 0.26, width * 0.16, 0.008], n=5, sub=2), mat, M)
    else:
        m.add(frustum_box(-0.028, 0.032, (-width * 0.5, width * 0.5, -length * 0.5, length * 0.5),
                          (-width * 0.40, width * 0.40, -length * 0.42, length * 0.46)), mat, M)
    # sole rim in the dark tone
    m.add(box(0.0, -0.032, 0.0, width * 0.98, 0.014, length * 0.95), "dark", M)


def _crown(m: Model, base_y: float, cz: float, temp: bool, spat: bool, scale: float = 1.0) -> None:
    """Tall flared crown with five orbs; +X peak = temporal, -X peak = spatial."""
    M = compose(T(0.0, base_y, cz), S(scale, scale, scale))
    ctemp = _gem(temp, "temp")
    cspat = _gem(spat, "spat")
    # head band
    m.add(lathe([(0.086, 0.0), (0.102, 0.012), (0.099, 0.034), (0.083, 0.048)], n=10, cap_bottom=False, cap_top=False), "light", M)
    # flared cup
    cup = [(0.079, 0.042), (0.094, 0.072), (0.122, 0.116), (0.142, 0.165), (0.146, 0.198), (0.0, 0.202)]
    m.add(lathe(cup, n=10), "body", M)
    # marbles set into the band (left = temporal +X, right = spatial -X)
    m.add(octa(0.026, sx=0.95, sy=1.2, sz=0.7), ctemp, compose(M, T(0.068, 0.022, 0.066)))
    m.add(octa(0.026, sx=0.95, sy=1.2, sz=0.7), cspat, compose(M, T(-0.068, 0.022, 0.066)))
    # five peaks around the rim; 90 deg = front (+Z)
    peaks = [
        (90.0, 0.105, 0.036, 0.052, "light"),
        (18.0, 0.09, 0.031, 0.047, ctemp),
        (162.0, 0.09, 0.031, 0.047, cspat),
        (306.0, 0.08, 0.028, 0.045, ctemp),
        (234.0, 0.08, 0.028, 0.045, cspat),
    ]
    for ang, h, orb_r, br, orb_mat in peaks:
        a = math.radians(ang)
        r = 0.108
        px, pz = r * math.cos(a), r * math.sin(a)
        # splay each peak slightly outwards
        up = np.array([math.cos(a) * 0.28, 1.0, math.sin(a) * 0.28])
        up /= np.linalg.norm(up)
        ref = np.array([0.0, 0.0, 1.0]) if abs(up[2]) < 0.9 else np.array([1.0, 0.0, 0.0])
        right = np.cross(up, ref)
        right /= np.linalg.norm(right)
        fwd = np.cross(right, up)
        P = np.eye(4)
        P[:3, 0], P[:3, 1], P[:3, 2], P[:3, 3] = right, up, fwd, (px, 0.186, pz)
        m.add(cone(br, 0.0, h, n=5), "body", compose(M, P))
        m.add(sphere(orb_r, segs=6, rings=4), orb_mat, compose(M, P, T(0.0, h + orb_r * 0.82, 0.0)))


# ============================================================================ WHITE QUEEN (MANTRI)
def _build_mantri(m: Model, temp: bool, spat: bool) -> None:
    ctemp = _gem(temp, "temp")
    cspat = _gem(spat, "spat")

    # ---- feet and lower legs under the flared skirt
    for sx in (1.0, -1.0):
        x = 0.088 * sx
        m.add(tube([(x, 0.20, 0.0), (x, 0.12, 0.0), (x, 0.055, 0.005)], [0.052, 0.046, 0.040], n=6, sub=1, caps=False), "body")
        _shoe(m, "body", x, 0.048, 0.065, length=0.21, width=0.086, curl=0.085, splay=10.0 * sx)

    # ---- flared angrakha skirt
    skirt = [(0.365, 0.185), (0.385, 0.20), (0.345, 0.29), (0.26, 0.46), (0.165, 0.62), (0.118, 0.72), (0.0, 0.735)]
    m.add(lathe(skirt, n=12), "body", S(1.0, 1.0, 0.88))
    # hem band
    m.add(lathe([(0.386, 0.196), (0.399, 0.212), (0.376, 0.236), (0.362, 0.222)], n=12, cap_bottom=False, cap_top=False), "light", S(1.0, 1.0, 0.88))
    # overlapping angrakha panel on the skirt front (thin raised placket)
    panel = [(-0.10, 0.705), (0.075, 0.705), (0.19, 0.255), (0.06, 0.225)]
    m.add(extrude_z(panel, 0.0, 0.022), "light", compose(T(0.0, 0.0, 0.20), Rx(-19.5)))
    # tie knot and two hanging tassels at the waist front
    m.add(sphere(0.032, segs=6, rings=4), "dark", T(0.0, 0.715, 0.118))
    for sx in (1.0, -1.0):
        m.add(tube([(0.012 * sx, 0.70, 0.12), (0.04 * sx, 0.60, 0.155), (0.05 * sx, 0.50, 0.195)], [0.017, 0.015, 0.013], n=5, sub=1), "light")
        m.add(sphere(0.024, segs=5, rings=3), "dark", T(0.052 * sx, 0.488, 0.20))
    # waist sash
    m.add(lathe([(0.112, 0.70), (0.132, 0.722), (0.13, 0.755), (0.112, 0.775)], n=10, cap_bottom=False, cap_top=False), "dark", S(1.0, 1.0, 0.86))

    # ---- torso
    torso = [(0.112, 0.73), (0.102, 0.80), (0.128, 0.895), (0.155, 0.975), (0.118, 1.015), (0.058, 1.035), (0.0, 1.04)]
    m.add(lathe(torso, n=10), "body", S(1.0, 1.0, 0.80))
    # crossover angrakha lapel down the chest (dark trim line)
    m.add(tube([(0.105, 0.985, 0.055), (0.04, 0.90, 0.105), (-0.045, 0.82, 0.10), (-0.095, 0.755, 0.085)], 0.015, n=4, sub=2), "dark")

    # ---- arms folded to joined hands at the waist
    for sx in (1.0, -1.0):
        sh = (0.158 * sx, 0.955, 0.0)
        el = (0.242 * sx, 0.835, 0.03)
        wr = (0.045 * sx, 0.742, 0.125)
        m.add(sphere(0.062, segs=8, rings=4), "body", T(*sh))
        m.add(tube([sh, el, ((0.15 * sx), 0.775, 0.085), wr], [0.052, 0.046, 0.04, 0.034], n=6, sub=2), "body")
        m.add(lathe([(0.036, 0.0), (0.048, 0.012), (0.046, 0.03), (0.034, 0.042)], n=6, cap_bottom=False, cap_top=False), "light",
              compose(T(wr[0] + 0.02 * sx, wr[1] - 0.01, wr[2] - 0.012), Ry(90.0 * -sx)))
    m.add(sphere(0.05, segs=7, rings=4), "body", compose(T(0.0, 0.732, 0.148), S(1.0, 0.86, 0.9)))

    # ---- neck, head, hair
    m.add(ngon_prism(0.048, 0.046, 1.02, 1.10, n=8), "body")
    m.add(sphere(0.088, segs=10, rings=6), "body", compose(T(0.0, 1.145, 0.012), S(0.93, 1.06, 0.96)))
    m.add(sphere(0.092, segs=9, rings=5), "dark", compose(T(0.0, 1.16, -0.028), S(0.98, 1.0, 0.9)))
    m.add(sphere(0.055, segs=7, rings=4), "dark", T(0.0, 1.20, -0.105))

    # ---- crown
    _crown(m, 1.238, 0.0, temp, spat, scale=1.0)
    # two small side tresses falling by the ears, pinned with marbles
    for sx in (1.0, -1.0):
        m.add(sphere(0.024, segs=6, rings=3), ctemp if sx > 0 else cspat, T(0.087 * sx, 1.17, 0.0))


def _build_rani(m: Model, temp: bool, spat: bool) -> None:
    ctemp = _gem(temp, "temp")
    cspat = _gem(spat, "spat")

    # ---- semi-throne: plinth, seat box, tall arched back, armrests
    m.add(frustum_box(0.0, 0.14, (-0.255, 0.255, -0.265, 0.255), (-0.235, 0.235, -0.245, 0.235)), "dark")
    m.add(frustum_box(0.14, 0.45, (-0.205, 0.205, -0.245, 0.205), (-0.205, 0.205, -0.245, 0.205)), "body")
    m.add(box(0.0, 0.295, 0.212, 0.30, 0.19, 0.022), "body")
    m.add(box(0.0, 0.20, 0.224, 0.36, 0.02, 0.02), "light")
    m.add(box(0.0, 0.39, 0.224, 0.36, 0.02, 0.02), "light")
    # arched high back
    back = [(-0.245, 0.14), (0.245, 0.14), (0.245, 0.86), (0.19, 1.04), (0.09, 1.13), (0.0, 1.155), (-0.09, 1.13), (-0.19, 1.04), (-0.245, 0.86)]
    m.add(extrude_z(back, -0.30, -0.215), "body")
    inner = [(-0.175, 0.50), (0.175, 0.50), (0.175, 0.84), (0.13, 0.97), (0.055, 1.035), (0.0, 1.05), (-0.055, 1.035), (-0.13, 0.97), (-0.175, 0.84)]
    m.add(extrude_z(inner, -0.215, -0.198), "light")
    # piping along the back rim, accent-tinted on the left/right edges
    rim_pts_x = [0.245, 0.245, 0.19, 0.09, 0.0]
    rim_pts_y = [0.20, 0.86, 1.04, 1.13, 1.155]
    m.add(tube([(0.252, y, -0.205) for y in (0.18, 0.55, 0.86, 1.04)], 0.019, n=5, sub=1), ctemp)
    m.add(tube([(-0.252, y, -0.205) for y in (0.18, 0.55, 0.86, 1.04)], 0.019, n=5, sub=1), cspat)
    m.add(tube([(0.252, 0.86, -0.205), (0.20, 1.03, -0.205), (0.095, 1.128, -0.205)], 0.019, n=5, sub=1), ctemp)
    m.add(tube([(-0.252, 0.86, -0.205), (-0.20, 1.03, -0.205), (-0.095, 1.128, -0.205)], 0.019, n=5, sub=1), cspat)
    m.add(tube([(0.095, 1.128, -0.205), (0.0, 1.158, -0.205), (-0.095, 1.128, -0.205)], 0.019, n=5, sub=1), "light")
    # armrests with front posts
    for sx in (1.0, -1.0):
        m.add(box(0.252 * sx, 0.475, -0.02, 0.088, 0.055, 0.47), "body")
        m.add(box(0.252 * sx, 0.506, -0.02, 0.094, 0.018, 0.44), "light")
        m.add(frustum_box(0.14, 0.45, (0.206 * sx, 0.296 * sx, 0.105, 0.195), (0.208 * sx, 0.294 * sx, 0.11, 0.19)), "body")
        m.add(frustum_box(0.14, 0.175, (0.196 * sx, 0.306 * sx, 0.095, 0.205), (0.20 * sx, 0.302 * sx, 0.10, 0.20)), "dark")
    # seat cushion
    m.add(box(0.0, 0.462, 0.0, 0.37, 0.05, 0.41), "light")

    # ---- seated rani
    # resting (left, +X) leg: shin drops to a slipper on the plinth front
    m.add(tube([(0.105, 0.515, 0.02), (0.112, 0.50, 0.18), (0.112, 0.34, 0.225), (0.112, 0.20, 0.245), (0.112, 0.15, 0.25)], [0.078, 0.07, 0.055, 0.045, 0.042], n=6, sub=2), "body")
    _shoe(m, "body", 0.112, 0.135, 0.29, length=0.22, width=0.088, curl=0.085, splay=8.0)
    # lifted (right, -X) leg crossed over the other knee, foot dangling
    m.add(tube([(-0.105, 0.525, 0.0), (-0.085, 0.575, 0.17), (0.01, 0.60, 0.235), (0.045, 0.47, 0.265), (0.055, 0.34, 0.28), (0.06, 0.27, 0.285)],
               [0.078, 0.072, 0.062, 0.052, 0.045, 0.042], n=6, sub=2), "body")
    _shoe(m, "body", 0.06, 0.245, 0.315, length=0.20, width=0.086, curl=0.095, splay=-6.0)
    # draped skirt over hips and thighs
    skirt = [(0.235, 0.49), (0.268, 0.515), (0.255, 0.575), (0.205, 0.645), (0.145, 0.715), (0.118, 0.765), (0.0, 0.775)]
    m.add(lathe(skirt, n=12), "body", compose(T(0.0, 0.0, -0.02), S(1.0, 1.0, 1.10)))
    m.add(lathe([(0.268, 0.508), (0.285, 0.53), (0.262, 0.562), (0.246, 0.548)], n=12, cap_bottom=False, cap_top=False), "light", compose(T(0.0, 0.0, -0.02), S(1.0, 1.0, 1.10)))
    # waist sash + hanging sash end
    m.add(lathe([(0.113, 0.745), (0.134, 0.765), (0.132, 0.80), (0.114, 0.82)], n=10, cap_bottom=False, cap_top=False), "dark", compose(T(0.0, 0.0, -0.04), S(1.0, 1.0, 0.86)))
    m.add(tube([(0.10, 0.77, 0.075), (0.135, 0.70, 0.14), (0.15, 0.62, 0.19)], [0.022, 0.028, 0.02], n=5, sub=1), "light")

    # torso (slightly leaned back into the throne)
    torso = [(0.115, 0.765), (0.106, 0.83), (0.132, 0.925), (0.152, 0.995), (0.115, 1.035), (0.058, 1.055), (0.0, 1.06)]
    m.add(lathe(torso, n=10), "body", compose(T(0.0, 0.0, -0.04), S(1.0, 1.0, 0.80)))
    m.add(tube([(0.10, 1.00, 0.012), (0.04, 0.92, 0.05), (-0.04, 0.845, 0.05), (-0.092, 0.785, 0.03)], 0.015, n=4, sub=2), "dark")

    # left arm (+X): raised, hand in her hair
    m.add(sphere(0.062, segs=8, rings=4), "body", T(0.155, 0.99, -0.04))
    m.add(tube([(0.155, 0.99, -0.04), (0.252, 1.035, -0.015), (0.235, 1.15, -0.01), (0.155, 1.225, -0.01), (0.105, 1.26, -0.015)],
               [0.052, 0.048, 0.042, 0.036, 0.032], n=6, sub=2), "body")
    m.add(lathe([(0.034, 0.0), (0.046, 0.012), (0.044, 0.028), (0.032, 0.04)], n=6, cap_bottom=False, cap_top=False), "light",
          compose(T(0.175, 1.215, -0.01), Rz(38)))
    m.add(sphere(0.044, segs=7, rings=4), "body", T(0.092, 1.265, -0.015))
    # a lock of hair wound around that hand
    m.add(tube([(0.115, 1.235, -0.03), (0.10, 1.19, -0.055), (0.095, 1.13, -0.07), (0.085, 1.075, -0.075)], [0.022, 0.028, 0.026, 0.014], n=5, sub=1), "dark")

    # right arm (-X): relaxed down onto the armrest
    m.add(sphere(0.062, segs=8, rings=4), "body", T(-0.155, 0.99, -0.04))
    m.add(tube([(-0.155, 0.99, -0.04), (-0.252, 0.84, -0.02), (-0.262, 0.69, 0.075), (-0.252, 0.585, 0.115), (-0.25, 0.545, 0.135)],
               [0.052, 0.047, 0.04, 0.036, 0.033], n=6, sub=2), "body")
    m.add(lathe([(0.034, 0.0), (0.047, 0.012), (0.045, 0.028), (0.033, 0.04)], n=6, cap_bottom=False, cap_top=False), "light",
          compose(T(-0.255, 0.615, 0.10), Rx(170)))
    m.add(sphere(0.046, segs=7, rings=4), "body", compose(T(-0.25, 0.53, 0.15), S(1.0, 0.8, 1.1)))

    # neck, head, hair with a bun behind
    m.add(ngon_prism(0.048, 0.046, 1.045, 1.12, n=8), "body", T(0.0, 0.0, -0.045))
    m.add(sphere(0.09, segs=10, rings=6), "body", compose(T(0.0, 1.165, -0.035), S(0.93, 1.06, 0.96)))
    m.add(sphere(0.094, segs=9, rings=5), "dark", compose(T(0.0, 1.18, -0.075), S(0.98, 1.0, 0.9)))
    m.add(sphere(0.06, segs=7, rings=4), "dark", T(0.0, 1.20, -0.15))
    # side hair tresses with a marble each
    for sx in (1.0, -1.0):
        m.add(tube([(0.088 * sx, 1.16, -0.04), (0.098 * sx, 1.11, -0.03), (0.092 * sx, 1.06, -0.035)], [0.026, 0.024, 0.012], n=5, sub=1), "dark")
        m.add(sphere(0.024, segs=6, rings=3), ctemp if sx > 0 else cspat, T(0.094 * sx, 1.105, -0.02))

    # ---- crown
    _crown(m, 1.258, -0.035, temp, spat, scale=1.0)


def build_queen(color: str, temp: bool = True, spat: bool = True) -> Model:
    m = Model(color)
    if color == "white":
        _build_mantri(m, temp, spat)
    else:
        _build_rani(m, temp, spat)
    return m


# ============================================================================ WHITE KING (RAJA)
def _build_raja(m: Model) -> None:
    # ---- low, flat block throne with a slab back and stubby armrests
    m.add(frustum_box(0.0, 0.055, (-0.325, 0.325, -0.285, 0.275), (-0.305, 0.305, -0.265, 0.258)), "dark")
    m.add(frustum_box(0.055, 0.375, (-0.255, 0.255, -0.245, 0.235), (-0.265, 0.265, -0.255, 0.24)), "body")
    m.add(box(0.0, 0.394, 0.0, 0.545, 0.042, 0.515), "light")
    # slab backrest (peeks out at both sides of the king) with an inset panel
    m.add(frustum_box(0.415, 0.80, (-0.262, 0.262, -0.252, -0.172), (-0.25, 0.25, -0.24, -0.165)), "body")
    m.add(box(0.0, 0.812, -0.2025, 0.53, 0.03, 0.125), "light")
    m.add(box(0.0, 0.62, -0.158, 0.37, 0.27, 0.024), "light")
    # stubby armrests
    for sx in (1.0, -1.0):
        m.add(frustum_box(0.375, 0.645, (0.246 * sx, 0.336 * sx, -0.16, 0.23), (0.25 * sx, 0.33 * sx, -0.15, 0.215)), "body")
        m.add(box(0.291 * sx, 0.658, 0.03, 0.10, 0.03, 0.42), "light")
    # recessed front panel framed by corner pilasters
    m.add(box(0.0, 0.22, 0.236, 0.335, 0.215, 0.022), "light")
    for sx in (1.0, -1.0):
        m.add(box(0.243 * sx, 0.215, 0.24, 0.05, 0.30, 0.034), "body")

    # ---- legs set apart, feet on the plinth
    for sx in (1.0, -1.0):
        hip = (0.10 * sx, 0.50, -0.04)
        knee = (0.168 * sx, 0.485, 0.20)
        ankle = (0.178 * sx, 0.20, 0.25)
        heel = (0.18 * sx, 0.155, 0.255)
        m.add(tube([hip, knee], [0.086, 0.075], n=6, sub=1), "body")
        m.add(tube([knee, (0.174 * sx, 0.37, 0.238), ankle, heel], [0.07, 0.057, 0.046, 0.042], n=6, sub=2), "body")
        _shoe(m, "body", 0.18 * sx, 0.092, 0.325, length=0.225, width=0.094, curl=0.095, splay=11.0 * sx)

    # ---- dhoti drape over hips and thighs
    drape = [(0.235, 0.452), (0.272, 0.475), (0.256, 0.535), (0.205, 0.61), (0.155, 0.68), (0.127, 0.735), (0.0, 0.745)]
    m.add(lathe(drape, n=12), "body", S(1.06, 1.0, 0.98))
    m.add(lathe([(0.272, 0.472), (0.29, 0.492), (0.268, 0.525), (0.252, 0.51)], n=12, cap_bottom=False, cap_top=False), "light", S(1.06, 1.0, 0.98))
    # front pleat fan
    m.add(frustum_box(0.475, 0.735, (-0.058, 0.058, 0.255, 0.292), (-0.026, 0.026, 0.1, 0.138)), "light")
    # waist belt (kamarbandh) + tassel
    m.add(lathe([(0.116, 0.715), (0.137, 0.738), (0.135, 0.77), (0.116, 0.79)], n=10, cap_bottom=False, cap_top=False), "dark", compose(T(0.0, 0.0, -0.02), S(1.0, 1.0, 0.86)))
    m.add(octa(0.03, sx=1.1, sy=1.0, sz=0.7), "light", T(0.0, 0.74, 0.105))

    # ---- torso
    torso = [(0.12, 0.735), (0.11, 0.80), (0.142, 0.89), (0.177, 0.965), (0.13, 1.01), (0.064, 1.03), (0.0, 1.036)]
    m.add(lathe(torso, n=10), "body", compose(T(0.0, 0.0, -0.03), S(1.04, 1.0, 0.84)))
    # sash across the chest
    m.add(tube([(0.112, 1.0, 0.03), (0.05, 0.94, 0.082), (-0.03, 0.86, 0.082), (-0.10, 0.79, 0.045)], 0.021, n=5, sub=2), "dark")
    # necklace with pendant
    m.add(tube([(-0.075, 1.0, 0.03), (-0.04, 0.965, 0.07), (0.0, 0.95, 0.082), (0.04, 0.965, 0.07), (0.075, 1.0, 0.03)], 0.013, n=4, sub=2), "dark")
    m.add(octa(0.028, sx=0.9, sy=1.3, sz=0.6), "light", T(0.0, 0.93, 0.086))

    # ---- left arm (+X): hand resting on the thigh
    m.add(sphere(0.07, segs=8, rings=4), "body", T(0.172, 0.965, -0.03))
    m.add(tube([(0.172, 0.965, -0.03), (0.292, 0.80, 0.0), (0.228, 0.60, 0.10), (0.20, 0.55, 0.15)], [0.058, 0.052, 0.044, 0.04], n=6, sub=2), "body")
    m.add(lathe([(0.038, 0.0), (0.052, 0.012), (0.05, 0.03), (0.036, 0.042)], n=6, cap_bottom=False, cap_top=False), "dark",
          compose(T(0.222, 0.615, 0.095), Rz(-150)))
    m.add(sphere(0.052, segs=7, rings=4), "body", compose(T(0.19, 0.545, 0.185), S(1.0, 0.72, 1.15)))
    # ---- right arm (-X): extended out to the side, open hand
    m.add(sphere(0.07, segs=8, rings=4), "body", T(-0.172, 0.965, -0.03))
    m.add(tube([(-0.172, 0.965, -0.03), (-0.30, 0.885, 0.01), (-0.435, 0.848, 0.055), (-0.485, 0.832, 0.07)], [0.058, 0.052, 0.044, 0.04], n=6, sub=2), "body")
    m.add(lathe([(0.038, 0.0), (0.052, 0.012), (0.05, 0.03), (0.036, 0.042)], n=6, cap_bottom=False, cap_top=False), "dark",
          compose(T(-0.445, 0.843, 0.058), Rz(100)))
    m.add(sphere(0.052, segs=7, rings=4), "body", compose(T(-0.505, 0.825, 0.076), S(1.15, 0.72, 1.0)))

    # ---- neck, head, ears, nose
    m.add(ngon_prism(0.052, 0.048, 1.015, 1.095, n=8), "body", T(0.0, 0.0, -0.025))
    m.add(sphere(0.092, segs=10, rings=6), "body", compose(T(0.0, 1.14, -0.025), S(0.94, 1.06, 0.97)))
    for sx in (1.0, -1.0):
        m.add(sphere(0.024, segs=6, rings=3), "body", compose(T(0.088 * sx, 1.148, -0.02), S(0.6, 1.15, 0.9)))
    # sharp curled moustache, jaw-line beard and pointed chin beard
    for sx in (1.0, -1.0):
        m.add(tube([(0.008 * sx, 1.118, 0.066), (0.04 * sx, 1.105, 0.082), (0.075 * sx, 1.105, 0.078), (0.105 * sx, 1.125, 0.062), (0.12 * sx, 1.16, 0.046)],
                   [0.015, 0.018, 0.014, 0.01, 0.004], n=5, sub=2), "dark")
    m.add(tube([(-0.084, 1.112, -0.005), (-0.072, 1.072, 0.045), (-0.036, 1.055, 0.068), (0.0, 1.05, 0.075), (0.036, 1.055, 0.068), (0.072, 1.072, 0.045), (0.084, 1.112, -0.005)],
               0.017, n=5, sub=2), "dark")
    m.add(tube([(0.0, 1.055, 0.068), (0.0, 1.0, 0.088), (0.0, 0.945, 0.082), (0.0, 0.905, 0.07)], [0.036, 0.028, 0.017, 0.004], n=6, sub=2), "dark")
    m.add(sphere(0.022, segs=6, rings=3), "body", compose(T(0.0, 1.142, 0.068), S(0.85, 1.15, 1.0)))

    # ---- turban, wrapped fold, and cross-shaped finial
    TURB = compose(T(0.0, 0.0, -0.025), Rz(-5))
    m.add(lathe([(0.096, 1.165), (0.122, 1.19), (0.132, 1.222), (0.112, 1.255), (0.06, 1.278), (0.0, 1.285)], n=10), "body", TURB)
    ring1 = [(0.134 * math.cos(a), 1.214 + 0.03 * math.sin(a + 0.5), 0.134 * math.sin(a)) for a in [2.0 * math.pi * i / 12 for i in range(13)]]
    m.add(tube(ring1, 0.02, n=5, sub=1), "light", TURB)
    ring2 = [(0.104 * math.cos(a), 1.252 + 0.022 * math.sin(a + 2.2), 0.104 * math.sin(a)) for a in [2.0 * math.pi * i / 12 for i in range(13)]]
    m.add(tube(ring2, 0.017, n=5, sub=1), "dark", TURB)
    m.add(octa(0.036, sx=1.0, sy=0.8, sz=1.0), "light", compose(TURB, T(0.0, 1.288, 0.0)))
    # cross finial (kalgi)
    m.add(box(0.0, 1.365, 0.0, 0.034, 0.19, 0.034), "light", TURB)
    m.add(box(0.0, 1.405, 0.0, 0.15, 0.036, 0.036), "light", TURB)
    for dx, dy in ((0.085, 0.0), (-0.085, 0.0), (0.0, 0.095), (0.0, -0.075)):
        m.add(octa(0.028, sx=1.0, sy=1.0, sz=0.72), "light", compose(TURB, T(dx, 1.405 + dy, 0.0)))
    m.add(octa(0.03, sx=1.3, sy=1.3, sz=0.72), "light", compose(TURB, T(0.0, 1.405, 0.0)))


# ============================================================================ BROWN KING (MAHARAJA)
def _build_maharaja(m: Model) -> None:
    # ---- tall, queen-like throne: plinth, seat, arched back with inset panel, armrests
    m.add(frustum_box(0.0, 0.12, (-0.30, 0.30, -0.30, 0.28), (-0.282, 0.282, -0.282, 0.266)), "dark")
    m.add(frustum_box(0.12, 0.49, (-0.246, 0.246, -0.266, 0.246), (-0.238, 0.238, -0.262, 0.238)), "body")
    m.add(box(0.0, 0.30, 0.243, 0.335, 0.215, 0.022), "body")
    m.add(box(0.0, 0.415, 0.256, 0.37, 0.022, 0.02), "light")
    m.add(box(0.0, 0.19, 0.256, 0.37, 0.022, 0.02), "light")
    m.add(box(0.0, 0.30, 0.252, 0.026, 0.20, 0.02), "light")
    back = [(-0.275, 0.10), (0.275, 0.10), (0.275, 1.0), (0.22, 1.18), (0.10, 1.28), (0.0, 1.31), (-0.10, 1.28), (-0.22, 1.18), (-0.275, 1.0)]
    m.add(extrude_z(back, -0.335, -0.245), "body")
    inner = [(-0.20, 0.52), (0.20, 0.52), (0.20, 0.97), (0.155, 1.11), (0.065, 1.20), (0.0, 1.225), (-0.065, 1.20), (-0.155, 1.11), (-0.20, 0.97)]
    m.add(extrude_z(inner, -0.245, -0.226), "light")
    for sx in (1.0, -1.0):
        m.add(tube([(0.284 * sx, 0.16, -0.205), (0.284 * sx, 0.60, -0.205), (0.284 * sx, 1.0, -0.205), (0.227 * sx, 1.185, -0.205), (0.102 * sx, 1.288, -0.205), (0.0, 1.318, -0.205)],
                   0.021, n=5, sub=1), "dark")
    m.add(tube([(-0.20, 1.06, -0.222), (-0.13, 1.165, -0.222), (-0.06, 1.228, -0.222), (0.0, 1.245, -0.222), (0.06, 1.228, -0.222), (0.13, 1.165, -0.222), (0.20, 1.06, -0.222)],
               0.016, n=5, sub=1), "dark")
    # armrests
    for sx in (1.0, -1.0):
        m.add(box(0.287 * sx, 0.565, -0.02, 0.095, 0.06, 0.50), "body")
        m.add(box(0.287 * sx, 0.6, -0.02, 0.102, 0.02, 0.47), "light")
        m.add(frustum_box(0.12, 0.54, (0.24 * sx, 0.334 * sx, 0.11, 0.205), (0.242 * sx, 0.332 * sx, 0.115, 0.2)), "body")
        m.add(frustum_box(0.12, 0.158, (0.228 * sx, 0.346 * sx, 0.097, 0.22), (0.232 * sx, 0.342 * sx, 0.102, 0.214)), "dark")
    m.add(box(0.0, 0.498, 0.0, 0.42, 0.05, 0.43), "light")

    # ---- legs: left foot planted on the plinth, right leg crossed over with the foot dangling
    m.add(tube([(0.105, 0.55, 0.0), (0.115, 0.535, 0.19), (0.12, 0.36, 0.238), (0.12, 0.22, 0.258), (0.12, 0.175, 0.262)],
               [0.08, 0.073, 0.058, 0.047, 0.043], n=6, sub=2), "body")
    _shoe(m, "body", 0.12, 0.158, 0.31, length=0.235, width=0.092, curl=0.095, splay=9.0)
    m.add(tube([(-0.105, 0.56, 0.0), (-0.06, 0.618, 0.185), (0.012, 0.608, 0.248), (0.048, 0.47, 0.278), (0.058, 0.35, 0.288), (0.06, 0.287, 0.292)],
               [0.08, 0.073, 0.064, 0.054, 0.046, 0.043], n=6, sub=2), "body")
    _shoe(m, "body", 0.06, 0.265, 0.32, length=0.215, width=0.09, curl=0.105, splay=-7.0)

    # ---- dhoti drape, hem, front pleat, sash
    drape = [(0.255, 0.46), (0.292, 0.49), (0.278, 0.56), (0.225, 0.65), (0.155, 0.75), (0.125, 0.80), (0.0, 0.812)]
    m.add(lathe(drape, n=12), "body", compose(T(0.0, 0.0, -0.01), S(1.05, 1.0, 1.10)))
    m.add(lathe([(0.292, 0.487), (0.31, 0.508), (0.288, 0.545), (0.272, 0.528)], n=12, cap_bottom=False, cap_top=False), "light",
          compose(T(0.0, 0.0, -0.01), S(1.05, 1.0, 1.10)))
    m.add(frustum_box(0.468, 0.80, (-0.082, 0.082, 0.262, 0.326), (-0.032, 0.032, 0.10, 0.138)), "light")
    m.add(lathe([(0.122, 0.775), (0.146, 0.80), (0.143, 0.832), (0.124, 0.855)], n=10, cap_bottom=False, cap_top=False), "light", compose(T(0.0, 0.0, -0.02), S(1.0, 1.0, 0.86)))
    m.add(tube([(0.10, 0.79, 0.075), (0.14, 0.72, 0.135), (0.152, 0.65, 0.185)], [0.02, 0.026, 0.017], n=5, sub=1), "light")
    m.add(sphere(0.03, segs=6, rings=3), "dark", T(0.154, 0.635, 0.193))

    # ---- torso, sacred thread / sash, pendant
    torso = [(0.128, 0.80), (0.118, 0.87), (0.15, 0.965), (0.178, 1.035), (0.13, 1.08), (0.064, 1.10), (0.0, 1.105)]
    m.add(lathe(torso, n=10), "body", compose(T(0.0, 0.0, -0.04), S(1.06, 1.0, 0.82)))
    m.add(tube([(0.115, 1.065, 0.028), (0.06, 1.0, 0.075), (-0.01, 0.92, 0.086), (-0.09, 0.84, 0.055)], 0.022, n=5, sub=2), "light")
    m.add(tube([(-0.07, 1.05, 0.035), (-0.035, 1.015, 0.072), (0.0, 1.0, 0.086), (0.035, 1.015, 0.072), (0.07, 1.05, 0.035)], 0.012, n=4, sub=2), "dark")
    m.add(octa(0.03, sx=0.9, sy=1.3, sz=0.6), "light", T(0.0, 0.978, 0.09))

    # ---- right arm (-X): resting on the armrest
    m.add(sphere(0.072, segs=8, rings=4), "body", T(-0.17, 1.025, -0.045))
    m.add(tube([(-0.17, 1.025, -0.045), (-0.287, 0.865, -0.02), (-0.30, 0.69, 0.08), (-0.292, 0.63, 0.13)], [0.06, 0.052, 0.044, 0.04], n=6, sub=2), "body")
    m.add(lathe([(0.038, 0.0), (0.052, 0.012), (0.05, 0.03), (0.036, 0.042)], n=6, cap_bottom=False, cap_top=False), "light",
          compose(T(-0.298, 0.705, 0.07), Rz(165)))
    m.add(sphere(0.05, segs=7, rings=4), "body", compose(T(-0.288, 0.63, 0.145), S(1.0, 0.8, 1.15)))
    # ---- left arm (+X): raised in front of the chest, holding a jewel
    m.add(sphere(0.072, segs=8, rings=4), "body", T(0.17, 1.025, -0.045))
    m.add(tube([(0.17, 1.025, -0.045), (0.294, 0.895, 0.02), (0.20, 0.935, 0.13), (0.118, 0.98, 0.165)], [0.06, 0.052, 0.044, 0.04], n=6, sub=2), "body")
    m.add(lathe([(0.038, 0.0), (0.052, 0.012), (0.05, 0.03), (0.036, 0.042)], n=6, cap_bottom=False, cap_top=False), "light",
          compose(T(0.19, 0.94, 0.118), Rz(-115)))
    m.add(sphere(0.052, segs=7, rings=4), "body", compose(T(0.098, 0.995, 0.172), S(1.05, 0.95, 0.85)))
    m.add(octa(0.032, sx=0.9, sy=1.25, sz=0.9), "light", T(0.10, 1.035, 0.20))

    # ---- neck, head, ears with long lobes, small moustache
    m.add(ngon_prism(0.052, 0.048, 1.09, 1.165, n=8), "body", T(0.0, 0.0, -0.04))
    m.add(sphere(0.094, segs=10, rings=6), "body", compose(T(0.0, 1.205, -0.035), S(0.95, 1.06, 0.97)))
    for sx in (1.0, -1.0):
        m.add(sphere(0.026, segs=6, rings=3), "body", compose(T(0.092 * sx, 1.215, -0.03), S(0.6, 1.15, 0.95)))
        m.add(tube([(0.10 * sx, 1.20, -0.03), (0.106 * sx, 1.15, -0.032), (0.102 * sx, 1.105, -0.032)], [0.017, 0.02, 0.022], n=5, sub=1), "body")
        m.add(sphere(0.025, segs=5, rings=3), "body", T(0.102 * sx, 1.093, -0.032))
        m.add(tube([(0.008 * sx, 1.183, 0.052), (0.04 * sx, 1.172, 0.064), (0.07 * sx, 1.178, 0.056), (0.088 * sx, 1.196, 0.04)], [0.012, 0.014, 0.011, 0.004], n=5, sub=2), "dark")
    m.add(sphere(0.022, segs=6, rings=3), "body", compose(T(0.0, 1.208, 0.058), S(0.85, 1.15, 1.0)))
    # chin beard tuft
    m.add(cone(0.03, 0.0, 0.075, n=5), "dark", compose(T(0.0, 1.115, 0.036), Rx(180)))

    # ---- mukut: flared brim, three diminishing tiers, knob, cross finial
    MUK = T(0.0, 1.295, -0.035)
    m.add(lathe([(0.092, 0.0), (0.108, 0.012), (0.105, 0.036), (0.09, 0.05)], n=10, cap_bottom=False, cap_top=False), "light", MUK)
    m.add(lathe([(0.092, 0.045), (0.158, 0.052), (0.165, 0.068), (0.152, 0.08), (0.09, 0.088), (0.0, 0.09)], n=10), "body", MUK)
    m.add(lathe([(0.085, 0.085), (0.082, 0.13), (0.07, 0.172)], n=10, cap_bottom=False, cap_top=True), "body", MUK)
    m.add(lathe([(0.066, 0.164), (0.097, 0.174), (0.094, 0.192), (0.06, 0.198)], n=10, cap_bottom=False, cap_top=False), "light", MUK)
    m.add(lathe([(0.062, 0.196), (0.056, 0.236), (0.044, 0.272)], n=10, cap_bottom=False, cap_top=True), "body", MUK)
    m.add(lathe([(0.04, 0.264), (0.07, 0.272), (0.067, 0.287), (0.036, 0.292)], n=10, cap_bottom=False, cap_top=False), "light", MUK)
    m.add(lathe([(0.038, 0.29), (0.026, 0.327), (0.013, 0.352), (0.0, 0.36)], n=10, cap_bottom=False, cap_top=True), "body", MUK)
    m.add(sphere(0.03, segs=7, rings=4), "light", compose(MUK, T(0.0, 0.375, 0.0), S(1.0, 0.85, 1.0)))
    m.add(box(0.0, 0.475, 0.0, 0.036, 0.185, 0.036), "light", MUK)
    m.add(box(0.0, 0.505, 0.0, 0.15, 0.036, 0.036), "light", MUK)
    for dx, dy in ((0.086, 0.0), (-0.086, 0.0), (0.0, 0.098), (0.0, -0.08)):
        m.add(octa(0.03, sx=1.0, sy=1.0, sz=0.72), "light", compose(MUK, T(dx, 0.505 + dy, 0.0)))
    m.add(octa(0.032, sx=1.3, sy=1.3, sz=0.72), "light", compose(MUK, T(0.0, 0.505, 0.0)))


def build_king(color: str) -> Model:
    m = Model(color)
    if color == "white":
        _build_raja(m)
    else:
        _build_maharaja(m)
        m = m.transformed(S(0.90, 0.90, 0.90))
    return m
