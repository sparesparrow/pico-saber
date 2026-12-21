"""Shared helpers for the note models (Wren). Runs inside Blender 4.0, no third-party code.

Conventions follow the stage kit: 1 unit = 1 m, Blender +Z up and -Y toward the player, which arrives in
Godot as +Y up and +Z toward the player. Every build is deterministic: no random calls, no set iteration,
every vertex and face is created in a fixed order, so the .glb is byte-identical on every run.
Each part of a note is its own object named after what it is (body, arrow, dot, band, fuse).
"""
import math
import pathlib

import bmesh
import bpy

MAX_TRIS = 500          # per file, Todd's budget for a prop


def reset_scene() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.preferences.filepaths.save_version = 0       # no .blend1 backups next to the sources


def make_material(name: str, color, emission=None, strength: float = 0.0, metallic: float = 0.0, roughness: float = 0.5):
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


def to_object(name: str, bm: bmesh.types.BMesh, material, smooth: bool = True):
    """Turn a bmesh into a linked object called `name` (that is the node name Godot shows)."""
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    mesh.materials.append(material)
    for poly in mesh.polygons:
        poly.use_smooth = smooth
    if smooth and hasattr(mesh, "use_auto_smooth"):          # Blender <= 4.0
        mesh.use_auto_smooth = True
        mesh.auto_smooth_angle = math.radians(40)
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def prism(outline_xz, y_front: float, depth: float) -> bmesh.types.BMesh:
    """Flat-shaded slab: `outline_xz` (counter-clockwise seen from the front, -Y) raised `depth` toward the player.

    Built face by face, not by extrusion, because bmesh extrusion hands back unordered geometry."""
    bm = bmesh.new()
    y_back = y_front
    y_top = y_front - depth
    back = [bm.verts.new((x, y_back, z)) for x, z in outline_xz]
    top = [bm.verts.new((x, y_top, z)) for x, z in outline_xz]
    n = len(outline_xz)
    bm.faces.new(top)                                         # seen from -Y the outline runs counter-clockwise
    bm.faces.new(back[::-1])
    for a in range(n):
        b = (a + 1) % n
        bm.faces.new((back[a], back[b], top[b], top[a]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bmesh.ops.triangulate(bm, faces=bm.faces[:])
    return bm


def triangles(obj) -> int:
    return sum(len(p.vertices) - 2 for p in obj.data.polygons)


def save_and_export(src: pathlib.Path, objs: list) -> None:
    """src = the calling script: assets-src/notes/<asset>.py -> .blend beside it, .glb in assets/notes/."""
    total = sum(triangles(o) for o in objs)
    assert total <= MAX_TRIS, f"{src.stem}: {total} tris > {MAX_TRIS}"
    bpy.ops.wm.save_as_mainfile(filepath=str(src.with_suffix(".blend")))
    glb = src.parents[2] / "assets" / src.parent.name / f"{src.stem}.glb"
    glb.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=str(glb), export_format="GLB", export_apply=True,
                              export_cameras=False, export_lights=False, export_extras=False)
    print("WROTE %s: %s = %d tris" % (src.stem, ", ".join(f"{o.name} {triangles(o)}" for o in objs), total))
