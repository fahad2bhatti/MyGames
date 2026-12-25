# The fantasy trees, light enough for a phone.   blender -b --factory-startup -Y models/fantasy_tree.blend -P models/fantasy_tree.py
# models/fantasy_tree.blend is the "Stylized Fantasy Tree Generator" by Rc12 (CC0, rc12.gumroad.com/l/fantasytree). One tree of
# it has 263 000 faces. Here its bark and the balls under its leaves are thinned out, and every leaf becomes a folded diamond.
# Writes assets/fantasy_tree.glb: Tree0.. (near), Far0.. (from 110 m) and Tiny0.. (from 300 m); Wood0.. is the near one of a dense wood, Dot0.. a crown on a far hill; Bare0.. and BareFar0.. have no leaves. Vertex colour: rgb = bark, or grey shade of a leaf;
# a = 1 on leaves: the game gives them their colour.
import bmesh, bpy, os
import numpy as np
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
KINDS = [dict(Input_6=230, Input_16=389, Input_26=296), dict(Input_6=77, Input_16=12, Input_26=40), dict(Input_6=415, Input_16=640, Input_26=7)] # tree, branch and leaf seed
BARE = [dict(Input_6=310, Input_16=5), dict(Input_6=52, Input_16=128)]
BALLS, FAR_BALLS = 420, 260 # triangles

gen = bpy.data.objects["Tree"]
inputs = gen.modifiers["Fantasy_Tree_Gen"].properties.inputs
scene = bpy.context.scene


def put(**values):
    for name, v in values.items():
        getattr(inputs, name).value = v
    gen.update_tag()
    bpy.context.view_layer.update()


def grown(material):  # points and triangles of one of the generator's materials
    me = gen.evaluated_get(bpy.context.evaluated_depsgraph_get()).data
    me.calc_loop_triangles()
    co = np.empty(len(me.vertices) * 3); me.vertices.foreach_get("co", co); co = co.reshape(-1, 3)
    n = len(me.loop_triangles)
    tri = np.empty(n * 3, int); me.loop_triangles.foreach_get("vertices", tri); tri = tri.reshape(-1, 3)
    mat = np.empty(n, int); me.loop_triangles.foreach_get("material_index", mat)
    tri = tri[mat == me.materials.find(material)]
    used, tri = np.unique(tri, return_inverse=True)
    return co[used], tri.reshape(-1, 3)


def thin(co, tri, target, voxel):  # many pieces through each other become one skin first: single pieces cannot be thinned far
    me = bpy.data.meshes.new("thin")
    me.from_pydata(co.tolist(), [], tri.tolist())
    ob = bpy.data.objects.new("thin", me); scene.collection.objects.link(ob)
    skin = ob.modifiers.new("r", "REMESH"); skin.mode = "VOXEL"; skin.voxel_size = voxel
    full = ob.evaluated_get(bpy.context.evaluated_depsgraph_get()).data
    dec = ob.modifiers.new("d", "DECIMATE"); dec.ratio = min(1.0, target / (2 * len(full.polygons)))
    out = ob.evaluated_get(bpy.context.evaluated_depsgraph_get()).data
    out.calc_loop_triangles()
    r = np.array([v.co[:] for v in out.vertices]), np.array([t.vertices[:] for t in out.loop_triangles])
    bpy.data.objects.remove(ob)
    return r


def pieces(co, tri):  # for each point the number of the separate piece it belongs to
    parent = np.arange(len(co))
    while True:  # every point takes the lowest number among its neighbours
        low = parent[tri].min(1)
        new = parent.copy()
        for k in range(3):
            np.minimum.at(new, tri[:, k], low)
        if (new == parent).all():
            return parent
        parent = new


def islands(co, tri):  # the points of each separate leaf
    parent = pieces(co, tri)
    order = np.argsort(parent, kind="stable")
    return np.split(co[order], np.flatnonzero(np.diff(parent[order])) + 1)


def diamonds(co, tri, every, larger):
    v, f = [], []
    for p in islands(co, tri)[::every]:
        mid = p.mean(0)
        p = mid + (p - mid) * larger
        axes = np.linalg.svd(p - mid, full_matrices=False)[2]
        a, b = (p - mid) @ axes[0], (p - mid) @ axes[1]
        k = len(v)
        v += [p[a.argmin()], p[b.argmin()], p[a.argmax()], p[b.argmax()]]
        f += [[k, k + 1, k + 2], [k, k + 2, k + 3]]
    return np.array(v), np.array(f)


