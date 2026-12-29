#!/usr/bin/env python3
"""Core mesh helpers and a tiny binary-glTF writer for the Paivima piece models.

Everything is flat shaded (faceted low-poly): each triangle owns its three
vertices so glTF stores per-face normals without needing an importer trick.
Coordinate system matches Godot: +Y up, +Z towards the viewer (front), +X right.
"""
from __future__ import annotations

import json
import math
import os
import struct

import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_DIR = os.path.join(ROOT, "assets", "pieces", "models")

# --------------------------------------------------------------------------- palettes
PALETTES = {
    "black": {
        "body": (0.440, 0.215, 0.180, 1.0),
        "dark": (0.250, 0.110, 0.090, 1.0),
        "light": (0.575, 0.305, 0.250, 1.0),
        "hair": (0.345, 0.158, 0.124, 1.0),
        "muted": (0.465, 0.230, 0.195, 1.0),
    },
    "white": {
        "body": (0.905, 0.875, 0.815, 1.0),
        "dark": (0.625, 0.645, 0.685, 1.0),
        "light": (0.975, 0.95, 0.895, 1.0),
        "hair": (0.660, 0.680, 0.720, 1.0),
        "muted": (0.78, 0.76, 0.71, 1.0),
    },
}
ACCENTS = {
    # Authored as sRGB. Kept saturated so the linear conversion + emissive do not wash out.
    "temp": {"base": (0.16, 0.80, 0.34, 1.0), "emissive": (0.07, 0.46, 0.16)},
    "spat": {"base": (0.62, 0.22, 0.92, 1.0), "emissive": (0.38, 0.14, 0.62)},
}


def srgb_to_linear(c: float) -> float:
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def lin_rgba(rgba) -> list[float]:
    """Our palettes are authored as display (sRGB) colours; glTF factors are linear."""
    r, g, b, a = rgba
    return [round(srgb_to_linear(r), 5), round(srgb_to_linear(g), 5), round(srgb_to_linear(b), 5), a]


def lin_rgb(rgb) -> list[float]:
    r, g, b = rgb
    return [round(srgb_to_linear(r), 5), round(srgb_to_linear(g), 5), round(srgb_to_linear(b), 5)]
ROUGHNESS = {"body": 0.62, "dark": 0.66, "light": 0.52, "hair": 0.58, "muted": 0.6, "temp": 0.32, "spat": 0.32}


# --------------------------------------------------------------------------- transforms
def T(x: float, y: float, z: float) -> np.ndarray:
    m = np.eye(4)
    m[:3, 3] = (x, y, z)
    return m


def S(x: float, y: float, z: float) -> np.ndarray:
    m = np.eye(4)
    m[0, 0], m[1, 1], m[2, 2] = x, y, z
    return m


def Rx(deg: float) -> np.ndarray:
    a = math.radians(deg)
    c, s = math.cos(a), math.sin(a)
    m = np.eye(4)
    m[1, 1], m[1, 2], m[2, 1], m[2, 2] = c, -s, s, c
    return m


def Ry(deg: float) -> np.ndarray:
    a = math.radians(deg)
    c, s = math.cos(a), math.sin(a)
    m = np.eye(4)
    m[0, 0], m[0, 2], m[2, 0], m[2, 2] = c, s, -s, c
    return m


def Rz(deg: float) -> np.ndarray:
    a = math.radians(deg)
    c, s = math.cos(a), math.sin(a)
    m = np.eye(4)
    m[0, 0], m[0, 1], m[1, 0], m[1, 1] = c, -s, s, c
    return m


def compose(*ms: np.ndarray) -> np.ndarray:
    out = np.eye(4)
    for m in ms:
        out = out @ m
    return out


def mirror_x() -> np.ndarray:
    return S(-1.0, 1.0, 1.0)


# --------------------------------------------------------------------------- primitives
Geo = tuple[np.ndarray, np.ndarray]   # (verts (N,3), faces (M,3))


def box(cx: float, cy: float, cz: float, sx: float, sy: float, sz: float) -> Geo:
    x0, x1 = cx - sx * 0.5, cx + sx * 0.5
    y0, y1 = cy - sy * 0.5, cy + sy * 0.5
    z0, z1 = cz - sz * 0.5, cz + sz * 0.5
    return frustum_box(y0, y1, (x0, x1, z0, z1), (x0, x1, z0, z1))


