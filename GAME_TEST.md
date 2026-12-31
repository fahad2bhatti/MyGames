# Game test: jo abhi baqi hai

Jo kaam ho jaye us ki line yahan se hata do. FAIL ho to line rehne do aur sath likh do kya hua.

Likha: 2027-01-01 raat 2:30 baje. Laptop ke tests: `docs/PENDING_TESTS.md`. Poora plan: `docs/GAME_PLAN.md`.

## Nayi session: yahan se shuru karo

**Haal:** sab kuch `main` mein hai (`1c58b23` + ye file), GitHub par NAHI: `git push` user ke kehne par. GitHub par `13a265d` hai.

**Aaj `main` mein aaya** (kaam `/home/fahad/games/my-game-naran`, branch `car-feel` mein hua)
1. LONG DRIVE ab Abbottabad se aage: Mansehra, Balakot, Kaghan, Naran, Babusar Top (kul 332 km) (`b4753c1`).
2. Gaari ka ehsaas: naak dabna, gear ka jhatka, sarak ke jor, phone ki vibration (`fa44fbf`, `scripts/feel.gd`).
3. Steering chhorne par gaari ab seedhi hoti hai; pehle SHAHEEN, BAAZ R aur MUSCLE GT mudti aur jhuki rehti thin (`e024bfd`).
4. Cruise ke +10 / -10 aur TRACTION ON/OFF (`1c58b23`).

User ne 3 aur 4 laptop par 15 minute chalaye (85 se 142.7 km, SHAHEEN) aur commit karwaya. Phone par ye dono abhi nahi: Pixel par `build/junoon_feel2_0101.apk` hai (sirf 1 aur 2).

**Kal yahan se shuru (user ne 2027-01-01 ko chuna)**

Pehle 5 minute: laptop ke tests ka nateeja (`docs/PENDING_TESTS.md`), nayi APK Pixel par (saves ka backup pehle).

*A. Pahari sarak, jaisi Pakistan mein aksar hoti hai*
- [ ] **Landsliding:** pahar se gire patthar, malba aur mitti sarak par; aadhi sarak band, gaari bach kar nikle
- [ ] **Barf:** sarak par aur kinaron par barf, barf girna
- [ ] **Sarak ka kaam:** ek taraf band, cone, barrier, boards, bulldozer aur loader, mazdoor, kachi sarak ka tukra

*B. Multiplayer: dost ke sath yahi sab*
- [ ] dost usi sarak par sath chalein, aur landslide, barf aur sarak ka kaam dono phones par ek hi jagah aur ek jaisa ho

Abhi game mein kya hai (2027-01-01 ko code mein dekha):
- Landslide aur sarak ka kaam kahin nahi.
- Barf girna (`weather.gd` SNOW) sirf NORTHERN ROAD par; Naran, Babusar aur Hunza mein barf sirf pahar ke rang mein hai (`pak.gd` `snow`).
- Gaari se tootne ya lurhakne wali cheezein: `city_props.gd` `_meet` (cone bani hui hai), `desert_props.gd` `BREAK`. Wahi istemal karo.
- Bulldozer, roller aur dumper bane hue nahi: naye model chahiye. Traffic ka `loader` loader rickshaw hai, `truck` art truck (`models/traffic_cars.py`).
- LONG DRIVE multiplayer mein nahi. FREE ROAM ki 14 jagahon mein NARAN, BABUSAR TOP, HUNZA, PASSU hain (`net_tracks.gd` `NAMES`).
- Jo cheez sab phones par ek jaisi honi ho us ki jagah aur waqt sirf naqshe aur `main.hour` se nikalo (jaise desert ka toofan `_front()`), alag paigham nahi. Paigham badle to `Room.VERSION` barhao.

Shuru karne se pehle user se poocho:
1. Patthar chalte hue saamne giren, ya pehle se gire hon, ya dono?
2. Barf par gaari phisle? Ab tak mausam sirf nazar aur awaaz hai, tyre ki pakar nahi badalta.
3. Kaun si sarak: LONG DRIVE ka Naran-Babusar hissa, ISLAMABAD TO HUNZA, ya NORTHERN ROAD? FREE ROAM mein LONG DRIVE bhi chahiye?

**Us ke baad:** LONG DRIVE ka teesra hissa (Chilas, Gilgit, Hunza, Passu); motorway par ghane darakht, asphalt ki daraarein, sarak se kachay par utarna. `git push` ka user se poocha hai, jawab baqi.

**Kahan kaam karna hai**
- `/home/fahad/games/my-game-naran` (branch `car-feel`, `main` ke barabar): tests, tasveerein aur APK yahin se.
- `/home/fahad/games/my-game` (branch `main`): yahan user ki apni bina commit ki files hain (`.blend`, `renders` waghera): mat chhero. Import yahan `.blend` files par ruk jata hai, is liye test aur APK yahan se nahi.
- `main` mein milana: `my-game` mein `git merge --ff-only car-feel`. Na mile to doosri session `main` badal chuki hai: pehle kaam wale folder mein `git merge main`.

**Yaad rahe**
- Laptop 7 GB hai: bhari kaam (Blender, APK, window wali game) ek waqt mein ek, `flock /tmp/godot.lock` ke sath.
- User laptop par khelte hain to asli saves `~/.local/share/godot/app_userdata/My Game` mein hain: game band karne se pehle copy lo (`build/laptop_saves_0101b`), jagah kabhi na khoye. Game window se hatte hi pause aur save hoti hai.
- Purani APK, copy ya folder mat hatao jab tak user na kahe ke project mukammal hai.

## Phone par (Pixel 7a, nayi APK ke sath)
- [ ] arrow chhorne par gaari seedhi hoti hai: SHAHEEN, BAAZ R, MUSCLE GT, ENGINE STAGE 3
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
- [ ] FRAME RATE 90: app se bahar ja kar wapas aane par 60 ya 45 ho jata hai (`gfx.gd` `ask_rate`, 2026-12-29)
- [ ] GPU crash (DEVICE_LOST, Pixel): wajah nahi mili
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

- [ ] **0. Redmi par nayi APK lagao:** `my-game/build/junoon_low.apk` tayyar hai, lagi nahi (phone cable se nikal gaya tha). Pehle saves ka backup. Us par abhi `junoon_fastload.apk` hai, jis mein LOW wala naya kaam nahi.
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
