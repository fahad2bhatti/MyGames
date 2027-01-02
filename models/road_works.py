# What stands at the road works of LONG DRIVE: a bulldozer, two workers, a barrier and a heap of earth.
#   env -u XDG_RUNTIME_DIR blender -b --factory-startup -P models/road_works.py [-- preview <folder>]
# Writes assets/road_works.glb; scripts/road_works.gd places and moves them, its shader reads:
# UV.x 1: a lamp. UV.y: 1 the arm that waves the flag, 0.5 the upper body that digs. UV2.y 1: a shoe of the track, UV2.x: which way it runs, 0..1 of a turn.
# Here x is to the left of the driver, f forward, z up; Blender gets (x, -f, z), which is Godot's +Z forward.
import math
import os
import random
import sys

import bmesh
import bpy
from mathutils import Vector

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "road_works.glb")
YELLOW, DARK, STEEL, GLASS = (.80, .40, .02), (.030, .029, .028), (.20, .19, .18), (.035, .055, .065)
EARTH, RED, WHITE, AMBER = (.20, .125, .065), (.62, .03, .02), (.78, .77, .73), (1.0, .36, .02)
SKIN, ORANGE, LIME = (.30, .15, .08), (.90, .20, .02), (.62, .72, .06)
rng = random.Random(5)


class Model:
    def __init__(self, name):
        self.name, self.bm = name, bmesh.new()
        self.col = self.bm.verts.layers.float_color.new("Color")
        self.uv = [self.bm.loops.layers.uv.new(n) for n in ("UVMap", "UV2")]

    def hull(self, pts, col, soft=.0, lamp=0, swing=0., shoe=None):  # every part is convex; soft: m cut off its edges
        part = bmesh.new()
        for p in pts:
            part.verts.new((p[0], -p[1], p[2]))
        out = bmesh.ops.convex_hull(part, input=part.verts)
        bmesh.ops.delete(part, geom=[v for v in {*out["geom_interior"], *out["geom_unused"]} if isinstance(v, bmesh.types.BMVert)], context="VERTS")
        bmesh.ops.dissolve_limit(part, angle_limit=.02, verts=part.verts, edges=part.edges)
        if soft:
            bmesh.ops.bevel(part, geom=part.edges[:], offset=soft, segments=1, affect="EDGES", clamp_overlap=True)
        bmesh.ops.recalc_face_normals(part, faces=part.faces)
        new = {}
        for v in part.verts:
            new[v] = self.bm.verts.new(v.co)
            new[v][self.col] = (*col, 1)
        for f in part.faces:
            g = self.bm.faces.new([new[v] for v in f.verts])
            for lo in g.loops:
                lo[self.uv[0]].uv = (lamp, 1 - swing)  # the export turns v round
                lo[self.uv[1]].uv = (shoe or 0., 0. if shoe is not None else 1.)
        part.free()

    def box(self, at, size, col, soft=.02, **more):
        self.hull([[at[k] + s[k] * size[k] / 2 for k in range(3)] for s in ((a, b, c) for a in (-1, 1) for b in (-1, 1) for c in (-1, 1))], col, soft, **more)

    def side(self, x0, x1, profile, col, soft=.03, **more):  # profile: (f, z), pulled from x0 to x1
        self.hull([(x, f, z) for x in (x0, x1) for f, z in profile], col, soft, **more)

    def rod(self, a, b, r, col, r2=None, n=8, flat=1., **more):  # flat: so much less deep than wide
        a, b = Vector(a), Vector(b)
        d = (b - a).normalized()
        u = d.cross(Vector((0, 1, 0)) if abs(d.y) < .9 else Vector((1, 0, 0))).normalized()
        w = d.cross(u)
        self.hull([p + (u * math.cos(k * math.tau / n) + w * math.sin(k * math.tau / n) * flat) * q for p, q in ((a, r), (b, r if r2 is None else r2)) for k in range(n)], col, **more)

    def ball(self, at, r, col, **more):
        self.hull([(at[0] + r[0] * math.sin(a) * math.cos(b), at[1] + r[1] * math.sin(a) * math.sin(b), at[2] + r[2] * math.cos(a))
                   for a in (k * math.pi / 6 for k in range(7)) for b in (k * math.tau / 10 for k in range(10))], col, **more)

    def done(self, mud=0., high=1.):  # mud: how much of it at the foot, none from `high` m up
        for v in self.bm.verts:
            k = mud * max(0., 1 - v.co.z / high) * rng.uniform(.6, 1.1)
            worn = rng.uniform(.93, 1.04)
            v[self.col] = (*(min((c * (1 - k) + e * k) * worn, 1.) for c, e in zip(v[self.col][:3], EARTH)), 1)
        me = bpy.data.meshes.new(self.name)
        self.bm.to_mesh(me)
        me.materials.append(material())
        me.shade_smooth()
        me.set_sharp_from_angle(angle=math.radians(38))
        me.color_attributes.active_color = me.color_attributes["Color"]
        me.color_attributes.render_color_index = 0  # the one that is exported
        ob = bpy.data.objects.new(self.name, me)
        bpy.context.collection.objects.link(ob)
        print("%-10s %5d triangles" % (self.name, sum(len(p.vertices) - 2 for p in me.polygons)))
        return ob


