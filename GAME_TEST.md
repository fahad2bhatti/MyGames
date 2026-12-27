# Game test: jo abhi baqi hai

Jo kaam ho jaye us ki line yahan se hata do. FAIL ho to line rehne do aur sath likh do kya hua.

Likha: 2026-12-27 subah 4 baje, kamzor phone (Redmi) ke kaam ke beech. User ne kaha: baqi kaam subah.

## Nayi session: yahan se shuru karo

**Haal:** `all-maps` ka sara kaam `main` mein hai aur push ho chuka. Police (branch `police`) `main` mein NAHI: user ne abhi haan nahi kaha. Pixel par 2026-12-27 15:51 se `build/junoon_test_1227.apk` hai (`main` + police, user ke kehne par lagi).

**2026-12-27 ko hua**
1. Naya icon aur opening; multiplayer: northern road ke race maps, DESERT laps, takkar ke do fix (`fdd11b3`, `bb532cf`).
2. Redmi par game 77 ki jagah 27 s mein khulti hai (`80ecfa0`, pipeline cache). Install ke baad pehli dafa ab bhi ~77 s.
3. GRAPHICS: AUTO / HIGH / LOW (`f3233cd`). AUTO: `Gfx.weak()` chip aur processor dekhta hai, phir `main._watch_fps`.
4. LOW halka kiya (`d46ed5f`; HIGH waisa hi): qareeb ke darakhton ke khaane 160 ki jagah 40 m (`fantasy_trees.gd` `CHUNK_LOW`; pehle 1300 model chip se guzarte the, nazar 24 aate the), 3D darakht 48-60 m tak, zameen 9 ki jagah 4 textures (`land.gd` `ROCK_LOW`), decal ki jagah sada saaya, chhota map har doosre frame.

**Pixel ka test, 2026-12-27 15:51-16:01** (`junoon_test_1227.apk`, SHAHEEN, HIGH, 1080, TRAFFIC ON, phone ki had 45 FPS). User ne beech mein rok diya. Crash 0, script error 0; 10 minute GPU crash ke theek hone ka saboot nahi.

| Jagah | FPS | 41 ms se lambe frames |
|---|---|---|
| shehar (police test) | 42-43 | nahi naape |
| highway, tunnel se pehle, ghane darakht | 30-36 | 15-37 % |
| northern highway, pahar ka shuru (kuch waqt gaari khari thi) | 44-45 | 0.3-3 % |

- Police: report, "2800 if caught" aur 90 s ki ghari chalte dekhe; report par SCORE nahi kata.
- Northern road par jate hi police hat jati hai: design hai (doosra ilaqa aur TRAFFIC OFF use khatam karte hain). User se poocha ke wahan bhi peecha kare ya nahi: jawab baqi.
- Dobara monitor: `bash build/phone_test/watch.sh` (git mein nahi; saves ka backup, log, crash, FPS; kuch install nahi karta).
- Milawat `/home/fahad/games/my-game-test` mein hai (detached, kisi branch mein nahi). Us par police, gfx, settings, menu, intro tests PASS; poora suite nahi chala.
- Install `adb install --no-incremental -r` se karo: cable tootti hai, aur incremental install file baad mein bhejta rehta hai.

**Adhoora kaam: LOW par "smooth aur clear" (user ki maang, agla kadam yahi hai)**

Redmi (Mali-G52, 60 Hz), GRAPHICS LOW, valley sample 205 se 12 s, 87 km/h, TRAFFIC OFF. "Der wale" = 41 ms se lambe frames:

| | 480 lines | 600 | 720 |
|---|---|---|---|
| pehle | 48-55 % | nahi naapa | nahi naapa |
| ab | 4-19 % | 31-43 % | 63 % |

