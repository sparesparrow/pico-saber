"""Rebuilds assets/notes/note_cube.glb and note_bomb.glb (plus .blend sources) from scratch.

Run:  blender -b --python assets-src/notes/build_notes.py
Author: Wren (studio modeler #2, gameplay objects).

Axes: modelled in Blender (Z up). The glTF exporter maps Blender -Y to Godot +Z, so the face
toward the player (Godot +Z) is built on Blender -Y, and "arrow points down" is Blender -Z.
Godot result: cube spans +-0.19 m on every axis, arrow on the +Z face pointing -Y,
bomb radius 0.15 m. Part names (Godot child nodes): cube body / arrow / dot; bomb body / band / fuse.
"""
import math
import os
import sys

import bmesh
import bpy
import mathutils

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
SRC_DIR = os.path.join(ROOT, "assets-src", "notes")
OUT_DIR = os.path.join(ROOT, "assets", "notes")

CUBE_SIZE = 0.38        # matches NoteCube.SIZE
BOMB_RADIUS = 0.15      # matches NoteBomb.RADIUS
MAX_TRIS = 500


def reset_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def make_material(name, color, emission=None, strength=0.0, metallic=0.0, roughness=0.5):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (*color, 1.0)
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = roughness
    if emission is not None:
        bsdf.inputs["Emission Color"].default_value = (*emission, 1.0)
        bsdf.inputs["Emission Strength"].default_value = strength
    return mat


def object_from_bmesh(name, bm, material, smooth=True):
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    mesh.materials.append(material)
    for poly in mesh.polygons:
        poly.use_smooth = smooth
    if smooth and hasattr(mesh, "use_auto_smooth"):   # Blender <= 4.0
        mesh.use_auto_smooth = True
        mesh.auto_smooth_angle = math.radians(40)
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def triangles(obj):
    return sum(len(p.vertices) - 2 for p in obj.data.polygons)


# ---------- note cube ----------

def cube_body(mat):
    """0.38 m rounded block; the player-facing face carries a recessed panel for the marks."""
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=CUBE_SIZE)
    bmesh.ops.bevel(bm, geom=bm.edges[:], offset=0.03, segments=2, profile=0.5, affect="EDGES")
    front = max((f for f in bm.faces), key=lambda f: -f.normal.y * 10 + (f.calc_area() * 0.001))
    assert front.normal.y < -0.99, "front face not found"
    bmesh.ops.inset_region(bm, faces=[front], thickness=0.03, depth=-0.012, use_even_offset=True)
    return object_from_bmesh("body", bm, mat)


def front_plane_y():
    return -CUBE_SIZE / 2 + 0.012       # the recessed panel surface


def extrude_mark(bm, face, depth):
    """Raise `face` toward the player (Blender -Y) by `depth`."""
    ext = bmesh.ops.extrude_face_region(bm, geom=[face])
    verts = [v for v in ext["geom"] if isinstance(v, bmesh.types.BMVert)]
    bmesh.ops.translate(bm, verts=verts, vec=(0.0, -depth, 0.0))


def cube_arrow(mat):
    """Chevron pointing down (-Z), in units of half the cube size."""
    h = CUBE_SIZE / 2
    pts = [(-0.62, 0.20), (0.0, -0.46), (0.62, 0.20), (0.62, 0.48), (0.0, -0.12), (-0.62, 0.48)]
    bm = bmesh.new()
    y = front_plane_y()
    verts = [bm.verts.new((px * h, y, pz * h)) for px, pz in pts]
    face = bm.faces.new(verts)
    if face.normal.y > 0:
        face.normal_flip()
    bmesh.ops.triangulate(bm, faces=bm.faces[:])
    bm.faces.ensure_lookup_table()
    ext = bmesh.ops.extrude_face_region(bm, geom=bm.faces[:])
    ev = [v for v in ext["geom"] if isinstance(v, bmesh.types.BMVert)]
    bmesh.ops.translate(bm, verts=ev, vec=(0.0, -0.006, 0.0))
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-6)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return object_from_bmesh("arrow", bm, mat, smooth=False)


def cube_dot(mat):
    bm = bmesh.new()
    y = front_plane_y()
    bmesh.ops.create_circle(bm, cap_ends=True, cap_tris=False, segments=16,
                            radius=0.28 * CUBE_SIZE / 2 * 1.15,
                            matrix=mathutils.Matrix.Rotation(math.pi / 2, 4, "X"))
    bmesh.ops.translate(bm, verts=bm.verts[:], vec=(0.0, y, 0.0))
    bmesh.ops.triangulate(bm, faces=bm.faces[:])
    bm.faces.ensure_lookup_table()
    ext = bmesh.ops.extrude_face_region(bm, geom=bm.faces[:])
    ev = [v for v in ext["geom"] if isinstance(v, bmesh.types.BMVert)]
    bmesh.ops.translate(bm, verts=ev, vec=(0.0, -0.006, 0.0))
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-6)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return object_from_bmesh("dot", bm, mat, smooth=False)


def build_cube():
    reset_scene()
    body_mat = make_material("note_body", (0.05, 0.05, 0.06), metallic=0.25, roughness=0.4)
    mark_mat = make_material("note_mark", (1.0, 1.0, 1.0), emission=(1.0, 1.0, 1.0), strength=1.0, roughness=0.6)
    return [cube_body(body_mat), cube_arrow(mark_mat), cube_dot(mark_mat)]


# ---------- bomb ----------

def bomb_body(mat):
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=3, radius=BOMB_RADIUS)
    return object_from_bmesh("body", bm, mat)


def bomb_band(mat):
    """Equator belt flush with the orb: reads as a warning stripe."""
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=False, segments=24, radius1=BOMB_RADIUS, radius2=BOMB_RADIUS,
                          depth=0.034)
    return object_from_bmesh("band", bm, mat)


def bomb_fuse(mat):
    """Short stub on top (+Z in Blender = +Y in Godot), kept inside the 0.15 m radius."""
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=8, radius1=0.032, radius2=0.024,
                          depth=0.03)
    bmesh.ops.translate(bm, verts=bm.verts[:], vec=(0.0, 0.0, BOMB_RADIUS - 0.017))
    return object_from_bmesh("fuse", bm, mat, smooth=False)


def build_bomb():
    reset_scene()
    body_mat = make_material("bomb_body", (0.04, 0.035, 0.05), metallic=0.9, roughness=0.3)
    glow_mat = make_material("bomb_glow", (0.85, 0.85, 1.0), emission=(0.85, 0.85, 1.0), strength=1.5, roughness=0.5)
    return [bomb_body(body_mat), bomb_band(glow_mat), bomb_fuse(glow_mat)]


# ---------- export ----------

def export(name, objs):
    total = sum(triangles(o) for o in objs)
    assert total <= MAX_TRIS, f"{name}: {total} tris > {MAX_TRIS}"
    bpy.context.preferences.filepaths.save_version = 0   # no .blend1 backups next to the sources
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(SRC_DIR, name + ".blend"))
    bpy.ops.export_scene.gltf(
        filepath=os.path.join(OUT_DIR, name + ".glb"), export_format="GLB",
        use_selection=True, export_apply=True, export_yup=True,
        export_cameras=False, export_lights=False, export_extras=False)
    print("WROTE %s: %s = %d tris" % (name, ", ".join("%s %d" % (o.name, triangles(o)) for o in objs), total))


def main():
    os.makedirs(SRC_DIR, exist_ok=True)
    os.makedirs(OUT_DIR, exist_ok=True)
    export("note_cube", build_cube())
    export("note_bomb", build_bomb())


main()
