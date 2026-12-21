"""Note bomb: 0.15 m radius dark orb with a glowing equator `band` and a `fuse` stub on top.

Parts (Godot child nodes): body, band, fuse. Everything stays inside the 0.15 m radius.
Run:  blender -b --factory-startup --python assets-src/notes/note_bomb.py
"""
import pathlib
import sys

import bmesh

SRC = pathlib.Path(__file__).resolve()
sys.path.insert(0, str(SRC.parent))
import notes_kit as kit  # noqa: E402

RADIUS = 0.15                    # matches NoteBomb.RADIUS

kit.reset_scene()
body_mat = kit.make_material("bomb_body", (0.04, 0.035, 0.05), metallic=0.9, roughness=0.3)
glow_mat = kit.make_material("bomb_glow", (0.85, 0.85, 1.0), emission=(0.85, 0.85, 1.0), strength=1.5, roughness=0.5)

bm = bmesh.new()
bmesh.ops.create_icosphere(bm, subdivisions=3, radius=RADIUS)
body = kit.to_object("body", bm, body_mat)

bm = bmesh.new()                 # equator belt flush with the orb: reads as a warning stripe
bmesh.ops.create_cone(bm, cap_ends=False, segments=24, radius1=RADIUS, radius2=RADIUS, depth=0.034)
band = kit.to_object("band", bm, glow_mat)

bm = bmesh.new()                 # short stub on top (+Z in Blender = +Y in Godot)
res = bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=8, radius1=0.032, radius2=0.024, depth=0.03)
bmesh.ops.translate(bm, verts=res["verts"], vec=(0.0, 0.0, RADIUS - 0.017))
fuse = kit.to_object("fuse", bm, glow_mat, smooth=False)
kit.save_and_export(SRC, [body, band, fuse])
