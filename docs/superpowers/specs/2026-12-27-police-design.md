# Police, speed limits and speed cameras

Approved by the user 2026-12-27 ("han perfect kam shuru kr"), after the design boards (private artifact "Junoon Road: police aur speed camera").

**Why:** free drive in the city has no rules, so there is nothing at stake. Now breaking them can cost SCORE.

**Only in** free drive (`main.roam`) with TRAFFIC ON. Not in story, delivery, gates or multiplayer. All text on the screen is English.

## Rules
- **The fine is taken only when the police catch the player** (the user's own rule). A flash or a report alone costs nothing.
- City limit = the signs that already stand there (`city_props.gd` `LIMITS`; the flyover 60). More than 10 km/h over fills a meter in 3 s; slower drains it. Full = reported.
- Highway: 120. A camera flashes above 130 and that is a report. City-bound at 1640 m, valley-bound at 1450 m; a board 300 m before each.
- Red light (nose past the line while red, and on over it): reported. Footpath (two wheels for 1 s): a warning, then reported. Hard hit on a vehicle: reported.
- A report lasts 90 s. The clock waits while the police are close. Not caught by then: it is over, no fine.

| Offence | Fine |
|---|---|
| City speed | 200 |
| Highway camera | 200, above 200 km/h 400 |
| Red light | 300 |
| Footpath | 300 |
| Hit a vehicle | 500 |

## Being caught
Report -> a police car comes from behind (after a highway camera it waits at the city gate) -> PULL OVER, 10 s -> the player stops -> talk -> ticket.
Not stopping within the 10 s doubles the total. SCORE never goes below 0.
Answers: sorry x0.5, "The road was empty!" x1, "Do you know who I am?" x2, SKIP x1.

## Approaches
1. **The police car follows the way the player has driven (chosen).** It is always a way that can be driven: crossings, flyover, chowk. No route search.
2. A driver of `city_traffic.gd` with a route to the player: keeps to lanes, but needs a route search and cannot follow over a car park.
3. The physics car (`car.gd`) with an autopilot: costs the most and gets stuck.

## Not now
The officer as a character, the second officer, road blocks and a real chase, Urdu speech.

## Added 2026-12-27, asked for by the user: a police car of its own

FALCON INTERCEPTOR (`models/police_car.py`): low black and white fastback, push bar, wing, lamp bar on the roof. Its own numbers in `police.gd`: 331 km/h, 12 m/s^2, brakes 24 m/s^2. It follows out of the city as well. Cars faster than that can still get away.

## Added 2026-12-27, asked for by the user: more than one police car

Three cars: FALCON INTERCEPTOR (331 km/h), SHERIFF (288 km/h, body of TOOFAN), POLICE SUV (241 km/h, body of SARDAR). The first comes as before; the second joins after 7 s of chase, the third after 14 s, sooner with two or three offences, and all of them at once when the player does not stop. They keep off each other and off the player. Still one ticket and one siren (that of the nearest car).
