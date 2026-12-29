# The inside of the cars, for the INSIDE camera (scripts/cockpit.gd). Every car has its own; the car's model itself is only measured here.
#   blender -b --factory-startup -P models/cockpits.py [-- shaheen ...] [preview <folder>]
# Writes assets/cockpits/<name>.glb. Blender front = -Y (Godot +Z), right-hand drive: the driver sits at x < 0.
# What the game moves is a node of its own: SteerWheel, Pedal_Gas, Pedal_Brake, Glass_L, Glass_R, Lamp_Start; Screen_* are its displays,
# Eye is the driver's head and carries what the game has to know (a JSON text): which parts of the car are in the way, how the dials look.
# Shell is a copy of an older car's body, which is closed at belt height, with the cabin cut open. SHAHEEN is here, the others in cabins.py.
import json
import math
import os
import sys

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import hypercars as H  # noqa: E402
from hypercars import PI, TOP, Skin, bar, box, lathe, lettering, loft, mat, obj, plate  # noqa: E402
from desert_cars import part  # noqa: E402

X = Vector((1, 0, 0))
HERE = os.path.dirname(os.path.abspath(__file__))
GLASS_IN = .012  # m the side windows sit inside the outer skin
STD = Vector((-.36, .22, .955))  # the driver's eye in SHAHEEN: the other cars are moved so that theirs is here too, then moved back
HIDE = ["Body_Cabin", "Liner", "Window", "Interior", "Trim"]  # parts of the car's model that are in the way of its cockpit: names begin so; Name$ is just that one


def glow(name, color, strength):
    m = mat(name, color, .4)
    b = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    b.inputs["Emission Color"].default_value, b.inputs["Emission Strength"].default_value = (*color, 1), strength
    return m


