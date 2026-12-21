"""Beat pillar: a hexagonal light column that stands beside the tunnel and pulses on the kick.

Origin = centre of the base on the floor; footprint 0.97 m wide (x) by 1.12 m deep (z). The game places it at
|x| >= 3.5 (the tunnel is 6 m wide, so the footprint stays outside the floor) and mirrors it with scale.x = -1; the three light fins sit at 270, 30 and 150 degrees, so the mirror image is the same pillar.
Run:  blender -b --factory-startup --python assets-src/stage/beat_pillar.py
"""
import math
import pathlib
import sys

SRC = pathlib.Path(__file__).resolve()
sys.path.insert(0, str(SRC.parent))
import stage_kit as kit  # noqa: E402

HEIGHT = 6.0                      # tip of the crystal, well above the 4.4 m arches
PLINTH_H, PLINTH_R = 0.25, 0.46
SHAFT_Z0, SHAFT_Z1 = 0.37, 5.37
SHAFT_R0, SHAFT_R1 = 0.24, 0.16   # tapers toward the top
FIN_COUNT, FIN_PITCH, FIN_H = 8, 0.6, 0.5
FIN_ANGLES = (270, 30, 150)       # degrees from +X, Blender; 270 faces the player
CRYSTAL_SPIN = math.radians(30)   # Blender's 6-sided cone has vertices at 30+60k degrees, the fin angles; the crystal matches

kit.reset_scene()
body, emissive = kit.make_materials()
b = kit.Builder()

b.frustum(6, PLINTH_R, PLINTH_R, 0.0, PLINTH_H, kit.BODY)                       # plinth
b.frustum(6, PLINTH_R, SHAFT_R0 + 0.06, PLINTH_H, SHAFT_Z0, kit.BODY)           # chamfer into the shaft
b.frustum(6, PLINTH_R + 0.1, PLINTH_R + 0.1, 0.0, 0.04, kit.EMISSIVE)           # floor ring: pulses with the kick
b.frustum(6, SHAFT_R0, SHAFT_R1, SHAFT_Z0, SHAFT_Z1, kit.BODY)                  # tapered shaft
b.frustum(6, SHAFT_R1 + 0.04, SHAFT_R1 + 0.04, SHAFT_Z1, SHAFT_Z1 + 0.12, kit.BODY)  # collar

for angle in FIN_ANGLES:                                      # segmented light bars: the stacked gaps read as rhythm
    a = math.radians(angle)
    for i in range(FIN_COUNT):
        z = SHAFT_Z0 + 0.1 + FIN_PITCH * i + FIN_H / 2
        r = SHAFT_R0 + (SHAFT_R1 - SHAFT_R0) * (z - SHAFT_Z0) / (SHAFT_Z1 - SHAFT_Z0) + 0.02
        b.box((r * math.cos(a), r * math.sin(a), z), (0.07, 0.09, FIN_H), kit.EMISSIVE, rot_z=a)

b.bipyramid(6, 0.17, SHAFT_Z1 + 0.12 + 0.1 + 0.2, 0.21, kit.EMISSIVE, CRYSTAL_SPIN)          # floating crystal tip

obj = b.to_object("beat_pillar", [body, emissive])
assert abs(max(v.co.z for v in obj.data.vertices) - HEIGHT) < 0.02, "pillar height drifted"
kit.save_and_export(SRC)
