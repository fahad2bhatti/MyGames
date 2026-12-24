# Desert map: design

Approved by the user on 2026-12-24 ("han ohk bana, or blender bhi hai udhar se bhi kar sakta hai").

**Why:** a place to drive that looks nothing like the other maps. The look follows the user's list: orange sand, cracked
boulders, chrome and rust, dark gaps, sun shadows, a back-lit flag, reflections, caustics on sunken rocks, rim-lit spines,
a cliff buried in dust, a glowing turbo, ACES.

## What the player gets
- FREE DRIVE opens a page with two cards: CITY (as before) and DESERT.
- A 3 x 3 km map with one closed road of 6-7 km. Leaving the road is allowed: sand grips less and throws up dust.
- Five places: orange dunes (rolling road), red canyon (tight bends, tall cliffs, dust at the foot, a rock arch), dry salt lake
  (straight and flat), oasis (palms, clear water, sunken rocks), old race camp (rusted cars, chrome, flag, glowing turbo). The drive starts at the camp.
- Weather there: CLEAR, STORM (sand), NIGHT. No rain, no fog.
- Too far out, or in deep water: the usual 3 s countdown, then back on the road.

## Not in this version
Story, deliveries, traffic, multiplayer races, gates, lap times.

## Constraints
- Physics (`car.gd`) and the other maps stay as they are. Only one ground is solid. The canyon rail is worked out from the centreline (`car.guard`), as on the other roads.
- Mobile renderer: no full-screen glow (GPU fault on the Pixel 7a), no SSAO, SSS, volumetric fog. Stand-ins: ambient occlusion baked into
  vertex colours; BACKLIGHT on the flag; dust worked out in the rock shader; additive glow quads; the oasis mirror is a copy of its palms and rocks projected onto the water.
- No downloads, no new addon, no brands. No white marker posts. GFX LOW gets plain vertex-coloured materials.
- Another session has uncommitted work in weather.gd, gfx.gd and main.gd: edits there stay a few lines.

## Approaches
1. **Own map, own scene (chosen).** Own sky and light, and none of the old world's load. Reached from the menu only.
2. Joined to the open world by a road: that map is already 3 x 6 km and heavy.
3. Everything generated in GDScript at start-up: slower loading on the phone and no baked occlusion. Instead Blender (headless) builds it once.
