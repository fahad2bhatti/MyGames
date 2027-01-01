# The driver's gloved hands, the same model in every cockpit: assets/cockpits/hands.glb; scripts/cockpit.gd colours them and lays them on the wheel.
#   blender -b --factory-startup -P models/hands.py [-- preview <folder>]
# Built for the left hand round a rim that stands upright in the origin: x away from the hub, y to the driver, z along the rim to the thumb.
# Hand_L, Hand_R: closed fists. Point_L, Point_R: the same with the forefinger stretched out, for buttons. Arm_L, Arm_R: fore-arms from the wrist (WRIST in cockpit.gd) along their own y, which the game points at the elbow.
import math
import os
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import hypercars as H  # noqa: E402
from cabins import squircle  # noqa: E402
from cockpits import shade, smooth  # noqa: E402
from hypercars import PI, loft, mat  # noqa: E402

Z = Vector((0, 0, 1))
WRIST = Vector((.046, .112, -.030))


def tube(bm, pts, radii, seg=14, flat=1.0):  # through points, with a round end
    pts = [Vector(p) for p in pts]
    t = (pts[-1] - pts[-2]).normalized()
    pts += [pts[-1] + t * radii[-1] * .60, pts[-1] + t * radii[-1] * .92]
    radii = [*radii, radii[-1] * .78, radii[-1] * .30]
    rings, u = [], None
    for i, (p, r) in enumerate(zip(pts, radii)):
        t = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized()
        u = (Z.cross(t) if u is None else u - t * u.dot(t)).normalized()
        v = t.cross(u)
        rings.append([p + u * math.cos(2 * PI * k / seg) * r * flat + v * math.sin(2 * PI * k / seg) * r for k in range(seg)])
    loft(bm, rings)


def hand(point=False):
    det = {k: bmesh.new() for k in ("glove", "accent")}
    # the back of the hand: from the wrist to the knuckles; x, y, thickness, width, height of the middle
    spine = [(.046, .128, .022, .030, -.036), (.046, .118, .036, .048, -.032), (.047, .100, .038, .058, -.025), (.050, .076, .037, .072, -.015), (.050, .052, .034, .083, -.005), (.045, .030, .030, .086, .000), (.037, .012, .025, .083, .002), (.034, .003, .018, .076, .002)]
    rings = []
    for i, (x, y, t, w, z) in enumerate(spine):
        a, b = spine[max(i - 1, 0)], spine[min(i + 1, len(spine) - 1)]
        d = Vector((b[0] - a[0], b[1] - a[1], 0)).normalized()
        n = Z.cross(d)
        rings.append([Vector((x, y, z)) + n * p * t / 2 + Z * q * w / 2 for p, q in squircle(1, 1, 2.8, 24)])
    loft(det["glove"], rings)
    # four fingers round the rim: angle from outwards over the far side, and how far from its middle
    curl = [(-24, .036), (2, .0335), (30, .0310), (62, .0300), (95, .0285), (128, .0275), (158, .0265), (184, .0260)]
    for z, r, end in ((.031, .0104, 8), (.0105, .0109, 8), (-.0105, .0104, 8), (-.0300, .0092, 7)):
        pts, radii = [], []
        for i, (a, q) in enumerate(curl[:end]):
            a = math.radians(a)
            pts.append((q * math.cos(a), -q * math.sin(a), z * (1 - .10 * i / 7) - .0010 * i))
            radii.append(r * (1.06 if i in (1, 4) else .96) * (1 - .014 * i))
        if point and z > .03:  # the forefinger, away from the driver
            tube(det["glove"], [(.043, .030, z), (.043, .008, z + .002), (.042, -.018, z + .002), (.041, -.040, z), (.040, -.054, z - .002)], [.0112, .0108, .0106, .0098, .0092])
            continue
        tube(det["glove"], pts, radii)
        for a, q, k in ((-6, .0400, 1.0), (30, .0375, .8)):  # pads over the knuckles
            a = math.radians(a)
            c, o, t = Vector((q * math.cos(a), -q * math.sin(a), z - .001)), Vector((math.cos(a), -math.sin(a), 0)), Vector((math.sin(a), math.cos(a), 0))
            loft(det["accent"], [[c + t * p * .0105 * k * s + Z * s * w * .0072 + o * h for p, w in squircle(1, 1, 3.2, 14)] for s, h in ((1.12, -.004), (1.0, .0030), (.66, .0050))])
    # the thumb lies along the rim
    tube(det["glove"], [(.046, .100, -.026), (.038, .088, -.012), (.029, .073, .006), (.016, .056, .026), (.003, .043, .042), (-.007, .034, .056), (-.014, .028, .070), (-.017, .025, .079)], [.0165, .0195, .0195, .0172, .0144, .0130, .0118, .0104], 16)
    t = Vector((-.40, -.38, .83)).normalized()  # its pad
    o = Vector((-.05, 1, .2))
    o = (o - t * o.dot(t)).normalized()
    c = Vector((-.007, .034, .056)) + o * .0125
    s = o.cross(t)
    loft(det["accent"], [[c + t * p * .0130 * k + s * w * .0075 * k + o * h for p, w in squircle(1, 1, 3, 14)] for k, h in ((1.15, -.006), (1.0, .0030), (.62, .0046))])
    return det