def material():
    m = bpy.data.materials.get("Works")
    if not m:
        m = bpy.data.materials.new("Works")
        m.use_nodes = True
        bsdf = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
        bsdf.inputs["Roughness"].default_value = .6
        c = m.node_tree.nodes.new("ShaderNodeVertexColor")
        c.layer_name = "Color"
        m.node_tree.links.new(c.outputs["Color"], bsdf.inputs["Base Color"])
    return m


def track(b, s):  # round a sprocket (high, behind) and an idler, along the ground between them
    x = s * 1.06
    path, back, front, r = [], (-1.28, .50), (1.28, .46), .40
    path += [(f, .06) for f in (1.28, -1.28)]
    path += [(back[0] - r * math.sin(a), back[1] - r * 1.1 * math.cos(a)) for a in (k * math.pi / 8 for k in range(1, 9))]
    path += [(front[0] + r * math.sin(a), front[1] + r * math.cos(a)) for a in (k * math.pi / 8 for k in range(8))]
    run = [0.]
    for p, q in zip(path, path[1:] + path[:1]):
        run.append(run[-1] + math.dist(p, q))
    many = round(run[-1] / PITCH)
    for k in range(many):
        at = run[-1] * k / many
        i = next(j for j in range(len(path)) if run[j + 1] > at)
        p, q = path[i], path[(i + 1) % len(path)]
        t = (at - run[i]) / (run[i + 1] - run[i])
        m, a = (p[0] + (q[0] - p[0]) * t, p[1] + (q[1] - p[1]) * t), math.atan2(q[1] - p[1], q[0] - p[0])
        ca, sa = math.cos(a), math.sin(a)
        put = lambda u, w: (m[0] + u * ca - w * sa, m[1] + u * sa + w * ca)  # noqa: E731  w > 0: inwards... turned below
        out = 1 if sa * (m[0]) - ca * (m[1] - .45) > 0 else -1
        b.side(x - .26, x + .26, [put(u, w * out) for u in (-.076, .076) for w in (-.02, .02)], STEEL, 0, shoe=(a / math.tau) % 1)
        b.side(x - .26, x + .26, [put(u, w * -out) for u in (-.016, .016) for w in (.0, .055)], (.30, .28, .26), 0, shoe=(a / math.tau) % 1)
    b.side(x - .13, x + .13, [(-1.2, .20), (1.2, .20), (1.2, .62), (-1.2, .66)], DARK, 0)
    b.side(x + s * .12, x + s * .19, [(-.95, .36), (1.05, .36), (1.05, .56), (-.95, .60)], YELLOW, .02)
    for f, z, r2, col in ((*back, .33, STEEL), (*front, .33, STEEL), *((f, .20, .12, STEEL) for f in (-.85, -.43, 0, .43, .85)), (0, .74, .08, STEEL)):
        b.rod((x - .17, f, z), (x + .17, f, z), r2, col, n=12)
        b.rod((x + s * .17, f, z), (x + s * .205, f, z), r2 * .45, YELLOW, n=8)


