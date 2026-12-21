"""Shared helpers for the terrain scripts (Ilsa). Runs inside Blender 4.0, no third-party code.

Every shape is written in Godot axes (x right, y up, -z away from the player); `gd()` converts to Blender's
Z-up and the glTF exporter converts back, so the numbers in a script are the numbers in the Godot scene.
Two materials only, same slots in every terrain asset: `body` (optionally coloured per face with a vertex
colour, which Godot reads as albedo) and `emissive` (the same lavender white as the stage assets, so the
game can tint it with a material override).
"""
import json
import math
import pathlib
import struct

import bmesh
import bpy

BODY, EMISSIVE = 0, 1                      # material slot order, same in every terrain asset
EMISSIVE_COLOR = "#ccb3ff"                 # cool lavender white, as stage_kit.py
TRI_BUDGET = 20000                         # AssetLibrary.TRIANGLES["terrain"]
MAX_MATERIALS = 2                          # AssetLibrary.MAX_MATERIALS


def gd(x: float, y: float, z: float):
    """Godot (x, y, z) -> Blender (x, -z, y)."""
    return (x, -z, y)


def linear(hex_color: str):
    """sRGB '#rrggbb' -> linear (r, g, b), the space Blender and glTF store."""
    h = hex_color.lstrip("#")
    return tuple(c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4
                 for c in (int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4)))


def reset_scene() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.preferences.filepaths.save_version = 0      # no .blend1 backup next to the .blend


def make_materials(body_hex: str = "#16122b", vertex_colored: bool = False) -> list:
    """[body, emissive]. With vertex_colored the body's base colour comes from the 'Color' attribute."""
    body = bpy.data.materials.new("body")
    body.use_nodes = True
    bsdf = body.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (*linear(body_hex), 1.0)
    bsdf.inputs["Roughness"].default_value = 1.0
    bsdf.inputs["Specular IOR Level"].default_value = 0.0
    if vertex_colored:
        attr = body.node_tree.nodes.new("ShaderNodeVertexColor")
        attr.layer_name = "Color"
        body.node_tree.links.new(attr.outputs["Color"], bsdf.inputs["Base Color"])

    emissive = bpy.data.materials.new("emissive")
    emissive.use_nodes = True
    bsdf = emissive.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (0.02, 0.02, 0.04, 1.0)
    bsdf.inputs["Roughness"].default_value = 1.0
    bsdf.inputs["Specular IOR Level"].default_value = 0.0
    bsdf.inputs["Emission Color"].default_value = (*linear(EMISSIVE_COLOR), 1.0)
    bsdf.inputs["Emission Strength"].default_value = 1.0
    return [body, emissive]


class Builder:
    """One bmesh of flat-shaded polygons, each stamped with a material slot and an optional colour."""

    def __init__(self) -> None:
        self.bm = bmesh.new()
        self.colors: list = []                # (face, linear rgb) for the vertex-colour layer

    def face(self, pts, slot: int, normal=None, color_hex: str = None) -> None:
        """Add a polygon given in Godot coords. `normal` is the Godot-space direction it must face:
        the winding is flipped when it points the other way, so callers need not think about it."""
        f = self.bm.faces.new([self.bm.verts.new(gd(*p)) for p in pts])
        f.material_index = slot
        if normal is not None:
            n = f.normal
            if n.x * normal[0] + n.z * normal[1] - n.y * normal[2] < 0:     # Blender normal -> Godot axes
                f.normal_flip()
        if color_hex:
            self.colors.append((f, linear(color_hex)))

    def box(self, x0, x1, y0, y1, z0, z1, slot: int, color_hex: str = None) -> None:
        """Open-bottom box; z1 is the face toward the player (larger z)."""
        self.face([(x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1)], slot, (0, 0, 1), color_hex)
        self.face([(x0, y1, z1), (x1, y1, z1), (x1, y1, z0), (x0, y1, z0)], slot, (0, 1, 0), color_hex)
        self.face([(x1, y0, z1), (x1, y0, z0), (x1, y1, z0), (x1, y1, z1)], slot, (1, 0, 0), color_hex)
        self.face([(x0, y0, z0), (x0, y0, z1), (x0, y1, z1), (x0, y1, z0)], slot, (-1, 0, 0), color_hex)

    def to_object(self, name: str, materials: list):
        self.bm.normal_update()
        self.bm.faces.index_update()
        indexed = [(f.index, rgb) for f, rgb in self.colors]
        mesh = bpy.data.meshes.new(f"{name}_mesh")
        self.bm.to_mesh(mesh)
        if self.colors:
            layer = mesh.color_attributes.new("Color", "FLOAT_COLOR", "CORNER")
            for index, rgb in indexed:
                for loop in mesh.polygons[index].loop_indices:
                    layer.data[loop].color = (*rgb, 1.0)
        self.bm.free()
        for p in mesh.polygons:
            p.use_smooth = False
        for mat in materials:
            mesh.materials.append(mat)
        obj = bpy.data.objects.new(name, mesh)
        bpy.context.scene.collection.objects.link(obj)
        return obj


def save_and_export(src: pathlib.Path) -> dict:
    """src = the calling script: assets-src/terrain/<asset>.py -> .blend beside it, .glb in assets/terrain/.
    Reads the .glb back and returns {'tris', 'materials', 'min', 'max'} (Godot axes) for the script to assert on."""
    bpy.ops.wm.save_as_mainfile(filepath=str(src.with_suffix(".blend")))
    glb = src.parents[2] / "assets" / src.parent.name / f"{src.stem}.glb"
    glb.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=str(glb), export_format="GLB", export_apply=True)
    info = read_glb(glb)
    print(f"{src.stem}: tris {info['tris']}  materials {info['materials']}  "
          f"min {info['min']}  max {info['max']}  ->  {glb}")
    assert info["tris"] <= TRI_BUDGET, f"{info['tris']} tris, budget {TRI_BUDGET}"
    assert info["materials"] <= MAX_MATERIALS, f"{info['materials']} materials, max {MAX_MATERIALS}"
    return info


def read_glb(path: pathlib.Path) -> dict:
    data = path.read_bytes()
    gltf = json.loads(data[20:20 + struct.unpack_from("<I", data, 12)[0]])
    tris, lo, hi = 0, [1e9] * 3, [-1e9] * 3
    for mesh in gltf["meshes"]:
        for prim in mesh["primitives"]:
            tris += gltf["accessors"][prim["indices"]]["count"] // 3
            acc = gltf["accessors"][prim["attributes"]["POSITION"]]
            lo = [min(a, b) for a, b in zip(lo, acc["min"])]
            hi = [max(a, b) for a, b in zip(hi, acc["max"])]
    return {"tris": tris, "materials": len(gltf.get("materials", [])), "min": lo, "max": hi}