def arm():  # the cuff of the glove goes with it: the wrist bends in there
    bm, cuff, strap = bmesh.new(), bmesh.new(), bmesh.new()
    ring = lambda d, a, b: [Vector((p * a, d, q * b)) for p, q in squircle(1, 1, 2.4, 24)]
    loft(cuff, [ring(*r) for r in ((-.022, .0170, .0230), (-.016, .0225, .0285), (-.004, .0245, .0305), (.020, .0275, .0325), (.046, .0320, .0360), (.050, .0325, .0365), (.050, .0290, .0330), (.030, .0250, .0290))], cap=False)
    loft(strap, [ring(*r) for r in ((.004, .0245, .0300), (.005, .0275, .0335), (.019, .0290, .0342), (.020, .0260, .0310))], cap=False)
    rings = []
    for k in range(15):
        d = k * .024 + .012
        r = .0265 + .020 * smooth(.02, .26, d) + (.0016 if k % 3 == 1 else -.0010 if k % 3 == 2 else 0)  # folds
        rings.append([Vector((math.cos(a) * r * .92, d, math.sin(a) * r)) for a in (2 * PI * j / 18 for j in range(18))])
    loft(bm, rings)
    return dict(sleeve=bm, palm=cuff, accent=strap)


def emit(name, det, M, flip):
    bm = bmesh.new()
    keys = [k for k in det if det[k].faces]
    for i, k in enumerate(keys):
        me = bpy.data.meshes.new("t")
        det[k].to_mesh(me)
        n = len(bm.faces)
        bm.from_mesh(me)
        bm.faces.ensure_lookup_table()
        for f in bm.faces[n:]:
            f.material_index = i
    if flip:
        bm.transform(Matrix.Scale(-1, 4, (1, 0, 0)))
    return H.obj(name, bm, *(M[k] for k in keys), smooth=50)


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    M = dict(glove=mat("Glove", (.03, .03, .032), .75), palm=mat("Glove_Palm", (.13, .125, .12), .85), accent=mat("Glove_Accent", (.6, .1, .02), .6), sleeve=mat("Sleeve", (.05, .06, .08), .95))
    for s, flip in (("L", False), ("R", True)):
        emit("Hand_" + s, hand(), M, flip)
        emit("Arm_" + s, arm(), M, flip)
        if "preview" not in sys.argv:
            emit("Point_" + s, hand(True), M, flip)
    if "preview" in sys.argv:
        return look(sys.argv[sys.argv.index("preview") + 1])
    places = {}
    for i, o in enumerate(bpy.data.objects):  # apart, so that they do not shade each other
        places[o] = o.location.copy()
        o.location = (i * 2, 0, 0)
    bpy.context.view_layer.update()
    shade()
    for o, p in places.items():
        o.location = p
    print("HANDS tris", {o.name: sum(len(p.vertices) - 2 for p in o.data.polygons) for o in bpy.data.objects if o.type == "MESH"})
    bpy.ops.export_scene.gltf(filepath=os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "cockpits", "hands.glb"), export_format="GLB", export_vertex_color="ACTIVE", export_all_vertex_colors=False)


def look(out):  # both hands on a rim, as the driver sees them and from two other sides
    sc = bpy.context.scene
    r = .172
    rim = bmesh.new()
    loft(rim, [[Vector(((r + .015 * math.cos(b)) * math.cos(a), .018 * math.sin(b), (r + .015 * math.cos(b)) * math.sin(a))) for b in (2 * PI * k / 10 for k in range(10))] for a in (2 * PI * k / 48 for k in range(49))], cap=False)
    H.obj("rim", rim, mat("rim", (.15, .05, .02), .6))
    for s, x in (("L", 1), ("R", -1)):
        bpy.data.objects["Hand_" + s].location = (x * r, 0, 0)
        a = bpy.data.objects["Arm_" + s]
        w = Vector((x * (r + WRIST.x), WRIST.y, WRIST.z))
        a.location = w
        a.rotation_mode = "QUATERNION"
        a.rotation_quaternion = Vector((0, 1, 0)).rotation_difference(Vector((x * .205, .33, -.20)) - w)
    sc.world = bpy.data.worlds.new("w")
    sc.world.use_nodes = True
    next(n for n in sc.world.node_tree.nodes if n.type == "BACKGROUND").inputs["Color"].default_value = (.6, .62, .66, 1)
    sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
    sun.data.energy, sun.rotation_euler = 3, (.7, .3, 2.6)
    sc.collection.objects.link(sun)
    cam = bpy.data.objects.new("c", bpy.data.cameras.new("c"))
    sc.collection.objects.link(cam)
    sc.camera = cam
    sc.render.engine, sc.cycles.samples, sc.cycles.device = "CYCLES", 4, "CPU"
    sc.view_settings.view_transform = "Standard"
    sc.render.resolution_x, sc.render.resolution_y = 900, 560
    for name, at, to, fov in (("driver", (0, .46, .17), (0, 0, -.02), 55), ("left", (.05, .30, .16), (.19, .02, 0), 40), ("side", (.60, .10, .10), (.19, .03, 0), 28), ("far", (.10, -.36, .10), (.19, 0, 0), 40)):
        cam.location, cam.data.angle = at, math.radians(fov)
        cam.rotation_euler = (Vector(to) - Vector(at)).to_track_quat("-Z", "Y").to_euler()
        sc.render.filepath = os.path.join(out, "hand_%s.png" % name)
        bpy.ops.render.render(write_still=True)


main()
