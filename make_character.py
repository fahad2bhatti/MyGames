import bpy
import math
from mathutils import Vector

# Tall casual character: a clean, stylized full-body presentation model.
bpy.ops.object.select_all(action='SELECT')
bpy.ops.object.delete(use_global=False)
for block in bpy.data.materials:
    if block.users == 0:
        bpy.data.materials.remove(block)

def mat(name, color, rough=0.65, metallic=0.0):
    m = bpy.data.materials.new(name)
    m.diffuse_color = (*color, 1)
    m.use_nodes = True
    bs = m.node_tree.nodes.get('Principled BSDF')
    bs.inputs['Base Color'].default_value = (*color, 1)
    bs.inputs['Roughness'].default_value = rough
    bs.inputs['Metallic'].default_value = metallic
    return m

skin = mat('Warm skin', (0.48, 0.235, 0.13))
skin_hi = mat('Skin highlight', (0.62, 0.34, 0.21))
shirt = mat('Deep teal cotton', (0.025, 0.24, 0.26))
shirt_trim = mat('Teal seam piping', (0.08, 0.42, 0.40))
denim = mat('Indigo denim', (0.055, 0.105, 0.24))
denim_hi = mat('Denim stitch', (0.32, 0.47, 0.68))
shoe = mat('Warm white sneakers', (0.82, 0.81, 0.74))
sole = mat('Rubber soles', (0.12, 0.14, 0.16))
hair = mat('Dark hair', (0.035, 0.025, 0.02))
eye = mat('Eyes', (0.035, 0.025, 0.02))
white = mat('Eye whites', (0.92, 0.86, 0.74))
gold = mat('Brushed brass', (0.55, 0.34, 0.09), 0.3, 0.55)

def uv(name, loc, scale, material, seg=32, rings=20):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=seg, ring_count=rings, location=loc)
    o = bpy.context.object; o.name = name; o.scale = scale
    bpy.ops.object.shade_smooth(); o.data.materials.append(material)
    return o

def cube(name, loc, scale, material, bevel=0.06):
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc)
    o=bpy.context.object; o.name=name; o.dimensions=scale
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    if bevel:
        mod=o.modifiers.new('Soft tailored edges','BEVEL'); mod.width=bevel; mod.segments=3
        o.modifiers.new('Weighted corner normals','WEIGHTED_NORMAL')
    o.data.materials.append(material); return o

def link(name, a, b, r1, r2, material, vertices=24):
    a,b=Vector(a),Vector(b); d=b-a
    bpy.ops.mesh.primitive_cone_add(vertices=vertices, radius1=r1, radius2=r2, depth=d.length, location=(a+b)/2)
    o=bpy.context.object; o.name=name; o.rotation_mode='QUATERNION'; o.rotation_quaternion=d.to_track_quat('Z','Y')
    bpy.ops.object.shade_smooth(); o.data.materials.append(material); return o

def torus(name, loc, major, minor, material, rot=(0,0,0)):
    bpy.ops.mesh.primitive_torus_add(major_radius=major, minor_radius=minor, major_segments=40, minor_segments=10, location=loc, rotation=rot)
    o=bpy.context.object; o.name=name; bpy.ops.object.shade_smooth(); o.data.materials.append(material); return o

# Shoes and legs, with a slightly open stance.
for s in (-1,1):
    x=s*0.205
    cube('Sneaker rubber sole', (x,-0.105,0.09), (0.31,0.55,0.13), sole, 0.055)
    uv('Sneaker upper', (x,-0.11,0.20), (0.155,0.27,0.14), shoe)
    uv('Rounded toe cap', (x,-0.29,0.205), (0.15,0.13,0.105), shoe)
    # Lace bars across the top of each shoe.
    for j in range(3):
        cube('Sneaker lace', (x,-0.13+j*0.065,0.295), (0.19,0.018,0.012), denim_hi, 0.006)
    hip=(s*0.20,0,1.04); knee=(s*0.235,-0.005,0.59); ankle=(x,0,0.27)
    link('Tailored denim leg', ankle, hip, 0.115, 0.17, denim)
    # Cuffs, side seams, and knee panels provide visible garment structure.
    torus('Rolled jean cuff', (x,0,0.31), 0.108, 0.018, denim_hi)
    link('Outer denim seam', (s*0.32,0.005,0.38), (s*0.365,0.005,0.94), 0.009, 0.009, denim_hi, 10)
    link('Knee stitch', (s*0.19,-0.13,0.60), (s*0.28,-0.13,0.60), 0.006, 0.006, denim_hi, 10)