def frustum_box(y0: float, y1: float, bottom: tuple, top: tuple) -> Geo:
    """bottom/top = (x0, x1, z0, z1) rectangles; handy for tapered blocks."""
    bx0, bx1, bz0, bz1 = bottom
    tx0, tx1, tz0, tz1 = top
    v = np.array([
        (bx0, y0, bz0), (bx1, y0, bz0), (tx1, y1, tz0), (tx0, y1, tz0),
        (bx0, y0, bz1), (bx1, y0, bz1), (tx1, y1, tz1), (tx0, y1, tz1),
    ], dtype=float)
    f = np.array([
        (4, 5, 6), (4, 6, 7), (1, 0, 3), (1, 3, 2), (0, 4, 7), (0, 7, 3),
        (5, 1, 2), (5, 2, 6), (3, 7, 6), (3, 6, 2), (0, 1, 5), (0, 5, 4),
    ], dtype=int)
    return v, f


def lathe(profile, n: int = 10, rot: float = 0.0, cap_bottom: bool = True, cap_top: bool = True) -> Geo:
    """Revolve a (radius, y) profile around Y. Points with r=0 become apexes."""
    verts: list = []
    faces: list = []
    rings: list = []
    for r, y in profile:
        if r <= 1e-9:
            verts.append((0.0, float(y), 0.0))
            rings.append(("apex", len(verts) - 1))
        else:
            idx = []
            for i in range(n):
                a = rot + 2.0 * math.pi * i / n
                verts.append((r * math.cos(a), float(y), r * math.sin(a)))
                idx.append(len(verts) - 1)
            rings.append(("ring", idx))
    for k in range(len(rings) - 1):
        ka, ia = rings[k]
        kb, ib = rings[k + 1]
        if ka == "ring" and kb == "ring":
            for i in range(n):
                j = (i + 1) % n
                faces.append((ia[i], ib[i], ia[j]))
                faces.append((ib[i], ib[j], ia[j]))
        elif ka == "apex" and kb == "ring":
            for i in range(n):
                faces.append((ia, ib[i], ib[(i + 1) % n]))
        elif ka == "ring" and kb == "apex":
            for i in range(n):
                faces.append((ia[i], ib, ia[(i + 1) % n]))
    if cap_bottom and rings and rings[0][0] == "ring":
        c = len(verts)
        verts.append((0.0, float(profile[0][1]), 0.0))
        r0 = rings[0][1]
        for i in range(n):
            faces.append((c, r0[(i + 1) % n], r0[i]))
    if cap_top and rings and rings[-1][0] == "ring":
        c = len(verts)
        verts.append((0.0, float(profile[-1][1]), 0.0))
        rt = rings[-1][1]
        for i in range(n):
            faces.append((c, rt[i], rt[(i + 1) % n]))
    return np.array(verts, dtype=float), np.array(faces, dtype=int)


def sphere(r: float, segs: int = 8, rings: int = 5) -> Geo:
    prof = [(0.0, -r)]
    for k in range(1, rings):
        phi = -math.pi / 2 + math.pi * k / rings
        prof.append((r * math.cos(phi), r * math.sin(phi)))
    prof.append((0.0, r))
    return lathe(prof, n=segs)


def ngon_prism(r0: float, r1: float, y0: float, y1: float, n: int = 8, rot: float = 0.0) -> Geo:
    return lathe([(r0, y0), (r1, y1)], n=n, rot=rot)


def cone(r: float, y0: float, y1: float, n: int = 8, rot: float = 0.0) -> Geo:
    return lathe([(r, y0), (0.0, y1)], n=n, rot=rot)


# --------------------------------------------------------------------------- polygons / extrusion
def _area2(a, b, c) -> float:
    return (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0])


