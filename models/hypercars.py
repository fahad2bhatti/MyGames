# Two original hypercars built from code: SHAHEEN V12 (a wedge) and SULTAN W16 (a round grand tourer). No real maker's shape, name or badge.
#   blender -b --factory-startup -P models/hypercars.py [-- shaheen|sultan ...] [preview <folder>]
# Writes assets/<name>.glb. Blender front = -Y (Godot +Z), ground z = 0. Then run models/parts.py for their upgrade parts.
import math
import os
import sys
import bmesh
import bpy
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree

HERE = os.path.dirname(os.path.abspath(__file__))
PI = math.pi
TOP, FRONT, BACK = (0, 0, -1), (0, 1, 0), (0, -1, 0)

# Half cross-sections along the car: y, then (x, z) of floor edge, lower side, widest line, shoulder, inner fender, and z of the centre.
SHAHEEN = dict(
    body=[(-2.38, .66, .13, .72, .20, .73, .27, .69, .335, .40, .365, .375),
          (-2.10, .86, .11, .93, .22, .94, .36, .86, .475, .48, .455, .46),
          (-1.75, .90, .11, .985, .26, 1.0, .46, .91, .70, .58, .62, .535),
          (-1.40, .90, .11, 1.0, .28, 1.03, .54, .92, .825, .62, .785, .605),
          (-1.00, .90, .11, .985, .28, 1.0, .54, .89, .80, .62, .765, .685),
          (-.60, .90, .11, .95, .26, .955, .55, .875, .745, .66, .755, .77),
          (.0, .90, .11, .93, .26, .95, .58, .88, .775, .70, .80, .82),
          (.60, .92, .11, .98, .27, 1.0, .64, .90, .85, .70, .845, .86),
          (1.00, .92, .11, 1.01, .30, 1.03, .68, .91, .905, .68, .885, .90),
          (1.32, .90, .12, 1.02, .32, 1.045, .69, .91, .93, .66, .90, .92),
          (1.80, .84, .17, 1.0, .36, 1.03, .69, .90, .925, .62, .905, .92),
          (2.25, .76, .26, .95, .44, .98, .68, .90, .875, .60, .89, .90),
          (2.36, .74, .30, .92, .46, .95, .68, .88, .84, .60, .865, .87)],
    # cabin: y, base x z, middle x z, roof edge x z, centre z
    cabin=[(-1.14, .60, .52, .58, .58, .50, .625, .635), (-.55, .74, .62, .715, .78, .56, .885, .91), (.0, .78, .68, .735, .90, .555, 1.09, 1.12),
           (.35, .78, .70, .735, .92, .545, 1.10, 1.135), (.90, .74, .74, .68, .93, .50, 1.045, 1.07), (1.50, .66, .78, .58, .93, .44, .97, .985),
           (2.05, .58, .78, .50, .86, .38, .89, .895)],
    chaikin=(1, .13), sweep=(.34, 1.5, .10), wheels=(-1.40, .345, .27, 1.35, .36, .345), paint=(.80, .23, .006))
SULTAN = dict(
    body=[(-2.30, .60, .15, .69, .24, .70, .36, .65, .47, .36, .525, .54),
          (-2.05, .84, .12, .92, .25, .94, .42, .86, .59, .46, .615, .62),
          (-1.72, .92, .11, 1.01, .28, 1.03, .50, .95, .76, .58, .74, .69),
          (-1.37, .92, .11, 1.03, .30, 1.05, .56, .97, .865, .62, .825, .755),
          (-.95, .90, .11, .99, .30, 1.01, .57, .92, .84, .62, .83, .825),
          (-.45, .90, .11, .95, .28, .965, .57, .89, .795, .66, .84, .87),
          (.10, .90, .11, .945, .28, .96, .58, .89, .805, .68, .86, .89),
          (.60, .90, .11, .98, .30, 1.0, .62, .91, .855, .66, .885, .91),
          (1.00, .90, .11, 1.01, .32, 1.03, .66, .92, .905, .64, .915, .93),
          (1.34, .90, .12, 1.02, .34, 1.04, .67, .92, .93, .62, .93, .945),
          (1.80, .84, .17, .98, .38, 1.01, .66, .89, .90, .58, .915, .925),
          (2.15, .76, .26, .90, .45, .925, .64, .83, .82, .52, .855, .87),
          (2.30, .70, .32, .84, .48, .86, .62, .77, .75, .46, .785, .80)],
    cabin=[(-1.15, .58, .62, .55, .69, .46, .74, .75), (-.60, .74, .70, .72, .90, .56, 1.01, 1.035), (-.05, .80, .74, .755, .97, .57, 1.165, 1.20),
           (.35, .80, .76, .75, .98, .56, 1.17, 1.21), (.90, .74, .80, .68, .96, .50, 1.10, 1.13), (1.50, .62, .82, .55, .95, .40, 1.0, 1.02),
           (2.10, .46, .76, .40, .84, .28, .87, .875)],
    chaikin=(2, .27), sweep=(.42, 2.0, .20), wheels=(-1.37, .35, .28, 1.36, .365, .345), paint=(.02, .13, .42))
CARS = {"shaheen": SHAHEEN, "sultan": SULTAN}


