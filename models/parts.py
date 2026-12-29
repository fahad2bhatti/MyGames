# Upgrade parts for every car model.  blender -b --factory-startup -P models/parts.py [-- car_name ...]
# Reads assets/<car>.glb (never writes it), measures the body with rays, builds parts that fit it, writes assets/parts/<car>.glb.
# Blender front = -Y (Godot +Z), ground z = 0. Node names are what scripts/tuning.gd looks for:
#   Engine_1..3, Spoiler_1..3, Kit_1..2, Caliper_0..3, Disc_<0..3>_<FL FR RL RR>, Rim_<1..3>_<FL FR RL RR>,
#   Rest = the car's carbon mesh without its own wing, shown when another spoiler is fitted.
import math
import os
import sys
import bmesh
import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree

HERE = os.path.dirname(os.path.abspath(__file__))
ASSETS = os.path.join(HERE, "..", "assets")
PI = math.pi

# tips: exhaust (x, y, z); mid: the engine sits behind the seats, so stage 2 and 3 go there; scoop: (y, half width) of the hood parts
# deck: y where the wing posts stand; wing: y of the blade; wing_z: its height over the deck; aero: carbon mesh with a wing in it
# lift: how much higher than a road car the body stands: the kit goes up with it
# short, stacks: for a small engine lid: share of the length of the parts on it, open stacks in a row (4)
# tone: a two-tone car's rear colour, for the parts that sit on it (they must not take the player's paint)
# wing_test: which loose pieces of that mesh are the wing (lowest corner)
CARS = {
    "f1_car": dict(f1=True),
    "car": dict(tips=[(x, 2.27, 0.60) for x in (-0.19, -0.065, 0.065, 0.19)], mid=True, scoop=(1.38, 0.3), deck=1.95, wing=2.2, wing_z=0.34,
                aero="Car_CarbonAero", wing_test=lambda lo: lo.y > 1.7 and lo.z > 0.77),
    "street_coupe": dict(tips=[(-0.55, 2.38, 0.3), (0.55, 2.38, 0.3)], scoop=(-1.35, 0.25), deck=1.9, wing=2.05, wing_z=0.3),
    "jdm_drift": dict(tips=[(-0.47, 2.27, 0.25)], scoop=(-1.3, 0.28), deck=1.9, wing=2.1, wing_z=0.42,
                      aero="JDM_CarbonAero", wing_test=lambda lo: lo.y > 1.8 and lo.z > 0.77),
    "muscle_gt": dict(tips=[(x, None, 0.32) for x in (-0.65, -0.50, 0.50, 0.65)], tip=0.060, scoop=(-1.15, 0.28), deck=1.98, wing=2.15, wing_z=0.28),
    "wrc_rally": dict(tips=[(-0.1, 2.14, 0.29), (0.1, 2.14, 0.29)], scoop=(-1.25, 0.22), deck=1.3, wing=1.85, wing_z=0.2,
                      aero="WRC_CarbonAero", wing_test=lambda lo: lo.y > 1.5 and lo.z > 1.2),
    "retro_gt": dict(tips=[(x, 2.24, 0.27) for x in (-0.36, -0.24, 0.24, 0.36)], mid=True, scoop=(1.35, 0.28), deck=1.9, wing=2.08, wing_z=0.3),
    "shaheen": dict(tips=[(-0.125, 2.36, 0.60), (0.125, 2.36, 0.60)], tip=0.085, mid=True, scoop=(1.45, 0.27), deck=2.0, wing=2.17, wing_z=0.3),
    "sultan": dict(tips=[(x, 2.32, 0.28) for x in (-0.09, 0.09)], tip=0.04, mid=True, scoop=(1.30, 0.28), deck=1.90, wing=2.06, wing_z=0.3, tone=(0.004, 0.011, 0.048)),
    "sehra": dict(lift=0.36, tips=[(0.62, 2.27, 0.44)], scoop=(-1.38, 0.28), deck=1.62, wing=1.78, wing_z=0.17),
    "bagola": dict(lift=0.24, tips=[(-0.30, 2.10, 0.56), (0.30, 2.10, 0.56)], mid=True, scoop=(1.40, 0.24), deck=1.72, wing=1.92, wing_z=0.32),
    # the luxury cars (luxury_cars.py). tips y None: taken from the car's own pipes. tip: radius of the new ones
    "sardar": dict(lift=0.22, tips=[(-0.55, None, 0.49), (0.55, None, 0.49)], tip=0.068, scoop=(-1.5, 0.3), deck=1.7, wing=1.88, wing_z=-0.05),
    "faulad": dict(lift=0.22, tips=[(-0.58, 2.16, 0.43), (0.58, 2.16, 0.43)], tip=0.068, scoop=(-1.55, 0.3), deck=1.62, wing=1.8, wing_z=-0.07),
    "nawab": dict(tips=[(-0.52, None, 0.40), (0.52, None, 0.40)], tip=0.075, scoop=(-1.6, 0.26), deck=1.98, wing=2.14, wing_z=0.24),
    "badshah": dict(tips=[(-0.60, 2.46, 0.36), (0.60, 2.46, 0.36)], tip=0.060, scoop=(-1.6, 0.26), deck=2.05, wing=2.2, wing_z=0.24),
    "shahanshah": dict(tips=[(x, None, 0.40) for x in (-0.62, -0.46, 0.46, 0.62)], tip=0.062, scoop=(-1.35, 0.28), deck=1.88, wing=2.03, wing_z=0.28),
    "toofan": dict(tips=[(x, None, 0.37) for x in (-0.51, -0.36, 0.36, 0.51)], tip=0.060, scoop=(-1.45, 0.28), deck=1.95, wing=2.1, wing_z=0.28),
    "nafees": dict(tips=[(x, None, z) for x in (-0.05, 0.05) for z in (0.59, 0.69)], tip=0.043, scoop=(-1.35, 0.28), deck=1.86, wing=2.0, wing_z=0.28),
    "baaz": dict(tips=[(-0.27, None, 0.60), (0.27, None, 0.60)], tip=0.072, mid=True, scoop=(1.35, 0.24), deck=1.62, wing=2.02, wing_z=0.3),
    "shikra": dict(tips=[(-0.125, None, 0.405), (0.125, None, 0.405)], tip=0.076, mid=True, short=0.58, stacks=3, scoop=(1.80, 0.23), deck=1.80, wing=2.02, wing_z=0.3),
}


