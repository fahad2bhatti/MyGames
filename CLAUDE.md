# My Game (Junoon Road)

Mobile car driving game. Godot 4.8, GDScript, Mobile renderer, landscape, Android. User Roman Urdu mein baat karta hai: jawab Roman Urdu mein do, code aur comments English mein.

Poora plan: `docs/GAME_PLAN.md`. Kaam wahan se ek waqt mein ek step uthao.

## Files
- `scripts/car.gd`: car physics (VehicleBody3D), `CARS` list, lights. Physics yahin hai.
- `scripts/main.gd`: track, camera, HUD, touch buttons, pause menu, gates/laps, audio, selftest. `_ready` mein circuit ke points ki bohat lambi line hai: poori file mat padho, `grep -n '^func'` se function dhoondo.
- `scripts/traffic.gd`: valley road ka traffic (truck, rickshaw, cars; models code se). Sirf menu se shuru hui drive mein banta hai, purane physics tests mein nahi.
- `scripts/weather.gd`: mausam (CLEAR/RAIN/FOG/NIGHT, pause menu ka button) aur headlights. Sirf nazar aur awaaz; tyre grip nahi badalti.
- `scripts/story.gd`: 6 chapters, goals, save.
- `scripts/city.gd`: Larkhaven city ki jagah (shumali maidan, z -3150), 4-lane highway aur tunnel ring ke sample 229 tak; map ka shumali aadha hissa (`_new_land`). Zameen ka grid `main.GRID` (3 x 6 km) hai, Blender wala map uska janoobi aadha. `where()` batata hai car city/link/ring par hai. Free drive (`main.roam`) yahin se shuru, baghair gates.
- `scripts/city_plan.gd`: shehar ka naqsha (1050 x 900 m): sarkein, crossings, blocks, signal kahan hain. Naqsha yahin badlo, baqi sab isi se bante hain: `city_roads` (asphalt aur lakeerein, asli 13 cm footpath, flyover, nehar, chowk), `city_props` + `city_things` (khambe, taar, signal ke pole, thela, bike, cone; `KINDS` mein wazan aur `hold` = tootne ki taqat, joule), `city_signals`, `city_traffic` + `city_cars` (48 gaariyan jo signal maanti hain, aur parked gaariyan; sirf menu se shuru drive mein), `city_walls` + `city_buildings` (har block ki imaratein), `city_signs` (boards ki likhai), `city_light` (raat: lamp ki roshni ek naqshe par, 600 asli lights nahi), `city_kit` (sab ka sanjha).
- `scripts/mountain.gd`: pahar ka rasta: shehar -> highway -> tunnel ke baad mor -> pakki sarak (hairpins, chattan, rail) -> 422 m par FORK -> kacha rasta (1.25 km) -> FALCON PEAK (552 m). Pakki sarak (7.5 km) FALCON PASS (432 m, parking, chai ka khokha) se ho kar shehar ki taraf utarti hai; us siray se charhna band hai (NO ENTRY). Dono lines ek hi `pts` mein hain: sarak 0 se `first`-1, kacha rasta `first` se; kachay ka `s` `TRAIL` (20000) se shuru hota hai. Sarak ki line aur pahar ki shakal `scripts/mountain_data.gd` mein hai jo `tools/make_mountain.py` banata hai (haath se mat badlo). Sarak ke paas zameen 5 m ke khaanon ki hai aur apna collider rakhti hai; bara heightfield wahan 250 m neeche utar jata hai, is liye thos zameen phir bhi ek hi hai. `main.gd` pehle isay poochta hai, phir `city.gd` ko.
- `scripts/desert.gd`: DESERT, alag map (menu: FREE DRIVE -> DESERT; `main.map_name == "desert"`, `main.desert`; `main.city` aur `main.mountain` wahan `null` hain): 3 x 3 km, 7 km ki band sarak, camp, tiilay, canyon, namak ki jheel, nakhlistan. Is mein story, gates, traffic aur race nahi. SEHRABAD (deewar wala purana shehar, qila, jhonpriyan) `models/desert_town.py` mein hai: naqsha (`plan`), ghar, masjid, qila, bazaar; `desert.py` isay khud chalata hai. Game wala hissa `scripts/desert_town.gd` (deewaron ke colliders group `rail`, boards, khari gaariyan, lantern, RESET CAR ki gali). Log aur kabootar `scripts/desert_folk.gd` mein (jo raaste mein ho wo hat jata hai: kisi ko takkar nahi lagti; 30 m se door halka model). Nayi sajawat `deco` se random le, `rng` se nahi, warna saare ghar hil jate hain. Galiyon ke mesh `ShoulderTown*` (kachi, gravel grip) aur `RoadTown*` (pakki): naam se grip banti hai. Shaders isi file mein; GFX LOW par saade materials. Zameen, sarak, chattan aur cheezon ki jagah `models/desert.py` banata hai: `blender -b --factory-startup -P models/desert.py` (45 s) -> `assets/desert*`, `scripts/desert_data.gd` (haath se mat badlo). Mausam CLEAR/STORM/NIGHT (`weather.names()`). Test: `tests/desert_test.gd`.
- `scripts/delivery.gd`: delivery missions (`JOBS`), story.gd ka card istemal karta hai; menu se shuru.
- `scripts/look.gd`: sab screens ka ek andaz (rang, tirchi likhai, buttons). Naya button ya card yahin ke `button`/`box`/`label` se banao.
- `scripts/menu.gd`: START, menu aur garage; peeche ek hi showroom (`assets/garage.glb`, `models/garage.py` se) aur `SHOTS` mein har page ka camera. Menu khula ho to game ka 3D band (`disable_3d`). Showroom sirf hilte waqt banta hai: 3D mein kuch badlo to `_awake = STILL` karo, warna tasveer purani rahegi. Har page chhoti screen, tablet aur lambe phone par poora aana chahiye (`tests/screens_test.gd`).
- `scripts/tuning.gd`: upgrades (`PARTS`: engine, brakes, paint, spoiler, rims, kit), har car ki apni save, aur parts ko car par lagana (`dress`). STOCK car ke numbers `CARS` wale hi rehte hain. Parts `assets/parts/*.glb` `models/parts.py` banata hai (car ki body naap kar): `blender -b --factory-startup -P models/parts.py -- car_ka_naam`. Naya option sirf aakhir mein jorein: number save aur multiplayer mein jata hai.
- Multiplayer (design: `docs/superpowers/specs/2026-12-23-multiplayer-design.md`): `net.gd` (phone se phone packets, paas ke rooms dhoondna), `room.gd` (kaun hai, READY, start, result; host faisla karta hai; har phone apni poori halat bar bar bhejta hai, naya paigham kabhi sirf ek dafa mat bhejo; scene reload se bachne ke liye tree root par), `net_race.gd` (race: grid, countdown, gates, position), `ghost_car.gd` (doosre player ki car; takkar `hit()` mein: physics engine nahi, har phone sirf apni car hilata hai, aur har state packet mein di hui takkaron ka jor jata hai taake jis phone ne takkar nahi dekhi wo bhi lagaye; packet ka size badlo to `room.gd` mein bhi), `net_menu.gd` (MULTIPLAYER aur ROOM screens). Paighaam ya race badlo to `room.gd` ka `VERSION` barhao. Test: `bash tests/net_test.sh` (3 game ek saath, ek kharab network par), `tests/bump_test.gd` (takkar).
- `scripts/net_tracks.gd`: race ke maps (VALLEY, CITY, MOUNTAIN PEAK, HIGHWAY): grid se FINISH tak ki line; host room mein chunta hai. CITY race mein raaste ke ilawa har sarak band hai (`_closed`, line se khud nikalti hai). Naya map ya rasta badlo to `Room.VERSION` barhao aur `tests/tracks_test.gd` chalao.
- `scripts/gfx.gd`: shaders, pahar, jheel, HIGH/LOW quality. RESOLUTION (AUTO/480/720/1080) alag hai: AUTO 1080 se shuru, 45 FPS se kam par ek darja neeche. `swappy_mode=0` (project.godot) mat badlo: default mode ek jhatke ke baad 30 FPS par phans jata tha (Pixel 7a par naapa).
- `scripts/world_data.gd`: valley road ke points (generated, haath se mat badlo).
- `models/hypercars.py`: SHAHEEN V12 aur SULTAN W16 (code se bani, `assets/shaheen.glb`, `assets/sultan.glb`). Shakal badlo to phir `models/parts.py -- shaheen sultan` bhi chalao. MUSCLE GT aur WRC RALLY ke siwa har car ki engine aur tyre ki awaaz `tools/make_engines.py` asli CC0 recordings se banata hai (`tools/recordings`, source `SOURCES.md` mein; nayi file sirf CC0 aur wahan likh kar); un do ki awaaz user ko pasand hai, mat badlo (`assets/sound/*.wav`, import mein `compress/mode=0` rakho). Nayi car ke liye: `CARS` (car.gd, parts.py), `ENGINES` (sound.gd; ginti `sound_test` mein), `TARGETS` (drive_test), `CARS` (run_all.sh).
- `scripts/desert_props.gd`: desert ki wo cheezein jo gaari se tootti ya urti hain (`BREAK`: wazan aur `hold` joule mein; hisab `city_props.gd` ka `_meet` hi karta hai) aur bakriyan jo hat jati hain. Nayi cheez ho to `BREAK` mein likho, `desert.gd` ke `KINDS` ka collider phir istemal nahi hota.
- `models/desert_cars.py`: SEHRA 4X4 aur BAGOLA BUGGY (`hypercars.py` ke auzaar istemal karta hai). `Arm_FL`, `Coil_FL`, `Axle_F`, `SteerWheel`, `Whip` naam ke nodes ko `car.gd` ka `_link` pahiyon ke sath hilata hai (`part()` se banao). Shakal badlo to phir `models/parts.py -- sehra bagola` bhi chalao. `CARS` mein `eye` = bonnet camera ki jagah (oonchai, aage). Shehar mein khari Wagon/Pickup inhi ki halki naqal hain (`desert_town.py` ka `vehicles`).
- `assets/*.glb`: Blender se export. Yahan se model edit nahi hote; model badalna ho to user ko batao kya chahiye.
- Scene lagbhag khaali hai: sab kuch code se banta hai. Isi tareeqe par chalo.

