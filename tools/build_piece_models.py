#!/usr/bin/env python3
"""Builds the Paivima low-poly 3D chess pieces (GLB) from procedural geometry.

Usage:
    python tools/build_piece_models.py                 # build everything, write manifest
    python tools/build_piece_models.py pawn knight     # only these piece keys
    python tools/build_piece_models.py black/king      # one colour of one piece

Output: assets/pieces/models/<color>/<key>.glb  plus manifest.json
Run `godot --headless --path . --import` afterwards so Godot imports the new GLBs.
"""
from __future__ import annotations

import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)

from pv3d import OUT_DIR, ROOT  # noqa: E402
from pieces_small import build_knight, build_pawn  # noqa: E402
from pieces_beasts import build_bishop, build_rook  # noqa: E402
from pieces_royal import build_king, build_queen  # noqa: E402

BUILDERS = {
    "pawn": build_pawn,
    "knight": build_knight,
    "bishop_temporal": lambda c: build_bishop(c, temporal=True),
    "bishop": lambda c: build_bishop(c, temporal=False),
    "rook_spatial": lambda c: build_rook(c, spatial=True),
    "rook": lambda c: build_rook(c, spatial=False),
    "queen_both": lambda c: build_queen(c, temp=True, spat=True),
    "queen_temporal": lambda c: build_queen(c, temp=True, spat=False),
    "queen_spatial": lambda c: build_queen(c, temp=False, spat=True),
    "queen": lambda c: build_queen(c, temp=False, spat=False),
    "king": build_king,
}

# 2D sprite column -> model key, plus gameplay naming used in the manifest.
COLUMNS = {
    "c0": ("pawn", "Pawn (pyada): shield + sword (brown) / spear (marble)"),
    "c1": ("knight", "Knight (ashva): rearing horse with rider"),
    "c2": ("bishop_temporal", "Bishop (hasti) with temporal orb lit"),
    "c3": ("bishop", "Bishop (hasti) with temporal orb spent (base colour)"),
    "c4": ("rook_spatial", "Rook (rokh / ratha) with spatial orb lit"),
    "c5": ("rook", "Rook (rokh / ratha) with spatial orb spent (base colour)"),
    "c6": ("queen_both", "Queen (rani / mantri) with temporal + spatial gems lit"),
    "c7": ("queen_temporal", "Queen (rani / mantri) with temporal gem lit only"),
    "c8": ("queen_spatial", "Queen (rani / mantri) with spatial gem lit only"),
    "c9": ("queen", "Queen (rani / mantri) with both gems spent"),
    "c10": ("king", "King (raja): mukut / turban with cross finial"),
}
ROWS = {
    "r0": "black, seen from the owning player's side (back)",
    "r1": "black, seen from the opponent's side (front)",
    "r2": "white, seen from the owning player's side (back)",
    "r3": "white, seen from the opponent's side (front)",
}


def main(argv: list[str]) -> int:
    wanted = argv or list(BUILDERS.keys())
    manifest_path = os.path.join(OUT_DIR, "manifest.json")
    manifest = {"columns": {}, "rows": {}, "models": {"black": {}, "white": {}}}
    if os.path.exists(manifest_path):
        try:
            with open(manifest_path, "r", encoding="utf-8") as fh:
                manifest = json.load(fh)
        except Exception:
            pass
    manifest["generator"] = "tools/build_piece_models.py"
    manifest["units"] = "1 unit = one chess square; +Y up; +Z is the piece's front"
    manifest["columns"] = {k: {"model": v[0], "description": v[1]} for k, v in COLUMNS.items()}
    manifest["rows"] = ROWS
    manifest.setdefault("models", {"black": {}, "white": {}})

    for spec in wanted:
        color = None
        key = spec
        if "/" in spec:
            color, key = spec.split("/", 1)
        if key not in BUILDERS:
            print(f"unknown piece key: {spec}")
            return 2
        builder = BUILDERS[key]
        for c in ([color] if color else ["black", "white"]):
            model = builder(c)
            if model is None:
                print(f"builder for {key} is missing (import error)")
                return 1
            out_dir = os.path.join(OUT_DIR, c)
            os.makedirs(out_dir, exist_ok=True)
            path = os.path.join(out_dir, f"{key}.glb")
            stats = model.export_glb(path, node_name=f"{c}_{key}")
            stats["file"] = f"res://assets/pieces/models/{c}/{key}.glb"
            manifest["models"][c][key] = stats
            print(f"{c}/{key}: {stats['triangles']} tris, bounds {stats['min']} .. {stats['max']}")

    with open(manifest_path, "w", encoding="utf-8") as fh:
        json.dump(manifest, fh, indent=2)
        fh.write("\n")
    print(f"wrote {os.path.relpath(manifest_path, ROOT)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
