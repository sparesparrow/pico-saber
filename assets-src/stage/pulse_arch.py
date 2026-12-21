"""Pulse arch: a gate the tunnel shows every few metres, with a thin `ring` the game scales on the kick.

Origin = floor level at the middle of the opening. Clear opening: 6 m wide x 4.4 m high, nothing of the arch enters
it (the script asserts this). Child `ring` has its pivot at the centre of the opening (y = 2.2), so scale() grows
it outward over the frame; the game should keep scale >= 1.0 (about 1.0 to 1.08) so it never shrinks into the lane.
Run:  blender -b --factory-startup --python assets-src/stage/pulse_arch.py
"""
import pathlib
import sys

import bpy
from mathutils import Vector

SRC = pathlib.Path(__file__).resolve()
sys.path.insert(0, str(SRC.parent))
import stage_kit as kit  # noqa: E402

OPEN_W, OPEN_H = 6.0, 4.4         # clear opening, same as Stage.WIDTH and Stage.HEIGHT
POST_W, DEPTH = 0.45, 0.3
LINTEL_H = 0.45
CROWN_H = 0.65
RING_T, RING_D = 0.07, 0.05

kit.reset_scene()
body, emissive = kit.make_materials()
half_w, outer = OPEN_W / 2, OPEN_W / 2 + POST_W

frame = kit.Builder()
for side in (-1, 1):
    x = side * (half_w + POST_W / 2)
    frame.box((x, 0, OPEN_H / 2 + LINTEL_H / 2), (POST_W, DEPTH, OPEN_H + LINTEL_H), kit.BODY)          # post
    frame.box((x + side * 0.08, 0, 0.15), (POST_W + 0.16, DEPTH + 0.16, 0.3), kit.BODY)                # foot, grows outward only
    frame.box((side * (outer - 0.08), -DEPTH / 2 - 0.005, OPEN_H / 2), (0.05, 0.02, OPEN_H - 0.6), kit.EMISSIVE)  # inlay
frame.box((0, 0, OPEN_H + LINTEL_H / 2), (2 * outer, DEPTH, LINTEL_H), kit.BODY)                       # lintel
frame.box((0, -DEPTH / 2 - 0.005, OPEN_H + LINTEL_H / 2), (2 * outer - 1.0, 0.02, 0.05), kit.EMISSIVE)  # lintel inlay
z0 = OPEN_H + LINTEL_H                                                                                  # crown prism
frame.triangle_prism([(-1.5, z0), (1.5, z0), (0.0, z0 + CROWN_H)], -DEPTH / 2, DEPTH / 2, kit.BODY)
frame.triangle_prism([(-0.5, z0 + 0.08), (0.5, z0 + 0.08), (0.0, z0 + 0.08 + 0.3)], -DEPTH / 2 - 0.02, -DEPTH / 2, kit.EMISSIVE)

root = bpy.data.objects.new("pulse_arch", None)
bpy.context.scene.collection.objects.link(root)
frame_obj = frame.to_object("frame", [body, emissive], parent=root)

ring = kit.Builder()
ring.rect_ring(half_w, OPEN_H / 2, RING_T, RING_D, kit.EMISSIVE)
ring_obj = ring.to_object("ring", [emissive], parent=root, location=(0, -DEPTH / 2 - RING_D / 2 - 0.02, OPEN_H / 2))

bpy.context.view_layer.update()
for obj in (frame_obj, ring_obj):                  # the opening must stay clear: no vertex or face centre inside it
    for p in obj.data.polygons:
        c = obj.matrix_world @ Vector(p.center)
        assert not (abs(c.x) < half_w - 1e-4 and 1e-4 < c.z < OPEN_H - 1e-4 and abs(c.y) < DEPTH), f"{obj.name} enters the opening"
    for vert in obj.data.vertices:
        w = obj.matrix_world @ vert.co
        assert not (abs(w.x) < half_w - 1e-4 and 1e-4 < w.z < OPEN_H - 1e-4), f"{obj.name} vertex in the opening"
kit.save_and_export(SRC)
