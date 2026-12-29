# Zuki Motors showroom.  blender -b --factory-startup -P models/garage.py [-- quick]
# One mesh with its light baked into one 2048 texture. The car stands at the origin on the round plate, nose to -Y (Godot +Z).
# The front (-Y) is open: the camera moves there. "-- quick" bakes few samples, for a look.
# Two nodes come out: Garage, and Floor, which menu.gd draws half clear over a mirrored copy of everything: a polished floor.
import math
import os
import sys
import bpy
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
QUICK = "quick" in sys.argv
PI = math.pi
W, BACK, FRONT, H = 8.5, 5.2, -11.0, 4.6
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
props = []  # everything that must stay out of the car space


def mat(name, color, emit=0.0, rough=0.8):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    b.inputs["Base Color"].default_value = (*color, 1)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Emission Color"].default_value = (*color, 1)
    b.inputs["Emission Strength"].default_value = emit
    return m


FLOOR, PLATE = mat("floor", (0.055, 0.058, 0.068)), mat("plate", (0.08, 0.084, 0.094))
WALL, DARK, STEEL = mat("wall", (0.075, 0.08, 0.095)), mat("dark", (0.012, 0.013, 0.016)), mat("steel", (0.2, 0.21, 0.23))
SHUTTER, PAINTED = mat("shutter", (0.13, 0.14, 0.16)), mat("painted", (0.4, 0.4, 0.4))
YELLOW, WHITE = mat("yellow", (0.85, 0.47, 0.03)), mat("white", (0.62, 0.63, 0.65))
RED, TEAL, GREEN, PINK = mat("red", (0.5, 0.03, 0.02)), mat("teal", (0.01, 0.28, 0.32)), mat("green", (0.04, 0.24, 0.06)), mat("pink", (0.55, 0.05, 0.18))
WOOD, RUBBER = mat("wood", (0.2, 0.09, 0.03)), mat("rubber", (0.012, 0.012, 0.013))
LAMP, GLOW, STRIP = mat("lamp", (0.86, 0.93, 1.0), 15.0), mat("glow", (1.0, 0.62, 0.16), 5.0), mat("strip", (0.62, 0.8, 1.0), 7.0)


def link(name, me, m, pos, solid):
    o = bpy.data.objects.new(name, me)
    me.materials.append(m)
    scene.collection.objects.link(o)
    o.location = pos
    if solid:
        props.append(o)
    return o


def box(name, pos, size, m, rot=(0, 0, 0), solid=True):
    h = Vector(size) / 2
    v = [(x * h.x, y * h.y, z * h.z) for x in (-1, 1) for y in (-1, 1) for z in (-1, 1)]
    f = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]
    me = bpy.data.meshes.new(name)
    me.from_pydata(v, [], f)
    o = link(name, me, m, pos, solid)
    o.rotation_euler = [math.radians(a) for a in rot]
    return o


def cyl(name, pos, r, h, m, seg=24, solid=True, rot=(0, 0, 0)):
    v = [(r * math.cos(2 * PI * i / seg), r * math.sin(2 * PI * i / seg), z) for z in (-h / 2, h / 2) for i in range(seg)]
    f = [(i, (i + 1) % seg, (i + 1) % seg + seg, i + seg) for i in range(seg)] + [tuple(range(seg))[::-1], tuple(range(seg, 2 * seg))]
    me = bpy.data.meshes.new(name)
    me.from_pydata(v, [], f)
    o = link(name, me, m, pos, solid)
    o.rotation_euler = [math.radians(a) for a in rot]
    return o


def ring(name, r0, r1, z, m, a0=0.0, a1=2 * PI, seg=72):
    v, f = [], []
    for i in range(seg + 1):
        a = a0 + (a1 - a0) * i / seg
        v += [(r0 * math.cos(a), r0 * math.sin(a), 0), (r1 * math.cos(a), r1 * math.sin(a), 0)]
    f = [(2 * i, 2 * i + 1, 2 * i + 3, 2 * i + 2) for i in range(seg)]
    me = bpy.data.meshes.new(name)
    me.from_pydata(v, [], f)
    return link(name, me, m, (0, 0, z), False)


def flat(name, pts, y, m):  # a flat shape on the back wall: (x, z) outline
    me = bpy.data.meshes.new(name)
    me.from_pydata([(x, 0, z) for x, z in pts], [], [tuple(range(len(pts)))])
    return link(name, me, m, (0, y, 0), True)


