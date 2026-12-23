# Original 1980s-style wedge supercar, built from code.  blender -b -P models/retro_gt.py
# Shape, details, one 2048 baked texture, export to assets/retro_gt.glb. Blender front = -Y (glTF / Godot +Z). Ground at z = 0.
import math
import os
import bmesh
import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree

HERE = os.path.dirname(os.path.abspath(__file__))
WHEELS = {"Wheel_FL": (-1, -1.38, 0.33, 0.26), "Wheel_FR": (1, -1.38, 0.33, 0.26),  # side, y, radius, width
          "Wheel_RL": (-1, 1.32, 0.35, 0.32), "Wheel_RR": (1, 1.32, 0.35, 0.32)}
HALF_W = 0.975

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene


def mat(name, color, rough=0.5, metal=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    b.inputs["Base Color"].default_value = (*color, 1)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    return m


PAINT = mat("Mat_Paint", (0.16, 0.004, 0.006), 0.55, 0.15) # flat faces flash white in Godot if glossier
GLASS = mat("Mat_CanopyGlass", (0.012, 0.018, 0.03), 0.06, 0.3)
DARK = mat("Mat_ArchLiner", (0.006, 0.006, 0.006), 0.9)
RUBBER = mat("Mat_RubberTire", (0.012, 0.012, 0.012), 0.85)
BRONZE = mat("Mat_BronzeRim", (0.23, 0.12, 0.045), 0.35, 0.9)
STEEL = mat("Mat_BrakeDisc", (0.25, 0.26, 0.27), 0.35, 0.9)
CALIPER = mat("Mat_RedCaliper", (0.35, 0.01, 0.005), 0.4)
TRIM = mat("Mat_TrimDark", (0.01, 0.01, 0.011), 0.55)
CHROME = mat("Mat_Chrome", (0.55, 0.56, 0.58), 0.18, 1.0)
LENS = mat("Mat_HeadlightLens", (0.75, 0.78, 0.8), 0.1, 0.2)
AMBER = mat("Mat_Indicator", (0.8, 0.28, 0.01), 0.3)
TAIL = mat("Mat_TaillightLED", (0.45, 0.004, 0.004), 0.25)


def obj(name, bm, *mats):
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    o = bpy.data.objects.new(name, me)
    for m in mats:
        me.materials.append(m)
    scene.collection.objects.link(o)
    return o


def loft(bm, rings):
    vr = [[bm.verts.new(p) for p in r] for r in rings]
    n = len(rings[0])
    for a, b in zip(vr, vr[1:]):
        for i in range(n):
            bm.faces.new((a[i], a[(i + 1) % n], b[(i + 1) % n], b[i]))
    bm.faces.new(vr[0])
    bm.faces.new(vr[-1])


def bevel(o, width, segments=2):
    m = o.modifiers.new("bevel", "BEVEL")
    m.width, m.segments, m.limit_method, m.angle_limit = width, segments, "ANGLE", math.radians(25)


# ---- body: y, half width, sill z, shoulder z, centre deck z, fender z (flat top over the wheels) ----
STATIONS = [(-2.25, 0.80, 0.23, 0.36, 0.37, 0.37), (-1.98, 0.92, 0.17, 0.55, 0.47, 0.53),
            (-1.68, 0.96, 0.16, 0.73, 0.54, 0.72), (-1.38, 0.975, 0.16, 0.78, 0.59, 0.765),
            (-1.08, 0.96, 0.16, 0.76, 0.65, 0.745), (-0.75, 0.945, 0.16, 0.71, 0.69, 0.70),
            (0.00, 0.915, 0.16, 0.73, 0.74, 0.74), (0.70, 0.955, 0.16, 0.82, 0.77, 0.80),
            (1.32, 0.975, 0.17, 0.88, 0.80, 0.86), (1.90, 0.970, 0.24, 0.85, 0.81, 0.84),
            (2.23, 0.935, 0.34, 0.82, 0.79, 0.81)]


def ring(y, w, zlo, zs, zt, zf):
    half = [(w * 0.84, zlo), (w * 0.985, zlo + 0.09), (w, (zlo + zs) * 0.5), (w * 0.975, zs - 0.07),
            (w * 0.88, zs), (w * 0.66, zf), (w * 0.54, zt)]
    pts = [(0, zlo)] + half + [(0, zt)]
    pts += [(-x, z) for x, z in reversed(half)]
    return [(x, y, z) for x, z in pts]


bm = bmesh.new()
loft(bm, [ring(*s) for s in STATIONS])
body = obj("Body", bm, PAINT, DARK)

# wheel arches: cut from the outside only, so the middle of the car stays closed
for name, (side, y, r, width) in WHEELS.items():
    bm = bmesh.new()
    inner = HALF_W - width - (0.07 if y < 0 else 0.09)
    seg = 28
    rings = [[(side * x, y + (r + 0.055) * math.cos(a), r + (r + 0.055) * math.sin(a))
              for a in (2 * math.pi * i / seg for i in range(seg))] for x in (inner, 1.3)]
    loft(bm, rings)
    cutter = obj("cut_" + name, bm, DARK)
    mod = body.modifiers.new(name, "BOOLEAN")
    mod.operation, mod.object, mod.solver = "DIFFERENCE", cutter, "EXACT"
    mod.material_mode = "TRANSFER"
    cutter.hide_render = cutter.hide_viewport = True
bevel(body, 0.022)


# ---- cabin: glass house, red roof panel, two sail fins down to the tail ----
def cabin_ring(y, wb, wt, zb, zt):
    return [(wb, y, zb), (wt, y, zt), (-wt, y, zt), (-wb, y, zb)]


bm = bmesh.new()
loft(bm, [cabin_ring(-0.82, 0.70, 0.685, 0.66, 0.69), cabin_ring(-0.02, 0.73, 0.54, 0.70, 1.075),
          cabin_ring(0.55, 0.73, 0.55, 0.73, 1.085), cabin_ring(0.98, 0.66, 0.50, 0.77, 0.93)])
bevel(obj("Glass", bm, GLASS), 0.03)

bm = bmesh.new()
loft(bm, [cabin_ring(-0.05, 0.555, 0.53, 1.055, 1.095), cabin_ring(0.57, 0.565, 0.54, 1.062, 1.105)])
bevel(obj("Roof", bm, PAINT), 0.015)

bm = bmesh.new()
for s in (-1, 1):
    a = [(s * 0.74, 0.45, 0.74), (s * 0.55, 0.50, 1.09), (s * 0.80, 1.78, 0.835), (s * 0.80, 1.78, 0.80)]
    b = [(p[0] - s * 0.09, p[1], p[2]) for p in a]
    loft(bm, [a, b])
bevel(obj("Body_Sails", bm, PAINT), 0.018)

# ---- rear wing ----
bm = bmesh.new()


def box(x0, x1, pts):  # extrude a (y, z) outline across x
    loft(bm, [[(x, y, z) for y, z in pts] for x in (x0, x1)])


box(-0.92, 0.92, [(1.86, 1.085), (1.95, 1.115), (2.24, 1.150), (2.24, 1.115), (1.95, 1.080)])
for s in (-1, 1):
    box(s * 0.92, s * 0.965, [(1.82, 0.99), (1.90, 1.13), (2.27, 1.15), (2.27, 0.99)])
    box(s * 0.60, s * 0.66, [(1.88, 0.78), (2.03, 1.09), (2.16, 1.10), (2.08, 0.78)])
bevel(obj("Body_Wing", bm, PAINT), 0.012)


# ---- wheels: grooved tyre, bronze rim with 6 spokes, brake disc; origin at the hub centre. Calipers stay still ----
def lathe(bm, profile, seg, mi, closed=True):  # revolve (x, radius) points around the X axis
    vr = [[bm.verts.new((x, r * math.cos(2 * math.pi * i / seg), r * math.sin(2 * math.pi * i / seg))) for x, r in profile]
          for i in range(seg)]
    n = len(profile)
    for i in range(seg):
        for k in range(n if closed else n - 1):
            f = bm.faces.new((vr[i][k], vr[i][(k + 1) % n], vr[(i + 1) % seg][(k + 1) % n], vr[(i + 1) % seg][k]))
            f.material_index = mi


def prism(bm, pts, x0, x1, mi):  # extrude a (y, z) outline along X
    before = set(bm.faces)
    loft(bm, [[(x, y, z) for y, z in pts] for x in (x0, x1)])
    for f in set(bm.faces) - before:
        f.material_index = mi


calipers = bmesh.new()
for name, (side, y, r, width) in WHEELS.items():
    bm = bmesh.new()
    h, rim = width / 2, r * 0.68
    tyre = [(-h, rim), (-h, r * 0.88), (-h * 0.82, r * 0.975), (-h * 0.55, r), (-h * 0.45, r * 0.962), (-h * 0.34, r),
            (-h * 0.06, r), (h * 0.06, r * 0.962), (h * 0.18, r), (h * 0.34, r), (h * 0.45, r * 0.962), (h * 0.55, r),
            (h * 0.82, r * 0.975), (h, r * 0.88), (h, rim), (h * 0.7, rim * 0.93), (-h * 0.7, rim * 0.93)]
    lathe(bm, tyre, 40, 0)
    o = side * h
    face = lambda d: o - side * d  # d metres inwards from the outer face
    lathe(bm, [(face(0.0), rim * 1.0), (face(-0.012), rim * 0.95), (face(0.0), rim * 0.86), (face(0.09), rim * 0.84),
               (face(0.09), rim * 0.93)], 40, 1)  # polished lip and barrel
    lathe(bm, [(face(0.075), r * 0.54), (face(0.095), r * 0.54), (face(0.095), r * 0.2), (face(0.075), r * 0.2)], 32, 3)  # disc
    lathe(bm, [(face(0.01), 0.0), (face(-0.012), r * 0.07), (face(0.0), r * 0.17), (face(0.1), r * 0.2), (face(0.1), 0.0)], 20, 1, False)
    for k in range(6):
        a = 2 * math.pi * k / 6 + (0 if side < 0 else math.pi / 6)
        d, n = Vector((math.cos(a), math.sin(a))), Vector((-math.sin(a), math.cos(a)))
        prism(bm, [d * r * 0.15 + n * 0.038, d * rim * 0.87 + n * 0.022, d * rim * 0.87 - n * 0.022, d * r * 0.15 - n * 0.038],
              face(0.035), face(0.004), 1)
        nut = d * r * 0.115
        prism(bm, [(nut.x + 0.011 * math.cos(t), nut.y + 0.011 * math.sin(t)) for t in (0, 1.57, 3.14, 4.71)],
              face(0.0), face(-0.016), 2)
    w = obj(name, bm, RUBBER, BRONZE, DARK, STEEL)
    hub = Vector((side * (HALF_W - width / 2 - 0.035), y, r))
    w.location = hub
    # caliper: a red arc over the back of the disc, between disc and spokes
    arc = [math.radians(v) for v in (-42, -21, 0, 21, 42)]
    outline = [(hub.y + r * 0.60 * math.cos(a), hub.z + r * 0.60 * math.sin(a)) for a in arc]
    outline += [(hub.y + r * 0.36 * math.cos(a), hub.z + r * 0.36 * math.sin(a)) for a in reversed(arc)]
    loft(calipers, [[(hub.x + face(d), py, pz) for py, pz in outline] for d in (0.05, 0.105)])
obj("Caliper", calipers, CALIPER)

# ---- details, laid onto the body by ray casting ----
deps = bpy.context.evaluated_depsgraph_get()
TREE = BVHTree.FromObject(body, deps)


def on(p, d, off=0.006):  # drop point p along direction d onto the body, lifted a little off the surface
    d = Vector(d).normalized()
    hit, nor, _, _ = TREE.ray_cast(Vector(p) - d * 3.0, d)
    if hit is None:
        return Vector(p)
    return hit + (nor if nor.dot(d) < 0 else -nor) * off


TOP, FRONT, BACK = (0, 0, -1), (0, 1, 0), (0, -1, 0)


def ribbon(bm, pts, d, width=0.009, off=0.005, steps=10):  # a thin strip following the surface through pts
    path = [Vector(a).lerp(Vector(b), k / steps) for a, b in zip(pts, pts[1:]) for k in range(steps)] + [Vector(pts[-1])]
    dv = Vector(d).normalized()
    hits = [on(p, dv, off) for p in path]
    prev = None
    for i, h in enumerate(hits):
        t = (hits[min(i + 1, len(hits) - 1)] - hits[max(i - 1, 0)]).normalized()
        sideways = t.cross(-dv).normalized() * width / 2
        cur = (bm.verts.new(h + sideways), bm.verts.new(h - sideways))
        if prev:
            bm.faces.new((prev[0], prev[1], cur[1], cur[0]))
        prev = cur


def patch(bm, corners, d, off=0.008, n=6):  # a filled four-corner panel wrapped onto the surface
    a, b, c, e = map(Vector, corners)
    grid = [[bm.verts.new(on(a.lerp(b, u / n).lerp(e.lerp(c, u / n), v / n), d, off)) for u in range(n + 1)] for v in range(n + 1)]
    for v in range(n):
        for u in range(n):
            bm.faces.new((grid[v][u], grid[v][u + 1], grid[v + 1][u + 1], grid[v + 1][u]))


def bar(bm, a, b, w=0.012, h=0.012):  # a straight square rod between two points
    a, b = Vector(a), Vector(b)
    t = (b - a).normalized()
    u = t.cross(Vector((0, 0, 1)) if abs(t.z) < 0.9 else Vector((1, 0, 0))).normalized() * w / 2
    v = t.cross(u).normalized() * h / 2
    loft(bm, [[p + u + v, p - u + v, p - u - v, p + u - v] for p in (a, b)])


def box3(bm, c, sx, sy, sz):
    c = Vector(c)
    loft(bm, [[c + Vector((x, y, z)) for x, z in ((-sx, -sz), (sx, -sz), (sx, sz), (-sx, sz))] for y in (-sy, sy)])


trim, paint, chrome, lens, amber, tail = (bmesh.new() for _ in range(6))

for s in (-1, 1):
    d = (-s, 0, 0)
    X = s * 1.2
    # door: shut lines, handle
    ribbon(trim, [(X, -0.72, 0.68), (X, -0.66, 0.26), (X, 0.40, 0.26), (X, 0.56, 0.68)], d)
    ribbon(trim, [(X, -0.72, 0.68), (X, 0.56, 0.70)], d, 0.007)
    patch(trim, [(X, 0.20, 0.62), (X, 0.38, 0.625), (X, 0.38, 0.66), (X, 0.20, 0.655)], d, 0.012, 2)
    # side intake behind the door, with three body-colour strakes
    patch(trim, [(X, 0.62, 0.40), (X, 0.98, 0.44), (X, 1.02, 0.70), (X, 0.50, 0.66)], d, 0.006, 8)
    for z in (0.47, 0.545, 0.62):
        ribbon(paint, [(X, 0.55 + (0.66 - z) * 0.2, z), (X, 1.0, z + 0.02)], d, 0.026, 0.022)
    # lower sill
    ribbon(trim, [(X, -0.93, 0.21), (X, 0.88, 0.21)], d, 0.075, 0.008, 24)
    # headlights (rectangular pop-up lids with lenses) and front indicators
    ribbon(trim, [(s * 0.42, -1.96, 2), (s * 0.74, -1.96, 2), (s * 0.74, -1.74, 2), (s * 0.42, -1.74, 2), (s * 0.42, -1.96, 2)], TOP, 0.012)
    patch(lens, [(s * 0.45, -2.14, 2), (s * 0.72, -2.14, 2), (s * 0.72, -2.02, 2), (s * 0.45, -2.02, 2)], TOP, 0.01)
    patch(amber, [(s * 0.50, -3, 0.285), (s * 0.70, -3, 0.285), (s * 0.70, -3, 0.335), (s * 0.50, -3, 0.335)], FRONT, 0.01, 3)
    # bonnet vents and rear fender vents
    for k in range(5):
        y = -1.36 + k * 0.075
        patch(trim, [(s * 0.16, y, 2), (s * 0.40, y + 0.02, 2), (s * 0.40, y + 0.052, 2), (s * 0.16, y + 0.032, 2)], TOP, 0.007, 3)
    for k in range(4):
        y = 1.38 + k * 0.085
        ribbon(trim, [(s * 0.68, y, 2), (s * 0.84, y, 2)], TOP, 0.028, 0.007, 4)
    # door mirror
    bar(trim, (s * 0.80, -0.60, 0.73), (s * 0.89, -0.56, 0.82), 0.03, 0.03)
    box3(paint, (s * 0.895, -0.55, 0.85), 0.072, 0.05, 0.042)
    box3(chrome, (s * 0.895, -0.497, 0.85), 0.058, 0.004, 0.03)
    # window frames and pillars
    bar(trim, (s * 0.70, -0.825, 0.66), (s * 0.685, -0.82, 0.692), 0.03, 0.03)
    bar(trim, (s * 0.69, -0.82, 0.692), (s * 0.543, -0.02, 1.078), 0.035, 0.022)
    bar(trim, (s * 0.732, -0.02, 0.705), (s * 0.737, 0.50, 0.735), 0.014, 0.02)
    bar(trim, (s * 0.745, 0.10, 0.715), (s * 0.556, 0.16, 1.07), 0.03, 0.012)
# bonnet and engine-cover shut lines
ribbon(trim, [(-0.50, -0.90, 2), (-0.46, -1.62, 2), (0.46, -1.62, 2), (0.50, -0.90, 2)], TOP)
ribbon(trim, [(-0.50, 1.05, 2), (-0.50, 1.80, 2), (0.50, 1.80, 2), (0.50, 1.05, 2)], TOP)
for k in range(6):  # engine louvres
    y = 1.14 + k * 0.10
    ribbon(trim, [(-0.40, y, 2), (0.40, y, 2)], TOP, 0.045, 0.012, 12)
# wipers
bar(trim, (-0.45, -0.755, 0.735), (-0.02, -0.60, 0.805), 0.012, 0.014)
bar(trim, (0.05, -0.755, 0.735), (0.48, -0.60, 0.805), 0.012, 0.014)
# front intake and splitter
patch(trim, [(-0.42, -3, 0.262), (0.42, -3, 0.262), (0.42, -3, 0.335), (-0.42, -3, 0.335)], FRONT, 0.008, 10)
box3(trim, (0, -2.20, 0.20), 0.80, 0.055, 0.014)
# black rear panel with a mesh of thin bars
patch(trim, [(-0.86, 3, 0.50), (0.86, 3, 0.50), (0.86, 3, 0.775), (-0.86, 3, 0.775)], BACK, 0.006, 16)
for k in range(8):
    ribbon(chrome, [(-0.33, 3, 0.52 + k * 0.034), (0.33, 3, 0.52 + k * 0.034)], BACK, 0.005, 0.012)
for k in range(17):
    x = -0.33 + k * 0.04125
    ribbon(chrome, [(x, 3, 0.52), (x, 3, 0.758)], BACK, 0.005, 0.012, 3)


def ring_y(bm, x, y0, y1, z, r_out, r_in, seg=20):  # a short round tube pointing backwards
    prof = [(y0, r_in), (y0, r_out), (y1, r_out), (y1, r_in)]
    vr = [[bm.verts.new((x + r * math.cos(2 * math.pi * i / seg), y, z + r * math.sin(2 * math.pi * i / seg))) for y, r in prof]
          for i in range(seg)]
    for i in range(seg):
        for k in range(4):
            bm.faces.new((vr[i][k], vr[i][(k + 1) % 4], vr[(i + 1) % seg][(k + 1) % 4], vr[(i + 1) % seg][k]))


def disc_y(bm, x, y, z, r, seg=20):
    bm.faces.new([bm.verts.new((x + r * math.cos(2 * math.pi * i / seg), y, z + r * math.sin(2 * math.pi * i / seg))) for i in range(seg)])


rear_y = on((0.6, 3, 0.64), BACK, 0).y
for x in (-0.70, -0.49, 0.49, 0.70):  # four round tail lamps
    ring_y(chrome, x, rear_y - 0.02, rear_y + 0.028, 0.64, 0.098, 0.082)
    disc_y(tail, x, rear_y + 0.022, 0.64, 0.083)
    ring_y(tail, x, rear_y + 0.02, rear_y + 0.034, 0.64, 0.05, 0.035)
for x in (-0.22, 0.0, 0.22):  # three exhausts
    ring_y(chrome, x, 2.02, 2.262, 0.315, 0.062, 0.047)
    disc_y(trim, x, 2.20, 0.315, 0.048)
box3(trim, (0, 2.10, 0.27), 0.55, 0.09, 0.02)  # rear valance

obj("Trim", trim, TRIM)
obj("Body_Details", paint, PAINT)
obj("Chrome", chrome, CHROME)
obj("Headlight", lens, LENS)
obj("Indicator", amber, AMBER)
obj("Taillight", tail, TAIL)

# ---- apply modifiers, one UV atlas, bake paint wear into one 2048 texture ----
for o in list(scene.collection.objects):
    if o.name.startswith("cut_"):
        continue
    bpy.context.view_layer.objects.active = o
    for m in list(o.modifiers):
        bpy.ops.object.modifier_apply(modifier=m.name)
for o in list(scene.collection.objects):
    if o.name.startswith("cut_"):
        bpy.data.objects.remove(o)
meshes = list(scene.collection.objects)
for o in meshes:
    o.select_set(True)
bpy.context.view_layer.objects.active = body
bpy.ops.object.mode_set(mode="EDIT")
bpy.ops.mesh.select_all(action="SELECT")
bpy.ops.uv.smart_project(angle_limit=math.radians(66), island_margin=0.002)
bpy.ops.object.mode_set(mode="OBJECT")

atlas = bpy.data.images.new("retro_gt_albedo", 2048, 2048)
DUST = (0.23, 0.15, 0.08, 1)


def wear_nodes(m):  # colour = base, plus road dust low down and fine scratches along the car
    nt = m.node_tree
    N, L = nt.nodes, nt.links
    bsdf = next(n for n in N if n.type == "BSDF_PRINCIPLED")
    base = tuple(bsdf.inputs["Base Color"].default_value)
    dusty = {"Mat_Paint": 0.75, "Mat_RubberTire": 0.3, "Mat_BronzeRim": 0.3, "Mat_TrimDark": 0.35}.get(m.name, 0.0)
    pos = N.new("ShaderNodeNewGeometry").outputs["Position"]

    def math_(op, a, b):
        n = N.new("ShaderNodeMath")
        n.operation, n.use_clamp = op, True
        for i, v in enumerate((a, b)):
            if isinstance(v, (int, float)):
                n.inputs[i].default_value = v
            else:
                L.new(v, n.inputs[i])
        return n.outputs[0]

    def noise(scale, stretch=(1, 1, 1)):
        mp = N.new("ShaderNodeMapping")
        mp.inputs["Scale"].default_value = stretch
        L.new(pos, mp.inputs["Vector"])
        n = N.new("ShaderNodeTexNoise")
        n.inputs["Scale"].default_value, n.inputs["Detail"].default_value = scale, 6
        L.new(mp.outputs[0], n.inputs["Vector"])
        return n.outputs["Fac"]

    def mix(a, b, fac):
        n = N.new("ShaderNodeMix")
        n.data_type = "RGBA"
        col = [i for i in n.inputs if i.type == "RGBA"]
        if isinstance(a, tuple):
            col[0].default_value = a
        else:
            L.new(a, col[0])
        col[1].default_value = b
        L.new(fac, n.inputs[0])
        return next(o for o in n.outputs if o.type == "RGBA")

    sep = N.new("ShaderNodeSeparateXYZ")
    L.new(pos, sep.inputs[0])
    low = math_("MULTIPLY", math_("SUBTRACT", 0.62, sep.outputs["Z"]), 2.4)  # strongest near the sills
    clump = math_("MULTIPLY", math_("SUBTRACT", noise(9), 0.35), 3.0)
    film = math_("MULTIPLY", math_("SUBTRACT", noise(2.2), 0.45), 0.6)
    color = mix(base, DUST, math_("MULTIPLY", math_("ADD", math_("MULTIPLY", low, clump), film), dusty))
    if m.name == "Mat_Paint":
        streak = math_("MULTIPLY", math_("SUBTRACT", noise(1.0, (14, 2.0, 90)), 0.70), 14.0)
        where = math_("MULTIPLY", math_("SUBTRACT", noise(3.5), 0.52), 6.0)
        color = mix(color, (0.55, 0.3, 0.28, 1), math_("MULTIPLY", streak, where))
    emit = N.new("ShaderNodeEmission")
    L.new(color, emit.inputs["Color"])
    out = next(n for n in N if n.type == "OUTPUT_MATERIAL")
    L.new(emit.outputs[0], out.inputs["Surface"])
    target = N.new("ShaderNodeTexImage")
    target.image = atlas
    N.active = target
    return bsdf, out, target


used = {m for o in meshes for m in o.data.materials}
built = {m: wear_nodes(m) for m in used}
scene.render.engine = "CYCLES"
scene.cycles.samples = 4
scene.render.bake.margin = 8
bpy.ops.object.bake(type="EMIT")
atlas.filepath_raw = os.path.join(HERE, "retro_gt_albedo.png")
atlas.file_format = "PNG"
atlas.save()
atlas.pack()
for m, (bsdf, out, tex) in built.items():  # plain glTF-friendly material: Principled with the baked atlas
    nt = m.node_tree
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    nt.links.new(bsdf.outputs[0], out.inputs["Surface"])
    for n in list(nt.nodes):
        if n not in (bsdf, out, tex):
            nt.nodes.remove(n)

# ---- report ----
deps = bpy.context.evaluated_depsgraph_get()
tris, lo, hi = 0, Vector((9, 9, 9)), Vector((-9, -9, -9))
for o in scene.collection.objects:
    if o.hide_render:
        continue
    e = o.evaluated_get(deps)
    me = e.to_mesh()
    me.calc_loop_triangles()
    tris += len(me.loop_triangles)
    for v in me.vertices:
        p = o.matrix_world @ v.co
        lo = Vector(map(min, lo, p))
        hi = Vector(map(max, hi, p))
    e.to_mesh_clear()
size = hi - lo
print(f"REPORT tris={tris} size L={size.y:.2f} W={size.x:.2f} H={hi.z:.2f} ground={lo.z:.3f}")
assert tris < 40000 and abs(size.y - 4.5) < 0.1 and abs(size.x - 1.95) < 0.04 and abs(hi.z - 1.15) < 0.02
assert all(o.name in {w.name for w in scene.collection.objects} for o in [body])
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(HERE, "retro_gt.blend"))
for o in scene.collection.objects:
    o.select_set(True)
