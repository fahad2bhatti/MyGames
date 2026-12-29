# Shapes of the traffic, in metres: f forward from the middle, z up from the road, x out from the centre line.
# Read by traffic_cars.py (the body, in Blender) and by traffic_art.py (the texture, with Pillow), so that both agree.
import numpy as np


def curve(points):  # through all the points without overshooting between them (monotone cubic); (f, value) from front to back
    p = np.array(sorted(points), float)
    x, y = p[:, 0], p[:, 1]
    h, d = np.diff(x), np.diff(y) / np.diff(x)
    m = np.zeros(len(x))
    m[0], m[-1] = d[0], d[-1]
    for i in range(1, len(x) - 1):
        if d[i - 1] * d[i] > 0:
            a, b = 2 * h[i] + h[i - 1], h[i] + 2 * h[i - 1]
            m[i] = (a + b) / (a / d[i - 1] + b / d[i])

    def at(q):
        q = min(max(q, x[0]), x[-1])
        i = min(max(int(np.searchsorted(x, q)) - 1, 0), len(h) - 1)
        t = (q - x[i]) / h[i]
        return float((1 + 2 * t) * (1 - t) ** 2 * y[i] + t * (1 - t) ** 2 * h[i] * m[i] + t * t * (3 - 2 * t) * y[i + 1] + t * t * (t - 1) * h[i] * m[i + 1])
    return at


