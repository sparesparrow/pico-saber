"""Shared helpers for the stage set-dressing scripts (Mira). Runs inside Blender 4.0, no third-party code.

Conventions (see assets-src/README in Todd's ruling): 1 unit = 1 m, Blender +Z up and -Y toward the player,
which arrives in Godot as +Y up and +Z toward the player. Two materials only: `body` and `emissive`.
"""
import math
import pathlib

import bmesh
import bpy
from mathutils import Matrix, Vector

BODY, EMISSIVE = 0, 1                      # material slot order, same in every stage asset
EMISSIVE_COLOR = (0.80, 0.70, 1.00)        # cool lavender white: the game tints it per beat with a material override


def reset_scene() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)


def _material(name: str, base, metallic: float, roughness: float, glow: float):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (*base, 1.0)
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = roughness
    if glow > 0.0:
        bsdf.inputs["Emission Color"].default_value = (*EMISSIVE_COLOR, 1.0)
        bsdf.inputs["Emission Strength"].default_value = glow
    return mat


def make_materials() -> list:
    """[body, emissive]: dark graphite metal, and a flat glow the game recolours and pulses."""
    body = _material("body", (0.045, 0.04, 0.07), 0.35, 0.55, 0.0)
    emissive = _material("emissive", EMISSIVE_COLOR, 0.0, 1.0, 1.0)
    return [body, emissive]


class Builder:
    """One bmesh, many flat-shaded primitives, each stamped with a material slot."""

    def __init__(self) -> None:
        self.bm = bmesh.new()

    def _stamp(self, first_face: int, slot: int) -> None:
        self.bm.faces.ensure_lookup_table()
        for f in self.bm.faces[first_face:]:
            f.material_index = slot

    def box(self, center, size, slot: int, rot_z: float = 0.0) -> None:
        n = len(self.bm.faces)
        res = bmesh.ops.create_cube(self.bm, size=1.0)
        m = Matrix.Translation(Vector(center)) @ Matrix.Rotation(rot_z, 4, "Z") @ Matrix.Diagonal((*size, 1.0))
        bmesh.ops.transform(self.bm, matrix=m, verts=res["verts"])
        self._stamp(n, slot)

    def frustum(self, sides: int, r_bottom: float, r_top: float, z0: float, z1: float, slot: int, spin: float = 0.0) -> None:
        n = len(self.bm.faces)
        res = bmesh.ops.create_cone(self.bm, cap_ends=True, cap_tris=False, segments=sides,
                                    radius1=r_bottom, radius2=r_top, depth=z1 - z0)
        m = Matrix.Translation((0, 0, (z0 + z1) / 2)) @ Matrix.Rotation(spin, 4, "Z")
        bmesh.ops.transform(self.bm, matrix=m, verts=res["verts"])
        self._stamp(n, slot)

    def bipyramid(self, sides: int, radius: float, z_mid: float, half_height: float, slot: int, spin: float = 0.0) -> None:
        n = len(self.bm.faces)
        ring = [self.bm.verts.new((radius * math.cos(spin + a * math.tau / sides),
                                   radius * math.sin(spin + a * math.tau / sides), z_mid)) for a in range(sides)]
        top = self.bm.verts.new((0, 0, z_mid + half_height))
        bottom = self.bm.verts.new((0, 0, z_mid - half_height))
        for a in range(sides):
            b = (a + 1) % sides
            self.bm.faces.new((ring[a], ring[b], top))
            self.bm.faces.new((ring[b], ring[a], bottom))
        self._stamp(n, slot)

    def triangle_prism(self, corners_xz, y_front: float, y_back: float, slot: int) -> None:
        """Triangle in the XZ plane (counter-clockwise seen from the front, -Y), extruded from y_front to y_back."""
        n = len(self.bm.faces)
        front = [self.bm.verts.new((x, y_front, z)) for x, z in corners_xz]
        back = [self.bm.verts.new((x, y_back, z)) for x, z in corners_xz]
        self.bm.faces.new(front)
        self.bm.faces.new(back[::-1])
        for a in range(3):
            b = (a + 1) % 3
            self.bm.faces.new((front[a], front[b], back[b], back[a]))
        self._stamp(n, slot)

    def rect_ring(self, half_w: float, half_h: float, thickness: float, depth: float, slot: int) -> None:
        """Flat rectangular frame in the XZ plane, inner edge exactly at (half_w, half_h), centred on the origin."""
        n = len(self.bm.faces)
        iw, ih, ow, oh, d = half_w, half_h, half_w + thickness, half_h + thickness, depth / 2
        def loop(w, h, y):
            return [self.bm.verts.new(p) for p in ((-w, y, -h), (w, y, -h), (w, y, h), (-w, y, h))]
        of, oback, inf, inback = loop(ow, oh, -d), loop(ow, oh, d), loop(iw, ih, -d), loop(iw, ih, d)
        for a in range(4):
            b = (a + 1) % 4
            self.bm.faces.new((of[a], of[b], inf[b], inf[a]))              # front (toward the player, -Y)
            self.bm.faces.new((oback[b], oback[a], inback[a], inback[b]))  # back
            self.bm.faces.new((of[b], of[a], oback[a], oback[b]))          # outer wall
            self.bm.faces.new((inf[a], inf[b], inback[b], inback[a]))      # inner wall (faces the opening)
        self._stamp(n, slot)

    def to_object(self, name: str, materials: list, parent=None, location=(0, 0, 0)):
        self.bm.normal_update()
        mesh = bpy.data.meshes.new(f"{name}_mesh")
        self.bm.to_mesh(mesh)
        self.bm.free()
        for f in mesh.polygons:
            f.use_smooth = False
        for mat in materials:
            mesh.materials.append(mat)
        obj = bpy.data.objects.new(name, mesh)
        bpy.context.scene.collection.objects.link(obj)
        obj.parent = parent
        obj.location = location
        return obj


def tri_count() -> int:
    dg = bpy.context.evaluated_depsgraph_get()
    return sum(len(p.vertices) - 2 for o in bpy.context.scene.objects if o.type == "MESH"
               for p in o.evaluated_get(dg).data.polygons)


def save_and_export(src: pathlib.Path) -> None:
    """src = the calling script: assets-src/<area>/<asset>.py -> .blend beside it, .glb in assets/<area>/."""
    bpy.ops.wm.save_as_mainfile(filepath=str(src.with_suffix(".blend")))
    glb = src.parents[2] / "assets" / src.parent.name / f"{src.stem}.glb"
    glb.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=str(glb), export_format="GLB", export_apply=True)
    print(f"{src.stem}: tris {tri_count()}  ->  {glb}")
