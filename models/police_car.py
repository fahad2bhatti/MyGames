# The police's cars. No real maker's shape, name or badge.
#   police          FALCON INTERCEPTOR: a low four-door fastback in black and white, its own shape
#   police_suv      the body of SARDAR V8 in the same paint
#   police_sheriff  the body of TOOFAN, white and gold with a star
#   env -u XDG_RUNTIME_DIR blender -b --factory-startup -P models/police_car.py [-- police|police_suv|police_sheriff] [preview <folder>]
# Writes assets/<name>.glb with the tools of luxury_cars.py (axes and node names as there). scripts/police.gd drives them; the
# lamps on the roof are made there too, because they flash.
import math
import os
import sys
from mathutils import Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import luxury_cars as L  # noqa: E402
from luxury_cars import B, H, U, X, side  # noqa: E402
from hypercars import BACK, PI, TOP, bar, box, frame, lettering, loft  # noqa: E402

DOORS = (-.86, 1.00)  # y: the white part of the flanks
POLICE = dict(paint=(.010, .011, .014), second=(.80, .81, .83), rim_color=(.03, .031, .035), caliper=(.02, .10, .55), rim="twin5", two_tone=True, haunch=(.050, .034), fin=1.30,
              body=[(-2.42, .72, .16, .82, .24, .82, .47, .76, .59, .46, .63, .64), (-2.20, .87, .14, .95, .25, .95, .50, .87, .69, .56, .72, .73),
                    (-1.80, .90, .14, .98, .27, .99, .54, .91, .81, .60, .80, .83), (-1.47, .90, .14, 1.00, .29, 1.01, .59, .92, .86, .62, .84, .87),
                    (-1.00, .90, .14, .97, .29, .98, .63, .90, .89, .62, .90, .93), (0.0, .90, .14, .95, .29, .97, .67, .89, .92, .65, .94, .95),
                    (1.45, .90, .15, 1.02, .33, 1.03, .72, .92, .98, .65, .99, 1.00), (2.05, .87, .21, .98, .39, .99, .74, .89, .99, .62, 1.00, 1.01),
                    (2.38, .77, .32, .88, .46, .89, .70, .82, .90, .55, .93, .94)],
              cabin=[(-1.02, .72, .82, .70, .86, .60, .90, .92), (-.62, .80, .88, .76, .99, .62, 1.09, 1.11), (-.10, .82, .90, .76, 1.11, .61, 1.29, 1.32),
                     (.40, .83, .90, .75, 1.14, .60, 1.33, 1.36), (.95, .82, .91, .73, 1.12, .57, 1.28, 1.31), (1.45, .78, .92, .69, 1.05, .52, 1.16, 1.18), (2.02, .68, .94, .60, .98, .46, 1.01, 1.02)],
              chaikin=(1, .20), sweep=(.32, 2.2, .12), wheels=(-1.47, .37, .29, 1.44, .375, .32, 1.03), room=(-.70, 1.40, .36, .97), back_seat=.86,
              windows=[([(-.56, 1.01), (.24, 1.03)], [(-.20, 1.20), (.24, 1.26)]), ([(.37, 1.03), (1.02, 1.05)], [(.37, 1.26), (.98, 1.23)])],
              screen=([(-.63, 1.00), (0, 1.00), (.63, 1.00)], [(-.51, 1.25), (0, 1.29), (.51, 1.25)]), rear=([(-.52, 1.06), (.52, 1.06)], [(-.44, 1.23), (.44, 1.23)]))


def whiten(c, y0, y1, z0):  # the flanks between y0 and y1: the shell's own rings and ridges are the edges of the white
    for p in c.body.data.polygons:
        if y0 < p.center.y < y1 and abs(p.normal.x) > .55 and p.center.z > z0 and p.material_index == 0:
            p.material_index = 2


def on_doors(c, text, size, y, z, key="trim", wide=1.15):
    for s in (-1, 1):
        lettering(c.det[key], text, size, lambda a, b: c.sk.on((s * 2, y + s * a * wide, z + b), (-s, 0, 0), .010), fine=4, fat=.035)


