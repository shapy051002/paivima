#!/usr/bin/env python3
"""Build the minimalist 2D piece icons (Indic + base chess families) and contact sheets.

Usage:
  python tools/build_piece_icons.py                 # both families, both colours
  python tools/build_piece_icons.py indic pawn      # one family, selected keys
Outputs:
  assets/pieces/minimal/<family>/<color>/<cN>_<key>.png   (300x300 RGBA)
  tools/previews/minimal_<family>.png                     (contact sheet)
"""
from __future__ import annotations

import importlib
import os
import sys

from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_DIR = os.path.join(ROOT, "assets", "pieces", "minimal")
PREVIEW_DIR = os.path.join(ROOT, "tools", "previews")

COLUMNS = [
    ("c0", "pawn"),
    ("c1", "knight"),
    ("c2", "bishop_temporal"),
    ("c3", "bishop"),
    ("c4", "rook_spatial"),
    ("c5", "rook"),
    ("c6", "queen_both"),
    ("c7", "queen_temporal"),
    ("c8", "queen_spatial"),
    ("c9", "queen"),
    ("c10", "king"),
]
COLORS = ["brown", "marble"]
FAMILIES = {"indic": "icons_indic", "base": "icons_base"}

SHEET_CELL = 200
SHEET_LABEL = 30
CHECK_LIGHT = (233, 211, 173, 255)
CHECK_DARK = (185, 139, 96, 255)


def _font(size: int):
    for name in ("segoeui.ttf", "arial.ttf", "DejaVuSans.ttf"):
        try:
            return ImageFont.truetype(name, size)
        except Exception:
            pass
    return ImageFont.load_default()


def _label_for(key: str) -> str:
    return key.replace("_", " ")


def build_sheet(family: str, images: dict) -> Image.Image:
    cols = len(COLUMNS)
    w = cols * SHEET_CELL
    h = len(COLORS) * (SHEET_CELL + SHEET_LABEL)
    sheet = Image.new("RGBA", (w, h), CHECK_DARK)
    d = ImageDraw.Draw(sheet)
    font = _font(15)
    for r, color in enumerate(COLORS):
        y0 = r * (SHEET_CELL + SHEET_LABEL)
        for i, (cname, key) in enumerate(COLUMNS):
            x0 = i * SHEET_CELL
            # pretend chessboard: each pair of columns alternates, rows alternate too
            bg = CHECK_LIGHT if (i + r) % 2 == 0 else CHECK_DARK
            d.rectangle((x0, y0, x0 + SHEET_CELL, y0 + SHEET_CELL), fill=bg)
            im = images[(family, color, key)].resize((SHEET_CELL - 14, SHEET_CELL - 14), Image.LANCZOS)
            sheet.alpha_composite(im, (x0 + 7, y0 + 7))
            d.rectangle((x0, y0 + SHEET_CELL, x0 + SHEET_CELL, y0 + SHEET_CELL + SHEET_LABEL), fill=(32, 26, 24, 255))
            label = "%s  %s" % (cname, _label_for(key))
            tw = d.textlength(label, font=font)
            d.text((x0 + (SHEET_CELL - tw) / 2, y0 + SHEET_CELL + 6), label, fill=(236, 228, 214, 255), font=font)
    return sheet


def build_sheet_dark(family: str, images: dict) -> Image.Image:
    """Alternative sheet with the icons shown larger on a dark slate background (contrast check)."""
    cols = 6
    rows = 2 * ((len(COLUMNS) + cols - 1) // cols)
    cell = 170
    w, h = cols * cell, rows * cell
    sheet = Image.new("RGBA", (w, h), (28, 26, 30, 255))
    d = ImageDraw.Draw(sheet)
    for r, color in enumerate(COLORS):
        for i, (cname, key) in enumerate(COLUMNS):
            rr = r * ((len(COLUMNS) + cols - 1) // cols) + i // cols
            cc = i % cols
            x0, y0 = cc * cell, rr * cell
            d.rectangle((x0, y0, x0 + cell - 1, y0 + cell - 1), outline=(60, 56, 64, 255))
            im = images[(family, color, key)].resize((cell - 22, cell - 22), Image.LANCZOS)
            sheet.alpha_composite(im, (x0 + 11, y0 + 11))
    return sheet


def main(argv):
    families = [a for a in argv if a in FAMILIES] or list(FAMILIES)
    keys = [a for a in argv if a not in FAMILIES]
    if keys:
        known = {k for _, k in COLUMNS}
        bad = [k for k in keys if k not in known]
        if bad:
            print("unknown keys:", ", ".join(bad))
            return 2
    images = {}
    for family in families:
        mod = importlib.import_module(FAMILIES[family])
        for color in COLORS:
            out = os.path.join(OUT_DIR, family, color)
            os.makedirs(out, exist_ok=True)
            for cname, key in COLUMNS:
                if keys and key not in keys:
                    continue
                c = mod.build(color, key)
                path = os.path.join(out, "%s_%s.png" % (cname, key))
                c.save(path)
                images[(family, color, key)] = Image.open(path).convert("RGBA")
            print("%s/%s: %d icons -> %s" % (family, color, len([1 for _, k in COLUMNS if not keys or k in keys]), os.path.relpath(out, ROOT)))
    if not keys:
        os.makedirs(PREVIEW_DIR, exist_ok=True)
        for family in families:
            sheet = build_sheet(family, images)
            p1 = os.path.join(PREVIEW_DIR, "minimal_%s.png" % family)
            sheet.save(p1)
            sheet_d = build_sheet_dark(family, images)
            p2 = os.path.join(PREVIEW_DIR, "minimal_%s_dark.png" % family)
            sheet_d.save(p2)
            print("sheet:", os.path.relpath(p1, ROOT), os.path.relpath(p2, ROOT))
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