- [ ] **0. Redmi par nayi APK lagao:** `my-game/build/junoon_low.apk` tayyar hai, lagi nahi (phone cable se nikal gaya tha). Pehle saves ka backup. Us par abhi `junoon_fastload.apk` hai, jis mein LOW wala naya kaam nahi.
- [ ] **1. Phir user se poocho** ke Redmi par ab kaisa lagta hai.
- [ ] **2. 480 par 5 % se kam.** `TONE_MAPPER_FILMIC` (ACES ki jagah, sirf LOW par) 2 ms bachata hai: khaanon wale fix se pehle is ke sath 3-5 % tha. Rang pheeka hota hai; exposure 1.1, white 2.5, contrast 1.18, saturation 1.15 ACES ke qareeb laga (sirf laptop par dekha). User ko tasveer dikha kar lagao.
- [ ] **3. Processor ka hissa** (chalte hue har frame, ms): physics 5-9, draw 5, HUD 2-4, scripts 2-3. `Gfx.high()` har dafa file parhta hai: `_process` mein mat bulao.
- [ ] **4. Phir 540/600 lines** (`Gfx.lines()`). 480 -> 600 ka kharch 5-7 ms hai. FSR Mobile renderer par chalta hi nahi.
- [ ] **5. Shehar, FALCON PASS, desert aur northern road** Redmi par bilkul nahi naape. Shehar aur desert ke darakht alag code se hain.
- [ ] **6. Khulne ke 27 s**: ~13 s poora naqsha banta hai. Tajweez: pehle menu, naqsha peeche. User ne abhi haan nahi kaha.

Azma kar chhora (dobara mat karo): pattiyon ki sasti roshni, anisotropic band, hawa band, ek taraf ki pattiyan (har ek 0-1.3 ms); fog aur aasman ki parchhai band (0); sooraj ko rokna (0.5 ms); FPS ki had 31 ya baghair had (farq nahi).

**Naapne ka tareeqa** (`my-game/build/fps_probe`, git mein nahi): `gputest.gd` alag app "GPU TEST" (com.example.gputest) mein autoload hota hai, `build.sh` APK banata hai, `trial.sh` lagata aur natija parhta hai. In mein scratchpad ke raaste likhe hain: pehle badlo. Kharch `RenderingServer.force_draw(false)` se naapo: screen ki 60 Hz dhadkan aam naap mein farq chhupa deti hai. On/off baari baari karo, phone garam hone se numbers khisakte hain.

**Tests aaj:** `gfx`, `road_clear`, `menu`, `intro`, `settings` PASS (LOW wale kaam ke baad); northern road LOW par laptop par dekha, shader error nahi. `net_test.sh` kabhi kabhi FAIL hota hai (3 mein 2 dafa, phir PASS): wajah nahi mili. Poora suite nahi chala.

**Phones:** Redmi USB par (`adb devices`); test ke waqt us par screen on rakho, install 90 s mein na ho to phone par ijazat ka dialog dekho. Pixel 7a `192.168.18.121:5555`. Export ke aage `ANDROID_ADB_SERVER_PORT=5039` lagao, warna adb band ho jata hai. Test APKs `/tmp` mein jama mat karo: wo RAM hai, bhar jaye to APK kharab banti hai.

**Kahan kaam karna hai**
- `/home/fahad/games/my-game-all` (branch `all-maps`): tests, tasveerein aur APK yahin se.
- `/home/fahad/games/my-game` (branch `main`): yahan user ki apni bina commit ki files hain (`.blend`, `renders` waghera): mat chhero. Import yahan `.blend` files par ruk jata hai, is liye test yahan mat chalao.
- `main` mein milana: `my-game` mein `git merge --ff-only all-maps`. Na mile to doosri session `main` badal chuki hai: pehle `my-game-all` mein `git merge main`.

**Darakht ab kaise hain**
- `scripts/fantasy_trees.gd`: paas 3D model (`Tree0-2`, `Bare0-1`, `Bush0-1`), door billboard card. Badalna shader mein har darakht ka alag (`FADE` 25 m). Card ka rang `gain` 5.7 aur `bark_gain` se model ke barabar kiya (screen par naapa).
- Shehar aur desert ke Neem abhi purane model (`models/fantasy_tree.py`, `dyed()`) se hain.
- Meri had: ek nazare mein 600 draws aur 440k triangles. Northern road point 1500 par ab 755 draws (291k triangles); purane darakhton par 483 the.
- Phone (northern road, shuru): khari car 45 FPS (phone ki us waqt ki had), chalte hue pehle 10 s 30 FPS atkao ke sath, phir 45.
- Tasveer (Antigravity se pehle/baad, mere fix se pehle): `build/trees_antigravity_cmp.jpg`.

