# Game test: jo abhi baqi hai

Jo kaam ho jaye us ki line yahan se hata do. FAIL ho to line rehne do aur sath likh do kya hua.

Likha: 2027-01-01 raat 2:30 baje. Laptop ke tests: `docs/PENDING_TESTS.md`. Poora plan: `docs/GAME_PLAN.md`.

## Nayi session: yahan se shuru karo

**Haal (2027-01-01 raat):** naya kaam branch `mountain-road`, folder `/home/fahad/games/my-game-mountain`: `main` mein mil gaya aur GitHub par bhi hai. Us mein: landslide aur safai ki machinein, kharab sarak, barf, 4X4 STAND, naye buttons, SIMULATOR, Redmi ka crash, 10 s save.
- Redmi aur Pixel dono par `build/junoon_both7_0101.apk` (sab se nayi; Pixel ki saves ka backup `build/phone_saves_junoon_both7_0101/`).
- **Agla:** (1) Pixel ka crash abhi khula: OpenGL, kam FPS aur halki graphics naap liye (2027-01-02), koi nahi rokta (`docs/GAME_PLAN.md` 1.6); user se poochna hai ke aage kya, (2) Redmi par lambi LONG DRIVE.

**Us se pehle:** sab kuch `main` mein hai (`1c58b23` + ye file) aur GitHub par bhi (2027-01-01 ko push hua).

**Aaj `main` mein aaya** (kaam `/home/fahad/games/my-game-naran`, branch `car-feel` mein hua)
1. LONG DRIVE ab Abbottabad se aage: Mansehra, Balakot, Kaghan, Naran, Babusar Top (kul 332 km) (`b4753c1`).
2. Gaari ka ehsaas: naak dabna, gear ka jhatka, sarak ke jor, phone ki vibration (`fa44fbf`, `scripts/feel.gd`).
3. Steering chhorne par gaari ab seedhi hoti hai; pehle SHAHEEN, BAAZ R aur MUSCLE GT mudti aur jhuki rehti thin (`e024bfd`).
4. Cruise ke +10 / -10 aur TRACTION ON/OFF (`1c58b23`).

User ne 3 aur 4 laptop par 15 minute chalaye (85 se 142.7 km, SHAHEEN) aur commit karwaya. Phone par ye dono abhi nahi: Pixel par `build/junoon_feel2_0101.apk` hai (sirf 1 aur 2).

**Kal yahan se shuru (user ne 2027-01-01 ko chuna)**

Pehle 5 minute: laptop ke tests ka nateeja (`docs/PENDING_TESTS.md`), nayi APK Pixel par (saves ka backup pehle).

*A. Pahari sarak, jaisi Pakistan mein aksar hoti hai*
- [x] **Kharab sarak:** khadde, kacha tukra (`scripts/bad_road.gd`; phone ki check neeche)
- [x] **Sarak ka kaam:** ek taraf band, cone, barrier, boards, bulldozer, mazdoor, kachi lane (`scripts/road_works.gd`, 2027-01-02; phone ki check neeche)

*B. Multiplayer: dost ke sath yahi sab*
- [ ] dost usi sarak par sath chalein, aur landslide, barf aur sarak ka kaam dono phones par ek hi jagah aur ek jaisa ho

Abhi game mein kya hai (2027-01-01 ko code mein dekha):
- Barf girna (`weather.gd` SNOW) sirf NORTHERN ROAD par; Naran, Babusar aur Hunza mein barf sirf pahar ke rang mein hai (`pak.gd` `snow`).
- Gaari se tootne ya lurhakne wali cheezein: `city_props.gd` `_meet` (cone bani hui hai), `desert_props.gd` `BREAK`. Wahi istemal karo.
- Bulldozer bana hua hai (`models/road_works.py`); roller aur dumper nahi. Landslide ki machine aur mazdoor abhi sade dabbe hain. Traffic ka `loader` loader rickshaw hai, `truck` art truck (`models/traffic_cars.py`).
- LONG DRIVE multiplayer mein nahi. FREE ROAM ki 14 jagahon mein NARAN, BABUSAR TOP, HUNZA, PASSU hain (`net_tracks.gd` `NAMES`).
- Jo cheez sab phones par ek jaisi honi ho us ki jagah aur waqt sirf naqshe aur `main.hour` se nikalo (jaise desert ka toofan `_front()`), alag paigham nahi. Paigham badle to `Room.VERSION` barhao.

