# The lanes of Islamabad for scripts/way_traffic.gd, called by make_islamabad.py: every street between two crossings as lanes that
# keep to the right, and at every crossing a way from each lane into each lane one may turn into. A lane that leads nowhere is left out.
# Lines are numpy arrays of [x, z] on the plan (z to the south).
import math
from collections import defaultdict
import numpy as np

PIECE = 75.0     # m: the longest lane without a joint; one speed for all of it
SHORT = 14.0     # m: what is left of a street between two crossings and shorter than this belongs to the crossing
ONE = 13.0       # m: closer junctions are one crossing
APART = 2.3      # m between two ways that do not disturb each other
GRIP = 3.0       # m/s^2 in a bend
AHEAD, LEFT, RIGHT = 1, 0, 2 # as in city_traffic.gd

def cross(a, b):
    return a[0] * b[1] - a[1] * b[0]

class Road:
    def __init__(self, p, y, tilt, lanes, fast, rank, nodes, narrow=False, open_=False):
        self.p, self.y, self.tilt = np.asarray(p, float), np.asarray(y, float), np.asarray(tilt, float)
        self.lanes = lanes      # [direction, m to the right of the middle (one number, or one for each point)], from the middle outwards
        self.fast, self.rank = fast, rank # rank: half the width of its asphalt
        self.narrow = narrow    # nothing for lorries and buses
        self.open = open_       # the traffic goes on past its end: scripts/way_traffic.gd says how
        self.s = np.r_[0, np.cumsum(np.hypot(*np.diff(self.p, axis=0).T))]
        t = np.gradient(self.p, axis=0)
        t /= np.hypot(*t.T)[:, None]
        self.right = np.c_[-t[:, 1], t[:, 0]] # of somebody who goes along it
        turn = np.unwrap(np.arctan2(t[:, 1], t[:, 0]))
        k = max(1, round(8.0 / (self.s[1] - self.s[0])))
        i = np.arange(len(self.p))
        a, b = np.clip(i - k, 0, len(i) - 1), np.clip(i + k, 0, len(i) - 1)
        self.bend = np.abs(turn[b] - turn[a]) / np.maximum(self.s[b] - self.s[a], 1.0)
        # nodes: [name, where about] of every place where another road may be met, in order -> [name, m along it]; a ring begins and ends at the same
        ring = len(nodes) > 2 and nodes[0][1] == nodes[-1][1]
        self.nodes = [(n, 0.0 if ring and k == 0 else self.s[-1] if ring and k == len(nodes) - 1 else self.find(q)) for k, (n, q) in enumerate(nodes)]

    def find(self, q): # m along it to the place next to q
        a, d = self.p[:-1], np.diff(self.p, axis=0)
        u = np.clip(((np.asarray(q) - a) * d).sum(1) / np.maximum((d * d).sum(1), 1e-9), 0, 1)
        i = int(np.hypot(*(a + d * u[:, None] - q).T).argmin())
        return self.s[i] + u[i] * (self.s[i + 1] - self.s[i])

    def heading(self, s):
        i = min(max(int(np.searchsorted(self.s, s)), 1), len(self.s) - 1)
        d = self.p[i] - self.p[i - 1]
        return d / np.hypot(*d)

def plain(q): # without the points that lie on the line between their neighbours; q: rows of [x, y, z, run]
    keep, a = [0], 0
    while a < len(q) - 1:
        b = a + 1
        while b + 1 < len(q):
            u = ((q[a + 1:b + 1, 3] - q[a, 3]) / (q[b + 1, 3] - q[a, 3]))[:, None]
            if np.abs(q[a] + (q[b + 1] - q[a]) * u - q[a + 1:b + 1]).max() > 0.05:
                break
            b += 1
        keep.append(b)
        a = b
    return q[keep]

def unfold(c): # the line of points c up to where it turns back on itself, and how long that is; 0: it does not
    seen, run = set(), 0.0
    for i, (a, b) in enumerate(zip(c, c[1:])):
        if frozenset((a, b)) in seen:
            return c[:i + 1], run
        seen.add(frozenset((a, b)))
        run += math.dist(a, b)
    return c, 0.0

def single(roads): # the map has some streets twice, or as part of a longer one
    out = []
    for r in sorted(roads, key=lambda r: -r.s[-1]):
        if not any(np.mean([np.hypot(*(o.p - q).T).min() < 3.5 for q in r.p]) > 0.7 for o in out):
            out.append(r)
    return out