# size: length, width, height. axles: front, back; wheel: radius, width, arch radius.
# wide: half width along the car; sill, waist (the widest line), belt (its shoulder), top (bonnet, boot): heights.
# tuck: share of the width at the shoulder. roof: height of the glass and the roof along the middle, from the foot of the
# windscreen to the foot of the rear one. cabin: half width at the belt, and how much of it is lost per metre of height.
# bow: how far the corners stay behind the middle: nose, tail, windscreen, rear window.
CARS = {
    "car": dict(
        size=(3.845, 1.60, 1.39), axles=(1.165, -1.20), wheel=(.280, .165, .335),
        wide=[(1.92, .60), (1.89, .68), (1.78, .745), (1.5, .785), (1.0, .80), (-1.0, .80), (-1.6, .775), (-1.82, .73), (-1.90, .68), (-1.92, .62)],
        sill=[(1.92, .27), (1.86, .20), (1.6, .19), (0, .20), (-1.6, .21), (-1.88, .25), (-1.92, .32)],
        waist=[(1.92, .44), (1.7, .56), (1.0, .64), (-1.0, .67), (-1.92, .62)],
        belt=[(1.92, .60), (1.88, .645), (1.74, .70), (1.5, .745), (1.0, .815), (.6, .865), (-1.0, .895), (-1.75, .905), (-1.90, .88), (-1.92, .80)],
        top=[(1.92, .64), (1.88, .685), (1.74, .742), (1.5, .795), (1.1, .87), (.75, .925), (0, .93), (-1.75, .93), (-1.90, .90), (-1.92, .82)],
        tuck=[(1.92, .94), (1.5, .90), (.8, .925), (-1.7, .93), (-1.92, .93)],
        roof=[(.90, .87), (.80, .945), (.10, 1.31), (-.05, 1.352), (-.45, 1.388), (-1.0, 1.385), (-1.40, 1.352), (-1.52, 1.31), (-1.84, .93), (-1.87, .87)],
        cabin=(.735, .36), bow=(.13, .07, .16, .06)),
    "sedan": dict(  # sheet 02: a saloon with a wide smile
        size=(4.62, 1.775, 1.475), axles=(1.365, -1.335), wheel=(.315, .195, .368),
        wide=[(2.31, .68), (2.27, .765), (2.12, .835), (1.8, .872), (1.2, .8875), (-1.1, .8875), (-1.8, .865), (-2.12, .82), (-2.26, .74), (-2.31, .66)],
        sill=[(2.31, .25), (2.24, .19), (1.9, .18), (0, .19), (-1.9, .22), (-2.26, .27), (-2.31, .35)],
        waist=[(2.31, .46), (2.0, .60), (1.2, .70), (-1.2, .74), (-2.31, .72)],
        belt=[(2.31, .63), (2.26, .685), (2.10, .755), (1.8, .825), (1.36, .90), (.9, .945), (-.6, .975), (-1.6, 1.02), (-2.22, 1.03), (-2.31, .97)],
        top=[(2.31, .665), (2.26, .725), (2.10, .80), (1.8, .872), (1.36, .945), (1.05, .99), (0, 1.0), (-1.6, 1.06), (-2.20, 1.075), (-2.31, 1.0)],
        tuck=[(2.31, .95), (1.8, .90), (1.1, .915), (-1.5, .91), (-2.31, .94)],
        roof=[(1.20, .93), (1.10, 1.0), (.62, 1.24), (.22, 1.405), (0, 1.45), (-.35, 1.475), (-.85, 1.455), (-1.15, 1.40), (-1.50, 1.24), (-1.88, 1.05), (-1.93, .99)],
        cabin=(.795, .36), bow=(.20, .10, .18, .12)),
    "fastback": dict(  # sheet 03: low, the roof runs down to the tail
        size=(4.649, 1.80, 1.416), axles=(1.425, -1.275), wheel=(.325, .215, .378),
        wide=[(2.32, .70), (2.28, .785), (2.12, .85), (1.8, .885), (1.3, .90), (-1.1, .90), (-1.8, .88), (-2.12, .84), (-2.27, .77), (-2.325, .70)],
        sill=[(2.32, .23), (2.25, .17), (1.9, .17), (0, .18), (-1.9, .22), (-2.26, .28), (-2.325, .36)],
        waist=[(2.32, .44), (2.0, .60), (1.3, .715), (-1.2, .74), (-2.325, .72)],
        belt=[(2.32, .63), (2.27, .68), (2.10, .74), (1.8, .80), (1.42, .865), (.9, .90), (-.6, .93), (-1.6, .985), (-2.20, 1.0), (-2.325, .93)],
        top=[(2.32, .66), (2.27, .715), (2.10, .78), (1.8, .842), (1.42, .905), (1.05, .955), (0, .965), (-1.6, 1.02), (-2.22, 1.045), (-2.325, .97)],
        tuck=[(2.32, .95), (1.8, .89), (1.1, .90), (-1.5, .90), (-2.325, .94)],
        roof=[(1.22, .89), (1.12, .965), (.60, 1.205), (.20, 1.36), (-.05, 1.402), (-.35, 1.416), (-.80, 1.395), (-1.20, 1.32), (-1.60, 1.18), (-2.02, 1.02), (-2.08, .95)],
        cabin=(.795, .40), bow=(.22, .11, .20, .12)),
    "saloon": dict(  # sheet 04: a short high saloon
        size=(4.442, 1.694, 1.477), axles=(1.355, -1.195), wheel=(.295, .180, .348),
        wide=[(2.22, .64), (2.18, .725), (2.05, .795), (1.75, .832), (1.2, .847), (-1.0, .847), (-1.7, .825), (-2.05, .785), (-2.18, .71), (-2.22, .64)],
        sill=[(2.22, .25), (2.16, .19), (1.8, .18), (0, .19), (-1.8, .22), (-2.17, .27), (-2.22, .35)],
        waist=[(2.22, .46), (1.9, .60), (1.2, .68), (-1.1, .73), (-2.22, .74)],
        belt=[(2.22, .67), (2.17, .73), (2.02, .80), (1.75, .86), (1.36, .915), (.9, .945), (-.6, .985), (-1.4, 1.04), (-2.12, 1.055), (-2.22, .98)],
        top=[(2.22, .70), (2.17, .77), (2.02, .845), (1.75, .91), (1.36, .97), (1.15, 1.0), (0, 1.01), (-1.4, 1.09), (-2.08, 1.115), (-2.22, 1.02)],
        tuck=[(2.22, .95), (1.75, .90), (1.1, .915), (-1.4, .91), (-2.22, .94)],
        roof=[(1.30, .94), (1.20, 1.01), (.70, 1.25), (.28, 1.415), (.05, 1.458), (-.30, 1.477), (-.80, 1.455), (-1.10, 1.40), (-1.42, 1.24), (-1.72, 1.085), (-1.77, 1.02)],
        cabin=(.755, .36), bow=(.19, .09, .19, .11)),
    "hybrid": dict(  # sheet 05: one line from the nose over the roof to a high tail
        size=(4.54, 1.76, 1.47), axles=(1.375, -1.325), wheel=(.310, .195, .362),
        wide=[(2.27, .66), (2.23, .75), (2.08, .825), (1.75, .865), (1.2, .88), (-1.1, .88), (-1.75, .85), (-2.05, .81), (-2.20, .75), (-2.27, .68)],
        sill=[(2.27, .25), (2.20, .18), (1.8, .17), (0, .18), (-1.8, .22), (-2.2, .27), (-2.27, .35)],
        waist=[(2.27, .46), (1.95, .60), (1.2, .70), (-1.2, .74), (-2.27, .74)],
        belt=[(2.27, .64), (2.22, .70), (2.05, .775), (1.75, .85), (1.37, .92), (1.0, .955), (-.4, .985), (-1.4, 1.03), (-2.18, 1.05), (-2.27, 1.0)],
        top=[(2.27, .67), (2.22, .745), (2.05, .83), (1.75, .91), (1.40, .985), (1.2, 1.01), (0, 1.02), (-1.4, 1.07), (-2.18, 1.09), (-2.27, 1.03)],
        tuck=[(2.27, .95), (1.75, .90), (1.1, .915), (-1.5, .90), (-2.27, .93)],
        roof=[(1.48, .95), (1.38, 1.02), (.80, 1.27), (.35, 1.425), (.10, 1.46), (-.15, 1.47), (-.70, 1.435), (-1.20, 1.345), (-1.65, 1.245), (-2.02, 1.155), (-2.12, 1.09), (-2.16, 1.03)],
        cabin=(.785, .38), bow=(.20, .10, .20, .08), front_h=.95, rear_h=1.2),
    "pickup": dict(  # sheet 06: a black double cab on big tyres; bed: its front, back and floor
        size=(5.325, 1.855, 1.815), axles=(1.64, -1.445), wheel=(.385, .265, .462), bed=(-.93, -2.53, .87),
        wide=[(2.62, .72), (2.57, .80), (2.40, .865), (2.0, .895), (-2.40, .895), (-2.56, .87), (-2.60, .84)],
        sill=[(2.62, .62), (2.52, .52), (2.2, .47), (0, .47), (-2.2, .52), (-2.60, .58)],
        waist=[(2.62, .82), (2.2, .92), (-2.60, .95)],
        belt=[(2.62, 1.03), (2.55, 1.07), (2.3, 1.11), (1.6, 1.16), (.9, 1.18), (-.9, 1.19), (-2.60, 1.20)],
        top=[(2.62, 1.07), (2.55, 1.13), (2.3, 1.18), (1.6, 1.235), (1.0, 1.255), (-.9, 1.25), (-2.60, 1.22)],
        tuck=[(2.62, .96), (1.6, .93), (-2.60, .965)],
        roof=[(1.16, 1.17), (1.08, 1.25), (.70, 1.50), (.36, 1.70), (.18, 1.755), (-.15, 1.785), (-.60, 1.775), (-.74, 1.74), (-.82, 1.60), (-.90, 1.25), (-.92, 1.17)],
        cabin=(.805, .30), bow=(.16, .04, .16, .03), front_h=1.25, rear_h=1.80, paint=(.10, .10, .11)),
    "van": dict(  # sheet 08: the high little box that carries everybody; steep: from this slope on glass is drawn from in front
        size=(3.295, 1.395, 1.675), axles=(.975, -.885), wheel=(.265, .155, .318), steep=.55,
        wide=[(1.645, .58), (1.61, .645), (1.50, .682), (1.2, .6975), (-1.35, .6975), (-1.58, .68), (-1.635, .64), (-1.65, .60)],
        sill=[(1.645, .33), (1.60, .27), (1.4, .26), (-1.5, .27), (-1.65, .33)],
        waist=[(1.645, .55), (1.2, .62), (-1.65, .64)],
        belt=[(1.645, .80), (1.61, .86), (1.50, .93), (1.2, .955), (-1.5, .965), (-1.65, .93)],
        top=[(1.645, .83), (1.61, .90), (1.50, .97), (1.2, .985), (-1.5, .99), (-1.65, .95)],
        tuck=[(1.645, .97), (1.2, .97), (-1.65, .97)],
        roof=[(1.54, .92), (1.49, .985), (1.32, 1.20), (1.14, 1.42), (1.02, 1.525), (.82, 1.60), (.40, 1.655), (-.3, 1.675), (-1.15, 1.665), (-1.42, 1.62), (-1.53, 1.53), (-1.60, 1.25), (-1.635, .985), (-1.645, .92)],
        cabin=(.672, .125), bow=(.07, .03, .07, .03), front_h=1.62, rear_h=1.62, tiles=dict(head=(130, 90), tail=(60, 120))),
    "truck": dict(  # sheet 07: this is the nose and the cab only; the crown and the box are built in traffic_cars.py
        size=(6.85, 2.35, 3.45), axles=(2.30, -9.0), wheel=(.475, .24, .60), pixels=2048, rear_axle=-1.95, limit=dict(Full=9500, Far=1500),
        wide=[(3.24, .84), (3.19, .95), (3.02, 1.04), (2.6, 1.08), (1.8, 1.07), (1.5, 1.03), (.50, 1.03)],
        sill=[(3.24, .80), (3.12, .72), (.50, .70)],
        waist=[(3.24, .98), (2.8, 1.13), (1.7, 1.18), (.50, 1.18)],
        belt=[(3.24, 1.16), (3.17, 1.25), (2.9, 1.33), (2.3, 1.38), (1.85, 1.46), (1.6, 1.58), (.50, 1.62)],
        top=[(3.24, 1.40), (3.18, 1.50), (2.95, 1.575), (2.3, 1.63), (1.7, 1.67), (.50, 1.67)],
        tuck=[(3.24, .92), (2.6, .84), (1.9, .90), (1.5, .97), (.50, .98)],
        roof=[(1.80, 1.56), (1.72, 1.66), (1.58, 1.92), (1.44, 2.14), (1.34, 2.22), (1.0, 2.27), (.60, 2.26), (.50, 2.22)],
        cabin=(1.0, .13), bow=(.10, 0, .10, 0), front_h=3.45, rear_h=3.2, steep=.55,
        tiles=dict(wheel=(210, 210), plate=(130, 48), head=(110, 110), tail=(110, 60))),
    "loader": dict(  # sheet 09: the front half of a motorcycle and a tipping bed; all of it built in traffic_cars.py
        size=(3.15, 1.32, 1.65), axles=(1.16, -.80), wheel=(.27, .15, .32), limit=dict(Full=7500, Far=1300),
        wide=[(1.575, .66), (-1.575, .66)], sill=[(1.575, .5), (-1.575, .5)], waist=[(1.575, .7), (-1.575, .7)], belt=[(1.575, .9), (-1.575, .9)],
        top=[(1.575, .9), (-1.575, .9)], tuck=[(1.575, 1), (-1.575, 1)], roof=[(1, 1), (-1, 1)], cabin=(.6, 0), bow=(0, 0, 0, 0), front_h=1.0, rear_h=1.0, paint=(.10, .42, .16),
        tiles=dict(spoked=(180, 180), wheel=(150, 150), head=(100, 100), tank=(180, 110), tail=(60, 60))),
}


