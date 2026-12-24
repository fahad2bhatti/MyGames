extends RefCounted
# The street plan of Larkhaven. One letter per stretch of street between two crossings and one per block: the surface,
# kerbs, traffic lights, houses and traffic are all worked out from these. Positions are in m from MID; x runs east, z south.

const MID := Vector2(-300, -3150)
const Y := 40.0       # height of the streets
const COLS := [-525.0, -375.0, -225.0, -75.0, 75.0, 225.0, 375.0, 525.0] # streets running north-south
const ROWS := [-750.0, -600.0, -450.0, -300.0, -150.0, 0.0, 150.0]       # streets running east-west
const EW := [ # each of ROWS, from west to east; "." = no street
	"SSSSSSS",
	"KKKKKKK",
	"SSSSSSS",
	"AFFAAAA",
	"LLLSSSS",
	"SSSSSSS",
	"SSSSSSS"]
const NS := [ # each of COLS, from north to south
	"SSSSSS",
	"SSSLLL",
	"SSSLLL",
	"SSSSSS",
	"AAAAAS",
	"SSSSSS",
	"SS.S.S",
	"SSSSSS"]
const BLOCKS := [ # north to south; the same letter on both sides of a missing street is one block
	"HHHHEHH", # H houses with gardens, E school
	"HHMTTPP", # M mosque, T towers, P flats
	"PPBTTDD", # B bazaar, D stadium
	"BBBTTCP", # C hospital
	"BBBNPLL", # N petrol station and small park, L park with a lake
	"BBBGUWW"] # G garage, U bus station, W warehouses
const KINDS := { # half: centreline to kerb; mid: half of what stands in the middle; lanes: their centres; walk: footpath
	"S": {half = 8.0, mid = 0.8, lanes = [2.7, 6.3], walk = 3.3},        # double road with a hedge
	"A": {half = 13.0, mid = 1.4, lanes = [3.4, 7.0, 10.6], walk = 5.0}, # avenue with trees in the middle
	"F": {half = 13.0, mid = 9.0, lanes = [11.0], walk = 5.0},           # avenue: its inner lanes are up on the flyover
	"K": {half = 17.0, mid = 9.0, lanes = [11.0, 14.7], walk = 3.3},     # canal between two one-way roads
	"L": {half = 6.0, mid = 0.0, lanes = [2.0], walk = 2.4},             # bazaar lane, cars parked on both sides
}
const KERB := 0.13          # height of the footpaths
const CORNER := 6.0         # radius of the kerb at a crossing
const CHOWK := Vector2i(4, 3) # the roundabout: column and row
const CHOWK_BOX := 28.0     # ...the block corners round it are cut off this far from its middle
const ISLAND := 14.0        # ...radius of its island
const STOP := 6.7           # m from the crossing to the stop line
const NOSE := 8.0           # ...and to the tip of the hedge
const FLY_Z := -300.0       # the flyover runs along this row
const FLY_X := [-355.0, -243.0, -207.0, -95.0] # foot of the west ramp, the level part, foot of the east ramp
const FLY_TOP := 6.4
const FLY_HALF := 8.6       # clear width of its deck from the centreline
const GATE := Vector2i(4, 6) # the highway comes in here from the south
const NORTH := Vector2i(4, 0) # ...and here a tunnel leaves for the northern road, a map of its own

class Street: # one stretch between two crossings; `a` is its west or north end
	var a: Vector2i
	var b: Vector2i
	var kind: String
	var spec: Dictionary
	var from: Vector2     # on the centreline, at the edge of crossing a
	var dir: Vector2      # from a to b
	var length: float     # to the edge of crossing b
	func at(u: float, right: float) -> Vector2: # u m from a, `right` m to the right of the centreline
		return from + dir * u + Vector2(-dir.y, dir.x) * right

class Block:
	var kind: String
	var cell: Vector2i
	var rect: Rect2       # inside the kerbs
	var walk: Array[float] # footpath on the north, east, south and west side
	var cut: Array[float]  # north-west corner and on clockwise: kerb radius; negative: cut off straight, that long
	func lot() -> Rect2:  # what is left for buildings
		return rect.grow_individual(-walk[3], -walk[0], -walk[1], -walk[2])

static var _streets: Array[Street] = []
static var _blocks: Array[Block] = []

static func ew(i: int, j: int) -> String: # the street from crossing (i, j) to the east
	return EW[j][i] if i >= 0 and i < COLS.size() - 1 else "."

static func ns(i: int, j: int) -> String: # ...and to the south
	return NS[i][j] if j >= 0 and j < ROWS.size() - 1 else "."

static func half(kind: String) -> float:
	return KINDS[kind].half if kind != "." else 0.0

static func node(c: Vector2i) -> Vector2:
	return Vector2(COLS[c.x], ROWS[c.y])