PITCH = .17


def bulldozer():
    b = Model("Bulldozer")
    for s in (-1, 1):
        track(b, s)
        b.side(s * .80, s * 1.34, [(-1.45, .97), (.15, .97), (.15, 1.02), (-1.45, 1.02)], YELLOW, .015)  # fender
        b.box((s * 1.06, .45, .99), (.5, .5, .03), DARK, 0)
        for z in (1.50, 1.62, 1.74):  # louvres of the engine
            b.box((s * .475, .95, z - .35), (.02, .70, .05), DARK, 0)
        b.rod((s * .36, .55, 1.15), (s * .74, 1.95, .62), .055, STEEL, n=8)  # lifting rams
        b.rod((s * .34, .40, 1.21), (s * .55, 1.25, .88), .085, YELLOW, n=10)
        b.rod((s * .47, 1.53, 1.36), (s * .47, 1.58, 1.36), .075, WHITE, n=10, lamp=0)  # headlamps
        b.rod((s * .47, 1.40, 1.36), (s * .47, 1.53, 1.36), .095, DARK, n=10)
    b.side(-.55, .55, [(-1.35, .45), (1.35, .45), (1.35, .85), (-1.35, .95)], DARK, .03)  # belly
    b.side(-.46, .46, [(-.05, .85), (1.45, .80), (1.45, 1.44), (1.34, 1.52), (-.05, 1.60)], YELLOW, .045)  # bonnet
    b.side(-.38, .38, [(1.44, .88), (1.49, .88), (1.49, 1.38), (1.44, 1.38)], DARK, .0)  # grille
    for z in (.98, 1.09, 1.20, 1.31):
        b.box((0, 1.50, z), (.70, .02, .03), STEEL, 0)
    b.rod((.20, .62, 1.50), (.20, .62, 2.10), .055, DARK, n=10)  # exhaust, with a bent end
    b.rod((.20, .62, 2.08), (.20, .50, 2.24), .055, DARK, n=10)
    b.rod((-.22, .85, 1.48), (-.22, .85, 1.74), .085, DARK, n=10)
    b.side(-.80, .80, [(-1.50, .92), (-.05, .92), (-.05, 1.22), (-1.50, 1.30)], YELLOW, .04)  # floor of the cab and the tank behind it
    b.side(-.66, .66, [(-1.58, 1.0), (-1.18, 1.0), (-1.18, 1.72), (-1.54, 1.68)], YELLOW, .05)
    for s in (-1, 1):
        for f, lean in ((-.10, -.10), (-1.16, .04)):
            b.hull([(s * .68 + dx, f + df + (lean if z > 2 else 0), z) for z in (1.2, 2.52) for dx in (-.04, .04) for df in (-.04, .04)], DARK, .008)
        b.side(s * .70, s * .66, [(-.14, 1.26), (-1.12, 1.26), (-1.10, 1.52), (-.16, 1.52)], YELLOW, .01)  # half a door; the window is open
    b.side(-.82, .82, [(.02, 2.50), (-1.32, 2.50), (-1.26, 2.63), (-.06, 2.63)], YELLOW, .035)  # roof
    b.hull([(x, f, z) for x in (-.63, .63) for f, z in ((-1.16, 1.75), (-1.19, 1.75), (-1.10, 2.48), (-1.13, 2.48))], GLASS, 0)
    for x in (-.5, .5):
        b.box((x, .04, 2.56), (.20, .06, .11), WHITE, .01)
    b.rod((-.45, -.75, 2.62), (-.45, -.75, 2.67), .09, DARK, n=10)
    b.rod((-.45, -.75, 2.67), (-.45, -.75, 2.82), .075, AMBER, .06, n=10, lamp=1)
    # who drives it
    b.box((0, -.86, 1.42), (.52, .50, .14), DARK, .03)
    b.box((0, -1.08, 1.72), (.50, .12, .55), DARK, .04)
    b.rod((0, -.84, 1.46), (0, -.86, 1.98), .17, ORANGE, .20, n=10, flat=.7)
    for s in (-1, 1):
        b.rod((s * .10, -.80, 1.50), (s * .13, -.38, 1.50), .085, (.16, .19, .24), n=8)
        b.rod((s * .22, -.84, 1.92), (s * .30, -.58, 1.68), .055, (.16, .19, .24), n=7)
        b.rod((s * .30, -.58, 1.68), (s * .30, -.32, 1.70), .045, SKIN, n=7)
        b.rod((s * .30, -.30, 1.40), (s * .30, -.32, 1.76), .018, DARK, n=6)
    head(b, -.84, 2.09)
    # a ripper behind
    b.box((0, -1.78, .78), (1.1, .16, .18), YELLOW, .02)
    for s in (-1, 1):
        b.side(s * .40 - .05, s * .40 + .05, [(-1.5, .62), (-1.80, .72), (-1.80, .84), (-1.5, .88)], YELLOW, .01)
        b.side(s * .36 - .04, s * .36 + .04, [(-1.74, .86), (-1.86, .86), (-1.84, .44), (-1.66, .30)], STEEL, .01)
    b.done(.55, 1.3)

    b = Model("Blade")  # its zero is where its arms turn, at f = .1, z = .5
    rows = [(1.92 + .20 * ((k - 3.2) / 3.2) ** 2, -.36 + k * 1.12 / 6) for k in range(7)]  # hollow
    for (f0, z0), (f1, z1) in zip(rows, rows[1:]):
        b.side(-1.42, 1.42, [(f0, z0), (f0 - .05, z0), (f1, z1), (f1 - .05, z1)], STEEL if z0 < -.3 else YELLOW, 0)
    for s in (-1, 1):
        b.side(s * 1.42, s * 1.46, rows + [(1.86, -.36), (1.86, .76)], YELLOW, 0)
        b.side(s * 1.36 - .05, s * 1.36 + .05, [(.0, -.10), (.0, .06), (1.90, -.22), (1.90, -.02)], YELLOW, .015)
        b.side(s * .74 - .06, s * .74 + .06, [(1.84, -.02), (1.92, -.02), (1.92, .26), (1.84, .26)], DARK, 0)
    b.box((0, 1.86, .30), (2.7, .08, .12), YELLOW, .01)
    b.side(-1.44, 1.44, [(2.10, -.45), (2.13, -.45), (2.10, -.33), (2.06, -.33)], (.42, .41, .40), 0)  # the cutting edge, bright from the work
    b.done(.5, .5)