class Shape:
    def __init__(self, name):
        s = CARS[name]
        self.name, self.spec = name, s
        self.length, self.width, self.height = s["size"]
        for k in ("wide", "sill", "waist", "belt", "top", "tuck", "roof"):
            setattr(self, k, curve(s[k]))
        self.front, self.back = s["wide"][0][0], s["wide"][-1][0]
        self.screen, self.rear = s["roof"][0][0], s["roof"][-1][0]

    def arch(self, f):  # height of the wheel arch over f, or 0
        r = self.spec["wheel"][2]
        for a in self.spec["axles"]:
            if abs(f - a) < r:
                return self.spec["wheel"][0] + (r * r - (f - a) ** 2) ** .5
        return 0.0

    def side(self, z, f):  # half width of the cabin at height z
        w, lean = self.spec["cabin"]
        h = max(z - self.belt(f), 0.0)
        return w * min(1.0, self.wide(f) / self.width * 2.04) - lean * h * (.8 + .45 * h)

    def section(self, f):  # half a cross-section of the lower body, from the floor to the middle of the top
        w, sill = self.wide(f), self.sill(f)
        foot = max(sill, self.arch(f))
        waist = max(self.waist(f), foot + .03)
        belt, top, x = max(self.belt(f), waist + .02), self.top(f), w * self.tuck(f)
        inn = max(w - .32, .1)
        low = [(inn, sill), (inn, foot), (w * .955, foot), (w * .99, foot + (waist - foot) * .45), (w, waist), (x, belt)]
        bed = self.spec.get("bed")
        if bed and bed[1] <= f <= bed[0]:
            return low + [(x - .065, belt), (x - .075, bed[2]), (0, bed[2])]
        return low + [
                (x * .90, belt + (top - belt) * .45), (x * .55, belt + (top - belt) * .88), (0, top)]

    def hood(self, f):  # half a cross-section of the cabin, from the belt to the middle of the roof
        z, b = self.roof(f), self.belt(f) - .04
        edge = max(z - .075, b)
        x = self.side(edge, f)
        return [(self.side(b, f), b), (self.side((b + edge) / 2, f), (b + edge) / 2), (x, edge), (x - .022, max(z - .042, b)), (x * .82, z - .014), (x * .45, z - .002), (0, z)]

    def bend(self, x, f, cabin=False):  # the corners stay behind the middle
        a, b, c, d = self.spec["bow"]
        if cabin:
            u = min(max((f - .0) / max(self.screen, .1), 0), 1) ** 1.5 * c * (x / .7) ** 2
            v = min(max((f + .9) / (self.rear + .9), 0), 1) ** 2 * d * (x / .7) ** 2
        else:
            fa, fb = self.spec["axles"]
            u = min(max((f - fa) / (self.front - fa), 0), 1) ** 2 * a * (abs(x) / self.width * 2) ** 2.4
            v = min(max((fb - f) / (fb - self.back), 0), 1) ** 2 * b * (abs(x) / self.width * 2) ** 2.4
        return f - u + v