def signals(into, no, pieces):
    """Crossings with traffic lights: where a wide street meets another one that is not tiny. One record per arm:
    crossing, its turn (0 along the widest street, 1 across it), x, y, z of the right and of the left end of its stop line, heading, lanes"""
    found = []
    for c, some in into.items():
        arms = defaultdict(list)
        for arm, l, k in some:
            if id(l) in no and l["next"]:
                arms[arm].append(l)
        if len(arms) < 3:
            continue
        rows = []
        for arm, ls in arms.items():
            q = ls[-1]["q"]
            d = q[-1, [0, 2]] - q[-2, [0, 2]]
            rows.append((pieces[arm][0], d / np.hypot(*d), ls))
        main = max(rows, key=lambda r: r[0].rank)
        turn = [int(abs(d.dot(main[1])) < 0.7) for _, d, _ in rows]
        across = [r.rank for (r, _, _), t in zip(rows, turn) if t]
        if len(rows) > 4 or main[0].rank < (3.2 if len(rows) == 4 else 4.0) or not across or max(across) < 3.2 or 0 not in turn: # more arms: slip roads of an interchange
            continue
        found.append((main[0].rank, rows, turn, np.mean([ls[-1]["q"][-1, [0, 2]] for _, _, ls in rows], 0)))
    data, count, spots = [], 0, []
    for rank, rows, turn, mid in sorted(found, key=lambda f: -f[0]):
        if rank < 4.0 and any(math.dist(mid, s) < 170.0 for s in spots): # not at every corner of the small streets
            continue
        spots.append(mid)
        for (r, d, ls), t in zip(rows, turn):
            x, z = ls[-1]["q"][-1, [0, 2]]
            s = r.find((x, z))
            i = int(np.abs(r.s - s).argmin())
            side = np.array((-d[1], d[0])) # its right
            along = 1.0 if side.dot(r.right[i]) > 0 else -1.0
            both = len({way for way, _ in r.lanes}) == 2
            ends = [(*(r.p[i] + side * o), r.y[i] - r.tilt[i] * o * along) for o in (r.rank, 0.0 if both else -r.rank)]
            data += [float(count), float(t), *(v for a, b, h in ends for v in (a, h, b)), d[0], d[1], float(len(ls))] + [float(no[id(l)]) for l in ls]
        count += 1
    print("traffic lights: %d crossings of %d" % (count, len(into)))
    return [float(v) for v in data]

