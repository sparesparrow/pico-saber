"""Stage platform: the round dais the player stands on.

1.8 m across (radius 0.90), origin at the centre of the base on the floor, top surface exactly 0.02 m above it
(stage.gd's floor is y = 0). The game places it at x = 0, z = 0.4, under the camera. A glowing ring is recessed
1 cm below the top, so nothing rises above the 0.02 m cap. `emissive` is the ring; the game tints it per beat.
Run:  blender -b --factory-startup --python assets-src/terrain/stage_platform.py
"""
import math
import pathlib
import sys

SRC = pathlib.Path(__file__).resolve()
sys.path.insert(0, str(SRC.parent))
import terrain_kit as kit  # noqa: E402

TOP = 0.02            # m above the floor: the contract with the stage
SEGMENTS = 48
# Profile from the outer edge inward: (radius, height) points joined in order, each with its material slot.
PROFILE = [
    ((0.90, 0.0), (0.90, 0.010), kit.BODY),
    ((0.90, 0.010), (0.86, TOP), kit.BODY),           # chamfer
    ((0.86, TOP), (0.72, TOP), kit.BODY),             # rim top
    ((0.72, TOP), (0.72, 0.010), kit.BODY),           # groove wall
    ((0.72, 0.010), (0.64, 0.010), kit.EMISSIVE),     # the glowing ring
    ((0.64, 0.010), (0.64, TOP), kit.BODY),
    ((0.64, TOP), (0.0, TOP), kit.BODY),              # standing surface
]

kit.reset_scene()
materials = kit.make_materials("#16122b")
b = kit.Builder()


def at(radius: float, height: float, angle: float):
    return (radius * math.cos(angle), height, radius * math.sin(angle))


for (r0, y0), (r1, y1), slot in PROFILE:
    outward, up = y1 - y0, -(r1 - r0)                  # this profile segment's (radial, vertical) normal
    for i in range(SEGMENTS):
        a0, a1 = math.tau * i / SEGMENTS, math.tau * (i + 1) / SEGMENTS
        mid = (a0 + a1) / 2
        facing = (outward * math.cos(mid), up, outward * math.sin(mid))
        if r1 == 0.0:
            b.face([at(r0, y0, a0), at(r0, y0, a1), (0.0, y1, 0.0)], slot, facing)
        else:
            b.face([at(r0, y0, a0), at(r0, y0, a1), at(r1, y1, a1), at(r1, y1, a0)], slot, facing)

b.to_object("stage_platform", materials)
info = kit.save_and_export(SRC)
assert abs(info["max"][1] - TOP) < 1e-4, f"top at y={info['max'][1]}, wanted {TOP}"
