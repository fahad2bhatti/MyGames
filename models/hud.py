# The controls on the screen, as they are in a car: steering wheel, pedals, gear lever, paddles, push buttons.
#   blender -b --factory-startup -P models/hud.py            -> assets/hud/*.png   (the signs on the buttons: tools/make_hud.py)
import bpy, math, os, sys
from mathutils import Vector
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "hud")
only = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
S = bpy.context.scene
for o in list(bpy.data.objects):
    bpy.data.objects.remove(o)
S.render.engine = "CYCLES"
S.cycles.samples = 48
S.cycles.use_denoising = False
S.render.film_transparent = True
S.render.image_settings.file_format = "PNG"
S.render.image_settings.color_mode = "RGBA"
S.view_settings.view_transform = "Standard"
W = bpy.data.worlds.new("w"); S.world = W
W.use_nodes = True
bg = next(n for n in W.node_tree.nodes if n.type == "BACKGROUND")
bg.inputs[0].default_value = (0.55, 0.6, 0.68, 1); bg.inputs[1].default_value = 0.55

def mat(name, col, rough, metal=0.0, bump=0.0, scale=40.0):
    m = bpy.data.materials.new(name); m.use_nodes = True
    t = m.node_tree; b = next(n for n in t.nodes if n.type == "BSDF_PRINCIPLED")
    b.inputs["Base Color"].default_value = (*col, 1); b.inputs["Roughness"].default_value = rough; b.inputs["Metallic"].default_value = metal
    if bump:
        n = t.nodes.new("ShaderNodeTexNoise"); n.inputs["Scale"].default_value = scale
        k = t.nodes.new("ShaderNodeBump"); k.inputs["Strength"].default_value = bump; k.inputs["Distance"].default_value = 0.02
        t.links.new(n.outputs[0], k.inputs["Height"]); t.links.new(k.outputs[0], b.inputs["Normal"])
    return m
LEATHER = mat("leather", (0.028, 0.028, 0.031), 0.5, 0, 0.5, 45)
PLASTIC = mat("plastic", (0.02, 0.021, 0.024), 0.38)
RUBBER = mat("rubber", (0.012, 0.012, 0.013), 0.6)
ALLOY = mat("alloy", (0.62, 0.64, 0.67), 0.28, 1.0, 0.08, 90)
DARK = mat("dark", (0.16, 0.17, 0.19), 0.3, 1.0)
CHROME = mat("chrome", (0.85, 0.86, 0.88), 0.12, 1.0)
RED = mat("red", (0.75, 0.03, 0.02), 0.4)
STITCH = mat("stitch", (0.55, 0.56, 0.58), 0.7)
parts = []
def add(o, m, smooth=True):
    o.data.materials.append(m)
    if smooth:
        for p in o.data.polygons: p.use_smooth = True
    parts.append(o); return o
def mesh(name, v, f, m):
    d = bpy.data.meshes.new(name); d.from_pydata(v, [], f); d.update()
    o = bpy.data.objects.new(name, d); S.collection.objects.link(o)
    return add(o, m)
def plate(x, y, w, h, z, t, r, m, bevel=0.02): # a slab with round corners, facing +Z
    c = bpy.data.curves.new("plate", "CURVE"); c.dimensions = "2D"; c.fill_mode = "BOTH"
    c.extrude = t / 2; c.bevel_depth = bevel; c.bevel_resolution = 4
    s = c.splines.new("POLY"); pts = []
    for cx, cy, a0 in ((1, 1, 0), (-1, 1, 90), (-1, -1, 180), (1, -1, 270)):
        for k in range(13):
            a = math.radians(a0 + 90 * k / 12)
            pts.append((cx * (w / 2 - r) + math.cos(a) * r, cy * (h / 2 - r) + math.sin(a) * r, 0, 1))
    s.points.add(len(pts) - 1)
    for p, q in zip(s.points, pts): p.co = q
    s.use_cyclic_u = True
    o = bpy.data.objects.new("plate", c); S.collection.objects.link(o); o.location = (x, y, z)
    c.materials.append(m); parts.append(o); return o
def ring(R, r, m, z=0.0, fat=None, n=160, k=24, a0=0.0, a1=math.tau): # fat(angle) -> times r
    v, f = [], []
    full = abs(a1 - a0 - math.tau) < 1e-6
    N = n if full else n + 1
    for i in range(N):
        a = a0 + (a1 - a0) * i / n; q = r * (fat(a) if fat else 1.0)
        for j in range(k):
            b = math.tau * j / k
            v.append(((R + math.cos(b) * q) * math.cos(a), (R + math.cos(b) * q) * math.sin(a), z + math.sin(b) * q))
    for i in range(n):
        for j in range(k):
            i2 = (i + 1) % N
            f.append((i * k + j, i2 * k + j, i2 * k + (j + 1) % k, i * k + (j + 1) % k))
    return mesh("ring", v, f, m)
def lathe(profile, m, n=96, x=0, y=0): # [(radius, z)]
    v = [(x + r * math.cos(math.tau * i / n), y + r * math.sin(math.tau * i / n), z) for r, z in profile for i in range(n)]
    f = [(a * n + i, a * n + (i + 1) % n, (a + 1) * n + (i + 1) % n, (a + 1) * n + i) for a in range(len(profile) - 1) for i in range(n)]
    f.append(tuple(range((len(profile) - 1) * n, len(profile) * n)))
    return mesh("lathe", v, f, m)

def lamp(at, size, power):
    l = bpy.data.lights.new("l", "AREA"); l.size = size; l.energy = power
    o = bpy.data.objects.new("l", l); S.collection.objects.link(o); o.location = at
    o.rotation_euler = (-Vector(at)).to_track_quat("-Z", "Y").to_euler()