## Commands
- Sab tests: `GODOT=/path/to/godot bash tests/run_all.sh` (`GODOT` na do to PATH wala `godot` chalta hai)
- Ek car: `CARS="7" bash tests/run_all.sh`
- Har test ke numbers: `VERBOSE=1 bash tests/run_all.sh`
- Test user ki asli save files ko nahi chherta (alag temp folder istemal hota hai).

## Rules
- Pehle 2-4 lines mein plan batao, phir kaam karo. Aik step ke bahar ka kaam mat karo; kuch aur nazar aaye to aakhir mein bata do.
- `car.gd` ya collision badlo to `tests/run_all.sh` zaroor chalao, aur pehle/baad ke numbers dikhao. Test pass karwane ke liye test ki limit dheeli mat karo; limit ghalat lage to user se poocho.
- Kaam tab khatam hai jab step ki "Done" wali shartein poori hon. Jo cheez sirf phone par check ho sakti hai (feel, FPS, touch), wo user ko saaf batao. Ye mat kaho ke phone par theek hai.
- Naya addon, plugin ya asset user se pooche baghair mat dalo. Asset ka license commercial use ki ijazat de.
- Asli brand naam ya logo (car companies, Red Bull waghera) mat dalo.
- Keystore, passwords, `.env` kabhi mat padho, print ya commit mat karo.
- Har step ka alag commit. `git push` user khud karega.

