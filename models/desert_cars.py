# Two cars for the desert, built from code: SEHRA 4X4 (an old expedition wagon) and BAGOLA BUGGY (tubes, two seats, the engine behind).
# No real maker's shape, name or badge.   blender -b --factory-startup -P models/desert_cars.py [-- sehra|bagola] [preview <folder>]
# Front = -Y, ground z = 0. Node and material names as in hypercars.py, whose tools it uses; the game looks for them.
import math
import os
import sys
import bmesh
import bpy
from mathutils import Matrix, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from hypercars import PI, Skin, bar, box, cut, finish, frame, interior, lathe, lettering, loft, mat, obj, pictures, plate  # noqa: E402

PARTS = dict(paint="Body_Details", second="SecondTone", trim="Trim", chrome="Chrome", lens="Headlight", drl="Headlight_DRL", tail="Taillight", amber="Indicator", metal="EngineMetal", titan="Exhaust",
             window="Window", inside="Interior", stitch="Interior_Seams", screen="Interior_Screen", plate="Plate", letters="Lettering", steel="Frame", accent="Accent", canvas="Canvas", lamp="RoofLamps")


def materials(paint, accent, second):
    M = dict(paint=mat("Mat_Paint", paint, .3, .2), dark=mat("Mat_ArchLiner", (.006, .006, .007), .9), second=mat("Mat_SecondTone", second, .45), trim=mat("Mat_TrimDark", (.014, .014, .015), .7),
             chrome=mat("Mat_Chrome", (.62, .63, .66), .2, 1.0), lens=mat("Mat_HeadlightLens", (.55, .58, .60), .08, .3), drl=mat("Mat_HeadlightDRL", (.9, .95, 1.0), .2), tail=mat("Mat_TaillightLED", (.6, .005, .005), .25),
             amber=mat("Mat_Indicator", (.8, .28, .01), .3), metal=mat("Mat_EngineMetal", (.42, .43, .46), .35, .9), titan=mat("Mat_TitaniumBlued", (.34, .29, .30), .3, .9),
             window=mat("Mat_WindowTint", (.012, .016, .022), .04, .2), inside=mat("Mat_InteriorDark", (.05, .045, .04), .8), stitch=mat("Mat_InteriorAccent", accent, .7), screen=mat("Mat_Screen", (.02, .25, .45), .3),
             plate=mat("Mat_PlateWhite", (.75, .75, .72), .5), letters=mat("Mat_Lettering", (.78, .74, .64), .6), steel=mat("Mat_FrameBlack", (.018, .018, .02), .38, .5), accent=mat("Mat_Accent", accent, .45),
             canvas=mat("Mat_Canvas", (.30, .22, .11), .9), lamp=mat("Mat_LampCover", (.85, .55, .04), .3), rubber=mat("Mat_RubberTire", (.016, .015, .014), .9), disc=mat("Mat_Disc", (.14, .14, .15), .45, .7),
             caliper=mat("Mat_Caliper", accent, .4), rim=mat("Mat_Rim", (.70, .68, .62), .4, .2))
    next(n for n in M["window"].node_tree.nodes if n.type == "BSDF_PRINCIPLED").inputs["Alpha"].default_value = .50
    M["window"].surface_render_method = "BLENDED"
    b = next(n for n in M["drl"].node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    b.inputs["Emission Color"].default_value, b.inputs["Emission Strength"].default_value = (.95, .93, .85, 1), 2.0
    return M


def tube(bm, pts, r, seg=8):
    pts = [Vector(p) for p in pts]
    rings, u = [], None
    for k, p in enumerate(pts):
        d = (pts[min(k + 1, len(pts) - 1)] - pts[max(k - 1, 0)]).normalized()
        u = d.orthogonal().normalized() if u is None else (u - d * u.dot(d)).normalized()
        v = d.cross(u)
        rings.append([p + (u * math.cos(2 * PI * a / seg) + v * math.sin(2 * PI * a / seg)) * r for a in range(seg)])
    loft(bm, rings)


def bent(pts, r=.09, n=3):  # round the corners of a line
    pts = [Vector(p) for p in pts]
    out = [pts[0]]
    for a, b, c in zip(pts, pts[1:], pts[2:]):
        p, q = b + (a - b).normalized() * r, b + (c - b).normalized() * r
        out += [p.lerp(b, t).lerp(b.lerp(q, t), t) for t in (k / n for k in range(n + 1))]
    return out + [pts[-1]]


def moved(bm, by, n=0):  # everything after the first n points
    bm.verts.ensure_lookup_table()
    for v in bm.verts[n:]:
        v.co += Vector(by)


def tyre(name, side, x, y, r, width, M, kind, lugs=20):
    """A mud tyre on a steel wheel. x: its middle."""
    bm = bmesh.new()
    X, O, h, rim = (side, 0, 0), (0, 0, 0), width / 2, r * .60
    deep = .022
    lathe(bm, O, X, [(-h * .80, rim * .97), (-h * .96, rim * 1.05), (-h, r * .80), (-h * .90, r - deep * 1.4), (-h * .6, r - deep), (h * .6, r - deep), (h * .90, r - deep * 1.4), (h, r * .80), (h * .96, rim * 1.05), (h * .80, rim * .97)], 0, 36)
    for k in range(lugs):  # blocks: two rows in the middle, two over the shoulders
        for row, (x0, x1, half) in enumerate(((-.40, -.04, .30), (.04, .40, .30), (-1.0, -.52, .27), (.52, 1.0, .27))):
            a = 2 * PI * (k + (.5 if row in (1, 2) else 0)) / lugs
            w = half * 2 * PI / lugs
            ring = []
            for q0, q1 in ((r - deep * 1.5, r - deep * 1.5), (r if row < 2 else r - .003, r if row < 2 else r - .003)):
                skew = .10 * (1 if row % 2 else -1)
                ring.append([(side * x_ * h, q * math.cos(b), q * math.sin(b)) for x_, q, b in
                             ((x0, q0 - (.030 if x0 == -1.0 else 0), a - w), (x1, q0 - (.030 if x1 == 1.0 else 0), a - w + skew * w * 4), (x1, q1 - (.030 if x1 == 1.0 else 0), a + w + skew * w * 4), (x0, q1 - (.030 if x0 == -1.0 else 0), a + w))])
            loft(bm, ring)
    lettering(bm, "REGISTAN  M/T", .036, lambda u, z: (side * (h * .985), side * math.sin(u / (r * .70) + .6) * (r * .705 + z), math.cos(u / (r * .70) + .6) * (r * .705 + z)), 5)
    lathe(bm, O, X, [(-h * .82, rim * .98), (-h * .6, rim * .90), (h * .45, rim * .88), (h * .84, rim * .95), (h * .93, rim * 1.03), (h * .84, rim * 1.05)], 1, 32)  # barrel
    lathe(bm, O, X, [(.030, r * .20), (.030, r * .47), (.054, r * .47), (.054, r * .20)], 3, 28)  # brake disc
    face = h * .42
    if kind == "steel":  # a pressed steel wheel: dish with eight round holes, hub in the middle
        lathe(bm, O, X, [(h * .50, rim * .90), (face * 1.1, rim * .80), (face * .72, rim * .56), (face * .95, rim * .40), (face * .95, rim * .30), (face * .8, 0)], 1, 32)
        for k in range(8):
            a = 2 * PI * k / 8
            lathe(bm, (side * (face * .93 + .006), rim * .70 * math.cos(a), rim * .70 * math.sin(a)), (side, -.25 * math.cos(a), -.25 * math.sin(a)), [(0, rim * .115), (.001, 0)], 2, 12)
        lathe(bm, O, X, [(face * .9, rim * .22), (face + .055, rim * .20), (face + .065, rim * .13), (face + .065, 0)], 4, 14)
    else:  # five wide spokes and a bolted ring
        for k in range(5):
            a = 2 * PI * k / 5 + PI / 2
            n, u = Vector((0, math.cos(a), math.sin(a))), Vector((0, -math.sin(a), math.cos(a)))
            loft(bm, [[n * q - u * w + ex * (xx - .03), n * q + u * w + ex * (xx - .03), n * q + u * w * .7 + ex * xx, n * q - u * w * .7 + ex * xx] for ex in (Vector((side, 0, 0)),) for q, w, xx in ((rim * .12, .036, face + .01), (rim * .5, .034, face), (rim * .97, .052, h * .74))], 1)
        lathe(bm, O, X, [(face * .6, rim * .26), (face + .03, rim * .24), (face + .04, rim * .15), (face + .04, 0)], 4, 14)
        lathe(bm, O, X, [(h * .86, rim * .90), (h * .97, rim * .91), (h * .99, rim * 1.02), (h * .90, rim * 1.06)], 6, 32)
        for k in range(16):
            a = 2 * PI * k / 16
            lathe(bm, (side * h * .97, rim * .97 * math.cos(a), rim * .97 * math.sin(a)), X, [(0, .010), (.010, .009), (.010, 0)], 4, 6)
    for k in range(5):
        a = 2 * PI * k / 5 + .3
        lathe(bm, (side * (face + .002), rim * .33 * math.cos(a), rim * .33 * math.sin(a)), X, [(0, .013), (.018, .012), (.018, 0)], 4, 6)
    o = obj(name, bm, M["rubber"], M["rim"], M["dark"], M["disc"], M["chrome"], M["letters"], M["accent"], smooth=32)
    o.location = (x, y, r)
    return o


def calipers(M, wheels):
    bm = bmesh.new()
    for side, x, y, r in wheels:
        back = 0 if y < 0 else PI
        loft(bm, [[(x + side * dx, y + q * math.cos(back + a), r + q * math.sin(back + a)) for q, dx in ((r * .34, 0), (r * .50, 0), (r * .50, .072), (r * .34, .072))] for a in (-.45, -.22, 0, .22, .45)])
    obj("Caliper", bm, M["caliper"])


def spring(det, a, b, r=.045):  # a damper with its coil
    a, b = Vector(a), Vector(b)
    tube(det["metal"], [a, b], r * .45, 6)
    d = (b - a).normalized()
    u = d.orthogonal().normalized()
    v = d.cross(u)
    n = 30
    tube(det["accent"], [a.lerp(b, .22 + .7 * k / n) + (u * math.cos(k * 1.05) + v * math.sin(k * 1.05)) * r for k in range(n + 1)], .010, 5)


def lamp(det, c, d, r, glass="lens"):  # a round lamp: housing, bright ring, glass
    lathe(det["trim"], c, d, [(-.09, 0), (-.085, r * .5), (-.02, r * .98), (.0, r * 1.04)], 0, 18)
    lathe(det["chrome"], c, d, [(.0, r * 1.04), (.018, r * 1.02), (.018, r * .88)], 0, 18)
    lathe(det[glass], c, d, [(.012, r * .88), (.026, r * .5), (.030, 0)], 0, 18)


def part(name, at, M, axis=None, **pieces):
    """What car.gd moves: an object of its own that turns round `at` (its own upright axis lies along `axis`)."""
    bm = bmesh.new()
    for k, src in enumerate(pieces.values()):
        for f in src.faces:
            f.material_index = k
        me = bpy.data.meshes.new("tmp")
        src.to_mesh(me)
        bm.from_mesh(me)
        src.free()
    turn = Vector((0, 0, 1)).rotation_difference(Vector(axis or (0, 0, 1))).to_matrix().to_4x4()
    place = Matrix.Translation(at) @ turn
    bm.transform(place.inverted())
    o = obj(name, bm, *(M[k] for k in pieces))
    o.location, o.rotation_euler = at, turn.to_euler()


def coil(name, a, b, r, M):  # from the car down to the wheel: the game stretches it
    d = dict(metal=bmesh.new(), accent=bmesh.new())
    spring(d, b, a, r)
    part(name, a, M, Vector(b) - Vector(a), **d)


def steering(at, bm, M):
    part("SteerWheel", at, M, (0, .92, .38), inside=bm)


def close(name, det, M, **limits):
    for k, bm in det.items():
        if bm.faces:
            obj(PARTS[k], bm, M[k])
        else:
            bm.free()
    finish(name, **limits)


# ---------------- SEHRA 4X4 ----------------
def sehra():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    M = materials((.035, .235, .235), (.72, .22, .02), (.72, .64, .47))
    det = {k: bmesh.new() for k in PARTS}
    fy, ry, r, wx = -1.42, 1.40, .43, .86
    # tub: y, half width at the sill, at the belt, foot, belt
    bm = bmesh.new()
    rings = []
    for y, w0, w1, z0, z1 in ((-2.06, .76, .80, .62, 1.05), (-2.02, .82, .87, .56, 1.085), (-1.90, .85, .905, .52, 1.10), (-1.0, .87, .925, .47, 1.135), (-.80, .87, .93, .47, 1.14), (.6, .88, .94, .47, 1.14), (1.90, .87, .93, .50, 1.14), (2.03, .85, .91, .54, 1.13), (2.06, .82, .88, .57, 1.11)):
        half = [(0, z0), (w0 * .9, z0), (w0, z0 + .06), (w1 + .012, .82), (w1 + .015, .93), (w1 - .01, z1 - .05), (w1 - .05, z1), (w1 * .5, z1 + .012), (0, z1 + .016)]
        rings.append([(x, y, z) for x, z in half] + [(-x, y, z) for x, z in reversed(half[1:-1])])
    loft(bm, rings)
    body = obj("Body", bm, M["paint"], M["dark"], smooth=35)
    for s in (-1, 1):
        for y in (fy, ry):
            R = r + .085
            bm = bmesh.new()
            loft(bm, [[(s * x, y + R * math.cos(2 * PI * k / 28), r + .05 + R * .96 * math.sin(2 * PI * k / 28)) for k in range(28)] for x in (.52, 1.3)])
            cut(body, bm, M["dark"])
            arc = [(-.10 + 1.20 * k / 20) * PI for k in range(21)]  # wide black flares
            loft(det["trim"], [[(s * x, y + (R + q) * math.cos(a), r + .05 + (R + q) * .96 * math.sin(a)) for x, q in ((.86, -.004), (1.035, .004), (1.045, .022), (1.02, .055), (.86, .085))] for a in arc])
            for k in range(2, 20, 3):
                lathe(det["chrome"], (s * 1.022, y + (R + .040) * math.cos(arc[k]), r + .05 + (R + .040) * .96 * math.sin(arc[k])), (s, 0, .3), [(0, .009), (.007, .007), (.007, 0)], 0, 6)
    # cabin: a tapered box in the second colour above the belt, hollow, with glass
    foot, top, zb, zt = [(-.90, .885), (2.02, .885)], [(-.52, .765), (1.93, .775)], 1.12, 1.74
    level = lambda t: [((foot[0][0] + (top[0][0] - foot[0][0]) * t), (foot[1][0] + (top[1][0] - foot[1][0]) * t), foot[0][1] + (top[0][1] - foot[0][1]) * t, zb + (zt - zb) * t)]
    bm = bmesh.new()
    rings = []
    for t, inset in ((0, 0), (.88, 0), (.96, .02), (1.0, .07)):
        y0, y1, w, z = level(t)[0]
        y0, y1, w = y0 + inset, y1 - inset, w - inset
        c = .07
        rings.append([(-w, y0 + c, z), (-w + c, y0, z), (w - c, y0, z), (w, y0 + c, z), (w, y1 - c, z), (w - c, y1, z), (-w + c, y1, z), (-w, y1 - c, z)])
    loft(bm, rings)
    cabin = obj("Body_Cabin", bm, M["paint"], M["dark"], smooth=35)
    bm = bmesh.new()
    y0, y1, w, z = level(-.05)[0]
    y2, y3, w2, z2 = level(.93)[0]
    loft(bm, [[(-w + .05, y0 + .06, z), (w - .05, y0 + .06, z), (w - .05, y1 - .05, z), (-w + .05, y1 - .05, z)], [(-w2 + .05, y2 + .06, z2), (w2 - .05, y2 + .06, z2), (w2 - .05, y3 - .05, z2), (-w2 + .05, y3 - .05, z2)]])
    cut(cabin, bm, M["dark"])
    bm = bmesh.new()  # the inside of the tub
    loft(bm, [[(-.82, -.72, z), (.82, -.72, z), (.82, 1.95, z), (-.82, 1.95, z)] for z in (.62, 1.4)])
    cut(body, bm, M["dark"])

    def pane(at, corners):  # an opening with a rubber frame and glass; at(u, v) -> point, corners in (u, v)
        n = (at(1, 0) - at(0, 0)).cross(at(0, 1) - at(0, 0)).normalized()
        P = [at(u, v) for u, v in corners]
        bm = bmesh.new()
        loft(bm, [[p - n * .12 for p in P], [p + n * .12 for p in P]])
        cut(cabin, bm, M["dark"])
        frame_ = P + P[:1]
        for a, b in zip(frame_, frame_[1:]):
            tube(det["trim"], [a, b], .013, 5)
        plate(det["window"], P, n, .006)
    for s in (-1, 1):  # sides: u = y, v = share of the height
        def at(u, v, s=s):
            return Vector((s * (foot[0][1] + (top[0][1] - foot[0][1]) * v), u, zb + (zt - zb) * v))
        order = 1 if s > 0 else -1
        for q in ([(-.58, .12), (.05, .12), (.05, .84), (-.33, .84)], [(.17, .12), (.92, .12), (.92, .84), (.17, .84)], [(1.04, .12), (1.84, .12), (1.80, .84), (1.04, .84)]):
            pane(at, q[::order])
    pane(lambda u, v: Vector((u * (.80 - .08 * v), foot[0][0] + (top[0][0] - foot[0][0]) * v, zb + (zt - zb) * v)), [(-.95, .12), (-.03, .12), (-.03, .84), (-.95, .84)])
    pane(lambda u, v: Vector((u * (.80 - .08 * v), foot[0][0] + (top[0][0] - foot[0][0]) * v, zb + (zt - zb) * v)), [(.03, .12), (.95, .12), (.95, .84), (.03, .84)])
    pane(lambda u, v: Vector((-u * .78, foot[1][0] + (top[1][0] - foot[1][0]) * v, zb + (zt - zb) * v)), [(-.86, .16), (.86, .16), (.84, .80), (-.84, .80)])
    box(det["second"], (0, .715, 1.725), (1.42, 2.34, .045), 0, .97)  # cream roof
    for k in range(5):
        box(det["second"], (-.5 + .25 * k, .72, 1.752), (.05, 2.2, .016))
    # the inside
    marks = {k: len(det[k].verts) for k in det}
    wheel = bmesh.new()
    interior(det, wheel)
    for k, n in marks.items():
        moved(det[k], (0, -.02, .36), n)
    box(det["inside"], (0, 1.32, .92), (1.45, .5, .5), 0, .95)  # back bench and boot load
    box(det["canvas"], (.25, 1.72, 1.02), (.7, .36, .34), 0, .92)
    box(det["accent"], (-.42, 1.72, .98), (.4, .3, .26))

    # hood: raised middle, latches, vents, black glare panel
    box(det["paint"], (0, -1.42, 1.135), (.98, 1.02, .05), 0, .94)
    box(det["trim"], (0, -1.36, 1.158), (.70, .74, .010), 0, .97)
    for s in (-1, 1):
        for y in (-1.80, -1.10):
            box(det["steel"], (s * .73, y, 1.125), (.05, .11, .03))
        for k in range(4):
            box(det["trim"], (s * .30, -1.00 + .045 * k, 1.150), (.30, .020, .012))
        tube(det["steel"], [(s * .30, -.90, 1.17), (s * .16, -.70, 1.40), (s * .40, -.70, 1.42)], .008, 5)  # wipers
    lettering(det["letters"], "SEHRA", .20, lambda a, b: (a, -1.36 + b, 1.166))
    # face: grille of flat bars in a black surround, round lamps
    box(det["trim"], (0, -2.05, .865), (1.52, .05, .31))
    for k in range(5):
        box(det["second"], (0, -2.082, .755 + .052 * k), (.86, .022, .026))
    for s in (-1, 1):
        lamp(det, (s * .60, -2.075, .885), (0, -1, 0), .118)
        lathe(det["drl"], (s * .60, -2.105, .885), (0, -1, 0), [(0, .034), (.004, .030), (.004, 0)], 0, 12)
        lathe(det["amber"], (s * .60, -2.07, .715), (0, -1, 0), [(0, .040), (.022, .036), (.026, 0)], 0, 12)
    lettering(det["letters"], "4X4", .11, lambda a, b: (a, -2.098, .862 + b))
    # front bumper: steel beam, winch, hoops, tow hooks
    loft(det["steel"], [[(x, y - d, z) for y, z in ((-2.12, .50), (-2.30, .53), (-2.31, .67), (-2.12, .69))] for x, d in ((-.92, -.10), (-.66, 0), (.66, 0), (.92, -.10))])
    lathe(det["metal"], (-.20, -2.26, .735), (1, 0, 0), [(0, 0), (0, .055), (.05, .055), (.05, .040), (.35, .040), (.35, .055), (.40, .055), (.40, 0)], 0, 14)
    box(det["steel"], (0, -2.25, .69), (.62, .12, .02))
    tube(det["steel"], bent([(-.50, -2.24, .66), (-.50, -2.30, 1.02), (.50, -2.30, 1.02), (.50, -2.24, .66)], .12), .027)
    tube(det["steel"], bent([(-.86, -2.18, .66), (-.84, -2.21, 1.06), (-.50, -2.28, .90)], .08), .022)
    tube(det["steel"], bent([(.86, -2.18, .66), (.84, -2.21, 1.06), (.50, -2.28, .90)], .08), .022)
    for s in (-1, 1):
        tube(det["accent"], bent([(s * .42, -2.29, .57), (s * .42, -2.37, .57), (s * .42, -2.37, .64), (s * .42, -2.29, .64)], .03, 2), .013, 6)
        lamp(det, (s * .30, -2.33, .90), (0, -1, .04), .085, "lamp")
    plate(det["metal"], [(-.42, -2.24, .50), (.42, -2.24, .50), (.40, -1.85, .40), (-.40, -1.85, .40)], (0, 0, 1), .012)  # skid plate
    # sides: door lines, hinges, handles, rails, steps, stripe
    for s in (-1, 1):
        def X(y, z, o=0.0):  # on the side of the tub
            belt = .925 + .015 * min(1, (y + 1) / 1.6)
            line = ((.53, belt - .06), (.82, belt + .012), (.93, belt + .015), (1.09, belt - .01), (1.14, belt - .05))
            (z0, x0), (z1, x1) = next((a, b) for a, b in zip(line, line[1:]) if z <= b[0] or b is line[-1])
            return (s * (x0 + (x1 - x0) * (z - z0) / (z1 - z0) + o), y, z)
        for y in (-.76, .11, .98):
            tube(det["trim"], [X(y, z) for z in (.56, .82, .93, 1.08, 1.13)], .005, 5)
        bar(det["trim"], X(-.76, .56), X(.98, .56), .008, .010)
        for y in (-.70, .17):
            for z in (.72, 1.02):
                box(det["trim"], X(y, z, .008), (.022, .09, .035))
        for y in (0.0, .87):
            box(det["trim"], X(y - .05, 1.0, .012), (.022, .13, .028))
        for z, h, m in ((.865, .055, "second"), (.815, .018, "accent")):  # painted band
            loft(det[m], [[X(y, z + d, o) for d, o in ((-h / 2, .004), (h / 2, .004), (h / 2, -.01), (-h / 2, -.01))] for y in (-.86, .86)])
        for word, y in (("SEHRABAD", -.32), ("EXPEDITION", .54)) if s > 0 else (("SEHRABAD", .54), ("EXPEDITION", -.32)):
            lettering(det["letters"], word, .085, lambda a, b: X(y + a * s, .69 + b, .004))
        tube(det["steel"], bent([(s * .84, -.84, .50), (s * 1.02, -.76, .42), (s * 1.02, .74, .42), (s * .84, .82, .50)], .10), .034)
        for y in (-.4, .4):
            tube(det["steel"], [(s * .80, y, .50), (s * 1.02, y, .42)], .022, 6)
        tube(det["steel"], [(s * .91, -.62, 1.13), (s * 1.02, -.66, 1.22)], .011, 6)  # mirror
        box(det["trim"], (s * 1.03, -.665, 1.30), (.13, .045, .20), 0, .9)
        box(det["chrome"], (s * 1.03, -.640, 1.305), (.10, .006, .16))
        for y in (fy, ry):
            plate(det["trim"], [(s * .72, y + .50, .24), (s * 1.0, y + .50, .24), (s * 1.0, y + .47, .56), (s * .72, y + .47, .56)], (0, 1, 0), .012)  # mud flaps
        # chassis, axles, springs
        bar(det["steel"], (s * .46, -2.1, .52), (s * .46, 2.1, .52), .08, .12)
        for y in (fy, ry):
            coil("Coil_%s%s" % ("F" if y < 0 else "R", "L" if s < 0 else "R"), (s * .52, y + .12, .84), (s * .58, y + .10, .40), .045, M)
    for y in (fy, ry):  # solid axles
        bm = bmesh.new()
        tube(bm, [(-.72, y, r), (.72, y, r)], .045)
        lathe(bm, (.16, y, r), (0, 1, 0), [(-.16, .05), (-.10, .13), (.06, .14), (.13, .06), (.13, 0)], 0, 12)
        part("Axle_F" if y < 0 else "Axle_R", (0, y, r), M, steel=bm)
    # snorkel up the right pillar (the left one of a right-hand drive)
    tube(det["trim"], bent([(.90, -1.20, 1.02), (1.0, -1.14, 1.08), (.955, -.86, 1.16), (.835, -.52, 1.74), (.835, -.50, 1.86)], .09), .038)
    box(det["trim"], (.835, -.55, 1.90), (.11, .17, .11), 0, .85)
    # roof rack with what one takes along
    rz = 1.845
    for s in (-1, 1):
        for y0_, y1_, z in ((-.42, 1.36, rz), (-.42, 1.36, rz + .11)):
            tube(det["steel"], [(s * .70, y0_, z), (s * .70, y1_, z)], .014, 6)
        for y in (-.42, .02, .46, .90, 1.36):
            tube(det["steel"], [(s * .70, y, rz - .10), (s * .70, y, rz + .11)], .012, 6)
    for y in [-.42 + .178 * k for k in range(11)]:
        tube(det["steel"], [(-.70, y, rz), (.70, y, rz)], .010, 5)
    for y in (-.42, 1.36):
        tube(det["steel"], [(-.70, y, rz + .11), (.70, y, rz + .11)], .014, 6)
    for k in range(4):  # lamps on the front of the rack
        lamp(det, (-.48 + .32 * k, -.49, rz + .035), (0, -1, 0), .078, "lamp")
    lathe(det["canvas"], (-.52, .05, rz + .115), (1, 0, 0), [(0, 0), (0, .09), (.02, .105), (.92, .105), (.94, .09), (.94, 0)], 0, 12)  # rolled tent
    for x in (-.30, .20):
        lathe(det["accent"], (x, .05, rz + .115), (1, 0, 0), [(0, .108), (.03, .108)], 0, 12)
    box(det["canvas"], (-.30, .52, rz + .10), (.62, .52, .18), 0, .92)
    box(det["trim"], (.32, .44, rz + .09), (.50, .38, .16))
    for x in (.12, .32, .52):  # jerry cans
        box(det["accent"], (x, .98, rz + .14), (.15, .34, .25), 0, .96)
        box(det["trim"], (x, .92, rz + .275), (.04, .12, .03))
    lathe(det["metal"], (-.35, 1.08, rz + .06), (0, 0, 1), [(0, 0), (0, .20), (.10, .20), (.14, .16), (.14, 0)], 0, 14)
    for k in range(2):  # sand ladders on the left side of the rack
        x = -.735 - .022 * k
        plate(det["accent"], [(x, -.10, rz - .09), (x, 1.10, rz - .09), (x, 1.10, rz + .13), (x, -.10, rz + .13)], (1, 0, 0), .010)
    for a in range(10):
        for b in range(2):
            lathe(det["trim"], (-.763, -.02 + a * .115, rz - .035 + b * .11), (-1, 0, 0), [(0, .034), (.001, 0)], 0, 8)
    tube(det["canvas"], [(.735, -.10, rz + .02), (.735, .86, rz + .02)], .016, 6)  # shovel on the right side of the rack
    plate(det["metal"], [(.735, .84, rz - .07), (.735, .90, rz - .09), (.735, 1.16, rz - .07), (.735, 1.22, rz + .02), (.735, 1.16, rz + .11), (.735, .90, rz + .13), (.735, .84, rz + .11)], (1, 0, 0), .008)
    tube(det["trim"], [(.735, -.10, rz - .05), (.735, -.10, rz + .09)], .013, 6)
    lathe(det["trim"], (.935, 1.86, .98), (1, 0, .04), [(-.02, .085), (.012, .080), (.014, .062), (.020, .060), (.022, 0)], 0, 16)  # fuel cap
    for s in (-1, 1):
        for k in range(4):  # air vents behind the front wheels
            bar(det["trim"], (s * .945, -.80 + .035 * k, .90), (s * .945, -.80 + .035 * k, 1.02), .014, .012)
        lathe(det["amber"], (s * .935, -1.02, .99), (s, 0, 0), [(-.01, .03), (.012, .026), (.016, 0)], 0, 10)
    bm = bmesh.new()  # aerial
    tube(bm, [(.84, -.96, 1.10), (.85, -.945, 1.6), (.86, -.93, 2.05)], .005, 4)
    part("Whip", (.84, -.96, 1.10), M, steel=bm)
    # tail: spare wheel, cans, lamps, ladder, bumper, plate
    sp = tyre("Spare", 1, 0, 0, .40, .27, M, "steel", 16)
    sp.rotation_euler, sp.location = (0, 0, PI / 2), (.16, 2.215, 1.02)
    bpy.context.view_layer.update()
    sp.data.transform(sp.matrix_world)
    sp.matrix_world.identity()
    sp.location, sp.rotation_euler = (0, 0, 0), (0, 0, 0)
    box(det["steel"], (.16, 2.09, 1.02), (.26, .10, .26))
    for s in (-1, 1):
        for z, m, h in ((.99, "tail", .15), (.865, "amber", .07)):
            box(det[m], (s * .81, 2.066, z), (.10, .030, h))
        box(det["trim"], (s * .81, 2.058, .95), (.13, .022, .29))
    for x in (-.70, -.46):
        tube(det["steel"], bent([(x, 2.09, .70), (x, 2.13, 1.10), (x, 2.02, 1.76), (x, 1.80, 1.84)], .08), .013, 6)
    for k in range(7):
        z = .78 + .145 * k
        y = 2.095 + min(.035, (z - .7) * .1) - max(0, z - 1.10) * .17
        tube(det["steel"], [(-.70, y, z), (-.46, y, z)], .010, 5)
    loft(det["steel"], [[(x, y - d, z) for y, z in ((2.06, .50), (2.24, .53), (2.25, .66), (2.06, .68))] for x, d in ((-.92, .10), (-.70, 0), (.70, 0), (.92, .10))])
    box(det["trim"], (-.42, 2.262, .60), (.37, .010, .105))
    box(det["plate"], (-.42, 2.268, .60), (.345, .010, .082))
    lettering(det["trim"], "SBD 786", .070, lambda a, b: (-.42 - a, 2.2745, .60 + b))
    tube(det["titan"], [(.60, 1.2, .46), (.62, 2.0, .44), (.62, 2.27, .44)], .032, 12)
    lathe(det["trim"], (.62, 2.271, .44), (0, 1, 0), [(0, .026), (.001, 0)], 0, 12)

    W = {"Wheel_FL": (-1, fy), "Wheel_FR": (1, fy), "Wheel_RL": (-1, ry), "Wheel_RR": (1, ry)}
    for key, (s, y) in W.items():
        tyre(key, s, s * wx, y, r, .29, M, "steel")
    calipers(M, [(s, s * wx, y, r) for s, y in W.values()])
    steering(Vector((-.36, -.235, .735)), wheel, M)
    close("sehra", det, M, long=(4.5, 5.0), high=2.15)


# ---------------- BAGOLA BUGGY ----------------
def bagola():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    M = materials((.82, .50, .02), (.80, .10, .02), (.015, .20, .22))
    M["rim"] = mat("Mat_RimBlack", (.03, .03, .033), .35, .6)
    det = {k: bmesh.new() for k in PARTS}
    fy, ry, fr, rr = -1.52, 1.36, .39, .45
    # one-piece shell: pointed nose, open tub, side pods. y, half width, foot, shoulder, middle
    bm = bmesh.new()
    rings = []
    for y, w, z0, z1, zm in ((-2.02, .13, .55, .64, .66), (-1.95, .21, .49, .69, .72), (-1.70, .29, .43, .76, .81), (-1.30, .37, .39, .84, .92), (-.95, .47, .37, .89, 1.0), (-.70, .56, .36, .90, 1.02), (-.35, .62, .36, .88, .92), (.40, .65, .36, .88, .90), (.72, .64, .38, .90, .92), (.86, .60, .42, .88, .90)):
        half = [(0, z0), (w * .75, z0), (w, z0 + .10), (w * 1.02, (z0 + z1) / 2), (w * .96, z1 - .05), (w * .82, z1), (w * .45, zm - .012), (0, zm)]
        rings.append([(x, y, z) for x, z in half] + [(-x, y, z) for x, z in reversed(half[1:-1])])
    loft(bm, rings)
    body = obj("Body", bm, M["paint"], M["dark"], smooth=40)
    skin = Skin([body])  # before the cuts: the letters lie on it
    bm = bmesh.new()  # cockpit
    loft(bm, [[(x, y, z) for x, y in ((-w, y0), (w, y0), (w + .05, .10), (w + .05, .74), (-w - .05, .74), (-w - .05, .10))] for w, y0, z in ((.46, -.44, .46), (.50, -.52, 1.3))])
    cut(body, bm, M["dark"])
    for s in (-1, 1):  # low door cut-outs
        bm = bmesh.new()
        loft(bm, [[(s * x, y, z) for y, z in ((-.32, 1.1), (-.18, .72), (.30, .70), (.46, 1.1))] for x in (.40, .9)])
        cut(body, bm, M["dark"])
    marks = {k: len(det[k].verts) for k in det}
    wheel = bmesh.new()
    interior(det, wheel)
    for k, n in marks.items():
        moved(det[k], (0, -.02, .16), n)
        for v in det[k].verts[n:]:  # a narrower cockpit
            v.co.x *= .85
    seat = Vector((.36 * .15, -.02, .16))
    for v in wheel.verts:
        v.co += seat
    # tubes: main hoop, front hoop, roof, stays, side bars, the cradle of the engine
    T = det["steel"]
    R = .026
    for s in (-1, 1):
        A, B, C, D = (s * .60, -.62, .92), (s * .51, -.22, 1.52), (s * .50, .58, 1.58), (s * .64, .70, .42)
        tube(T, bent([(s * .52, -1.05, .82), A, B, C, (s * .62, .72, .95), D], .10), R)
        tube(T, bent([C, (s * .52, 1.30, 1.18), (s * .46, 2.02, .82), (s * .44, 2.06, .50)], .12), R)
        tube(T, [(s * .52, 1.30, 1.18), (s * .60, .72, .72)], R * .8)
        tube(T, [(s * .50, 1.62, 1.02), (s * .46, 1.50, .46)], R * .8)
        tube(T, [(s * .62, .72, .44), (s * .46, 1.50, .44), (s * .44, 2.06, .50)], R)
        tube(T, bent([(s * .60, -.62, .60), (s * .74, -.44, .56), (s * .76, .54, .56), (s * .63, .70, .62)], .10), R)  # bar beside the seats
        tube(T, [(s * .75, 0, .56), (s * .60, 0, .42)], R * .8)
        tube(T, [B, (s * .60, .66, 1.06)], R * .7)
        # arms, dampers, half shafts, hubs
        for end, y, r, x, zi, xi in (("F", fy, fr, .78, .50, .28), ("R", ry, rr, .76, .52, .42)):
            bm = bmesh.new()
            for dy in (-.20, .20):
                tube(bm, [(s * xi, y + dy, zi - .04), (s * (x - .06), y, r - .09)], .017, 6)
                tube(bm, [(s * xi, y + dy * .8, zi + .13), (s * (x - .06), y, r + .11)], .014, 6)
            bar(bm, (s * (x - .06), y, r - .12), (s * (x - .06), y, r + .14), .06, .05)
            tube(bm, [(s * xi, y, zi), (s * (x - .02), y, r)], .018, 8)
            key = end + ("L" if s < 0 else "R")
            part("Arm_" + key, (s * xi, y, zi), M, steel=bm)
            tube(det["metal"], [(s * .14, y, zi), (s * xi, y, zi)], .018, 8)  # half shaft as far as its joint
            if end == "F":
                coil("Coil_" + key, (s * .34, fy + .14, .98), (s * .60, fy + .06, fr - .02), .050, M)
            else:
                coil("Coil_" + key, (s * .50, ry - .18, 1.10), (s * .62, ry - .10, rr), .055, M)
        # mudguards behind the front wheels, lamps, mirrors, belts
        loft(det["paint"], [[(s * x, fy + q * math.cos(a), fr + q * math.sin(a)) for x, q in ((.68, fr + .05), (.92, fr + .05), (.92, fr + .062), (.68, fr + .062))] for a in [PI * (.05 + .50 * k / 8) for k in range(9)]])
        tube(T, [(s * .50, fy + .30, .78), (s * .76, fy + .20, fr + .40)], .012, 5)
        loft(det["paint"], [[(s * x, ry + q * math.cos(a), rr + q * math.sin(a)) for x, q in ((.60, rr + .05), (.94, rr + .05), (.94, rr + .064), (.60, rr + .064))] for a in [PI * (.12 + .62 * k / 10) for k in range(11)]])
        tube(T, [(s * .50, 1.40, 1.10), (s * .72, ry, rr + rr + .055)], .012, 5)
        lamp(det, (s * .30, -1.80, .90), (0, -1, 0), .105)
        lathe(det["drl"], (s * .30, -1.83, .90), (0, -1, 0), [(0, .032), (.004, .028), (.004, 0)], 0, 12)
        tube(T, [(s * .26, -1.72, .72), (s * .30, -1.74, .84)], .014, 6)
        lathe(det["amber"], (s * .20, -1.975, .66), (0, -1, 0), [(0, .026), (.014, .022), (.016, 0)], 0, 10)
        tube(T, [(s * .56, -.42, 1.20), (s * .74, -.46, 1.24)], .009, 5)
        box(det["trim"], (s * .78, -.47, 1.26), (.15, .03, .09), 0, .9)
        box(det["chrome"], (s * .78, -.453, 1.26), (.13, .004, .07))
        for dx in (-.09, .09):
            bar(det["accent"], (s * .36 + dx, .46, .74), (s * .36 + dx * .8, .60, 1.12), .045, .010)
        # paint on the pods
        for k, m in ((0, "second"), (1, "accent")):
            z0 = .50 + .075 * k
            loft(det[m], [[(s * (.634 + .03 * (y + .5) / 1.2 + o), y, z) for o, z in ((.004, z0), (.004, z0 + .045), (-.03, z0 + .045), (-.03, z0))] for y in (-.30, .10, .66)])
        lettering(det["letters"], "BAGOLA", .15, lambda a, b: skin.on((s * 2, .20 + a * s, .69 + b), (-s, 0, 0), .005))
    for a, b in (((-.51, -.22, 1.52), (.51, -.22, 1.52)), ((-.50, .58, 1.58), (.50, .58, 1.58)), ((-.60, -.62, .92), (.60, -.62, .92)), ((-.52, 1.30, 1.18), (.52, 1.30, 1.18)), ((-.46, 2.02, .82), (.46, 2.02, .82)), ((-.44, 2.06, .50), (.44, 2.06, .50)),
                 ((-.48, .60, 1.50), (.60, .71, .80)), ((.48, .60, 1.50), (-.60, .71, .80)), ((-.46, 1.50, .44), (.46, 1.50, .44))):
        tube(T, [a, b], R * .9)
    plate(det["paint"], [(-.50, -.22, 1.555), (.50, -.22, 1.555), (.49, .56, 1.612), (-.49, .56, 1.612)], (0, 0, 1), .014)  # roof
    lathe(det["letters"], (0, .17, 1.592), (0, -.07, 1), [(0, .22), (.003, .215), (.003, 0)], 0, 24)
    lettering(det["trim"], "07", .30, lambda a, b: (-a, .17 - b, 1.598 - b * .073))
    lettering(det["letters"], "BAGOLA", .13, lambda a, b: skin.on((a, -1.18 + b, 2), (0, 0, -1), .005))
    for k in range(4):  # lamps over the windscreen
        lamp(det, (-.36 + .24 * k, -.30, 1.625), (0, -1, 0), .080, "lamp")
    tube(T, [(-.48, -.26, 1.58), (.48, -.26, 1.58)], .014, 6)
    for s in (-1, 1):  # towers that hold the front dampers
        top = (s * .34, fy + .14, .98)
        tube(T, [(s * .33, fy - .16, .74), top, (s * .44, fy + .46, .80)], R * .8)
        lathe(det["metal"], top, (0, 1, 0), [(-.045, 0), (-.045, .030), (.045, .030), (.045, 0)], 0, 10)
    tube(T, [(-.34, fy + .14, .98), (.34, fy + .14, .98)], R * .8)
    lathe(det["accent"], (0, .655, .56), (0, 0, 1), [(0, 0), (0, .055), (.27, .055), (.31, .030), (.33, .030), (.33, 0)], 0, 14)  # fire extinguisher between the seats
    tube(det["chrome"], [(.02, -.02, .72), (.03, .04, .95)], .010, 6)  # gear lever
    lathe(det["trim"], (.03, .04, .95), (0, 0, 1), [(-.02, 0), (0, .026), (.025, .022), (.035, 0)], 0, 10)
    # bumpers
    tube(T, bent([(-.24, -1.80, .50), (-.34, -2.20, .56), (.34, -2.20, .56), (.24, -1.80, .50)], .10), R)
    tube(T, bent([(-.20, -1.86, .72), (-.24, -2.20, .74), (.24, -2.20, .74), (.20, -1.86, .72)], .10), R * .85)
    for x in (-.18, .18):
        tube(T, [(x, -2.20, .56), (x, -2.20, .74)], R * .7, 6)
    plate(det["metal"], [(-.22, -2.16, .52), (.22, -2.16, .52), (.40, -1.35, .37), (-.40, -1.35, .37)], (0, 0, 1), .010)
    tube(T, bent([(-.44, 2.06, .50), (-.44, 2.24, .54), (.44, 2.24, .54), (.44, 2.06, .50)], .08), R)
    tube(T, bent([(-.46, 2.00, .84), (-.44, 2.24, .78), (.44, 2.24, .78), (.46, 2.00, .84)], .08), R * .85)
    # flat four with fan, coils, two upswept pipes, air filters under a small lid
    box(det["metal"], (0, 1.42, .56), (.40, .56, .34), 0, .92)
    for s in (-1, 1):
        for y in (1.26, 1.52):
            prof = []
            for k in range(8):
                prof += [(.17 + k * .034, .115), (.187 + k * .034, .115), (.187 + k * .034, .090), (.204 + k * .034, .090)]
            lathe(det["metal"], (0, y, .56), (s, 0, 0), prof + [(.445, .08), (.445, 0)], 0, 12)
        tube(det["titan"], bent([(s * .34, 1.40, .46), (s * .36, 1.86, .46), (s * .30, 2.10, .62), (s * .30, 2.32, .98)], .12), .040, 12)
        lathe(det["trim"], (s * .30, 2.322, .984), (0, .52, .85), [(0, .033), (.002, 0)], 0, 12)
        lathe(det["accent"], (s * .20, 1.62, .84), (0, 0, 1), [(0, 0), (0, .085), (.13, .078), (.14, .055), (.14, 0)], 0, 14)
        tube(det["trim"], bent([(s * .20, 1.62, .84), (s * .24, 1.55, .74), (s * .22, 1.42, .70)], .05), .030, 8)
    lathe(det["trim"], (0, 1.70, .68), (0, 1, 0), [(0, 0), (0, .20), (.09, .20), (.10, .16)], 0, 20)
    for k in range(9):
        a = 2 * PI * k / 9
        bar(det["metal"], (0, 1.795, .68), (.155 * math.cos(a), 1.795, .68 + .155 * math.sin(a)), .035, .008)
    lathe(det["chrome"], (0, 1.80, .50), (0, 1, 0), [(0, .075), (.03, .075), (.03, .02), (.04, 0)], 0, 16)
    lathe(det["trim"], (-.02, .98, .62), (1, 0, 0), [(-.36, 0), (-.36, .14), (-.33, .16), (.33, .16), (.36, .14), (.36, 0)], 0, 16)  # tank
    plate(det["paint"], [(-.44, .98, 1.24), (.44, .98, 1.24), (.46, 1.96, .935), (-.46, 1.96, .935)], (0, .30, .95), .014)  # lid
    for k in range(5):
        bar(det["trim"], (-.30, 1.24 + .10 * k, 1.171 - .031 * k), (.30, 1.24 + .10 * k, 1.171 - .031 * k), .030, .012)
    for s in (-1, 1):  # tail lamps, plate, whip
        lathe(det["trim"], (s * .40, 2.05, .83), (0, 1, 0), [(-.05, 0), (-.04, .055), (.0, .062)], 0, 14)
        lathe(det["tail"], (s * .40, 2.05, .83), (0, 1, 0), [(0, .058), (.014, .050), (.018, 0)], 0, 14)
    box(det["trim"], (0, 2.262, .66), (.33, .010, .10))
    box(det["plate"], (0, 2.268, .66), (.31, .010, .08))
    lettering(det["trim"], "SBD 07", .066, lambda a, b: (-a, 2.2745, .66 + b))
    pole, flag = bmesh.new(), bmesh.new()
    tube(pole, [(.46, 1.98, .84), (.47, 2.04, 1.5), (.48, 2.16, 2.12)], .007, 5)
    loft(flag, [[(.478 + dx, y, 1.96 + .16 * q + (y - 2.14) * .1) for dx, q in ((-.003, 0), (-.003, 1), (.003, 1), (.003, 0))] for y in (2.13, 2.25, 2.40)])
    part("Whip", (.46, 1.98, .84), M, steel=pole, accent=flag)
    steering(Vector((-.36, -.235, .735)) + seat, wheel, M)

    W = {"Wheel_FL": (-1, fy, fr, .24, .82), "Wheel_FR": (1, fy, fr, .24, .82), "Wheel_RL": (-1, ry, rr, .33, .80), "Wheel_RR": (1, ry, rr, .33, .80)}
    for key, (s, y, r, w, x) in W.items():
        tyre(key, s, s * x, y, r, w, M, "ring")
    calipers(M, [(s, s * x, y, r) for s, y, r, w, x in W.values()])
    close("bagola", det, M, long=(4.4, 5.0), high=2.2)


if __name__ == "__main__":
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    for name, make in (("sehra", sehra), ("bagola", bagola)):
        if name in args or not {"sehra", "bagola"} & set(args):
            make()
            if "preview" in args:
                pictures(name, args[args.index("preview") + 1], .66)