bpy.ops.export_scene.gltf(filepath=os.path.join(HERE, "..", "assets", "retro_gt.glb"), export_format="GLB", use_selection=True)

# ---- preview renders (not saved into the .blend) ----
bm = bmesh.new()
for p in [(-30, -30), (30, -30), (30, 30), (-30, 30)]:
    bm.verts.new((*p, 0))
bm.faces.new(bm.verts)
obj("floor", bm, mat("floor", (0.22, 0.22, 0.23), 0.8))
world = bpy.data.worlds.new("w")
scene.world = world
world.use_nodes = True
bg = next(n for n in world.node_tree.nodes if n.type == "BACKGROUND")
bg.inputs["Color"].default_value = (0.55, 0.6, 0.68, 1)
bg.inputs["Strength"].default_value = 0.7
for rot, power in [((50, 0, -35), 3.0), ((60, 0, 140), 1.6)]:
    l = bpy.data.lights.new("sun", "SUN")
    l.energy, l.angle = power, math.radians(20)
    lo_ = bpy.data.objects.new("sun", l)
    lo_.rotation_euler = [math.radians(v) for v in rot]
    scene.collection.objects.link(lo_)
cam = bpy.data.cameras.new("cam")
co = bpy.data.objects.new("cam", cam)
scene.collection.objects.link(co)
scene.camera = co
scene.render.engine = "CYCLES"
scene.cycles.samples = 32
scene.render.resolution_x, scene.render.resolution_y = 1280, 720
for name, pos, lens, ortho in [("1_front34", (4.6, -5.6, 2.2), 62, 0), ("2_side", (10, 0, 0.6), 0, 5.2),
                               ("3_rear34", (-4.4, 5.6, 2.2), 62, 0), ("4_top", (0, 0.001, 10), 0, 5.2)]:
    co.location = pos
    target = Vector((0, 0, 0.55 if name != "4_top" else 0))
    co.rotation_euler = (target - Vector(pos)).to_track_quat("-Z", "Y").to_euler()
    if name == "4_top":
        co.rotation_euler = (0, 0, math.radians(90))  # nose to the left
    cam.type = "ORTHO" if ortho else "PERSP"
    if ortho:
        cam.ortho_scale = ortho
    else:
        cam.lens = lens
    scene.render.filepath = os.path.join(HERE, "renders", name + ".png")
    bpy.ops.render.render(write_still=True)