## Physics: ye cheezein mat torna
- Car ka collision shape aage/peeche se dhalwan hull hai (naap `hull`/`cab`, desert cars ka apna; baqi sab ka `BASE` wala). Isay seedha box mat banao: box road ke joron mein atak kar car ko side par phenkta tha.
- Downforce ground normal par sirf tab lagti hai jab pahiye zameen par hon.
- Parked car 27% dhalan par ruki rehni chahiye (`_parked`).
- Top speed par downforce springs ko poora na dabaye: pait road se ghisat kar car ko hawa mein phenk deta hai (SULTAN STAGE 3, 316 km/h). Is liye `suspension_max_force` car ke apne wazan se nikalti hai aur `tuning.gd` engine upgrade ke sath spring sakht karta hai. Test: `tests/highway_test.gd`.
- Har car ki settings `car.gd` ke `CARS` mein hain; jo na likha ho wo `BASE` se aata hai. Tyre grip `grip_front`/`grip_rear` 1.6-2.82, F1 par 3.0-3.3 hai, dono axle hamesha ek hi nisbat se badlein warna car ghoom jati hai (user ko tez mor chahiye; MUSCLE GT aur WRC RALLY ki feel user ko pasand hai, mat chhero) aur har pahiya apni surface (road / bajri / ghaas) ke hisab se pakarta hai. Purani 3.5-5.0 par car patri par chalti thi (150 km/h par 5 g).
- Steering ki had (`steer_lock`) speed aur grip se nikalti hai; `STEER_TIME` 0.12 s user ki pasand hai (tez, sharp mor ke liye). Autopilot/AI isi se scale karein.
- Open map mein sirf ek zameen thos ho (heightfield). GLB ka Terrain trimesh hataya jata hai.
- `KICK_MAX` / `GROUND_DECEL` achanak speed badalne ko radd karte hain. Multiplayer ki car-car takkar in ke baad lagti hai (`bump`), is liye had nahi badli.
- Collision groups: `rail` = car slide kare, `solid` = sakht takkar.
- Gate timing: gates 660 m door hain, shuru mein 60 s, har gate par +18 s. Chapter 4 (10 gates) ke liye 222 s mein 6.6 km, yani average kam az kam 107 km/h. Har car se ye mumkin rehna chahiye.

## Maloom test failures
Koi nahi (step 1.1 ke baad). Har FAIL naya bug hai.
