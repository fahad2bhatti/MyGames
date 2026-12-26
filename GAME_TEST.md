# Game test: jo abhi baqi hai

Jo kaam ho jaye us ki line yahan se hata do. FAIL ho to line rehne do aur sath likh do kya hua.

Likha: 2026-12-26 raat, hero darakhton aur van fix ke merge ke baad.

## Nayi session: pehle ye parho

**Haal:** `main` = `0a87d66`, GitHub par push ho chuka. Phone par `build/junoon_0a87d66.apk` hai (saves mehfooz); sirf START screen tak dekha, wahan koi error nahi.

**Is dafa ho chuka**
1. Naye hero darakht aur jhariyan (Antigravity, `4e76b01`; `models/hero_trees.py` -> `assets/trees/`).
2. Darakht paas aur door ek rang ke, har darakht apni baari par aahista badalta hai (blink wala fix), mipmaps on (`e02fd97`).
3. Van wala fix: upgraded gaari ke dhakke se khari van ab chhoot jati hai, khisakti aur sarak mein dhansti nahi (`c9e8d9d`).

**Tests:** darakhton se pehle poora suite 107 PASS (`build/cars/all_fix_city_traffic.log`). Merge ke baad sirf mutaliqa 7 PASS: `city_traffic`, `road_clear`, `city ground`, `north life`, `travel home`, `gfx`, `weather`. Baqi suite naye darakhton par nahi chala. User chahta hai ke sirf tabdeeli wale tests chalein; poora suite sirf `car.gd`/collision par ya jab wo kahe.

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
- APK: `flock /tmp/godot.lock godot --headless --path /home/fahad/games/my-game-all --export-debug Android /home/fahad/games/my-game/build/junoon.apk`, phir `adb start-server` (export adb band kar deta hai).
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
| 9 | SHAHEEN V12 | HYPERCAR | 400 (pehle 282) | 2.6 s (nahi badla) | |

**Files:** shakal `models/luxury_cars.py` -> `assets/<naam>.glb`; upgrade parts `models/parts.py -- <naam>` -> `assets/parts/`; physics `scripts/car.gd` (`CARS`, `STYLES`, `garage()`); awaaz `scripts/sound.gd` `ENGINES`; `Room.VERSION` 9 (multiplayer mein dono phones par nayi APK). Tasveerein: `build/cars/sheet_front.png`, `sheet_back.png` (dobara: `luxury_cars.py -- preview <folder>`).

**Jaan kar aisa hai**
- SHAHEEN stock 400; engine STAGE 3 ke sath 427. User se abhi nahi poocha gaya ke 400 hi had ho ya nahi.
- Nayi gaariyon ki awaaz mojooda recordings se hai (revs badal kar), nayi recording nahi.
- Garage ka km/h ab `menu.gd` mein drag ke formula se aata hai, 0.935 wale andaze se nahi.
- SUVs ki `cab` hull alag hai aur `awd` (TOOFAN bhi `awd`).

**Check ho chuka:** poore suite mein sab gaariyan PASS (107 PASS). Phone par user ne gaariyon par abhi raaye nahi di.

**Nahi dekha:** SHAHEEN/SULTAN ke cabin mein windscreen ke konon par wahi surakh ho sakta hai jo nayi gaariyon mein tha (`hypercars.py` ka cabin cut `sweep` ko nazarandaz karta hai; theek karne ka tareeqa `luxury_cars.py` ke `bend` mein hai).

## Laptop par
Sirf wo test chalao jin ko tabdeeli chhooti hai. `docs/PENDING_TESTS.md` mein sirf purane commit `3d4f82c` se numbers ke muqable wali list baqi hai.

## Phone par
- [ ] darakht chalte hue blink ya rang to nahi badalte: valley, highway, FALCON PASS, northern road
- [ ] darakht raat ko aur GRAPHICS LOW mein
- [ ] race track (story chapter 5 aur 6) ke darakht
- [ ] van ko aahista dhakka (TRAFFIC ON, gas dabaye rakho): chhoot jati hai
- [ ] 8 nayi gaariyan: garage mein aur chala kar
- [ ] FPS: valley ka jangal, shehar, barf wala pahar, SEHRABAD

## Abhi khuli khamiyan
- [ ] northern road ke shuru mein atkao (chalte hue 30 FPS)
- [ ] northern road par draws 755, had 600 se upar
- [ ] chhoti ghaas aur patthar door par (140-180 m) achanak aate hain
- [ ] Antigravity ne dhund aur roshni har map par badli (`gfx.gd`, `main.gd`, `weather.gd`): user ki raaye baqi
- [ ] GPU crash (DEVICE_LOST): wajah nahi mili. 2026-12-26 ko 22 minute ki drive mein nahi aaya; ye theek hone ka saboot nahi
- [ ] STREET COUPE STAGE 3 valley ke pul ke paas (sample 456-472) rail se lag kar phansti ya ulatti hai