Shuru karne se pehle user se poocho:
1. Patthar chalte hue saamne giren, ya pehle se gire hon, ya dono?
2. Barf par gaari phisle? Ab tak mausam sirf nazar aur awaaz hai, tyre ki pakar nahi badalta.
3. Kaun si sarak: LONG DRIVE ka Naran-Babusar hissa, ISLAMABAD TO HUNZA, ya NORTHERN ROAD? FREE ROAM mein LONG DRIVE bhi chahiye?

**Us ke baad:** LONG DRIVE ka teesra hissa (Chilas, Gilgit, Hunza, Passu); motorway par ghane darakht, asphalt ki daraarein, sarak se kachay par utarna.

**Kahan kaam karna hai**
- `/home/fahad/games/my-game-naran` (branch `car-feel`, `main` ke barabar): tests, tasveerein aur APK yahin se.
- `/home/fahad/games/my-game` (branch `main`): yahan user ki apni bina commit ki files hain (`.blend`, `renders` waghera): mat chhero. Import yahan `.blend` files par ruk jata hai, is liye test aur APK yahan se nahi.
- `main` mein milana: `my-game` mein `git merge --ff-only car-feel`. Na mile to doosri session `main` badal chuki hai: pehle kaam wale folder mein `git merge main`.

**Yaad rahe**
- Laptop 7 GB hai: bhari kaam (Blender, APK, window wali game) ek waqt mein ek, `flock /tmp/godot.lock` ke sath.
- User laptop par khelte hain to asli saves `~/.local/share/godot/app_userdata/My Game` mein hain: game band karne se pehle copy lo (`build/laptop_saves_0101b`), jagah kabhi na khoye. Game window se hatte hi pause aur save hoti hai.
- Purani APK, copy ya folder mat hatao jab tak user na kahe ke project mukammal hai.

## Phone par (Pixel 7a, nayi APK ke sath)
Landslide, barf, 4X4 stand aur horn: folder `/home/fahad/games/my-game-mountain` (branch `mountain-road`, commit nahi hua), `car-feel` ka SIMULATOR aur naya HUD bhi us mein mila hua hai.
- [ ] LONG DRIVE, Mansehra se aage: band sarak, machine ka kaam (50 s), phir ek lane khulna; samne se girte patthar; FPS. Ab har drive mein alag jagah aur kam (poore 160 km mein aam taur par 12 landslide, 3 band sarkein; toofan din mein ek; beech mein aane wali gaari ek ke baad 2-5 minute nahi): ginti theek lagti hai ya nahi?
- [ ] Battakundi se upar barf: phislan kaisi lagti hai (SHAHEEN aur SEHRA), toofan, FPS
- [ ] 4X4 STAND: gaari badalna aur apni wapas lena
- [ ] Sarak ka kaam (Mansehra se aage, poori drive mein aam taur par 3): door se nazar aana, khuli lane mein guzarna, traffic ka bari bari aana, cone aur barrier girana, bulldozer ki awaaz, raat, FPS
- [ ] Kharab sarak (Mansehra se aage): jhatka, awaaz, vibration theek lagte hain ya zyada
- [ ] Barf ke mor: SHAHEEN aur 4x4 ab mudti hain (`SNOW_GRIP` 0.8)
- [ ] Naye GAS/BRAKE, indicator aur HORN ki jagah: angoothe ko aasan
- [ ] HORN: button tak ungli, awaaz, beech mein aane wali gaari ka hatna
- [ ] arrow chhorne par gaari seedhi hoti hai: SHAHEEN, BAAZ R, MUSCLE GT, ENGINE STAGE 3
- [ ] naye buttons (asli pedal, lever, gol nishan; GAS daayen, BRK us ke baayen, REV lever us ke baayen): har mode mein ungli pohanchti hai, bike aur INSIDE view mein nazar saaf hai
- [ ] LONG DRIVE > SIMULATOR ON: steering wheel, GAS / BRK pedal (aadha aur poora), GEARS MANUAL ke + / -, ungliyan ek doosre se na takrayen, FPS. Pixel par `build/junoon_hud_0101.apk` lagi hai (commit nahi hua)
- [ ] INSIDE view: switches wali button (9 khane) se LIGHTS, WIPER, WINDOW, TRACTION, ENGINE: haath ja kar dabata hai; HORN dabaye rakho; barish mein wiper khud; AUTO mein gear ki chhari par haath; FPS. APK `build/junoon_both_0101.apk`
- [ ] CRUISE ke +10 / -10: ungli aasani se pohanchti hai, GAS ya arrow par ghalti se nahi lagti
- [ ] TRACTION ON aur OFF ka farq mor mein (MUSCLE GT), geeli sarak aur kachay par
- [ ] gaari ka ehsaas: brake par naak, gear ka jhatka, vibration ki taqat (SETTINGS mein VIBRATION)
- [ ] LONG DRIVE, Mansehra se Babusar Top: chalana, nazara, raat, FPS
- [ ] FPS kabhi nahi naapa: Naran wala hissa; ISLAMABAD se HUNZA ke shehron ki nayi sajawat; TRAFFIC HIGH; desert ka toofan
- [ ] GAS ka chhoot jana (hatheli): ek lambi drive
- [ ] bikes: shakal, awaaz, mor
- [ ] 21 gaariyon ki asli engine awaaz, aur andar ka view (19 cabin): user ki raaye
- [ ] van ko aahista dhakka (TRAFFIC ON, gas dabaye rakho): chhoot jati hai