def triangulate_poly(poly) -> tuple[list[tuple[float, float]], list[tuple[int, int, int]]]:
    """Ear clipping for a simple 2D polygon; returns CCW points and CCW triangles."""
    pts: list[tuple[float, float]] = []
    for p in poly:
        q = (float(p[0]), float(p[1]))
        if not pts or abs(q[0] - pts[-1][0]) + abs(q[1] - pts[-1][1]) > 1e-9:
            pts.append(q)
    if len(pts) > 1 and abs(pts[0][0] - pts[-1][0]) + abs(pts[0][1] - pts[-1][1]) < 1e-9:
        pts.pop()
    area = sum(pts[i][0] * pts[(i + 1) % len(pts)][1] - pts[(i + 1) % len(pts)][0] * pts[i][1] for i in range(len(pts)))
    if area < 0:
        pts.reverse()
    idx = list(range(len(pts)))
    tris: list[tuple[int, int, int]] = []
    guard = 0
    while len(idx) > 3 and guard < 10000:
        guard += 1
        found = False
        for k in range(len(idx)):
            i0, i1, i2 = idx[k - 1], idx[k], idx[(k + 1) % len(idx)]
            a, b, c = pts[i0], pts[i1], pts[i2]
            if _area2(a, b, c) <= 1e-12:
                continue
            inside = False
            for j in idx:
                if j in (i0, i1, i2):
                    continue
                p = pts[j]
                if _area2(a, b, p) >= -1e-12 and _area2(b, c, p) >= -1e-12 and _area2(c, a, p) >= -1e-12:
                    inside = True
                    break
            if inside:
                continue
            tris.append((i0, i1, i2))
            idx.pop(k)
            found = True
            break
        if not found:
            break
    if len(idx) == 3:
        tris.append((idx[0], idx[1], idx[2]))
    return pts, tris


def extrude_z(poly_xy, z0: float, z1: float) -> Geo:
    """Extrude a 2D polygon given in the XY plane along Z."""
    pts, tris = triangulate_poly(poly_xy)
    n = len(pts)
    verts = [(x, y, z1) for x, y in pts] + [(x, y, z0) for x, y in pts]
    faces: list = []
    for a, b, c in tris:
        faces.append((a, b, c))
        faces.append((n + a, n + c, n + b))
    for i in range(n):
        j = (i + 1) % n
        b_i, b_j, t_i, t_j = n + i, n + j, i, j
        faces.append((b_i, b_j, t_i))
        faces.append((t_i, b_j, t_j))
    return np.array(verts, dtype=float), np.array(faces, dtype=int)


def extrude_y(poly_xz, y0: float, y1: float) -> Geo:
    """Extrude a 2D polygon given in the XZ plane (top view) along Y."""
    pts, tris = triangulate_poly(poly_xz)
    n = len(pts)
    verts = [(x, y0, z) for x, z in pts] + [(x, y1, z) for x, z in pts]
    faces: list = []
    for a, b, c in tris:
        faces.append((n + a, n + c, n + b))    # top (+Y)
        faces.append((a, b, c))                # bottom (-Y)
    for i in range(n):
        j = (i + 1) % n
        b_i, b_j, t_i, t_j = i, j, n + i, n + j
        faces.append((b_i, t_i, b_j))
        faces.append((t_i, t_j, b_j))
    return np.array(verts, dtype=float), np.array(faces, dtype=int)


# --------------------------------------------------------------------------- tubes / lofts
def _catmull(points: np.ndarray, sub: int) -> np.ndarray:
    if sub <= 1 or len(points) < 3:
        return points
    out = []
    pts = np.vstack([points[0] + (points[0] - points[1]), points, points[-1] + (points[-1] - points[-2])])
    for i in range(1, len(pts) - 2):
        p0, p1, p2, p3 = pts[i - 1], pts[i], pts[i + 1], pts[i + 2]
        for s in range(sub):
            t = s / sub
            t2, t3 = t * t, t * t * t
            out.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2 + (-p0 + 3 * p1 - 3 * p2 + p3) * t3))
    out.append(points[-1])
    return np.array(out, dtype=float)


