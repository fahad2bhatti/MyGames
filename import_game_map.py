import bpy
from mathutils import Vector

source = '/home/fahad/games/my-game/assets/open_world.glb'
destination = '/home/fahad/games/my-game/open_world_map.blend'

bpy.ops.object.select_all(action='SELECT')
bpy.ops.object.delete(use_global=False)
bpy.ops.import_scene.gltf(filepath=source)

meshes = [o for o in bpy.context.scene.objects if o.type == 'MESH']
if not meshes:
    raise RuntimeError('The game map GLB imported without any mesh objects.')

for obj in meshes:
    obj.select_set(True)
    for polygon in obj.data.polygons:
        polygon.use_smooth = False

bpy.context.view_layer.objects.active = next((o for o in meshes if 'Terrain' in o.name), meshes[0])

# Center the initial Blender viewport on the imported map and frame its full footprint.
corners = [obj.matrix_world @ Vector(corner) for obj in meshes for corner in obj.bound_box]
low = Vector((min(p.x for p in corners), min(p.y for p in corners), min(p.z for p in corners)))
high = Vector((max(p.x for p in corners), max(p.y for p in corners), max(p.z for p in corners)))
center = (low + high) * 0.5
extent = max(high.x - low.x, high.y - low.y, high.z - low.z)

for screen in bpy.data.screens:
    for area in screen.areas:
        if area.type == 'VIEW_3D':
            region = area.spaces.active.region_3d
            region.view_location = center
            region.view_distance = extent * 1.25
            region.view_perspective = 'PERSP'

bpy.ops.wm.save_as_mainfile(filepath=destination)
print('Saved editable map scene:', destination)
print('Imported mesh objects:', [o.name for o in meshes])