# Kinds of the streets that meet at a crossing: north, east, south, west.
static func arms(c: Vector2i) -> Array[String]:
	return [ns(c.x, c.y - 1), ew(c.x, c.y), ns(c.x, c.y), ew(c.x - 1, c.y)]

static func box(c: Vector2i) -> Vector2: # half size of a crossing
	if c == CHOWK:
		return Vector2.ONE * CHOWK_BOX
	var k := arms(c)
	return Vector2(maxf(half(k[0]), half(k[2])), maxf(half(k[1]), half(k[3])))

# Traffic lights: where three or more streets meet, unless the side street is only a bazaar lane.
static func lights(c: Vector2i) -> bool:
	var k := arms(c)
	var big := k.filter(func(s: String) -> bool: return s != "." and s != "L").size()
	return c != CHOWK and k.count(".") < 2 and (big > 2 or (big == 2 and k.count(".") == 0))

static func streets() -> Array[Street]:
	if _streets.is_empty():
		for j in ROWS.size():
			for i in COLS.size():
				for d: Vector2i in [Vector2i(1, 0), Vector2i(0, 1)]:
					var kind := ew(i, j) if d.x == 1 else ns(i, j)
					if kind == ".":
						continue
					var s := Street.new()
					s.a = Vector2i(i, j)
					s.b = s.a + d
					s.kind = kind
					s.spec = KINDS[kind]
					s.dir = Vector2(d)
					s.from = node(s.a) + s.dir * box(s.a)
					s.length = (node(s.b) - s.dir * box(s.b) - s.from).dot(s.dir)
					_streets.append(s)
	return _streets

static func blocks() -> Array[Block]:
	if _blocks.is_empty():
		for j in BLOCKS.size():
			var i := 0
			while i < COLS.size() - 1:
				var b := Block.new()
				b.kind = BLOCKS[j][i]
				b.cell = Vector2i(i, j)
				var e := i + 1
				while ns(e, j) == "." and e < COLS.size() - 1:
					e += 1
				var sides := [ew(i, j), ns(e, j), ew(i, j + 1), ns(i, j)] # north, east, south, west
				var p := Vector2(COLS[i] + half(sides[3]), ROWS[j] + half(sides[0]))
				b.rect = Rect2(p, Vector2(COLS[e] - half(sides[1]), ROWS[j + 1] - half(sides[2])) - p)
				for s: String in sides:
					b.walk.append(KINDS[s].walk)
				for c: Vector2i in [Vector2i(i, j), Vector2i(e, j), Vector2i(e, j + 1), Vector2i(i, j + 1)]:
					b.cut.append(half("A") - CHOWK_BOX if c == CHOWK else CORNER)
				_blocks.append(b)
				i = e
	return _blocks

# The kerb line of a block, `inset` m in from its edge: clockwise from above, the same number of points for every inset.
static func outline(b: Block, inset := 0.0) -> PackedVector2Array:
	return round_rect(b.rect.grow(-inset), b.cut.map(func(r: float) -> float: return r + inset * 0.586 if r < 0.0 else maxf(r - inset, 0.05)))

# Rectangle with rounded (positive) or straight cut (negative) corners, from the north-west one on, clockwise from above.
static func round_rect(r: Rect2, cut: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	var corners := [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]
	for k in 4:
		var go: Vector2 = [Vector2(1, 0), Vector2(0, 1), Vector2(-1, 0), Vector2(0, -1)][k] # direction after the corner
		var came := Vector2(go.y, -go.x)
		var c: float = absf(cut[k])
		if cut[k] < 0.0:
			out.append(corners[k] - came * c)
			out.append(corners[k] + go * c)
			continue
		for s in 6:
			var t := s * PI * 0.1
			out.append(corners[k] - came * c + go * c + (came * sin(t) - go * cos(t)) * c)
	return out

static func deck(x: float) -> float: # height of the flyover above the street; 0 = none here
	var t := minf(x - FLY_X[0], FLY_X[3] - x) / (FLY_X[1] - FLY_X[0])
	if t <= 0.0:
		return 0.0
	t = minf(t, 1.0)
	return FLY_TOP * (2.0 * t * t if t < 0.5 else 1.0 - 2.0 * (1.0 - t) * (1.0 - t))

# The street a point stands on or is nearest to, as [street, m from its start, m to the right of its centreline].
static func nearest(q: Vector2) -> Array:
	var best := []
	var bd := INF
	for s in streets():
		var r := q - s.from
		var u := r.dot(s.dir)
		var v := r.dot(Vector2(-s.dir.y, s.dir.x))
		var d := Vector2(u - clampf(u, 0.0, s.length), maxf(absf(v) - s.spec.half, 0.0)).length()
		if d < bd:
			bd = d
			best = [s, u, v]
	return best
