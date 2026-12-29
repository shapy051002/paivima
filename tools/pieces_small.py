#!/usr/bin/env python3
"""Pawn (pyada) and knight (ashva) builders."""
from __future__ import annotations

import math

import numpy as np

from pv3d import (
    Model, T, S, Rx, Ry, Rz, box, compose, cone, extrude_z, frustum_box, lathe,
    ngon_prism, octa, sphere, tube,
)
from knight_hair import knight_mane_down, knight_mane_up, knight_tail


def _shield_geo(scale: float = 1.0):
    poly = [
        (0.0, 0.21), (-0.075, 0.155), (-0.115, 0.07), (-0.11, -0.04), (-0.06, -0.14),
        (0.0, -0.21), (0.06, -0.14), (0.11, -0.04), (0.115, 0.07), (0.075, 0.155),
    ]
    poly = [(x * scale, y * scale) for x, y in poly]
    inner = [(x * 0.68, y * 0.68) for x, y in poly]
    return poly, inner


def add_shield(m: Model, color: str, M, scale: float = 1.0) -> None:
    """Almond shield lying in local XY, face towards local +Z."""
    poly, inner = _shield_geo(scale)
    white = color == "white"
    inner_mat = "dark" if white else "light"
    boss_mat = "light" if white else "dark"
    m.add(extrude_z(poly, -0.016 * scale, 0.016 * scale), "body", M)
    m.add(extrude_z(inner, 0.014 * scale, 0.030 * scale), inner_mat, M)
    m.add(octa(0.042 * scale, sy=1.15), boss_mat, compose(M, T(0.0, 0.0, 0.045 * scale)))
    # rim spine strip down the centre back
    m.add(box(0.0, 0.0, -0.024 * scale, 0.035 * scale, 0.30 * scale, 0.025 * scale), "dark", M)


def add_curved_blade(m: Model, M, blade_mat: str = "light", guard_mat: str = "dark", scale: float = 1.0) -> None:
    """Talwar-style curved blade rising along local +Y with the tip curving towards -X."""
    poly = [
        (0.036, 0.02), (0.045, 0.18), (0.03, 0.32), (-0.015, 0.44), (-0.095, 0.54),
        (-0.055, 0.43), (-0.005, 0.31), (0.012, 0.18), (-0.005, 0.03),
    ]
    if scale != 1.0:
        poly = [(x * scale, y * scale) for x, y in poly]
    m.add(extrude_z(poly, -0.011 * scale, 0.011 * scale), blade_mat, M)
    # fullered spine ridge
    m.add(box(0.012 * scale, 0.22 * scale, 0.0, 0.016 * scale, 0.30 * scale, 0.028 * scale), guard_mat, M)
    # cross guard and grip
    m.add(box(0.0, 0.022 * scale, 0.0, 0.13 * scale, 0.03 * scale, 0.05 * scale), guard_mat, M)
    m.add(ngon_prism(0.021 * scale, 0.018 * scale, -0.11 * scale, 0.02 * scale, n=6), "dark", M)
    m.add(sphere(0.028 * scale, segs=6, rings=4), guard_mat, compose(M, T(0.0, -0.12 * scale, 0.0)))


def add_spear(m: Model, M, length: float = 0.90, shaft_mat: str = "light", blade_mat: str = "light", tip: float = 0.15) -> None:
    """Straight spear along local +Y from y=0 to y=length+tip."""
    m.add(ngon_prism(0.012, 0.012, 0.0, length, n=6), shaft_mat, M)
    poly = [(0.0, 0.0), (-0.048, 0.062), (-0.016, 0.09), (0.0, 0.12 + tip * 0.6), (0.016, 0.09), (0.048, 0.062)]
    m.add(extrude_z(poly, -0.012, 0.012), blade_mat, compose(M, T(0.0, length - 0.015, 0.0)))
    m.add(ngon_prism(0.021, 0.021, length - 0.05, length - 0.025, n=6), "dark", M)
    m.add(ngon_prism(0.020, 0.020, 0.5 * length - 0.03, 0.5 * length + 0.03, n=6), "dark", M)


