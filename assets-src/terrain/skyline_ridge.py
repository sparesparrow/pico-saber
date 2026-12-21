"""Skyline ridge: the far backdrop, two jagged mountain ridges and a row of towers with lit windows.

Origin at the stage origin; everything sits behind z = -48 (stage.gd's tunnel ends there; the nearest tower
face is at about z = -66), so the game adds it at the origin unscaled. A 28 m valley at x = 0 leaves room
for the stage sun (a quad at z = -50). Two materials: `body` takes its colour per face from the vertex colour
(far ridge, near ridge, towers), `emissive` is the window strips. Seeded, so a rebuild is identical.
Run:  blender -b --factory-startup --python assets-src/terrain/skyline_ridge.py
"""
import pathlib
import random
import sys

SRC = pathlib.Path(__file__).resolve()
sys.path.insert(0, str(SRC.parent))
import terrain_kit as kit  # noqa: E402

NEAREST = 48.0        # m: the skyline must stay beyond z = -NEAREST
GAP = 14.0            # half-width of the valley behind the sun
BASE = -2.0           # ridges and towers start below the floor, so there is no visible bottom edge
FAR_RIDGE, MID_RIDGE, TOWER = "#1a1036", "#130b2b", "#0d0820"


def ridge_heights(rng, columns, low, high, notch):
    """Jagged random walk between low and high; the middle `notch` columns are pressed down into the valley."""
    heights, h = [], (low + high) / 2
    for _ in range(columns):
        h = min(max(h + rng.uniform(-0.28, 0.28) * (high - low), low), high)
        heights.append(h)
    mid = columns // 2
    for i in range(columns):
        d = abs(i - mid)
        if d < notch:
            heights[i] = low * 0.5 + (heights[i] - low * 0.5) * (d / notch) ** 2
    return heights


def add_ridge(b, rng, z, depth, half_width, columns, low, high, notch, color):
    xs = [-half_width + 2 * half_width * i / (columns - 1) for i in range(columns)]
    hs = ridge_heights(rng, columns, low, high, notch)
    z_back = z - depth
    for i in range(columns - 1):
        xa, xb, ha, hb = xs[i], xs[i + 1], hs[i], hs[i + 1]
        b.face([(xa, BASE, z), (xb, BASE, z), (xb, hb, z), (xa, ha, z)], kit.BODY, (0, 0, 1), color)
        b.face([(xa, ha, z), (xb, hb, z), (xb, hb, z_back), (xa, ha, z_back)], kit.BODY, (0, 1, 0), color)


def add_towers(b, rng, z_front):
    """Towers either side of the sun valley, taller toward the middle; some floors get a lit window strip."""
    x = -78.0
    while x < 78.0:
        w = rng.uniform(2.2, 5.0)
        if x < GAP and x + w > -GAP:                 # keep the valley clear
            x = GAP
            continue
        h = rng.uniform(5.0, 12.0) + 22.0 * (1.0 - abs(x) / 78.0) * rng.random()
        zf = z_front - rng.uniform(0.0, 5.0)
        b.box(x, x + w, BASE, h, zf - rng.uniform(3.0, 6.0), zf, kit.BODY, TOWER)
        for floor in range(int((h - 1.5) // 2.4)):
            if rng.random() < 0.35:
                continue
            y = 1.5 + floor * 2.4
            b.face([(x + 0.35, y, zf + 0.03), (x + w - 0.35, y, zf + 0.03),
                    (x + w - 0.35, y + 0.28, zf + 0.03), (x + 0.35, y + 0.28, zf + 0.03)],
                   kit.EMISSIVE, (0, 0, 1))
        x += w + rng.uniform(0.4, 1.6)


kit.reset_scene()
materials = kit.make_materials("#ffffff", vertex_colored=True)
rng = random.Random(1984)
b = kit.Builder()
add_ridge(b, rng, -125.0, 8.0, 190.0, 70, 14.0, 44.0, 7, FAR_RIDGE)
add_ridge(b, rng, -95.0, 8.0, 150.0, 60, 8.0, 26.0, 7, MID_RIDGE)
add_towers(b, rng, -66.0)
b.to_object("skyline_ridge", materials)
info = kit.save_and_export(SRC)
assert info["max"][2] < -NEAREST, f"nearest point z={info['max'][2]} is not beyond z=-{NEAREST}"