def head(b, f, z, **more):
    b.rod((0, f, z - .22), (0, f, z - .08), .055, SKIN, n=8, **more)
    b.ball((0, f + .01, z), (.088, .105, .125), SKIN, **more)
    b.ball((0, f + .065, z - .055), (.062, .055, .065), (.035, .025, .02), **more)  # beard
    b.hull([(x * math.cos(a), f + 1.15 * x * math.sin(a), z + h) for x, h in ((.125, .035), (.125, .07), (.10, .13), (.05, .165)) for a in (k * math.tau / 12 for k in range(12))], (.85, .56, .02), **more)
    b.box((0, f + .14, z + .043), (.18, .10, .018), (.85, .56, .02), .0, **more)


def worker(name, cloth, dig):
    b = Model(name)
    up = dict(swing=.5) if dig else {}
    for s in (-1, 1):
        step = .14 * s if dig else .02 * s
        b.rod((s * .10, 0, .92), (s * .115, step * .8, .50), .115, cloth, .10, n=8)
        b.rod((s * .115, step * .8, .52), (s * .12, step, .09), .10, cloth, .075, n=8)
        b.box((s * .12, step + .05, .05), (.10, .27, .10), DARK, .02)
    b.rod((0, 0, .62), (0, 0, 1.00), .215, cloth, .185, n=12, flat=.72)  # the skirt of his kameez
    b.rod((0, 0, .98), (0, .02, 1.26), .185, ORANGE, .215, n=12, flat=.68, **up)
    b.rod((0, .02, 1.25), (0, .02, 1.45), .215, ORANGE, .15, n=12, flat=.68, **up)
    b.rod((0, .01, 1.07), (0, .012, 1.12), .203, LIME, .206, n=12, flat=.70, **up)
    for s in (-1, 1):
        b.hull([(s * .115 + dx, f, z) for dx in (-.025, .025) for f, z in ((.145, 1.13), (.155, 1.13), (.155, 1.28), (.165, 1.28), (.11, 1.43), (.12, 1.43))], LIME, 0, **up)
    for s in (-1, 1):
        b.ball((s * .195, .02, 1.385), (.075, .075, .075), cloth, **up)
    head(b, .02, 1.60, **up)
    if dig:  # both hands on the shovel
        for s, hand in ((-1, (-.06, .42, 1.06)), (1, (.05, .62, .78))):
            elbow = (s * .30, .18, 1.10 if s < 0 else 1.06)
            b.rod((s * .215, .02, 1.38), elbow, .062, cloth, .052, n=8, **up)
            b.rod(elbow, hand, .048, SKIN, .036, n=8, **up)
        b.rod((-.10, .28, 1.25), (.12, .95, .36), .018, (.34, .20, .09), n=6, **up)
        b.hull([(.13 + x, f, z) for x, f, z in ((-.12, .93, .38), (.12, .93, .38), (-.13, 1.12, .14), (.13, 1.12, .14), (0, 1.18, .07), (0, .95, .33))], STEEL, 0, **up)
    else:
        b.rod((-.215, .02, 1.38), (-.27, -.02, 1.12), .062, cloth, .052, n=8)
        b.rod((-.27, -.02, 1.12), (-.25, .06, .86), .048, SKIN, .036, n=8)
        arm = dict(swing=1.)
        b.rod((.215, .02, 1.39), (.45, .08, 1.30), .062, cloth, .052, n=8, **arm)
        b.rod((.45, .08, 1.30), (.66, .14, 1.42), .048, SKIN, .036, n=8, **arm)
        b.rod((.64, .13, 1.18), (.72, .18, 2.10), .014, (.34, .20, .09), n=6, **arm)
        for k in range(3):  # the flag, a little rippled
            b.hull([(.72 + x * .19, .18 + (.03 if x % 2 else -.02) + d, z + x * -.01) for x in (k, k + 1) for z in (1.64, 2.08) for d in (-.004, .004)], RED, 0, **arm)
    b.done(.5, .5)