# ============================================================================ PAWN
def build_pawn(color: str) -> Model:
    m = Model(color)
    white = color == "white"

    body_profile = [
        (0.0, 0.0), (0.235, 0.0), (0.27, 0.022), (0.275, 0.055), (0.25, 0.085),
        (0.225, 0.10), (0.232, 0.135), (0.205, 0.16), (0.145, 0.19), (0.11, 0.235),
        (0.10, 0.29), (0.112, 0.335), (0.15, 0.375), (0.175, 0.40), (0.185, 0.425),
        (0.17, 0.455), (0.12, 0.47), (0.0, 0.478),
    ]
    m.add(lathe(body_profile, n=12), "body")
    m.add(lathe([(0.238, 0.104), (0.246, 0.122), (0.246, 0.14), (0.236, 0.156)], n=12), "dark")
    m.add(lathe([(0.13, 0.448), (0.168, 0.46), (0.17, 0.48), (0.145, 0.492)], n=12), "light")
    # turban-like round head
    m.add(sphere(0.122, segs=12, rings=6), "body", compose(T(0.0, 0.588, 0.0), S(1.0, 1.10, 1.0)))
    m.add(lathe([(0.0, 0.70), (0.028, 0.70), (0.03, 0.712), (0.0, 0.722)], n=8), "light", T(0.0, 0.0, 0.0))

    # shield arm (piece's right hand, viewer-left in the front view)
    m.add(tube([(-0.135, 0.415, 0.02), (-0.215, 0.365, 0.075), (-0.248, 0.33, 0.115)], [0.048, 0.042, 0.036], n=6, sub=2), "body")
    m.add(sphere(0.04, segs=6, rings=4), "body", T(-0.25, 0.325, 0.12))

    shield_M = compose(T(-0.325, 0.35, 0.165), Ry(-32), Rz(6))
    add_shield(m, color, shield_M, scale=1.0)

    if white:
        # spear arm
        m.add(tube([(0.135, 0.415, 0.02), (0.215, 0.435, 0.075), (0.25, 0.445, 0.11)], [0.048, 0.042, 0.036], n=6, sub=2), "body")
        m.add(sphere(0.04, segs=6, rings=4), "body", T(0.253, 0.45, 0.112))
        add_spear(m, T(0.258, 0.02, 0.115), length=0.86, tip=0.15)
    else:
        # sword arm raised, curved talwar above the shoulder
        m.add(tube([(0.135, 0.415, 0.02), (0.215, 0.43, 0.075), (0.258, 0.485, 0.105)], [0.048, 0.042, 0.036], n=6, sub=2), "body")
        m.add(sphere(0.042, segs=6, rings=4), "body", T(0.262, 0.495, 0.108))
        add_curved_blade(m, compose(T(0.262, 0.505, 0.108), Rz(-5), Rx(-8)), scale=0.94)
    return m


# ============================================================================ KNIGHT
def _spike(m: Model, mat: str, base, direction, length: float, radius: float, sides: int = 4) -> None:
    d = direction / max(1e-9, float((direction ** 2).sum()) ** 0.5)
    # cone points +Y; rotate +Y onto d
    up = d
    ref = (0.0, 0.0, 1.0) if abs(up[2]) < 0.9 else (1.0, 0.0, 0.0)
    right = np.cross(up, ref)
    right /= max(1e-9, float(np.linalg.norm(right)))
    fwd = np.cross(right, up)
    M = np.eye(4)
    M[:3, 0], M[:3, 1], M[:3, 2], M[:3, 3] = right, up, fwd, base
    m.add(cone(radius, 0.0, length, n=sides, rot=math.pi / 4), mat, M)