lamp((-2.5, 4, 4.5), 2.2, 420); lamp((3.5, 1.5, 4), 1.5, 130); lamp((0, -3.5, 3), 3.0, 60)
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); S.collection.objects.link(cam); S.camera = cam
cam.data.type = "ORTHO"

def wheel():
    def near(a, b, w): return math.exp(-(((a - b + math.pi) % math.tau - math.pi) / w) ** 2)
    def fat(a): # thumb rests at ten to two, grips at quarter to three
        return 1.0 + 0.22 * (near(a, math.radians(33), 0.17) + near(a, math.radians(147), 0.17)) + 0.07 * (near(a, math.radians(5), 0.3) + near(a, math.radians(175), 0.3))
    ring(1.0, 0.118, LEATHER, fat=fat)
    for a in (58, 122, -38, 218): # seams between the pieces of leather
        b = math.radians(a)
        o = ring(0.122, 0.006, STITCH, n=48, k=8); o.location = (math.cos(b), math.sin(b), 0); o.rotation_euler = (math.pi / 2, 0, b)
    b = math.radians(90); o = ring(1.0, 0.121, RED, n=10, a0=b - 0.045, a1=b + 0.045)
    for side in (1, -1): # spokes
        plate(side * 0.58, -0.02, 0.72, 0.25, -0.03, 0.05, 0.07, DARK)
        plate(side * 0.56, -0.02, 0.44, 0.15, 0.03, 0.04, 0.05, PLASTIC)
        for k in range(3):
            plate(side * (0.45 + 0.11 * k), -0.02, 0.08, 0.09, 0.07, 0.01, 0.025, DARK, 0.008)
    for side in (1, -1):
        o = plate(side * 0.1, -0.6, 0.1, 0.74, -0.03, 0.05, 0.045, DARK); o.rotation_euler.z = side * 0.06
    lathe([(0.37, -0.05), (0.37, 0.05), (0.35, 0.09), (0.30, 0.13), (0.2, 0.155), (0.1, 0.165), (0.02, 0.168)], LEATHER)
    ring(0.372, 0.016, CHROME, 0.04)
    ring(0.13, 0.008, DARK, 0.163)
    return 2.3, 2.3, 768, 0

def pedal(w, h, nx, ny, sw, sh):
    plate(0, 0, w, h, 0, 0.06, 0.13, ALLOY, 0.03)
    plate(0, 0, w - 0.10, h - 0.10, 0.05, 0.02, 0.09, DARK, 0.008)
    for i in range(nx):
        for j in range(ny):
            x = (i - (nx - 1) / 2) * (w - 0.14) / nx; y = (j - (ny - 1) / 2) * (h - 0.14) / ny
            plate(x, y, sw, sh, 0.10, 0.05, min(sw, sh) * 0.48, RUBBER, 0.014)
            plate(x, y, sw * 0.45, sh * 0.6, 0.145, 0.012, min(sw * 0.45, sh * 0.6) * 0.45, ALLOY, 0.004)
    return w + 0.14, h + 0.14, None, 14

def gas(): return pedal(0.86, 2.1, 2, 6, 0.27, 0.22)
def brake(): return pedal(1.9, 1.6, 4, 3, 0.31, 0.34)
def lever():
    plate(0, -0.52, 1.7, 0.9, -0.3, 0.06, 0.2, DARK)
    for k in range(5): # the gaiter
        r = 0.62 - 0.1 * k
        o = lathe([(r, 0), (r * 1.05, 0.05), (r * 0.9, 0.12)], LEATHER); o.location = (0, -0.5 + 0.13 * k, -0.25 + 0.08 * k); o.scale = (1, 0.62, 1); o.rotation_euler.x = -0.5
    o = lathe([(0.1, 0), (0.1, 0.7)], CHROME); o.location = (0, 0.0, 0.1); o.rotation_euler.x = -1.2
    bpy.ops.mesh.primitive_uv_sphere_add(segments=64, ring_count=32, radius=0.56, location=(0, 0.42, 0.42)); k = add(bpy.context.object, LEATHER); k.scale = (1, 0.98, 0.7)
    ring(0.43, 0.022, CHROME, 0.69).location.y = 0.42
    lathe([(0.42, 0.68), (0.4, 0.715), (0.2, 0.73), (0.02, 0.732)], PLASTIC).location.y = 0.42
    return 2.0, 2.0, 512, 0
def paddle():
    plate(0, 0, 1.7, 0.95, 0, 0.07, 0.25, ALLOY, 0.04)
    plate(0, 0, 1.46, 0.71, 0.07, 0.01, 0.17, PLASTIC, 0.006)
    return 1.85, 1.1, None, 10
def push(): # dark button in a chrome ring
    ring(0.93, 0.055, CHROME, 0.02)
    lathe([(0.92, -0.02), (0.9, 0.04), (0.84, 0.07), (0.8, 0.05), (0.77, 0.06), (0.74, 0.10), (0.5, 0.085), (0.02, 0.08)], PLASTIC)
    return 2.05, 2.05, 384, 0

for make in (wheel, gas, brake, lever, paddle, push):
    if only and make.__name__ not in only: continue
    w, h, px, tilt = make()
    k = 512 / max(w, h) if px is None else px / max(w, h)
    S.render.resolution_x, S.render.resolution_y = round(w * k), round(h * k)
    a = math.radians(tilt)
    cam.location = (0, -10 * math.sin(a), 10 * math.cos(a)); cam.rotation_euler = (a, 0, 0); cam.data.ortho_scale = max(w, h)
    S.render.filepath = os.path.join(OUT, make.__name__ + ".png")
    bpy.ops.render.render(write_still=True)
    for o in parts: bpy.data.objects.remove(o)
    parts.clear()
