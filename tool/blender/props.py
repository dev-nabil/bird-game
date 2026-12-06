"""Skyglide props: gate column pieces (and later crystals, orbs, eggs).

Units: one gate width W = 1.0. Blender Z-up, X = across the gate.
glTF +Z (towards the game camera) is Blender -Y, so every piece extends from
y = 0 (the collision plane, z = 0 in game) towards the camera (y < 0). Under
perspective the nearer faces project away from the screen centre, so the
silhouette nearest the gap is the y = 0 edge and matches the hitbox.

Collision contract (lib/flight.dart, Gate.touchesBird):
  * the capital spans the full gate width minus a 1.4 % inset on each side,
    for a height of 0.69 W below the lip;
  * the shaft beside the capital is inset 18 % on each side (width 0.64 W).

Pieces (bottom column orientation: lip at z = 0, body below):
  gate_cap.glb    capital, z from 0 down to -0.69
  gate_shaft.glb  shaft tile, z from 0 down to -1.0 (repeat downwards)
The ceiling column uses the same pieces rotated 180 degrees about the view
axis in the game (no negative scale, so triangle winding stays correct).

Blender -b --factory-startup -P tool/blender/props.py -- assets/models
"""
import math
import os
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(globals().get("__file__", "tool/blender/x.py"))))
import sg_common as sg  # noqa: E402

CAP_H = 0.69
INSET_LIP = 0.014
SHAFT_W = 1 - 2 * 0.18
DEPTH_CAP = 0.78
DEPTH_SHAFT = 0.56

COLOURS = dict(
    stone=("#d9a274", 0.88, 0.0),
    stone_dark=("#b47a50", 0.9, 0.0),
    teal=("#3c9a8e", 0.7, 0.0),
    gold=("#e2ac3c", 0.38, 0.55),
    moss=("#86a33c", 0.95, 0.0),
)


