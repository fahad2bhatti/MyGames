# The great mosque at the head of Faisal Avenue, for scripts/islamabad.gd: a folded white tent between four minarets.
# Sizes by eye from the building's known height; its terrace is made in the game from the outline on the map.
#   blender -b --factory-startup -P models/faisal_masjid.py [-- preview folder]      (5 s) -> assets/faisal_masjid.glb
# Origin: middle of the hall, on the terrace. -y here (+z in the game) is the side with the entrance steps.
import math, os, sys
import bpy, bmesh
from mathutils import Matrix, Vector

HOME = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
S = 33.0      # from the middle to a corner of the tent, along x and y
TOP = 40.0
OUT = 41.0    # the minarets
SHAFT = 60.0
TIP = 79.0

bpy.ops.wm.read_factory_settings(use_empty=True)
mats = {}
for nm, c, rough, metal in (("White", (0.80, 0.79, 0.75), 0.55, 0), ("Shade", (0.52, 0.52, 0.50), 0.7, 0), ("Glass", (0.05, 0.09, 0.12), 0.12, 0), ("Gold", (0.85, 0.58, 0.16), 0.3, 1)):
    m = bpy.data.materials.new(nm)
    m.use_nodes = True
    b = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    b.inputs["Base Color"].default_value = (*c, 1)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    mats[nm] = m
NAMES = list(mats)
bm = bmesh.new()

def slab(points, thick, mat): # a flat panel with its outside where the points turn anticlockwise; the back `thick` m behind
    p = [Vector(q) for q in points]
    n = (p[1] - p[0]).cross(p[2] - p[0]).normalized() * thick
    a, b = [bm.verts.new(q) for q in p], [bm.verts.new(q - n) for q in p]
    f = [bm.faces.new(a), bm.faces.new(b[::-1])]
    for i in range(len(p)):
        j = (i + 1) % len(p)
        f.append(bm.faces.new((a[i], b[i], b[j], a[j])))
    for g in f:
        g.material_index = NAMES.index(mat)

def prism(cx, cy, r0, r1, z0, z1, mat, sides=4, turn=math.pi / 4): # r: to a corner
    ring = lambda r, z: [bm.verts.new((cx + r * math.cos(turn + k * math.tau / sides), cy + r * math.sin(turn + k * math.tau / sides), z)) for k in range(sides)]
    a = ring(r0, z0)
    faces = []
    if r1 > 0.01:
        b = ring(r1, z1)
        faces.append(bm.faces.new(b))
        faces += [bm.faces.new((a[i], a[(i + 1) % sides], b[(i + 1) % sides], b[i])) for i in range(sides)]
    else:
        t = bm.verts.new((cx, cy, z1))
        faces += [bm.faces.new((a[i], a[(i + 1) % sides], t)) for i in range(sides)]
    for f in faces:
        f.material_index = NAMES.index(mat)

for k in range(4):
    turn = Matrix.Rotation(k * math.pi / 2, 3, "Z")
    at = lambda x, y, z: turn @ Vector((x, y, z))
    a, b, top = at(-S, -S, 0.6), at(S, -S, 0.6), Vector((0, 0, TOP))
    ridge = at(0, -S * 0.60, 26.0)                   # where the two roof planes of a side fold inwards
    slab([a, ridge, top], 1.1, "White")
    slab([ridge, b, top], 1.1, "White")
    inner = at(0, -S * 0.90, 15.5)                   # a second, lower fold in front of it
    ia, ib = at(-S * 0.66, -S * 0.99, 0.4), at(S * 0.66, -S * 0.99, 0.4)
    back = at(0, -S * 0.55, 21.0)
    slab([ia, inner, back], 0.8, "White")
    slab([inner, ib, back], 0.8, "White")
    slab([at(-S * 0.62, -S * 0.93, 0), at(S * 0.62, -S * 0.93, 0), at(0, -S * 0.86, 14.4)], 0.3, "Glass")
    for i in range(-5, 6):                           # mullions
        x = i * 3.3
        h = 14.0 * (1 - abs(x) / (S * 0.62))
        if h > 1.5:
            prism(*(at(x, -S * 0.945, 0).xy), 0.30, 0.22, 0, h, "White")
    slab([at(-S * 0.97, -S * 0.90, 0), at(S * 0.97, -S * 0.90, 0), at(0, -S * 0.58, 25.0)], 0.4, "Shade")