def mat(name, color, rough, metal=0.0):
    m = bpy.data.materials.get(name)
    if m is None:
        m = bpy.data.materials.new(name)
        m.use_nodes = True
        b = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
        b.inputs["Base Color"].default_value = (*color, 1)
        b.inputs["Roughness"].default_value = rough
        b.inputs["Metallic"].default_value = metal
        m.diffuse_color = (*color, 1)
    return m


def carbon(): return mat("Part_Carbon", (0.018, 0.019, 0.022), 0.35, 0.2)
def metal(): return mat("Part_Metal", (0.55, 0.56, 0.6), 0.25, 0.9)
def burnt(): return mat("Part_Titanium", (0.32, 0.28, 0.42), 0.3, 0.9)
def dark(): return mat("Part_Dark", (0.006, 0.006, 0.007), 0.8)
def paint(): return mat("Part_Paint", (0.8, 0.8, 0.8), 0.25, 0.3)  # takes the body colour in the game
def accent(): return mat("Part_Accent", (0.9, 0.36, 0.01), 0.35)


class Part:
    """One object made of primitives, all in car space."""

    def __init__(self, name):
        self.name, self.bm, self.mats = name, bmesh.new(), []

    def slot(self, m):
        if m not in self.mats:
            self.mats.append(m)
        return self.mats.index(m)

    def loft(self, rings, m, cap=True, closed=True):
        """Skin a list of rings (same number of points each)."""
        i = self.slot(m)
        vs = [[self.bm.verts.new(p) for p in r] for r in rings]
        n = len(rings[0])
        for a, b in zip(vs, vs[1:]):
            for k in range(n if closed else n - 1):
                self.bm.faces.new((a[k], a[(k + 1) % n], b[(k + 1) % n], b[k])).material_index = i
        if cap and closed:
            self.bm.faces.new(vs[0]).material_index = i
            self.bm.faces.new(vs[-1]).material_index = i

    def box(self, c, size, m, taper=1.0):
        x, y, z = (s / 2 for s in size)
        c = Vector(c)
        self.loft([[c + Vector((sx * x * t, sy * y * t, dz)) for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1))] for dz, t in ((-z, 1.0), (z, taper))], m)

    def lathe(self, c, axis, profile, m, seg=20):
        """profile: (distance along axis, radius) points, open."""
        axis = Vector(axis).normalized()
        u = axis.orthogonal().normalized()
        v = axis.cross(u)
        rings = [[Vector(c) + axis * d + (u * math.cos(2 * PI * k / seg) + v * math.sin(2 * PI * k / seg)) * max(r, 1e-4) for k in range(seg)] for d, r in profile]
        self.loft(rings, m, cap=False)

    def tube(self, pts, r, m, seg=10):
        pts = [Vector(p) for p in pts]
        rings = []
        for k, p in enumerate(pts):
            d = (pts[min(k + 1, len(pts) - 1)] - pts[max(k - 1, 0)]).normalized()
            u = d.cross(Vector((0, 0, 1)) if abs(d.z) < 0.9 else Vector((1, 0, 0))).normalized()
            v = d.cross(u)
            rings.append([p + (u * math.cos(2 * PI * a / seg) + v * math.sin(2 * PI * a / seg)) * r for a in range(seg)])
        self.loft(rings, m)

    def plate(self, pts, thick, axis, m):
        """A flat outline pushed `thick` along axis."""
        a = Vector(axis) * (thick / 2)
        self.loft([[Vector(p) - a for p in pts], [Vector(p) + a for p in pts]], m)

    def blade(self, half, y, z, chord, m, tilt=12.0, sag=0.0, steps=12):
        """A wing across the car: aerofoil section, trailing edge up."""
        sec = [(-0.5, 0.0), (-0.42, 0.06), (-0.15, 0.09), (0.2, 0.06), (0.5, 0.012), (0.5, -0.012), (0.1, -0.045), (-0.3, -0.05), (-0.46, -0.035)]
        t = math.radians(tilt)
        rings = []
        for k in range(steps + 1):
            f = k / steps * 2 - 1
            rings.append([(f * half, y + chord * (a * math.cos(t) - b * math.sin(t)), z - sag * (1 - f * f) * -1 + chord * (a * math.sin(t) + b * math.cos(t))) for a, b in sec])
        self.loft(rings, m)

    def done(self, smooth=35.0):
        if self.name.startswith("Kit_"):  # no lower than the stock body, or it cuts into the road when the springs are pressed
            for v in self.bm.verts:
                v.co.z += lift
            low, top = min(v.co.z for v in self.bm.verts), 0.35 + lift
            for v in self.bm.verts:
                if low < floor and v.co.z < top:
                    v.co.z = floor + (v.co.z - low) * (top - floor) / (top - low)
        bmesh.ops.remove_doubles(self.bm, verts=self.bm.verts, dist=1e-5)
        bmesh.ops.recalc_face_normals(self.bm, faces=self.bm.faces)
        me = bpy.data.meshes.new(self.name)
        self.bm.to_mesh(me)
        self.bm.free()
        for m in self.mats:
            me.materials.append(m)
        me.shade_smooth()
        me.set_sharp_from_angle(angle=math.radians(smooth))
        o = bpy.data.objects.new(self.name, me)
        bpy.context.scene.collection.objects.link(o)
        made.append(o)
        return o


