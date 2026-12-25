# Game test: jo abhi baqi hai

Jo test PASS ho jaye us ki line yahan se hata do. FAIL ho to line rehne do aur sath likh do kya hua. File khali = sab ho gaya.

Likha: 2026-12-26, naye darakhton ke baad (sab ilaqon ke purane pine/gol/acacia darakht ab `fantasy_tree` wale hain).

## Nayi session: pehle ye parho

**Haal (2026-12-26 raat):** sab ilaqe ek duniya mein jure hain. Is ke baad har ilaqe ke darakht badle gaye (commit `b13746a`, `main` aur `all-maps` dono par, push ho chuka). User ne kaha tha: test subah, abhi commit + push + merge. Is liye ye darakht poore test aur phone ke baghair `main` mein hain. Phone par abhi purana APK hai (`junoon_world3.apk`, commit `3d4f82c`, purane darakht).

**Agla kaam, is tarteeb se:** 1) neeche ke laptop tests, 2) jo FAIL ho theek karo (test dheela mat karo), 3) APK banao aur phone par lagao, 4) user dekhe, 5) un ke OK par commit; push sirf jab wo kahein.

**Kahan kaam karna hai**
- `/home/fahad/games/my-game-all` (branch `all-maps`): tests, tasveerein aur APK yahin se.
- `/home/fahad/games/my-game` (branch `main`): yahan user ki nayi gaariyon ka kaam bina commit ke pada hai (`hypercars.py`, `car.gd`, `menu.gd`, `sound.gd`, `assets/baaz.glb` waghera). Wo doosri session ka hai: mat chhero, mat commit karo. Import bhi yahan `.blend` files par ruk jata hai.
- `main` mein milana: `my-game` mein `git merge --ff-only all-maps`.

**Darakhton mein kya hua**
- `models/fantasy_tree.py` -> `assets/fantasy_tree.glb`: `Tree` (3400 triangles, sarak ke paas), `Far` (750), `Wood` (660, ghane jangal), `Tiny` (118, door), `Dot` (36, door ke pahar).
- `scripts/fantasy_trees.gd`: `grove()` jhund lagata hai, `dyed()` shehar aur desert ke Neem ko rang deta hai. `scripts/roadside.gd`: `_tree_kind()`, `_forest()`, `_wood()`; purane `_pine`, `_broadleaf`, `_acacia` khatam.
- Shehar ki khajoor ki jagah gulabi darakht ("blossom"). Desert ki khajoor purani hi hai: generator khajoor nahi banata.
- Meri had: ek nazare mein 600 draws aur 440k triangles. SEHRABAD pehle se us se upar hai (purane darakht 643k, naye 637k). Laptop par naapa: valley ka jangal 409k se 184k; northern road point 1500 par draws 298 se 474.
- Pehle ki tasveerein `my-game/build/one_world/trees/a`, baad ki `b`, LOW ki `low`.
- Naapa hua: do purane jhund ke patte asphalt ke kinare par 20-40 cm aate hain (highway 205 m, northern road point 1977). Jaan kar chhora: theek karne se sab jhund hil jate.

**Commands** (auzaar `my-game/build/tools` mein, git mein nahi)
- Test: `bash /home/fahad/games/my-game/build/tools/test.sh road_clear "north life" "city ground"` (kaam `my-game-all` par karta hai).
- Sab tests, doosri session ke sath baari le kar: `bash /home/fahad/games/my-game/build/tools/all.sh`
- Tasveer aur ginti: `bash .../tools/shot.sh 45 open CLEAR <folder> 1 0 n30 h2200 f2600` (map open/north/desert; 1 = HIGH, 0 = LOW; `n` sarak ka point, `h` highway m, `f` FALCON PASS m, ya `naam=x,y,z,tx,ty,tz`).
- Patte sarak se kitni door: `bash .../tools/crowns.sh open` (ya north, desert, circuit). Headless mein mat chalao: jagah ghalat parhta hai.
- APK: `flock /tmp/godot.lock godot --headless --path /home/fahad/games/my-game-all --export-debug Android /home/fahad/games/my-game/build/junoon_trees.apk`, phir `adb start-server` (export adb band kar deta hai).
- Phone: pehle saves ka backup `adb exec-out run-as com.example.mygame tar c files > <folder>/files.tar`, phir `adb install -r`. Kabhi uninstall ya clear mat karo.

