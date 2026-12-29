# Paivima 3D piece models

Low-poly, flat-shaded (faceted) chess pieces generated procedurally; no textures, PBR colours only.

- `black/<key>.glb` — brown/maroon pieces (sprite rows r0/r1)
- `white/<key>.glb` — off-white marble pieces (sprite rows r2/r3)
- `manifest.json` — sprite column → model key table, triangle counts, bounds

| 2D sprite column | model key          | notes |
|-------------------|--------------------|-------|
| c0                | `pawn`             | pyada: shield + sword (brown) / shield + spear (white) |
| c1                | `knight`           | ashva: rearing horse + rider; brown curly mane + sword, white spiky mane + spear |
| c2 / c3           | `bishop_temporal` / `bishop` | hasti elephant + palanquin; orb/finial/trim green when temporal charge is live |
| c4 / c5           | `rook_spatial` / `rook` | rokh temple chariot, 2 horses; dome/manes/orbs violet when spatial charge is live |
| c6 / c7 / c8 / c9 | `queen_both` / `queen_temporal` / `queen_spatial` / `queen` | rani (brown, seated) / mantri (white, standing); green = temporal (left, +X), violet = spatial (right, -X) |
| c10               | `king`             | white raja (low throne, turban + cross) / brown maharaja (tall throne, mukut + cross) |

Rows: r0/r1 are the brown piece seen from back/front, r2/r3 the white piece; each pair maps to one 3D model.

## Rebuild

```
python tools/build_piece_models.py                # all 22 models
python tools/build_piece_models.py pawn king      # selected keys
godot --headless --path . --import                # let Godot import the new GLBs
```

Sources live in `tools/`: `pv3d.py`, `pieces_small.py`, `knight_hair.py` (combed mane/tail locks for the knights), `pieces_beasts.py`, `pieces_royal.py`, `build_piece_models.py`.
Preview renders: `tools/previews/pieces_cast.png`, `tools/previews/pieces_spent.png`, `tools/previews/knight_side.png`, `tools/previews/knight_34.png` (made with `tools/preview_models.tscn`).