**Do phones** (dono par ek hi APK, `Room.VERSION` 17)
- [ ] race aur FREE ROAM: host ka SKY aur jagah (14 jagahein), dost ka baad mein JOIN, naam aur faasla, nishan, GO TO, takkar, nikalna aur wapas aana
- [ ] FREE ROAM kamzor phone par: teeno ilaqe bane hon to RAM aur FPS

**iPhone:** 30 December wali build hai (aaj ka kaam us mein nahi). Muft Apple ID par 7 din chalti hai: 2027-01-06 ke qareeb iloader se dobara lagani hogi, app hataye baghair.

## Abhi khuli khamiyan
- [x] **Redmi Note 9: LONG DRIVE khulte waqt game band, theek ho gaya** (2027-01-01). Wajah: GRAPHICS LOW par Islamabad 20,528 MultiMesh ka tha; engine un ke buffers ki fehrist (56 byte har ek) render thread ke 1 MB stack par rakhta hai. Ab LOW par 40 m ke khaane mein ek hi qism ke darakht (`fantasy_trees.gd` `_kind`): 10,480. HIGH waisa hi (3,866). Redmi par wahi drive (Islamabad -> ABBOTTABAD) 20:57 par khuli, 28 FPS; khari gaari, lambi drive abhi baqi. Test: `tests/pieces_test.gd`. Log `my-game/build/redmi_0101_2041.log`.
- [ ] GPU crash, Redmi Note 9: nahi aaya (GPU TEST app, registan, 4 x 285 s, 2027-01-01 20:09-20:28). Sirf registan; baqi jagahein nahi dekhin.
- [ ] GPU crash, **Pixel 7a: abhi khula**. Engine ki sada gendon par bhi aaya (8 mein se 1 start, 2027-01-01 20:04), yani hamari game ke baghair bhi: shak Pixel ke driver ya us khaas phone par. Sab azmaishein `docs/GAME_PLAN.md` 1.6. Aakhri game wala: 2027-01-01 16:46, `build/crash_0101_1646.log`
- [x] Crash par LONG DRIVE ki jagah zaya nahi hoti: har 10 s save (`main.gd` `_save_drive`; pehle sirf pause aur nayi jagah par). Islamabad shehar ke andar abhi nahi: wahan crash ho to drive shuru se. Test: `tests/menu_test.gd`
- [ ] `scripts/city_light.gd:139`: lamp ki roshni ke naqshe ke kinare par ek pixel bahar parhta hai; log mein ERROR, game nahi rukti (2027-01-01, LONG DRIVE)
- [ ] bikes par REV asli brake se tez rokta hai (100 km/h se 17-20 m, brake 28-29 m)
- [ ] `CARS` ki row 23 "BMW S 1000 RR" asli company ka naam hai: store par dalne se pehle badalna hoga
- [ ] SHAHANSHAH GT 216 km/h par shehar ke fawware ke island par chadhe to ulat jati hai (test `city walls`)
- [ ] northern road: ek nazare mein 755 draws, had 600; chhoti ghaas aur patthar 140-180 m par achanak aate hain