def instance(src, name, pos, scale=(1, 1, 1), turn=False):
    o = bpy.data.objects.new(name, src.data)
    bpy.context.scene.collection.objects.link(o)
    o.location, o.scale = pos, scale
    o.rotation_euler.z = PI if turn else 0.0  # unit wheels face +X; the other side is the same mesh turned round
    made.append(o)


# ---------------- wheels: unit radius, unit half width, outer face at +X ----------------
def rim(kind):
    p = Part("rim%d" % kind)
    rubber = mat("Part_Rubber", (0.012, 0.012, 0.013), 0.85)
    face, lip = [(mat("Part_Gold", (0.62, 0.36, 0.08), 0.3, 0.85), None), (mat("Part_Black", (0.012, 0.012, 0.014), 0.3, 0.6), metal()),
                 (mat("Part_White", (0.8, 0.81, 0.84), 0.35, 0.1), accent())][kind - 1]
    lip = lip or face
    p.lathe((0, 0, 0), (1, 0, 0), [(-0.86, 0.72), (-0.98, 0.8), (-1.0, 0.92), (-0.86, 0.985), (-0.4, 1.0), (0.4, 1.0), (0.86, 0.985), (1.0, 0.92), (0.98, 0.8), (0.86, 0.72)], rubber, 32)
    p.lathe((0, 0, 0), (1, 0, 0), [(-0.86, 0.72), (-0.8, 0.68), (0.7, 0.66), (0.8, 0.68), (0.88, 0.735), (0.93, 0.735), (0.93, 0.70), (0.84, 0.665)], lip, 32)
    p.lathe((0, 0, 0), (1, 0, 0), [(0.35, 0.12), (0.72, 0.13), (0.78, 0.1), (0.78, 0.0)], face, 16)
    p.lathe((0, 0, 0), (1, 0, 0), [(0.78, 0.05), (0.84, 0.045), (0.84, 0.0)], accent(), 12)

    def spoke(a, w0, w1, twist=0.0, x0=0.74, x1=0.8, deep=0.16):
        def pt(r, side, x, da=0.0):
            t = a + da
            return (x, r * math.cos(t) - side * math.sin(t), r * math.sin(t) + side * math.cos(t))
        rings = []
        for r, w, x, tw in ((0.1, w0, x0, 0.0), (0.4, (w0 + w1) / 2, x0 - 0.04, twist * 0.5), (0.68, w1, x1, twist)):
            rings.append([pt(r, -w, x, tw), pt(r, w, x, tw), pt(r, w * 0.7, x - deep, tw), pt(r, -w * 0.7, x - deep, tw)])
        p.loft(rings, face)

    if kind == 1:  # ten thin spokes in pairs
        for k in range(10):
            for d in (-0.1, 0.1):
                spoke(2 * PI * k / 10 + d * 0.4, 0.022, 0.02, d)
    elif kind == 2:  # five wide ones
        for k in range(5):
            spoke(2 * PI * k / 5, 0.085, 0.13, 0.0, 0.7, 0.82, 0.2)
    else:  # turbine
        for k in range(16):
            spoke(2 * PI * k / 16, 0.03, 0.075, 0.35, 0.72, 0.8, 0.1)
    return p


def disc(stage):
    """Unit wheel radius; x is in metres because discs are never scaled across."""
    r = (0.47, 0.50, 0.54, 0.58)[stage]
    p = Part("disc%d" % stage)
    steel = mat("Part_Disc", (0.42, 0.43, 0.45), 0.35, 0.8) if stage < 3 else mat("Part_Ceramic", (0.07, 0.072, 0.08), 0.45, 0.3)
    p.lathe((0, 0, 0), (1, 0, 0), [(-0.03, 0.2), (-0.03, r), (0.0, r), (0.0, 0.2)], steel, 32)
    p.lathe((0, 0, 0), (1, 0, 0), [(-0.03, 0.2), (0.012, 0.19), (0.012, 0.0)], carbon() if stage else metal(), 20)
    if stage:  # drilled
        for k in range(12):
            for j in range(3 if stage > 1 else 2):
                a, q = 2 * PI * k / 12 + j * 0.16, 0.27 + j * (r - 0.3) / 2.6
                p.lathe((0.0015, q * math.cos(a), q * math.sin(a)), (1, 0, 0), [(0, 0.017), (0.0005, 0.0)], dark(), 6)
    return p


CALIPER = [("Part_CaliperGrey", (0.12, 0.12, 0.13)), ("Part_CaliperRed", (0.7, 0.02, 0.015)), ("Part_CaliperYellow", (0.85, 0.55, 0.01)), ("Part_CaliperBlue", (0.01, 0.2, 0.75))]


