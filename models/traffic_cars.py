# The traffic: light models with everything fine on a texture, after the user's nine sheets of vehicles seen in Pakistan.
#   env -u XDG_RUNTIME_DIR blender -b --factory-startup -P models/traffic_cars.py -- [name...] [preview <folder>]
# Writes assets/traffic/<name>.png (traffic_art.py) and <name>.glb with two meshes: Full, and Far for a long way off.
# scripts/city_cars.gd draws them. UV: the texture; UV2.y: what a lamp is for (OFF, STOP, HEAD, LEFT, RIGHT there); UV2.x: 2.5, 4.5...: part of the
# first, second... wheel, which the shader turns.
# Here x is to the left of the driver, f forward, z up; Blender gets (x, -f, z), which is Godot's +Z forward.
import math
import os
import subprocess
import sys

import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from traffic_specs import CARS, layout  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "assets", "traffic")
OFF, STOP, HEAD, LEFT, RIGHT = range(5)
LIMIT = dict(Full=6500, Far=1100)


class Build:
    def __init__(self, name, far):
        self.l, self.far, self.name = layout(name), far, name
        self.s, self.spec = self.l.s, self.l.s.spec
        self.v, self.f, self.uv, self.lamp, self.hard, self.turns = [], [], [], [], [], []
        self.wheels_made = self.now = 0  # now: number of the wheel being made
        self.bvh = None

    # ---- faces: points (x, f, z) counter-clockwise from outside, pixels of the texture
    def face(self, pts, px, lamp=OFF, hard=False):
        n = len(self.v)
        self.v += [Vector(p) for p in pts]
        self.f.append(tuple(range(n, n + len(pts))))
        self.uv.append([(x / self.l.SIZE, 1 - y / self.l.SIZE) for x, y in px])
        self.lamp.append(lamp)
        self.hard.append(hard)
        self.turns.append(2 * self.now + .5 if self.now else 0)

    def seen(self, pts, view, lamp=OFF, hard=False):  # textured as seen from one side
        ab = dict(side=lambda p: (p[1], p[2]), top=lambda p: (p[1], p[0]), front=lambda p: (p[0], p[2]), rear=lambda p: (p[0], p[2]))[view]
        self.face(pts, [self.l.view(view, *ab(p)) for p in pts], lamp, hard)

    def plain(self, pts, ink, lamp=OFF, hard=True):
        self.face(pts, [self.l.ink(ink)] * len(pts), lamp, hard)

    def box(self, at, size, ink, top=1.0, turn=0.0, hard=True):  # at: middle; top: the upper end is so much smaller; turn: round z
        ca, sa = math.cos(turn), math.sin(turn)
        c = []
        for z in (-1, 1):
            t = top if z > 0 else 1.0
            for x, f in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
                a, b = x * size[0] / 2 * t, f * size[1] / 2 * t
                c.append((at[0] + a * ca - b * sa, at[1] + a * sa + b * ca, at[2] + z * size[2] / 2))
        for q in ((0, 1, 2, 3), (7, 6, 5, 4), (0, 4, 5, 1), (1, 5, 6, 2), (2, 6, 7, 3), (3, 7, 4, 0)):
            self.plain([c[i] for i in q], ink, OFF, hard)

    def tube(self, pts, r, ink, n=6):
        pts, last = [Vector(p) for p in pts], None
        for i, p in enumerate(pts):
            d = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized()
            a = d.cross(Vector((0, 0, 1)) if abs(d.z) < .9 else Vector((1, 0, 0))).normalized()
            b = a.cross(d)
            ring = [p + (a * math.cos(t * math.tau / n) + b * math.sin(t * math.tau / n)) * r for t in range(n)]
            if last:
                for k in range(n):
                    self.plain([last[k], last[(k + 1) % n], ring[(k + 1) % n], ring[k]], ink, OFF, False)
            last = ring

    def wheel(self, x, f, r, w, tile="wheel", n=None, dish=.03):  # x: middle of the tyre; outside towards x
        n = n or (8 if self.far else 14)
        s = 1 if x > 0 else -1
        self.wheels_made += 1
        self.now = self.wheels_made
        ring = lambda q, k: [(q, f + k * r * math.cos(i * math.tau / n) * s, r + k * r * math.sin(i * math.tau / n)) for i in range(n)]  # noqa: E731
        px = lambda k: [self.l.tile(tile, .5 + .5 * k * math.cos(i * math.tau / n), .5 + .5 * k * math.sin(i * math.tau / n)) for i in range(n)]  # noqa: E731
        a, b, c = ring(x - s * w / 2, .94), ring(x + s * (w / 2 - .025), 1.0), ring(x + s * w / 2, .92)
        a2 = ring(x - s * (w / 2 - .025), 1.0)
        for p, q in ([(a, b)] if self.far else [(a, a2), (a2, b)]):
            for i in range(n):
                j = (i + 1) % n
                self.plain([p[i], q[i], q[j], p[j]], "rubber", OFF, False)
        rings = [(b, px(1.0)), (c, px(.92))]
        if not self.far:
            rings += [(ring(x + s * (w / 2 - .004), .70), px(.70)), (ring(x + s * (w / 2 - dish), .60), px(.60))]
        for (p, u), (q, v) in zip(rings, rings[1:]):
            for i in range(n):
                j = (i + 1) % n
                self.face([p[i], q[i], q[j], p[j]], [u[i], v[i], v[j], u[j]])
        p, u = rings[-1]
        self.face(p[::-1], u[::-1])
        if not self.far:  # the inside shows from behind and when it is turned
            self.plain(a, "rubber", OFF, True)
        self.now = 0

    # ---- the body
    def loft(self, half, stations, views, cabin=False, dark=0):  # half(f): half a section; views: per band; the first `dark` bands are the wheel arches
        rows = []
        for f in stations:
            h = half(f)
            rows.append([[(s * x, self.s.bend(x, f, cabin), z) for x, z in h] for s in (1, -1)])
        for a, b in zip(rows, rows[1:]):
            for side in (0, 1):
                for k in range(len(views)):
                    q = [a[side][k], a[side][k + 1], b[side][k + 1], b[side][k]]
                    if (Vector(q[0]) - Vector(q[2])).length < 1e-5 or (Vector(q[1]) - Vector(q[3])).length < 1e-5:
                        continue
                    if not side:
                        q.reverse()
                    q = [p for i, p in enumerate(q) if (Vector(p) - Vector(q[i - 1])).length > 1e-5]
                    if len(q) < 3:
                        continue
                    if k < dark and self.far:
                        continue
                    if k < dark:
                        self.plain(q, "black", OFF, False)
                        continue
                    n = (Vector(q[1]) - Vector(q[0])).cross(Vector(q[2]) - Vector(q[0]))
                    n.normalize()
                    view = views[k]
                    if view == "top" and abs(n.y) > (self.spec.get("steep", .75) if cabin else .75) or view == "side" and abs(n.y) > .80:
                        view = "front" if n.y < 0 else "rear"
                    if view == "bed":
                        view = "top"
                    self.seen(q, view)
        return rows

    def cap(self, row, first, last, view):  # closes an end of the lower body
        for k in range(first, last):
            a, b = [[side[i] for i in (k, k + 1)] for side in row]
            cols = (1, .55, 0, -.55, -1)
            f = lambda c, i: (a[i][0] * c, self.s.bend(a[i][0] * c, self.end), a[i][2])  # noqa: E731
            for c, d in zip(cols, cols[1:]):
                q = [f(d, 0), f(c, 0), f(c, 1), f(d, 1)]
                self.seen(q if view == "front" else q[::-1], view)
        a, b = row  # from the shoulders up to the middle of the top
        q = [p for p in a[last:]] + [p for p in reversed(b[last:-1])]
        self.seen(q if view == "front" else q[::-1], view)

    def stations(self, a, b):
        s, (r, w, ra) = self.s, self.spec["wheel"]
        extra = {f + d for f in self.spec.get("bed", ())[:2] for d in (.004, -.004)}
        out = {round(f, 4) for f, _ in self.spec["wide"] + self.spec["top"] if b <= f <= a} | {a, b}
        steps = 3 if self.far else 8
        for ax in self.spec["axles"]:
            out = {f for f in out if abs(f - ax) >= ra + .02}
            out |= {ax + ra * math.cos(i * math.pi / steps) for i in range(steps + 1)}
            out |= {ax + ra + .004, ax - ra - .004}
        out = sorted((f for f in out | extra if b <= f <= a and not any(0 < abs(f - e) < .03 for e in extra)), reverse=True)
        keep = [out[0]]
        for f in out[1:]:
            near = min(abs(abs(f - ax) - ra) for ax in self.spec["axles"])
            if keep[-1] - f > (.26 if self.far else .035) or near < .01 or f == out[-1] or f in extra:
                keep.append(f)
        return keep

    def shell(self, front=None, back=None):  # lower body and cabin
        s = self.s
        front, back = front or s.front, back or s.back
        rows = self.loft(s.section, self.stations(front, back), ["side"] * 5 + ["top"] * 3, dark=2)
        for row, view, end in ((rows[0], "front", front), (rows[-1], "rear", back)):
            self.end = end
            self.cap(row, 2, 5, view)
        knots = [f for f, _ in self.spec["roof"]]
        if not self.far:  # more of them where the roof bends
            knots = sorted(set(knots + [(a + b) / 2 for a, b in zip(knots, knots[1:]) if a - b > .12]), reverse=True)
        self.loft(s.hood, knots, ["side"] * 3 + ["top"] * 3, cabin=True)
        x, z = s.width / 2 - .32, s.sill(0)
        fl = [(x, front - .3, z), (x, back + .3, z), (-x, back + .3, z), (-x, front - .3, z)]
        self.plain(fl[::-1], "black")
        self.bvh = BVHTree.FromPolygons(self.v, self.f)

    def on(self, p, lift=.004):  # the nearest place on the body
        at, n, _, _ = self.bvh.find_nearest(Vector(p))
        out = Vector(p) - at
        if n.dot(Vector((p[0], 0, 0)) + Vector((0, p[1], 0))) < 0:
            n = -n
        return at + n * lift

    def patch(self, low, high, tile, lamps=(), n=(5, 2), lift=.020, both=True, blink=None):
        # A picture laid on the body between two lines of points (x, f, z), given for the left side from the middle outwards.
        # lamps: (from this share of the width on, what it is); both: the right side too; blink: this row from below is the indicator.
        if self.far:
            n = (max(n[0] // 2, 1), max(n[1] // 3, 1) if blink is None else n[1])

        def along(line, t):
            q = t * (len(line) - 1)
            i = min(int(q), len(line) - 2)
            return Vector(line[i]).lerp(Vector(line[i + 1]), q - i)
        for s in (1, -1) if both else (1,):
            grid = []
            for j in range(n[1] + 1):
                row = []
                for i in range(n[0] + 1):
                    p = along(low, i / n[0]).lerp(along(high, i / n[0]), j / n[1])
                    row.append(self.on((p.x * s, p.y, p.z), lift))
                grid.append(row)
            for j in range(n[1]):
                for i in range(n[0]):
                    q = [(i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1)]
                    lamp = OFF
                    for t, what in lamps:
                        if (i + .5) / n[0] > t:
                            lamp = what
                    if j == blink:
                        lamp = LEFT
                    if lamp == LEFT and s < 0:
                        lamp = RIGHT
                    pts, px = [grid[b][a] for a, b in q], [self.l.tile(tile, a / n[0], b / n[1]) for a, b in q]
                    m = (pts[1] - pts[0]).cross(pts[2] - pts[0])
                    c = (pts[0] + pts[2]) / 2
                    if m.dot(c - Vector((0, c.y * .6, c.z))) > 0:
                        pts.reverse()
                        px.reverse()
                    self.face(pts, px, lamp)

    def plate(self, f, z, back=False, size=(.42, .150), lean=0.0):
        w, h = size[0] / 2, size[1] / 2
        s = -1 if back else 1
        q = [(-w * s, f, z - h), (w * s, f, z - h), (w * s, f + lean, z + h), (-w * s, f + lean, z + h)]
        self.face(q[::-1] if False else q, [self.l.tile("plate", u, v) for u, v in ((0, 0), (1, 0), (1, 1), (0, 1))], OFF, True)

    def mirrors(self, x, f, z, ink="paint", size=(.165, .10, .125)):
        for s in (1, -1):
            if self.far:
                self.box((s * x, f, z), size, ink)
                continue
            a, b, c = size
            ring = lambda k, d: [(s * (x + a / 2 * k * math.cos(t)), f + d, z + c / 2 * k * math.sin(t)) for t in [math.pi / 4 * i + .39 for i in range(8)]]  # noqa: E731
            r = [ring(.45, b * .62), ring(.85, b * .35), ring(1, -b * .1), ring(1, -b * .4)]
            for p, q in zip(r, r[1:]):
                for i in range(8):
                    j = (i + 1) % 8
                    self.plain([p[i], p[j], q[j], q[i]][::-s], ink, OFF, False)
            self.plain(r[0][::s], ink, OFF, False)
            self.plain(r[-1][::-s], "chrome", OFF, True)
            self.box((s * (x - a * .55), f, z - c * .35), (a * .5, b * .6, .04), "black")

    def wheels(self):
        r, w, _ = self.spec["wheel"]
        for f in self.spec["axles"]:
            for s in (1, -1):
                self.wheel(s * (self.s.wide(f) - w / 2 - .012), f, r, w)

    def blinker(self, x, f, z, k):  # an orange cube
        for q in ([(1, 1, -1), (-1, 1, -1), (-1, 1, 1), (1, 1, 1)], [(-1, -1, -1), (1, -1, -1), (1, -1, 1), (-1, -1, 1)], [(1, -1, -1), (1, 1, -1), (1, 1, 1), (1, -1, 1)], [(-1, 1, -1), (-1, -1, -1), (-1, -1, 1), (-1, 1, 1)]):
            self.plain([(x + a * k, f + c * k, z + e * k) for a, c, e in reversed(q)], "orange", LEFT if x > 0 else RIGHT)

    def badge(self, f, z, w, h):
        if self.far:
            return
        for s in (1, -1):
            q = [self.on((s * 1.2, f + s * d * w / 2, z + e * h / 2), .006) for d, e in ((1, -1), (-1, -1), (-1, 1), (1, 1))]
            self.face(q, [self.l.tile("badge", u, v) for u, v in ((0, 0), (1, 0), (1, 1), (0, 1))])

    def block(self, x, f, z, top="black", ends=("front", "rear"), sides="side"):  # a box between two values each, textured as seen from outside
        (x0, x1), (f0, f1), (z0, z1) = x, f, z
        put = lambda pts, how: self.seen(pts, how, OFF, True) if how in self.l.box else self.plain(pts, how)  # noqa: E731
        put([(x1, f1, z0), (x1, f0, z0), (x1, f0, z1), (x1, f1, z1)], sides)
        put([(x0, f0, z0), (x0, f1, z0), (x0, f1, z1), (x0, f0, z1)], sides)
        put([(x0, f1, z0), (x1, f1, z0), (x1, f1, z1), (x0, f1, z1)], ends[0])
        put([(x1, f0, z0), (x0, f0, z0), (x0, f0, z1), (x1, f0, z1)], ends[1])
        put([(x0, f1, z1), (x1, f1, z1), (x1, f0, z1), (x0, f0, z1)], top)
        put([(x0, f0, z0), (x1, f0, z0), (x1, f1, z0), (x0, f1, z0)], "black")

    def blob(self, at, size, ink, tile=None, n=8, m=4):  # a rounded lump; tile: its picture from the side
        if self.far:
            n, m = 6, 3
        def p(i, j):  # noqa: E306
            a, b = i * math.tau / n, j * math.pi / m
            return Vector((at[0] + size[0] / 2 * math.sin(b) * math.cos(a), at[1] + size[1] / 2 * math.sin(b) * math.sin(a), at[2] - size[2] / 2 * math.cos(b)))
        for j in range(m):
            for i in range(n):
                q = [p(i + 1, j), p(i, j), p(i, j + 1), p(i + 1, j + 1)]
                q = q[1:] if j == 0 else q[:3] if j == m - 1 else q
                if tile:
                    self.face(q, [self.l.tile(tile, .5 - (v.y - at[1]) / size[1], .5 + (v.z - at[2]) / size[2]) for v in q])
                else:
                    self.plain(q, ink, OFF, False)

    def flare(self, f, r0, r1, out=.035, n=9):  # black plastic round a wheel arch
        z0 = self.spec["wheel"][0]
        for s in (1, -1):
            x = s * (self.s.wide(f) + out)
            at = lambda r, i, x: (x, f + r * math.cos(-.15 + i * (math.pi + .3) / n), z0 + r * math.sin(-.15 + i * (math.pi + .3) / n))  # noqa: E731
            for i in range(n):
                self.plain([at(r0, i, x), at(r0, i + 1, x), at(r1, i + 1, x), at(r1, i, x)][::s], "black", OFF, False)
                self.plain([at(r1, i, x), at(r1, i + 1, x), at(r1 + .02, i + 1, x - s * out * 2), at(r1 + .02, i, x - s * out * 2)][::s], "black", OFF, False)

    def flaps(self, drop=.13):
        r, w, ra = self.spec["wheel"]
        for f in self.spec["axles"]:
            for s in (1, -1):
                x, y = s * (self.s.wide(f) - .10), f - ra - .005
                self.box((x, y, self.s.sill(y) + .03 - drop / 2), (.17, .012, drop + .06), "black")

    # ---- out
    def mesh(self):
        kind = "Far" if self.far else "Full"
        me = bpy.data.meshes.new(kind)
        me.from_pydata([(p.x, -p.y, p.z) for p in self.v], [], self.f)
        uv, uv2 = me.uv_layers.new(name="UVMap"), me.uv_layers.new(name="Lamp")
        for p, u, lamp, turn in zip(me.polygons, self.uv, self.lamp, self.turns):
            for i, q in zip(p.loop_indices, u):
                uv.data[i].uv = q
                uv2.data[i].uv = (turn, 1 - lamp)  # the exporter writes 1 - v
        for p, hard in zip(me.polygons, self.hard):
            p.use_smooth = not hard
        import bmesh
        b = bmesh.new()
        b.from_mesh(me)
        bmesh.ops.remove_doubles(b, verts=b.verts, dist=.0006)
        b.to_mesh(me)
        b.free()
        me.set_sharp_from_angle(angle=math.radians(52))
        me.materials.append(material(self.name))
        ob = bpy.data.objects.new(kind, me)
        bpy.context.scene.collection.objects.link(ob)
        tris = sum(len(p.vertices) - 2 for p in me.polygons)
        assert tris <= self.spec.get("limit", LIMIT)[kind], "%s %s: %d triangles" % (self.name, kind, tris)
        size = [max(c[i] for c in ((v.co.x, v.co.y, v.co.z) for v in me.vertices)) - min(c[i] for c in ((v.co.x, v.co.y, v.co.z) for v in me.vertices)) for i in range(3)]
        print("TRAFFIC %s %s tris=%d L=%.2f W=%.2f H=%.2f" % (self.name, kind, tris, size[1], size[0], size[2]))
        return ob


def material(name):  # for the previews; the game has its own shader
    if name in bpy.data.materials:
        return bpy.data.materials[name]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    n, link = m.node_tree.nodes, m.node_tree.links.new
    b = next(x for x in n if x.type == "BSDF_PRINCIPLED")
    t = n.new("ShaderNodeTexImage")
    t.image = bpy.data.images.load(os.path.join(OUT, name + ".png"), check_existing=True)
    t.image.alpha_mode = "CHANNEL_PACKED"
    look = n.new("ShaderNodeMapRange")
    look.inputs["From Max"].default_value = .3
    link(t.outputs["Alpha"], look.inputs["Value"])
    mix = n.new("ShaderNodeMix")
    mix.data_type, mix.blend_type = "RGBA", "MULTIPLY"
    inv = n.new("ShaderNodeMath")
    inv.operation = "SUBTRACT"
    inv.inputs[0].default_value = 1
    link(look.outputs[0], inv.inputs[1])
    link(inv.outputs[0], mix.inputs[0])
    link(t.outputs["Color"], mix.inputs[6])
    mix.inputs[7].default_value = (*[c ** 2.2 for c in CARS[name].get("paint", (.86, .86, .84))], 1)
    link(mix.outputs[2], b.inputs["Base Color"])
    rough = n.new("ShaderNodeMapRange")
    for k, v in (("From Min", .55), ("From Max", .95), ("To Min", .18), ("To Max", .8)):
        rough.inputs[k].default_value = v
    link(t.outputs["Alpha"], rough.inputs["Value"])
    link(rough.outputs[0], b.inputs["Roughness"])
    out = next(x for x in n if x.type == "OUTPUT_MATERIAL")  # as in the game, nothing is seen from behind
    see, hole, side = n.new("ShaderNodeMixShader"), n.new("ShaderNodeBsdfTransparent"), n.new("ShaderNodeNewGeometry")
    link(side.outputs["Backfacing"], see.inputs[0])
    link(b.outputs[0], see.inputs[1])
    link(hole.outputs[0], see.inputs[2])
    link(see.outputs[0], out.inputs["Surface"])
    return m


# ---------------- the vehicles ----------------
def nose(b, lamp, grille, plate, rear, back, mirror, aerial=None, badge=None):
    # lamp: corners from the grille outwards, low then high; grille: low and high, half; rear: tail lamp, low then high
    b.shell()
    b.wheels()
    b.patch(lamp[0], lamp[1], "head", [(0, HEAD), (lamp[2], LEFT)], (7, 2))
    if grille:
        low, high = [[(-x, f, z) for x, f, z in reversed(line[1:])] + line for line in grille]
        b.patch(low, high, "grille", (), (6, 2), both=False)
    b.patch(rear[0], rear[1], "tail", [(0, STOP)], (6, 3), .016, blink=1)
    b.plate(*plate)
    b.plate(back[0], back[1], True)
    b.mirrors(*mirror)
    if badge:
        b.badge(*badge)
    if not b.far:
        b.flaps()
        if aerial:
            f, long, x = aerial
            b.tube([(x, f, b.s.roof(f) - .02), (x, f - long * .75, b.s.roof(f) + long * .65)], .004, "black", 3)


def car(b):
    nose(b, ([(.345, 1.95, .555), (.52, 1.92, .545), (.69, 1.80, .55), (.755, 1.58, .62)], [(.365, 1.90, .70), (.54, 1.85, .72), (.68, 1.72, .73), (.735, 1.58, .735)], .66),
         ([(0, 1.97, .55), (.32, 1.95, .56)], [(0, 1.90, .70), (.35, 1.90, .70)]), (1.965, .40),
         ([(.60, -1.93, .57), (.71, -1.88, .57)], [(.62, -1.90, .90), (.70, -1.86, .90)]), (-1.965, .72), (.845, .62, .935), (.10, .30, .42), (.70, .565, .16, .04))


def sedan(b):
    nose(b, ([(.30, 2.33, .60), (.52, 2.28, .60), (.74, 2.10, .64), (.835, 1.72, .76)], [(.32, 2.28, .70), (.54, 2.20, .745), (.73, 1.95, .80), (.80, 1.62, .83)], .84),
         ([(0, 2.36, .585), (.29, 2.34, .60)], [(0, 2.30, .72), (.30, 2.28, .70)]), (2.365, .46),
         ([(.50, -2.33, .78), (.70, -2.28, .78), (.84, -2.0, .84)], [(.52, -2.30, .98), (.70, -2.24, .99), (.81, -1.95, .97)]), (-2.355, .82), (.925, .80, 1.02), None, (1.13, .72, .16, .05))


def fastback(b):
    nose(b, ([(.42, 2.32, .60), (.60, 2.26, .60), (.78, 2.08, .64), (.855, 1.74, .73)], [(.40, 2.27, .70), (.60, 2.19, .74), (.76, 1.98, .77), (.83, 1.66, .80)], .90),
         ([(0, 2.37, .53), (.22, 2.35, .545), (.42, 2.32, .59)], [(0, 2.31, .70), (.22, 2.30, .70), (.42, 2.27, .70)]), (2.375, .38),
         ([(.52, -2.35, .78), (.74, -2.28, .76), (.86, -1.98, .84)], [(.54, -2.32, .95), (.74, -2.24, .96), (.83, -1.95, .94)]), (-2.375, .80), (.94, .82, .985))


def saloon(b):
    nose(b, ([(.40, 2.23, .61), (.56, 2.18, .60), (.73, 2.03, .64), (.80, 1.70, .78)], [(.42, 2.18, .76), (.57, 2.11, .79), (.71, 1.92, .825), (.765, 1.62, .855)], .84),
         ([(0, 2.27, .57), (.38, 2.24, .59)], [(0, 2.21, .75), (.41, 2.18, .75)]), (2.275, .44),
         ([(.56, -2.24, .72), (.72, -2.18, .72), (.80, -1.98, .78)], [(.58, -2.20, 1.0), (.70, -2.13, 1.02), (.77, -1.90, 1.01)]), (-2.255, .82), (.885, .92, 1.03), (-.50, .30, 0))


def hybrid(b):
    nose(b, ([(.42, 2.27, .58), (.58, 2.21, .575), (.74, 2.05, .61), (.83, 1.70, .76)], [(.47, 2.20, .73), (.60, 2.10, .78), (.72, 1.90, .84), (.79, 1.58, .875)], .88),
         ([(0, 2.31, .54), (.40, 2.28, .57)], [(0, 2.25, .69), (.44, 2.22, .69)]), (2.32, .41),
         ([(.60, -2.27, .68), (.74, -2.20, .68), (.82, -2.02, .74)], [(.62, -2.24, 1.03), (.73, -2.16, 1.04), (.78, -2.0, 1.02)]), (-2.315, .80), (.915, .82, 1.03), (-.55, .26, 0), (1.02, .765, .20, .05))


def pickup(b):
    nose(b, ([(.56, 2.61, .90), (.68, 2.55, .89), (.82, 2.35, .92), (.89, 2.12, .98)], [(.60, 2.58, 1.03), (.70, 2.50, 1.07), (.83, 2.28, 1.09), (.88, 2.08, 1.09)], .88), None,
         (2.70, .70), ([(.76, -2.61, .84), (.86, -2.57, .84), (.89, -2.46, .84)], [(.76, -2.61, 1.17), (.86, -2.57, 1.17), (.88, -2.46, 1.17)]), (-2.625, .74),
         (.985, .78, 1.26, "chrome", (.20, .11, .17)), (.28, .20, 0))
    if not b.far:
        for f in b.spec["axles"]:
            b.flare(f, .455, .55)
    t = 3 if b.far else 6
    pipe = [(-.56, 2.60, .46), (-.56, 2.78, .52), (-.50, 2.82, .80), (-.38, 2.82, .90), (.38, 2.82, .90), (.50, 2.82, .80), (.56, 2.78, .52), (.56, 2.60, .46)]
    b.tube(pipe, .036, "chrome", t)
    b.block((-.52, .52), (2.70, 2.76), (.48, .60), "chrome", ("front", "black"), "black")
    for s in (1, -1):
        b.block((s * .93 - .09, s * .93 + .09), (-.93, 1.12), (.40, .455), "black", ("chrome", "chrome"), "chrome")
        if not b.far:
            b.tube([(s * .60, .28, 1.71), (s * .61, .15, 1.795), (s * .61, -.55, 1.81), (s * .60, -.70, 1.76)], .017, "chrome", 4)
        b.tube([(s * .76, -1.02, 1.18), (s * .66, -.98, 1.76), (s * .62, -1.02, 1.79), (s * .70, -1.55, 1.36), (s * .74, -1.75, 1.33), (s * .76, -2.25, 1.33), (s * .78, -2.32, 1.20)], .032, "black", t)
        if not b.far:
            b.box((s * .68, -1.24, 1.42), (.05, .16, .34), "black", .6)
    b.tube([(.62, -1.02, 1.79), (-.62, -1.02, 1.79)], .032, "black", t)
    b.block((-.78, .78), (-2.74, -2.62), (.56, .66), "black", ("black", "chrome"), "chrome")


def van(b):
    nose(b, ([(.40, 1.66, .655), (.565, 1.63, .655)], [(.40, 1.65, .785), (.565, 1.62, .785)], 2), None, (1.705, .43),
         ([(.575, -1.66, .60), (.645, -1.62, .60)], [(.575, -1.66, .84), (.645, -1.62, .84)]), (-1.67, .74), (.775, 1.20, 1.07, "black", (.13, .08, .20)))
    b.block((-.66, .66), (1.55, 1.69), (.33, .53), "black", ("front", "black"), "black")
    b.block((-.66, .66), (-1.73, -1.58), (.33, .47), "black", ("black", "black"), "black")
    if b.far:
        b.block((-.52, .52), (-1.15, .75), (1.72, 1.80), "black", ("black", "black"), "black")
        return
    ring = [(.46, .78), (.54, .70), (.54, -1.12), (.46, -1.20), (-.46, -1.20), (-.54, -1.12), (-.54, .70), (-.46, .78), (.46, .78)]
    for z in (1.735, 1.86):
        b.tube([(x, f, z) for x, f in ring], .014, "black", 4)
    for f in (.55, .30, .05, -.20, -.45, -.70, -.95):
        b.box((0, f, 1.735), (1.06, .035, .015), "black")
    for f in (.70, .24, -.24, -.70, -1.12):
        for s in (1, -1):
            b.box((s * .54, f, 1.797), (.016, .016, .125), "black")
    for s in (1, -1):
        for f in (.42, -.22, -.86):
            b.tube([(s * .54, f, 1.735), (s * .60, f, 1.66), (s * .665, f, 1.53)], .016, "black", 4)


def truck(b):
    b.shell(3.24, .50)
    n = 3 if b.far else 4
    r, w = .475, .24
    for s in (1, -1):
        b.wheel(s * .94, 2.30, r, w)
        b.wheel(s * 1.02, -1.95, r, w)
        if not b.far:
            b.wheel(s * .74, -1.95, r, w, n=10)
            b.box((s * 1.02, -2.52, .56), (.30, .02, .50), "black")
            b.box((s * .94, 1.66, .55), (.26, .02, .36), "black")
        b.patch([(.66, 3.30, 1.04), (.94, 3.22, 1.04)], [(.66, 3.26, 1.30), (.94, 3.18, 1.30)], "head", [(0, HEAD)], (3, 2), both=s < 0) if s < 0 else None
        b.block((s * .86 - .12, s * .86 + .12), (-3.44, -3.42), (.80, .92), "black", ("black", "black"), "black")
        q = [(s * .86 - s * .11, -3.445, .81), (s * .86 + s * .11, -3.445, .81), (s * .86 + s * .11, -3.445, .91), (s * .86 - s * .11, -3.445, .91)]
        b.face(q if s < 0 else q[::-1], [b.l.tile("tail", u, v) for u, v in (((0, 0), (1, 0), (1, 1), (0, 1)) if s < 0 else ((0, 1), (1, 1), (1, 0), (0, 0)))], STOP, True)
        b.blinker(s * 1.0, 2.72, 1.50, .045)
        b.blinker(s * .68, -3.46, .86, .045)
    # bumper, chassis, tank, the boards between the axles
    b.block((-1.10, 1.10), (3.27, 3.42), (.60, .86), "front", ("front", "black"), "wood")
    b.plate(3.435, .74, size=(.46, .17))
    b.block((-.46, .46), (-3.38, .70), (.70, 1.00), "black", ("black", "black"), "black")
    for s in (1, -1):
        b.block(*sorted_x(s * .86, s * 1.06), (-.05, .45), (.56, .96), "green", ("green", "green"), "green")
        b.block(*sorted_x(s * 1.06, s * 1.09), (-1.30, -.15), (.66, 1.02))
        b.block(*sorted_x(s * 1.06, s * 1.09), (-3.40, -2.62), (.66, 1.02))
        b.block(*sorted_x(s * .80, s * 1.14), (.62, 1.55), (.60, .65), "chrome", ("chrome", "chrome"), "chrome")
    # the box: four walls with posts and rails standing proud of the painted boards
    b.block((-1.10, 1.10), (-3.36, .38), (1.02, 1.16), "wood")
    for s in (1, -1):
        b.seen([(s * 1.10, .38, 1.10), (s * 1.10, -3.36, 1.10), (s * 1.10, -3.36, 2.75), (s * 1.10, .38, 2.75)][::s], "side", OFF, True)
        b.plain([(s * 1.05, .38, 1.10), (s * 1.05, -3.36, 1.10), (s * 1.05, -3.36, 2.75), (s * 1.05, .38, 2.75)][::-s], "wood")
        b.block(*sorted_x(s * 1.05, s * 1.13), (-3.40, .42), (2.74, 2.80), "wood", ("wood", "wood"), "wood")
        posts = [.36 - i * .4625 for i in range(9)]
        for f in posts[::4] if b.far else posts:
            b.block(*sorted_x(s * 1.10, s * 1.145), (f - .04, f + .04), (1.02, 2.76), "wood", ("wood", "wood"), "wood")
        for z in () if b.far else (1.44, 1.80, 2.32):
            b.block(*sorted_x(s * 1.10, s * 1.165), (-3.38, .40), (z - .025, z + .025), "wood", ("wood", "wood"), "wood")
        if not b.far:
            for f in (.02, -.32):
                b.tube([(s * 1.20, f, .75), (s * 1.20, f, 2.55), (s * 1.12, f, 2.66)], .018, "wood", 3)
            for i in range(6):
                b.box((s * 1.20, -.15, .95 + i * .28), (.03, .34, .03), "wood")
    b.seen([(1.10, -3.36, 1.10), (-1.10, -3.36, 1.10), (-1.10, -3.36, 2.75), (1.10, -3.36, 2.75)], "rear", OFF, True)
    b.plain([(-1.10, -3.31, 1.10), (1.10, -3.31, 1.10), (1.10, -3.31, 2.75), (-1.10, -3.31, 2.75)], "wood")
    b.plain([(-1.10, .38, 1.10), (1.10, .38, 1.10), (1.10, .38, 2.75), (-1.10, .38, 2.75)], "wood")
    b.plain([(-1.10, .33, 1.10), (1.10, .33, 1.10), (1.10, .33, 2.75), (-1.10, .33, 2.75)][::-1], "wood")
    for f in (-.30, -1.15, -2.0, -2.85):
        k = 5 if b.far else 9
        b.tube([(1.09 * math.cos(i * math.pi / (k - 1)), f, 2.76 + .36 * math.sin(i * math.pi / (k - 1))) for i in range(k)], .032, "wood", n)
    # the crown over the cab
    low, mid = [(1.08, 2.02, 2.50), (1.10, .38, 2.50)], [(1.17, 2.34, 2.98), (1.12, .38, 2.98)]
    for s in (1, -1):
        m = lambda p: (p[0] * s, p[1], p[2])  # noqa: E731
        b.seen([m(p) for p in (low[0], low[1], mid[1], mid[0])][::s], "side", OFF, True)
        b.plain([(s * 1.06, *low[0][1:]), (s * 1.06, *low[1][1:]), (s * 1.08, *mid[1][1:]), (s * 1.12, 2.30, 2.98)][::-s], "wood")
        # the carved bracket under it, beside the cab, and the carved ridge on top
        b.seen([m(p) for p in ((1.09, 1.25, 2.50), (1.09, .38, 2.50), (1.09, .38, 1.75), (1.09, .62, 2.15))][::-s], "side", OFF, True)
        b.plain([m(p) for p in ((1.08, 1.25, 2.50), (1.08, .38, 2.50), (1.08, .38, 1.75), (1.08, .62, 2.15))][::s], "wood")
        ridge = [(2.34, .10), (1.7, .13), (1.1, .09), (.38, .06)]
        for (f, h), (g, k) in zip(ridge, ridge[1:]):
            q = [m(p) for p in ((1.15, f, 2.98), (1.15, g, 2.98), (1.15, g, 2.98 + k), (1.15, f, 2.98 + h))]
            b.seen(q[::s], "side", OFF, True)
            b.plain([(x - s * .012, f, z) for x, f, z in q[::-s]], "wood")
    b.seen([(-1.08, 2.02, 2.50), (1.08, 2.02, 2.50), (1.17, 2.34, 2.98), (-1.17, 2.34, 2.98)], "front", OFF, True)
    b.plain([(-1.08, 2.02, 2.50), (1.08, 2.02, 2.50), (1.08, .38, 2.50), (-1.08, .38, 2.50)][::-1], "red")
    b.plain([(-1.12, 2.30, 2.96), (1.12, 2.30, 2.96), (1.12, .38, 2.80), (-1.12, .38, 2.80)], "wood")
    k = 6 if b.far else 14
    for i in range(k):
        x0, x1 = (-1.17 + 2.34 * j / k for j in (i, i + 1))
        q = [(x0, 2.34, 2.98), (x1, 2.34, 2.98), (x1, 2.38, crest(x1)), (x0, 2.38, crest(x0))]
        b.seen(q, "front", OFF, True)
        b.plain([(x, f - .012, z) for x, f, z in reversed(q)], "wood")
    # the painted band over the windscreen
    band = [(-1.0, 1.34), (-.80, 1.58), (0, 1.70), (.80, 1.58), (1.0, 1.34)]
    for (x0, f0), (x1, f1) in zip(band, band[1:]):
        q = [(x0, f0 - .02, 2.10), (x1, f1 - .02, 2.10), (x1, f1 + .05, 2.36), (x0, f0 + .05, 2.36)]
        b.seen(q, "front", OFF, True)
        b.plain([(x, f - .012, z) for x, f, z in reversed(q)], "red")
    if b.far:
        return
    # mirrors, rods, bells, tassels and chains
    for s in (1, -1):
        b.tube([(s * .99, 2.45, 1.50), (s * 1.14, 2.52, 1.72)], .012, "chrome", 3)
        b.block(*sorted_x(s * 1.06, s * 1.22), (2.50, 2.55), (1.66, 2.02), "red", ("red", "chrome"), "red")
        b.tube([(s * 1.06, 3.36, .86), (s * 1.06, 3.36, 1.72)], .012, "red", 3)
        b.box((s * 1.06, 3.36, 1.74), (.045, .045, .045), "chrome")
        for i, ink in enumerate(("green", "orange", "red", "orange", "green", "black")):
            b.box((s * .98, 2.02, 2.40 - i * .085), (.07 + .012 * i, .07 + .012 * i, .075), ink, .75)
    def bell(x, f, z):  # noqa: E306
        b.tube([(x, f, z), (x, f, z - .07)], .005, "chrome", 3)
        b.box((x, f, z - .11), (.085, .085, .09), "chrome", .5)
    for i in range(9):
        if abs(i - 4) > 0:
            bell(-.80 + i * .20, 2.01, 2.50)
    for i in range(7):
        x = -.96 + i * .32
        bell(x, 3.37, .60)
        if i < 6:
            for d in (.13, .20):
                b.tube([(x, 3.38, .60), (x + .08, 3.38, .60 - d), (x + .24, 3.38, .60 - d), (x + .32, 3.38, .60)], .007, "chrome", 3)
    for s in (1, -1):
        for a, c in ((-1.30, -.15), (-3.40, -2.62)):
            k = int((c - a) / .10)
            for i in range(k + 1):
                f = a + (c - a) * i / k
                b.plain([(s * 1.08, f - .035, .66), (s * 1.08, f + .035, .66), (s * 1.08, f, .55)][::s], "chrome")


def sorted_x(a, c):
    return ((min(a, c), max(a, c)),)


def crest(x):  # the outline of the crown
    t = abs(x) / 1.17
    return 3.06 + .32 * math.cos(t * math.pi / 2) ** 1.3 + (.07 if t < .16 else 0) + .025 * math.cos(t * 14)


def loader(b):
    n = 3 if b.far else 6
    # the motorcycle
    for s in (1, -1):
        b.wheel(s * .023, 1.26, .30, .055, "spoked", 8 if b.far else 16, .012)
        b.wheel(s * .56, -.80, .27, .15)
    for s in (1, -1):
        b.tube([(s * .085, 1.27, .30), (s * .085, 1.06, .92)], .022, "chrome", n)
        b.tube([(s * .03, 1.03, .97), (s * .10, 1.02, 1.02), (s * .30, .88, 1.05), (s * .36, .78, 1.04)], .014, "chrome", 3 if b.far else 4)
        b.tube([(s * .27, .90, 1.05), (s * .37, .765, 1.04)], .021, "black", 3 if b.far else 5)
    arc = [math.radians(a) for a in ((20, 80, 150) if b.far else (15, 45, 75, 105, 135, 165))]
    for a, c in zip(arc, arc[1:]):  # front mudguard
        for r, flip in ((.335, 1), (.325, -1)):
            q = [(x, 1.26 + r * math.cos(t), .30 + r * math.sin(t)) for t, x in ((a, -.06), (a, .06), (c, .06), (c, -.06))]
            b.plain(q[::flip], "chrome", OFF, False)
    b.blob((0, 1.13, .93), (.19, .13, .19), "black")
    k = 6 if b.far else 12
    b.face([(.088 * math.cos(i * math.tau / k), 1.20, .93 + .088 * math.sin(i * math.tau / k)) for i in range(k)], [b.l.tile("head", .5 + .5 * math.cos(i * math.tau / k), .5 + .5 * math.sin(i * math.tau / k)) for i in range(k)], HEAD, True)
    b.plate(1.215, .76, size=(.26, .10))
    b.blob((0, .80, .80), (.27, .50, .27), "paint", "tank")
    b.blob((0, .46, .76), (.27, .46, .16), "black")
    b.box((0, .76, .62), (.05, .56, .05), "black")
    b.box((0, .72, .42), (.20, .30, .24), "grey", .8)
    b.box((0, .80, .60), (.15, .17, .16), "chrome", .85)
    if not b.far:
        for z in (.54, .58, .62, .66):
            b.box((0, .80, z), (.19, .21, .012), "grey")
        for s in (1, -1):
            b.tube([(s * .05, 1.02, .80), (s * .11, .94, .36), (s * .11, .52, .30), (s * .08, .30, .55)], .015, "black", 4)
            b.blob((s * .10, .70, .42), (.07, .19, .19), "chrome")
            b.box((s * .11, .46, .60), (.05, .26, .18), "paint", .8)
            b.box((s * .19, .60, .30), (.16, .05, .03), "black")
            b.blob((s * .06, 1.05, 1.03), (.09, .07, .09), "black", n=6, m=3)
            b.tube([(s * .24, .92, 1.05), (s * .30, .94, 1.20)], .007, "chrome", 3)
            b.box((s * .32, .94, 1.25), (.11, .025, .08), "chrome")
        b.tube([(.11, .86, .52), (.13, .92, .30), (.15, .50, .24), (.17, -.10, .26)], .022, "chrome", 5)
    for s in (1, -1):
        b.blinker(s * .16, 1.12, .90, .032)
        b.blinker(s * .42, -1.55, .565, .032)
    # frame and bed
    b.block((-.30, .30), (-1.40, .35), (.34, .44), "black", ("black", "black"), "black")
    b.tube([(-.56, -.80, .27), (.56, -.80, .27)], .035, "black", n)
    x0, f0, f1, z0, z1 = .63, -1.54, .20, .60, .94
    b.block((-x0, x0), (f0, f1), (.52, .62))
    for s in (1, -1):
        b.block(*sorted_x(s * (x0 - .03), s * x0), (f0, f1), (z0, z1), "paint", ("paint", "paint"))
        b.block(*sorted_x(s * .44, s * .64), (-1.16, -1.14), (.18, .54), "black", ("black", "black"), "black")
        rail = [(s * .615, f1 - .02, z1), (s * .615, f1 - .02, z1 + .13), (s * .615, f1 - .08, z1 + .17), (s * .615, f0 + .08, z1 + .17), (s * .615, f0 + .02, z1 + .13), (s * .615, f0 + .02, z1)]
        b.tube(rail, .021, "orange", n)
        for f in (-.24, -.67, -1.10):
            b.tube([(s * .615, f, z1), (s * .615, f, z1 + .17)], .017, "orange", 3 if b.far else 4)
        b.block(*sorted_x(s * .48, s * .60), (f0 - .02, f0), (.53, .60), "red", ("red", "red"), "red")
        q = [(s * .54 + d * .06, f0 - .025, z) for d, z in ((1, .535), (-1, .535), (-1, .595), (1, .595))]
        b.face(q, [b.l.tile("tail", u, v) for u, v in ((0, 0), (1, 0), (1, 1), (0, 1))], STOP, True)
    b.block((-x0, x0), (f1 - .03, f1), (z0, z1), "paint", ("front", "paint"), "paint")
    b.block((-x0, x0), (f0, f0 + .03), (z0, z1), "paint", ("paint", "rear"), "paint")
    b.seen([(-x0, f1, .625), (x0, f1, .625), (x0, f0, .625), (-x0, f0, .625)], "top", OFF, True)
    b.tube([(-.60, f1, z1), (-.60, f1, 1.20), (-.54, f1, 1.25), (.54, f1, 1.25), (.60, f1, 1.20), (.60, f1, z1)], .022, "paint", n)
    b.box((0, f1 + .05, 1.08), (.32, .07, .34), "black")
    for x in () if b.far else (-.38, .38):
        b.tube([(x, f1, z1), (x, f1, 1.25)], .016, "paint", 4)
    # canopy
    for s in (1, -1):
        b.tube([(s * .56, f1, 1.20), (s * .56, f1, 1.56)], .016, "chrome", n)
        b.tube([(s * .56, f1, 1.38), (s * .54, .50, 1.50), (s * .54, .90, 1.52)], .012, "chrome", 3)
    line = [(1.10, 1.500), (.75, 1.595), (.30, 1.645), (.08, 1.62), (.04, 1.50)]
    for (f, z), (g, y) in zip(line, line[1:]):
        for (x, h), (u, k) in zip(((-.60, -.06), (-.50, 0), (.50, 0)), ((-.50, 0), (.50, 0), (.60, -.06))):
            q = [(x, f, z + h), (u, f, z + k), (u, g, y + k), (x, g, y + h)]
            b.plain(q, "canvas", OFF, False)
            b.plain([(a, c, e - .012) for a, c, e in reversed(q)], "canvas", OFF, False)
    # who drives it
    b.box((0, .42, 1.03), (.36, .22, .50), "cloth", .82)
    b.blob((0, .45, 1.40), (.165, .19, .23), "skin")
    b.blob((0, .435, 1.455), (.18, .20, .16), "black")
    for s in (1, -1):
        t = 3 if b.far else 5
        b.tube([(s * .17, .43, 1.22), (s * .25, .56, 1.02), (s * .30, .80, 1.07)], .045, "cloth", t)
        b.blob((s * .30, .82, 1.07), (.08, .09, .08), "skin", n=5, m=3)
        b.tube([(s * .10, .42, .82), (s * .19, .74, .74), (s * .19, .62, .36)], .065, "cloth", t)
        b.box((s * .19, .66, .33), (.09, .24, .07), "black", .8)


def make(name, far):
    b = Build(name, far)
    globals()[name](b)
    return b.mesh()


def preview(name, folder):
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.samples, sc.cycles.use_denoising = 8, True
    sc.render.resolution_x, sc.render.resolution_y = 800, 500
    sc.view_settings.view_transform = "Standard"
    w = bpy.data.worlds.new("w")
    sc.world = w
    w.use_nodes = True
    w.node_tree.nodes["Background"].inputs[0].default_value = (.42, .47, .55, 1)
    w.node_tree.nodes["Background"].inputs[1].default_value = .55
    bpy.ops.mesh.primitive_plane_add(size=60)
    g = bpy.data.materials.new("floor")
    g.use_nodes = True
    next(x for x in g.node_tree.nodes if x.type == "BSDF_PRINCIPLED").inputs["Base Color"].default_value = (.05, .055, .06, 1)
    bpy.context.object.data.materials.append(g)
    for e, at, size in ((420, (4, -6, 6), 5), (170, (-6, -2, 4), 4), (260, (0, 7, 5), 5)):
        bpy.ops.object.light_add(type="AREA", location=at)
        o = bpy.context.object
        o.data.energy, o.data.size = e, size
        o.rotation_euler = (Vector((0, 0, .5)) - o.location).to_track_quat("-Z", "Y").to_euler()
    bpy.ops.object.camera_add()
    cam = sc.camera = bpy.context.object
    cam.data.lens = 60
    long, high = layout(name).s.length, layout(name).s.height
    bpy.data.objects["Far"].hide_render = True
    d = max(long, high * 2.0)
    for shot, at in (("front", (.86, -1.62, .62)), ("rear", (1.0, 1.55, .62))):
        aim = Vector((0, 0, high * .46))
        cam.location = aim + Vector((at[0] * d, at[1] * d, at[2] * d * .8))
        cam.rotation_euler = (aim - cam.location).to_track_quat("-Z", "Y").to_euler()
        sc.render.filepath = os.path.join(folder, "%s_%s.png" % (name, shot))
        bpy.ops.render.render(write_still=True)


if __name__ == "__main__":
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    folder = args[args.index("preview") + 1] if "preview" in args else None
    names = [a for a in args if a in CARS] or list(CARS)
    subprocess.run(["python3", os.path.join(HERE, "traffic_art.py"), *names], check=True)
    for name in names:
        bpy.ops.wm.read_factory_settings(use_empty=True)
        obs = [make(name, False), make(name, True)]
        bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, name + ".glb"), export_format="GLB", export_materials="NONE", export_yup=True, export_apply=True)
        if folder:
            preview(name, folder)
