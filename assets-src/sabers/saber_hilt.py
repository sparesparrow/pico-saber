"""PICO Saber: saber hilt (Ilona, modeler). Rebuilds everything from scratch:

    blender -b --python assets-src/sabers/saber_hilt.py

Writes assets-src/sabers/saber_hilt.blend and assets/sabers/saber_hilt.glb.

Frame in Godot (after glTF export): metres, hand grip at the origin, blade along -Z.
  pommel  z = +0.135   ...   emitter lip z = -0.05   ->  blade_base (0, 0, -0.05)
                                                         blade_tip  (0, 0, -1.05)
Blender is Z-up and the glTF exporter maps Blender +Y to glTF -Z, so the model is
built along Blender +Y (pommel at y = -0.135, emitter at y = +0.05).

Materials (both plain Principled BSDF, so Godot gl_compatibility imports them as StandardMaterial3D):
  hilt_metal   dark gunmetal, metallic
  hilt_accent  near-white emissive rings; Saber.gd can override albedo/emission with the hand colour
"""
import math
import os

import bmesh
import bpy

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
BLEND = os.path.join(ROOT, "assets-src", "sabers", "saber_hilt.blend")
GLB = os.path.join(ROOT, "assets", "sabers", "saber_hilt.glb")

SEGMENTS = 16
TRI_BUDGET = 5000
BLADE_LENGTH = 1.0
BLADE_BASE_Y = 0.05          # emitter lip; Godot z = -0.05

# Profile of the hilt, bottom (pommel) to top (emitter), as (radius, y, material).
# Each consecutive pair becomes one band of quads; radius 0 is a cap centre.
METAL, ACCENT = 0, 1
PROFILE = [
    (0.000, -0.135, METAL),   # pommel cap centre
    (0.012, -0.135, METAL),
    (0.020, -0.127, METAL),   # bevel
    (0.022, -0.112, METAL),   # pommel ball
    (0.017, -0.098, METAL),   # neck
    (0.017, -0.092, ACCENT),  # lower accent ring
    (0.019, -0.088, ACCENT),
    (0.018, -0.084, METAL),   # grip with five ribs
    (0.018, -0.074, METAL),
    (0.021, -0.072, METAL),
    (0.021, -0.066, METAL),
    (0.018, -0.064, METAL),
    (0.018, -0.052, METAL),
    (0.021, -0.050, METAL),
    (0.021, -0.044, METAL),
    (0.018, -0.042, METAL),
    (0.018, -0.030, METAL),
    (0.021, -0.028, METAL),
    (0.021, -0.022, METAL),
    (0.018, -0.020, METAL),
    (0.018, -0.008, METAL),
    (0.021, -0.006, METAL),
    (0.021, 0.000, METAL),
    (0.024, 0.003, ACCENT),   # guard ring
    (0.024, 0.009, ACCENT),
    (0.019, 0.012, METAL),    # emitter: waist, flare, lip
    (0.019, 0.020, METAL),
    (0.027, 0.036, METAL),
    (0.027, 0.047, METAL),
    (0.024, BLADE_BASE_Y, METAL),   # outer lip
    (0.014, BLADE_BASE_Y, ACCENT),  # emitter face (the blade grows out of it)
    (0.000, BLADE_BASE_Y - 0.004, ACCENT),
]


def reset_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.unit_settings.system = "METRIC"
    bpy.context.scene.unit_settings.scale_length = 1.0


def make_material(name, color, metallic, roughness, emission=None):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = color
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = roughness
    if emission is not None:
        bsdf.inputs["Emission Color"].default_value = emission
        bsdf.inputs["Emission Strength"].default_value = 1.0
    mat.diffuse_color = color
    return mat


def build_hilt():
    mesh = bpy.data.meshes.new("saber_hilt")
    obj = bpy.data.objects.new("saber_hilt", mesh)
    bpy.context.scene.collection.objects.link(obj)
    mesh.materials.append(make_material("hilt_metal", (0.20, 0.20, 0.23, 1.0), 0.85, 0.35))
    mesh.materials.append(make_material("hilt_accent", (0.9, 0.9, 0.95, 1.0), 0.0, 0.5, (0.9, 0.9, 0.95, 1.0)))

    bm = bmesh.new()
    rings = []
    for r, y, _ in PROFILE:
        if r == 0.0:
            rings.append([bm.verts.new((0.0, y, 0.0))])
        else:
            rings.append([bm.verts.new((r * math.cos(a), y, r * math.sin(a)))
                          for a in (2.0 * math.pi * i / SEGMENTS for i in range(SEGMENTS))])
    for k in range(len(PROFILE) - 1):
        mat = PROFILE[k + 1][2]
        lo, hi = rings[k], rings[k + 1]
        for i in range(SEGMENTS):
            j = (i + 1) % SEGMENTS
            if len(lo) == 1:
                f = bm.faces.new((lo[0], hi[j], hi[i]))
            elif len(hi) == 1:
                f = bm.faces.new((lo[i], lo[j], hi[0]))
            else:
                f = bm.faces.new((lo[i], lo[j], hi[j], hi[i]))
            f.material_index = mat
            f.smooth = True
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()

    # Hard edges where the profile kinks (ribs, bevels), smooth around the barrel.
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    mod = obj.modifiers.new("edge_split", "EDGE_SPLIT")
    mod.split_angle = math.radians(35)
    bpy.ops.object.modifier_apply(modifier=mod.name)
    return obj


def add_marker(name, y):
    empty = bpy.data.objects.new(name, None)
    empty.empty_display_type = "ARROWS"
    empty.empty_display_size = 0.02
    empty.location = (0.0, y, 0.0)
    bpy.context.scene.collection.objects.link(empty)
    return empty


def tri_count(obj):
    dg = bpy.context.evaluated_depsgraph_get()
    mesh = obj.evaluated_get(dg).to_mesh()
    mesh.calc_loop_triangles()
    n = len(mesh.loop_triangles)
    obj.evaluated_get(dg).to_mesh_clear()
    return n


def main():
    reset_scene()
    hilt = build_hilt()
    add_marker("blade_base", BLADE_BASE_Y)
    add_marker("blade_tip", BLADE_BASE_Y + BLADE_LENGTH)

    tris = tri_count(hilt)
    assert tris <= TRI_BUDGET, f"{tris} tris over budget {TRI_BUDGET}"

    os.makedirs(os.path.dirname(BLEND), exist_ok=True)
    os.makedirs(os.path.dirname(GLB), exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=BLEND)
    bpy.ops.export_scene.gltf(
        filepath=GLB,
        export_format="GLB",
        export_yup=True,              # Blender +Y -> glTF/Godot -Z
        export_apply=True,
        export_cameras=False,
        export_lights=False,
        export_materials="EXPORT",
        export_image_format="NONE",
        export_extras=False,
    )
    print(f"saber_hilt: {tris} triangles (budget {TRI_BUDGET}) -> {GLB}")


main()