## Kamzor phone (Redmi), GRAPHICS LOW: ruka hua kaam (2026-12-27)

Numbers us din ke hain; us ke baad game bohat badli hai, pehle nayi APK se dobara naapo.

Redmi (Mali-G52, 60 Hz), GRAPHICS LOW, valley sample 205 se 12 s, 87 km/h, TRAFFIC OFF. "Der wale" = 41 ms se lambe frames:

| | 480 lines | 600 | 720 |
|---|---|---|---|
| pehle | 48-55 % | nahi naapa | nahi naapa |
| ab | 4-19 % | 31-43 % | 63 % |

- [x] **0. Redmi par nayi APK:** `junoon_both7_0101.apk` lagi (2027-01-01 20:55). Purani saves ka backup `my-game/build/phone_saves_redmi_0101/`.
- [ ] **1. Phir user se poocho** ke Redmi par ab kaisa lagta hai.
- [ ] **2. 480 par 5 % se kam.** `TONE_MAPPER_FILMIC` (ACES ki jagah, sirf LOW par) 2 ms bachata hai: khaanon wale fix se pehle is ke sath 3-5 % tha. Rang pheeka hota hai; exposure 1.1, white 2.5, contrast 1.18, saturation 1.15 ACES ke qareeb laga (sirf laptop par dekha). User ko tasveer dikha kar lagao.
- [ ] **3. Processor ka hissa** (chalte hue har frame, ms): physics 5-9, draw 5, HUD 2-4, scripts 2-3. `Gfx.high()` har dafa file parhta hai: `_process` mein mat bulao.
- [ ] **4. Phir 540/600 lines** (`Gfx.lines()`). 480 -> 600 ka kharch 5-7 ms hai. FSR Mobile renderer par chalta hi nahi.
- [ ] **5. Shehar, FALCON PASS, desert aur northern road** Redmi par bilkul nahi naape. Shehar aur desert ke darakht alag code se hain.
- [ ] **6. Khulne ke 27 s**: ~13 s poora naqsha banta hai. Tajweez: pehle menu, naqsha peeche. User ne abhi haan nahi kaha.

Azma kar chhora (dobara mat karo): pattiyon ki sasti roshni, anisotropic band, hawa band, ek taraf ki pattiyan (har ek 0-1.3 ms); fog aur aasman ki parchhai band (0); sooraj ko rokna (0.5 ms); FPS ki had 31 ya baghair had (farq nahi).

**Naapne ka tareeqa** (`my-game/build/fps_probe`, git mein nahi): `gputest.gd` alag app "GPU TEST" (com.example.gputest) mein autoload hota hai, `build.sh` APK banata hai, `trial.sh` lagata aur natija parhta hai. In mein scratchpad ke raaste likhe hain: pehle badlo. Kharch `RenderingServer.force_draw(false)` se naapo: screen ki 60 Hz dhadkan aam naap mein farq chhupa deti hai. On/off baari baari karo, phone garam hone se numbers khisakte hain.

## Commands
- Tests: `docs/PENDING_TESTS.md`.
- APK (kaam wale folder se, har dafa naya naam): `flock /tmp/godot.lock env ANDROID_ADB_SERVER_PORT=5039 godot --headless --path . --export-debug Android /home/fahad/games/my-game/build/<naam>.apk`. Port na do to wireless adb band ho jata hai.
- Install: phone par HOME dabao, saves ka backup `adb exec-out run-as com.example.mygame tar c files > <folder>/files.tar`, phir `adb install --no-incremental -r <apk>`. Kabhi uninstall ya clear mat karo.
- Phone wireless: `adb connect 192.168.18.121:5555` (phone restart ho to USB se `adb tcpip 5555` dobara).
- FPS: `adb shell dumpsys SurfaceFlinger --timestats -enable -clear`, phir `-dump`, `SurfaceView[com.example.mygame` layer ka `averageFPS`. TRAFFIC OFF aur phone ki ek hi had (45, 60, 90) par muqabla karo.
- Laptop par game: `flock /tmp/godot.lock godot --path /home/fahad/games/my-game-naran`.