def calipers(stage, wheels, f1):
    p = Part("Caliper_%d" % stage)
    m = mat(*CALIPER[stage], 0.35)
    half = (0.24, 0.30, 0.36, 0.44)[stage]  # rad
    for key, w in wheels.items():
        s = 1 if w["x"] > 0 else -1
        r1 = w["r"] * ((0.47, 0.50, 0.54, 0.58)[stage] + 0.03)
        back = 0.0 if key[0] == "F" else PI  # front calipers sit behind the axle, rear ones ahead of it
        rings = []
        for k in range(7):
            a = back + (k / 6 * 2 - 1) * half + 0.25 * (1 if key[0] == "F" else -1)
            pt = lambda rr, x: (w["x"] + s * (w["face"] + x), w["y"] + rr * math.cos(a), w["z"] + rr * math.sin(a))
            low = r1 * (0.72 if 0 < k < 6 else 0.8)
            rings.append([pt(low, -0.055), pt(r1, -0.055), pt(r1, 0.018), pt(r1 * 0.97, 0.026), pt(low, 0.026)])
        p.loft(rings, m)
        if f1 and stage:  # the brakes of this car hide in the wheels: what one sees is the duct that feeds them
            x = w["x"] - s * (w["half"] + 0.05)
            h = 0.12 + 0.035 * stage
            p.loft([[(x + dx, y, w["z"] + dz) for dx, dz in ((-0.045, -h), (0.045, -h), (0.045, h), (-0.045, h))] for y, h in ((w["y"] - 0.26, h), (w["y"] + 0.12, h * 0.6))], carbon())
            p.box((x, w["y"] - 0.262, w["z"]), (0.066, 0.008, h * 1.7), m)
    p.done()


