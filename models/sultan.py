# SULTAN W16: a grand tourer traced from the six views in the reference sheet. Own name and badge, no maker's lettering.
#   blender -b --factory-startup -P models/sultan.py [-- preview <folder>]
# Writes assets/sultan.glb. Blender front = -Y, ground z = 0. Then run models/parts.py -- sultan.
import os
import sys
import bmesh
import bpy
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import hypercars as H  # noqa: E402
from hypercars import PI, TOP, FRONT, BACK, Skin, bar, box, cut, frame, lathe, loft, obj, plate, pocket, resample, shell, soften, spline  # noqa: E402

# Half cross-sections along the car: y, then (x, z) of floor edge, lower side, widest line, shoulder, inner fender, and z of the centre.
BODY = [(-2.28, .50, .17, .60, .24, .64, .38, .58, .50, .34, .565, .58),
        (-2.12, .80, .13, .87, .24, .89, .43, .80, .62, .52, .67, .66),
        (-1.90, .90, .12, .98, .26, 1.00, .50, .90, .74, .62, .77, .72),
        (-1.60, .93, .12, 1.03, .30, 1.05, .58, .96, .85, .66, .86, .78),
        (-1.37, .93, .12, 1.04, .32, 1.06, .60, .97, .89, .66, .90, .81),
        (-.95, .92, .12, 1.00, .30, 1.02, .58, .93, .86, .62, .87, .87),
        (-.45, .90, .12, .95, .28, .965, .56, .90, .82, .68, .86, .88),
        (.10, .90, .12, .94, .28, .955, .56, .89, .82, .70, .87, .89),
        (.60, .90, .12, .97, .30, .99, .60, .91, .86, .68, .89, .91),
        (1.00, .91, .12, 1.02, .33, 1.04, .65, .94, .92, .66, .94, .93),
        (1.36, .91, .13, 1.03, .36, 1.055, .68, .95, .95, .64, .96, .95),
        (1.75, .87, .17, 1.01, .40, 1.04, .68, .93, .92, .60, .93, .93),
        (2.08, .80, .25, .96, .45, .98, .66, .88, .86, .56, .88, .89),
        (2.26, .74, .32, .88, .50, .91, .65, .82, .80, .50, .82, .84)]
# y, base x z, middle x z, roof edge x z, centre z
CABIN = [(-1.22, .56, .66, .52, .74, .42, .80, .81), (-.84, .74, .74, .68, .90, .52, .99, 1.02), (-.45, .80, .76, .72, .99, .55, 1.14, 1.17),
         (.0, .81, .76, .73, 1.03, .56, 1.21, 1.235), (.45, .80, .78, .72, 1.02, .54, 1.19, 1.22), (.85, .74, .80, .64, 1.00, .47, 1.12, 1.14),
         (1.35, .64, .84, .55, .98, .40, 1.03, 1.045), (1.85, .52, .82, .44, .90, .32, .94, .945), (2.15, .40, .74, .34, .82, .24, .86, .865)]
WHEELS = (-1.37, .355, .30, 1.36, .365, .36)  # front y, radius, width; rear the same
# The bright C, seen from the side as (y, z): along the sill from the front wheel, up behind the door, over the windows to the windscreen's foot.
SWEEP = [(-.96, .285), (-.40, .275), (.08, .30), (.40, .37), (.62, .48), (.75, .62), (.79, .76), (.76, .89), (.64, 1.01), (.46, 1.10), (.20, 1.155), (-.12, 1.155), (-.42, 1.10), (-.66, 1.00), (-.84, .885)]
LIGHT = [(-3.0, .20), (-.96, .20)] + SWEEP + [(-1.10, 1.6), (-3.0, 1.6)]  # inside this the car wears the paint, outside the second tone
TAIL_Y = lambda x: 2.262 - .10 * (x / .91) ** 2  # the face of the tail


def inside(y, z, poly):
    hit = False
    for (a, b), (c, d) in zip(poly, poly[1:] + poly[:1]):
        if (b > z) != (d > z) and y < a + (z - b) / (d - b) * (c - a):
            hit = not hit
    return hit


