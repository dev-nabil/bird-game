"""QA preview: import a GLB (round-trip check) and render pose frames.

Blender -b --factory-startup -P tool/blender/preview.py -- in.glb out_dir [anim]
Renders Workbench frames of the chosen animation from a 3/4 side camera.
Internal QA only; these renders are not game assets.
"""
import math
import os
import sys

import bpy
from mathutils import Vector

args = sys.argv[sys.argv.index("--") + 1:]
glb, out = args[0], args[1]
anim = args[2] if len(args) > 2 else "flap"
os.makedirs(out, exist_ok=True)
for obj in list(bpy.context.scene.objects):
    bpy.data.objects.remove(obj, do_unlink=True)
bpy.ops.import_scene.gltf(filepath=glb)
scene = bpy.context.scene
rig = next(o for o in scene.objects if o.type == "ARMATURE")
action = next((a for a in bpy.data.actions if a.name == anim or a.name.endswith("_" + anim)), None)
names = [a.name for a in bpy.data.actions]
if action:
    rig.animation_data_create()
    rig.animation_data.action = action
    if hasattr(rig.animation_data, "action_slot") and action.slots:
        rig.animation_data.action_slot = action.slots[0]
cam_data = bpy.data.cameras.new("cam")
cam_data.lens = 50
cam = bpy.data.objects.new("cam", cam_data)
scene.collection.objects.link(cam)
cam.location = Vector((0.9, -2.3, 0.75))
direction = Vector((0.05, 0, 0.02)) - cam.location
cam.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
scene.camera = cam
scene.render.engine = "BLENDER_WORKBENCH"
scene.display.shading.light = "STUDIO"
scene.display.shading.color_type = "MATERIAL"
scene.display.shading.show_specular_highlight = True
scene.render.resolution_x, scene.render.resolution_y = 520, 360
scene.render.film_transparent = False
scene.world = scene.world or bpy.data.worlds.new("w")
scene.display.shading.background_type = "VIEWPORT"
scene.display.shading.background_color = (0.55, 0.75, 0.85)
fps = scene.render.fps
frames = [0, 3, 6, 9] if anim == "flap" else [0, 2, 5] if anim == "hit" else [0, 4]
rendered = []
for f in frames:
    scene.frame_set(f)
    scene.render.filepath = os.path.join(out, f"{anim}_{f:02d}.png")
    bpy.ops.render.render(write_still=True)
    rendered.append(scene.render.filepath)
print("PREVIEW", {"actions": names, "rendered": rendered})