# ---------------- body parts ----------------
def build(name):
    global made
    made = []
    cfg = CARS[name]
    f1 = cfg.get("f1", False)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=os.path.join(ASSETS, name + ".glb"))
    bpy.context.view_layer.update()
    stock = [o for o in bpy.data.objects if o.type == "MESH"]

    global floor, lift
    lift = cfg.get("lift", 0.0)
    floor = 0.012 + min((o.matrix_world @ v.co).z for o in stock if not o.name.startswith(("Wheel", "Tire", "Rim", "Stripe")) and "Flap" not in o.name for v in o.data.vertices)

    # wheels
    wheels = {}
    for o in bpy.data.objects:
        if not o.name.startswith("Wheel_"):
            continue
        group = [o] + list(o.children_recursive)
        pts = [q.matrix_world @ v.co for q in group if q.type == "MESH" for v in q.data.vertices]
        c = o.matrix_world.translation
        wheels[o.name[6:8]] = dict(x=c.x, y=c.y, z=c.z, r=max(abs(p.z - c.z) for p in pts), half=max(abs(p.x - c.x) for p in pts),
                                   face=0.064 if name == "retro_gt" else 0.054)
    r_f = max(w["r"] for w in wheels.values())
    for kind in (1, 2, 3):
        src = rim(kind).done()
        for key, w in wheels.items():
            instance(src, "Rim_%d_%s" % (kind, key), (w["x"], w["y"], w["z"]), (w["half"], w["r"], w["r"]), w["x"] < 0)
        made.remove(src)
        bpy.data.objects.remove(src)
    for stage in range(4):
        src = disc(stage).done()
        for key, w in wheels.items():
            instance(src, "Disc_%d_%s" % (stage, key), (w["x"] + math.copysign(w["face"], w["x"]), w["y"], w["z"]), (1, w["r"], w["r"]), w["x"] < 0)
        made.remove(src)
        bpy.data.objects.remove(src)
        calipers(stage, wheels, f1)

    if f1:
        build_f1()
        return export(name)

    # the carbon mesh without its wing
    skip = {"Car_RearWingBlade", "Car_Spoiler", "Car_SpoilerPostL", "Car_SpoilerPostR", "JDM_RearWing", "Body_Wing", "RW_Carbon", "WRC_WingFlap"}
    if "aero" in cfg:
        o = bpy.data.objects[cfg["aero"]]
        rest = o.copy()
        rest.data = o.data.copy()
        rest.parent = None
        rest.matrix_world = o.matrix_world
        rest.name = "Rest"
        bpy.context.scene.collection.objects.link(rest)
        bm = bmesh.new()
        bm.from_mesh(rest.data)
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-4)
        seen, gone = set(), []
        for v in bm.verts:
            if v in seen:
                continue
            island, todo = [], [v]
            seen.add(v)
            while todo:
                q = todo.pop()
                island.append(q)
                for e in q.link_edges:
                    n = e.other_vert(q)
                    if n not in seen:
                        seen.add(n)
                        todo.append(n)
            pts = [o.matrix_world @ q.co for q in island]
            if cfg["wing_test"](Vector([min(p[i] for p in pts) for i in range(3)])):
                gone += island
        assert gone, name + ": no wing found in " + cfg["aero"]
        bmesh.ops.delete(bm, geom=gone, context="VERTS")
        bm.to_mesh(rest.data)
        bm.free()
        rest.data.set_sharp_from_angle(angle=math.radians(30))
        made.append(rest)
        skip.add(cfg["aero"])

    # a ray target in car space, without wheels, mirrors and wings
    verts, faces = [], []
    for o in stock + [q for q in made if q.name == "Rest"]:
        if o.name in skip or o.name.startswith("Wheel") or any(s in o.name for s in ("Mirror", "Lugs", "Caliper", "Interior", "ArchLiner")):
            continue
        n = len(verts)
        verts += [o.matrix_world @ v.co for v in o.data.vertices]
        faces += [[n + i for i in p.vertices] for p in o.data.polygons]
    tree = BVHTree.FromPolygons(verts, faces)

    def down(x, y):
        h = tree.ray_cast(Vector((x, y, 3)), Vector((0, 0, -1)))[0]
        return h.z if h else None

    def side(y, z):
        h = tree.ray_cast(Vector((3, y, z + lift)), Vector((-1, 0, 0)))[0]
        return h.x if h else None

    def end(x, d, zs=(0.13, 0.18, 0.24, 0.3, 0.36, 0.42)):  # the furthest point of the front (d = -1) or the tail (1)
        hits = [h.y * d for h in (tree.ray_cast(Vector((x, 4 * d, z + lift)), Vector((0, -d, 0)))[0] for z in zs) if h]
        return max(hits) * d if hits else None

    width = max(side(y, 0.45) for y in (-0.2, 0.0, 0.2))

    # ---- engine ----
    pipes = [o.matrix_world @ v.co for o in stock if o.name == "Exhaust" for v in o.data.vertices]

    def tips(p, r, m):
        for x, y, z in cfg["tips"]:
            if y is None:
                y = max(q.y for q in pipes) - 0.04
            p.lathe((x, y - 0.12, z), (0, 1, 0), [(0, r * 0.9), (0.2, r), (0.215, r * 1.04), (0.215, r * 0.86), (0.06, r * 0.8), (0.06, 0)], m, 20)
            p.lathe((x, y - 0.12, z), (0, 1, 0), [(0.061, r * 0.8), (0.0615, 0)], dark(), 12)

    sy, sw = cfg["scoop"]
    short, stacks = cfg.get("short", 1.0), cfg.get("stacks", 4)
    tip_r = cfg.get("tip", 0.05 if len(cfg["tips"]) > 2 else 0.065)

    def scoop(p, m):  # a raised duct on the hood (mouth forward) or on the engine deck
        length = 0.62
        rings = []
        for k in range(7):
            f = k / 6
            y = sy - length / 2 + length * f
            h = 0.11 * (1 - f) ** 0.7 + 0.004
            base = [down(x, y) for x in (-sw, -sw * 0.5, 0, sw * 0.5, sw)]
            rings.append([(-sw, y, base[0] - 0.02), (-sw * 0.92, y, base[0] + h * 0.7), (-sw * 0.7, y, max(base) + h), (0, y, max(base) + h * 1.05), (sw * 0.7, y, max(base) + h),
                          (sw * 0.92, y, base[4] + h * 0.7), (sw, y, base[4] - 0.02)])
        p.loft(rings, m)
        y = sy - length / 2 - 0.002
        z = max(down(0, y), down(sw * 0.6, y))
        p.plate([(-sw * 0.84, y, z + 0.015), (sw * 0.84, y, z + 0.015), (sw * 0.68, y, z + 0.088), (-sw * 0.68, y, z + 0.088)], 0.004, (0, 1, 0), dark())

    p = Part("Engine_1")
    tips(p, tip_r, metal())
    p.done()
    p = Part("Engine_2")
    tips(p, tip_r * 1.12, burnt())
    if cfg.get("mid"):  # an open rib cover over the engine
        for k in range(6):
            y = sy + (-0.25 + k * 0.1) * short
            z = max(down(x, y) for x in (-sw, 0, sw))
            p.box((0, y, z + 0.03), (sw * 2, 0.03, 0.05), carbon())
        for s in (-1, 1):
            z0, z1 = (max(down(s * sw, y), down(0, y)) for y in (sy - 0.3 * short, sy + 0.3 * short))
            p.loft([[(s * sw + dx, sy - 0.3 * short, z0 + dz) for dx, dz in ((-0.02, 0), (0.02, 0), (0.02, 0.07), (-0.02, 0.07))],
                    [(s * sw + dx, sy + 0.3 * short, z1 + dz) for dx, dz in ((-0.02, 0), (0.02, 0), (0.02, 0.07), (-0.02, 0.07))]], accent())
    else:
        scoop(p, paint())
    p.done()
    p = Part("Engine_3")
    tips(p, tip_r * 1.25, burnt())
    z = max(down(x, y) for x in (-0.16, 0, 0.16) for y in (sy - 0.25 * short, sy, sy + 0.25 * short))
    if cfg.get("mid"):  # open stacks
        p.box((0, sy, z + 0.02), (0.44, 0.62 * short, 0.07), carbon(), 0.94)
        for s in (-1, 1):
            for k in range(stacks):
                step = 0.14 if short == 1.0 else 0.118
                p.lathe((s * 0.11, sy + (k - (stacks - 1) / 2) * step, z + 0.05), (s * 0.18, 0, 1), [(0, 0.04), (0.08, 0.036), (0.13, 0.042), (0.15, 0.058), (0.146, 0.05), (0.09, 0.032), (0.05, 0)], metal(), 16)
            p.box((s * 0.215, sy, z + 0.075), (0.012, 0.56 * short, 0.05), accent())
    else:  # a blower through the hood
        p.box((0, sy, z + 0.0), (0.42, 0.56, 0.06), carbon(), 0.94)
        p.box((0, sy, z + 0.085), (0.3, 0.46, 0.13), metal(), 0.9)
        for k in range(5):
            p.box((0, sy - 0.17 + k * 0.085, z + 0.153), (0.28, 0.025, 0.02), dark())
        p.box((0, sy + 0.02, z + 0.215), (0.34, 0.34, 0.12), accent(), 0.85)
        for s in (-1, 0, 1):  # three round butterflies facing forward
            p.lathe((s * 0.105, sy - 0.145, z + 0.215), (0, -1, 0), [(0, 0.05), (0.03, 0.05), (0.03, 0.043), (0.012, 0.043)], metal(), 16)
            p.lathe((s * 0.105, sy - 0.158, z + 0.215), (0, -1, 0), [(0, 0.043), (0.0005, 0)], dark(), 12)
        p.lathe((0, sy - 0.24, z + 0.075), (0, -1, 0), [(0, 0.07), (0.05, 0.07), (0.05, 0.0)], dark(), 20)
    p.done()

    # ---- spoilers ----
    low = paint if "tone" not in cfg else lambda: mat("Part_Second", cfg["tone"], 0.22, 0.5)  # ducktail, end plates, skirts
    deck, wy, wz = cfg["deck"], cfg["wing"], cfg["wing_z"]
    dz = down(0.4, deck)
    p = Part("Spoiler_1")  # ducktail along the edge of the tail
    rings = []
    edge = max(y for y in [deck + k * 0.02 for k in range(40)] if all((down(x, y) or 0) > dz - 0.16 for x in (0.0, 0.3, 0.5)))
    span = width * 0.86
    while any((down(span, y) or 0) < dz - 0.12 for y in (edge - 0.24, edge - 0.08)):
        span -= 0.02
    for k in range(17):
        f = k / 16 * 2 - 1
        x = f * span
        y1 = edge - 0.05 * f * f
        while (down(x, y1) or 0) < dz - 0.22:
            y1 -= 0.01
        h = 0.105 * (1 - 0.55 * f ** 4)
        b = down(x, y1 - 0.01) or down(x, y1)  # the ray may slip through a seam of the body
        a = down(x, y1 - 0.24)
        a = b if a is None else min(a, b + 0.12)  # a rear window or a roof pillar is no place to start from
        rings.append([(x, y1 - 0.24, a - 0.012), (x, y1 - 0.1, max(a, b) + h * 0.42), (x, y1 + 0.035, b + h), (x, y1 + 0.04, b + h - 0.018), (x, y1 - 0.005, b - 0.02)])
    p.loft(rings, low())
    p.done()

    def posts(p, xs, top, y_top, m, thick=0.016):
        for x in xs:
            z = down(x, deck)
            p.plate([(x, deck - 0.1, z - 0.02), (x, deck + 0.08, z - 0.02), (x, deck + 0.05, z + (top - z) * 0.5), (x, y_top + 0.07, top), (x, y_top - 0.07, top), (x, deck - 0.07, z + (top - z) * 0.5)], thick, (1, 0, 0), m)

    p = Part("Spoiler_2")  # one big wing
    half = width * 0.86
    top = dz + wz
    p.blade(half, wy, top + 0.02, 0.27, carbon(), 9, 0.03)
    posts(p, (-0.42, 0.42), top + 0.03, wy, carbon())
    for s in (-1, 1):
        p.plate([(s * half, wy - 0.17, top - 0.09), (s * half, wy + 0.17, top - 0.06), (s * half, wy + 0.17, top + 0.09), (s * half, wy - 0.1, top + 0.07)], 0.014, (1, 0, 0), low())
    p.done()
    p = Part("Spoiler_3")  # two decks
    half = width * 0.95
    top = dz + wz + 0.06
    p.blade(half, wy - 0.02, top, 0.3, carbon(), 8)
    p.blade(half, wy + 0.13, top + 0.13, 0.17, accent(), 24)
    posts(p, (-0.5, 0.5), top + 0.005, wy - 0.02, metal(), 0.02)
    for s in (-1, 1):
        p.plate([(s * half, wy - 0.22, top - 0.16), (s * half, wy + 0.24, top - 0.16), (s * half, wy + 0.24, top + 0.21), (s * half, wy + 0.02, top + 0.21), (s * half, wy - 0.22, top + 0.06)], 0.018, (1, 0, 0), carbon())
    p.done()

    # ---- body kits ----
    y_f = max(w["y"] + w["r"] for k, w in wheels.items() if k[0] == "F") + 0.07
    y_r = min(w["y"] - w["r"] for k, w in wheels.items() if k[0] == "R") - 0.07
    xs = [width * 0.9 * (k / 16 * 2 - 1) for k in range(17)]

    def rim_line(d):  # smooth outline of the nose or the tail
        ys = [end(x, d) for x in xs]
        for k in range(len(ys)):
            if ys[k] is None:
                ys[k] = next(y for y in (ys[::-1] if k > 8 else ys) if y is not None)
        return [d * max(abs(ys[max(k - 1, 0)]), abs(ys[k]), abs(ys[min(k + 1, 16)])) for k in range(17)]

    nose, tail = rim_line(-1), rim_line(1)
    for stage in (1, 2):
        p = Part("Kit_%d" % stage)
        out = (0.05, 0.095)[stage - 1]
        main = (low(), carbon())[stage - 1]
        for s in (-1, 1):  # side skirts
            rings, trim = [], []
            for k in range(13):
                y = y_f + (y_r - y_f) * k / 12
                x = max(side(y, z) or 0 for z in (0.22, 0.28, 0.34))
                e = out * min(1.0, 0.35 + 3 * min(k, 12 - k) / 12)
                rings.append([(s * (x - 0.05), y, 0.13), (s * (x + e), y, 0.115), (s * (x + e + 0.005), y, 0.15), (s * (x + e * 0.35), y, 0.25), (s * (x - 0.05), y, 0.27)])
                trim.append([(s * (x + e + 0.001), y, 0.118), (s * (x + e + 0.012), y, 0.118), (s * (x + e + 0.012), y, 0.14), (s * (x + e + 0.001), y, 0.14)])
            p.loft(rings, main)
            if stage == 2:
                p.loft(trim, accent())
                p.plate([(s * (width + 0.03), y_r - 0.28, 0.14), (s * (width + 0.03), y_r, 0.14), (s * (width + 0.03), y_r, 0.36), (s * (width + 0.03), y_r - 0.08, 0.36)], 0.016, (1, 0, 0), carbon())
        ahead = (0.07, 0.13)[stage - 1]
        p.loft([[(x, y + 0.2, 0.098), (x, y - ahead, 0.098), (x, y - ahead, 0.118), (x, y + 0.2, 0.128)] for x, y in zip(xs, nose)], carbon())  # splitter
        if stage == 2:
            p.loft([[(x, y - ahead - 0.012, 0.1), (x, y - ahead, 0.1), (x, y - ahead, 0.119), (x, y - ahead - 0.012, 0.119)] for x, y in zip(xs, nose)], accent())
            for s in (-1, 1):  # splitter ends and dive planes
                x, y = s * width * 0.9, nose[16 if s > 0 else 0]
                p.plate([(x, y - ahead, 0.1), (x, y + 0.2, 0.1), (x, y + 0.2, 0.24), (x, y - ahead + 0.05, 0.2)], 0.014, (1, 0, 0), carbon())
                for z in (0.33, 0.45):
                    ys = [y_f_ for y_f_ in (min(w["y"] for w in wheels.values()) - r_f - 0.1 - 0.05 * k for k in range(7))]
                    line = [(side(q, z), q, z - 0.02 * i) for i, q in enumerate(ys)]
                    line = [(a, q, h) for a, q, h in line if a]
                    if len(line) > 2:
                        p.loft([[(s * (a - 0.03), q, h), (s * (a + 0.09 * (1 - i / len(line))), q, h), (s * (a + 0.09 * (1 - i / len(line))), q, h + 0.01), (s * (a - 0.03), q, h + 0.01)] for i, (a, q, h) in enumerate(line)], carbon())
        back = (0.04, 0.12)[stage - 1]
        rear = [(x, y) for x, y in zip(xs, tail) if abs(x) < width * 0.8]
        p.loft([[(x, y - 0.35, 0.115), (x, y + back, 0.17), (x, y + back, 0.19), (x, y - 0.35, 0.14)] for x, y in rear], carbon())  # diffuser
        for k in range((4, 6)[stage - 1]):
            n = (4, 6)[stage - 1]
            x = width * 0.6 * (k / (n - 1) * 2 - 1)
            y = tail[min(range(17), key=lambda i: abs(xs[i] - x))]
            p.plate([(x, y - 0.3, 0.09), (x, y + back, 0.1), (x, y + back + 0.01, 0.2), (x, y - 0.3, 0.2)], 0.012, (1, 0, 0), carbon())
        p.done()
    export(name)


