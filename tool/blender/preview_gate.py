"""QA preview of a gate as the game camera sees it (internal only).

Blender -b --factory-startup -P tool/blender/preview_gate.py -- out.png
World units match lib/render/world_map.dart: screen height 1.0, z = 0 is
the collision plane, the camera looks along -Z (Blender +Y) from distance D.
"""
import math
import os
import sys

import bpy
from mathutils import Euler, Vector

args = sys.argv[sys.argv.index("--") + 1:]
out = args[0]
root = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
models = os.path.join(root, "assets", "models")
for obj in list(bpy.context.scene.objects):
    bpy.data.objects.remove(obj, do_unlink=True)


def load(name):
    before = set(bpy.context.scene.objects)
    bpy.ops.import_scene.gltf(filepath=os.path.join(models, name + ".glb"))
    return [o for o in bpy.context.scene.objects if o not in before]


ASPECT = 390 / 840
GATE_W = 0.18 * ASPECT  # world width of a gate
FOV = math.radians(30)
D = 0.5 / math.tan(FOV / 2)
gap_center, gap = 0.5, 0.39  # normalized, top-left origin
gx = 0.55  # gate.x (left edge, normalized)


def world(nx, ny):
    return Vector(((nx - 0.5) * ASPECT, 0.0, 0.5 - ny))  # Blender: x, y(depth), z(up)


def column(lip_ny, ceiling):
    length = (lip_ny if ceiling else 1 - lip_ny) + 0.05
    cx = gx + 0.18 / 2
    base = world(cx, lip_ny)
    rot = Euler((0, math.radians(180), 0)) if ceiling else Euler((0, 0, 0))
    sign = 1 if ceiling else -1
    pieces = [("gate_cap", 0.0)]
    t = 0.69
    while t < length / GATE_W:
        pieces.append(("gate_shaft", t))
        t += 1.0
    for name, offset in pieces:
        for o in load(name):
            if o.parent is None:
                o.scale = (GATE_W,) * 3
                o.rotation_mode = "XYZ"
                o.rotation_euler = rot
                o.location = base + Vector((0, 0, sign * offset * GATE_W))


column(gap_center - gap / 2, True)
column(gap_center + gap / 2, False)
bird = [o for o in load("bird_kingfisher") if o.parent is None]
for o in bird:
    o.scale = (0.164 * ASPECT / 1.25,) * 3
    o.location = world(0.27, 0.5)

# Hitbox guide lines at the gap edges (thin red bars on the z = 0 plane).
mat = bpy.data.materials.new("guide")
mat.diffuse_color = (1, 0, 0, 1)
for ny in (gap_center - gap / 2, gap_center + gap / 2):
    bpy.ops.mesh.primitive_plane_add(size=1)
    p = bpy.context.active_object
    p.scale = (GATE_W * 1.6, 0.0012, 1)
    p.rotation_euler = Euler((math.radians(90), 0, 0))
    p.location = world(gx + 0.09, ny) + Vector((0, 0.001, 0))
    p.data.materials.append(mat)

cam_data = bpy.data.cameras.new("cam")
cam_data.sensor_fit = "VERTICAL"
cam_data.angle_y = FOV
cam = bpy.data.objects.new("cam", cam_data)
bpy.context.scene.collection.objects.link(cam)
cam.location = Vector((0, -D, 0))
cam.rotation_euler = Euler((math.radians(90), 0, 0))
scene = bpy.context.scene
scene.camera = cam
scene.render.engine = "BLENDER_WORKBENCH"
scene.display.shading.light = "STUDIO"
scene.display.shading.color_type = "MATERIAL"
scene.display.shading.background_type = "VIEWPORT"
scene.display.shading.background_color = (0.62, 0.8, 0.88)
scene.render.resolution_x, scene.render.resolution_y = 390, 840
scene.render.filepath = out
bpy.ops.render.render(write_still=True)
print("PREVIEW", out)