# ---------------- tools ----------------
def mat(name, color, rough=0.5, metal=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    b.inputs["Base Color"].default_value = (*color, 1)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    return m


def texture(m, name, rgb, height=None, bump=1.0):
    """Give a material a small tiling picture and, from a height map, a normal map."""
    nt = m.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")

    def image(suffix, data, color):
        img = bpy.data.images.new(name + suffix, data.shape[1], data.shape[0])
        img.colorspace_settings.name = "sRGB" if color else "Non-Color"
        img.pixels.foreach_set(np.dstack([data, np.ones(data.shape[:2])]).astype(np.float32).ravel())
        img.pack()
        n = nt.nodes.new("ShaderNodeTexImage")
        n.image = img
        return n.outputs["Color"]
    nt.links.new(image("", rgb, True), bsdf.inputs["Base Color"])
    if height is not None:
        dx, dy = (np.roll(height, 1, a) - np.roll(height, -1, a) for a in (1, 0))
        nor = np.dstack([dx * bump, dy * bump, np.ones_like(height)])
        nor /= np.linalg.norm(nor, axis=2, keepdims=True)
        nm = nt.nodes.new("ShaderNodeNormalMap")
        nt.links.new(image("_n", nor * .5 + .5, False), nm.inputs["Color"])
        nt.links.new(nm.outputs[0], bsdf.inputs["Normal"])


def tread():  # one block of a directional tyre: v grooves that open to the shoulder, with thin cuts between
    v, u = np.mgrid[0:256, 0:256] / 256.0
    a = np.abs(v * 2 - 1)
    f = (u + a * .55) % 1
    deep = np.clip((np.abs(f - .5) - .075 - .03 * a) * 40, 0, 1)
    cut = np.clip((np.abs((f * 3) % 1 - .5) - .06) * 14, 0, 1)
    h = np.minimum(np.where(a > .16, deep, 1), .55 + .45 * np.where(a > .45, cut, 1))
    return np.dstack([.05 + .085 * h] * 3), h


def weave():  # 2 x 2 twill
    y, x = np.mgrid[0:64, 0:64]
    over = ((x // 16 + y // 16) % 4) < 2
    along = np.where(over, (y % 16) / 15.0, (x % 16) / 15.0)
    g = np.where(over, .20, .11) * (.55 + .45 * np.sin(PI * along))
    return np.dstack([g, g * 1.02, g * 1.07])


def lettering(bm, text, size, place, mi=0, fine=1, fat=.02):
    """Flat letters; place(right, up) puts a point of the text, centred on 0, on the car."""
    cu = bpy.data.curves.new("t", "FONT")
    cu.body, cu.size, cu.resolution_u, cu.align_x, cu.align_y, cu.offset = text, size, fine, "CENTER", "CENTER", size * fat
    o = bpy.data.objects.new("t", cu)
    bpy.context.scene.collection.objects.link(o)
    me = bpy.data.meshes.new_from_object(o.evaluated_get(bpy.context.evaluated_depsgraph_get()))
    vs = [bm.verts.new(place(v.co.x, v.co.y)) for v in me.vertices]
    for f in me.polygons:
        bm.faces.new([vs[i] for i in f.vertices]).material_index = mi
    bpy.data.objects.remove(o)
    bpy.data.meshes.remove(me)


def spline(xs, ys):
    """Smooth curve through the points that never overshoots them (Fritsch-Carlson)."""
    n = len(xs)
    d = [(ys[i + 1] - ys[i]) / (xs[i + 1] - xs[i]) for i in range(n - 1)]
    m = [d[0]] + [0 if d[i - 1] * d[i] <= 0 else 2 * d[i - 1] * d[i] / (d[i - 1] + d[i]) for i in range(1, n - 1)] + [d[-1]]

    def at(x):
        i = max(0, min(n - 2, next((k for k in range(n - 1) if x <= xs[k + 1]), n - 2)))
        h = xs[i + 1] - xs[i]
        t = max(0.0, min(1.0, (x - xs[i]) / h))
        return ((1 + 2 * t) * ys[i] + t * h * m[i]) * (1 - t) ** 2 + ((3 - 2 * t) * ys[i + 1] + (t - 1) * h * m[i + 1]) * t * t
    return at


def soften(pts, times, r):  # cut the corners of an open line; the ends stay
    for _ in range(times):
        out = [pts[0]]
        for i, (a, b) in enumerate(zip(pts, pts[1:])):
            lo, hi = (0 if i == 0 else r), (1 if i == len(pts) - 2 else 1 - r)
            for t in (lo, hi):
                if 0 < t < 1:
                    out.append((a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t))
        pts = out + [pts[-1]]
    return pts


def loft(bm, rings, mi=0, cap=True, closed=True):
    vr = [[bm.verts.new(p) for p in r] for r in rings]
    n = len(rings[0])
    fs = []
    for a, b in zip(vr, vr[1:]):
        for i in range(n if closed else n - 1):
            fs.append(bm.faces.new((a[i], a[(i + 1) % n], b[(i + 1) % n], b[i])))
    if cap:
        fs += [bm.faces.new(vr[0]), bm.faces.new(vr[-1])]
    for f in fs:
        f.material_index = mi


def obj(name, bm, *mats, smooth=30, uv=None):
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bmesh.ops.dissolve_degenerate(bm, edges=bm.edges, dist=1e-5)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    if uv is None and any(m.name == "Mat_ExposedCarbon" for m in mats):
        def uv(f):  # seen along the axis it faces most, 5 cm a tile
            k = max(range(3), key=lambda i: abs(f.normal[i]))
            return [tuple(v.co[i] * 20 for i in range(3) if i != k) for v in f.verts]
    if uv:
        lay = bm.loops.layers.uv.new("UVMap")
        for f in bm.faces:
            for l, c in zip(f.loops, uv(f)):
                l[lay].uv = c
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    for m in mats:
        me.materials.append(m)
    me.shade_smooth()
    me.set_sharp_from_angle(angle=math.radians(smooth))
    o = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(o)
    return o


def shell(half, ys, sweep):
    """Skin half sections (lists of (x, z), bottom to top) mirrored to a closed body; `sweep` pulls the corners of nose and tail back."""
    bm = bmesh.new()
    front, power, back = sweep
    y0, y1 = ys[0], ys[-1]

    def place(x, y, z, w):
        f = max(0.0, 1 - (y - y0) / 0.95) ** 2 * front - max(0.0, 1 - (y1 - y) / 0.7) ** 2 * back
        return (x, y + f * (abs(x) / w) ** power, z)
    rings = []
    for y, h in zip(ys, half):
        w = max(p[0] for p in h)
        rings.append([place(x, y, z, w) for x, z in h] + [place(-x, y, z, w) for x, z in reversed(h[1:-1])])
    loft(bm, rings, cap=False)
    for y, h in ((ys[0], half[0]), (ys[-1], half[-1])):  # the ends, in rows from side to side
        w = max(p[0] for p in h)
        rows = [[bm.verts.new(place(x * (k / 6 - 1), y, z, w)) for k in range(13)] for x, z in h]
        for a, b in zip(rows, rows[1:]):
            for k in range(12):
                bm.faces.new((a[k], a[k + 1], b[k + 1], b[k]))
    return bm


def resample(pts, n):
    pts = [Vector(p) for p in pts]
    acc = [0.0]
    for a, b in zip(pts, pts[1:]):
        acc.append(acc[-1] + (b - a).length)
    out = []
    for k in range(n + 1):
        s = acc[-1] * k / n
        i = next((i for i in range(len(pts) - 1) if s <= acc[i + 1] + 1e-9), len(pts) - 2)
        out.append(pts[i].lerp(pts[i + 1], (s - acc[i]) / max(acc[i + 1] - acc[i], 1e-9)))
    return out


class Skin:
    """Lays details on the finished body with rays."""

    def __init__(self, objs):
        verts, faces = [], []
        for o in objs:
            n = len(verts)
            verts += [o.matrix_world @ v.co for v in o.data.vertices]
            faces += [[n + i for i in p.vertices] for p in o.data.polygons]
        self.tree = BVHTree.FromPolygons(verts, faces)

    def on(self, p, d, off=0.0):
        d = Vector(d).normalized()
        hit, nor, _, _ = self.tree.ray_cast(Vector(p) - d * 4.0, d)
        if hit is None:
            return None
        return hit + (nor if nor.dot(d) < 0 else -nor) * off

    def panel(self, bm, low, high, d, off=0.007, n=12, m=5, mi=0):
        """Everything between two lines, wrapped on the body, with an edge that closes the gap below it."""
        a, b = resample(low, n), resample(high, n)
        g = [[self.on(a[u].lerp(b[u], v / m), d, off) for u in range(n + 1)] for v in range(m + 1)]
        miss = sum(p is None for r in g for p in r)
        assert miss == 0, "panel misses the body: %s %s" % (low, high)
        vs = [[bm.verts.new(p) for p in r] for r in g]
        for v in range(m):
            for u in range(n):
                bm.faces.new((vs[v][u], vs[v][u + 1], vs[v + 1][u + 1], vs[v + 1][u])).material_index = mi
        rim = [(0, u) for u in range(n)] + [(v, n) for v in range(m)] + [(m, u) for u in range(n, 0, -1)] + [(v, 0) for v in range(m, 0, -1)]
        dv = Vector(d).normalized() * (off + 0.012)
        lowv = [bm.verts.new(g[v][u] + dv) for v, u in rim]
        for k in range(len(rim)):
            (v0, u0), (v1, u1) = rim[k], rim[(k + 1) % len(rim)]
            bm.faces.new((vs[v0][u0], vs[v1][u1], lowv[(k + 1) % len(rim)], lowv[k])).material_index = mi

    def line(self, bm, pts, d, width=0.007, off=0.003, steps=24, mi=0, thick=0.0):
        """A strip along the body: a shut line, or with `thick` a raised moulding."""
        dv = Vector(d).normalized()
        hits = [p for p in (self.on(p, dv, off) for p in resample(pts, steps)) if p]
        rings = []
        for i, h in enumerate(hits):
            t = (hits[min(i + 1, len(hits) - 1)] - hits[max(i - 1, 0)]).normalized()
            s = t.cross(-dv).normalized() * width / 2
            up = -dv * thick
            rings.append([h + s, h - s] if not thick else [h + s - up, h + s * .7 + up, h - s * .7 + up, h - s - up])
        loft(bm, rings, mi, cap=bool(thick), closed=bool(thick))


def lathe(bm, c, axis, profile, mi=0, seg=20):  # (distance along axis, radius) points
    axis = Vector(axis).normalized()
    u = axis.orthogonal().normalized()
    v = axis.cross(u)
    loft(bm, [[Vector(c) + axis * d + (u * math.cos(2 * PI * k / seg) + v * math.sin(2 * PI * k / seg)) * max(r, 1e-4) for k in range(seg)] for d, r in profile], mi, cap=False)


def box(bm, c, size, mi=0, taper=1.0):
    x, y, z = (s / 2 for s in size)
    loft(bm, [[(c[0] + sx * x * t, c[1] + sy * y * t, c[2] + dz) for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1))] for dz, t in ((-z, 1), (z, taper))], mi)


def frame(bm, pts, r, mi=0):  # a rod bent into a closed loop
    n = len(pts)
    rings = []
    for k in range(n + 1):
        p, q, o = pts[k % n], pts[(k + 1) % n], pts[k - 1 if k < n else n - 1]
        t = (q - o).normalized()
        u = t.cross(Vector((0, 1, 0))).normalized()
        v = t.cross(u)
        rings.append([p + (u * math.cos(2 * PI * j / 6) + v * math.sin(2 * PI * j / 6)) * r for j in range(6)])
    loft(bm, rings, mi, cap=False)


def bar(bm, a, b, w, h, mi=0):
    a, b = Vector(a), Vector(b)
    t = (b - a).normalized()
    u = t.cross(Vector((0, 0, 1)) if abs(t.z) < 0.9 else Vector((1, 0, 0))).normalized() * w / 2
    v = t.cross(u).normalized() * h / 2
    loft(bm, [[p + u + v, p - u + v, p - u - v, p + u - v] for p in (a, b)], mi)


def plate(bm, pts, axis, thick, mi=0):
    a = Vector(axis) * thick / 2
    loft(bm, [[Vector(p) - a for p in pts], [Vector(p) + a for p in pts]], mi)


SOLVER = "EXACT"  # luxury_cars.py swaps it when a cut comes out broken


def cut(o, bm, dark):  # take a closed shape out of the body; its walls stay dark
    c = obj("cut", bm, dark)
    m = o.modifiers.new("cut", "BOOLEAN")
    m.operation, m.object, m.solver, m.material_mode = "DIFFERENCE", c, SOLVER, "TRANSFER"
    bpy.context.view_layer.objects.active = o
    bpy.ops.object.modifier_apply(modifier="cut")
    bpy.data.objects.remove(c)


def pocket(o, dark, pts, d, near, far, shrink=0.8):
    """An opening: outline pts (two coordinates across d), from `near` (outside) to `far` (inside), narrower at the bottom."""
    k = [i for i in range(3) if abs(d[i]) > 0.5][0]
    c = sum((Vector(p) for p in pts), Vector((0, 0))) / len(pts)
    bm = bmesh.new()
    rings = []
    for depth, s in ((near, 1.0), (far, shrink)):
        ring = []
        for p in pts:
            q = list(c + (Vector(p) - c) * s)
            q.insert(k, depth)
            ring.append(q)
        rings.append(ring)
    loft(bm, rings)
    cut(o, bm, dark)


# ---------------- wheels ----------------
# spokes, half the angle between the two of a pair (0: single), width at hub and rim, twist
SPOKES = dict(six=(6, 0, .072, .100, 0), pairs6=(6, .14, .040, .036, 0), slots=(12, 0, .075, .125, 0), mesh=(20, 0, .016, .024, .12),
              wire=(28, 0, .008, .011, 0), twin5=(5, .16, .048, .030, .10), star7=(7, .06, .050, .020, 0), forged=(10, .085, .026, .019, 0), blades=(9, 0, .040, .085, .45))


def wheel(name, side, y, r, width, half_w, kind, M):
    bm = bmesh.new()
    h, rim = width / 2, r * 0.735
    hub = Vector((side * (half_w - h - 0.02), y, r))
    X = (side, 0, 0)
    O = (0, 0, 0)
    lathe(bm, O, X, [(-h * .8, rim * .97), (-h, rim * 1.02), (-h, r * .90), (-h * .87, r * .972)], 0, 40)
    lathe(bm, O, X, [(-h * .87, r * .972), (-h * .66, r * .998), (-h * .46, r), (-h * .44, r * .968), (-h * .36, r * .968), (-h * .34, r), (-h * .05, r), (-h * .03, r * .968), (h * .03, r * .968),
                     (h * .05, r), (h * .34, r), (h * .36, r * .968), (h * .44, r * .968), (h * .46, r), (h * .66, r * .998), (h * .87, r * .972)], 5, 40)
    lathe(bm, O, X, [(h * .87, r * .972), (h * .965, r * .930), (h * .985, r * .925), (h * .985, r * .915), (h, r * .905), (h, rim * 1.09), (h * 1.03, rim * 1.075), (h * 1.03, rim * 1.045),
                     (h * .98, rim * 1.02), (h * .9, rim * .98)], 0, 40)  # shoulder step, sidewall, rim guard
    q = (r * .905 + rim * 1.09) / 2
    for text, turn in (("ZUKI SPORT", 0), ("325/30 ZR21", PI)):
        def on_wall(x, z):
            a = x / q + turn
            return (side * (h + .0025), side * math.sin(a) * (q + z), math.cos(a) * (q + z))
        lettering(bm, text, .044 if turn == 0 else .024, on_wall, 6 if turn == 0 else 7)
    lathe(bm, O, X, [(-h * .85, rim * .98), (-h * .7, rim * .92), (h * .55, rim * .90), (h * .86, rim * .955), (h * .93, rim * 1.0), (h * .86, rim * 1.01)], 1, 36)
    lathe(bm, O, X, [(h * .93, rim * .985), (h * .965, rim * 1.0), (h * .93, rim * 1.015)], 4, 36)  # bright edge
    disc = 0.054
    lathe(bm, O, X, [(disc - .03, r * .22), (disc - .03, r * .56), (disc, r * .56), (disc, r * .22)], 3, 32)
    for k in range(36):  # drilled
        a, w = 2 * PI * k / 36, r * (.36, .43, .50)[k % 3]
        lathe(bm, (side * (disc + .001), w * math.cos(a), w * math.sin(a)), X, [(0, .0065), (.0002, 0)], 2, 5)
    lathe(bm, O, X, [(disc - .03, r * .24), (disc + .015, r * .22), (disc + .015, 0)], 2, 20)
    face = h * .80
    lathe(bm, O, X, [(disc + .015, r * .13), (face, r * .125), (face + .012, r * .10), (face + .012, 0)], 1, 20)
    lathe(bm, O, X, [(face + .012, r * .062), (face + .022, r * .055), (face + .022, 0)], 4, 12)

    def spoke(a, r0, r1, w0, w1, twist, x0, x1, mi, deep):
        rings = []
        for t in (0, .5, 1):
            q, w, x = r0 + (r1 - r0) * t, (w0 + (w1 - w0) * t) / 2, x0 + (x1 - x0) * t - .014 * math.sin(PI * t)
            b = a + twist * t
            n, u = Vector((0, math.cos(b), math.sin(b))), Vector((0, -math.sin(b), math.cos(b)))
            ex = Vector((side, 0, 0))
            rings.append([n * q - u * w + ex * (x - .010), n * q - u * w * .55 + ex * x, n * q + u * w * .55 + ex * x, n * q + u * w + ex * (x - .010), n * q + u * w * .7 + ex * (x - deep), n * q - u * w * .7 + ex * (x - deep)])
        loft(bm, rings, mi)
    if kind == "shaheen":  # five pairs of blades that open into forks
        for k in range(5):
            a = 2 * PI * k / 5 + PI / 2
            for s in (-1, 1):
                spoke(a + s * .13, r * .10, rim * .56, .036, .034, s * .05, face, face + .004, 1, .035)
                spoke(a + s * .18, rim * .54, rim * .95, .034, .024, s * .22, face + .004, h * .86, 1, .035)
                spoke(a + s * .18, rim * .54, rim * .95, .030, .020, -s * .10, face + .002, h * .85, 1, .03)
    elif kind in SPOKES:
        n, gap, w0, w1, twist = SPOKES[kind]
        for k in range(n):
            for s in ((-1, 1) if gap else (0,)):
                spoke(2 * PI * k / n + PI / 2 + s * gap, r * .10, rim * .95, w0, w1, twist * side, face, h * .86, 1, .035)
    else:  # a fan of twelve, every blade with a polished edge
        for k in range(12):
            a = 2 * PI * k / 12
            spoke(a, r * .10, rim * .95, .030, .060, side * .30, face, h * .86, 1, .035)
            spoke(a - side * .075, r * .20, rim * .95, .006, .010, side * .30, face + .002, h * .865, 4, .02)
    for k in range(5):
        a = 2 * PI * k / 5
        lathe(bm, (side * (face + .006), r * .085 * math.cos(a), r * .085 * math.sin(a)), X, [(0, .009), (.012, .008), (.012, 0)], 2, 6)
    lathe(bm, (side * h * .90, 0, -rim * .90), (side, 0, .5), [(0, .004), (.030, .004), (.032, 0)], 4, 6)  # valve

    def uv(f):
        a0 = math.atan2(f.calc_center_median().z, f.calc_center_median().y)
        out = []
        for v in f.verts:
            a = math.atan2(v.co.z, v.co.y)
            a += 2 * PI * round((a0 - a) / (2 * PI))
            out.append((a * 18 / (2 * PI) * side, v.co.x / width + .5))
        return out
    o = obj(name, bm, M["rubber"], M["rim"], M["trim"], M["disc"], M["chrome"], M["tread"], M["letters"], M["faint"], smooth=32, uv=uv)
    o.location = hub
    return hub, disc


# ---------------- build ----------------
def materials(name, paint, rim, caliper):
    M = dict(paint=mat("Mat_Paint", paint, .25, .4), dark=mat("Mat_ArchLiner", (.006, .006, .007), .9), carbon=mat("Mat_ExposedCarbon", (.016, .017, .02), .32, .3),
             glass=mat("Mat_CanopyGlass", (.012, .018, .03), .05, .3), trim=mat("Mat_TrimDark", (.01, .01, .011), .5), chrome=mat("Mat_Chrome", (.62, .63, .66), .16, 1.0),
             lens=mat("Mat_HeadlightLens", (.02, .022, .028), .06, .4), drl=mat("Mat_HeadlightDRL", (.9, .95, 1.0), .2), tail=mat("Mat_TaillightLED", (.6, .005, .005), .25),
             amber=mat("Mat_Indicator", (.8, .28, .01), .3), rubber=mat("Mat_RubberTire", (.012, .012, .013), .85), disc=mat("Mat_CarbonCeramicRotor", (.10, .10, .11), .45, .4),
             rim=mat("Mat_Rim", rim, .28, .85), caliper=mat("Mat_Caliper", caliper, .35),
             metal=mat("Mat_EngineMetal", (.42, .43, .46), .3, .9), titan=mat("Mat_TitaniumBlued", (.30, .27, .42), .28, .9), second=mat("Mat_SecondTone", (.012, .018, .035), .22, .5),
             tread=mat("Mat_TyreTread", (.012, .012, .013), .9), letters=mat("Mat_TyreLetters", (.75, .75, .72), .7), faint=mat("Mat_TyreSmall", (.05, .05, .052), .8),
             window=mat("Mat_WindowTint", (.012, .016, .022), .04, .2), inside=mat("Mat_InteriorDark", (.05, .05, .056), .75), stitch=mat("Mat_InteriorAccent", paint, .6),
             screen=mat("Mat_Screen", (.02, .25, .45), .3), plate=mat("Mat_PlateWhite", (.75, .75, .72), .5), red=mat("Mat_Badge", (.45, .01, .012), .3))
    texture(M["tread"], name + "_tread", *tread(), bump=1.6)
    texture(M["carbon"], name + "_carbon", weave())
    w = next(n for n in M["window"].node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    w.inputs["Alpha"].default_value = .52
    M["window"].surface_render_method = "BLENDED"
    b = next(n for n in M["screen"].node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    b.inputs["Emission Color"].default_value, b.inputs["Emission Strength"].default_value = (.05, .5, .9, 1), 1.2
    b = next(n for n in M["drl"].node_tree.nodes if n.type == "BSDF_PRINCIPLED")  # the light strips glow
    b.inputs["Emission Color"].default_value = (.85, .93, 1, 1)
    b.inputs["Emission Strength"].default_value = 3.0
    return M


def build(name):
    C = CARS[name]
    wedge = name == "shaheen"
    bpy.ops.wm.read_factory_settings(use_empty=True)
    M = materials(name, C["paint"], (.03, .031, .035) if wedge else (.30, .31, .34), (.85, .55, .01) if wedge else (.01, .12, .5))

    # ---- body and cabin ----
    T = C["body"]
    col = [spline([r[0] for r in T], [r[k] for r in T]) for k in range(1, 12)]
    y0, y1 = T[0][0], T[-1][0]
    n = 54
    ys = sorted({round(y0 + (y1 - y0) * k / n, 4) for k in range(n + 1)} | {round(y0 + .02, 4), round(y0 + .045, 4), round(y1 - .025, 4)})
    half = []
    for y in ys:
        v = [f(y) for f in col]
        pts = [(0, v[1]), (v[0] * .6, v[1])] + [(v[k], v[k + 1]) for k in (0, 2, 4, 6, 8)] + [(0, v[10])]
        half.append(soften(pts, *C["chaikin"]))
    body = obj("Body", shell(half, ys, C["sweep"]), M["paint"], M["dark"], M["second"])
    T = C["cabin"]
    col = [spline([r[0] for r in T], [r[k] for r in T]) for k in range(1, 8)]
    ys = [T[0][0] + (T[-1][0] - T[0][0]) * k / 40 for k in range(41)]
    half = []
    for y in ys:
        v = [f(y) for f in col]
        half.append(soften([(0, v[1])] + [(v[k], v[k + 1]) for k in (0, 2, 4)] + [(0, v[6])], C["chaikin"][0], C["chaikin"][1]))
    cabin = obj("Body_Cabin", shell(half, ys, (0.30, 2.0, 0.0)), M["paint"], M["dark"])
    whole = Skin([body, cabin])  # before the cuts: arch lips and glass follow it
    lo, hi = (min(range(41), key=lambda k: abs(ys[k] - y)) for y in (-.92, .78))
    bm = bmesh.new()
    loft(bm, [[(x * .94, ys[k] + .03, z - (.03 if i > 1 else .20)) for i, (x, z) in enumerate(half[k])] + [(-x * .94, ys[k] + .03, z - (.03 if i > 1 else .20)) for i, (x, z) in reversed(list(enumerate(half[k]))[1:-1])]
              for k in range(lo, hi + 1, 2)])
    cut(cabin, bm, M["dark"])
    bm = bmesh.new()
    loft(bm, [[(x, y, z) for x, z in ((-w, .36), (w, .36), (w, 1.05), (-w, 1.05))] for y, w in ((-.70, .56), (-.45, .67), (.0, .72), (.45, .72), (.74, .66))])
    shelf = bmesh.new()  # dark ledge under the windscreen, where the body would show through
    Skin([body]).panel(shelf, [(-.62, -.80, 2), (-.34, -1.0, 2), (0, -1.06, 2), (.34, -1.0, 2), (.62, -.80, 2)], [(-.64, -.60, 2), (.64, -.60, 2)], TOP, .006, 16, 4)  # shelf under the windscreen
    obj("Interior_Shelf", shelf, M["inside"])
    cut(body, bm, M["dark"])

    fy, fr, fw, ry, rr, rw = C["wheels"]
    WH = {"Wheel_FL": (-1, fy, fr, fw), "Wheel_FR": (1, fy, fr, fw), "Wheel_RL": (-1, ry, rr, rw), "Wheel_RR": (1, ry, rr, rw)}
    det = {k: bmesh.new() for k in ("paint", "carbon", "glass", "trim", "chrome", "lens", "drl", "tail", "amber", "metal", "titan", "second", "wing", "wingc", "window", "inside", "stitch", "screen", "plate", "red", "letters")}
    for s, y, r, w in WH.values():
        R = r + .038
        x0 = 1.03 - w - .10
        bm = bmesh.new()
        loft(bm, [[(s * x, y + R * math.cos(2 * PI * k / 40), r + .012 + R * math.sin(2 * PI * k / 40)) for k in range(40)] for x in (x0, 1.4)])
        cut(body, bm, M["dark"])
        rings = []  # lip round the arch
        for k in range(29):
            a = PI * (-.06 + 1.12 * k / 28)
            pt = lambda q: whole.on((s * 2, y + q * math.cos(a), max(r + .012 + q * math.sin(a), .13)), (-s, 0, 0))
            o_, i_ = pt(R + .030), pt(R + .003)
            if o_ is None or i_ is None:
                continue
            out = Vector((s, 0, 0))
            rings.append([o_ - out * .012, o_ + out * .004, i_ + out * .016, i_ + out * .012 - Vector((0, math.cos(a), math.sin(a))) * .008, i_ - out * .05])
        loft(det["carbon" if wedge else "paint"], rings)
    (shaheen if wedge else sultan)(body, cabin, det, M, whole)

    # ---- wheels and calipers ----
    cal = bmesh.new()
    for key, (s, y, r, w) in WH.items():
        hub, disc = wheel(key, s, y, r, w, (1.0 if y < 0 else 1.025) - (0 if wedge else .015), name, M)
        back = 0 if y < 0 else PI
        rings = []
        for k in range(9):
            a = back + (k / 8 * 2 - 1) * .50
            r1 = r * .60
            r0 = r * (.40 if 0 < k < 8 else .46)
            rings.append([(hub.x + s * (disc + x), y + q * math.cos(a), r + q * math.sin(a)) for q, x in ((r0, -.05), (r1, -.05), (r1, .016), (r1 * .96, .026), (r0, .026))])
        loft(cal, rings)
        q = r * .50
        lettering(cal, "ZUKI", .040, lambda x, z: (hub.x + s * (disc + .0285), y + (q + z) * math.cos(back - s * x / q), r + (q + z) * math.sin(back - s * x / q)), 1)
        for e in (-.40, .40):
            lathe(cal, (hub.x + s * (disc + .024), y + q * math.cos(back + e), r + q * math.sin(back + e)), (s, 0, 0), [(0, .010), (.010, .009), (.010, 0)], 2, 6)
    obj("Caliper", cal, M["caliper"], M["letters"], M["chrome"])
    names = dict(paint="Body_Details", carbon="Carbon", glass="Glass", trim="Trim", chrome="Chrome", lens="Headlight", drl="Headlight_DRL", tail="Taillight", amber="Indicator", metal="EngineMetal",
                 titan="Exhaust", second="SecondTone", wing="Body_Wing", wingc="RW_Carbon", window="Window", inside="Interior", stitch="Interior_Seams", screen="Interior_Screen",
                 plate="Plate", red="Badge", letters="Lettering")
    mats = dict(wing="paint", wingc="carbon")
    for k, bm in det.items():
        if bm.faces:
            obj(names[k], bm, M[mats.get(k, k)])
        else:
            bm.free()
    finish(name)


def common(skin, det, M, whole, cabin, hood, door, window, screen):
    """What both cars share: glass, doors, the inside, wipers, handles, fuel cap."""
    f = Vector((0, .75, -1))
    lift = lambda pts: [(x, y, 1.0) for x, y in pts]  # aimed along f at z = 1
    small = lambda pts: [c + (p - c) * .955 for c in [sum(pts, Vector()) / len(pts)] for p in pts]
    for s in (-1, 1):
        out = small([Vector((s * 2, y, z)) for y, z in window[0] + window[1][::-1]])
        bm = bmesh.new()
        loft(bm, [[(s * x, p.y, p.z) for p in out] for x in (1.3, .40)])
        cut(cabin, bm, M["dark"])
    out = small([Vector(p) for p in lift(screen[0]) + lift(screen[1])[::-1]])
    bm = bmesh.new()
    loft(bm, [[p + f * t for p in out] for t in (-.5, .42)])
    cut(cabin, bm, M["dark"])
    interior(det)
    for s in (-1, 1):
        d = (-s, 0, 0)
        X = lambda pts: [(s * 2, y, z) for y, z in pts]
        whole.panel(det["window"], X(window[0]), X(window[1]), d, .006, 20, 5)
        skin.line(det["trim"], X(door), d, .008, .005, 90)
        whole.line(det["trim"], X(window[0] + window[1][::-1] + window[0][:1]), d, .016, .008, 60, thick=.003)  # rubber seal
    whole.panel(det["window"], lift(screen[0]), lift(screen[1]), f, .006, 18, 12)
    skin.line(det["trim"], [(x, y, 2) for x, y in hood], TOP, .008, .005, 90)
    whole.line(det["trim"], lift(screen[0] + screen[1][::-1] + screen[0][:1]), f, .018, .008, 80, thick=.003)
    a, b, c = (whole.on(p, f, o) for p, o in (((.10, screen[0][2][1] + .03, 1), .012), ((.02, -.55, 1), .022), ((0, -.34, 1), .018)))  # one long wiper
    bar(det["trim"], a, b, .016, .010)
    bar(det["trim"], b, c, .012, .008)
    whole.line(det["trim"], lift([(-.05, -.78), (.02, -.28)]), f, .012, .008, 16, thick=.006)


def interior(det, wheel=None):  # right-hand drive; wheel: where the steering wheel goes if it is to turn in the game
    I, A = det["inside"], det["stitch"]
    S = I if wheel is None else wheel
    loft(I, [[(x, y, z) for y, z in ((-.62, .60), (-.60, .735), (-.46, .765), (-.36, .735), (-.33, .66), (-.40, .50))] for x in (-.62, -.40, 0, .40, .62)])
    box(I, (0, .02, .50), (.20, .95, .20), 0, .75)
    box(det["screen"], (0, -.335, .70), (.17, .012, .085))
    box(det["screen"], (-.36, -.372, .765), (.20, .010, .055))
    for k in range(3):
        lathe(det["chrome"], (0, -.10 + k * .09, .605), (0, 0, 1), [(0, .022), (.015, .020), (.015, 0)], 0, 10)
    c, n = Vector((-.36, -.235, .735)), Vector((0, .92, .38)).normalized()  # steering wheel
    u, v = Vector((1, 0, 0)), n.cross(Vector((1, 0, 0)))
    loft(S, [[c + (u * math.cos(a) + v * math.sin(a)) * (.165 + .014 * math.cos(b)) + n * .014 * math.sin(b) for b in (0, 1.57, 3.14, 4.71)] for a in (2 * PI * k / 20 for k in range(21))], cap=False)
    for a in (0, PI, PI * 1.5):
        bar(S, c, c + (u * math.cos(a) - v * math.sin(a)) * .16, .030, .012)
    lathe(S, c, n, [(-.10, .03), (.0, .045), (.018, .035), (.018, 0)], 0, 12)
    for s in (-1, 1):  # bucket seats
        x = s * .36
        back = [(.42, .42, .22), (.52, .60, .24), (.60, .80, .235), (.655, .93, .15), (.68, 1.0, .10)]
        loft(I, [[(x + dx * w, y + dy, z) for dx, dy in ((-1, -.085), (-.72, -.02), (.72, -.02), (1, -.085), (.9, .06), (-.9, .06))] for y, z, w in back])
        loft(I, [[(x + dx * .23, y, z + dz) for dx, dz in ((-1, .09), (-.7, .01), (.7, .01), (1, .09), (.9, -.08), (-.9, -.08))] for y, z in ((-.06, .50), (.20, .47), (.46, .45))])
        for e in (-.10, .10):
            bar(A, (x + e, .488, .58), (x + e, .605, .88), .020, .008)
        bar(A, (x - .13, .575, .84), (x + .13, .575, .84), .02, .02)
    for s in (-1, 1):  # door cards
        bar(I, (s * .63, -.30, .66), (s * .63, .40, .68), .05, .07)


def extras(skin, det, handle, cap, plate_at, word, badge, plate_text):
    for s in (-1, 1):
        d = (-s, 0, 0)
        y, z = handle
        skin.panel(det["trim"], [(s * 2, y, z - .018), (s * 2, y + .17, z - .010)], [(s * 2, y + .01, z + .018), (s * 2, y + .16, z + .022)], d, .004, 6, 2)
        skin.line(det["paint"], [(s * 2, y + .015, z + .004), (s * 2, y + .13, z + .010)], d, .014, .010, 6, thick=.004)
        skin.panel(det["amber"], [(s * 2, -1.99, .405), (s * 2, -1.88, .42)], [(s * 2, -1.985, .425), (s * 2, -1.88, .44)], d, .005, 4, 1)
    p, q = (skin.on((cap[0], cap[1], 2), TOP, o) for o in (0, .02))  # fuel cap
    n = (q - p).normalized()
    lathe(det["chrome"], p, n, [(-.01, .064), (.006, .064), (.008, .056), (.004, .052)], 0, 20)
    lathe(det["trim"], p, n, [(.004, .052), (.006, .030), (.012, .026), (.012, 0)], 0, 20)
    u = n.orthogonal().normalized()
    v = n.cross(u)
    for k in range(6):
        a = PI * k / 3
        lathe(det["chrome"], p + (u * math.cos(a) + v * math.sin(a)) * .042 + n * .005, n, [(0, .005), (.004, .004), (.004, 0)], 0, 6)
    # name on the tail, plate, badge on the nose
    lettering(det["letters"], word[0], word[2], lambda x, y: skin.on((-x * 1.25, 3, word[1] + y), BACK, .006))
    x, y, z = plate_at
    box(det["trim"], (x, y - .008, z), (.37, .012, .105))
    box(det["plate"], (x, y, z), (.345, .010, .082))
    lettering(det["trim"], plate_text, .070, lambda a, b: (x - a, y + .0065, z + b))
    p, q = (skin.on(badge[0], badge[1], o) for o in (0, .02))
    n = (q - p).normalized()
    lathe(det["chrome"], p, n, [(-.01, .040), (.006, .040), (.009, .035), (.006, .033)], 0, 18)
    lathe(det["red"], p, n, [(.0055, .033), (.0065, 0)], 0, 18)
    u = Vector((1, 0, 0))
    v = n.cross(u).normalized()
    Z = [p + n * .010 + u * a + v * b for a, b in ((-.017, .017), (.017, .017), (-.017, -.017), (.017, -.017))]
    for a, b in ((0, 1), (1, 2), (2, 3)):
        bar(det["chrome"], Z[a], Z[b], .007, .004)


def shaheen(body, cabin, det, M, whole):
    dark = M["dark"]
    # openings: two arrow-shaped mouths, side intakes behind the doors, a tail full of mesh
    for s in (-1, 1):
        pocket(body, dark, [(s * .16, .150), (s * .64, .150), (s * .735, .295), (s * .60, .305), (s * .30, .225)], FRONT, -2.7, -1.93)
        pocket(body, dark, [(.52, .30), (.88, .34), (.93, .62), (.74, .70), (.40, .52)], (1, 0, 0), s * 1.3, s * .76, .85)
        pocket(body, dark, [(s * .30, .47), (s * .84, .49), (s * .88, .64), (s * .74, .70), (s * .30, .70)], BACK, 2.6, 2.16, .92)
    pocket(body, dark, [(-.24, .50), (.24, .50), (.24, .70), (-.24, .70)], BACK, 2.6, 2.2, .92)
    for o in (cabin, body):  # engine bay
        pocket(o, dark, [(-.27, 1.02), (.27, 1.02), (.36, 1.86), (-.36, 1.86)], (0, 0, 1), 1.5, .72, .97)
    skin = Skin([body, cabin])
    common(skin, det, M, whole, cabin,
           hood=[(-.60, -.98), (-.50, -1.60), (-.30, -2.02), (.30, -2.02), (.50, -1.60), (.60, -.98)],
           door=[(-.78, .72), (-.86, .50), (-.70, .20), (.30, .20), (.44, .50), (.40, .76)],
           window=([(-.66, .805), (-.2, .83), (.3, .86), (.66, .905)], [(-.60, .83), (-.16, 1.0), (.2, 1.035), (.62, .98)]),
           screen=([(-.60, -.84), (-.32, -1.06), (0, -1.12), (.32, -1.06), (.60, -.84)], [(-.47, .05), (-.25, -.005), (0, -.02), (.25, -.005), (.47, .05)]))
    for s in (-1, 1):
        d = (-s, 0, 0)
        X = lambda pts: [(s * 2, y, z) for y, z in pts]
        U = lambda pts: [(s * x, y, 2) for x, y in pts]
        # lamps: a black blade with a light strip shaped like a spread wing
        skin.panel(det["lens"], U([(.46, -2.20), (.62, -2.06), (.80, -1.86)]), U([(.50, -2.08), (.66, -1.93), (.86, -1.66)]), TOP, .006, 14, 5)
        skin.line(det["drl"], U([(.50, -2.155), (.63, -2.035), (.80, -1.82)]), TOP, .016, .010, 14, thick=.003)
        for a, b in (((.60, -2.06), (.62, -1.97)), ((.69, -1.96), (.71, -1.86)), ((.77, -1.86), (.80, -1.74))):
            skin.line(det["drl"], U([a, b]), TOP, .013, .010, 5, thick=.003)
        # hood creases and vents
        skin.line(det["paint"], U([(.22, -2.18), (.27, -1.6), (.40, -1.0)]), TOP, .034, .002, 40, thick=.007)
        skin.panel(det["trim"], U([(.34, -1.50), (.40, -1.16)]), U([(.50, -1.52), (.55, -1.12)]), TOP, .004, 8, 4)
        for k in range(4):
            y = -1.45 + k * .085
            skin.line(det["carbon"], U([(.36 + k * .016, y), (.52 + k * .012, y - .015)]), TOP, .030, .010, 4, thick=.004)
        for k in range(4):  # louvres over the front wheels
            skin.line(det["trim"], U([(.76, -1.52 + k * .075), (.92, -1.50 + k * .075)]), TOP, .032, .005, 6)
        # sides: a rising blade over the intake, a carbon sill with a fin
        skin.line(det["paint"], X([(-.66, .45), (-.30, .43), (.30, .47), (.55, .60)]), d, .030, .002, 40, thick=.010)
        skin.panel(det["carbon"], X([(-.94, .125), (.0, .125), (.93, .13)]), X([(-.90, .20), (.0, .19), (.88, .235)]), d, .010, 24, 3)
        lo = [skin.on((s * 2, y, .14), d) for y in (-.92, -.5, 0, .5, .90)]
        loft(det["carbon"], [[p + Vector((-s * .03, 0, z)) for z in (-.012, 0)] + [p + Vector((s * w, 0, z)) for z in (.012, -.004)] for p, w in zip(lo, (.012, .035, .045, .06, .045))])
        for z in (.40, .50):  # vanes in the side intake
            bar(det["carbon"], (s * .90, .52 + (z - .3) * .1, z), (s * .95, .90, z + .05), .05, .014)
        # mirror on a thin arm
        a = skin.on((s * 2, -.52, .80), d) or Vector((s * .87, -.52, .76))
        bar(det["carbon"], a - Vector((s * .05, 0, .01)), (s * 1.0, -.50, .885), .05, .014)
        loft(det["paint"], [[(s * (x + dx), y, .905 + dz) for dx, dz in ((-h, -.6 * h2), (h, -.9 * h2), (h, .6 * h2), (-h, h2))] for x, y, h, h2 in ((1.0, -.61, .035, .015), (1.0, -.56, .075, .038), (1.0, -.46, .085, .045))])
        box(det["chrome"], (s * 1.0, -.457, .905), (.15, .004, .062))
        # tail: three stacked arrows of light, mesh, a fin beside the bumper
        for k in range(3):
            x = .40 + k * .16
            skin_y = 2.33
            pts = [(s * x, skin_y, .745), (s * (x + .085), skin_y, .79), (s * (x + .13), skin_y, .745)]
            for a, b in zip(pts, pts[1:]):
                p, q = (skin.on(v, BACK, .008) for v in (a, b))
                bar(det["tail"], p, q, .022, .020)
        skin.line(det["trim"], [(s * .34, 3, .765), (s * .86, 3, .765)], BACK, .085, .003, 14)
        for k in range(5):
            z = .515 + k * .042
            bar(det["trim"], (s * .30, 2.245, z), (s * .85, 2.20, z), .012, .006)
        for k in range(8):
            x = .34 + k * .068
            bar(det["trim"], (s * x, 2.25, .49), (s * (x + .02), 2.23, .69), .012, .006)
        bar(det["carbon"], (s * .885, 2.30, .33), (s * .90, 2.27, .60), .03, .10)
        # front mouth: a blade splits it, a canard on the corner
        bar(det["carbon"], (s * .24, -2.33, .205), (s * .66, -2.10, .215), .10, .012)
        bar(det["amber"], (s * .64, -2.15, .287), (s * .71, -2.07, .290), .02, .010)
        # buttress from the roof to the tail
        loft(det["paint"], [[(s * (x + dx), y, z + dz) for dx, dz in ((-.045, -.09), (.045, -.12), (.03, .0), (-.03, .012))] for x, y, z in ((.50, .72, 1.075), (.52, 1.0, 1.055), (.56, 1.4, 1.015), (.62, 1.85, .955), (.66, 2.12, .875))])
        # exhausts: one six-sided pair in the middle
        lathe(det["titan"], (s * .105, 2.12, .60), (0, 1, 0), [(0, .05), (.20, .078), (.235, .083), (.235, .070), (.10, .058)], 0, 6)
        lathe(det["trim"], (s * .105, 2.24, .60), (0, 1, 0), [(0, .062), (.001, 0)], 0, 6)
    skin.panel(det["trim"], [(-.15, -3, .150), (.15, -3, .150)], [(-.27, -3, .225), (0, -3, .205), (.27, -3, .225)], FRONT, .005, 12, 3)
    plate(det["carbon"], [(-.72, -2.10, .115), (-.45, -2.36, .115), (0, -2.46, .115), (.45, -2.36, .115), (.72, -2.10, .115), (.80, -1.86, .115), (-.80, -1.86, .115)], (0, 0, 1), .018)  # splitter
    for s in (-1, 1):
        plate(det["carbon"], [(s * .78, -2.10, .11), (s * .84, -1.82, .11), (s * .86, -1.82, .26), (s * .80, -2.02, .22)], (1, 0, 0), .012)
    extras(skin, det, handle=(.12, .665), cap=(.80, 1.02), plate_at=(0, 2.385, .432), word=("SHAHEEN", .795, .060), badge=((0, -2.24, 2), TOP), plate_text="JR 012")
    for s in (-1, 1):
        for wy, wr in ((-1.40, .345), (1.35, .36)):  # bolts round the carbon arches
            for k in range(9):
                a = PI * (.06 + .88 * k / 8)
                p = whole.on((s * 2, wy + (wr + .055) * math.cos(a), wr + .012 + (wr + .055) * math.sin(a)), (-s, 0, 0), .012)
                lathe(det["chrome"], p, (s, 0, 0), [(-.006, .007), (.003, .006), (.004, 0)], 0, 6)
        for x, y in ((.58, -2.02), (.72, -1.86)):  # projector lamps in the blade
            p, q = (skin.on((s * x, y, 2), TOP, o) for o in (.002, .02))
            lathe(det["chrome"], p, q - p, [(0, .030), (.010, .029), (.010, .023)], 0, 14)
            lathe(det["drl"], p, q - p, [(.007, .023), (.009, 0)], 0, 14)
        skin.line(det["trim"], [(s * 2, -1.83, .48), (s * 2, -2.05, .43), (s * 2, -2.20, .33)], (-s, 0, 0), .008, .005, 20)  # bumper joints
        skin.line(det["trim"], [(s * 2, 1.78, .60), (s * 2, 2.05, .62), (s * 2, 2.28, .60)], (-s, 0, 0), .008, .005, 20)
        skin.line(det["trim"], [(s * .70, 1.05, 2), (s * .74, 1.6, 2), (s * .72, 2.15, 2), (s * .30, 2.24, 2)], TOP, .008, .005, 50)  # engine cover
    # air scoop on the roof
    rings = []
    for y, w, h in ((.16, .13, .070), (.30, .145, .078), (.60, .13, .070), (.96, .08, .012)):
        z = whole.on((0, y, 2), TOP).z
        rings.append([(-w, y, z - .02), (-w * .92, y, z + h * .7), (-w * .6, y, z + h), (w * .6, y, z + h), (w * .92, y, z + h * .7), (w, y, z - .02)])
    loft(det["paint"], rings)
    z = whole.on((0, .16, 2), TOP).z
    plate(det["trim"], [(-.108, .158, z + .008), (.108, .158, z + .008), (.10, .158, z + .046), (.066, .158, z + .060), (-.066, .158, z + .060), (-.10, .158, z + .046)], (0, 1, 0), .004)
    lathe(det["amber"], (.52, -2.30, .19), (0, -1, 0), [(0, .012), (.05, .012), (.055, .024), (.065, .024), (.065, .012), (.055, .010)], 0, 12)  # tow eye
    # engine: twelve runners under open slats
    box(det["metal"], (0, 1.45, .87), (.56, .80, .14), 0, .9)
    for s in (-1, 1):
        for k in range(6):
            y = 1.16 + k * .115
            lathe(det["metal"], (s * .05, y, .955), (s, 0, .10), [(0, .026), (.12, .026), (.17, .032), (.17, 0)], 0, 10)
        box(det["paint"], (s * .20, 1.45, .955), (.07, .66, .03), 0, .85)
    for k in range(5):
        y = 1.12 + k * .165
        z = 1.035 - (y - 1.0) * .105
        loft(det["carbon"], [[(x, y + dy, z + dz - .012 * (abs(x) / .3) ** 2) for dy, dz in ((-.055, .022), (.045, -.004), (.045, -.012), (-.055, .010))] for x in (-.35, -.18, 0, .18, .35)])
    bar(det["carbon"], (0, 1.0, 1.045), (0, 1.86, .945), .03, .02)
    # diffuser
    plate(det["carbon"], [(-.72, 1.80, .15), (.72, 1.80, .15), (.76, 2.36, .30), (-.76, 2.36, .30)], (0, 0, 1), .016)
    for x in (-.62, -.38, -.15, .15, .38, .62):
        plate(det["carbon"], [(x, 1.86, .125), (x, 2.42, .20), (x, 2.42, .40), (x, 1.86, .17)], (1, 0, 0), .014)
    # wing on two swan necks
    sec = [(-.5, 0), (-.42, .055), (-.15, .085), (.2, .06), (.5, .012), (.5, -.012), (.1, -.04), (-.3, -.045), (-.46, -.03)]
    loft(det["wing"], [[(f * .90, 2.17 + .05 * abs(f) ** 2 + a * .30, 1.155 - .035 * abs(f) ** 3 + .30 * (b + a * .16)) for a, b in sec] for f in [k / 10 - 1 for k in range(21)]])
    for s in (-1, 1):
        plate(det["wingc"], [(s * .905, 2.02, 1.03), (s * .905, 2.40, 1.05), (s * .905, 2.40, 1.19), (s * .905, 2.10, 1.17)], (1, 0, 0), .014)
        plate(det["wingc"], [(s * .46, 1.98, .86), (s * .46, 2.16, .86), (s * .46, 2.26, 1.12), (s * .46, 2.20, 1.165), (s * .46, 2.10, 1.15)], (1, 0, 0), .016)


def sultan(body, cabin, det, M, whole):
    dark = M["dark"]
    # openings: a wide shield in the middle, two ducts, side intakes in the curve, round-cornered tail
    pocket(body, dark, [(-.20, .20), (.20, .20), (.29, .30), (.25, .46), (.12, .485), (-.12, .485), (-.25, .46), (-.29, .30)], FRONT, -2.7, -2.12, .92)
    for s in (-1, 1):
        pocket(body, dark, [(s * .36, .20), (s * .72, .20), (s * .76, .30), (s * .66, .345), (s * .38, .32)], FRONT, -2.7, -1.9)
        pocket(body, dark, [(.50, .27), (.72, .30), (.86, .52), (.86, .74), (.76, .76), (.66, .56)], (1, 0, 0), s * 1.3, s * .78, .85)
    pocket(body, dark, [(-.70, .46), (.70, .46), (.74, .56), (.68, .625), (-.68, .625), (-.74, .56)], BACK, 2.6, 2.08, .94)
    for o in (cabin, body):
        pocket(o, dark, [(-.26, .98), (.26, .98), (.30, 1.72), (.18, 1.86), (-.18, 1.86), (-.30, 1.72)], (0, 0, 1), 1.5, .72, .97)
    skin = Skin([body, cabin])
    common(skin, det, M, whole, cabin,
           hood=[(-.62, -1.0), (-.56, -1.5), (-.36, -1.98), (.36, -1.98), (.56, -1.5), (.62, -1.0)],
           door=[(-.70, .80), (-.80, .55), (-.68, .21), (.34, .21), (.50, .48), (.46, .80)],
           window=([(-.70, .845), (-.2, .875), (.3, .895), (.72, .935)], [(-.62, .885), (-.25, 1.055), (.2, 1.10), (.45, 1.07), (.70, .985)]),
           screen=([(-.63, -.80), (-.36, -1.01), (0, -1.07), (.36, -1.01), (.63, -.80)], [(-.48, .06), (-.25, -.03), (0, -.055), (.25, -.03), (.48, .06)]))
    skin.panel(det["second"], [(-.40, .16, 2), (0, .08, 2), (.40, .16, 2)], [(-.30, .93, 2), (.30, .93, 2)], TOP, .005, 14, 10)  # roof
    # shield grille: frame and mesh
    fr = [(-.20, .20), (.20, .20), (.29, .30), (.25, .46), (.12, .485), (-.12, .485), (-.25, .46), (-.29, .30)]
    fr = [(p.x, p.y) for p in resample([(x, z, 0) for x, z in fr + fr[:1]], 32)[:-1]]
    frame(det["chrome"], [skin.on((x * 1.05, -3, .335 + (z - .335) * 1.06), FRONT, .004) for x, z in fr], .013)
    for k in range(9):
        x = -.24 + k * .06
        bar(det["trim"], (x, -2.235, .21), (x * .9, -2.225, .475), .007, .007)
    for k in range(6):
        bar(det["trim"], (-.27, -2.235, .23 + k * .045), (.27, -2.235, .23 + k * .045), .007, .007)
    for s in (-1, 1):
        d = (-s, 0, 0)
        X = lambda pts: [(s * 2, y, z) for y, z in pts]
        U = lambda pts: [(s * x, y, 2) for x, y in pts]
        # lamps: three square eyes in a slim black pod, a light line under them
        F = lambda pts: [(s * x, -3, z) for x, z in pts]
        f2 = Vector((0, 1, -1))
        A = lambda pts: [(s * x, y, .55) for x, y in pts]  # aimed along f2 at z = .55
        skin.panel(det["lens"], A([(.42, -2.10), (.62, -2.03), (.80, -1.88)]), A([(.44, -2.01), (.64, -1.93), (.86, -1.72)]), f2, .006, 14, 5)
        skin.line(det["drl"], A([(.425, -2.112), (.62, -2.042), (.805, -1.89)]), f2, .012, .010, 16, thick=.003)
        for x, y in ((.50, -2.025), (.60, -1.985), (.70, -1.915)):
            c = skin.on((s * x, y, .55), f2, .008)
            for q, key in ((.062, "chrome"), (.046, "drl")):
                box(det[key], c + Vector((0, 0, .002 if key == "drl" else 0)), (q, q * .8, .012), 0, .85)
        # hood: two ribs, and a vent behind each front wheel
        skin.line(det["paint"], U([(.20, -2.0), (.24, -1.5), (.34, -.98)]), TOP, .034, .0, 26, thick=.005)
        for k in range(3):
            skin.line(det["trim"], X([(-.90 + k * .035, .40), (-.86 + k * .035, .66)]), d, .016, .005, 8)
        # the sweep: a bright band that leaves the front wheel, runs along the door and climbs over the intake to the roof
        skin.line(det["chrome"], X([(-.93, .335), (-.5, .30), (.0, .30), (.40, .36), (.62, .54), (.72, .72), (.74, .86)]), d, .022, .0, 60, thick=.006)
        skin.panel(det["second"], X([(-.92, .125), (.0, .125), (.90, .13)]), X([(-.93, .32), (-.5, .287), (.0, .287), (.36, .335), (.50, .27), (.90, .27)]), d, .005, 40, 4)
        for z in (.42, .54, .66):
            bar(det["second"], (s * .92, .60 + (z - .42) * .35, z), (s * .95, .84, z + .02), .04, .012)
        # mirror
        a = skin.on((s * 2, -.52, .82), d) or Vector((s * .88, -.52, .80))
        bar(det["second"], a - Vector((s * .05, 0, .01)), (s * .99, -.49, .90), .045, .016)
        loft(det["paint"], [[(s * (.995 + h * math.cos(2 * PI * k / 10)), y, .925 + h * .62 * math.sin(2 * PI * k / 10)) for k in range(10)] for y, h in ((-.62, .01), (-.60, .04), (-.55, .068), (-.47, .08), (-.44, .078))])
        lathe(det["chrome"], (s * .995, -.442, .925), (0, 1, 0), [(0, .046), (.003, .044), (.003, 0)], 0, 14)
        # spine beside the engine, from the roof down to the tail
        loft(det["paint"], [[(s * (x + dx), y, z + dz) for dx, dz in ((-.05, -.10), (.06, -.12), (.045, -.01), (0, .014), (-.04, 0))] for x, y, z in ((.37, .45, 1.13), (.385, .75, 1.135), (.39, 1.05, 1.10), (.385, 1.40, 1.045), (.35, 1.75, .98), (.29, 2.02, .905))])
        # louvres on the haunches
        for k in range(4):
            skin.line(det["trim"], U([(.56, 1.42 + k * .085), (.74, 1.46 + k * .085)]), TOP, .034, .005, 6)
        # exhausts
        for x in (.10, .235):
            lathe(det["titan"], (s * x, 2.05, .385), (0, 1, 0), [(0, .045), (.30, .056), (.335, .062), (.335, .051), (.12, .044)], 0, 18)
            lathe(det["trim"], (s * x, 2.19, .385), (0, 1, 0), [(0, .050), (.001, 0)], 0, 18)
    # tail: one unbroken line of light over a mesh panel
    line = [(-.80, 3, .672), (-.5, 3, .69), (0, 3, .70), (.5, 3, .69), (.80, 3, .672)]
    skin.line(det["trim"], line, BACK, .060, .004, 40)
    skin.line(det["tail"], line, BACK, .022, .010, 40, thick=.005)
    for k in range(23):
        x = -.66 + k * .06
        bar(det["trim"], (x, 2.17 - .06 * abs(x), .465), (x, 2.17 - .06 * abs(x), .62), .007, .007)
    for k in range(4):
        z = .485 + k * .038
        for s in (-1, 1):
            bar(det["trim"], (0, 2.17, z), (s * .69, 2.13, z), .007, .007)
    extras(skin, det, handle=(.14, .690), cap=(.80, 1.02), plate_at=(0, 2.235, .545), word=("SULTAN", .765, .062), badge=((0, -3, .515), FRONT), plate_text="JR 016")
    for s in (-1, 1):
        skin.line(det["trim"], [(s * 2, -1.80, .50), (s * 2, -1.98, .47), (s * 2, -2.12, .38)], (-s, 0, 0), .008, .005, 20)
        skin.line(det["trim"], [(s * 2, 1.79, .58), (s * 2, 1.98, .60), (s * 2, 2.12, .58)], (-s, 0, 0), .008, .005, 20)
        skin.line(det["trim"], [(s * .60, .98, 2), (s * .62, 1.6, 2), (s * .54, 1.92, 2)], TOP, .008, .005, 40)
        skin.line(det["chrome"], [(s * 2, -.72, .795), (s * 2, -.2, .822), (s * 2, .4, .848), (s * 2, .74, .885)], (-s, 0, 0), .012, .004, 40, thick=.003)  # bright line under the windows
        for k in range(4):  # blades in the front ducts
            bar(det["trim"], (s * .38, -2.10 + .02 * k, .215 + k * .028), (s * .72, -2.00 + .02 * k, .215 + k * .028), .05, .006)
    # engine: sixteen runners into two long plenums, a bright brace across
    box(det["metal"], (0, 1.40, .87), (.48, .78, .16), 0, .92)
    for s in (-1, 1):
        lathe(det["metal"], (s * .10, 1.08, 1.0), (0, 1, 0), [(0, 0), (.0, .038), (.02, .046), (.60, .042), (.62, .034), (.62, 0)], 0, 14)
        for k in range(8):
            y = 1.12 + k * .074
            bar(det["titan"], (s * .13, y, 1.0), (s * .215, y, .955), .026, .026)
    for y in (1.16, 1.60):
        bar(det["chrome"], (-.27, y, 1.045 - (y - 1.16) * .09), (.27, y, 1.045 - (y - 1.16) * .09), .022, .014)
    # splitter, diffuser, small lip on the tail
    plate(det["second"], [(-.70, -2.0, .122), (-.42, -2.27, .122), (0, -2.36, .122), (.42, -2.27, .122), (.70, -2.0, .122), (.80, -1.80, .122), (-.80, -1.80, .122)], (0, 0, 1), .018)
    plate(det["second"], [(-.66, 1.80, .16), (.66, 1.80, .16), (.68, 2.32, .32), (-.68, 2.32, .32)], (0, 0, 1), .016)
    for x in (-.56, -.38, .38, .56):
        plate(det["second"], [(x, 1.86, .135), (x, 2.36, .22), (x, 2.34, .43), (x, 1.86, .18)], (1, 0, 0), .014)
    sec = [(-.5, 0), (-.4, .06), (-.1, .09), (.3, .05), (.5, .01), (.5, -.012), (0, -.035), (-.4, -.03)]
    lip = []
    for k in range(17):
        f = k / 8 - 1
        x = f * .72
        z = (skin.on((x, 2.05, 2), TOP) or Vector((x, 2.05, .85))).z
        lip.append([(x, 2.07 - .07 * f * f + a * .24, z + .032 + .24 * (b + a * .10)) for a, b in sec])
    loft(det["wing"], lip)
    for s in (-1, 1):
        bar(det["wingc"], (s * .40, 2.05, .84), (s * .40, 2.06, .92), .02, .10)


# ---------------- check, export, pictures ----------------
def finish(name, long=(4.4, 5.0), high=1.3, most=52000):
    for o in [o for o in bpy.data.objects if o.name.startswith("Body") and len(o.data.materials) > 1]:  # the game polishes everything in a Body node
        bpy.ops.object.select_all(action="DESELECT")
        bpy.context.view_layer.objects.active = o
        o.select_set(True)
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.select_all(action="SELECT")
        bpy.ops.mesh.separate(type="MATERIAL")
        bpy.ops.object.mode_set(mode="OBJECT")
        for q in bpy.context.selected_objects:
            bpy.context.view_layer.objects.active = q
            bpy.ops.object.material_slot_remove_unused()
            q.name = "Liner" if q.data.materials[0].name == "Mat_ArchLiner" else o.name if q == o else q.name
    objs = [o for o in bpy.context.scene.collection.objects if o.type == "MESH"]
    tris, lo, hi = 0, Vector((9, 9, 9)), Vector((-9, -9, -9))
    for o in objs:
        t = sum(len(p.vertices) - 2 for p in o.data.polygons)
        tris += t
        for v in o.data.vertices:
            p = o.matrix_basis @ v.co
            lo, hi = Vector(map(min, lo, p)), Vector(map(max, hi, p))
    size = hi - lo
    print("CAR %s tris=%d L=%.2f W=%.2f H=%.2f ground=%.3f" % (name, tris, size.y, size.x, hi.z, lo.z), {o.name: sum(len(p.vertices) - 2 for p in o.data.polygons) for o in objs})
    assert tris < most and long[0] < size.y < long[1] and size.x < 2.2 and hi.z < high and abs(lo.z) < 0.005
    for o in objs:
        o.select_set(True)
    bpy.ops.export_scene.gltf(filepath=os.path.join(HERE, "..", "assets", name + ".glb"), export_format="GLB", use_selection=True)


def pictures(name, out, zoom=1.0, views=range(6)):
    sc = bpy.context.scene
    for m in bpy.data.materials:  # as the game shows paint
        if m.name == "Mat_Paint":
            b = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
            b.inputs["Coat Weight"].default_value = 1.0
    bm = bmesh.new()
    bm.faces.new([bm.verts.new(p) for p in ((-30, -30, 0), (30, -30, 0), (30, 30, 0), (-30, 30, 0))])
    obj("floor", bm, mat("floor", (.16, .16, .17), .5))
    w = bpy.data.worlds.new("w")
    sc.world = w
    w.use_nodes = True
    bg = next(n for n in w.node_tree.nodes if n.type == "BACKGROUND")
    bg.inputs["Color"].default_value, bg.inputs["Strength"].default_value = (.5, .56, .65, 1), .55
    for pos, size, power in (((0, -2, 5), (1.2, 7), 260), ((-5, 2, 3), (1, 6), 240), ((5, -3, 2.5), (1, 5), 200)):
        l = bpy.data.lights.new("a", "AREA")
        l.shape, l.size, l.size_y, l.energy = "RECTANGLE", *size, power
        lo = bpy.data.objects.new("a", l)
        lo.location, lo.rotation_euler = pos, (Vector((0, 0, .5)) - Vector(pos)).to_track_quat("-Z", "Y").to_euler()
        sc.collection.objects.link(lo)
    cam = bpy.data.cameras.new("c")
    co = bpy.data.objects.new("c", cam)
    sc.collection.objects.link(co)
    sc.camera, sc.render.engine, sc.cycles.samples, sc.cycles.use_denoising = co, "CYCLES", 6, True
    sc.render.resolution_x, sc.render.resolution_y = 720, 400
    sc.view_settings.view_transform = "AgX"
    for k, (pos, at, lens) in enumerate((((-4.2, -5.4, 1.9), (0, 0, .52), 58), ((-3.4, -2.9, .75), (-1.0, -1.38, .42), 70), ((3.4, 5.2, 1.9), (0, .3, .52), 62),
                                         ((-2.6, -2.6, 1.9), (-.1, -.1, .85), 62), ((-.7, 5.0, 1.2), (0, 2.0, .58), 70), ((3.6, 2.4, 2.2), (.4, .9, .8), 60))):
        if k not in views:
            continue
        co.location, cam.lens = pos, lens * zoom
        co.rotation_euler = (Vector(at) - Vector(pos)).to_track_quat("-Z", "Y").to_euler()
        sc.render.filepath = os.path.join(out, "%s_%d.png" % (name, k))
        bpy.ops.render.render(write_still=True)


if __name__ == "__main__":
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    for car in [a for a in args if a in CARS] or CARS:
        build(car)
        if "preview" in args:
            pictures(car, args[args.index("preview") + 1])