def tube(points, radii, n: int = 6, sub: int = 3, caps: bool = True) -> Geo:
    """Sweep an n-gon along a polyline. radii: scalar, list of scalars or list of (rx, ry)."""
    pts = np.array(points, dtype=float)
    m = len(pts)
    if not isinstance(radii, (list, tuple, np.ndarray)):
        radii = [radii] * m
    rad = []
    for r in radii:
        if isinstance(r, (list, tuple, np.ndarray)):
            rad.append((float(r[0]), float(r[1])))
        else:
            rad.append((float(r), float(r)))
    centers = _catmull(pts, sub)
    r_interp = []
    for k in range(len(rad)):
        for s in range(sub):
            r_interp.append(rad[k])
    r_interp.append(rad[-1])
    r_interp = r_interp[: len(centers)]
    tangents = []
    for i in range(len(centers)):
        a = centers[max(0, i - 1)]
        b = centers[min(len(centers) - 1, i + 1)]
        t = b - a
        ln = np.linalg.norm(t)
        tangents.append(t / ln if ln > 1e-9 else np.array([0.0, 1.0, 0.0]))
    t0 = tangents[0]
    ref = np.array([0.0, 0.0, 1.0]) if abs(t0[2]) < 0.9 else np.array([1.0, 0.0, 0.0])
    right = np.cross(t0, ref)
    right /= max(1e-9, np.linalg.norm(right))
    verts: list = []
    rings: list = []
    prev_t = t0
    for c, t, (rr, ru) in zip(centers, tangents, r_interp):
        # parallel transport of the right vector
        right = right - t * float(np.dot(right, t))
        ln = np.linalg.norm(right)
        if ln < 1e-6:
            right = np.cross(t, ref)
            ln = max(1e-9, np.linalg.norm(right))
        right = right / ln
        up2 = np.cross(right, t)
        idx = []
        for i in range(n):
            a = 2.0 * math.pi * i / n
            p = c + right * (math.cos(a) * rr) + up2 * (math.sin(a) * ru)
            verts.append(tuple(p))
            idx.append(len(verts) - 1)
        rings.append((idx, c))
        prev_t = t
    faces: list = []
    for k in range(len(rings) - 1):
        ia, _ = rings[k]
        ib, _ = rings[k + 1]
        for i in range(n):
            j = (i + 1) % n
            faces.append((ia[i], ib[i], ia[j]))
            faces.append((ib[i], ib[j], ia[j]))
    if caps:
        c0 = len(verts)
        verts.append(tuple(rings[0][1]))
        i0 = rings[0][0]
        for i in range(n):
            faces.append((c0, i0[(i + 1) % n], i0[i]))
        c1 = len(verts)
        verts.append(tuple(rings[-1][1]))
        i1 = rings[-1][0]
        for i in range(n):
            faces.append((c1, i1[i], i1[(i + 1) % n]))
    return np.array(verts, dtype=float), np.array(faces, dtype=int)


def _profile_list(v, m: int) -> list[float]:
    if np.isscalar(v):
        return [float(v)] * m
    vals = [float(x) for x in v]
    if not vals:
        return [0.0] * m
    if len(vals) < m:
        vals = vals + [vals[-1]] * (m - len(vals))
    return vals[:m]


