extends RefCounted
# Made by tools/make_islamabad.py: do not edit. Map data (c) OpenStreetMap contributors, ODbL 1.0; heights: NASA SRTM.

const AT := Vector2(-1600.0, 2600.0)
const SIZE := Vector2i(641, 1041)
const CELL := 5.0
const BOX := Rect2(-1400, 4980, 2720, 2220) # the town
const HALF := 4.6 # of the mountain road
const FAR_AT := Vector2(-4600, -3400) # the mountains around
const FAR_SIZE := Vector2i(101, 136)
const FAR_CELL := 100.0
const MOSQUE_Y := 27.95
const MOSQUE := [Vector2(-1275.4, 6157.1), Vector2(-1265.3, 6154.0), Vector2(-1204.4, 6137.7), Vector2(-1175.1, 6129.8), Vector2(-1176.6, 6125.1), Vector2(-1181.0, 6126.0), Vector2(-1181.8, 6123.0), Vector2(-1184.0, 6123.4), Vector2(-1186.0, 6114.2), Vector2(-1180.4, 6112.9), Vector2(-1181.6, 6106.8), Vector2(-1083.0, 6080.9), Vector2(-1081.4, 6086.5), Vector2(-1069.9, 6083.4), Vector2(-1071.4, 6077.8), Vector2(-1036.8, 6069.1), Vector2(-1035.9, 6074.6), Vector2(-1030.1, 6073.3), Vector2(-1027.7, 6078.9), Vector2(-1023.8, 6078.0), Vector2(-1008.4, 6133.1), Vector2(-1014.2, 6134.3), Vector2(-1012.5, 6140.7), Vector2(-991.6, 6135.6), Vector2(-988.9, 6147.1), Vector2(-1009.8, 6151.6), Vector2(-1008.6, 6156.8), Vector2(-1003.2, 6155.4), Vector2(-988.1, 6211.5), Vector2(-994.1, 6212.9), Vector2(-992.2, 6217.9), Vector2(-998.3, 6219.8), Vector2(-996.6, 6224.7), Vector2(-1030.4, 6234.0), Vector2(-1035.1, 6235.9), Vector2(-1037.2, 6230.8), Vector2(-1053.5, 6234.8), Vector2(-1058.5, 6221.2), Vector2(-1047.7, 6218.4), Vector2(-1050.4, 6208.9), Vector2(-1108.3, 6223.4), Vector2(-1105.8, 6233.1), Vector2(-1095.8, 6230.9), Vector2(-1092.5, 6245.0), Vector2(-1110.2, 6249.9), Vector2(-1109.0, 6255.2), Vector2(-1148.3, 6265.3), Vector2(-1149.8, 6260.1), Vector2(-1153.3, 6260.7), Vector2(-1156.0, 6248.5), Vector2(-1149.1, 6246.8), Vector2(-1150.4, 6241.5), Vector2(-1144.5, 6239.4), Vector2(-1145.4, 6234.4), Vector2(-1148.2, 6236.4), Vector2(-1147.1, 6238.1), Vector2(-1249.4, 6263.9), Vector2(-1253.4, 6261.5), Vector2(-1279.1, 6160.5)] # its terrace, from the side it is entered on
const EXIT_AT := Vector3(-521.061, 5.376, 7565.660) # the border in the tunnel to the motorway
const EXIT_MOUTH := 55 # which point of EXIT is the tunnel's mouth
const PARTS := { # in assets/islamabad_map.bin: first number, how many
	HILL = [0, 10132],
	ROADS = [10132, 59298],
	TOWN = [69430, 16516],
	AROUND = [85946, 26536],
	WOODS = [112482, 61700],
	TREES = [174182, 8058],
	BARS = [182240, 295],
	EXIT = [182535, 516],
	FAR_LAND = [183051, 13736],
	LANES = [196787, 95841],
	SPANS = [292628, 832],
	LIGHTS = [293460, 967],
}