# Waist and belt.
uv('Jeans waistband', (0,0,1.06), (0.40,0.205,0.17), denim)
cube('Belt', (0,-0.012,1.12), (0.78,0.425,0.055), sole, 0.025)
cube('Belt buckle', (0,-0.232,1.12), (0.12,0.025,0.09), gold, 0.012)
cube('Buckle inset', (0,-0.25,1.12), (0.055,0.012,0.04), sole, 0.004)

# Torso is a broad, athletic silhouette under a fitted tee.
# A single smooth ring mesh gives the fitted shirt a broad chest and tapered waist.
profile=[(1.04,0.36,0.19),(1.15,0.40,0.22),(1.34,0.43,0.235),
         (1.53,0.50,0.255),(1.69,0.55,0.245),(1.80,0.44,0.205),(1.86,0.19,0.145)]
verts=[]; faces=[]; steps=40
for z,rx,ry in profile:
    for i in range(steps):
        a=2*math.pi*i/steps
        verts.append((rx*math.cos(a),ry*math.sin(a),z))
for j in range(len(profile)-1):
    for i in range(steps):
        a=j*steps+i; b=j*steps+(i+1)%steps
        faces.append((a,b,b+steps,a+steps))
faces.append(tuple(range(steps-1,-1,-1)))
faces.append(tuple((len(profile)-1)*steps+i for i in range(steps)))
mesh=bpy.data.meshes.new('Tailored shirt surface'); mesh.from_pydata(verts,[],faces); mesh.update()
torso=bpy.data.objects.new('Athletic fitted tee',mesh); bpy.context.collection.objects.link(torso); torso.data.materials.append(shirt)
for poly in mesh.polygons: poly.use_smooth=True
uv('Neck', (0,0,1.91), (0.15,0.14,0.20), skin)
# Collar ring and sleeve hems.
torus('Crew neck ribbing', (0,-0.005,1.86), 0.145, 0.027, shirt_trim)

# Arms extend gently away from torso. Short sleeves end above muscular forearms.
for s in (-1,1):
    shoulder=(s*0.49,0,1.72); sleeve_end=(s*0.69,-0.005,1.47)
    link('Short sleeve', sleeve_end, shoulder, 0.16, 0.225, shirt)
    uv('Sleeve cuff', sleeve_end, (0.16,0.165,0.075), shirt_trim)
    elbow=(s*0.77,-0.01,1.30); wrist=(s*0.84,-0.025,0.98)
    link('Muscular upper arm', sleeve_end, elbow, 0.122, 0.14, skin)
    uv('Elbow', elbow, (0.13,0.125,0.12), skin)
    link('Forearm', elbow, wrist, 0.085, 0.12, skin_hi)
    uv('Hand', (s*0.85,-0.03,0.91), (0.105,0.075,0.13), skin)
    # Fingers as subtle separated forms, with a thumb on the inside.
    for i in range(4):
        fx=s*(0.78+i*0.045)
        uv('Finger', (fx,-0.055,0.83), (0.022,0.03,0.075), skin, 16, 12)
    uv('Thumb', (s*0.75,-0.09,0.91), (0.04,0.035,0.075), skin)

# Tee details: side seam accents, chest pocket and small stitched emblem.
link('Left shirt side seam', (-0.40,-0.18,1.30), (-0.43,-0.15,1.60), 0.008,0.008,shirt_trim,10)
link('Right shirt side seam', (0.40,-0.18,1.30), (0.43,-0.15,1.60), 0.008,0.008,shirt_trim,10)
cube('Chest pocket', (0.28,-0.247,1.61), (0.16,0.025,0.17), shirt_trim, 0.018)
cube('Pocket inset', (0.28,-0.263,1.615), (0.132,0.012,0.135), shirt, 0.012)
uv('Pocket button', (0.28,-0.275,1.70), (0.018,0.01,0.018), gold, 16, 10)