def text(body, pos, size, m, rot=(90, 0, 0), deep=0.0):
    c = bpy.data.curves.new(body, "FONT")
    c.body, c.size, c.align_x, c.align_y, c.extrude, c.shear = body, size, "CENTER", "CENTER", deep, 0.22
    c.materials.append(m)
    o = bpy.data.objects.new(body, c)
    scene.collection.objects.link(o)
    o.location, o.rotation_euler = pos, [math.radians(a) for a in rot]
    return o


# ---- room ----
mid = (BACK + FRONT) / 2
deep = BACK - FRONT
# the floor leaves out the round plate: two layers of a half clear floor would hide what it mirrors
v, f = [], []
turns = sorted([2 * PI * i / 72 for i in range(72)] + [math.atan2(y, x) % (2 * PI) for x in (-W, W) for y in (BACK, FRONT)])
for a in turns:
    c, s = math.cos(a), math.sin(a)
    far = min((W if c > 0 else -W) / c if abs(c) > 1e-6 else 99, (BACK if s > 0 else FRONT) / s if abs(s) > 1e-6 else 99)
    v += [(3.06 * c, 3.06 * s, 0), (far * c, far * s, 0)]
for i in range(len(turns)):
    k = (i + 1) % len(turns)
    f.append((2 * i, 2 * i + 1, 2 * k + 1, 2 * k))
me = bpy.data.meshes.new("Floor")
me.from_pydata(v, [], f)
link("Floor", me, FLOOR, (0, 0, 0), False)
box("Wall_Back", (0, BACK + 0.05, H / 2), (2 * W, 0.1, H), WALL)
for s in (-1, 1):
    box("Wall_Side", (s * (W + 0.05), mid, H / 2), (0.1, deep, H), WALL)
    for y in (BACK - 0.2, 1.6, -2.0, -5.6):  # columns, each with a line of light
        box("Column", (s * (W - 0.12), y, H / 2), (0.24, 0.34, H), DARK)
        box("Column_Light", (s * (W - 0.25), y, 2.2), (0.02, 0.05, 3.4), STRIP)
    box("Kerb", (s * (W - 0.04), mid, 0.12), (0.08, deep, 0.24), DARK)
box("Ceiling", (0, mid, H + 0.05), (2 * W, deep, 0.1), DARK, solid=False)
for y in (3.4, 0.6, -2.2, -5.0):
    box("Beam", (0, y, H - 0.14), (2 * W, 0.16, 0.28), DARK)

# the road runs through the shop: two solid edges and a dashed yellow middle, out of the shutter towards the camera
for s in (-1, 1):
    for y0, y1 in ((BACK, 1.4), (-1.4, FRONT)):  # not under the plate
        box("Edge_Line", (s * 2.75, (y0 + y1) / 2, 0.002), (0.1, y0 - y1, 0.004), WHITE, solid=False)
for k in range(9):
    y = BACK - 0.9 - k * 1.8
    if abs(y) > 3.0:
        box("Dash", (0, y, 0.002), (0.12, 0.95, 0.004), YELLOW, solid=False)
ring("Plate", 0.0, 2.95, 0.006, PLATE)
ring("Plate_Edge", 2.95, 3.0, 0.008, DARK)
ring("Plate_Glow", 3.0, 3.06, 0.009, GLOW)
for k in range(24):  # tick marks like a speedometer
    a = 2 * PI * k / 24
    ring("Tick", 2.62 if k % 3 == 0 else 2.76, 2.88, 0.009, WHITE if k % 3 else YELLOW, a - 0.008, a + 0.008, 1)

# ---- back wall: roller shutter, lit sign, truck-art band ----
box("Shutter_Frame", (0, BACK - 0.04, 1.42), (5.5, 0.1, 2.9), DARK)
for k in range(17):
    box("Shutter_Rib", (0, BACK - 0.11, 0.1 + k * 0.158), (5.1, 0.07, 0.1), SHUTTER, (28, 0, 0))
for s in (-1, 1):
    for k in range(7):  # hazard stripes on the posts
        z = 0.22 + k * 0.4
        flat("Hazard", [(s * 2.6 - 0.1, z), (s * 2.6 + 0.1, z + 0.14), (s * 2.6 + 0.1, z + 0.3), (s * 2.6 - 0.1, z + 0.16)], BACK - 0.1, YELLOW)