def push_bar(c, y, z0, z1, back):  # a loop of tube with two uprights, on struts
    trim, h = c.det["trim"], z1 - z0
    ring = [(-.40, 0), (.40, 0), (.46, .18), (.42, .86), (.34, 1), (-.34, 1), (-.42, .86), (-.46, .18)]
    frame(trim, [Vector((x, y + abs(x) * .08, z0 + h * k)) for x, k in ring], .024)
    for x in (-.17, .17):
        bar(trim, (x, y, z0), (x, y, z1), .034, .034)
        for k in (.18, .77):
            bar(trim, (x, y, z0 + h * k), (x, back, z0 + h * k), .04, .04)


def lamp_bar(c, y, lift=.045):  # what carries the lamps on the roof
    top = c.on((0, y, 3), TOP).z
    box(c.det["trim"], (0, y, top + lift), (1.12, .26, .030))
    for x in (-.44, .44):
        z = c.on((x, y, 3), TOP).z
        box(c.det["trim"], (x, y, (z + top + lift) / 2 - .005), (.06, .20, top + lift - z + .03))
    print("LAMPS %s y=%.3f z=%.3f" % (c.name, y, top + lift + .06))


def borrowed(c, detail, text):  # another car's details, without its name and number
    plates = c.plates
    c.plates = lambda a, b, _: plates(a, b, text)
    c.badge = lambda *_: None
    detail(c)


def suv(c):
    borrowed(c, L.sardar, "JR 016")
    whiten(c, -.86, .98, .50)
    on_doors(c, "POLICE", .30, .05, .84)
    lettering(c.det["letters"], "POLICE", .22, lambda x, z: c.sk.on((x * 1.1, -1.62 + z, 3), TOP, .016), fine=4, fat=.035)
    lettering(c.det["letters"], "POLICE", .11, lambda x, z: c.on((-x * 1.2, 3, .92 + z), BACK, .012), fine=4)
    push_bar(c, -2.60, .46, 1.06, -2.30)
    lamp_bar(c, -.10, .10)


def sheriff(c):
    borrowed(c, L.toofan, "JR 017")
    gold = c.det["second"]
    for s in (-1, 1):
        d = (-s, 0, 0)
        for z, w in ((.50, .050), (.44, .018)):
            c.lines("second", X(s, [(-.95, z), (0, z), (.96, z)]), d, w, .009)
        star = [c.sk.on((s * 2, -.42 + s * q * math.sin(PI * k / 5), .71 + q * math.cos(PI * k / 5)), d, .012) for k in range(10) for q in ((.135, .056)[k % 2],)]
        mid = gold.verts.new(c.sk.on((s * 2, -.42, .71), d, .016))
        vs = [gold.verts.new(p) for p in star]
        for a, b in zip(vs, vs[1:] + vs[:1]):
            gold.faces.new((mid, a, b) if s < 0 else (mid, b, a))
    on_doors(c, "SHERIFF", .20, .32, .70)
    lettering(c.det["trim"], "SHERIFF", .17, lambda x, z: c.sk.on((x * 1.1, -1.75 + z, 3), TOP, .014), fine=4, fat=.035)
    lettering(c.det["trim"], "SHERIFF", .08, lambda x, z: c.on((-x * 1.3, 3, .715 + z), BACK, .012), fine=4)
    push_bar(c, -2.56, .22, .68, -2.28)
    lamp_bar(c, .20)