def build_f1():
    red, white = paint(), mat("Part_White", (0.8, 0.81, 0.84), 0.35, 0.1)
    for stage in (1, 2, 3):  # engine: exhausts, then a fin with a bigger intake, then side pipes too
        p = Part("Engine_%d" % stage)
        r = 0.045 + 0.008 * stage
        for x in ((0,) if stage == 1 else (-0.075, 0.075)):
            p.lathe((x, 2.05, 0.58), (0, 1, 0.12), [(0, r * 0.9), (0.3, r), (0.31, r * 1.05), (0.31, r * 0.86), (0.1, r * 0.8), (0.1, 0)], metal() if stage == 1 else burnt(), 20)
        if stage > 1:
            p.plate([(0, 0.75, 0.86), (0, 2.12, 0.6), (0, 2.12, 0.86), (0, 1.0, 0.99)], 0.018, (1, 0, 0), red)
            p.loft([[(a * w, y, 0.86 + b * h) for a, b in ((-1, -1), (1, -1), (0.8, 1), (-0.8, 1))] for y, w, h in ((-0.06, 0.12, 0.085), (0.3, 0.12, 0.1), (0.85, 0.03, 0.05))], red)
            p.box((0, -0.062, 0.86), (0.17, 0.006, 0.13), dark())
        if stage == 3:
            for s in (-1, 1):
                for k in range(3):
                    y = 0.55 + k * 0.2
                    p.tube([(s * 0.36, y, 0.4), (s * 0.42, y + 0.03, 0.52), (s * 0.45, y + 0.12, 0.6), (s * 0.46, y + 0.26, 0.63)], 0.03, burnt())
            p.plate([(0, 1.3, 0.84), (0, 2.12, 0.79), (0, 2.12, 0.83), (0, 1.3, 0.88)], 0.024, (1, 0, 0), accent())
        p.done()
    for stage, (half, chord, decks, top) in enumerate([(0.62, 0.2, 1, 0.94), (0.8, 0.3, 2, 1.02), (0.92, 0.34, 3, 1.08)], 1):
        p = Part("Spoiler_%d" % stage)
        for k in range(decks):
            p.blade(half, 2.38 + 0.09 * k, top - 0.14 * (decks - 1 - k) if decks < 3 else top - 0.12 * (2 - k), chord * (1 - 0.18 * k), (carbon(), red, accent())[k], 8 + 8 * k)
        low = top - 0.14 * (decks - 1) if decks < 3 else top - 0.24
        for s in (-1, 1):
            p.plate([(s * half, 2.18, low - 0.14), (s * half, 2.62, low - 0.14), (s * half, 2.68, top + 0.06), (s * half, 2.28, top + 0.06), (s * half, 2.18, low + 0.05)], 0.018, (1, 0, 0), white if stage < 3 else carbon())
            p.plate([(s * 0.05, 2.1, 0.42), (s * 0.05, 2.24, 0.42), (s * 0.05, 2.46, low + 0.0), (s * 0.05, 2.3, low + 0.0)], 0.018, (1, 0, 0), carbon())
        p.done()
    for stage in (1, 2):
        p = Part("Kit_%d" % stage)
        for s in (-1, 1):
            for k in range(1 + stage):  # boards behind the front wheels
                x, y = 0.4 + 0.1 * k, -1.0 + 0.09 * k
                p.plate([(s * x, y, 0.11), (s * (x + 0.05), y + 0.34, 0.11), (s * (x + 0.05), y + 0.34, 0.34), (s * x, y + 0.08, 0.38)], 0.014, (1, 0, 0), carbon())
            p.loft([[(s * 0.8, y, 0.075), (s * (0.8 + o), y, 0.085), (s * (0.8 + o), y, 0.1), (s * 0.8, y, 0.105)] for y, o in ((-0.9, 0.02), (-0.6, 0.12), (0.7, 0.12), (0.95, 0.04))], accent() if stage == 2 else red)
            if stage == 2:  # winglets on the nose wing and a T-shaped fin on the pods
                for k in range(2):
                    p.loft([[(s * x, -2.86 + 0.1 * k, z), (s * x, -2.7 + 0.1 * k, z + 0.035), (s * x, -2.7 + 0.1 * k, z + 0.045), (s * x, -2.86 + 0.1 * k, z + 0.012)] for x, z in ((0.55, 0.25 + 0.07 * k), (0.95, 0.27 + 0.07 * k))], (carbon(), accent())[k])
                p.plate([(s * 0.56, -2.85, 0.1), (s * 0.56, -2.6, 0.1), (s * 0.56, -2.6, 0.36), (s * 0.56, -2.76, 0.36)], 0.012, (1, 0, 0), carbon())
                p.loft([[(s * x, -0.35, z), (s * x, -0.17, z + 0.02), (s * x, -0.17, z + 0.03), (s * x, -0.35, z + 0.012)] for x, z in ((0.3, 0.6), (0.8, 0.56))], carbon())
                p.plate([(s * 0.8, -0.42, 0.1), (s * 0.8, -0.3, 0.1), (s * 0.8, -0.17, 0.59), (s * 0.8, -0.36, 0.59)], 0.012, (1, 0, 0), carbon())
        for k in range(3 + 2 * stage):
            x = 0.46 * (k / (2 + 2 * stage) * 2 - 1)
            p.plate([(x, 1.95, 0.07), (x, 2.48 + 0.05 * stage, 0.12), (x, 2.48 + 0.05 * stage, 0.27), (x, 1.95, 0.12)], 0.012, (1, 0, 0), carbon())
        p.done()


