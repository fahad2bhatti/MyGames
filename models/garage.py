# Zuki Motors garage.  blender -b --factory-startup -P models/garage.py
# Stage 1: block layout only. Room: X = -5..5, Y = -3.5..3.5 (front open), car space 6 x 3 m in the middle.
import math
import os
import bpy
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "renders")
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
props = []  # everything that must stay out of the car space


def mat(name, color, emit=0.0):
    m = bpy.data.materials.get(name)
    if m:
        return m
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    b.inputs["Base Color"].default_value = (*color, 1)
    b.inputs["Roughness"].default_value = 0.8
    b.inputs["Emission Color"].default_value = (*color, 1)
    b.inputs["Emission Strength"].default_value = emit
    return m


FLOOR, WALL = mat("floor", (0.13, 0.12, 0.11)), mat("wall", (0.22, 0.17, 0.13))
WOOD, METAL = mat("wood", (0.25, 0.11, 0.035)), mat("metal", (0.18, 0.19, 0.2))
RED, BLUE, GREEN = mat("red", (0.35, 0.02, 0.015)), mat("blue", (0.02, 0.08, 0.3)), mat("green", (0.03, 0.2, 0.06))
YELLOW, PAPER = mat("yellow", (0.7, 0.45, 0.02)), mat("paper", (0.7, 0.66, 0.55))
OIL, TUBE = mat("oil", (0.008, 0.006, 0.004)), mat("tube", (0.85, 0.93, 1.0), 6.0)


def link(name, me, m, pos, solid):
    o = bpy.data.objects.new(name, me)
    me.materials.append(m)
    scene.collection.objects.link(o)
    o.location = pos
    if solid:
        props.append(o)
    return o


def box(name, pos, size, m, rot=0.0, solid=True):
    h = Vector(size) / 2
    v = [(x * h.x, y * h.y, z * h.z) for x in (-1, 1) for y in (-1, 1) for z in (-1, 1)]
    f = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]
    me = bpy.data.meshes.new(name)
    me.from_pydata(v, [], f)
    o = link(name, me, m, pos, solid)
    o.rotation_euler.z = math.radians(rot)
    return o


def cyl(name, pos, r, h, m, seg=12, solid=True):
    v = [(r * math.cos(2 * math.pi * i / seg), r * math.sin(2 * math.pi * i / seg), z) for z in (-h / 2, h / 2) for i in range(seg)]
    f = [(i, (i + 1) % seg, (i + 1) % seg + seg, i + seg) for i in range(seg)]
    f += [tuple(range(seg))[::-1], tuple(range(seg, 2 * seg))]
    me = bpy.data.meshes.new(name)
    me.from_pydata(v, [], f)
    return link(name, me, m, pos, solid)


def text(body, pos, size, m, rot=(90, 0, 0)):
    c = bpy.data.curves.new(body, "FONT")
    c.body, c.size, c.align_x, c.align_y = body, size, "CENTER", "CENTER"
    c.materials.append(m)
    o = bpy.data.objects.new(body, c)
    scene.collection.objects.link(o)
    o.location, o.rotation_euler = pos, [math.radians(a) for a in rot]
    return o


# room
box("Floor", (0, 0, -0.05), (10, 7, 0.1), FLOOR, solid=False)
box("Wall_Back", (0, 3.55, 1.75), (10.2, 0.1, 3.5), WALL)
for s in (-1, 1):
    box("Wall_Side", (s * 5.05, 0, 1.75), (0.1, 7, 3.5), WALL)
# sign
box("Sign_Board", (0, 3.47, 2.3), (3.6, 0.05, 0.62), METAL)
text("ZUKI MOTORS", (0, 3.43, 2.3), 0.42, YELLOW)
# wooden work table (back left) with helmet, drill, spray cans
box("Table_Top", (-2.9, 2.95, 0.92), (2.4, 0.85, 0.09), WOOD)
for x in (-4.0, -1.8):
    for y in (2.62, 3.28):
        box("Table_Leg", (x, y, 0.44), (0.11, 0.11, 0.88), WOOD)
cyl("Helmet", (-3.65, 2.85, 1.13), 0.19, 0.3, RED, 16)
box("Drill_Body", (-2.8, 2.8, 1.07), (0.34, 0.12, 0.13), BLUE, 20)
box("Drill_Grip", (-2.86, 2.78, 0.99), (0.09, 0.09, 0.07), METAL, 20)
for i, m in enumerate((RED, BLUE, GREEN, YELLOW)):
    cyl("Spray_Can", (-2.25 + i * 0.17, 3.12, 1.09), 0.062, 0.25, m)