def build_knight(color: str) -> Model:
    m = Model(color)
    white = color == "white"
    mane_mat = "dark"
    hoof_mat = "dark"

    # ---- horse body (rearing), local +X = forward
    m.add(sphere(0.155, segs=10, rings=6), "body", compose(T(-0.02, 0.52, 0.0), Rz(36), S(1.48, 0.96, 0.84)))
    m.add(sphere(0.145, segs=10, rings=6), "body", compose(T(-0.17, 0.455, 0.0), S(1.0, 1.0, 0.88)))

    # neck + head
    m.add(tube([(0.10, 0.60, 0.0), (0.19, 0.72, 0.0), (0.265, 0.845, 0.0), (0.315, 0.915, 0.0)], [0.12, 0.10, 0.08, 0.068], n=6, sub=2), "body")
    m.add(sphere(0.078, segs=8, rings=5), "body", compose(T(0.37, 0.885, 0.0), Rz(-32), S(1.35, 0.92, 0.84)))
    m.add(sphere(0.056, segs=8, rings=4), "body", compose(T(0.462, 0.813, 0.0), S(0.92, 0.9, 0.88)))
    for sz in (1.0, -1.0):
        m.add(sphere(0.013, segs=6, rings=3), "dark", T(0.365, 0.925, 0.056 * sz))
        m.add(cone(0.036, 0.0, 0.105, n=4, rot=math.pi / 4), "body", compose(T(0.305, 0.955, 0.048 * sz), Rz(24), Rx(-12 * sz)))

    # mane and tail: combed, flowing locks (white: swept up and back, brown: cascading down the neck)
    if white:
        knight_mane_up(m)
    else:
        knight_mane_down(m)
    knight_tail(m)

    # hind legs planted on the ground
    for sz in (1.0, -1.0):
        m.add(tube([
            (-0.19, 0.43, 0.085 * sz), (-0.255, 0.27, 0.085 * sz), (-0.235, 0.12, 0.08 * sz), (-0.17, 0.015, 0.08 * sz),
        ], [0.085, 0.06, 0.042, 0.05], n=6, sub=2), "body")
        m.add(frustum_box(0.0, 0.055, (-0.225, -0.115, 0.04 * sz, 0.122 * sz), (-0.205, -0.135, 0.05 * sz, 0.112 * sz)), hoof_mat)

    # raised forelegs (pawing)
    fore = [
        ([(0.10, 0.61, 0.088), (0.24, 0.57, 0.095), (0.34, 0.44, 0.095), (0.31, 0.33, 0.09)], [0.068, 0.052, 0.038, 0.045]),
        ([(0.10, 0.58, -0.088), (0.22, 0.50, -0.095), (0.29, 0.37, -0.095), (0.235, 0.255, -0.09)], [0.068, 0.052, 0.038, 0.045]),
    ]
    for pts, rad in fore:
        m.add(tube(pts, rad, n=6, sub=2), "body")
        hx, hy, hz = pts[-1]
        m.add(box(hx + 0.005, hy - 0.02, hz, 0.085, 0.06, 0.075), hoof_mat)

    # saddle blanket
    m.add(frustum_box(0.0, 0.04, (-0.135, 0.085, -0.12, 0.12), (-0.12, 0.07, -0.105, 0.105)), "light",
          compose(T(-0.045, 0.63, 0.0), Rz(36)))
    m.add(frustum_box(-0.20, -0.02, (-0.09, 0.07, -0.115, 0.115), (-0.10, 0.06, -0.125, 0.125)), "dark",
          compose(T(-0.045, 0.63, 0.0), Rz(36)))

    # ---- rider, local origin at the saddle seat
    rider = compose(T(-0.04, 0.655, 0.0), Rz(10))
    m.add(lathe([(0.088, 0.0), (0.10, 0.045), (0.083, 0.13), (0.096, 0.165), (0.07, 0.195), (0.0, 0.20)], n=8),
          "body", compose(rider, S(1.0, 1.0, 0.82)))
    m.add(lathe([(0.096, 0.025), (0.103, 0.038), (0.097, 0.052)], n=8), "light", compose(rider, S(1.0, 1.0, 0.84)))
    m.add(sphere(0.076, segs=8, rings=5), "body", compose(rider, T(0.012, 0.272, 0.0), S(1.0, 1.05, 0.96)))
    m.add(lathe([(0.062, 0.205), (0.088, 0.218), (0.09, 0.236), (0.066, 0.246)], n=8), "light", rider)

    # legs down the horse's flanks
    for sz in (1.0, -1.0):
        m.add(tube([(0.0, 0.03, 0.072 * sz), (0.075, -0.015, 0.105 * sz), (0.095, -0.15, 0.105 * sz)], [0.05, 0.046, 0.038], n=6, sub=2),
              "body", rider)
        m.add(box(0.108, -0.175, 0.105 * sz, 0.085, 0.055, 0.06), "dark", rider)

    # shield held on the far side / back
    shield_M = compose(rider, T(-0.03, 0.09, -0.115), Ry(205), Rz(-8), S(0.82, 0.82, 0.82))
    add_shield(m, color, shield_M, scale=1.0)

    if white:
        # spear arm: reaches forward, long spear diagonal across the body
        m.add(tube([(0.02, 0.16, 0.085), (0.12, 0.115, 0.11), (0.185, 0.155, 0.12)], [0.046, 0.04, 0.036], n=6, sub=2), "body", rider)
        m.add(sphere(0.04, segs=6, rings=4), "body", compose(rider, T(0.195, 0.163, 0.122)))
        hand = np.array([0.195, 0.165, 0.122])
        d = np.array([0.62, 0.78, 0.03])
        d = d / np.linalg.norm(d)
        p0 = hand - d * 0.40
        p1 = hand + d * 0.46
        m.add(tube([p0, p1], [0.012, 0.012], n=6, sub=1, caps=True), "light", rider)
        # leaf tip
        tip_base = p1 - d * 0.01
        poly = [(0.0, 0.0), (-0.045, 0.06), (-0.015, 0.085), (0.0, 0.135), (0.015, 0.085), (0.045, 0.06)]
        tipM = compose(rider, T(*tip_base), Rz(-38.5), Rx(2))
        m.add(extrude_z(poly, -0.01, 0.01), "light", tipM)
    else:
        # sword arm raised, curved blade above the rider
        m.add(tube([(0.02, 0.16, -0.085), (0.10, 0.225, -0.11), (0.15, 0.30, -0.105)], [0.046, 0.04, 0.036], n=6, sub=2), "body", rider)
        m.add(sphere(0.04, segs=6, rings=4), "body", compose(rider, T(0.157, 0.312, -0.105)))
        add_curved_blade(m, compose(rider, T(0.157, 0.318, -0.105), Rz(24), Ry(14)), scale=0.78)

    # final 3/4 presentation turn
    return m.transformed(Ry(-24))