**Yaad rahe**
- Laptop 7 GB: sab sessions mila kar ek waqt mein ek hi Godot ya Blender, hamesha `flock /tmp/godot.lock`.
- Phone ka test TRAFFIC OFF par. Pixel 7a game ko 45 FPS se zyada nahi deta: 43-45 theek hai.

**User se poocha hua, jawab baqi:** video wali list mein se pahar ke peeche se suraj ki kirnein ya khirkiyon ke andar kamre banane hain? GPU crash par kaam karna hai? Baghair haan ke shuru mat karo.

## Laptop par
Sab ek saath: `bash tests/run_all.sh` (ek waqt mein ek hi Godot). Ek ek kar ke:
`godot --headless --fixed-fps 60 --path . --script res://tests/<file>.gd -- <lafz>`

Pehle ye (darakhton ka asar in par hai; kinare ke darakht aakhri dafa peeche karne ke baad nahi chale):
- [ ] sarak par darakht ya ghaas nahi: `road_clear`
- [ ] northern road ke kinare: `north_test` life
- [ ] northern road ke pump: `north_test` stops
- [ ] shehar ki lanes: `city_test` ground
- [ ] slow phone ki halki tasveer: `gfx_test`

Northern road aur ilaqe:
- [ ] `north_test` south
- [ ] `north_test` 0 up, 0 down
- [ ] `north_test` 1 up, 1 down
- [ ] `north_test` 2 up, 2 down
- [ ] `north_test` dry, far
- [ ] `travel_test` north, desert, home

Shehar, valley, pahar:
- [ ] `city_test` walls, lap, tour
- [ ] `city_traffic_test`, `traffic_test`
- [ ] `highway_test` cars 0 3 4 / 5 6 7 / 8 9 10 / 11 12
- [ ] `mountain_test` rest, walls, north, south, trail
- [ ] `barrier_test`, `road_sweep`

Desert:
- [ ] `desert_test` land, walls, lost, weather
- [ ] `desert_test` town, streets, folk, things
- [ ] `desert_test` body 11, body 12, lap, lap 7, lap 11, lap 12

Gaariyan, menu, multiplayer:
- [ ] `drive_test` har car, circuit aur open (run_all.sh khud chalata hai)
- [ ] `menu_test`, `screens_test`, `settings_test`, `tuning_test`, `sound_test`
- [ ] `ghost_test`, `bump_test`, `bash tests/net_test.sh`
- [ ] `tracks_test` 0, 1, 2, 3
- [ ] `delivery_test`, `weather_test`
- [ ] selftest circuit aur open: `godot --headless --fixed-fps 60 --path . -- --selftest`

## Phone par (TRAFFIC OFF)
- [ ] naya APK banao aur lagao (`adb install -r`, saves pehle backup)
- [ ] FPS: valley ka jangal, shehar, barf wala pahar, SEHRABAD
- [ ] darakht kaise lagte hain: valley, highway, FALCON PASS, northern road, shehar, desert
- [ ] darakht paas aate hue achanak badalte to nahi dikhte
- [ ] race track (story chapter 5 aur 6) ke darakht
- [ ] raat ko shehar ke darakht (lamp ki roshni)

## Purani khamiyan, abhi khuli
- [ ] GPU crash (DEVICE_LOST) phone par lambi drive mein: wajah nahi mili
- [ ] STREET COUPE STAGE 3 valley ke pul ke paas (sample 456-472) rail se lag kar phansti ya ulatti hai