text("ZUKI MOTORS", (0, BACK - 0.2, 1.72), 0.5, PAINTED)  # painted on the shutter, as shops do it: higher up it ran behind the pages' titles
box("Shutter_Line", (0, BACK - 0.19, 1.36), (3.4, 0.01, 0.04), PAINTED)
box("Lintel_Light", (0, BACK - 0.06, 3.0), (5.5, 0.05, 0.045), GLOW)


def flower(x, z, r, petals, core, leaf):
    y = BACK - 0.03
    for k in range(8):
        a = 2 * PI * k / 8
        c, s = math.cos(a), math.sin(a)
        flat("Petal", [(x + r * (u * c - v * s), z + r * (u * s + v * c)) for u, v in ((0.22, 0), (0.55, -0.24), (0.86, -0.16), (1.0, 0), (0.86, 0.16), (0.55, 0.24))], y, petals)
    flat("Core", [(x + r * 0.3 * math.cos(2 * PI * k / 14), z + r * 0.3 * math.sin(2 * PI * k / 14)) for k in range(14)], y - 0.004, core)
    for k in range(4):
        a = 2 * PI * (k + 0.5) / 4
        q = (x + r * 1.18 * math.cos(a), z + r * 1.18 * math.sin(a))
        flat("Leaf", [(q[0] + d[0] * r * 0.2, q[1] + d[1] * r * 0.2) for d in ((-1, 0), (0, -1), (1, 0), (0, 1))], y, leaf)


for s in (-1, 1):  # panels of painted truck art left and right of the shutter
    x0, x1 = s * 3.05, s * 8.3
    lo, hi = min(x0, x1), max(x0, x1)
    for z in (2.62, 3.62):
        box("Art_Rail", ((lo + hi) / 2, BACK - 0.03, z), (hi - lo, 0.05, 0.05), YELLOW)
    flat("Art_Back", [(lo, 2.64), (hi, 2.64), (hi, 3.6), (lo, 3.6)], BACK - 0.012, RED)
    n = 5
    step = (hi - lo) / n
    for k in range(n):
        flower(lo + step * (k + 0.5), 3.12, 0.33, (YELLOW, WHITE)[k % 2], (TEAL, PINK)[k % 2], (GREEN, TEAL)[k % 2])
        for z, up in ((2.65, 1), (3.59, -1)):
            for j in range(4):
                a = lo + step * (k + j / 4)
                flat("Tooth", [(a, z), (a + step / 4, z), (a + step / 8, z + up * 0.13)], BACK - 0.02, (TEAL, YELLOW)[j % 2])

# ---- left: tool wall and bench ----
box("Pegboard", (-5.6, BACK - 0.03, 1.72), (4.6, 0.05, 1.25), STEEL)
for i in range(13):
    x = -7.6 + i * 0.33
    n = 0.42 + 0.12 * (i % 3)
    box("Tool", (x, BACK - 0.08, 2.05 - n / 2), (0.05, 0.04, n), WHITE)
    box("Tool_Head", (x, BACK - 0.08, 2.08), (0.15, 0.05, 0.1), (RED, STEEL, YELLOW)[i % 3])
box("Bench_Top", (-5.6, BACK - 0.45, 0.92), (4.6, 0.85, 0.07), WOOD)
for k in range(4):
    x = -7.33 + k * 1.15
    box("Cabinet", (x, BACK - 0.45, 0.45), (1.1, 0.78, 0.86), RED)
    for z in (0.22, 0.46, 0.7):
        box("Drawer", (x, BACK - 0.86, z), (0.98, 0.03, 0.2), RED)
        box("Handle", (x, BACK - 0.89, z + 0.05), (0.7, 0.03, 0.025), STEEL)
box("Vice", (-7.2, BACK - 0.6, 1.05), (0.24, 0.3, 0.2), STEEL)
box("Case", (-6.1, BACK - 0.45, 1.06), (0.55, 0.35, 0.22), TEAL, (0, 0, 9))
for i, m in enumerate((YELLOW, TEAL, WHITE, PINK, GREEN)):
    cyl("Spray", (-4.9 + i * 0.16, BACK - 0.35, 1.08), 0.055, 0.24, m, 14)
