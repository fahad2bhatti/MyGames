# SULTAN W16 redesign

Approved in chat, 2026-12-29.

## Intent
The game's cars should look as real and detailed as the user's reference sheets in `/home/fahad/Documents/newcars`, one car at a time. SULTAN W16 is first; its reference is the grand tourer sheet (`Gemini_Generated_Image_49c4b817b74ad5fe.jpeg`, six views). The user wants it to read as that car. The name stays SULTAN.

## Goals
- Exterior matched to the reference: the big bright C-line round the door, two-tone paint, tall horseshoe grille, four square lamps a side, black rear with mesh, centre exhaust, raised wing, wheels, side intakes, body curves.
- Interior to match: narrow arched centre spine, one large speedometer, leather. No reference picture exists, so it is designed from memory (the user may add one to the same folder).
- The player's paint colour keeps working; the second tone stays its own.
- Upgrade parts rebuilt for the new body. User's rule, for every car redesigned: an upgrade must never spoil the look. Every engine, spoiler, kit, rim and brake stage is rendered on the car and checked: nothing floating, buried or clashing with the body's own design.

## Non-goals
- No physics, collision hull, speed or sound changes. No other car. No real badge, script or brand name.

## Constraints
- `models/hypercars.py` asserts: under 52000 triangles, length 4.4-5.0 m, width under 2.2 m, height under 1.3 m.
- Node names the game reads (`Wheel_*`, `Caliper`, `Body*`, `Glass`, `Window`, `Headlight*`, `Taillight`) stay.
- SHAHEEN, which shares the file's code, must export unchanged.
- One Blender or Godot at a time.
- Commit after the user's phone test.

## Approaches
1. Adjust the existing SULTAN numbers: cheapest, keeps its silhouette, cannot give the C-line or face.
2. Rebuild the body traced from the reference views, as `models/bikes.py` did for the bikes: closest match, most work. **Picked.**
3. Import a ready or AI-generated model: fast, but licence, triangle count and the game's node names are all problems.

Risk accepted by the user: the grille and C-line are recognisably another maker's design, which could draw a store complaint despite the changed name.

## Left to the builder
Where the SULTAN code lives (inside `hypercars.py` or its own file reusing its tools), surface construction, and the split of detail against triangle budget.

## Done
Renders beside the reference look like the same car; cockpit, garage and parts tests pass for SULTAN; the user has seen it on the phone.