def lock(points, widths, thicks, side=(0.0, 0.0, 1.0), smooth: int = 0, curl: float = 0.5) -> Geo:
    """Faceted, tapering hair lock lofted along `points` with a diamond cross-section.

    Every ring is a rhombus: +-`widths` across the `side` vector (how far the lock
    bulges out of the drawing plane) and +-`thicks` along the in-plane normal
    (the visible breadth of the lock).  `smooth` > 1 subdivides the path with a
    Catmull-Rom spline (widths/thicks are interpolated too) so locks can flow and
    curl naturally.  The mesh is closed (root cap + tip) and wound outward.
    """
    pts = np.asarray(points, dtype=float)
    w = _profile_list(widths, len(pts))
    t = _profile_list(thicks, len(pts))
    if smooth and smooth > 1 and len(pts) >= 3:
        pts = _catmull(pts, smooth)
        w = [max(0.0015, float(x)) for x in _catmull(np.asarray(w, dtype=float)[:, None], smooth)[:, 0]]
        t = [max(0.0015, float(x)) for x in _catmull(np.asarray(t, dtype=float)[:, None], smooth)[:, 0]]
    m = len(pts)
    side = np.asarray(side, dtype=float)
    rings: list[list[np.ndarray]] = []
    prev_s = None
    for i in range(m):
        if i == 0:
            tang = pts[1] - pts[0]
        elif i == m - 1:
            tang = pts[-1] - pts[-2]
        else:
            tang = pts[i + 1] - pts[i - 1]
        ln = float(np.linalg.norm(tang))
        tang = tang / ln if ln > 1e-9 else np.array([0.0, 1.0, 0.0])
        s = side - tang * float(np.dot(side, tang))
        ln = float(np.linalg.norm(s))
        if ln < 1e-6:
            alt = np.array([1.0, 0.0, 0.0]) if abs(tang[0]) < 0.9 else np.array([0.0, 0.0, 1.0])
            s = alt - tang * float(np.dot(alt, tang))
            ln = max(1e-9, float(np.linalg.norm(s)))
        s = s / ln
        if prev_s is not None and float(np.dot(s, prev_s)) < 0.0:
            s = -s
        prev_s = s
        n = np.cross(tang, s)
        n = n / max(1e-9, float(np.linalg.norm(n)))
        c = pts[i]
        rings.append([c - s * w[i], c + n * t[i], c + s * w[i], c - n * t[i]])
    verts: list = []
    for r in rings:
        verts.extend(tuple(p) for p in r)
    faces: list = []
    for i in range(m - 1):
        a, b = i * 4, (i + 1) * 4
        for k in range(4):
            k2 = (k + 1) % 4
            faces.append((a + k, b + k, a + k2))
            faces.append((b + k, b + k2, a + k2))
    faces.extend([(0, 1, 2), (0, 2, 3)])
    e = (m - 1) * 4
    faces.extend([(e, e + 2, e + 1), (e, e + 3, e + 2)])
    V = np.asarray(verts, dtype=float)
    F = np.asarray(faces, dtype=int)
    # closed mesh: flip if the signed volume is negative
    vol = float(np.einsum("ij,ij->i", V[F[:, 0]], np.cross(V[F[:, 1]], V[F[:, 2]])).sum())
    if vol < 0.0:
        F = F[:, ::-1]
    return V, F


def octa(r: float, sx: float = 1.0, sy: float = 1.0, sz: float = 1.0) -> Geo:
    """Diamond / gem shape."""
    v = np.array([(0, r * sy, 0), (r * sx, 0, 0), (0, 0, r * sz), (-r * sx, 0, 0), (0, 0, -r * sz), (0, -r * sy, 0)], dtype=float)
    f = np.array([(0, 1, 2), (0, 2, 3), (0, 3, 4), (0, 4, 1), (5, 2, 1), (5, 3, 2), (5, 4, 3), (5, 1, 4)], dtype=int)
    return v, f


