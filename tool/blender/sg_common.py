"""Shared helpers for the Skyglide Blender scripts (Blender 5.x)."""
import os
import sys

import bpy

FPS = 24


def srgb(hex_colour):
    """Hex sRGB to linear RGBA."""
    h = hex_colour.lstrip("#")
    out = []
    for i in (0, 2, 4):
        c = int(h[i:i + 2], 16) / 255
        out.append(c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4)
    return (*out, 1.0)


def material(name, hex_colour, roughness=0.62, metallic=0.0):
    mat = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    if not mat.node_tree:
        mat.use_nodes = True
    bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = srgb(hex_colour)
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Metallic"].default_value = metallic
    mat.diffuse_color = srgb(hex_colour)  # Workbench preview colour.
    return mat


def fresh_collection(name):
    """A clean collection in the context scene. Building in the context scene
    matters: exporting another scene crashes Blender 5.4 alpha."""
    scene = bpy.context.scene
    scene.render.fps = FPS
    if bpy.app.background:
        for obj in list(scene.collection.objects):
            if obj.name in {"Cube", "Light", "Camera"}:
                bpy.data.objects.remove(obj, do_unlink=True)
    coll = bpy.data.collections.get(name)
    if coll:
        for obj in list(coll.objects):
            data = obj.data
            bpy.data.objects.remove(obj, do_unlink=True)
            if data is not None and data.users == 0:
                if isinstance(data, bpy.types.Mesh):
                    bpy.data.meshes.remove(data)
                elif isinstance(data, bpy.types.Armature):
                    bpy.data.armatures.remove(data)
    else:
        coll = bpy.data.collections.new(name)
        scene.collection.children.link(coll)
    return scene, coll


def export_glb(objects, path, animations=False):
    scene = bpy.context.scene
    for obj in scene.objects:
        obj.select_set(False)
    for obj in objects:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    props = bpy.ops.export_scene.gltf.get_rna_type().properties.keys()
    kwargs = dict(
        filepath=path, export_format="GLB", use_selection=True,
        export_apply=True, export_yup=True, export_animations=animations,
        export_skins=animations, export_materials="EXPORT",
    )
    optional = dict(
        export_animation_mode="NLA_TRACKS", export_texcoords=False,
        export_def_bones=False, export_extras=False, export_cameras=False,
        export_lights=False, export_optimize_animation_size=True,
        export_force_sampling=True, export_frame_range=False,
        export_vertex_color="ACTIVE",
    )
    kwargs.update({k: v for k, v in optional.items() if k in props})
    os.makedirs(os.path.dirname(path), exist_ok=True)
    bpy.ops.export_scene.gltf(**kwargs)
    return os.path.getsize(path)


def script_args(namespace):
    """Arguments after `--` (headless) or ARGS (live Blender via bl.py)."""
    if "ARGS" in namespace:
        return list(namespace["ARGS"])
    if "--" in sys.argv:
        return sys.argv[sys.argv.index("--") + 1:]
    return []


def project_path(namespace, rel):
    if os.path.isabs(rel):
        return rel
    here = os.path.dirname(os.path.abspath(namespace.get("__file__", "tool/blender/x.py")))
    return os.path.normpath(os.path.join(here, "..", "..", rel))


def tri_count(mesh):
    return sum(len(p.vertices) - 2 for p in mesh.polygons)


def vertex_colour_material(name, roughness=0.62, metallic=0.0):
    """A material whose base colour is the mesh's "Col" colour attribute."""
    mat = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    if not mat.node_tree:
        mat.use_nodes = True
    nodes = mat.node_tree.nodes
    bsdf = next(n for n in nodes if n.type == "BSDF_PRINCIPLED")
    attr = next((n for n in nodes if n.type == "VERTEX_COLOR"), None) or nodes.new("ShaderNodeVertexColor")
    attr.layer_name = "Col"
    mat.node_tree.links.new(attr.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Metallic"].default_value = metallic
    return mat


def colourise(mesh, slot_names, colour_of, group_of, groups, prefix):
    """Bake per-face slot colours into a "Col" colour attribute and collapse
    the slots into a few shared materials, one draw call each in the game.

    slot_names: the slot name for each current material index.
    colour_of(slot) -> hex colour. group_of(slot) -> group key.
    groups: {key: (roughness, metallic)} in material order.
    """
    attr = mesh.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
    keys = list(groups)
    face_groups = []
    for poly in mesh.polygons:
        slot = slot_names[poly.material_index]
        col = srgb(colour_of(slot))
        for li in poly.loop_indices:
            attr.data[li].color = col
        face_groups.append(keys.index(group_of(slot)))
    mesh.color_attributes.active_color = attr
    mesh.color_attributes.render_color_index = mesh.color_attributes.active_color_index
    # clear() resets the face material indices, so assign them afterwards.
    mesh.materials.clear()
    for key in keys:
        rough, metal = groups[key]
        mesh.materials.append(vertex_colour_material(f"{prefix}_{key}", rough, metal))
    for poly, group in zip(mesh.polygons, face_groups):
        poly.material_index = group