class Layout:  # where the pictures of a vehicle lie on its texture, in pixels; the same scale for all four views
    SIZE = 1024
    INKS = dict(paint=(236, 236, 236, 0), black=(20, 20, 22, 255), rubber=(26, 26, 27, 255), chrome=(205, 208, 212, 128), glass=(20, 26, 32, 128),
                grey=(96, 98, 102, 255), red=(150, 12, 14, 128), lamp=(235, 236, 228, 128), orange=(226, 110, 18, 128), skin=(150, 104, 74, 255),
                cloth=(206, 202, 190, 255), wood=(122, 74, 38, 255), green=(24, 92, 48, 255), canvas=(206, 194, 168, 255))

    def __init__(self, s, front_h, rear_h, tiles, side_h=None):  # tiles: name -> (width, height) in pixels
        self.s, self.box, self.tiles = s, {}, {}
        self.SIZE = s.spec.get("pixels", self.SIZE)
        long, wide, high = s.length + .04, s.width + .04, (side_h or s.height) + .02
        self.high = dict(side=high, top=wide, front=front_h, rear=rear_h)
        self.k = min(self.SIZE / long, (self.SIZE - 36) / (high + wide + max(front_h, rear_h)))
        k, y, free = self.k, 0, []
        for name, w, h in (("side", long, high), ("top", long, wide)):
            self.box[name] = (0, y, w * k, h * k)
            free.append((int(w * k) + 5, y, self.SIZE, y + int(h * k) + 5))
            y += int(h * k) + 5
        end = self.SIZE - 20
        self.box["front"] = (0, y, wide * k, front_h * k)
        self.box["rear"] = (int(wide * k) + 5, y, wide * k, rear_h * k)
        across = int(wide * k) + 5
        free += [(2 * across, y, self.SIZE, end), (0, y + int(front_h * k) + 5, across, end), (across, y + int(rear_h * k) + 5, 2 * across, end)]
        free[0] = free[0][:3] + (free[1][3],)  # the strip beside both long views
        del free[1]
        for shrink in (1, .92, .85, .78, .7, .62, .55):  # the pictures of the small parts go where there is room
            if self.pack({n: (int(w * shrink), int(h * shrink)) for n, (w, h) in tiles.items()}, list(free)):
                break
        else:
            raise AssertionError(s.name + ": no room for the small parts")

    def pack(self, tiles, free):
        for name, (w, h) in sorted(tiles.items(), key=lambda t: -t[1][1]):
            fits = [r for r in free if r[2] - r[0] >= w and r[3] - r[1] >= h]
            if not fits:
                return False
            r = min(fits, key=lambda r: (r[2] - r[0]) * (r[3] - r[1]))
            free.remove(r)
            self.tiles[name] = (r[0], r[1], w, h)
            free += [(r[0] + w + 4, r[1], r[2], r[1] + h + 4), (r[0], r[1] + h + 4, r[2], r[3])]
        return True

    def view(self, name, a, b):  # pixel of a place on the vehicle: side (f, z), top (f, x), front and rear (x, z)
        x, y, w, h = self.box[name]
        if name == "side":
            return x + (self.s.front + .02 - a) * self.k, y + (self.high["side"] - b) * self.k
        if name == "top":
            return x + (self.s.front + .02 - a) * self.k, y + h / 2 - b * self.k
        return x + w / 2 + (a if name == "front" else -a) * self.k, y + (self.high[name] - b) * self.k

    def tile(self, name, u, v):  # u to the right, v up, 0 to 1
        x, y, w, h = self.tiles[name]
        return x + .5 + u * (w - 1), y + .5 + (1 - v) * (h - 1)

    def ink(self, name):  # the middle of a patch of plain colour, along the lower edge
        return 10 + 20 * list(self.INKS).index(name), self.SIZE - 9


TILES = dict(wheel=(150, 150), head=(180, 90), tail=(90, 110), plate=(132, 48), grille=(200, 64), badge=(120, 30))


def layout(name):
    s = Shape(name)
    c = s.spec
    return Layout(s, c.get("front_h", 1.0), c.get("rear_h", 1.42), {**TILES, **c.get("tiles", {})})