prism(0, 0, 1.6, 1.2, TOP - 1.0, TOP + 1.2, "White")

def crescent(cx, cy, z, r):
    prism(cx, cy, 0.22, 0.12, z, z + 2.4, "Gold", 6)
    ring = []
    for i in range(13):
        a = math.radians(-60 + 300 * i / 12) + math.pi / 2 + math.radians(30) + math.radians(-60)
        w = 0.34 * r * math.sin(math.pi * i / 12) + 0.03
        ring.append((Vector((math.cos(a), 0, math.sin(a))), w))
    mid = Vector((cx, cy, z + 2.4 + r))
    for (d0, w0), (d1, w1) in zip(ring, ring[1:]):
        for s in (-1, 1):
            q = [mid + d0 * r, mid + d1 * r, mid + d1 * (r - w1), mid + d0 * (r - w0)]
            q = [v + Vector((0, 0.09 * s, 0)) for v in q]
            f = bm.faces.new([bm.verts.new(v) for v in (q if s < 0 else q[::-1])])
            f.material_index = NAMES.index("Gold")

for sx in (-1, 1):
    for sy in (-1, 1):
        x, y = sx * OUT, sy * OUT
        prism(x, y, 3.9, 3.9, -5.0, 1.2, "White")
        prism(x, y, 2.15, 1.75, 1.2, SHAFT, "Shade") # the core, in the shadow of four ribs
        for a in (-1, 1):
            for b in (-1, 1):
                prism(x + a * 1.35, y + b * 1.35, 1.25, 1.0, 1.2, SHAFT, "White")
        prism(x, y, 3.3, 3.9, SHAFT - 1.4, SHAFT, "White")
        prism(x, y, 3.9, 3.9, SHAFT, SHAFT + 1.0, "White")
        prism(x, y, 2.7, 0.0, SHAFT + 1.0, TIP, "White")
        crescent(x, y, TIP - 1.6, 1.0)
crescent(0, 0, TOP + 1.0, 1.7)

me = bpy.data.meshes.new("Masjid")
bm.normal_update()
bm.to_mesh(me)
bm.free()
for nm in NAMES:
    me.materials.append(mats[nm])
ob = bpy.data.objects.new("Masjid", me)
bpy.context.scene.collection.objects.link(ob)
me.calc_loop_triangles()
print("masjid", len(me.loop_triangles), "triangles, size", tuple(round(v, 1) for v in ob.dimensions))
bpy.ops.export_scene.gltf(filepath=HOME + "/assets/faisal_masjid.glb", export_format="GLB", export_yup=True, export_apply=True)

if "--" in sys.argv:
    folder = sys.argv[sys.argv.index("--") + 1]
    sc = bpy.context.scene
    bpy.ops.mesh.primitive_plane_add(size=900)
    sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN"))
    sun.data.energy = 3.5
    sun.rotation_euler = (math.radians(50), 0, math.radians(40))
    sc.collection.objects.link(sun)
    sc.world = bpy.data.worlds.new("W")
    sc.world.use_nodes = True
    next(n for n in sc.world.node_tree.nodes if n.type == "BACKGROUND").inputs[0].default_value = (0.45, 0.62, 0.85, 1)
    cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
    sc.collection.objects.link(cam)
    sc.camera, sc.render.engine, sc.cycles.samples, sc.cycles.use_denoising = cam, "CYCLES", 8, True
    sc.render.resolution_x, sc.render.resolution_y = 800, 560
    for nm, at, to in (("front", (0, -170, 8), (0, 0, 32)), ("corner", (135, -125, 34), (0, 0, 28))):
        cam.location = at
        cam.rotation_euler = (Vector(to) - Vector(at)).to_track_quat("-Z", "Y").to_euler()
        sc.render.filepath = "%s/masjid_%s.png" % (folder, nm)
        bpy.ops.render.render(write_still=True)
