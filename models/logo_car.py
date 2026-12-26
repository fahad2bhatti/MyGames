"""The car of the game's icon: SHAHEEN V12 in red, at night, without the small parts that only look rough in an icon.
blender -b --factory-startup -P models/logo_car.py  (50 s) -> tools/logo_car.png, then python3 tools/make_logo.py
Only the right half is drawn: make_logo.py mirrors it."""
import os
import bpy, math
from mathutils import Vector
HERE = os.path.dirname(os.path.abspath(__file__))
src, out = os.path.join(HERE, "../assets/shaheen.glb"), os.path.join(HERE, "../tools")
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=src)
for m in bpy.data.materials:
    b = next((n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None) if m.node_tree else None
    if not b: continue
    if m.name == "Mat_Paint":
        for l in list(b.inputs["Base Color"].links): m.node_tree.links.remove(l)
        b.inputs["Base Color"].default_value = (0.62, 0.008, 0.012, 1); b.inputs["Metallic"].default_value = 0.3; b.inputs["Roughness"].default_value = 0.22
    if m.name == "Mat_WindowTint":
        b.inputs["Specular IOR Level"].default_value = 0.12
    if "Headlight" in m.name:
        b.inputs["Emission Color"].default_value = (0.85, 0.95, 1, 1); b.inputs["Emission Strength"].default_value = 3
    if "Taillight" in m.name:
        b.inputs["Emission Color"].default_value = (1, 0.02, 0.01, 1); b.inputs["Emission Strength"].default_value = 10

import bmesh
def drop(name, test): # loose pieces of one mesh, by their box in the world
    o = bpy.data.objects[name]; bm = bmesh.new(); bm.from_mesh(o.data); bm.verts.ensure_lookup_table()
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    seen = set(); gone = []
    for v in list(bm.verts):
        if v in seen: continue
        part = [v]; seen.add(v)
        for a in part:
            for e in a.link_edges:
                b = e.other_vert(a)
                if b not in seen: seen.add(b); part.append(b)
        p = [o.matrix_world @ a.co for a in part]
        lo = [min(q[i] for q in p) for i in range(3)]; hi = [max(q[i] for q in p) for i in range(3)]
        if test(lo, hi): gone += part
    bmesh.ops.delete(bm, geom=gone, context="VERTS"); bm.to_mesh(o.data); bm.free()
for n in ("Interior_Screen", "Interior_Seams", "Interior_Shelf", "Interior", "Headlight_DRL"): bpy.data.objects.remove(bpy.data.objects[n])
drop("Trim", lambda a, b: a[0] > -.35 and b[0] < .35 and a[1] > -1.15 and b[1] < -.2 and a[2] > .7)
drop("Body_Details", lambda a, b: a[1] < -1.6 and b[1] < -.6 and .15 < abs(a[0] + b[0]) / 2 < .45)
drop("Trim", lambda a, b: a[1] < -1.5 and b[1] < -.6 and b[1] - a[1] > .3 and a[2] > .45 and max(abs(a[0]), abs(b[0])) < .7)
drop("Indicator", lambda a, b: a[0] > .45 and b[0] < .6 and b[1] < -2.2)
drop("Chrome", lambda a, b: b[1] < -1.6 and .4 < abs(a[0] + b[0]) / 2 < .9)
sc = bpy.context.scene
w = bpy.data.worlds.new("w"); sc.world = w; w.use_nodes = True
bg = next(n for n in w.node_tree.nodes if n.type == "BACKGROUND")
mid = Vector((0, 0, 0.6)); lamps = []
def light(at, size, power, col=(1, 1, 1)):
    l = bpy.data.lights.new("l", "AREA"); l.size = size; l.energy = power; l.color = col
    o = bpy.data.objects.new("l", l); sc.collection.objects.link(o); o.location = at
    o.rotation_euler = (mid - Vector(at)).to_track_quat("-Z", "Y").to_euler(); lamps.append(o)
def shot(name, angle, dist, z, lens):
    c = bpy.data.cameras.new(name); c.lens = lens; o = bpy.data.objects.new(name, c); sc.collection.objects.link(o)
    r = math.radians(angle); o.location = (dist * math.sin(r), -dist * math.cos(r), z)
    o.rotation_euler = (mid - o.location).to_track_quat("-Z", "Y").to_euler(); sc.camera = o
    sc.render.filepath = f"{out}/{name}.png"; bpy.ops.render.render(write_still=True)
sc.render.engine = "CYCLES"; sc.cycles.samples = 48; sc.render.use_border = True; sc.render.border_min_x = 0.46; sc.render.border_max_x = 1; sc.render.border_min_y = 0; sc.render.border_max_y = 1; sc.cycles.use_denoising = True
sc.view_settings.view_transform = "Standard"
sc.render.film_transparent = True; sc.render.resolution_x = 1800; sc.render.resolution_y = 1100
bg.inputs[0].default_value = (0.02, 0.03, 0.06, 1); bg.inputs[1].default_value = 0.4
light((0, 1.5, 6), 3, 260); light((-6, 2, 2), 2, 300, (.4, .6, 1)); light((6, 2, 2), 2, 300, (.4, .6, 1))
shot("logo_car", 0, 7, 0.9, 76)