# tool wall above the table
box("Pegboard", (-2.9, 3.47, 1.85), (2.4, 0.04, 1.1), WOOD)
for i in range(7):
    x = -3.85 + i * 0.32
    box("Tool", (x, 3.42, 1.9 - 0.05 * (i % 3)), (0.06, 0.05, 0.45 + 0.08 * (i % 2)), METAL)
    box("Tool_Head", (x, 3.42, 2.18 - 0.05 * (i % 3)), (0.17, 0.05, 0.09), METAL)
# shelf (back right) with boxes and cans
for x in (1.9, 4.1):
    box("Shelf_Post", (x, 3.25, 1.1), (0.07, 0.45, 2.2), METAL)
for k, z in enumerate((0.35, 1.05, 1.75)):
    box("Shelf_Board", (3.0, 3.25, z), (2.3, 0.45, 0.05), METAL)
    for i in range(3):
        if (i + k) % 3:
            box("Shelf_Box", (2.3 + i * 0.7, 3.25, z + 0.18), (0.48, 0.34, 0.3), WOOD, 6 * (i - 1))
        else:
            cyl("Shelf_Can", (2.3 + i * 0.7, 3.25, z + 0.17), 0.14, 0.29, GREEN if k else RED)
# toolbox cabinet (right wall), tyre stack and barrel (left wall)
box("Toolbox", (4.6, 0.9, 0.5), (0.6, 1.3, 1.0), RED)
for z in (0.3, 0.55, 0.8):
    box("Drawer_Handle", (4.28, 0.9, z), (0.04, 1.0, 0.04), METAL)
box("Toolbox_Hand", (4.55, 0.7, 1.12), (0.3, 0.55, 0.24), BLUE, 8)
for i in range(4):
    cyl("Tyre", (-4.45, 0.9, 0.13 + i * 0.26), 0.36, 0.24, OIL, 20)
cyl("Barrel", (-4.45, -0.4, 0.5), 0.33, 1.0, BLUE, 20)
# hanging tube lights
for x in (-1.6, 1.6):
    box("Tube_Cover", (x, 0.3, 2.78), (1.35, 0.2, 0.07), METAL)
    box("Tube", (x, 0.3, 2.72), (1.25, 0.07, 0.05), TUBE)
    for d in (-0.55, 0.55):
        box("Tube_Wire", (x + d, 0.3, 3.16), (0.015, 0.015, 0.69), OIL)
# floor: oil stains and papers (flat, allowed inside the car space)
for x, y, r in [(-1.4, -0.3, 0.45), (0.9, 0.5, 0.3), (1.25, 0.3, 0.17), (-3.6, -1.9, 0.35), (3.4, -1.2, 0.25)]:
    cyl("Oil_Stain", (x, y, 0.003), r, 0.004, OIL, 18, solid=False)
for x, y, a in [(-3.2, 1.9, 25), (-2.6, -2.2, -15), (2.4, 2.1, 50), (3.7, -2.0, 5), (0.4, -2.3, -35)]:
    box("Paper", (x, y, 0.008), (0.3, 0.21, 0.004), PAPER, a, solid=False)

# nothing solid may enter the 6 x 3 m car space (up to 1.5 m high)
bpy.context.view_layer.update()
for o in props:
    pts = [o.matrix_world @ Vector(c) for c in o.bound_box]
    lo = [min(p[i] for p in pts) for i in range(3)]
    hi = [max(p[i] for p in pts) for i in range(3)]
    assert not (lo[0] < 3 and hi[0] > -3 and lo[1] < 1.5 and hi[1] > -1.5 and lo[2] < 1.5), o.name + " is in the car space"
tris = sum(len(p.vertices) - 2 for o in scene.collection.objects if o.type == "MESH" for p in o.data.polygons)
print(f"REPORT tris={tris}")
assert tris < 60000
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(HERE, "garage.blend"))