def tubes(co, tri, roots, branches):  # the bark is 120 tubes through each other: the longest that start at the ground, and the longest others
    parent = pieces(co, tri)
    size = {k: co[parent == k] for k in np.unique(parent)}
    length = lambda k: -np.linalg.norm(np.ptp(size[k], axis=0))
    low = [k for k in size if size[k][:, 2].min() < 0.5]
    keep = sorted(low, key=length)[:roots] + sorted(set(size) - set(low), key=length)[:branches]
    assert max(size[k][:, 2].max() for k in keep if k in low) > 1.8, "no trunk reaches the crown"
    tri = tri[np.isin(parent[tri[:, 0]], keep)]
    used, tri = np.unique(tri, return_inverse=True)
    return co[used], tri.reshape(-1, 3)


def stem(co, crown, sides, boughs):  # a plain trunk where the many tubes stand, and boughs into the crown
    v, f = [], []

    def tube(path, radii):
        first = len(v)
        for p, r in zip(path, radii):
            v.extend([p[0] + r * np.cos(a), p[1] + r * np.sin(a), p[2]] for a in np.arange(sides) * 2 * np.pi / sides)
        for ring in range(len(path) - 1):
            for s in range(sides):
                a, b = first + ring * sides + s, first + ring * sides + (s + 1) % sides
                f.extend([[a, b, b + sides], [a, b + sides, a + sides]])

    high = crown[:, 2].min() + 0.5
    path = [co[np.abs(co[:, 2] - z) < 0.15].mean(0) * [1, 1, 0] + [0, 0, z] for z in (0.0, 0.5, high * 0.6)]
    top = crown.mean(0)
    tube([path[0] - [0, 0, 0.12], path[1], path[2], (path[2] + top) / 2], [0.26, 0.14, 0.11, 0.07])
    for k in range(boughs):
        way = np.array([np.cos(k * 2 * np.pi / boughs + 0.6), np.sin(k * 2 * np.pi / boughs + 0.6), 0])
        side = crown[np.argsort((crown - top) @ way)[-len(crown) // 6:]].mean(0)
        tube([path[2] - [0, 0, 0.2], path[2] * 0.4 + side * 0.6], [0.08, 0.04])
    return np.array(v), np.array(f)


def hull(co, target):  # one round crown
    me = bpy.data.meshes.new("hull")
    b = bmesh.new()
    for p in co[::7]:
        b.verts.new(p)
    out = bmesh.ops.convex_hull(b, input=b.verts)
    bmesh.ops.delete(b, geom=list({g for g in out["geom_interior"] + out["geom_unused"] if isinstance(g, bmesh.types.BMVert)}), context="VERTS")
    b.to_mesh(me); b.free()
    me.calc_loop_triangles()
    return thin(np.array([v.co[:] for v in me.vertices]), np.array([q.vertices[:] for q in me.loop_triangles]), target, 0.3)


def build(name, parts, x):  # parts: [points, triangles, is it leaves, brightness]
    co = np.vstack([p[0] for p in parts])
    first = np.cumsum([0] + [len(p[0]) for p in parts])
    tri = np.vstack([p[1] + s for p, s in zip(parts, first)])
    leafy = np.concatenate([np.full(len(p[0]), p[2]) for p in parts])
    glow = np.concatenate([np.full(len(p[0]), p[3]) for p in parts])
    me = bpy.data.meshes.new(name)
    me.from_pydata(co.tolist(), [], tri.tolist())
    crown = co[leafy] if leafy.any() else co
    mid, low, high = crown.mean(0), crown[:, 2].min(), crown[:, 2].max()
    reach = np.linalg.norm(crown - mid, axis=1).max()
    out = (co - mid) / reach
    light = 0.22 + 0.42 * (co[:, 2] - low) / (high - low) + 0.22 * np.linalg.norm(out, axis=1) ** 2  # dark inside and below
    rng = np.random.default_rng(3)
    light *= glow * rng.uniform(0.82, 1.18, len(co))
    bark = np.array([0.17, 0.105, 0.065])[None] * (0.7 + 0.6 * np.clip(co[:, 2:3] / high, 0, 1))
    rgba = np.where(leafy[:, None], np.clip(light, 0.1, 1.0)[:, None].repeat(3, 1), bark)
    rgba = np.hstack([rgba, leafy[:, None].astype(float)])
    me.color_attributes.new("Color", "FLOAT_COLOR", "POINT").data.foreach_set("color", rgba.ravel())
    me.polygons.foreach_set("use_smooth", [True] * len(me.polygons))
    me.update()
    normal = np.array([v.normal[:] for v in me.vertices])
    soft = out + [0, 0, 0.35]  # leaves take the light as one round crown, not each for itself
    normal[leafy] = soft[leafy]
    normal /= np.linalg.norm(normal, axis=1)[:, None] + 1e-9
    me.normals_split_custom_set_from_vertices(normal.tolist())
    ob = bpy.data.objects.new(name, me); scene.collection.objects.link(ob)
    ob.location.x = x
    print("TREE", name, len(tri), "triangles", [round(d, 1) for d in co.max(0) - co.min(0)])
    return ob


made = []
put(Input_7=6, Input_10=3, Input_18=False, Input_19=True, Input_20=11.0, Input_21=0.36)
for k, kind in enumerate(KINDS):
    put(**kind)
    bark, balls, leaf = grown("Bark"), grown("Leaves"), grown("Leaf")
    made.append(build(f"Tree{k}", [(*tubes(*bark, 15, 22), False, 1.0), (*thin(*balls, BALLS, 0.07), True, 0.62), (*diamonds(*leaf, 3, 1.5), True, 1.15)], k * 8.0))
    made.append(build(f"Far{k}", [(*tubes(*bark, 6, 5), False, 1.0), (*thin(*balls, FAR_BALLS, 0.09), True, 0.95)], k * 8.0))
    made.append(build(f"Wood{k}", [(*stem(bark[0], balls[0], 5, 3), False, 1.0), (*thin(*balls, 190, 0.09), True, 0.75), (*diamonds(*leaf, 9, 2.4), True, 1.1)], k * 8.0))
    made.append(build(f"Tiny{k}", [(*stem(bark[0], balls[0], 3, 0), False, 1.0), (*thin(*balls, 100, 0.12), True, 0.95)], k * 8.0))
    crown, faces = hull(balls[0], 36)
    made.append(build(f"Dot{k}", [((crown - [0, 0, crown[:, 2].min()]) * [1, 1, 1.3], faces, True, 0.95)], k * 8.0))
put(Input_17=False, Input_19=False, Input_8=0.6, Input_15=9)
for k, kind in enumerate(BARE):
    put(**kind)
    bark = grown("Bark")
    made.append(build(f"Bare{k}", [(*tubes(*bark, 15, 60), False, 1.0)], 0.0))
    made.append(build(f"BareFar{k}", [(*tubes(*bark, 6, 14), False, 1.0)], 0.0))
for ob in scene.objects:
    ob.select_set(ob in made)
for ob in made:
    ob.location.x = 0.0
bpy.ops.export_scene.gltf(filepath=os.path.join(HERE, "..", "assets", "fantasy_tree.glb"), export_format="GLB", use_selection=True, export_vertex_color="ACTIVE", export_active_vertex_color_when_no_material=True, export_materials="NONE")

# a picture of them in a row, for the eye
if "FANTASY_PICTURE" in os.environ:
    for ob in scene.objects:
        ob.hide_render = ob not in made
    for k, ob in enumerate(made):
        ob.location.x = k * 6.0
    cam = bpy.data.objects.new("Eye", bpy.data.cameras.new("Eye")); scene.collection.objects.link(cam); scene.camera = cam
    cam.data.type, cam.data.ortho_scale = "ORTHO", 6.0 * len(made)
    cam.location, cam.rotation_euler = (3.0 * (len(made) - 1), -40, 3), (1.5708, 0, 0)
    scene.render.engine = "BLENDER_WORKBENCH"
    scene.display.shading.color_type = "VERTEX"
    scene.render.resolution_x, scene.render.resolution_y = 2000, 220
    scene.render.filepath = os.environ["FANTASY_PICTURE"]
    bpy.ops.render.render(write_still=True)