def export(name):
    bpy.ops.object.select_all(action="DESELECT")
    names = [o.name for o in made]
    assert len(set(n.split(".")[0] for n in names)) == len(names), names
    for o in made:
        o.select_set(True)
        for v in o.data.vertices:
            p = o.matrix_world @ v.co if o.name == "Rest" else v.co
            assert all(math.isfinite(c) for c in p), o.name
    os.makedirs(os.path.join(ASSETS, "parts"), exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=os.path.join(ASSETS, "parts", name + ".glb"), export_format="GLB", use_selection=True, export_yup=True)
    print("PARTS", name, sum(len(p.vertices) - 2 for o in {o.data.name: o for o in made}.values() for p in o.data.polygons), "triangles")


def sheet(name, out):  # -- car preview <folder>: pictures of the parts on the car
    sc = bpy.context.scene
    sc.render.engine = "BLENDER_WORKBENCH"
    sc.display.shading.color_type, sc.display.shading.show_cavity = "MATERIAL", True
    cam = bpy.data.cameras.new("c")
    co = bpy.data.objects.new("c", cam)
    sc.collection.objects.link(co)
    sc.camera, cam.type, cam.ortho_scale = co, "ORTHO", 5.9
    sc.render.resolution_x, sc.render.resolution_y = 600, 330
    cfg = CARS[name]
    wing = {"Car_RearWingBlade", "Car_Spoiler", "Car_SpoilerPostL", "Car_SpoilerPostR", "JDM_RearWing", "Body_Wing", "RW_Carbon", cfg.get("aero")}
    body = [o for o in bpy.data.objects if o.type == "MESH" and o not in made]
    for n in (1, 2, 3):
        for o in body:
            o.hide_render = o.name in wing or o.name.startswith(("Wheel", "RW", "Tire", "Rim", "Stripe")) or "Lugs" in o.name or "Caliper" in o.name
        for o in made:
            k = o.name.split("_")
            o.hide_render = not (o.name == "Rest" or (len(k) > 1 and k[1] == str(min(n, 2) if k[0] == "Kit" else n)))
        for view, d in (("a", (-0.75, -1, 0.42)), ("b", (0.75, 1, 0.42))):
            d = Vector(d).normalized()
            co.location, co.rotation_euler = Vector((0, 0, 0.6)) + d * 12, (-d).to_track_quat("-Z", "Y").to_euler()
            sc.render.filepath = os.path.join(out, "%s_%d%s.png" % (name, n, view))
            bpy.ops.render.render(write_still=True)


args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
out = args[args.index("preview") + 1] if "preview" in args else ""
for car in [a for a in args if a in CARS] or CARS:
    build(car)
    if out:
        sheet(car, out)