# --------------------------------------------------------------------------- model container + glb export
class Model:
    def __init__(self, color: str):
        if color not in PALETTES:
            raise ValueError(color)
        self.color = color
        self.parts: dict[str, list[np.ndarray]] = {}

    def add(self, geo: Geo, mat: str, M: np.ndarray | None = None) -> "Model":
        verts, faces = geo
        verts = np.asarray(verts, dtype=np.float64)
        faces = np.asarray(faces, dtype=np.int64)
        if len(faces) == 0:
            return self
        tris = verts[faces]                      # (T, 3, 3)
        if M is not None:
            M = np.asarray(M, dtype=np.float64)
            tris = tris @ M[:3, :3].T + M[:3, 3]
            if np.linalg.det(M[:3, :3]) < 0:
                tris = tris[:, ::-1, :]
        self.parts.setdefault(mat, []).append(tris)
        return self

    def add_mirrored(self, geo: Geo, mat: str, M: np.ndarray) -> "Model":
        self.add(geo, mat, M)
        return self.add(geo, mat, mirror_x() @ M)

    def transformed(self, M: np.ndarray) -> "Model":
        """Return a copy with every existing part transformed by M (root placement)."""
        out = Model(self.color)
        M = np.asarray(M, dtype=np.float64)
        flip = np.linalg.det(M[:3, :3]) < 0
        for mat, arrs in self.parts.items():
            for tris in arrs:
                t = tris @ M[:3, :3].T + M[:3, 3]
                if flip:
                    t = t[:, ::-1, :]
                out.parts.setdefault(mat, []).append(t)
        return out

    def material_def(self, name: str) -> dict:
        if name in ACCENTS:
            acc = ACCENTS[name]
            return {
                "name": name,
                "pbrMetallicRoughness": {
                    "baseColorFactor": lin_rgba(acc["base"]), "metallicFactor": 0.0, "roughnessFactor": ROUGHNESS[name],
                },
                "emissiveFactor": lin_rgb(acc["emissive"]),
            }
        base = PALETTES[self.color][name]
        return {
            "name": name,
            "pbrMetallicRoughness": {
                "baseColorFactor": lin_rgba(base), "metallicFactor": 0.0, "roughnessFactor": ROUGHNESS.get(name, 0.6),
            },
        }

    def stats(self) -> dict:
        tris = sum(int(sum(len(a) for a in arrs)) for arrs in self.parts.values())
        lo = np.array([1e9, 1e9, 1e9])
        hi = -lo
        for arrs in self.parts.values():
            for a in arrs:
                lo = np.minimum(lo, a.reshape(-1, 3).min(axis=0))
                hi = np.maximum(hi, a.reshape(-1, 3).max(axis=0))
        return {"triangles": tris, "min": [round(float(x), 4) for x in lo], "max": [round(float(x), 4) for x in hi]}

    def export_glb(self, path: str, node_name: str = "Piece") -> dict:
        blob = bytearray()
        views: list[dict] = []
        accessors: list[dict] = []
        materials: list[dict] = []
        primitives: list[dict] = []

        def add_view(data: bytes, target: int) -> int:
            while len(blob) % 4:
                blob.append(0)
            views.append({"buffer": 0, "byteOffset": len(blob), "byteLength": len(data), "target": target})
            blob.extend(data)
            return len(views) - 1

        for name in self.parts:
            tris = np.concatenate(self.parts[name], axis=0).astype(np.float32)   # (T,3,3)
            if len(tris) == 0:
                continue
            pos = tris.reshape(-1, 3)
            fn = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
            ln = np.linalg.norm(fn, axis=1, keepdims=True)
            ln[ln < 1e-12] = 1.0
            fn = fn / ln
            nrm = np.repeat(fn, 3, axis=0).astype(np.float32)
            idx = np.arange(len(pos), dtype=np.uint32)
            pv = add_view(pos.tobytes(), 34962)
            nv = add_view(nrm.tobytes(), 34962)
            iv = add_view(idx.tobytes(), 34963)
            accessors.append({
                "bufferView": pv, "componentType": 5126, "count": int(len(pos)), "type": "VEC3",
                "min": [float(x) for x in pos.min(axis=0)], "max": [float(x) for x in pos.max(axis=0)],
            })
            accessors.append({"bufferView": nv, "componentType": 5126, "count": int(len(nrm)), "type": "VEC3"})
            accessors.append({"bufferView": iv, "componentType": 5125, "count": int(len(idx)), "type": "SCALAR"})
            materials.append(self.material_def(name))
            primitives.append({
                "attributes": {"POSITION": len(accessors) - 3, "NORMAL": len(accessors) - 2},
                "indices": len(accessors) - 1, "material": len(materials) - 1,
            })
        while len(blob) % 4:
            blob.append(0)
        gltf = {
            "asset": {"version": "2.0", "generator": "Paivima build_piece_models.py"},
            "scene": 0, "scenes": [{"nodes": [0]}],
            "nodes": [{"name": node_name, "mesh": 0}],
            "meshes": [{"name": node_name, "primitives": primitives}],
            "materials": materials,
            "accessors": accessors,
            "bufferViews": views,
            "buffers": [{"byteLength": len(blob)}],
        }
        js = json.dumps(gltf, separators=(",", ":")).encode("utf-8")
        while len(js) % 4:
            js += b" "
        with open(path, "wb") as fh:
            fh.write(struct.pack("<4sII", b"glTF", 2, 12 + 8 + len(js) + 8 + len(blob)))
            fh.write(struct.pack("<I4s", len(js), b"JSON"))
            fh.write(js)
            fh.write(struct.pack("<I4s", len(blob), b"BIN\x00"))
            fh.write(blob)
        return self.stats()
