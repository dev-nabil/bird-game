"""Parametric low-poly bird generator for Skyglide (Blender 5.x).

One rig, many species: a species entry sets proportions and colours, and the
script builds a single skinned mesh (body, head, beak, eyes, crest, tail,
wings), an armature and the animations `flap`, `glide`, `boost`, `hit`.

Coordinates: Blender Z-up, the bird faces +X, wings span ±Y, overall length
about 1.0 from tail tip to beak tip. glTF export converts to Y-up, so in the
game the bird faces +X with the side profile towards a camera on +Z.

Materials are flat colours only (no raster textures).

Run headless (the supported path; the live-Blender route via bl.py crashed
Blender 5.4.0 alpha during export):
    Blender -b --factory-startup -P tool/blender/bird_rig.py -- kingfisher assets/models
"""

import math
import os
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(globals().get("__file__", "tool/blender/x.py"))))
import sg_common as sg  # noqa: E402


# Colours are sRGB hex; proportions are multipliers of the base kingfisher.
SPECIES = {
    "kingfisher": dict(
        back="#1f63c9",
        crown="#2a7fe0",
        belly="#f29424",
        cheek="#f29424",
        throat="#fbf3e2",
        wing_inner="#2fc2c7",
        wing_bar="#f4e3c1",
        wing_outer="#1b4fae",
        tail="#1f5fc4",
        tail_tip="#ef7660",
        beak="#eaa52a",
        beak_len=0.30,
        crest=3,
        body=(1.0, 1.0, 1.0),
        head=1.0,
        span=1.0,
        tail_len=1.0,
    ),
}


class Builder:
    """Accumulates parts into one bmesh with material and bone assignments."""

    def __init__(self):
        self.bm = bmesh.new()
        self.slots = []  # material names in slot order
        self.deform = self.bm.verts.layers.deform.verify()
        self.groups = []  # vertex group names in index order

    def slot(self, name):
        if name not in self.slots:
            self.slots.append(name)
        return self.slots.index(name)

    def group(self, name):
        if name not in self.groups:
            self.groups.append(name)
        return self.groups.index(name)

    def add(self, src_bm, matrix, paint, bone):
        """Copy src_bm in, transformed. paint(face_center) -> material name.
        bone(vertex_co) -> {bone: weight}."""
        src_bm.transform(matrix)
        mapping = {}
        for v in src_bm.verts:
            nv = self.bm.verts.new(v.co)
            for name, w in bone(v.co).items():
                nv[self.deform][self.group(name)] = w
            mapping[v] = nv
        for f in src_bm.faces:
            try:
                nf = self.bm.faces.new([mapping[v] for v in f.verts])
            except ValueError:
                continue
            nf.material_index = self.slot(paint(f.calc_center_median()))
            nf.smooth = True
        src_bm.free()


def ellipsoid(segments, rings, radii):
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=segments, v_segments=rings, radius=1.0)
    bm.transform(Matrix.Diagonal((*radii, 1.0)))
    return bm


def cone(segments, r_base, length, flatten=1.0):
    """Cone along +X from x=0 (base) to x=length (tip)."""
    bm = bmesh.new()
    bmesh.ops.create_cone(
        bm, cap_ends=True, cap_tris=True, segments=segments,
        radius1=r_base, radius2=0.0, depth=length,
    )
    # create_cone is centred on Z; rotate to +X and move base to x=0.
    bm.transform(Matrix.Rotation(math.radians(90), 4, "Y"))
    bm.transform(Matrix.Translation((length / 2, 0, 0)))
    bm.transform(Matrix.Diagonal((1.0, flatten, 1.0, 1.0)))
    return bm