def interceptor(c):
    det = c.det
    c.mouth([(-.50, .24), (.50, .24), (.44, .42), (-.44, .42)], -2.20, "mesh", 3, "trim", "trim", .007)
    for s in (-1, 1):
        c.mouth(side([(.60, .23), (.80, .26), (.80, .46), (.66, .42)], s), -2.0, "h", 3, "trim", "trim")
    c.skin()
    c.lamp([(.34, .515), (.78, .53)], [(.32, .565), (.81, .615)], [[(.35, .557), (.60, .575), (.79, .603)]], [(.52, .545, .022), (.64, .555, .026)])
    c.tail_lamp([(-.80, .80), (-.40, .79), (.40, .79), (.80, .80)], [(-.80, .85), (-.40, .845), (.40, .845), (.80, .85)], mirror=False)  # one bar from side to side
    c.splitter("carbon", .13, [(0, -2.50), (.55, -2.42), (.86, -2.06), (.88, -1.94)])
    c.splitter("carbon", .27, [(0, 2.42), (.64, 2.36), (.76, 1.95)])
    c.plates(.33, .58, "JR 015")
    whiten(c, *DOORS, .28)
    on_doors(c, "POLICE", .27, .08, .62)
    for s in (-1, 1):
        d = (-s, 0, 0)
        for line in ([(-.80, .91), (-.88, .56), (-.76, .24), (.29, .24), (.30, .96)], [(.29, .24), (.98, .24), (1.05, .56), (1.30, .78), (1.32, .98)]):
            c.lines("trim", X(s, line), d, steps=46)
        c.lines("carbon", X(s, [(-.98, .18), (0, .18), (.96, .19)]), d, .08, .004, .004)
        for k in range(3):  # gills behind the front wheel
            c.lines("chrome", X(s, [(-1.00 + k * .05, .52), (-.96 + k * .05, .70)]), d, .016, .006, .005, 8)
        c.lines("paint", U([(s * .24, -2.28), (s * .32, -1.6), (s * .50, -1.0)]), TOP, .04, .0, .010)  # ridges of the bonnet
        for k in range(3):  # and its vents
            c.lines("trim", U([(s * .34, -1.52 + k * .07), (s * .50, -1.46 + k * .07)]), TOP, .028, .004, .0, 6)
        c.lines("trim", U([(s * .62, -1.0), (s * .60, -1.8), (s * .48, -2.24)]), TOP)
    c.handles([(-.02, .80), (.80, .82)], key="chrome")
    c.mirrors(-.70, .96)
    lettering(det["letters"], "POLICE", .20, lambda x, z: c.sk.on((x * 1.1, -1.86 + z, 3), TOP, .008), fine=4, fat=.035)  # read from in front
    lettering(det["letters"], "POLICE", .085, lambda x, z: c.on((-x * 1.3, 3, .70 + z), BACK, .010))
    lettering(det["trim"], "15", .42, lambda x, z: c.on((-x, .92 - z, 3), TOP, .008), fine=4, fat=.035)  # the number to call, on the roof
    push_bar(c, -2.56, .22, .66, -2.30)
    # wing on two feet
    z = c.on((0, 2.15, 3), TOP).z
    loft(det["wingc"], [[(x, 2.25 - .06 * (x / .8) ** 2 + dy, z + .16 + dz) for dy, dz in ((-.13, -.006), (.02, .012), (.12, .050), (.12, .036), (.02, -.010), (-.12, -.020))] for x in (-.80, -.4, 0, .4, .80)])
    for x in (-.52, .52):
        bar(det["trim"], (x, 2.16, z - .04), (x, 2.24, z + .155), .10, .016)
    lamp_bar(c, .18)
    for x in (.46, .62):
        c.exhaust(x, .40, .056, 20)


WHITE, BLACK = (.80, .81, .83), (.010, .011, .014)
CARS = dict(police=(POLICE, interceptor, 1.50), police_suv=(dict(L.SARDAR, paint=BLACK, second=WHITE, two_tone=True, rim_color=(.03, .031, .035), caliper=(.02, .10, .55)), suv, 2.15),
            police_sheriff=(dict(L.TOOFAN, paint=WHITE, second=(.62, .36, .04), rim_color=(.10, .10, .11), caliper=(.62, .36, .04)), sheriff, 1.56))

if __name__ == "__main__":
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    for name in [a for a in args if a in CARS] or CARS:
        C, detail, high = CARS[name]
        car = L.Car(name, C)
        detail(car)
        car.done(long=(4.6, 5.3), high=high)
        if "preview" in args:
            H.pictures(name, args[args.index("preview") + 1], .82 if high < 2 else .68, views=(0, 2))