# Head, ears, hairline and readable facial features.
uv('Head', (0,-0.005,2.12), (0.235,0.205,0.29), skin)
uv('Hair cap', (0,0.015,2.31), (0.245,0.21,0.145), hair)
uv('Hair fringe', (0,-0.17,2.27), (0.21,0.07,0.095), hair)
for s in (-1,1):
    uv('Ear', (s*0.235,-0.008,2.12), (0.055,0.045,0.078), skin_hi, 20, 12)
    uv('Eye white', (s*0.09,-0.197,2.17), (0.047,0.025,0.032), white, 20, 12)
    uv('Pupil', (s*0.09,-0.219,2.168), (0.019,0.012,0.022), eye, 16, 10)
    link('Eyebrow', (s*0.045,-0.218,2.225), (s*0.14,-0.209,2.23), 0.012,0.012,hair,12)
    uv('Cheek', (s*0.145,-0.177,2.07), (0.07,0.035,0.055), skin_hi, 20, 12)
uv('Nose bridge', (0,-0.205,2.105), (0.045,0.055,0.085), skin_hi)
uv('Nose tip', (0,-0.248,2.075), (0.052,0.035,0.035), skin)
link('Mouth', (-0.055,-0.216,2.02), (0.055,-0.216,2.02), 0.009,0.009,hair,12)
uv('Chin', (0,-0.16,1.975), (0.10,0.045,0.045), skin_hi)

# A simple studio plinth and backdrop.
floor=mat('Backdrop blue grey', (0.075,0.105,0.14))
bpy.ops.mesh.primitive_plane_add(size=200, location=(0,0,-0.005)); bpy.context.object.name='Ground'; bpy.context.object.data.materials.append(floor)

world=bpy.context.scene.world or bpy.data.worlds.new('World')
bpy.context.scene.world=world; world.color=(0.12,0.12,0.12)

def area(name, loc, power, size, color, target):
    bpy.ops.object.light_add(type='AREA', location=loc); o=bpy.context.object; o.name=name
    o.data.energy=power; o.data.shape='DISK'; o.data.size=size; o.data.color=color
    o.rotation_euler=(Vector(target)-o.location).to_track_quat('-Z','Y').to_euler()
area('Large warm key', (3,-4,4.4), 520, 4.0, (1.0,0.79,0.62), (0,0,1.2))
area('Cool fill', (-3,-2,2.8), 390, 3.0, (0.55,0.75,1.0), (0,0,1.2))
area('Hair rim', (1.5,2.5,3.6), 600, 2.5, (0.45,0.8,1.0), (0,0,1.4))

bpy.ops.object.camera_add(location=(3.15,-6.8,2.65)); cam=bpy.context.object; cam.name='Character portrait camera'
cam.rotation_euler=(Vector((0,0,1.18))-cam.location).to_track_quat('-Z','Y').to_euler()
cam.data.type='ORTHO'; cam.data.ortho_scale=3.15; bpy.context.scene.camera=cam

scene=bpy.context.scene
scene.render.engine='BLENDER_EEVEE'
scene.eevee.taa_render_samples=64
scene.render.resolution_x=1000; scene.render.resolution_y=1300; scene.render.resolution_percentage=100
scene.render.image_settings.file_format='PNG'
scene.render.filepath='//tall_casual_character.png'
scene.view_settings.view_transform='AgX'

# Select the character geometry and frame it in the saved viewport.
bpy.ops.object.select_all(action='DESELECT')
for o in bpy.context.scene.objects:
    if o.name not in {'Ground','Character portrait camera','Large warm key','Cool fill','Hair rim'}:
        o.select_set(True)
bpy.context.view_layer.objects.active=bpy.data.objects.get('Athletic torso')
for screen in bpy.data.screens:
    for ar in screen.areas:
        if ar.type=='VIEW_3D':
            ar.spaces.active.region_3d.view_distance=4.4
            ar.spaces.active.region_3d.view_location=(0,0,1.15)
            ar.spaces.active.region_3d.view_rotation=(0.86,0.39,0.15,0.28)

bpy.ops.wm.save_as_mainfile(filepath='/home/fahad/games/my-game/tall_casual_character.blend')