def materials(name, accent, S):
    leather, soft, roof = (S.get(k, v) for k, v in (("leather", (.17, .150, .132)), ("soft", (.10, .088, .078)), ("roof_cloth", (.24, .215, .19))))
    M = dict(soft=mat("Cockpit_Soft", soft, .95), roof=mat("Cockpit_Roof", roof, .95), leather=mat("Cockpit_Leather", leather, .62), carbon=mat("Mat_ExposedCarbon", (.016, .017, .02), .42),
             accent=mat("Cockpit_Accent", accent, .6), alu=mat("Cockpit_Alu", (.55, .56, .59), .34, .85), gloss=mat("Cockpit_Black", (.012, .011, .010), .35), trim=mat("Mat_TrimDark", (.01, .01, .011), .5), dark=mat("Cockpit_Dark", (.004, .004, .005), .95),
             red=mat("Cockpit_Red", (.55, .012, .01), .35), glow=glow("Cockpit_Glow", S.get("glow", accent), 1.6), sign=glow("Cockpit_Sign", (.75, .78, .8), .7), lamp=glow("Cockpit_Lamp", (.9, .03, .02), 2.0),
             glass=mat("Cockpit_Glass", (.02, .03, .04), .05), screen=mat("Cockpit_Screen", (.004, .005, .007), .2), mirror=mat("Cockpit_Mirror", (.42, .46, .50), .08, 1.0),
             ivory=mat("Cockpit_Ivory", (.70, .67, .60), .3), band=mat("Cockpit_Band", *S.get("band", ((.016, .017, .02), .42))), seat=mat("Cockpit_Seat", S.get("seat", leather), .75), seat2=mat("Cockpit_Seat2", S.get("seat2", soft), .85))
    H.texture(M["carbon"], name + "_weave", H.weave() * 1.7)
    if S.get("perf", True):  # leather with small holes, two to a centimetre
        y, x = np.mgrid[0:32, 0:32] % 16 - 7.5
        y2 = (np.mgrid[0:32, 0:32][0] // 16) * 8
        x = (np.mgrid[0:32, 0:32][1] + y2) % 16 - 7.5
        k = np.where(np.hypot(x, y) < 3.4, .25, 1.0)
        lin = np.dstack([k * c for c in S.get("seat", leather)])
        H.texture(M["seat"], name + "_seat", np.where(lin < .0031308, lin * 12.92, 1.055 * lin ** (1 / 2.4) - .055))
    if "wood" in S:
        H.texture(M["band"], name + "_wood", grain(*S["wood"]))
    next(n for n in M["glass"].node_tree.nodes if n.type == "BSDF_PRINCIPLED").inputs["Alpha"].default_value = .16
    M["glass"].surface_render_method = "BLENDED"
    return M


def grain(light, dark):  # wood: 64 x 256, it repeats
    v, u = np.mgrid[0:64, 0:256] / np.array([64, 256]).reshape(2, 1, 1) * 2 * PI
    k = .5 + .5 * np.sin(5 * v + 1.5 * np.sin(u + v) + .7 * np.sin(3 * u + 1) + .4 * np.sin(2 * v - 2 * u))
    k = k ** 1.5 * .8 + .2 * np.random.default_rng(3).random((64, 1))
    lin = np.dstack([k * a + (1 - k) * b for a, b in zip(light, dark)])
    return np.where(lin < .0031308, lin * 12.92, 1.055 * lin ** (1 / 2.4) - .055)


# ---------------- tools ----------------
def strip(bm, rings, closed=False):  # an open sheet through lines of points
    loft(bm, rings, cap=False, closed=closed)


def dense(pts, step):  # points added so that the baked shade has corners to sit on
    out = [Vector(pts[0])]
    for a, b in zip(pts, pts[1:]):
        a, b = Vector(a), Vector(b)
        n = max(1, math.ceil((b - a).length / step))
        out += [a.lerp(b, k / n) for k in range(1, n + 1)]
    return out


def hexagon(c, u, v, r, wide=1.0):  # flat top and bottom
    return [c + u * math.cos(PI * k / 3) * r * wide + v * math.sin(PI * k / 3) * r for k in range(6)]


def vent(det, c, n, r, wide=1.0):  # a hexagonal air outlet
    c, n = Vector(c), Vector(n).normalized()
    u = Vector((1, 0, 0))
    v = n.cross(u).normalized()
    ring = lambda k, d: [p + n * d for p in hexagon(c, u, v, r * k, wide)]
    loft(det["alu"], [ring(1.0, -.004), ring(1.0, .007), ring(.86, .008), ring(.82, .001)], cap=False)
    loft(det["dark"], [ring(.84, .001), ring(.66, -.030)])
    for k in (-1, 0, 1):
        w = r * wide * (.76 if k == 0 else .56)
        a = c + v * k * r * .40 - n * .006
        bar(det["gloss"], a - u * w, a + u * w, .012, .003)
    lathe(det["accent"], c + n * .002, n, [(-.01, .007), (.004, .006), (.004, 0)], 0, 6)


def screen(name, c, look, w, h, M):  # a flat display that faces `look`; the game draws on it (UV 0..1, its own +z to the driver)
    bm = bmesh.new()
    vs = [bm.verts.new(p) for p in ((-w / 2, 0, -h / 2), (w / 2, 0, -h / 2), (w / 2, 0, h / 2), (-w / 2, 0, h / 2))]
    f = bm.faces.new(vs)
    lay = bm.loops.layers.uv.new("UVMap")
    for l, uv in zip(f.loops, ((0, 0), (1, 0), (1, 1), (0, 1))):
        l[lay].uv = uv
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    me.materials.append(M["screen"])
    o = bpy.data.objects.new(name, me)
    n = Vector(look).normalized()                     # Blender's -y becomes Godot's +z
    x = Vector((0, 0, 1)).cross(n).normalized()       # to the right for who looks at it
    o.matrix_world = Matrix((x, -n, n.cross(x))).transposed().to_4x4()
    o.location = c
    bpy.context.scene.collection.objects.link(o)


def steering_wheel(c, n, r, M, badge):  # flat and open at the bottom: the pedals are seen through it
    c, n = Vector(c), Vector(n).normalized()
    u, v = Vector((-1, 0, 0)), Vector((-1, 0, 0)).cross(n).normalized()  # right and up, for the driver
    if v.z < 0:
        v = -v
    P = lambda x, y, z=0.0: c + u * x + v * y + n * z
    det = {k: bmesh.new() for k in ("soft", "leather", "carbon", "accent", "alu", "gloss", "red", "sign")}

    def rim(a):  # a = 0 at the top, clockwise
        d = abs((a - PI + PI) % (2 * PI) - PI)
        return r * (math.cos(.62) / math.cos(d) if d < .62 else 1.0)
    rim_at = lambda a: rim(a + PI)

    def ring(a, s=1.0):
        q, out = rim_at(a), Vector((math.sin(a), math.cos(a)))
        grip = max(0.0, 1 - abs(abs((a + PI) % (2 * PI) - PI) - 1.35) / .55)  # thicker where the hands are
        w, d = (.0135 + .003 * grip) * s, (.0165 + .002 * grip) * s
        return [P(*(out * (q + w * math.cos(b))), d * math.sin(b)) for b in (2 * PI * k / 10 for k in range(10))]
    for a0, a1, k in ((-.05, .05, "accent"), (.05, .85, "soft"), (.85, 1.95, "leather"), (1.95, 2 * PI - 1.95, "soft"), (2 * PI - 1.95, 2 * PI - .85, "leather"), (2 * PI - .85, 2 * PI - .05, "soft")):
        m = max(2, round((a1 - a0) / .10))
        loft(det[k], [ring(a0 + (a1 - a0) * j / m, 1.03 if k == "leather" else 1.0) for j in range(m + 1)], cap=k == "leather")
    for s in (-1, 1):  # spokes: carbon with a bright edge, a hole in the lower ones
        plate(det["carbon"], [P(s * x, y, -.004) for x, y in ((.040, .030), (.110, .022), (r - .008, .034), (r - .004, -.020), (.105, -.022), (.048, -.032))], n, .012)
        plate(det["alu"], [P(s * x, y, .003) for x, y in ((.056, .021), (.112, .014), (r - .022, .022), (r - .022, .017), (.112, .009), (.056, .015))], n, .004)
        for j, (x, y, k) in enumerate(((.078, -.004, "gloss"), (.100, -.004, "gloss"), (.122, -.003, "accent" if s > 0 else "gloss"))):  # thumb buttons
            lathe(det["alu"], P(s * x, y, .002), n, [(0, .0082), (.004, .0082), (.004, .0066)], 0, 12)
            lathe(det[k], P(s * x, y, .002), n, [(.004, .0066), (.007, .006), (.007, 0)], 0, 12)
    hub = lambda k, z: [P(x * k, y * k, z) for x, y in ((-.042, .032), (.042, .032), (.054, 0), (.030, -.036), (-.030, -.036), (-.054, 0))]
    loft(det["leather"], [hub(.94, -.030), hub(1.0, -.006), hub(1.0, .010), hub(.90, .018), hub(.60, .021)])
    lathe(det["gloss"], P(0, 0, -.030), n, [(-.045, .030), (0, .036)], 0, 14)
    loft(det["alu"], [[p + n * z for p in hexagon(P(0, .002), u, v, q)] for q, z in ((.0175, .020), (.0175, .0235), (.0140, .0235), (.0135, .021))], cap=False)
    lettering(det["accent"], badge, .0215, lambda x, y: P(x, y + .002, .0225))
    lathe(det["red"], P(.074, -.028, .002), n, [(0, .009), (.007, .008), (.007, 0)], 0, 12)  # drive mode
    lathe(det["alu"], P(-.074, -.028, .002), n, [(0, .009), (.006, .008), (.006, 0)], 0, 12)
    part("SteerWheel", c, M, n, **{k: b for k, b in det.items() if b.faces})


def pedals(M, x_brake, x_gas, y, floor):
    """Gas: stands on the floor and leans forward; brake: hangs from above. The game turns both round their own x."""
    def pad(bm, dots, c, w, h, lean):  # a drilled plate, seen from the driver
        n = Vector((0, math.cos(lean), math.sin(lean)))
        u, v = Vector((1, 0, 0)), Vector((0, -math.sin(lean), math.cos(lean)))
        plate(bm, [c + u * a * w / 2 + v * b * h / 2 for a, b in ((-1, -.86), (-.8, -1), (.8, -1), (1, -.86), (1, .86), (.8, 1), (-.8, 1), (-1, .86))], n, .008)
        for i in range(round(h / .026)):
            for j in (-1, 0, 1) if w > .055 else (-.55, .55):
                p = c + u * j * w * .29 + v * (i * .026 - (round(h / .026) - 1) * .013)
                lathe(dots, p + n * .0035, n, [(0, .0068), (.0025, .006), (.0025, 0)], 0, 8)
    alu, dots, arm = bmesh.new(), bmesh.new(), bmesh.new()
    hinge = Vector((x_gas, y + .035, floor + .012))
    pad(alu, dots, Vector((x_gas, y - .010, floor + .105)), .056, .180, .48)
    box(arm, hinge, (.062, .035, .022))
    part("Pedal_Gas", hinge, M, alu=alu, gloss=dots, dark=arm)
    alu, dots, arm = bmesh.new(), bmesh.new(), bmesh.new()
    hinge = Vector((x_brake, y - .100, floor + .330))
    c = Vector((x_brake, y + .005, floor + .125))
    pad(alu, dots, c, .088, .074, .34)
    bar(arm, c - Vector((0, .010, 0)), c + Vector((0, -.060, .090)), .020, .012)
    bar(arm, c + Vector((0, -.060, .090)), hinge, .020, .012)
    part("Pedal_Brake", hinge, M, alu=alu, gloss=dots, dark=arm)


def islands(bm):  # the separate pieces of a mesh, as lists of faces
    seen = set()
    for f0 in bm.faces:
        if f0 in seen:
            continue
        todo, isle = [f0], []
        seen.add(f0)
        while todo:
            f = todo.pop()
            isle.append(f)
            for e in f.verts:
                for g in e.link_faces:
                    if g not in seen:
                        seen.add(g)
                        todo.append(g)
        yield isle


def middle(faces):
    P = {v.co.copy().freeze() for f in faces for v in f.verts}
    return sum(P, Vector()) / len(P)


def outer_trim(car, M):  # the car's dark trim as the driver sees it, without the wiper that stands in the view
    b = bmesh.new()
    b.from_mesh(car["Trim"].data)
    drop = []
    for isle in islands(b):
        c = middle(isle)
        if c.y > .75 or c.z < .45 or (abs(c.x) < .12 and c.z > .74 and c.y > -1.1):
            drop += isle
    bmesh.ops.delete(b, geom=drop, context="FACES")
    obj("In_Trim", b, M["trim"])


def side_glass(car, M):  # the car's own side windows, as panes that slide down into the door
    b = bmesh.new()
    b.from_mesh(car["Window"].data)
    panes = {}
    for isle in islands(b):
        x, y, _ = middle(isle)
        if abs(x) > .45 and -.9 < y < .8:  # not the glass of the lamps, nor the rear doors'
            panes.setdefault("R" if x < 0 else "L", []).extend(isle)
    for key, faces in panes.items():
        s = -1 if key == "R" else 1
        pane = bmesh.new()
        new = {v: pane.verts.new(v.co - Vector((s * GLASS_IN, 0, 0))) for v in {v for f in faces for v in f.verts}}
        for f in faces:
            pane.faces.new([new[v] for v in f.verts])
        P = [v.co for v in pane.verts]
        z0, z1 = min(p.z for p in P), max(p.z for p in P)
        mid = lambda lo: sum((p for p in P if (p.z < z0 + .05) == lo and (lo or p.z > z1 - .05)), Vector()) / max(1, sum((p.z < z0 + .05) == lo and (lo or p.z > z1 - .05) for p in P))
        lean = mid(False) - mid(True)
        part("Glass_" + key, mid(True), M, Vector((lean.x, 0, lean.z)), glass=pane)


def windscreen(src, M, eye, wide=1.0, start=4, end=100):
    """The front of the car's own glass: the game draws the rain on it. Wiper_R and Wiper_L swing in a plane before it; its UV are metres on
    that plane as the driver's eye sees them (to the driver's left, up the glass), so that what is wiped is what the blades went over."""
    b = bmesh.new()
    b.from_mesh(src.data)
    bmesh.ops.triangulate(b, faces=b.faces)
    b.normal_update()
    bmesh.ops.delete(b, geom=[f for f in b.faces if (c := f.calc_center_median()) and (not -1.35 < c.y < .10 or abs(f.normal.x) > .66 or abs(f.normal.y) < .12)], context="FACES")
    for _ in range(3):
        bmesh.ops.subdivide_edges(b, edges=[e for e in b.edges if e.calc_length() > .15], cuts=1)
        bmesh.ops.triangulate(b, faces=b.faces)
    mid = [v.co for v in b.verts if abs(v.co.x) < .45]
    z0 = min(p.z for p in mid)
    lean, y0 = np.polyfit([p.z - z0 for p in mid], [p.y for p in mid], 1)  # the plane that fits its middle
    up, out = Vector((0, lean, 1)).normalized(), Vector((0, -1, lean)).normalized()
    base = Vector((0, y0, z0)) + out * .015

    def seen(p):
        d = p - eye
        q = eye + d * ((base - eye).dot(out) / d.dot(out)) - base
        return q.x, q.dot(up)
    lay = b.loops.layers.uv.active or b.loops.layers.uv.new("UVMap")
    for f in b.faces:
        for l in f.loops:
            u, v = seen(l.vert.co)
            l[lay].uv = (u, 1 - v)  # glTF turns v round
        f.material_index = 0
    low = [abs(v.co.x) for v in b.verts if seen(v.co)[1] < .10]
    half, high = max(low), max(seen(v.co)[1] for v in b.verts if abs(v.co.x) < .3)
    me = bpy.data.meshes.new("Windscreen")
    b.to_mesh(me)
    b.free()
    me.materials.clear()
    me.materials.append(M["glass"])
    o = bpy.data.objects.new("Glass_Front", me)
    bpy.context.scene.collection.objects.link(o)
    wipe = []
    for name, u in (("Wiper_R", -.66 * half), ("Wiper_L", .10 * half)):
        L = min(.88 * high, .80 * half) * wide
        at = base + X * u + up * .012
        P = lambda a, b, h=0.0: at + X * a + up * b + out * h
        blade, arm = bmesh.new(), bmesh.new()
        lathe(arm, at, out, [(-.012, .016), (.012, .014), (.016, .008), (.016, 0)], 0, 12)
        bar(arm, P(0, 0, .010), P(L * .62, 0, .012), .013, .007)
        bar(blade, P(L * .14, 0, .004), P(L, 0, .004), .010, .012)
        part(name, at, M, out, gloss=arm, dark=blade)
        wipe.append([round(u, 4), .012, round(L, 4)])
    print("  windscreen half %.2f high %.2f lean %.2f" % (half, high, lean), wipe)
    return dict(wipe=wipe, arc=[math.radians(start), math.radians(end - start)], up=[0, up.z, -up.y])


def lining(cabin, sill, M):  # the hollow of the cabin above the doors, covered with cloth
    b = bmesh.new()
    b.from_mesh(cabin.data)
    bmesh.ops.triangulate(b, faces=b.faces)
    for _ in range(2):
        long = [e for e in b.edges if e.calc_length() > .11]
        bmesh.ops.subdivide_edges(b, edges=long, cuts=1)
        bmesh.ops.triangulate(b, faces=b.faces)
    bmesh.ops.delete(b, geom=[f for f in b.faces if max(v.co.z for v in f.verts) < sill(f.calc_center_median().y) - .012], context="FACES")
    for v in b.verts:  # no teeth hang down over the door
        v.co.z = max(v.co.z, sill(v.co.y) - .02)
    mid = Vector((0, .1, .85))
    for v in b.verts:
        v.co += (mid - v.co).normalized() * .004
    obj("Lining", b, M["roof"])


def slim(eye, k=.40):
    """The pillar beside the windscreen, as the car's outside shapes it, hides half the road from so near. It keeps its form, but as the
    driver sees it, it is drawn in to k of its width, towards the windscreen: cloth, trim and pane together. The door's edge and the post behind the door stay."""
    bpy.context.view_layer.update()
    cloth = bpy.data.objects["Lining"].data
    b = bmesh.new()  # small faces, so that it bends without folds
    b.from_mesh(cloth)
    for _ in range(2):
        bmesh.ops.subdivide_edges(b, edges=[e for e in b.edges if e.calc_length() > .05 and max(v.co.y for v in e.verts) < .15], cuts=1)
        bmesh.ops.triangulate(b, faces=b.faces)
    b.to_mesh(cloth)
    b.free()
    tree = BVHTree.FromPolygons([v.co for v in cloth.vertices], [p.vertices for p in cloth.polygons])
    ups, sides = np.radians(np.arange(-50, 50, 1.0)), np.radians(np.arange(0, 125, .5))
    even = lambda q, by=np.mean: (np.array(q)[:, 0], by(np.lib.stride_tricks.sliding_window_view(np.pad(np.array(q)[:, 1], 3, "edge"), 7), axis=1))
    seen = {}
    for s in (-1, 1):  # what he sees on each side: the windscreen, the pillar, the window
        hits = [[tree.ray_cast(eye, Vector((s * math.sin(a) * math.cos(u), -math.cos(a) * math.cos(u), math.sin(u))))[0] for a in sides] for u in ups]
        shut = np.array([[h is not None and (h.x * s > .30 or a > 1.2) for h, a in zip(row, sides)] for row in hits])
        window, foot = np.zeros_like(shut), []
        for i, a in enumerate(sides):  # from the roof down to the cloth on the door's edge: what is open below that is the door
            top = next((j for j in range(len(ups) - 1, 0, -1) if not shut[j, i]), 0)
            low = next((j for j in range(top, -1, -1) if shut[j, i]), None)
            if low is not None:
                window[low + 1:top + 1, i] = True
                foot.append((a, ups[low + 1]))
        near, far, dist, rear = [], [], [], []
        for i, u in enumerate(ups):
            j = int(np.argmax(shut[i]))
            w = j + int(np.argmax(window[i][j:]))
            if j > 8 and w > j and sides[w] < 1.9:
                near.append((u, sides[j]))
                far.append((u, sides[w]))
                dist.append((u, (hits[i][j] - eye).length))
                rear.append((u, sides[w + int(np.argmax(shut[i][w:]))] if shut[i][w:].any() else 2.2))
        assert len(near) > 5, "no pillar"
        lean = np.array(near[len(near) * 7 // 20:len(near) * 3 // 4 + 1])  # a straight line up its middle: not round the windscreen's corners
        near = np.poly1d(np.polyfit(lean[:, 0], lean[:, 1], 1))
        lo, hi = far[0][0], far[-1][0]
        foot = [q for q in foot if q[0] >= min(v for _, v in far) + .07]  # past the window's front corner
        seen[s] = (lambda u, f=near, lo=lo, hi=hi: f(min(hi, max(lo, u)))), even(far), even(dist), even(rear, np.min), even(foot, np.max)
        print("  pillar", "R" if s < 0 else "L", "up %d..%d" % (math.degrees(lo), math.degrees(hi)), "wide", [int(round(math.degrees(np.interp(u, *seen[s][1]) - seen[s][0](u)))) for u in np.radians((-5, 0, 5, 10, 15))])
    for name in ("Lining", "In_Trim", "Shell_Chrome", "Glass_L", "Glass_R"):
        o = bpy.data.objects.get(name)
        if not o:
            continue
        back, still = o.matrix_world.inverted(), set()
        if name in ("In_Trim", "Shell_Chrome"):  # only what frames the windows, not the mirrors
            b = bmesh.new()
            b.from_mesh(o.data)
            for isle in islands(b):
                own = {v for f in isle for v in f.verts}
                if any(not tree.find_nearest(v.co, .08)[0] for v in own):
                    still |= {v.index for v in own}
            b.free()
        for v in o.data.vertices:
            p = o.matrix_world @ v.co
            s, d = -1 if p.x < 0 else 1, p - eye
            near, far, dist, rear, foot = seen[s]
            a, u = math.atan2(d.x * s, -d.y), math.asin(d.z / d.length)
            a0, a1, f = near(u), np.interp(u, *far), np.interp(a, *foot)
            if a <= a0 or v.index in still:
                continue
            w = (1 - k) * (1 - smooth(a1, min(a1 + .7, max(a1 + .1, np.interp(u, *rear) - .03)), a)) * smooth(f, f + .06, u) * (1 - smooth(.8, 1.2, u))
            a, r = a + (a0 - a) * w, d.length + (np.interp(u, *dist) - d.length) * w
            v.co = back @ (eye + Vector((s * math.sin(a) * math.cos(u), -math.cos(a) * math.cos(u), math.sin(u))) * r)


def seat(det, x, z0, soft="soft", flank="leather", shell="carbon", belt="accent"):  # a bucket with bolsters, open shoulders and a harness
    spine = [(-.17, .405, .200, .020), (-.10, .385, .215, .035), (.02, .345, .225, .050), (.14, .325, .230, .060), (.24, .345, .235, .070), (.32, .42, .235, .085), (.385, .52, .235, .095),
             (.44, .62, .230, .095), (.485, .71, .220, .080), (.52, .79, .190, .050), (.545, .86, .135, .030), (.565, .93, .115, .022), (.575, .97, .100, .015)]
    rows, back = [], []
    for k, (y, z, w, side) in enumerate(spine):
        a, b = spine[max(k - 1, 0)], spine[min(k + 1, len(spine) - 1)]
        t = Vector((0, b[0] - a[0], b[1] - a[1])).normalized()
        n = Vector((0, -t.z, t.y))  # to the body
        us = [-1, -.93, -.82, -.68, -.55, -.35, -.12, .12, .35, .55, .68, .82, .93, 1]
        lift = lambda u: side * max(0.0, (abs(u) - .5) / .43) ** 1.6 if abs(u) < .94 else side * .80
        rows.append([Vector((x + u * w, y, z + z0)) + n * lift(u) for u in us])
        back.append([Vector((x + u * w * 1.03, y, z + z0)) + n * (lift(u) - .035) for u in us])
    cut = lambda R, i, j: [r[i:j] for r in R]
    strip(det[soft], cut(rows, 4, 10))
    strip(det[flank], cut(rows, 0, 5))
    strip(det[flank], cut(rows, 9, 14))
    strip(det[shell], back)
    for i in (0, -1):
        strip(det[shell], [[a[i], b[i]] for a, b in zip(rows, back)])
    strip(det[shell], [rows[0], back[0]])
    strip(det[shell], [rows[-1], back[-1]])
    for i in (4, 9):  # piping
        for a, b in zip(rows, rows[1:]):
            bar(det["accent"], a[i], b[i], .006, .006)
    for s in (-1, 1):  # harness
        q = [rows[k][6 if s < 0 else 7] + Vector((s * .035, -.006, .004)) for k in (10, 9, 8, 7, 6, 5)]
        for a, b in zip(q, q[1:]):
            strip(det[belt], [[a - Vector((.022, 0, 0)), a + Vector((.022, 0, 0))], [b - Vector((.022, 0, 0)), b + Vector((.022, 0, 0))]])


# ---------------- the cars ----------------
def shaheen(car, det, M, S):
    """SHAHEEN V12: a fighter's cockpit. Everything is a hexagon or a wedge; START sits under a red flap on the bridge between the seats."""
    D, eye = -.36, Vector((-.36, .22, .955))
    body, cabin = Skin([car["Body"]]), Skin([car["Liner_cabin"]])
    wall = lambda y, z, s: cabin.tree.ray_cast(Vector((0, y, z)), Vector((s, 0, 0)))[0]  # the cabin's inner side
    under = lambda x, y: (body.on((x, y, 2), TOP) or Vector((0, 0, 0))).z  # the car's own metal under the windscreen

    # ---- dashboard: one long wedge from door to door ----
    xs = [k * .665 / 16 for k in range(-16, 17)]
    top, face, low = [], [], []
    for x in xs:
        a = abs(x)
        front = -1.08 + .70 * x * x
        rise = .012 * smooth(.12, .30, a) - .020 * smooth(.48, .66, a)  # lower in the middle and at the doors
        ys = [front + (-.600 - front) * k / 6 for k in range(7)]
        line = [(y, max(under(x, y) + .010, .700 + (.782 + rise - .700) * (k / 6) ** .7)) for k, y in enumerate(ys)]
        top.append([(x, y, z) for y, z in line + [(-.545, .780 + rise), (-.490, .776 + rise), (-.452, .768 + rise), (-.444, .757 + rise)]])
        face.append([(x, y, z) for y, z in ((-.468, .756 + rise), (-.474, .735), (-.470, .700), (-.462, .668))])
        low.append([(x, y, z) for y, z in ((-.462, .668), (-.430, .660), (-.420, .640), (-.428, .615), (-.462, .590), (-.520, .572), (-.620, .565), (-.720, .575))])
    strip(det["soft"], top)
    strip(det["soft"], [[r[-1] for r in top], [r[0] for r in face]])
    strip(det["carbon"], face)
    strip(det["leather"], low)
    for a, b in zip(top, top[1:]):  # two seams along the crest
        for i, dz in ((-3, .0012), (-5, .0012)):
            bar(det["accent"], Vector(a[i]) + Vector((0, 0, dz)), Vector(b[i]) + Vector((0, 0, dz)), .0035, .002)
    for a, b in ((-.655, -.555), (.10, .655)):  # light line under the face
        bar(det["glow"], (a, -.4335, .6615), (b, -.4335, .6615), .004, .004)
    lettering(det["alu"], "SHAHEEN V12", .034, lambda u, v: (.375 - u, -.4655 - v * .08, .716 + v))

    # ---- instruments: a hexagonal hood with one wide display ----
    def hood(k, y0, y1, drop=0.0):
        pts = [(-.150, .645), (-.172, .715), (-.130, .796), (.130, .796), (.172, .715), (.150, .645)]
        out = []
        for i, p in enumerate(pts):
            q = Vector(pts[(i + 1) % 6])
            for j in range(4):
                a = Vector(p).lerp(q, j / 4)
                z = .720 + (a.y - .720) * k
                out.append(Vector((D + a.x * k, y0 + (y1 - y0) * smooth(.645, .79, a.y), z - drop)))
        return out
    loft(det["soft"], [hood(.90, -.70, -.70, .030), hood(.97, -.60, -.60, .006), hood(1.0, -.52, -.50), hood(1.0, -.455, -.405), hood(.985, -.450, -.398)], cap=False)
    loft(det["gloss"], [hood(.985, -.450, -.398), hood(.93, -.452, -.402), hood(.90, -.490, -.490)], cap=False)
    loft(det["accent"], [hood(1.004, -.462, -.413), hood(1.004, -.457, -.408)], cap=False)
    loft(det["dark"], [hood(.92, -.488, -.488), hood(.3, -.500, -.500)])
    screen("Screen_Cluster", (D, -.460, .717), eye - Vector((D, -.460, .717)), .264, .114, M)

    # ---- steering ----
    c, n = Vector((D, -.235, .684)), Vector((0, .925, .38)).normalized()
    steering_wheel(c, n, .168, M, "V12")
    lathe(det["gloss"], c, n, [(-.24, .050), (-.12, .046), (-.050, .038), (-.046, 0)], 0, 14)
    up = Vector((0, -.38, .925)).normalized()
    for s in (-1, 1):  # carbon paddles, fixed to the column
        P = lambda x, y, z=-.040: c + Vector((s * x, 0, 0)) + up * y + n * z
        blade, word = bmesh.new(), bmesh.new()
        plate(blade, [P(x, y) for x, y in ((.050, .012), (.095, .030), (.118, .092), (.140, .104), (.142, .030), (.128, -.040), (.100, -.052), (.060, -.014))], n, .005)
        lettering(word, "+" if s < 0 else "-", .034, lambda u, v: P(.126, .070, -.0365) + Vector((-u, 0, 0)) + up * v)
        part("Paddle_Up" if s < 0 else "Paddle_Down", P(.050, 0), M, up, carbon=blade, sign=word)
        bar(det["gloss"], P(.02, 0, -.046), P(.075, .005, -.043), .018, .010)
        bar(det["gloss"], P(.03, -.012, -.085), P(.165, .010 * s, -.070), .013, .010)  # stalks
        lathe(det["alu"], P(.165, .010 * s, -.070), (s, 0, 0), [(-.022, .0085), (0, .0085), (.002, 0)], 0, 10)

    # ---- air and the middle screen ----
    look = Vector((-.10, 1, .22))
    for x, r in ((-.603, .036), (-.146, .031), (.146, .031), (.603, .036)):
        vent(det, (x, -.462, .717), (0, 1, .10), r, 1.0)
    C = Vector((0, -.442, .714))
    nn = look.normalized()
    ux, uz = nn.cross(Vector((0, 0, 1))).normalized(), None
    uz = ux.cross(nn) if ux.cross(nn).z > 0 else -ux.cross(nn)
    rim = lambda w, h, d: [C + ux * a * w + uz * b * h + nn * d for a, b in ((-.88, -1), (.88, -1), (1, -.72), (1, .72), (.88, 1), (-.88, 1), (-1, .72), (-1, -.72))]
    loft(det["gloss"], [rim(.106, .064, -.045), rim(.106, .064, .002), rim(.102, .060, .006), rim(.095, .053, .005), rim(.094, .052, .001)])
    screen("Screen_Centre", C + nn * .0025, nn, .180, .098, M)

    # ---- the bridge between the seats ----
    path = [(-.470, .662, .108), (-.420, .659, .108), (-.340, .650, .106), (-.260, .642, .104), (-.180, .636, .102), (-.080, .631, .099), (.040, .629, .096), (.110, .627, .094), (.200, .606, .092), (.320, .590, .090), (.640, .590, .090)]
    Y, Z, W = ([p[i] for p in path] for i in range(3))
    zf, wf = H.spline(Y, Z), H.spline(Y, W)
    ys = [Y[0] + (Y[-1] - Y[0]) * k / 30 for k in range(31)]
    across = (-.86, -.5, 0, .5, .86)
    strip(det["carbon"], [[(u * wf(y), y, zf(y)) for u in across] for y in ys])
    for s in (-1, 1):
        strip(det["leather"], [[(s * wf(y) * k, y, z) for k, z in ((.86, zf(y)), (1.0, zf(y) - .016), (1.06, zf(y) - .12), (1.12, .37), (1.16, .200))] for y in ys])
        for a, b in zip(ys, ys[1:]):
            bar(det["accent"], (s * wf(a) * .93, a, zf(a) - .0065), (s * wf(b) * .93, b, zf(b) - .0065), .003, .003)

    def on_bridge(x, y, h=0.0):  # a point over the bridge, and the frame there
        t = Vector((0, .01, zf(y + .005) - zf(y - .005))).normalized()
        m = Vector((0, -t.z, t.y))
        return Vector((x, y, zf(y))) + m * h, t, m
    for k in range(5):  # flick switches between hoops
        p, t, m = on_bridge(-.062 + k * .031, -.352)
        lathe(det["alu"], p, m, [(0, .0075), (.004, .0065), (.004, 0)], 0, 10)
        bar(det["alu"], p + m * .003, p + m * .024 - t * .006, .006, .005)
        for e in (-.0155, .0155) if k == 4 else (-.0155,):
            for a, b in ((0, .026), ):
                bar(det["gloss"], p + Vector((e, 0, 0)), p + Vector((e, 0, 0)) + m * b, .003, .016)
    p, t, m = on_bridge(0, -.255)  # START, its red flap open behind it
    u = Vector((1, 0, 0))
    ring = lambda q, h: [a + m * h for a in hexagon(p, u, -t, q)]
    loft(det["alu"], [ring(.034, 0), ring(.034, .006), ring(.030, .008), ring(.026, .004)], cap=False)
    loft(det["gloss"], [ring(.027, .004), ring(.024, .0045)])
    lamp = bmesh.new()
    lathe(lamp, p, m, [(.004, .0185), (.011, .0175), (.0125, .015), (.0125, 0)], 0, 20)
    part("Lamp_Start", p, M, lamp=lamp)
    lettering(det["sign"], "START", .0098, lambda a, b: p - u * a - t * (b + .0015) + m * .0132)
    lettering(det["sign"], "STOP", .0066, lambda a, b: p - u * a - t * (b - .0085) + m * .0132)
    h0 = p - t * .037 + m * .006
    lift = (m * .95 - t * .32).normalized()  # the flap stands up
    side = lift.cross(u)
    for s in (-1, 1):
        plate(det["red"], [h0 + u * s * .029 + lift * a + side * b for a, b in ((0, 0), (.034, 0), (.040, .010 if side.dot(t) > 0 else -.010), (.004, .014 if side.dot(t) > 0 else -.014))], u, .004)
    plate(det["red"], [h0 + u * a + lift * b for a, b in ((-.030, .0), (.030, .0), (.024, .041), (-.024, .041))], side, .004)
    for k, word in enumerate("DNRP"):  # gear buttons, P on the left for who sits there
        q, t2, m2 = on_bridge(-.0555 + k * .037, -.165)
        box(det["gloss"], q + m2 * .003, (.030, .034, .012), 0, .86)
        lettering(det["sign"], word, .017, lambda a, b: q - u * a - t2 * b + m2 * .0105)
    for x, y, r in ((-.040, -.060, .021), (.040, -.060, .021)):  # two knurled wheels
        q, t2, m2 = on_bridge(x, y)
        lathe(det["alu"], q, m2, [(0, r), (.016, r * .94), (.018, r * .80), (.018, r * .74)], 0, 24)
        lathe(det["gloss"], q, m2, [(.0175, r * .75), (.0175, 0)], 0, 24)
        bar(det["accent"], q + m2 * .0185 - t2 * r * .2, q + m2 * .0185 - t2 * r * .85, .003, .002)
    rest = [on_bridge(0, y)[0] for y in (.17, .21, .28, .36, .46, .55)]  # arm rest
    loft(det["soft"], [[q + Vector((a * .080, 0, b)) for a, b in ((-1, -.01), (-1, h * .6), (-.8, h), (0, h * 1.1), (.8, h), (1, h * .6), (1, -.01))] for q, h in zip(rest, (.008, .030, .036, .036, .034, .010))])
    for s in (-1, 1):
        for a, b in zip(rest[1:-1], rest[2:]):
            bar(det["accent"], a + Vector((s * .050, 0, .0385)), b + Vector((s * .050, 0, .0385 if b is not rest[-1] else .012)), .003, .002)

    # ---- doors ----
    sill = H.spline([-.70, -.66, -.2, .3, .66], [.800, .803, .826, .856, .900])
    hollow = lambda y: float(np.interp(y, (-.70, -.45, .0, .45, .74), (.56, .67, .72, .72, .66))) - .012  # as hypercars.py cuts it
    ys = [-.62 + 1.24 * k / 20 for k in range(21)]
    for s in (-1, 1):
        def card(y, z):
            hit = wall(y, max(z, .74), s)
            return min(hollow(y) - .004, abs(hit.x) - .008 if hit and z > .70 else 9)
        rows = [[(s * (card(y, z) - inn), y, z) for z, inn in ((sill(y) - .012, -.040), (sill(y) - .004, .0), (sill(y) - .020, .022), (sill(y) - .045, .026), (.715, .012), (.655, .004), (.60, .004), (.52, .006), (.42, .010), (.32, .020), (.200, .030))] for y in ys]
        strip(det["soft"], [r[:5] for r in rows])
        strip(det["carbon"], [r[4:6] for r in rows])
        strip(det["leather"], [r[5:] for r in rows])
        for a, b in zip(rows, rows[1:]):
            bar(det["accent"], Vector(a[4]) + Vector((-s * .001, 0, 0)), Vector(b[4]) + Vector((-s * .001, 0, 0)), .003, .003)
        q = [(-.44, .634, .010), (-.38, .640, .050), (-.20, .625, .062), (.05, .612, .064), (.25, .606, .060), (.34, .606, .010)]  # arm rest
        loft(det["leather"], [[(s * (card(y, .62) - a * w), y, z + b) for a, b in ((-.1, .0), (.8, .0), (1, -.012), (.96, -.040), (.5, -.060), (-.1, -.066))] for y, z, w in q])
        box(det["gloss"], (s * (card(-.27, .62) - .034), -.285, .637), (.052, .120, .006), 0, .94)
        for k in range(4 if s < 0 else 1):  # window switches, all four for the driver
            at = Vector((s * (card(-.27, .62) - .034) + (k % 2 * .022 - .011 if s < 0 else 0), -.315 + k // 2 * .042, .643))
            box(det["alu"], at, (.016, .030, .009), 0, .8)
            box(det["dark"], at + Vector((0, .004, .0045)), (.011, .003, .001))
        pull = [Vector((s * (card(y, .70) - w), y, z)) for y, z, w in ((-.13, .700, .008), (-.10, .703, .024), (-.02, .706, .032), (.06, .708, .024), (.09, .706, .008))]
        for a, b in zip(pull, pull[1:]):  # strap that opens the door
            strip(det["accent"], [[a + Vector((0, 0, h)) for h in (-.012, .012)], [b + Vector((0, 0, h)) for h in (-.012, .012)]])
        o = Vector((s * (card(-.42, .45) - .012), -.42, .46))  # loudspeaker
        ax = Vector((-s, .0, .0))
        lathe(det["alu"], o, ax, [(0, .062), (.006, .062), (.007, .056), (.003, .054)], 0, 6)
        lathe(det["gloss"], o, ax, [(.003, .054), (.004, 0)], 0, 6)
        for k in range(1, 4):
            lathe(det["dark"], o, ax, [(.0045, .014 * k), (.0058, .014 * k - .004)], 0, 6)
    side_glass(car, M)
    outer_trim(car, M)

    # ---- where the feet are ----
    floor = .200
    for x0, x1 in ((-.655, -.112), (.112, .655)):
        ring = lambda y, z1, x0=x0, x1=x1: [(a, y, b) for a, b in [(x0 + (x1 - x0) * k / 6, floor) for k in range(7)] + [(x1, floor + (z1 - floor) * k / 3) for k in (1, 2)] + [(x1 + (x0 - x1) * k / 6, z1) for k in range(7)] + [(x0, z1 + (floor - z1) * k / 3) for k in (1, 2)]]
        well = bmesh.new()
        loft(well, [ring(y, z1) for y, z1 in ((-.46, .588), (-.60, .568), (-.72, .575), (-.84, .60), (-.95, .60))], cap=False)
        me = bpy.data.meshes.new("t")
        well.to_mesh(me)
        det["leather"].from_mesh(me)
        well.free()
        strip(det["leather"], [[(x0 + (x1 - x0) * k / 6, -.95, floor + .37 * j / 3) for k in range(7)] for j in range(4)])  # end wall
        strip(det["leather"], [[(x0 + (x1 - x0) * k / 6, y, floor) for k in range(7)] for y in (-.60, -.45, -.30, -.15, .0, .15, .30, .45, .64)])
        bar(det["glow"], (x0 + .05, -.500, .571), (x1 - .05, -.500, .571), .005, .004)  # light over the feet
        mx = (x0 + x1) / 2
        box(det["soft"], (mx, -.47, floor + .005), (.40, .50, .010), 0, .97)  # mat
        for k in range(9):
            bar(det["gloss"], (mx - .15, -.66 + k * .035, floor + .012), (mx + .15, -.66 + k * .035, floor + .012), .008, .004)
    pedals(M, D + .052, D - .068, -.590, floor)
    plate(det["alu"], [(D + .165 + a, -.700 + b * -.37, floor + .09 + b) for a, b in ((-.030, -.075), (.030, -.075), (.030, .075), (-.030, .075))], (0, .93, .35), .008)  # foot rest
    for k in range(4):
        bar(det["gloss"], (D + .140, -.676 - k * .013, floor + .058 + k * .034 + .006), (D + .190, -.676 - k * .013, floor + .058 + k * .034 + .006), .010, .005)

    # ---- behind and above ----
    for s in (-1, 1):
        seat(det, s * .36, 0.0)
    strip(det["leather"], [[(.665 * a, y, z) for a in (-1, -.75, -.5, -.25, 0, .25, .5, .75, 1)] for y, z in ((.62, .195), (.63, .45), (.645, .66), (.66, .80), (.70, .93), (.73, 1.06))])
    lining(car["Liner_cabin"], sill, M)
    mirror(det, cabin, Vector((0, -.200, .985)))
    return dict(HEX, open=False, rim=.168, **windscreen(car["Window"], M, eye))


def mirror(det, cabin, c, oval=False, visors=True):
    n = Vector((-.42, 1, -.08)).normalized()
    u = Vector((0, 0, 1)).cross(n).normalized()
    v = n.cross(u)
    edge = [(.088 * math.cos(PI * k / 10), .027 * math.sin(PI * k / 10)) for k in range(20)] if oval else ((-.084, -.014), (-.070, -.025), (.070, -.025), (.084, -.014), (.078, .022), (-.078, .022))
    ring = lambda k, d: [c + u * a * k + v * b * k + n * d for a, b in edge]
    loft(det["gloss"], [ring(.7, -.022), ring(1.0, -.010), ring(1.0, .003), ring(.94, .004)])
    loft(det["mirror"], [ring(.92, .0045), ring(.5, .0050)])
    bar(det["gloss"], c - n * .02, c + Vector((0, .030, .075)), .016, .012)
    for s in (-1, 1) if visors else ():  # sun visors
        pts = [cabin.tree.ray_cast(Vector((s * x, y, .9)), Vector((0, 0, 1)))[0] for x, y in ((.15, .08), (.48, .10), (.46, .20), (.15, .19))]
        if all(pts):
            plate(det["leather"], [p - Vector((0, 0, .022)) for p in pts], (0, 0, 1), .014)


def smooth(a, b, x):
    t = min(1.0, max(0.0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)


# How the game draws the instruments (scripts/cockpit.gd). Places are in heights of the display, from its middle: right, up; then the size of
# the letters. Side: -1 the text begins there, 0 is centred, 1 ends there.
HEX = dict(dial="hex", top=440, tint=(.55, 1.0, .20), text=dict(gear=(0, -.20, .36, 0), speed=(-.36, -.13, .30, 1), unit=(-.38, -.38, .12, 1), cruise=(.36, -.13, .14, -1), note=(.36, -.41, .10, -1), odo=(.36, -.27, .10, -1)))
CARS = {"shaheen": dict(make=shaheen, accent=(.20, .50, .010))}


# ---------------- build ----------------
def face_in(o):  # open sheets show their good side to the seats: the shade is baked for that side
    b = bmesh.new()
    b.from_mesh(o.data)
    for isle in islands(b):
        if any(e.is_boundary for f in isle for e in f.edges):
            x = middle(isle).x
            seat = Vector((0 if abs(x) < .05 else math.copysign(.36, x), .1, .8))
            if sum(f.normal.dot((seat - f.calc_center_median()).normalized()) * f.calc_area() for f in isle) < -.25 * sum(f.calc_area() for f in isle):  # not a tube
                bmesh.ops.reverse_faces(b, faces=isle)
    b.to_mesh(o.data)
    b.free()


def shade():  # what lies deep between other parts gets darker: the phone's own light does not know it
    sc = bpy.context.scene
    sc.world = bpy.data.worlds.new("ao")
    sc.world.light_settings.distance = .20  # corners, not the cabin as a whole
    sc.render.engine, sc.cycles.samples, sc.cycles.device = "CYCLES", 48, "CPU"
    obs = [o for o in bpy.data.objects if o.type == "MESH" and not o.hide_render and not o.name.startswith(("Glass", "Screen"))]
    glass = [o for o in bpy.data.objects if o.name.startswith("Glass")]
    for o in glass:
        o.hide_render = True
    bpy.ops.object.select_all(action="DESELECT")
    for o in obs:
        face_in(o)
        o.data.color_attributes.active_color = o.data.color_attributes.new("Color", "FLOAT_COLOR", "POINT")
        o.select_set(True)
    bpy.context.view_layer.objects.active = obs[0]
    bpy.ops.object.bake(type="AO", target="VERTEX_COLORS")
    for o in obs:
        col = np.empty(len(o.data.vertices) * 4, np.float32)
        o.data.color_attributes["Color"].data.foreach_get("color", col)
        col = col.reshape(-1, 4)
        k = np.clip(col[:, :1], 0, 1)
        col[:, :3], col[:, 3] = .30 + .70 * k ** .7, 1
        o.data.color_attributes["Color"].data.foreach_set("color", col.ravel())
    for o in glass:
        o.hide_render = False


def build(name):
    S = CARS[name]
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=os.path.join(HERE, "..", "assets", name + ".glb"))
    outside = [o for o in bpy.data.objects]
    eye = Vector(S.get("eye", STD))
    D = S.get("D", STD.x)
    shift = Matrix.Translation((0, STD.y - eye.y, STD.z - eye.z))
    car, hide = {}, S.get("hide", HIDE)
    place = {o: o.matrix_world.copy() for o in outside}
    for o in outside:
        if o.type != "MESH":
            continue
        if o.data.users > 1:
            o.data = o.data.copy()
        o.data.transform(shift @ place[o])
        o.parent, o.matrix_world = None, Matrix()
        k = o.name.split(".")[0]
        if k == "Liner" and k in car:  # the one of the body and the one of the cabin
            a, b = sorted((o, car.pop(k)), key=lambda o: min(v.co.z for v in o.data.vertices))
            car["Liner_body"], car["Liner_cabin"] = a, b
        else:
            car[k] = o
        o.hide_render = any(k == h[:-1] if h.endswith("$") else k.startswith(h) for h in hide)
        o.name = "was " + o.name  # the names are for the new parts
    M = materials(name, S["accent"], S)
    det = {k: bmesh.new() for k in M}
    told = S["make"](car, det, M, S)
    if "Liner_cabin" in car and not told["open"]:
        slim(Vector((D, STD.y, STD.z)))
    assert told["open"] or {"Glass_L", "Glass_R"} <= {o.name for o in bpy.data.objects}
    for k, bm in det.items():
        if bm.faces:
            holes = lambda f: [(v.co.x * 50, (v.co.y if abs(f.normal.z) > .6 else v.co.z) * 50) for v in f.verts]
            along = lambda f: [(v.co.y * 5, v.co.x * 12) if abs(f.normal.z) > .6 else (v.co.x * 5, v.co.z * 12) for v in f.verts]
            obj("In_" + k.capitalize(), bm, M[k], uv=along if k == "band" and "wood" in S else holes if k == "seat" else None)
        else:
            bm.free()
    e = bpy.data.objects.new("Eye", None)
    e.location = (D, STD.y, STD.z)
    e["cockpit"] = json.dumps(dict(told, hide=hide, accent=S["accent"], glove=S.get("glove", (.100, .094, .088)), sleeve=S.get("sleeve", (.070, .080, .105))))
    bpy.context.scene.collection.objects.link(e)
    inside = [o for o in bpy.data.objects if o not in outside]
    shade()
    back = Vector((0, eye.y - STD.y, eye.z - STD.z))
    for o in inside:
        if o.parent is None:
            o.location += back
    bpy.context.view_layer.update()
    tris = {o.name: sum(len(p.vertices) - 2 for p in o.data.polygons) for o in inside if o.type == "MESH"}
    print("COCKPIT %s tris=%d" % (name, sum(tris.values())), tris)
    assert sum(tris.values()) < 45000 and {"SteerWheel", "Pedal_Gas", "Pedal_Brake", "Screen_Cluster"} <= set(tris)
    bpy.ops.object.select_all(action="DESELECT")
    for o in inside:
        o.select_set(True)
    os.makedirs(os.path.join(HERE, "..", "assets", "cockpits"), exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=os.path.join(HERE, "..", "assets", "cockpits", name + ".glb"), export_format="GLB", use_selection=True, export_vertex_color="ACTIVE", export_all_vertex_colors=False, export_extras=True)
    for o in outside:
        if o.type == "MESH":
            o.location += back  # for the pictures
    return Vector((D, eye.y, eye.z))


VIEWS = dict(front=((0, -1, -.17), 64), down=((0, -.75, -.62), 64), left=((.85, -.62, -.25), 64), right=((-.9, -.40, -.16), 64), back=((.8, .45, -.10), 70),
             wide=((0, -1, -.30), 88, (0, .33, .03)))  # wide: from between the seats, as the reference pictures of the cabins are taken


def pictures(name, out, eye, views):
    sc = bpy.context.scene
    w = bpy.data.worlds.new("w")
    sc.world = w
    w.use_nodes = True
    bg = next(n for n in w.node_tree.nodes if n.type == "BACKGROUND")
    bg.inputs["Color"].default_value, bg.inputs["Strength"].default_value = (.55, .63, .75, 1), 1.3
    sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
    sun.data.energy, sun.rotation_euler = 3.5, (math.radians(35), math.radians(25), math.radians(200))
    sc.collection.objects.link(sun)
    cam = bpy.data.cameras.new("c")
    co = bpy.data.objects.new("c", cam)
    sc.collection.objects.link(co)
    cam.sensor_fit, cam.clip_start = "VERTICAL", .03
    sc.camera, sc.render.engine, sc.cycles.samples, sc.cycles.use_denoising = co, "CYCLES", 5, True
    sc.render.resolution_x, sc.render.resolution_y = 760, 342
    for k in views:
        d, fov, off = (*VIEWS[k], (0, 0, 0))[:3]
        if k == "wide":
            off = (-eye.x, CARS[name].get("seen_from", off[1]), off[2])
        co.location, co.rotation_euler, cam.angle_y = eye + Vector(off), Vector(d).to_track_quat("-Z", "Y").to_euler(), math.radians(fov)
        sc.render.filepath = os.path.join(out, "%s_%s.png" % (name, k))
        bpy.ops.render.render(write_still=True)


if __name__ == "__main__":
    import cabins
    CARS.update(cabins.CARS)
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    for car in [a for a in args if a in CARS] or CARS:
        eye = build(car)
        if "preview" in args:
            pictures(car, args[args.index("preview") + 1], eye, [v for v in args if v in VIEWS] or VIEWS)
