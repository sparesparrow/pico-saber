"""Note cube: 0.38 m rounded block with a recessed front panel carrying an `arrow` (down) and a `dot`.

Parts (Godot child nodes): body, arrow, dot. The marks sit on the face toward the player and are 6 mm
proud of the recessed panel, so nothing leaves the 0.38 m box. The game shows `arrow` or `dot` per note.
Run:  blender -b --factory-startup --python assets-src/notes/note_cube.py
"""
import math
import pathlib
import sys

import bmesh

SRC = pathlib.Path(__file__).resolve()
sys.path.insert(0, str(SRC.parent))
import notes_kit as kit  # noqa: E402

SIZE = 0.38                      # matches NoteCube.SIZE
HALF = SIZE / 2
BEVEL = 0.03
RECESS = 0.012                   # panel depth below the front face
MARK_RAISE = 0.006
PANEL_Y = -HALF + RECESS         # Blender -Y is toward the player
ARROW = [(-0.62, 0.20), (0.0, -0.46), (0.62, 0.20), (0.62, 0.48), (0.0, -0.12), (-0.62, 0.48)]   # in half-sizes, tip down
DOT_RADIUS = 0.28 * HALF * 1.15
DOT_SIDES = 16


def body_bmesh() -> bmesh.types.BMesh:
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=SIZE)
    bmesh.ops.bevel(bm, geom=bm.edges[:], offset=BEVEL, segments=2, profile=0.5, affect="EDGES")
    bm.faces.ensure_lookup_table()
    front = [f for f in bm.faces if f.normal.y < -0.99 and abs(f.calc_center_median().y + HALF) < 1e-4]
    assert len(front) == 1, "front face not found"
    bmesh.ops.inset_region(bm, faces=front, thickness=0.03, depth=-RECESS, use_even_offset=True)
    return bm


kit.reset_scene()
body_mat = kit.make_material("note_body", (0.05, 0.05, 0.06), metallic=0.25, roughness=0.4)
mark_mat = kit.make_material("note_mark", (1.0, 1.0, 1.0), emission=(1.0, 1.0, 1.0), strength=1.0, roughness=0.6)

body = kit.to_object("body", body_bmesh(), body_mat)
arrow = kit.to_object("arrow", kit.prism([(x * HALF, z * HALF) for x, z in ARROW], PANEL_Y, MARK_RAISE), mark_mat, smooth=False)
dot = kit.to_object("dot", kit.prism([(DOT_RADIUS * math.cos(a * math.tau / DOT_SIDES), DOT_RADIUS * math.sin(a * math.tau / DOT_SIDES))
                                      for a in range(DOT_SIDES)], PANEL_Y, MARK_RAISE), mark_mat, smooth=False)
kit.save_and_export(SRC, [body, arrow, dot])