**Commands** (auzaar `my-game/build/tools` mein, git mein nahi)
- Test: `bash /home/fahad/games/my-game/build/tools/test.sh road_clear "north life" "city ground"` (kaam `my-game-all` par karta hai).
- Sab tests, doosri session ke sath baari le kar: `bash /home/fahad/games/my-game/build/tools/all.sh`
- Tasveer aur ginti: `bash .../tools/shot.sh 45 open CLEAR <folder> 1 0 n30 h2200 f2600` (map open/north/desert; 1 = HIGH, 0 = LOW; `n` sarak ka point, `h` highway m, `f` FALCON PASS m, ya `naam=x,y,z,tx,ty,tz`).
- Patte sarak se kitni door: `bash .../tools/crowns.sh open` (ya north, desert, circuit). Headless mein mat chalao: jagah ghalat parhta hai.
- APK: `flock /tmp/godot.lock godot --headless --path /home/fahad/games/my-game-all --export-debug Android /home/fahad/games/my-game/build/junoon.apk`, aage `ANDROID_ADB_SERVER_PORT=5039` ke sath.
- Phone wireless adb par: `adb connect 192.168.18.121:5555` (phone restart ho to USB se `adb tcpip 5555` dobara). FPS: `adb shell dumpsys SurfaceFlinger --timestats -enable -clear`, phir `-dump`, `SurfaceView[com.example.mygame` layer ka `averageFPS`.
- Phone: pehle saves ka backup `adb exec-out run-as com.example.mygame tar c files > <folder>/files.tar`, phir `adb install -r`. Kabhi uninstall ya clear mat karo.

**Yaad rahe**
- Laptop 7 GB: sab sessions mila kar ek waqt mein ek hi Godot ya Blender, hamesha `flock /tmp/godot.lock`.
- Phone ka FPS test TRAFFIC OFF par (baad mein wapas ON). Pixel 7a ki had badalti rehti hai (45, 60 ya 90 Hz): muqabla ek hi had par karo.

**User se poocha hua, jawab baqi:** video wali list mein se pahar ke peeche se suraj ki kirnein ya khirkiyon ke andar kamre banane hain? GPU crash par kaam karna hai? Baghair haan ke shuru mat karo.

## 8 nayi gaariyan (tafseel)

**User ne kya maanga tha:** Blender se nayi luxury/tez gaariyan (BMW, Mercedes, G-Wagon, Aston Martin, Maybach, Land Cruiser, Pagani, Rolls class), speed ke hisab se; "asli jaisi magar thori mukhtalif", tafseel aur teekhi lakeerein, koi surakh nahi; phir game mein, garage speed aur style ke hisab se, SHAHEEN (user isay "Bugatti" kehte hain) 400 km/h. Asli brand ka naam, logo ya khaas grille nahi.

| # (`CARS`) | Naam | Style | km/h | 0-100 target | Kis class ki |
|---|---|---|---|---|---|
| 13 | SARDAR V8 | SUV | 205 | 4.6 s | Land Cruiser |
| 14 | FAULAD 4X4 | SUV | 225 | 4.2 s | G-Wagon |
| 15 | NAWAB S | LUXURY | 250 | 3.9 s | Maybach |
| 16 | BADSHAH V12 | LUXURY | 260 | 4.0 s | Rolls |
| 17 | SHAHANSHAH GT | GT | 285 | 3.1 s | Mercedes |
| 18 | TOOFAN | GT | 300 | 2.9 s | BMW |
| 19 | NAFEES GT | GT | 320 | 2.7 s | Aston |
| 20 | BAAZ R | HYPERCAR | 345 | 2.4 s | Pagani |
| 21 | SHIKRA F6 | SPORT | 330 | 2.6 s | Porsche 911 (2026-12-27) |
| 9 | SHAHEEN V12 | HYPERCAR | 400 (pehle 282) | 2.6 s (nahi badla) | |

**Files:** shakal `models/luxury_cars.py` -> `assets/<naam>.glb`; upgrade parts `models/parts.py -- <naam>` -> `assets/parts/`; physics `scripts/car.gd` (`CARS`, `STYLES`, `garage()`); awaaz `scripts/sound.gd` `ENGINES`; `Room.VERSION` 9 (multiplayer mein dono phones par nayi APK). Tasveerein: `build/cars/sheet_front.png`, `sheet_back.png` (dobara: `luxury_cars.py -- preview <folder>`).