def two_tone(o):
    """Cut the faces on the border small, then give everything outside the C its own colour."""
    bm = bmesh.new()
    bm.from_mesh(o.data)
    paint = lambda f: f.material_index == 0
    side = lambda v: inside(v.co.y, v.co.z, LIGHT)
    for _ in range(3):
        edges = [e for e in bm.edges if e.calc_length() > .025 and side(e.verts[0]) != side(e.verts[1]) and any(paint(f) for f in e.link_faces)]
        bmesh.ops.subdivide_edges(bm, edges=edges, cuts=1, use_grid_fill=True)
    bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 4])
    for f in bm.faces:
        c = f.calc_center_median()
        if paint(f) and not inside(c.y, c.z, LIGHT):
            f.material_index = 2
    bm.to_mesh(o.data)
    bm.free()


def build():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    M = H.materials("sultan", (.03, .42, .85), (.035, .04, .06), (.01, .09, .55))
    b = next(n for n in M["second"].node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    b.inputs["Base Color"].default_value = (.004, .011, .048, 1)
    dark = M["dark"]

    # ---- body and cabin ----
    col = [spline([r[0] for r in BODY], [r[k] for r in BODY]) for k in range(1, 12)]
    y0, y1 = BODY[0][0], BODY[-1][0]
    ys = sorted({round(y0 + (y1 - y0) * k / 58, 4) for k in range(59)} | {round(y0 + .02, 4), round(y0 + .045, 4), round(y1 - .025, 4)})
    half = []
    for y in ys:
        v = [f(y) for f in col]
        half.append(soften([(0, v[1]), (v[0] * .6, v[1])] + [(v[k], v[k + 1]) for k in (0, 2, 4, 6, 8)] + [(0, v[10])], 2, .27))
    body = obj("Body", shell(half, ys, (.46, 2.2, .10)), M["paint"], dark, M["second"])
    col = [spline([r[0] for r in CABIN], [r[k] for r in CABIN]) for k in range(1, 8)]
    ys = [CABIN[0][0] + (CABIN[-1][0] - CABIN[0][0]) * k / 44 for k in range(45)]
    half = []
    for y in ys:
        v = [f(y) for f in col]
        half.append(soften([(0, v[1])] + [(v[k], v[k + 1]) for k in (0, 2, 4)] + [(0, v[6])], 2, .27))
    cabin = obj("Body_Cabin", shell(half, ys, (.30, 2.0, 0.0)), M["paint"], dark, M["second"])
    whole = Skin([body, cabin])  # before the cuts: arch lips and glass follow it

    # hollow under the glass
    lo, hi = (min(range(45), key=lambda k: abs(ys[k] - y)) for y in (-.92, .72))
    bm = bmesh.new()
    loft(bm, [[(x * .94, ys[k] + .03, z - (.03 if i > 1 else .20)) for i, (x, z) in enumerate(half[k])] + [(-x * .94, ys[k] + .03, z - (.03 if i > 1 else .20)) for i, (x, z) in reversed(list(enumerate(half[k]))[1:-1])]
              for k in range(lo, hi + 1, 2)])
    cut(cabin, bm, dark)
    bm = bmesh.new()
    loft(bm, [[(x, y, z) for x, z in ((-w, .36), (w, .36), (w, 1.05), (-w, 1.05))] for y, w in ((-.72, .56), (-.45, .67), (.0, .72), (.45, .72), (.74, .66))])
    shelf = bmesh.new()  # dark ledge under the windscreen
    Skin([body]).panel(shelf, [(-.62, -.84, 2), (-.36, -1.08, 2), (0, -1.14, 2), (.36, -1.08, 2), (.62, -.84, 2)], [(-.64, -.62, 2), (.64, -.62, 2)], TOP, .006, 16, 4)
    obj("Interior_Shelf", shelf, M["inside"])
    cut(body, bm, dark)

    # ---- openings ----
    shoe = [(-.19, .165), (.19, .165), (.222, .30), (.225, .38)] + [(.225 * H.math.cos(PI * k / 10), .38 + .19 * H.math.sin(PI * k / 10)) for k in range(1, 10)] + [(-.225, .38), (-.222, .30)]
    pocket(body, dark, shoe, FRONT, -2.8, -2.14, .93)
    for s in (-1, 1):
        pocket(body, dark, [(s * .30, .17), (s * .80, .18), (s * .90, .30), (s * .80, .43), (s * .46, .435), (s * .30, .33)], FRONT, -2.8, -1.66, .94)  # front intakes
        pocket(body, dark, [(.48, .25), (.86, .29), (.95, .50), (.93, .70), (.80, .62), (.62, .42)], (1, 0, 0), s * 1.3, s * .80, .9)  # side intakes, behind the C
    tail = [(-.74, .39), (.74, .39), (.84, .50), (.83, .70), (.76, .765), (-.76, .765), (-.83, .70), (-.84, .50)]
    pocket(body, dark, tail, BACK, 2.6, 2.10, .95)
    for o in (cabin, body):  # engine bay
        pocket(o, dark, [(-.29, .98), (.29, .98), (.31, 1.50), (.22, 1.62), (-.22, 1.62), (-.31, 1.50)], (0, 0, 1), 1.5, .76, .97)

    det = {k: bmesh.new() for k in ("paint", "carbon", "glass", "trim", "chrome", "lens", "drl", "tail", "amber", "metal", "titan", "second", "wing", "wingc", "window", "inside", "stitch", "screen", "plate", "green", "red", "letters", "mirror", "mirrorglass")}
    fy, fr, fw, ry, rr, rw = WHEELS
    WH = {"Wheel_FL": (-1, fy, fr, fw), "Wheel_FR": (1, fy, fr, fw), "Wheel_RL": (-1, ry, rr, rw), "Wheel_RR": (1, ry, rr, rw)}
    for s, y, r, w in WH.values():  # arches and their lips
        R = r + .038
        bm = bmesh.new()
        loft(bm, [[(s * x, y + R * H.math.cos(2 * PI * k / 40), r + .012 + R * H.math.sin(2 * PI * k / 40)) for k in range(40)] for x in (1.03 - w - .10, 1.4)])
        cut(body, bm, dark)
        rings = []
        for k in range(29):
            a = PI * (-.06 + 1.12 * k / 28)
            pt = lambda q: whole.on((s * 2, y + q * H.math.cos(a), max(r + .012 + q * H.math.sin(a), .13)), (-s, 0, 0))
            o_, i_ = pt(R + .030), pt(R + .003)
            if o_ is None or i_ is None:
                continue
            out = Vector((s, 0, 0))
            rings.append([o_ - out * .012, o_ + out * .004, i_ + out * .016, i_ + out * .012 - Vector((0, H.math.cos(a), H.math.sin(a))) * .008, i_ - out * .05])
        loft(det["paint" if y < 0 else "second"], rings)

    skin = Skin([body, cabin])
    H.common(skin, det, M, whole, cabin,
             hood=[(-.66, -1.02), (-.52, -1.55), (-.27, -2.08), (.27, -2.08), (.52, -1.55), (.66, -1.02)],
             door=[(-.78, .86), (-.86, .56), (-.76, .26), (.02, .27), (.36, .42), (.56, .80)],
             window=([(-.76, .875), (-.36, .875), (.28, .875), (.68, .875)], [(-.62, .915), (-.30, 1.075), (.14, 1.115), (.56, 1.015)]),
             screen=([(-.64, -.92), (-.38, -1.13), (0, -1.20), (.38, -1.13), (.64, -.92)], [(-.50, -.20), (-.26, -.29), (0, -.31), (.26, -.29), (.50, -.20)]))

    # ---- the C ----
    for s in (-1, 1):
        d = (-s, 0, 0)
        X = lambda pts: [(s * 2, y, z) for y, z in pts]
        whole.line(det["chrome"], X(soften(SWEEP, 3, .25)), d, .052, .012, 90, thick=.009)  # on the uncut shape, or it drops into the windows
        skin.line(det["trim"], X([(-.95, .20), (.0, .19), (.60, .20), (.95, .22)]), d, .055, .004, 40, thick=.006)  # sill
        skin.line(det["chrome"], X([(.56, .82), (.66, .94), (.60, .99)]), d, .012, .004, 12)  # filler flap

    # ---- face ----
    edge = [Vector((x, z)) for x, z in shoe + shoe[:1]]
    edge = [(p.x, p.y) for p in resample([(p.x, p.y, 0) for p in edge], 48)[:-1]]
    frame(det["chrome"], [whole.on((x * 1.06, -3, .37 + (z - .37) * 1.055), FRONT, .012) for x, z in edge], .019)
    for k in range(11):  # the mesh, as two crossed rows of rods
        x = -.20 + k * .04
        top = .38 + .19 * max(0.0, 1 - (x / .225) ** 2) ** .5 - .02
        bar(det["trim"], (x, -2.18, .18), (x, -2.18, top), .006, .006)
    for k in range(10):
        z = .20 + k * .037
        w = .205 if z < .40 else .215 * max(0.0, 1 - ((z - .38) / .19) ** 2) ** .5
        bar(det["trim"], (-w, -2.182, z), (w, -2.182, z), .006, .006)
    u = lambda pts, z=0: [(s * x, -3, z_) for x, z_ in pts]
    for s in (-1, 1):
        # lamps: a black slot with four square eyes in a row
        skin.panel(det["lens"], u([(.40, .545), (.62, .555), (.87, .60)]), u([(.40, .625), (.62, .675), (.87, .715)]), FRONT, .006, 18, 5)
        for k in range(4):
            cx, cz = .470 + k * .105, .590 + k * .014
            q = [skin.on((s * (cx + a), -3, cz + b), FRONT, .016) for a, b in ((-.036, -.026), (.036, -.026), (.036, .026), (-.036, .026))]
            for i in range(4):
                bar(det["drl"], q[i], q[(i + 1) % 4], .012, .012)
        skin.line(det["chrome"], u([(.42, .515), (.62, .522), (.82, .555)]), FRONT, .012, .004, 20, thick=.003)
        # the bright blade across the front intake, and mesh deep inside it
        nose = [Vector((s * x, y, z)) for x, y, z in ((.29, -2.245, .235), (.55, -2.19, .23), (.76, -2.065, .24), (.91, -1.85, .295))]
        for a, b in zip(nose, nose[1:]):
            bar(det["chrome"], a, b, .05, .016)
        for k in range(4):
            bar(det["trim"], (s * .34, -1.78, .23 + k * .045), (s * .84, -1.68, .23 + k * .045), .008, .008)
        for k in range(8):
            x = .38 + k * .06
            bar(det["trim"], (s * x, -1.782 + (x - .34) * .2, .20), (s * x, -1.782 + (x - .34) * .2, .42), .008, .008)
        skin.line(det["paint"], [(s * x, y, 2) for x, y in ((.24, -2.14), (.44, -1.62), (.66, -1.04))], TOP, .026, .0, 40, thick=.008)  # creases on the hood
        # mirror on a short arm
        a = skin.on((s * 2, -.66, .90), (-s, 0, 0)) or Vector((s * .84, -.66, .90))
        bar(det["mirror"], a - Vector((s * .05, 0, .01)), (s * .97, -.62, .95), .05, .018)
        loft(det["mirror"], [[(s * (.975 + h * H.math.cos(2 * PI * k / 10)), y, .975 + h * .62 * H.math.sin(2 * PI * k / 10)) for k in range(10)] for y, h in ((-.76, .01), (-.73, .045), (-.68, .072), (-.60, .082), (-.57, .078))])
        lathe(det["mirrorglass"], (s * .975, -.572, .975), (0, 1, 0), [(0, .046), (.003, .044), (.003, 0)], 0, 14)
    skin.line(det["second"], [(0, -2.0, 2), (0, -1.6, 2), (0, -1.15, 2)], TOP, .014, .0, 30, thick=.008)  # the spine: hood,
    skin.line(det["chrome"], [(0, -.28, 2), (0, .2, 2), (0, .7, 2), (0, .94, 2)], TOP, .012, .0, 30, thick=.010)  # and roof

    # ---- tail ----
    def across(key, z, half_w, w, h, lift=0.0):
        xs = [half_w * (k / 12 - 1) for k in range(25)]
        for a, b in zip(xs, xs[1:]):
            bar(det[key], (a, TAIL_Y(a) + lift, z), (b, TAIL_Y(b) + lift, z), w, h)
    across("chrome", .625, .79, .014, .022, .006)
    across("tail", .605, .79, .020, .012)
    across("tail", .645, .79, .020, .012)
    for s in (-1, 1):
        for z in (.585, .665):
            bar(det["tail"], (s * .58, TAIL_Y(.58) + .006, z), (s * .80, TAIL_Y(.80) + .006, z), .016, .012)
        bar(det["tail"], (s * .80, TAIL_Y(.80) + .006, .585), (s * .80, TAIL_Y(.80) + .006, .665), .016, .016)
        for k in range(7):  # honeycomb beside the plate
            z = .43 + k * .048
            bar(det["trim"], (s * .36, 2.15, z), (s * .80, 2.15, z), .010, .008)
        for k in range(8):
            x = s * (.38 + k * .058)
            bar(det["trim"], (x, 2.152, .41), (x, 2.152, .75), .008, .008)
        # two wide outlets side by side in the middle
        q = [Vector((s * x, 2.29, z)) for x, z in ((.015, .235), (.135, .235), (.175, .325), (.015, .325))]
        frame(det["chrome"], q, .013)
        plate(det["trim"], [p - Vector((0, .05, 0)) for p in q], (0, 1, 0), .01)
        for i in range(4):
            loft(det["titan"], [[p, p - Vector((0, .2, 0))] for p in (q[i], q[(i + 1) % 4])], closed=False, cap=False)
    plate(det["carbon"], [(-.72, 1.80, .15), (.72, 1.80, .15), (.74, 2.27, .325), (-.74, 2.27, .325)], (0, 0, 1), .016)  # diffuser
    for x in (-.62, -.42, -.22, .22, .42, .62):
        plate(det["carbon"], [(x, 1.90, .13), (x, 2.30, .20), (x, 2.28, .33), (x, 1.90, .17)], (1, 0, 0), .014)
    plate(det["carbon"], [(-.74, -2.0, .12), (-.46, -2.28, .12), (0, -2.33, .12), (.46, -2.28, .12), (.74, -2.0, .12), (.82, -1.80, .12), (-.82, -1.80, .12)], (0, 0, 1), .018)  # splitter

    # ---- engine: two silver covers either side of the spine ----
    box(det["trim"], (0, 1.30, .84), (.52, .62, .12), 0, .9)
    for s in (-1, 1):
        box(det["metal"], (s * .15, 1.24, .945), (.17, .42, .09), 0, .78)
        box(det["chrome"], (s * .15, 1.20, .995), (.09, .09, .012), 0, .8)
        for k in range(5):
            box(det["titan"], (s * .15, 1.48 + k * .025, .91), (.16, .012, .03))
    bar(det["second"], (0, .92, 1.13), (0, 1.66, 1.0), .055, .04)

    # ---- wing on two posts ----
    sec = [(-.5, 0), (-.4, .06), (-.1, .09), (.3, .05), (.5, .01), (.5, -.012), (0, -.035), (-.4, -.03)]
    loft(det["wing"], [[(f * .80, 2.04 - .05 * f * f + a * .28, 1.06 - .025 * f ** 4 + .22 * (b + a * .10)) for a, b in sec] for f in [k / 10 - 1 for k in range(21)]])
    for s in (-1, 1):
        foot = skin.on((s * .50, 2.0, 2), TOP)
        bar(det["wingc"], (s * .50, 2.0, foot.z - .03), (s * .50, 2.04, 1.055), .035, .09)

    H.extras(skin, det, handle=(.02, .70), cap=(.62, 1.20), plate_at=(2.119, .50), word=("SULTAN", .815, .052), badge=((0, -3, .625), FRONT), plate_text="LEC 016")
    two_tone(body)
    two_tone(cabin)

    cal = bmesh.new()
    for key, (s, y, r, w) in WH.items():
        hub, disc = H.wheel(key, s, y, r, w, 1.015 if y < 0 else 1.035, "sultan", M)
        back = 0 if y < 0 else PI
        rings = []
        for k in range(9):
            a = back + (k / 8 * 2 - 1) * .50
            r1, r0 = r * .60, r * (.40 if 0 < k < 8 else .46)
            rings.append([(hub.x + s * (disc + x), y + q * H.math.cos(a), r + q * H.math.sin(a)) for q, x in ((r0, -.05), (r1, -.05), (r1, .016), (r1 * .96, .026), (r0, .026))])
        loft(cal, rings)
        for e in (-.40, .40):
            lathe(cal, (hub.x + s * (disc + .024), y + r * .50 * H.math.cos(back + e), r + r * .50 * H.math.sin(back + e)), (s, 0, 0), [(0, .010), (.010, .009), (.010, 0)], 2, 6)
    obj("Caliper", cal, M["caliper"], M["letters"], M["chrome"])
    names = dict(paint="Body_Details", carbon="Carbon", glass="Glass", trim="Trim", chrome="Chrome", lens="Headlight", drl="Headlight_DRL", tail="Taillight", amber="Indicator", metal="EngineMetal",
                 titan="Exhaust", second="SecondTone", wing="Body_Wing", wingc="RW_Carbon", window="Window", inside="Interior", stitch="Interior_Seams", screen="Interior_Screen",
                 plate="Plate", green="Plate_Band", red="Badge", letters="Lettering", mirror="Mirror_Body", mirrorglass="Mirror_Glass")  # their own nodes: the cockpit keeps them
    mats = dict(wing="second", wingc="carbon", mirror="paint", mirrorglass="chrome")
    for k, bm in det.items():
        if bm.faces:
            obj(names[k], bm, M[mats.get(k, k)])
        else:
            bm.free()
    H.finish("sultan")


if __name__ == "__main__":
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    build()
    if "preview" in args:
        H.pictures("sultan", args[args.index("preview") + 1])