# an engine on a stand
box("Engine_Block", (-6.6, 1.3, 0.98), (0.62, 0.86, 0.46), STEEL)
for s in (-1, 1):
    box("Engine_Head", (-6.6 + s * 0.27, 1.3, 1.24), (0.28, 0.84, 0.24), RED, (0, s * 32, 0))
    box("Stand_Leg", (-6.6 + s * 0.3, 1.3, 0.38), (0.07, 0.07, 0.72), YELLOW)
    box("Stand_Foot", (-6.6 + s * 0.3, 1.3, 0.05), (0.09, 1.1, 0.08), YELLOW)
for k in range(4):
    cyl("Runner", (-6.6, 0.98 + k * 0.21, 1.36), 0.06, 0.2, WHITE, 14)
cyl("Pulley", (-6.6, 0.84, 0.92), 0.17, 0.08, RUBBER, 20, rot=(90, 0, 0))

# ---- right: tyre rack, crates, drums ----
for x in (3.7, 6.0, 8.2):
    box("Rack_Post", (x, BACK - 0.45, 1.2), (0.07, 0.7, 2.4), YELLOW)
for z in (0.32, 1.32):
    for y in (BACK - 0.7, BACK - 0.22):
        box("Rack_Bar", (5.95, y, z), (4.5, 0.05, 0.06), YELLOW)
    for k in range(13):
        x = 3.98 + k * 0.33
        if abs(x - 6.0) < 0.12:
            continue
        cyl("Tyre", (x, BACK - 0.46, z + 0.38), 0.36, 0.24, RUBBER, 24, rot=(0, 90, 0))
        cyl("Tyre_Rim", (x, BACK - 0.46, z + 0.38), 0.21, 0.25, (STEEL, YELLOW, WHITE)[k % 3], 18, rot=(0, 90, 0))
for y, m in ((2.2, TEAL), (1.45, RED)):
    cyl("Drum", (7.4, y, 0.48), 0.33, 0.96, m, 28)
    for z in (0.32, 0.64):
        cyl("Drum_Band", (7.4, y, z), 0.342, 0.03, STEEL, 28)
box("Crate", (6.4, 2.5, 0.35), (0.8, 0.7, 0.7), WOOD, (0, 0, 14))
box("Crate", (6.45, 2.5, 0.9), (0.55, 0.5, 0.4), WOOD, (0, 0, -8))
for i in range(4):
    cyl("Tyre_Pile", (-7.3, -1.0, 0.13 + i * 0.25), 0.37, 0.24, RUBBER, 24)
    cyl("Tyre_Hole", (-7.3, -1.0, 0.13 + i * 0.25), 0.2, 0.245, DARK, 18)

# ---- lights: long tubes in the direction of the road, and warm washes on the walls ----
for x in (-3.4, -1.15, 1.15, 3.4):
    for y0, y1 in ((3.3, 0.7), (0.5, -2.1), (-2.3, -4.9)):
        box("Tube_Case", (x, (y0 + y1) / 2, H - 0.33), (0.2, y0 - y1, 0.06), DARK, solid=False)
        box("Tube", (x, (y0 + y1) / 2, H - 0.37), (0.1, y0 - y1 - 0.1, 0.03), LAMP, solid=False)
ring("Halo", 2.25, 2.42, H - 0.62, LAMP)  # over the car: the polished floor shows it
ring("Halo_Case", 2.2, 2.47, H - 0.58, DARK)
for s in (-1, 1):
    box("Wall_Strip", (s * (W - 0.03), -2.0, 2.35), (0.03, 6.8, 0.045), GLOW)

bpy.context.view_layer.update()
for o in props:  # nothing solid may enter the 6.2 x 6.2 m car space
    pts = [o.matrix_world @ Vector(c) for c in o.bound_box]
    lo, hi = [min(p[i] for p in pts) for i in range(3)], [max(p[i] for p in pts) for i in range(3)]
    assert not (lo[0] < 3.1 and hi[0] > -3.1 and lo[1] < 3.1 and hi[1] > -3.1 and lo[2] < 2.0), o.name + " is in the car space"