class Mesh:
    def __init__(self):
        self.bm = bmesh.new()
        self.slots = []

    def box(self, x0, x1, z0, z1, y0, y1, slot, bevel=0.0):
        """Axis-aligned box; y0 > y1 means towards the camera (negative y)."""
        tmp = bmesh.new()
        bmesh.ops.create_cube(tmp, size=1.0)
        sx, sy, sz = x1 - x0, abs(y1 - y0), z1 - z0
        tmp.transform(Matrix.Diagonal((sx, sy, sz, 1.0)))
        tmp.transform(Matrix.Translation(((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2)))
        if bevel > 0:
            bmesh.ops.bevel(tmp, geom=list(tmp.edges), offset=bevel, segments=1,
                            affect="EDGES", profile=0.5)
        self.merge(tmp, slot)

    def prism(self, points, y0, y1, slot):
        """Extrude a 2D (x, z) polygon between depths y0 and y1."""
        tmp = bmesh.new()
        back = [tmp.verts.new((x, y0, z)) for x, z in points]
        front = [tmp.verts.new((x, y1, z)) for x, z in points]
        tmp.faces.new(back)
        tmp.faces.new(list(reversed(front)))
        n = len(points)
        for i in range(n):
            j = (i + 1) % n
            tmp.faces.new((back[i], back[j], front[j], front[i]))
        bmesh.ops.recalc_face_normals(tmp, faces=tmp.faces)
        self.merge(tmp, slot)

    def merge(self, tmp, slot):
        if slot not in self.slots:
            self.slots.append(slot)
        index = self.slots.index(slot)
        mapping = {v: self.bm.verts.new(v.co) for v in tmp.verts}
        for f in tmp.faces:
            nf = self.bm.faces.new([mapping[v] for v in f.verts])
            nf.material_index = index
        tmp.free()

    def finish(self, name, coll):
        bmesh.ops.recalc_face_normals(self.bm, faces=self.bm.faces)
        mesh = bpy.data.meshes.new(name)
        self.bm.to_mesh(mesh)
        self.bm.free()
        # Two shared materials: matte stone colours and metallic gold.
        sg.colourise(
            mesh, self.slots, lambda slot: COLOURS[slot][0],
            lambda slot: "metal" if slot == "gold" else "stone",
            {"stone": (0.88, 0.0), "metal": (0.38, 0.55)}, name,
        )
        obj = bpy.data.objects.new(name, mesh)
        coll.objects.link(obj)
        return obj


def capital(coll):
    m = Mesh()
    half = 0.5 - INSET_LIP
    # Top slab with a slight overhang look: full width, lip at z = 0.
    m.box(-half, half, -0.13, 0.0, 0.0, -DEPTH_CAP, "stone", bevel=0.012)
    # Moss tufts on the slab edge.
    for x in (-0.36, 0.27):
        m.box(x - 0.07, x + 0.07, -0.02, 0.012, -0.02, -DEPTH_CAP + 0.05, "moss")
    # Frieze block with the sun medallion.
    fz = half - 0.04
    m.box(-fz, fz, -0.46, -0.13, -0.02, -DEPTH_CAP + 0.05, "stone_dark", bevel=0.01)
    # Teal frieze panel on the camera side.
    m.box(-fz + 0.05, fz - 0.05, -0.43, -0.16, -DEPTH_CAP + 0.04, -DEPTH_CAP + 0.01, "teal")
    # Sun medallion: gold diamond and disc.
    d = 0.13
    m.prism([(0, -0.295 + d), (d, -0.295), (0, -0.295 - d), (-d, -0.295)],
            -DEPTH_CAP + 0.02, -DEPTH_CAP - 0.02, "stone")
    disc = [(0.055 * math.cos(a), -0.295 + 0.055 * math.sin(a))
            for a in [i * math.tau / 10 for i in range(10)]]
    m.prism(disc, -DEPTH_CAP, -DEPTH_CAP - 0.045, "gold")
    # Two gold bands.
    m.box(-fz, fz, -0.53, -0.47, -0.01, -DEPTH_CAP + 0.04, "gold", bevel=0.008)
    m.box(-fz + 0.03, fz - 0.03, -0.62, -0.56, -0.03, -DEPTH_CAP + 0.06, "gold", bevel=0.008)
    # Neck down to the shaft width (beside-shaft inset starts below CAP_H).
    sw = SHAFT_W / 2
    m.box(-sw - 0.04, sw + 0.04, -CAP_H, -0.62, -0.04, -DEPTH_SHAFT - 0.06, "stone", bevel=0.01)
    return m.finish("gate_cap", coll)


def shaft(coll):
    m = Mesh()
    sw = SHAFT_W / 2
    # Two stacked stone blocks per tile, slightly offset for a masonry read.
    m.box(-sw, sw, -0.5, 0.0, -0.06, -DEPTH_SHAFT, "stone", bevel=0.014)
    m.box(-sw, sw, -1.0, -0.5, -0.06, -DEPTH_SHAFT, "stone", bevel=0.014)
    # Mortar seams (thin dark bands set back).
    m.box(-sw + 0.005, sw - 0.005, -0.515, -0.485, -0.07, -DEPTH_SHAFT + 0.005, "stone_dark")
    # Teal inlay strip on the camera side with gold diamond studs.
    tw = 0.12
    m.box(-tw, tw, -0.98, -0.02, -DEPTH_SHAFT + 0.01, -DEPTH_SHAFT - 0.012, "teal")
    for zc in (-0.25, -0.75):
        d = 0.07
        m.prism([(0, zc + d), (d, zc), (0, zc - d), (-d, zc)],
                -DEPTH_SHAFT - 0.01, -DEPTH_SHAFT - 0.04, "gold")
    return m.finish("gate_shaft", coll)


args = sg.script_args(globals())
out_dir = sg.project_path(globals(), args[0] if args else "assets/models")
built = []
for name, fn in (("gate_cap", capital), ("gate_shaft", shaft)):
    _, coll = sg.fresh_collection(name)
    obj = fn(coll)
    path = os.path.join(out_dir, f"{name}.glb")
    size = sg.export_glb([obj], path)
    built.append(dict(name=name, bytes=size, tris=sg.tri_count(obj.data),
                      materials=len(obj.data.materials)))
result = {"built": built}
print(result)
