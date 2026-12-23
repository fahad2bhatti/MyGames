# Multiplayer (hotspot / same Wi-Fi) Implementation Plan

> Executed natively in one session, task by task.

**Goal:** 2-8 phones on one hotspot / Wi-Fi race 10 gates on the valley road.

**Architecture:** The host phone runs an ENet server. `room.gd` sits on the tree root (survives the scene reload), owns players and phase, and is host-authoritative. Every phone simulates its own car; other cars are `ghost_car.gd`, a `car.gd` with physics off, moved between received states.

**Tech Stack:** Godot 4.8, GDScript, ENetMultiplayerPeer used as a raw packet pipe (no RPC), PacketPeerUDP for finding rooms.

**Spec:** `docs/superpowers/specs/2026-12-23-multiplayer-design.md`. The Render relay is a second plan, after the phone test.

## Global Constraints
- `car.gd` and single player behaviour do not change; `tests/run_all.sh` stays green.
- 8 players, 10 gates, 60 s after the first finish, names of 12 characters, 20 states/s, drawn 0.12 s late, 0.25 s of extrapolation.
- 10 s of silence = gone while racing; 60 s in the room and while the map loads (the main thread is blocked then).
- In-game text English. Every packet from outside is checked before use.

## Review Focus
- Malformed or oversized packets: ignored, no script error (Task 2).
- Joining while a race runs, a full room, another version: a clear refusal (Task 2).
- Guest vanishes in mid-race: DNF, the others go on (Task 3).
- Host vanishes: guests land on the MULTIPLAYER page with a message (Task 3).
- Free drive after a race: traffic is back (Task 3).

### Task 1: Ghost car
Files: create `scripts/ghost_car.gd`, `tests/ghost_test.gd`.
Produces: `static pack(t_ms: int, car, gate: int) -> PackedByteArray` (SIZE 33), `push(data, now_ms) -> bool`, `advance(now_ms, delta)`, `label(name)`, `gate: int`.
- [ ] Test: a weaving 60 m/s path at 20 Hz, 100 ms +-20 ms delay, 2 % loss: largest step-to-step jump under 0.25 m; error against the delayed truth under 0.5 m; NaN and short packets refused; respawn jumps instead of sliding.
- [ ] Implement, pass.

### Task 2: Net + room
Files: create `scripts/net.gd`, `scripts/room.gd`.
Produces: `Room.current`, `Room.make(tree)`, `Room.drop()`, `start_host(name)`, `join(ip, name, port)`, `set_ready(b)`, `set_car(i)`, `start()`, `loaded()`, `finished(ms)`, `send_state(bytes)`, `players {slot: {name, car, ready, on, loaded, gone, time}}`, `phase` lobby/load/race, `go_at`, `why`.

### Task 3: Race, menu, main hooks
Files: create `scripts/net_race.gd`, `scripts/net_menu.gd`, `tests/net_test.gd`, `tests/net_proxy.gd`; modify `scripts/main.gd`, `scripts/menu.gd`, `export_presets.cfg` (internet), `tests/run_all.sh`.
- [ ] Two real processes through a proxy with 100 ms delay and 2 % loss: find the room, ready, load, countdown, ghost moves smoothly, finish, results equal on both, guest killed in race 2 = gone, host killed = message.
- [ ] `tests/run_all.sh` green, then APK under its own package name, phone test.