def barrier():
    b = Model("Barrier")
    for s in (-1, 1):
        for d in (-1, 1):
            b.hull([(s * .72 + dx, d * f + df, z) for f, z in ((.26, 0), (.03, 1.04)) for dx in (-.02, .02) for df in (-.02, .02)], STEEL, 0)
        b.box((s * .72, 0, .18), (.035, .46, .035), STEEL, 0)
        b.box((s * .72, 0, 1.07), (.12, .10, .08), DARK, .01)
        b.rod((s * .72, -.045, 1.19), (s * .72, .045, 1.19), .085, AMBER, n=12, lamp=1)
    for z in (.48, .84):
        for d in (-1, 1):  # slanted stripes, on both faces
            f = d * (.065 if z > .6 else .15)
            lo, hi, n = z - .10, z + .10, 8
            for k in range(-1, n):
                x = lambda u, top: max(-.85, min(.85, -.85 + (u + (.8 if top else 0)) * 1.7 / n))  # noqa: E731
                pts = [(x(k, 0), lo), (x(k + 1, 0), lo), (x(k + 1, 1), hi), (x(k, 1), hi)]
                if k < 0:
                    pts = [(-.85, lo), (-.85, hi), (x(0, 1), hi)]
                b.hull([(p, f + q, h) for p, h in pts for q in (-.012, .012)], RED if k % 2 else WHITE, 0)
    b.done(.5, .6)