def strip(stations, thickness):
    """A thin strip from (x_lead, x_trail, y, z) stations; returns bmesh."""
    bm = bmesh.new()
    top, bottom = [], []
    for xl, xt, y, z in stations:
        top.append((bm.verts.new((xl, y, z + thickness / 2)), bm.verts.new((xt, y, z + thickness / 2))))
        bottom.append((bm.verts.new((xl, y, z - thickness / 2)), bm.verts.new((xt, y, z - thickness / 2))))
    for i in range(len(stations) - 1):
        a, b = top[i], top[i + 1]
        c, d = bottom[i], bottom[i + 1]
        bm.faces.new((a[0], a[1], b[1], b[0]))  # top
        bm.faces.new((c[0], d[0], d[1], c[1]))  # bottom
        bm.faces.new((a[0], b[0], d[0], c[0]))  # leading edge
        bm.faces.new((a[1], c[1], d[1], b[1]))  # trailing edge
    first, last = (top[0], bottom[0]), (top[-1], bottom[-1])
    bm.faces.new((first[0][0], first[1][0], first[1][1], first[0][1]))
    bm.faces.new((last[0][0], last[0][1], last[1][1], last[1][0]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return bm


def build_mesh(spec, name):
    sx, sy, sz = spec["body"]
    hs, span, tl = spec["head"], spec["span"], spec["tail_len"]
    b = Builder()
    solid = lambda bone: (lambda co: {bone: 1.0})

    # Body: ellipsoid tapering towards the tail, belly colour underneath.
    body = ellipsoid(14, 9, (0.30 * sx, 0.165 * sy, 0.175 * sz))
    for v in body.verts:
        if v.co.x < 0:
            k = 1 + 0.42 * v.co.x / (0.30 * sx)
            v.co.y *= k
            v.co.z = v.co.z * k + 0.02 * v.co.x
    b.add(
        body, Matrix.Identity(4),
        lambda c: "belly" if c.z < -0.035 + 0.12 * max(0.0, c.x) else "back",
        solid("body"),
    )

    # Head.
    hc = Vector((0.27 * sx, 0, 0.085 * sz))
    hr = 0.145 * hs
    head = ellipsoid(12, 8, (hr * 1.05, hr * 0.92, hr))

    def head_paint(c):
        local = c - hc
        if local.z < -0.045 * hs and local.x > -0.02:
            return "throat"
        if local.z < 0.02 * hs:
            return "cheek"
        return "crown"

    b.add(head, Matrix.Translation(hc), head_paint, solid("head"))

    # Beak.
    beak_base = hc + Vector((hr * 0.82, 0, -0.01))
    b.add(
        cone(6, 0.048 * hs, spec["beak_len"], flatten=0.75),
        Matrix.Translation(beak_base) @ Matrix.Rotation(math.radians(-4), 4, "Y"),
        lambda c: "beak", solid("head"),
    )

    # Eyes with a highlight.
    for side in (1, -1):
        eye_at = hc + Vector((hr * 0.48, side * hr * 0.74, hr * 0.22))
        b.add(ellipsoid(8, 6, (0.032 * hs,) * 3), Matrix.Translation(eye_at),
              lambda c: "eye", solid("head"))
        hi_at = eye_at + Vector((0.012 * hs, side * 0.024 * hs, 0.012 * hs))
        b.add(ellipsoid(6, 4, (0.011 * hs,) * 3), Matrix.Translation(hi_at),
              lambda c: "eye_hi", solid("head"))

    # Crest tufts sweeping back.
    for i in range(spec["crest"]):
        tuft = cone(5, 0.045 * hs, (0.17 - 0.03 * i) * hs, flatten=0.55)
        at = hc + Vector((-0.02 * hs - 0.045 * i * hs, 0, hr * 0.78))
        rot = Matrix.Rotation(math.radians(150 + 12 * i), 4, "Y")
        b.add(tuft, Matrix.Translation(at) @ rot, lambda c: "crown", solid("head"))

    # Tail: a widening, thin fan with a coloured tip.
    root_x, tip_x = -0.22 * sx, -0.22 * sx - 0.34 * tl
    tail_st = []
    for i in range(4):
        t = i / 3
        x = root_x + (tip_x - root_x) * t
        tail_st.append((x, 0.05 + 0.10 * t, -0.01 - 0.04 * t))
    tail = bmesh.new()
    rows = []
    for x, half, z in tail_st:
        rows.append([tail.verts.new((x, y, z + dz)) for y in (-half, half) for dz in (0.012, -0.012)])
    for r0, r1 in zip(rows, rows[1:]):
        # verts: 0 left-top 1 left-bottom 2 right-top 3 right-bottom
        tail.faces.new((r0[0], r0[2], r1[2], r1[0]))
        tail.faces.new((r0[1], r1[1], r1[3], r0[3]))
        tail.faces.new((r0[0], r1[0], r1[1], r0[1]))
        tail.faces.new((r0[2], r0[3], r1[3], r1[2]))
    tail.faces.new((rows[-1][0], rows[-1][2], rows[-1][3], rows[-1][1]))
    bmesh.ops.recalc_face_normals(tail, faces=tail.faces)
    tip_cut = root_x + (tip_x - root_x) * 0.62
    b.add(tail, Matrix.Identity(4),
          lambda c: "tail_tip" if c.x < tip_cut else "tail",
          lambda co: {"tail": 1.0} if co.x < root_x - 0.04 else {"tail": 0.5, "body": 0.5})

    # Wings: stations (x_lead, x_trail, y, z) with scalloped primaries.
    shoulder = Vector((0.04 * sx, 0.13 * sy, 0.075 * sz))
    profile = [
        (0.13, -0.15, 0.00), (0.12, -0.25, 0.10), (0.09, -0.21, 0.18),
        (0.05, -0.29, 0.26), (0.01, -0.22, 0.33), (-0.04, -0.28, 0.40),
        (-0.09, -0.22, 0.47), (-0.13, -0.24, 0.53), (-0.17, -0.20, 0.57),
    ]
    elbow = 0.27 * span
    for side, suffix in ((1, "L"), (-1, "R")):
        stations = [
            (shoulder.x + xl, shoulder.x + xt, side * (shoulder.y + y * span), shoulder.z + 0.03 * (y / 0.57) ** 2)
            for xl, xt, y in profile
        ]
        if side < 0:
            stations.reverse()
        wing = strip(stations, 0.016)

        def wing_paint(c, side=side):
            y = abs(c.y) - shoulder.y
            if y < 0.20 * span:
                return "wing_inner"
            if y < 0.27 * span:
                return "wing_bar"
            return "wing_outer"

        def wing_bone(co, suffix=suffix):
            y = abs(co.y) - shoulder.y
            if y < elbow - 0.05:
                return {f"wing.{suffix}": 1.0}
            if y > elbow + 0.05:
                return {f"wingtip.{suffix}": 1.0}
            t = (y - (elbow - 0.05)) / 0.10
            return {f"wing.{suffix}": 1 - t, f"wingtip.{suffix}": t}

        b.add(wing, Matrix.Identity(4), wing_paint, wing_bone)

    mesh = bpy.data.meshes.new(name)
    b.bm.to_mesh(mesh)
    b.bm.free()
    fixed = {"eye": "#16110f", "eye_hi": "#ffffff"}
    # One shared material per bird: colours live in the vertex colours.
    sg.colourise(
        mesh, b.slots, lambda slot: spec.get(slot, fixed.get(slot)),
        lambda slot: "feathers", {"feathers": (0.62, 0.0)}, name,
    )
    for poly in mesh.polygons:
        poly.use_smooth = True
    return mesh, b.groups, shoulder, elbow


BONES = {
    # name: (head, tail, parent)
    "body": ((-0.05, 0, 0), (0.15, 0, 0), None),
    "head": ((0.18, 0, 0.05), (0.36, 0, 0.12), "body"),
    "tail": ((-0.20, 0, 0.0), (-0.50, 0, -0.04), "body"),
}


def build_armature(name, shoulder, elbow, span):
    arm_data = bpy.data.armatures.new(f"{name}_rig")
    arm = bpy.data.objects.new(f"{name}_rig", arm_data)
    return arm, arm_data


def define_bones(arm, shoulder, elbow, span, collection):
    collection.objects.link(arm)
    bones = dict(BONES)
    for side, suffix in ((1, "L"), (-1, "R")):
        s = (shoulder.x, side * shoulder.y, shoulder.z)
        e = (shoulder.x, side * (shoulder.y + elbow), shoulder.z + 0.01)
        t = (shoulder.x - 0.12, side * (shoulder.y + 0.58 * span), shoulder.z + 0.03)
        bones[f"wing.{suffix}"] = (s, e, "body")
        bones[f"wingtip.{suffix}"] = (e, t, f"wing.{suffix}")
    return bones


def edit_bones(arm, bones):
    data = arm.data
    # Edit bones need edit mode; use a temporary override on this object.
    with bpy.context.temp_override(active_object=arm, object=arm, selected_objects=[arm]):
        bpy.ops.object.mode_set(mode="EDIT")
        for bname, (h, t, parent) in bones.items():
            eb = data.edit_bones.new(bname)
            eb.head, eb.tail = Vector(h), Vector(t)
            eb.roll = 0.0
        for bname, (_, _, parent) in bones.items():
            if parent:
                data.edit_bones[bname].parent = data.edit_bones[parent]
                data.edit_bones[bname].use_connect = False
        bpy.ops.object.mode_set(mode="OBJECT")


def key_pose(arm, frame, poses):
    """poses: {bone: dict(rot=(x,y,z) degrees, loc=(x,y,z))}"""
    for bname, pose in poses.items():
        pb = arm.pose.bones[bname]
        pb.rotation_mode = "XYZ"
        rot = pose.get("rot", (0, 0, 0))
        pb.rotation_euler = [math.radians(a) for a in rot]
        pb.keyframe_insert("rotation_euler", frame=frame)
        if "loc" in pose:
            pb.location = pose["loc"]
            pb.keyframe_insert("location", frame=frame)


def wing_pose(shoulder_x, tip_x, sweep=0.0, tip_sweep=0.0):
    """Mirrored wing rotation. Positive x lifts the wing (both sides)."""
    return {
        "wing.L": {"rot": (shoulder_x, 0, sweep)},
        "wing.R": {"rot": (-shoulder_x, 0, sweep)},
        "wingtip.L": {"rot": (tip_x, 0, tip_sweep)},
        "wingtip.R": {"rot": (-tip_x, 0, tip_sweep)},
    }


ANIMATIONS = {
    # name: (frames, [(frame, poses)])
    "flap": (12, [
        (0, {**wing_pose(58, 18, 10, 6), "body": {"loc": (0, 0, -0.018)}, "tail": {"rot": (0, 0, 0)}}),
        (3, {**wing_pose(15, -12, 4, 0), "body": {"loc": (0, 0, 0.0)}, "tail": {"rot": (0, 0, 4)}}),
        (6, {**wing_pose(-48, -22, -4, -6), "body": {"loc": (0, 0, 0.018)}, "tail": {"rot": (0, 0, 0)}}),
        (9, {**wing_pose(-8, 26, 2, 4), "body": {"loc": (0, 0, 0.004)}, "tail": {"rot": (0, 0, -4)}}),
        (12, {**wing_pose(58, 18, 10, 6), "body": {"loc": (0, 0, -0.018)}, "tail": {"rot": (0, 0, 0)}}),
    ]),
    "glide": (48, [
        (0, {**wing_pose(10, -4), "head": {"rot": (0, 0, 0)}}),
        (24, {**wing_pose(16, 2), "head": {"rot": (0, 0, -3)}}),
        (48, {**wing_pose(10, -4), "head": {"rot": (0, 0, 0)}}),
    ]),
    "boost": (8, [
        (0, {**wing_pose(14, -6, 34, 18), "tail": {"rot": (0, 0, 0)}}),
        (4, {**wing_pose(4, -12, 30, 14), "tail": {"rot": (0, 0, 3)}}),
        (8, {**wing_pose(14, -6, 34, 18), "tail": {"rot": (0, 0, 0)}}),
    ]),
    "hit": (10, [
        (0, {**wing_pose(0, 0), "body": {"rot": (0, 0, 0)}, "head": {"rot": (0, 0, 0)}}),
        (2, {**wing_pose(70, 40), "body": {"rot": (28, 0, 0)}, "head": {"rot": (0, 18, 0)}}),
        (5, {**wing_pose(-30, -40), "body": {"rot": (-22, 0, 0)}, "head": {"rot": (0, -14, 0)}}),
        (10, {**wing_pose(0, 0), "body": {"rot": (0, 0, 0)}, "head": {"rot": (0, 0, 0)}}),
    ]),
}


def build_actions(arm, name):
    arm.animation_data_create()
    for track in list(arm.animation_data.nla_tracks):
        arm.animation_data.nla_tracks.remove(track)
    for anim, (length, keys) in ANIMATIONS.items():
        action_name = f"{name}_{anim}"
        old = bpy.data.actions.get(action_name)
        if old:
            bpy.data.actions.remove(old)
        action = bpy.data.actions.new(action_name)
        arm.animation_data.action = action
        for pb in arm.pose.bones:
            pb.rotation_mode = "XYZ"
            pb.rotation_euler = (0, 0, 0)
            pb.location = (0, 0, 0)
        for frame, poses in keys:
            key_pose(arm, frame, poses)
        track = arm.animation_data.nla_tracks.new()
        track.name = anim
        track.strips.new(anim, 0, action)
        track.mute = True
        arm.animation_data.action = None
    for pb in arm.pose.bones:
        pb.rotation_euler = (0, 0, 0)
        pb.location = (0, 0, 0)


def build(species, out_dir):
    spec = SPECIES[species]
    name = f"bird_{species}"
    scene, coll = sg.fresh_collection(name)
    mesh, groups, shoulder, elbow = build_mesh(spec, name)
    obj = bpy.data.objects.new(name, mesh)
    coll.objects.link(obj)
    arm, _ = build_armature(name, shoulder, elbow, spec["span"])
    bones = define_bones(arm, shoulder, elbow, spec["span"], coll)
    bpy.context.view_layer.objects.active = arm
    edit_bones(arm, bones)
    for g in groups:
        obj.vertex_groups.new(name=g)
    # The bmesh deform layer indices line up with the group order above.
    obj.parent = arm
    mod = obj.modifiers.new("rig", "ARMATURE")
    mod.object = arm
    build_actions(arm, name)
    os.makedirs(out_dir, exist_ok=True)
    path = os.path.abspath(os.path.join(out_dir, f"{name}.glb"))
    sg.export_glb([arm, obj], path, animations=True)
    tris = sum(len(p.vertices) - 2 for p in mesh.polygons)
    return dict(
        species=species, file=path, bytes=os.path.getsize(path), tris=tris,
        verts=len(mesh.vertices), materials=len(mesh.materials),
        bones=len(arm.data.bones), animations=list(ANIMATIONS),
    )


def _args():
    if "ARGS" in globals():
        return list(globals()["ARGS"])
    if "--" in sys.argv:
        return sys.argv[sys.argv.index("--") + 1:]
    return []


args = _args()
species_arg = args[0] if args else "kingfisher"
out_arg = args[1] if len(args) > 1 else "assets/models"
if not os.path.isabs(out_arg):
    here = os.path.dirname(os.path.abspath(globals().get("__file__", "tool/blender/x.py")))
    out_arg = os.path.normpath(os.path.join(here, "..", "..", out_arg))
targets = list(SPECIES) if species_arg == "all" else [species_arg]
result = {"built": [build(s, out_arg) for s in targets]}
print(result)