def lay(roads):
    roads = single(roads)
    at = defaultdict(list) # name of a node -> [road, m along it]
    for i, r in enumerate(roads):
        for name, s in r.nodes:
            at[name].append((i, s))
    at = {n: v for n, v in at.items() if len(v) > 1}
    # crossings: nodes close to each other
    group = {n: n for n in at}
    def top(n):
        while group[n] != n:
            n = group[n]
        return n
    spot = {n: roads[v[0][0]].p[min(int(np.searchsorted(roads[v[0][0]].s, v[0][1])), len(roads[v[0][0]].p) - 1)] for n, v in at.items()}
    names = list(at)
    xy = np.array([spot[n] for n in names])
    for i, n in enumerate(names):
        for j in np.flatnonzero(np.hypot(*(xy - xy[i]).T) < ONE):
            group[top(names[j])] = top(n)
    # what each crossing takes of its streets
    cuts = defaultdict(list) # road -> [from, to, node]
    for n, v in at.items():
        for i, s in v:
            d, reach = roads[i].heading(s), 2.0
            for j, u in v:
                if j != i or abs(u - s) > 1.0:
                    sin = abs(cross(d, roads[j].heading(u)))
                    if sin > 0.35:
                        wide = max(abs(float(np.max(o))) for _, o in roads[j].lanes) + 1.6
                        reach = max(reach, min(wide / sin + 3.0, 16.0))
                    else:
                        reach = max(reach, 9.0 if len(v) > 2 else 2.0)
            if n == "exit": # an avenue spreads into a motorway
                reach = 22.0
            cuts[i].append([s - reach, s + reach, n])
    pieces = []
    for i, r in enumerate(roads):
        while True:
            some = []
            for a, b, n in sorted(cuts[i]):
                if some and a - some[-1][1] < (SHORT if top(some[-1][2]) != top(n) else 24.0):
                    group[top(n)] = top(some[-1][2])
                    some[-1][1] = max(some[-1][1], b)
                else:
                    some.append([a, b, n])
            before, cuts[i] = len(cuts[i]), some # now in order
            if len(some) == before:
                break
        end = r.s[-1]
        marks = [(-1.0, 0.0, None)] + [tuple(c) for c in cuts[i]] + [(end, end + 1.0, None)]
        for (_, a, n), (b, _, m) in zip(marks, marks[1:]):
            a, b = max(a, 0.0), min(b, end)
            if b - a > 6.0:
                pieces.append((r, a, b, n, m))

    lanes = [] # dicts
    into, out = defaultdict(list), defaultdict(list) # crossing -> [arm, lane number, its place from the middle, road]
    for arm, (r, a, b, n, m) in enumerate(pieces):
        cut = np.linspace(a, b, max(1, math.ceil((b - a) / PIECE)) + 1)
        before = {}
        for way in (1, -1):
            mine = [(k, o) for k, (d, o) in enumerate(r.lanes) if d == way]
            steps = list(zip(cut, cut[1:]))[::way]
            for no, (c, d) in enumerate(steps):
                s = np.unique(np.r_[c, r.s[(r.s > c + 0.5) & (r.s < d - 0.5)], d])[::way]
                fast = max(4.0, min(r.fast, math.sqrt(GRIP / max(np.interp(s, r.s, r.bend).max(), 1e-4))))
                row = []
                for k, o in mine:
                    off = np.interp(s, r.s, np.broadcast_to(o, r.s.shape)) * way
                    line = np.c_[[np.interp(s, r.s, r.p[:, x]) + np.interp(s, r.s, r.right[:, x]) * off for x in (0, 1)]].T
                    y = np.interp(s, r.s, r.y) - np.interp(s, r.s, r.tilt) * off # tilt: up to the left of the road
                    lane = dict(q=plain(np.c_[line[:, 0], y, line[:, 1], np.abs(s - s[0])]), fast=fast, joint=no < len(steps) - 1, narrow=r.narrow, turn=AHEAD, rank=r.rank,
                                came=None, next=[], beside=[], foes=[], yields=[], arm=arm, tail=False, head=False)
                    if k in before:
                        before[k]["next"].append(lane)
                    before[k] = lane
                    row.append(lane)
                    lanes.append(lane)
                for x, y_ in zip(row, row[1:]):
                    x["beside"].append(y_)
                    y_["beside"].append(x)
                first, last = (n, m) if way == 1 else (m, n)
                if no == 0:
                    if first is None:
                        for x in row:
                            x["head"] = r.open and way == -1
                    else:
                        out[top(first)] += [(arm, x, k) for k, x in enumerate(row)]
                if no == len(steps) - 1:
                    if last is None:
                        for x in row:
                            x["tail"] = r.open and way == 1
                    else:
                        into[top(last)] += [(arm, x, k) for k, x in enumerate(row)]
                before = {k: v for k, v in before.items() if no < len(steps) - 1}

    # one speed after the other: slow enough at the end of a piece for the next one
    for _ in range(12):
        for l in lanes:
            for o in l["next"]:
                l["fast"] = min(l["fast"], math.sqrt(o["fast"] ** 2 + 5.0 * l["q"][-1, 3]))

    # no way may leave the asphalt, not even over the island of a roundabout
    seg = np.concatenate([np.c_[r.p[:-1], np.diff(r.p, axis=0), np.full(len(r.p) - 1, max([r.rank] + [float(np.max(np.abs(o))) + 1.9 for _, o in r.lanes])),
            r.y[:-1], np.diff(r.y), r.tilt[:-1]] for r in roads])
    size = np.maximum((seg[:, 2:4] ** 2).sum(1), 1e-9)
    def asphalt(line, y): # is it all on it, and how high that lies: where streets overlap the upper one counts
        some = np.hypot(*(seg[:, :2] - line[len(line) // 2]).T) < 80
        a, d, wide, up, rise, tilt = seg[some, :2], seg[some, 2:4], *seg[some, 4:].T
        n = size[some]
        off = line[:, None] - a
        u = np.clip((off * d).sum(2) / n, 0, 1)
        far = np.hypot(*(a + d * u[..., None] - line[:, None]).transpose(2, 0, 1))
        high = up + rise * u - tilt * (d[:, 0] * off[..., 1] - d[:, 1] * off[..., 0]) / np.sqrt(n)
        high = np.where((far < wide) & (np.abs(high - y[:, None]) < 1.5), high, -np.inf).max(1)
        return (far - wide).min(1).max() < -0.4, np.where(np.isfinite(high), high, y)
    ends = lambda l: (l["q"][0, [0, 2]], l["q"][-1, [0, 2]])
    def heading(l, last):
        q = l["q"][-2:, [0, 2]] if last else l["q"][:2, [0, 2]]
        return (q[1] - q[0]) / np.hypot(*(q[1] - q[0]))
    ways = 0
    for c in into:
        some = []
        for arm, l, k in into[c]:
            p, d = ends(l)[1], heading(l, True)
            right = np.array((-d[1], d[0]))
            many = sum(1 for a, _, _ in into[c] if a == arm)
            strict = True
            for to, o, m in out[c] + [(None, None, 0)] + out[c]: # if the rules leave this lane no way, then any
                if o is None:
                    if l["next"]:
                        break
                    strict = False
                    continue
                if to == arm:
                    continue
                q, e = ends(o)[0], heading(o, False)
                angle = math.degrees(math.atan2(e.dot(right), e.dot(d))) # + to the right
                there = sum(1 for a, _, _ in out[c] if a == to)
                turn = AHEAD if abs(angle) < 38 else RIGHT if angle > 0 else LEFT
                if abs(angle) > 140 or (q - p).dot(d) < 0.5 or (q - p).dot(e) < 0.5:
                    continue
                if strict and ((turn == AHEAD and m != min(k, there - 1) and not (k == many - 1 and m > k)) or (turn == RIGHT and (k != many - 1 or m != there - 1)) or (turn == LEFT and (k or m))):
                    continue
                far = math.dist(p, q)
                h = far * (0.55 if abs(angle) > 60 else 0.4)
                straight = abs(cross(d, q - p)) < 0.15 and d.dot(e) > 0.995
                t = np.linspace(0, 1, 11)[:, None]
                line = (1 - t) ** 3 * p + 3 * t * (1 - t) ** 2 * (p + d * h) + 3 * t * t * (1 - t) * (q - e * h) + t ** 3 * q
                run = np.r_[0, np.cumsum(np.hypot(*np.diff(line, axis=0).T))]
                a = np.diff(np.unwrap(np.arctan2(*np.diff(line, axis=0).T[::-1]))) if not straight else np.zeros(1)
                tight = run[-1] / (len(t) - 1) / max(np.abs(a).max(), 1e-4) # its tightest radius
                if tight < 2.6:
                    continue
                y = l["q"][-1, 1] + (o["q"][0, 1] - l["q"][-1, 1]) * run / run[-1]
                on, high = asphalt(line, y)
                if not on:
                    continue
                y[1:-1] = high[1:-1]
                w = dict(q=plain(np.c_[line[:, 0], y, line[:, 1], run]), fast=max(3.5, min(l["fast"], o["fast"], math.sqrt(GRIP * tight))), joint=True, narrow=l["narrow"], turn=turn,
                         rank=l["rank"], came=l, next=[o], beside=[], foes=[], yields=[], arm=-1, tail=False, head=False)
                n = max(2, int(run[-1] / 0.7))
                w["dense"] = np.c_[[np.interp(np.linspace(0, run[-1], n), run, line[:, x]) for x in (0, 1)]].T
                some.append(w)
                l["next"].append(w)
        for i, a in enumerate(some):
            for b in some[i + 1:]:
                if a["came"] is not b["came"] and (a["next"][0] is b["next"][0] or
                        np.hypot(*(a["dense"][:, None] - b["dense"][None]).transpose(2, 0, 1)).min() < APART):
                    a["foes"].append(b)
                    b["foes"].append(a)
        for a in some: # who lets whom go first: the smaller road, and on equal ones he who turns
            a["yields"] = [f for f in a["foes"] if (f["rank"], f["turn"] == AHEAD) > (a["rank"], a["turn"] == AHEAD)]
        lanes += some
        ways += len(some)

    # out with what leads nowhere; but from one of two lanes one can get over into the other
    for l in lanes:
        if not l["next"] and not l["tail"] and any(o["next"] for o in l["beside"]):
            l["ends"] = True
            l["next"] = [w for o in l["beside"] for w in o["next"]]
    while True:
        gone = {id(l) for l in lanes if not l["next"] and not l["tail"]}
        if not gone:
            break
        lanes = [l for l in lanes if id(l) not in gone]
        for l in lanes:
            for k in ("next", "beside", "foes", "yields"):
                l[k] = [o for o in l[k] if id(o) not in gone]
    assert sum(l["tail"] for l in lanes) == sum(l["head"] for l in lanes) == 3, "a road out of the town has lost a lane"
    no = {id(l): i for i, l in enumerate(lanes)}
    lights = signals(into, no, pieces)
    data = [float(len(lanes))]
    for l in lanes: # fast, joint, narrow, turn, where a way begins, tail, head, ends, then the lists
        data += [l["fast"], float(l["joint"]), float(l["narrow"]), float(l["turn"]), float(no.get(id(l["came"]), -1)), float(l["tail"]), float(l["head"]), float("ends" in l)]
        for k in ("next", "beside", "foes", "yields"):
            data += [float(len(l[k]))] + [float(no[id(o)]) for o in l[k]]
        data += [float(len(l["q"]))] + [float(v) for q in l["q"] for v in q]
    print("lanes: %d, %d of them ways over %d crossings, %.1f km, %d points, %d numbers" % (len(lanes), sum(l["came"] is not None for l in lanes), len(into),
        sum(l["q"][-1, 3] for l in lanes) / 1e3, sum(len(l["q"]) for l in lanes), len(data)))
    return data, lights