def heap():
    b = Model("Heap")
    rings = [(1.0, -.15), (.86, .18), (.62, .56), (.36, .88), (.12, 1.02)]
    at = [[b.bm.verts.new((1.45 * r * math.cos(a) * (w := rng.uniform(.88, 1.12)), 1.9 * r * math.sin(a) * w, z * rng.uniform(.9, 1.1))) for a in (k * math.tau / 16 for k in range(16))] for r, z in rings]
    for p, q in zip(at, at[1:]):
        for k in range(16):
            j = (k + 1) % 16
            b.bm.faces.new((p[k], p[j], q[j]))
            b.bm.faces.new((p[k], q[j], q[k]))
    b.bm.faces.new(at[-1])
    for v in b.bm.verts:
        g = rng.uniform(.7, 1.25)
        v[b.col] = (*(c * g for c in EARTH), 1)
    for f in b.bm.faces:
        for lo in f.loops:
            lo[b.uv[0]].uv, lo[b.uv[1]].uv = (0, 1), (0, 1)
    for _ in range(14):
        a, r = rng.uniform(0, math.tau), rng.uniform(.55, 1.0)
        s = rng.uniform(.07, .17)
        b.ball((1.45 * r * math.cos(a), 1.9 * r * math.sin(a), max(0., 1.02 * (1 - r)) + .03), (s, s * .8, s * .7), (.22, .20, .17))
    b.done()


bpy.ops.wm.read_factory_settings(use_empty=True)
bulldozer()
worker("Flagman", (.17, .20, .26), False)
worker("Digger", (.34, .29, .20), True)
barrier()
heap()
bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", export_vertex_color="ACTIVE", export_all_vertex_colors=False, export_animations=False)
assert b"COLOR_0" in open(OUT, "rb").read()
print("road_works.glb %.0f kB" % (os.path.getsize(OUT) / 1e3))

args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
if args[:1] == ["preview"]:
    obs = bpy.data.objects
    obs["Blade"].location = (0, -.1, .5)
    for name, x, y in (("Flagman", 3.0, -1.2), ("Digger", 4.2, -1.2), ("Barrier", 3.6, -3.0), ("Heap", -3.6, 0)):
        obs[name].location = (x, y, 0)
    world = bpy.data.worlds.new("W")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (.5, .6, .75, 1)
    sc = bpy.context.scene
    sc.world = world
    sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN"))
    sun.data.energy, sun.rotation_euler = 3.5, (.8, .3, -.5)
    floor = bpy.data.meshes.new("Floor")
    floor.from_pydata([(-30, -30, 0), (30, -30, 0), (30, 30, 0), (-30, 30, 0)], [], [(0, 1, 2, 3)])
    sc.collection.objects.link(bpy.data.objects.new("Floor", floor))
    sc.collection.objects.link(sun)
    cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
    sc.collection.objects.link(cam)
    sc.camera = cam
    sc.render.engine = "BLENDER_WORKBENCH"
    sc.display.shading.light, sc.display.shading.color_type = "STUDIO", "VERTEX"
    sc.display.shading.show_cavity = sc.display.shading.show_shadows = True
    sc.render.resolution_x, sc.render.resolution_y = 1100, 750
    for name, eye, to in (("front", (4.6, -6.2, 2.9), (0, -.3, 1.1)), ("back", (-4.2, 5.6, 2.9), (0, 0, 1.1)), ("side", (7.5, -.2, 1.5), (0, -.2, 1.2)), ("men", (4.1, -6.6, 1.7), (3.5, -1.5, 1.0))):
        cam.location = eye
        cam.rotation_euler = (Vector(to) - Vector(eye)).to_track_quat("-Z", "Y").to_euler()
        sc.render.filepath = os.path.join(args[1], "works_%s.png" % name)
        bpy.ops.render.render(write_still=True)