**Jaan kar aisa hai**
- SHAHEEN stock 400; engine STAGE 3 ke sath 427. User se abhi nahi poocha gaya ke 400 hi had ho ya nahi.
- 2026-12-27 se har car ki awaaz asli engine ki nayi recording se hai (`tools/recordings/SOURCES.md`). SAPPHIRE aur SHAHEEN ek hi V10 par hain, RETRO, FAULAD aur SHAHANSHAH ek V8 par, SARDAR aur NAWAB ek V8 par, JDM aur TOOFAN ek six par: rpm aur zor alag. Phone par sunna baqi.
- Garage ka km/h ab `menu.gd` mein drag ke formula se aata hai, 0.935 wale andaze se nahi.
- SUVs ki `cab` hull alag hai aur `awd` (TOOFAN bhi `awd`).

**Check ho chuka:** poore suite mein sab gaariyan PASS (107 PASS). Phone par user ne gaariyon par abhi raaye nahi di.

**Nahi dekha:** SHAHEEN/SULTAN ke cabin mein windscreen ke konon par wahi surakh ho sakta hai jo nayi gaariyon mein tha (`hypercars.py` ka cabin cut `sweep` ko nazarandaz karta hai; theek karne ka tareeqa `luxury_cars.py` ke `bend` mein hai).

## Laptop par
Sirf wo test chalao jin ko tabdeeli chhooti hai. `docs/PENDING_TESTS.md` mein sirf purane commit `3d4f82c` se numbers ke muqable wali list baqi hai.

## Phone par
- [ ] **FREE ROAM** (branch `free-roam`, APK `my-game/build/junoon_roam.apk`; dono phones par yahi APK). Pixel par akele dekha, 2026-12-27: room, START, naqsha, nishan, shehar mein khari gaari 45 FPS, error nahi. Do phones par baqi: dost baad mein JOIN; naam aur faasla; do unglion ka zoom; dost ka nishan; GO TO (pass bhi, desert mein bhi); takkar; dost ka nikalna aur wapas aana; ek ghante ki drive
- [ ] FREE ROAM kamzor phone par: teeno ilaqe bane hon to RAM aur FPS; dost ke aane par jhatka (us ki car ka model tab load hota hai)
- [ ] police: pakre jana (jurmana SCORE se zyada ho to kya hota hai), officer ka card, bach nikalna, highway camera aur photo, siren
- [ ] Redmi, GRAPHICS LOW: gaari ke neeche ka naya saaya (dhalan, chhalang, raat), darakhton ka 3D se card banna, chattan ki lakeerein
- [ ] do phones: takkar ab kaisi lagti hai (user ne abhi raaye nahi di)
- [ ] DESERT: user ne kaha "sahi nahi chal raha"; poocho kya: atakta hai, band hota hai, ya gaari?
- [ ] darakht chalte hue blink ya rang to nahi badalte: valley, highway, FALCON PASS, northern road
- [ ] darakht raat ko aur GRAPHICS LOW mein
- [ ] race track (story chapter 5 aur 6) ke darakht
- [ ] van ko aahista dhakka (TRAFFIC ON, gas dabaye rakho): chhoot jati hai
- [ ] SHIKRA F6: peela rang dhoop mein, chalane ki feel, andar ka view aur paanch dial
- [ ] 8 nayi gaariyan: garage mein aur chala kar (2026-12-27 ko sirf SHAHEEN chali, wo in 8 mein nahi)
- [ ] FPS, TRAFFIC OFF: valley ka jangal, shehar, SHEESHA, barf wala pahar, SEHRABAD

## Abhi khuli khamiyan
- [ ] **highway, tunnel se pehle: 30-36 FPS** (Pixel, HIGH). Wajah nahi maloom: darakht, traffic ya police. Pehle wahi hissa TRAFFIC OFF par naapo (police bhi hat jati hai)
- [ ] northern road ke shuru mein atkao (chalte hue 30 FPS): 2026-12-27 ko numbers mein nahi aaya (43-45), ek dafa aur dekho
- [ ] northern road par draws 755, had 600 se upar
- [ ] chhoti ghaas aur patthar door par (140-180 m) achanak aate hain
- [ ] Antigravity ne dhund aur roshni har map par badli (`gfx.gd`, `main.gd`, `weather.gd`): user ki raaye baqi
- [ ] GPU crash (DEVICE_LOST): wajah nahi mili. 2026-12-26 ko 22 minute ki drive mein nahi aaya; ye theek hone ka saboot nahi
- [ ] STREET COUPE STAGE 3 valley ke pul ke paas (sample 456-472) rail se lag kar phansti ya ulatti hai