# ---- one mesh, light baked into one texture ----
world = bpy.data.worlds.new("w")
scene.world = world
world.use_nodes = True
bg = next(n for n in world.node_tree.nodes if n.type == "BACKGROUND")
bg.inputs["Color"].default_value, bg.inputs["Strength"].default_value = (0.45, 0.55, 0.8, 1), 0.12
for x, y, z, e, c in [(0, -6.5, 3.6, 230, (1, 0.96, 0.9)), (-5.6, 2.6, 3.7, 150, (1, 0.8, 0.55)), (5.9, 2.6, 3.7, 150, (1, 0.8, 0.55)), (0, 2.6, 3.9, 110, (1, 0.8, 0.55))]:
    l = bpy.data.lights.new("lamp", "AREA")
    l.energy, l.size, l.color = e, 1.6, c
    o = bpy.data.objects.new("lamp", l)
    o.location = (x, y, z)
    if y > 0:  # wall washers look at the back wall
        o.rotation_euler = (math.radians(52), 0, 0)
    scene.collection.objects.link(o)
scene.render.engine = "CYCLES"
scene.cycles.samples = 12 if QUICK else 40  # 6 minutes without a graphics card
prefs = bpy.context.preferences.addons["cycles"].preferences
for kind in ("OPTIX", "CUDA", "HIP", "ONEAPI"):
    try:
        prefs.compute_device_type = kind
        prefs.get_devices()
        if any(d.type == kind for d in prefs.devices):
            for d in prefs.devices:
                d.use = True
            scene.cycles.device = "GPU"
            break
    except TypeError:
        pass
print("BAKE on", scene.cycles.device)
bpy.ops.object.select_all(action="DESELECT")
for o in scene.collection.objects:
    o.select_set(o.type in {"MESH", "FONT"})
bpy.context.view_layer.objects.active = scene.collection.objects["Floor"]
bpy.ops.object.convert(target="MESH")
bpy.ops.object.join()
room = bpy.context.view_layer.objects.active
room.name = "Garage"
bpy.ops.object.mode_set(mode="EDIT")
bpy.ops.mesh.select_all(action="SELECT")
bpy.ops.uv.smart_project(angle_limit=math.radians(66), island_margin=0.0008)
bpy.ops.object.mode_set(mode="OBJECT")
img = bpy.data.images.new("garage_baked", 2048, 2048)
for m in room.data.materials:
    n = m.node_tree.nodes.new("ShaderNodeTexImage")
    n.image = img
    m.node_tree.nodes.active = n
scene.render.bake.margin = 5
bpy.ops.object.bake(type="COMBINED")
img.filepath_raw = os.path.join(HERE, "garage_baked.png")
img.file_format = "PNG"
img.save()
img.pack()
flat_m = bpy.data.materials.new("Mat_GarageBaked")  # the game draws it unshaded
flat_m.use_nodes = True
tex = flat_m.node_tree.nodes.new("ShaderNodeTexImage")
tex.image = img
flat_m.node_tree.links.new(tex.outputs["Color"], next(n for n in flat_m.node_tree.nodes if n.type == "BSDF_PRINCIPLED").inputs["Base Color"])
room.data.materials.clear()
room.data.materials.append(flat_m)
for p in room.data.polygons:
    p.material_index = 0
tris = sum(len(p.vertices) - 2 for p in room.data.polygons)
print("REPORT tris", tris)
assert tris < 60000
# what lies on the ground and looks up becomes the node Floor
bpy.ops.object.mode_set(mode="EDIT")
bpy.ops.mesh.select_all(action="DESELECT")
bpy.ops.object.mode_set(mode="OBJECT")
for p in room.data.polygons:
    p.select = p.normal.z > 0.5 and all((room.matrix_world @ room.data.vertices[i].co).z < 0.012 for i in p.vertices)
bpy.ops.object.mode_set(mode="EDIT")
bpy.ops.mesh.separate(type="SELECTED")
bpy.ops.object.mode_set(mode="OBJECT")
floor = next(o for o in bpy.context.selected_objects if o != room)
floor.name = "Floor"
print("REPORT floor", len(floor.data.polygons), "faces, room", len(room.data.polygons))
bpy.ops.object.select_all(action="DESELECT")
room.select_set(True)
floor.select_set(True)
bpy.ops.export_scene.gltf(filepath=os.path.join(HERE, "..", "assets", "garage.glb"), export_format="GLB", use_selection=True)