# ---- preview renders (not saved into the .blend) ----
world = bpy.data.worlds.new("w")
scene.world = world
world.use_nodes = True
bg = next(n for n in world.node_tree.nodes if n.type == "BACKGROUND")
bg.inputs["Color"].default_value = (0.5, 0.55, 0.65, 1)
bg.inputs["Strength"].default_value = 0.35
for x, y, z, e in [(-1.6, 0.3, 2.6, 90), (1.6, 0.3, 2.6, 90), (0, -3.0, 3.2, 110)]:
    l = bpy.data.lights.new("lamp", "AREA")
    l.energy, l.size = e, 1.2
    o = bpy.data.objects.new("lamp", l)
    o.location = (x, y, z)
    scene.collection.objects.link(o)
cam = bpy.data.cameras.new("cam")
co = bpy.data.objects.new("cam", cam)
scene.collection.objects.link(co)
scene.camera = co
scene.render.engine = "CYCLES"
scene.cycles.samples = 48
scene.render.resolution_x, scene.render.resolution_y = 1280, 720


def shot(name, pos, target, lens=0, ortho=0):
    co.location = pos
    co.rotation_euler = (Vector(target) - Vector(pos)).to_track_quat("-Z", "Y").to_euler()
    cam.type = "ORTHO" if ortho else "PERSP"
    if ortho:
        cam.ortho_scale = ortho
        co.rotation_euler = (0, 0, 0)
    else:
        cam.lens = lens
    scene.render.filepath = os.path.join(OUT, name + ".png")
    bpy.ops.render.render(write_still=True)


shot("garage_1_front", (0, -9.2, 2.7), (0, 0.6, 1.25), lens=32)

# top plan with the car space marked and the main things labelled
marks = []
for pos, size in [((0, 1.5), (6, 0.05)), ((0, -1.5), (6, 0.05)), ((-3, 0), (0.05, 3)), ((3, 0), (0.05, 3))]:
    marks.append(box("mark", (*pos, 0.02), (*size, 0.02), TUBE, solid=False))
for label, x, y in [("CAR SPACE 6 x 3 m", 0, -0.05), ("TABLE + TOOL WALL", -2.9, 2.2), ("SHELF", 3.0, 2.6),
                    ("TOOLBOX", 3.8, 0.9), ("TYRES", -3.55, 0.9), ("BARREL", -3.5, -0.4), ("SIGN", 0, 3.0)]:
    marks.append(text(label, (x, y, 3.6), 0.24, TUBE, (0, 0, 0)))
shot("garage_2_top", (0, 0, 12), (0, 0, 0), ortho=12.6)

# ---- game export: one mesh, lighting baked into one 2048 texture ----
for o in marks:
    bpy.data.objects.remove(o)
bpy.ops.object.select_all(action="SELECT")
for o in scene.collection.objects:
    if o.type not in {"MESH", "FONT"}:
        o.select_set(False)
bpy.context.view_layer.objects.active = scene.collection.objects["Floor"]
bpy.ops.object.convert(target="MESH")  # the sign text becomes a mesh
bpy.ops.object.join()
room = bpy.context.view_layer.objects.active
room.name = "Garage"
bpy.ops.object.mode_set(mode="EDIT")
bpy.ops.mesh.select_all(action="SELECT")
bpy.ops.uv.smart_project(angle_limit=math.radians(66), island_margin=0.001)
bpy.ops.object.mode_set(mode="OBJECT")
img = bpy.data.images.new("garage_baked", 2048, 2048)
for m in room.data.materials:
    n = m.node_tree.nodes.new("ShaderNodeTexImage")
    n.image = img
    m.node_tree.nodes.active = n
scene.cycles.samples = 128
scene.render.bake.margin = 6
bpy.ops.object.bake(type="COMBINED")
img.filepath_raw = os.path.join(HERE, "garage_baked.png")
img.file_format = "PNG"
img.save()
img.pack()
flat = bpy.data.materials.new("Mat_GarageBaked")  # the game draws it unshaded
flat.use_nodes = True
nodes = flat.node_tree.nodes
tex = nodes.new("ShaderNodeTexImage")
tex.image = img
flat.node_tree.links.new(tex.outputs["Color"], next(n for n in nodes if n.type == "BSDF_PRINCIPLED").inputs["Base Color"])
room.data.materials.clear()
room.data.materials.append(flat)
for p in room.data.polygons:
    p.material_index = 0
bpy.ops.object.select_all(action="DESELECT")
room.select_set(True)
bpy.ops.export_scene.gltf(filepath=os.path.join(HERE, "..", "assets", "garage.glb"), export_format="GLB", use_selection=True)
