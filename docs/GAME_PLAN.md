# Game Plan

Tareeqa: upar se neeche, ek waqt mein ek step. Step poora ho to `[x]` lagao, neeche "Progress log" mein ek line likho, commit karo.
**[AAP]** = faisla ya kaam jo sirf Fahad kar sakta hai.

Tarteeb ki wajah: pehle physics (baqi sab is par khara hai), phir game ka flow, phir race, phir release, aur multiplayer sab se aakhir mein. Release pehle offline hogi; multiplayer update mein aayega.

---

## Phase 0: Safai

- [x] **0.1 Baseline**
  - `tests/run_all.sh` chalao, natija Progress log mein likho.
  - Done: sirf CLAUDE.md wale maloom failures hon.
- [ ] **0.2 `addons/terrain_3d` hatao** (39 MB, kahin istemal nahi hota)
  - Pehle grep se dobara confirm karo, phir folder hatao.
  - Done: import mein error nahi, dono maps ke tests pehle jaise.
- [ ] **0.3 [AAP] Blender files ka backup**
  - `.blend` files repo mein nahi hain. Google Drive ya private repo mein rakhein; kho gayin to track aur cars dobara banani parengi.

## Phase 1: Physics mukammal

- [x] **1.1 Do purane test failures**
  - Kick: 40 m/s^2 se upar ke kick ki asli wajah dhoondo (jagah, contact, slope), phir theek karo.
  - Swerve test: car ruk jaye tab bhi "ok" aa sakta hai. Test ko sakht karo: aakhir mein speed 80 km/h se upar ho. Test aisi jagah se ho jahan swerve road ke andar rahe.
  - Done: sab cars, dono maps PASS.
- [x] **1.2 Har car ka apna spec (sirf dhancha, feel same)**
  - `CARS` ki array rows ko named keys wali Dictionary banao: `name, model, paint, wheel_f, wheel_r, mass, force, top_kmh, grip_front, grip_rear, gravel_grip, downforce, steer, brake`.
  - Purani constants (`MAX_FORCE`, `MAX_STEER`, `downforce`, 3.5/5.0 friction, 0.6 gravel) spec se aayein. `main.gd` mein jahan `CARS[..][0]` hai wo bhi badlo.
  - Pehle sab cars ko aaj wali values do.
  - Done: test numbers pehle jaise. Yani refactor ne feel nahi badla.
- [x] **1.3 Har car ki alag feel**
  - Ye targets shuruati hain, phone par chala kar badlenge:

  | Car | 0-100 | Top km/h | Kirdar |
  |---|---|---|---|
  | F1 x3 | 2.2 s | 290 | Sab se zyada grip, gravel par sab se kamzor |
  | SAPPHIRE | 2.8 s | 270 | Tez, balanced |
  | STREET COUPE | 4.0 s | 220 | Aasan, maaf karne wali, naye player ke liye |
  | JDM DRIFT | 3.6 s | 230 | Peeche kam grip, control ho sakne wali slide |
  | MUSCLE GT | 3.2 s | 250 | Bhari, zor daar pickup, mor mein mushkil |
  | WRC RALLY | 3.4 s | 210 | Gravel par sab se behtar |
  | SHAHEEN V12 | 2.6 s | 282 | Wedge hypercar, mor mein sab se tez road car |
  | SULTAN W16 | 2.4 s | 298 | Bhari grand tourer, top speed sab se zyada, road cars mein sab se tez pickup |
  | SEHRA 4X4 | 4.6 s | 176 | Bhari safar wali gaari: pakki sarak par sust mor, ret par lagbhag utni hi grip |
  | BAGOLA BUGGY | 3.4 s | 190 | Halki, khuli; ret par sab se zyada grip |

  - Teeno F1 sirf rang mein alag hain, physics same.
  - Gear/RPM table (`SPEED_SHIFTS`) top speed ke hisab se scale ho.
  - Test mein har car ka 0-100 aur top speed uske target se check ho (10% tak farq theek).
  - Done: sab PASS, aur har car se autopilot 222 s mein 10 gates poore kare.
- [ ] **1.4 Tootne wale poles**
  - White `Posts` hata diye (2026-12-22). `Lamps` ek hi bara mesh hai: har pole ko alag collider do.
  - 40 km/h se tez takkar: pole gire ya ghayab ho, car ki 10-20% speed jaye. Dheemi takkar: car ruke.
  - Restart par poles wapas aayein. Trees aur Rocks waise hi sakht rahein.
  - Done: test mein 125 km/h par pole se takra kar car 90+ km/h par chalti rahe.
- [ ] **1.5 [AAP] Phone par feel check**
  - Har car 3 minute, dono maps. Har car ke liye likhein: steering tez/dheemi, grip zyada/kam, brake, kya bura laga.
  - Claude in notes se values badle. Aap "theek hai" kahein to physics lock.
- [ ] **1.6 Phone par GPU crash (Pixel 7a, `VK_ERROR_DEVICE_LOST`)**
  - Wajah abhi maloom nahi. 11 crash, ausatan 51 minute khelne par ek; is liye thori der crash na aana saboot nahi.
  - 12wa crash 2027-01-01 15:24 (`junoon_mountain3_0101`, Naran, gaari khari thi, khulne ke taqreeban 1 minute baad): GPU fault, aakhri breadcrumb `OPAQUE_PASS`. Log `my-game/build/crash_0101_1524.log`. Us se pehle wala APK usi jagah 15 minute baghair crash chala.
  - 13wa 2027-01-01 16:46 (`junoon_both5_0101`, HUNZA, raat, khulne ke 5 minute baad; us se pehle 5 naqshe badle thay): wohi breadcrumbs (`OPAQUE_PASS`, `BLIT_PASS`, `UI_PASS`). Log `my-game/build/crash_0101_1646.log`.
  - `tools/phone_drive` ka APK `CRUMBS=1` ke sath banao: lambi drive khud chalti hai aur crash par asal pass ka naam milta hai.
  - `tools/crash_test/build.sh` alag app "GPU TEST" banata hai. `run.sh` isay khud chalata hai, `listen.sh` user ke khelte waqt log leta hai.
  - 2027-01-01: `tools/crash_test/vkshim.c` us din tak engine ki calls pakarta hi nahi tha (sirf `vkCreateDevice`): December ke `vkidle`, `vkbarrier`, `vknofree` ke nateeje radd hain. `vkrobust` ka nateeja theek hai (crash phir bhi hua). Ab har call pakarta hai, aur crash par batata hai ke us kaam mein chip ne pehli dafa kya banaya (`shim WORK`).
  - 2027-01-01, khud chalne wali drives (`trial.sh`, LONG DRIVE l13, 100.5 km se): aam haalat mein taqreeban har 190 s par ek crash, sab se zyada app khulne ke pehle 100 s mein (December aur aaj ki 129 runs: 15-100 s mein har 197 s par ek, 160 s ke baad har 771 s par ek).
  - **Kya ban raha hai us se farq nahi parta.** Crash hua: saari MultiMesh chhupa kar (`hide=MultiMeshInstance3D`, 35 s), paas ke darakht chhupa kar (`near`, 2.5 s), door ke (`cards`, 10 s), baghair MultiMesh (`alone apart`, 65 s), baghair UI (December `d_noui`, 98 s), aur sirf menu mein jahan duniya ban hi nahi rahi thi (us waqt bug report bhi chal rahi thi). Pehle likha tha ke MultiMesh chhupane par crash nahi aata: wo 932 s ka ittefaq tha.
  - Ye bhi wajah nahi: paani, darakht ka shader (`plain`), parosi jagah ka thread (`alone`), har submit ke baad intezar (`vkidle`), kuch wapas na karna (`vknofree`; engine apne bare memory block ke tukre phir bhi dobara deta hai), ek draw mein kam copies (`vkone`, `vkone=1`), clock (251 MHz par bhi), tyre ke nishaan (crash ke waqt khamosh), akela bojh (637 hazaar corners par bhi crash, 1750 hazaar par nahi).
  - Engine ke kaam ki tarteeb bhi wajah nahi: `vkfull vkbarrier vkidle vkserial vknofree` sab ek sath (har pass alag, har submit ke baad intezar, kuch mitaya nahi) par bhi 80 s mein crash.
  - Shader cache bhi wajah nahi: `vknocache` (driver ke paas koi cache nahi, na parha gaya) par 3 s mein crash. Memory ki tangi (`vkhog=600`, har aadhe second 600 MB) crash ko jaldi nahi bulati: 2 x 60 s zinda.
  - **Crash hamari game ke baghair bhi aata hai.** 2027-01-01 19:47-20:04, `gt_shim.apk` par `plain` (engine ki 150 gendein, aasman, saaya; game ka scene mitaya hua): 7 x 140 s zinda, aathvin start mein 52 s par wahi fault (`0x10001`, `OPAQUE_PASS`). Yani taqreeban har 1000 s par ek, game mein har 197 s par ek: game use zyada bulati hai, paida nahi karti. Is APK mein project ki settings (MSAA 2x waghera) aur shim phir bhi hamare hain.
  - Redmi Note 9 (Mali-G52, Android 12) par crash nahi aaya: GPU TEST `auto map=desert`, 4 x 285 s, 2027-01-01 20:09-20:28. Isi drive par Pixel har 241 s mein ek dafa girta tha. Yani shak Pixel ke driver (r54p3, Android 17) ya us khaas phone par; Redmi 30 FPS aur GRAPHICS LOW par tha, is liye poora saboot nahi.
  - Baqi sawal: Pixel ka driver ya ye khaas phone? Jawab: doosra Pixel 7a, Android ki nayi update, ya Pixel par baghair Godot ke koi 3D app.
  - `gt_shim.apk` mein `plain` hukm hai (sirf engine ki gendein); phone par purana GPU TEST ho to wo ise jaanta nahi aur game hi chala deta hai: pehle log mein "GPUTEST plain scene" dekho.
  - Kernel ka record (`kernel.sh <naam>`, crash ke ek do ghante andar): aaj ke 16 aur December ke 3 fault sab "memory is not mapped" READ hain, hamesha rangne wale hisse ke shuru mein (`plr`, `scm`, `vl`, `fsdc`, ek load/store), chip ke 6 alag core par, aur pate kachra hain. Yani chip ki apni draw list wali memory parhe jane tak badal chuki hoti hai.
  - Khronos validation (`VALID=1 build.sh`, `LAYER=... checked.sh`) phone ke driver par 2 x 60 s: drive ke dauran koi ghalti nahi. Laptop par sync check: sirf ek buffer ki frame se frame likhai (`vkidle` isay rokta hai, phir bhi crash). Android malloc checker: crash se pehle chup.
  - Engine ki tikon ginti (`RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME`, `budget_test.gd` isi par hai) LOD wale mesh ki MultiMesh ko EK copy ginti hai (`render_forward_mobile.cpp:2342`): l13 par 161-178 hazaar batati hai, asal 440-580 hazaar hain (`shim corners` / 3).
  - 2027-01-02, 01:03-03:40, kya koi setting crash rokti hai? **Koi nahi.** Pixel, `trial.sh`, LONG DRIVE l13, har drive nayi shuruaat (`my-game/build/phone_drive/trials.txt`, `plan_0102*.sh`). Dono Vulkan apps (`drivetest14`, aur wohi `_shim` ke sath) mila kar:
    - jaisi game hai (HIGH, 900, tez FPS): 9 drives, 960 s, 1 crash (80 s par).
    - HIGH, 900, NORMAL FPS: 10 drives, 1055 s, 1 crash (65 s par).
    - LOW, 720, 30 FPS: 22 drives, 3405 s, 1 crash (90 s par). Shayad kam, sabit nahi: us raat sab kuch kam gira (1 Jan ko usi app se `_shim` ke baghair har 291 s par ek), aur 3 crash se farq nahi nikalta.
    - OpenGL (`GL=1 build.sh`, `drivetest15_gl.apk`): 18 drives, 1951 s, 1 dafa tasveer 80 s par hamesha ke liye jam (`eglSwapBuffers failed: EGL_BAD_ALLOC`). `trial.sh` ab jami hui tasveer ko `FROZEN` likhta hai.
    - 02:09-02:33 ki `L_*` drives OpenGL par thin, naam ke ulat (app badli nahi thi). `plan_0102b.sh` ab har drive ke baad log se app pehchanta hai.
    - Phone khud 26 Dec ko kernel panic se restart hua tha (`ro.boot.bootreason`); crash se talluq maloom nahi.
  - Agla qadam: `run.sh sky crumbs 300 s_sky`, phir `s_shadow`, `s_decal`, `s_mm`, `s_ui`, `s_smoke`, `s_resize`, `s_reload` ek ek kar ke. Jo jaldi crash kare, usay band kar ke tasdeeq.
  - Done: wajah saboot ke saath maloom ho, aur ilaaj ke baad phone par lambi drive mein crash na aaye.

## Phase 2: Game jaisa flow

- [x] **2.1 Main menu**: abhi game seedha drive mein khulta hai. STORY, FREE DRIVE, GARAGE, SETTINGS. Nayi file `scripts/menu.gd`; `main.gd` ko aur bara mat karo.
  - Done: menu se har jagah ja kar wapas aa sakein, Android back button kaam kare.
- [x] **2.2 Garage**: car ghoomti hui, naam, 4 bars (speed, pickup, grip, gravel) spec se nikle. Pause menu se CAR button hatao.
- [ ] **2.3 Settings**: steering (buttons / tilt), sensitivity, engine aur effects ki alag volume, GFX HIGH/LOW, FPS dikhao/chhupao (default chhupa).
  - Done: app band kar ke kholne par settings yaad rahein.
- [ ] **2.4 Pehli dafa ka tutorial**: Chapter 1 mein 4 chhote hints (gas, steer, brake, gate). Sirf ek dafa.
- [ ] **2.5 [AAP] Phone test**: 2-3 doston ko baghair samjhaye dein. Jahan atkein wo likhein.

## Phase 3: Asli race

Story mein Sheru rival hai, lekin game mein koi doosri car nahi. Chapter 6 abhi sirf 3 laps poore karne par jeet deta hai.

- [ ] **3.1 Ek AI car circuit par**: `tests/drive_test.gd` ke autopilot wali logic se. Input player ke keyboard/touch se bilkul alag ho.
  - Done: 3 laps bina phanse poore kare.
- [ ] **3.2 3-5 AI cars**: alag speed, player aur ek doosre se bachein, phans jayein to respawn. Phone ke liye sasti hon (door ho to saada physics).
  - Done: phone par FPS target 1.5 wale level se zyada na gire.
- [ ] **3.3 Race system**: 3-2-1 countdown, position (1/6), minimap par sab cars, result screen.
- [ ] **3.4 Chapter 6 theek**: Sheru se pehle finish karo to jeet, warna dobara. Goal ka text bhi badlo.
- [ ] **3.5 Inaam aur unlock**: chapter/race se coins, coins se cars. Shuru mein RED ARROW aur STREET COUPE khuli. Sab kuch khel kar mil sake.

## Phase 4: Polish

- [ ] **4.1 Performance**: phone par dono maps ka FPS naapo. HIGH mein 45+, LOW mein 55+ target. Pehle naapo, phir jo sab se bhari ho wahi theek karo.
- [ ] **4.2 Sound**: car type ke hisab se engine ki alag awaaz, takkar, tyre, menu music (license check).
- [ ] **4.3 Graphics**: ek waqt mein ek cheez (pehle road, phir darakht/gaon, phir pahar). Har badlao ke baad FPS dobara.
- [ ] **4.4 [AAP] Naam aur icon**: "My Game" ki jagah asli naam ("Junoon Road"?). Play Store par search kar ke dekhein ke koi aur use na kar raha ho.

## Phase 5: Play Store

- [ ] **5.1 [AAP] Package name**, jaise `com.fahadapps.junoonroad`. **Publish ke baad kabhi nahi badalta.** `com.example...` Play Store accept nahi karta.
- [ ] **5.2 Export setup**: package name, app name, version code/name, launcher icons, Gradle build, AAB, arm64 + armv7 (purane phones chahiye hon to). Play Console ka mojooda target API requirement docs se check karo, andaza mat lagao.
- [ ] **5.3 [AAP] Upload keystore**: khud banayein, password Claude ko na dein, 2 jagah backup rakhein.
- [ ] **5.4 Signed AAB**: phone par install kar ke story 1 se 6 tak poori khelein.
- [ ] **5.5 Store page**: 512 icon, feature graphic, screenshots, description, privacy policy, Data safety form (offline game mein jo sach ho wahi likhein).
- [ ] **5.6 [AAP] Internal testing**, phir production.

## Phase 6: Multiplayer (release ke baad)

Shart: 1.5 ho chuka ho aur physics lock ho.

- [ ] **6.1 [AAP] Faisla**: pehle same Wi-Fi (server ka kharcha nahi) ya seedha online (server/relay chahiye, mahana kharcha). Mashwara: pehle same Wi-Fi, 2 players.
- [ ] **6.2 Tayyari**: car ka input, physics aur dikhawa alag karo, taake doosre player ki car sirf network se chale. Single player ke tests same rahein.
- [ ] **6.3 Same Wi-Fi, 2 cars**: Godot ENet. Har phone apni car khud chalaye, position/speed/steer 20 dafa per second bheje, doosra phone use smooth kare.
  - Done: ek computer par 2 instances, 100 ms delay aur 2% packet loss ke sath car jhatke na mare.
- [ ] **6.4 Lobby**: host/join, naam, car, READY, ek sath countdown.
- [ ] **6.5 Race sync**: laps, finish, disconnect. Cars ki aapas mein takkar pehle version mein band (ghost), baad mein halki. (Takkar 2026-12-24 ko lag gayi.)
- [ ] **6.6 Online**: 6.3-6.5 pakke hon tab hi. Pehle services aur kharcha compare karo, user faisla kare.

---

## Faislay
(tareekh, faisla, wajah)

## Progress log
(tareekh, step, natija, kya baqi)
- 2026-12-22, 0.1: 15 mein se 14 test PASS. FAIL sirf MUSCLE GT / open swerve (maloom). RED ARROW / open ka kick is dafa nahi aaya. 1.1 ke liye: JDM DRIFT (5) aur WRC RALLY (7) bhi open swerve mein 0 km/h par ruk jati hain, lekin test "ok" deta hai.
- 2026-12-22, 1.1: 16/16 PASS (6 cars, dono maps). Asli wajahein: road khiski hui, chhupi hui doosri zameen, tyre grip 3x zyada, steering ka jhatka, narm springs. Swerve test ab 80+ km/h aur road ke andar rehna mangta hai; button ke pulse 0.5 s se 0.25 s kiye, warna 5 m road par koi bhi car bahar jati hai. Grip sab cars ki abhi same; 1.2/1.3 baqi. Khambe se takra kar car ab bhi ruk jati hai (1.4).
- 2026-12-22, 1.2: `CARS` ab named settings hai (`BASE` + har car ka farq). 16/16 PASS, sab numbers pehle jaise. `top_kmh` abhi 400 hai, yani koi had nahi; asli values 1.3 mein.
- 2026-12-22, 1.3 (jaari): STREET COUPE tayyar: 0-100 3.87 s, top 223 km/h, 17/17 PASS. Springs bhi ab har car ki apni (`spring`). Baqi: JDM DRIFT, MUSCLE GT, WRC RALLY, SAPPHIRE, F1.
- 2026-12-22, phone feedback: steering 3 dafa tez ki (user RED ARROW chalata hai). Yaw limiter, ghoomne ka wazan aur camera ka lag theek; F1 ki apni grip (2.2/2.4). Ghar thos, jheel se respawn. 17/17 PASS.
- 2026-12-22, 1.3 (jaari): JDM DRIFT tayyar: 0-100 3.52 s, top 233 km/h. Poora steering 0.3 s daba kar rakho to slide 23-32 deg par rukti hai, chhorne par seedhi (`drift`). 110 km/h se upar slide kam, 140 par band. Baqi: MUSCLE GT, WRC RALLY, SAPPHIRE, F1.
- 2026-12-22, 1.3 (jaari): MUSCLE GT tayyar (numbers GAME_PLAN target ke 10% ke andar, `drive_test` TARGETS). 1650 kg; gas chhor kar saaf mor, mor mein poori gas par peecha nikalta hai. `grip_rear` 1.6 par slide 130+ par 2.5 s tak seedhi nahi hoti thi, is liye 1.65. Baqi: WRC RALLY, SAPPHIRE, F1.
- 2026-12-22, 1.3 (jaari): WRC RALLY tayyar. Bajri par road ki 95% aur ghaas par 80% grip, doosri cars se 20%+ behtar (test: "best car on gravel"). Baqi: SAPPHIRE, F1.
- 2026-12-22, 1.3 (jaari): SAPPHIRE tayyar: 0-100 2.80 s, top 271 km/h, grip pehle jaisi. Baqi: F1 x3.
- 2026-12-22, 1.3 mukammal (code): F1 x3 top 290 ke target par. Asal gate race autopilot se: sab 8 cars 10 gates 133-145 s mein (had 222 s), ghari kabhi 41 s se neeche nahi gayi. Feel phone par user check karega (1.5).
- 2026-12-22, road_fix.patch milaya: valley road par guardrail (centreline se 8 m, bridge par 6 m), 5 m neeche girne par respawn, `barrier_test` aur `ground_test`. Purana tanh yaw limiter aur bridge neeche karna nahi liya. run_all 19/19 PASS. Khambe ab railing ke peeche hain: 1.4 ki zaroorat dobara dekhni hai.
- 2026-12-22, phone feedback: tez speed par peecha road mein dhansta tha (RED ARROW 291 km/h par 15.6 cm; downforce springs dabati hai). Ab sirf nazar aane wali body uthti hai (`ride` + downforce), physics same; test "body stays above the road". 4.2 ka code hissa: `scripts/sound.gd`, sab awaazein code se, 6 alag engines; "tik tik" loop ke jor se tha (`sound_test`).
- 2026-12-22, phone feedback: MUSCLE GT aur WRC RALLY sab se achi lagin (feel aur awaaz), waise hi rakhin. Baqi: engine ka 2-5 kHz shor 8-13 dB kam (`soft`), steering tez (COUPE/JDM 200 km/h par 24 -> 45 deg/s, F1 50 -> 60); `TURN_MAX` 260+ par mor tootne se rokta hai.
- 2026-12-22, traffic (user ki farmaish): valley road par 10 gaariyan (truck, rickshaw, cars) dono taraf; lane, faasla aur khari car ka khayal rakhti hain, takkar par asli physics body ban jati hain. `traffic_test`: 18 takkar, respawn, aur traffic mein 10 gates.
- 2026-12-22, mausam (user ki farmaish): baarish, dhund, raat, headlights; `weather_test`. Bugs: gate aur lap ki ghari ab gas se chalti hai (girne/khisakne se nahi), menu ki top speed asal ke barabar.
- 2026-12-22, close pass points (user ki farmaish): traffic ke paas se (1.4 m se kam, 60+ km/h) guzarne par points, saamne wali gaari ke double; SCORE HUD aur TIME UP par, restart par zero.
- 2026-12-22, delivery mission (user ki farmaish): menu > DELIVERY, 5 jobs; waqt par peele gate par rukna, har takkar se cargo kam hota hai. Road 5.3 km ki ring hai, is liye job 4.7 km se lamba nahi ho sakta.
- 2026-12-22, city hissa 1 (user ki farmaish): `city.gd`, 450 x 300 m ka grid, double roads, link roads ring ke sample 280 aur 848 par; `city_test`. Laptop par GPU kharcha ring se ~30% zyada; phone ka FPS abhi naapna hai. Aage: 2) city ka traffic, 3) garage aur missions, 4) purane chapters ko nayi story mein jorna.
- 2026-12-22, highway (user ki farmaish): map 3 x 3 se 3 x 6 km, city shumali maidan mein, 2.3 km ka 4-lane highway beech ki deewar aur tunnel ke saath, ring ke sample 229 (pahari ki choti, gaon se door) par junction. `city_test` ab junction ki seerhi, sadak par nazar aane wali cheezein aur 10 km ka poora chakkar dekhta hai. Purane link roads (280, 848) khatam.
- 2026-12-22, pahari sarak (user ki farmaish): `mountain.gd`. Highway se JUNOON TOP (432 m) aur doosri taraf wapas highway tak, 7.5 km, 12 hairpins, sab se tez charhai 15.8 %; do junctions (tunnel se pehle aur baad), upar parking, chai ka khokha aur shehar/valley ka nazara, kinare par 2 rukne ki jaghein. Aas paas ki pahariyan neechi ki gayin taake choti sab se oonchi rahe. `mountain_test`: saton cars dono taraf se, rail se takkar 0; purane 14 drive tests ke numbers same. Laptop par GPU kharcha shehar jitna; phone ka FPS abhi naapna hai. Is sarak par abhi traffic aur missions nahi.
- 2026-12-22, phone feedback (pahar par RETRO GT): "steering aur braking thori zyada". Tyre grip F1/SAPPHIRE +15 %, COUPE/JDM +14 %, RETRO GT +20 % (80 km/h par mor ka radius 21 se 18 m, hairpin jitna); `brake` 40 se 56 (RETRO GT 60): 100-0 km/h 42 m se 31 m, 15.8 % dhalan par 55 se 37 m. MUSCLE GT aur WRC RALLY nahi chheri (100-0 abhi bhi 42 m).
- 2026-12-22, off-road aur choti (user ki farmaish: "pehle highway, phir mountain road, phir off-road, phir peak"): pahar par charhna ab sirf tunnel ke baad wale mor se hai, shehar ke paas wala sira sirf utarne ke liye (NO ENTRY). Pakki sarak par 4.1 km baad, 422 m par, kacha rasta alag hota hai: 1.25 km, 6.8 m chora, ausat 10.4 %, oonch-neech ke saath 22 % tak, barf aur mitti ke kinare; JUNOON PEAK 552 m par mur kar isi se wapas. Pakki sarak ki line wahi hai. Choti se poora map nazar aana chahiye, is liye valley ke models 2600 m tak aur shumali zameen 3300 m tak draw hoti hai (pehle 1900 / 2300). `mountain_test` ke naye hisse `walls` aur `trail`: saton cars highway se choti aur wapas, kinare se takkar 0. Is raaste par bhi abhi traffic aur missions nahi.
- 2026-12-23, shehar 7 guna bara (user ki farmaish: "3d city, traffic lights, road, har cheez ka physics"): 450 x 300 se 1050 x 900 m, naqsha `city_plan.gd` mein. 6-lane avenue, nehar wali sarak, flyover, ghanta ghar chowk, bazaar ki galiyan, 46 signal wale crossings; 13 ilaqe (bazaar, downtown, kothiyan, flats, masjid, school, haspatal, stadium, jheel, petrol pump, garage, bus adda, godown). Physics: footpath asli 13 cm; khambe apni taqat rakhte hain (30 km/h par car rukti hai, 125 km/h par toot jate hain aur car 92-104 km/h par nikalti hai), bench/bike/thela/crate urte hain, restart par sab wapas. City ka traffic (48) lane, signal aur ek doosre ka khayal rakhta hai: baayein murne wala crossing ke beech mein saamne walon ka intezar karta hai, bhare hue crossing mein koi nahi ghusta, halki takkar ke baad gaari khud chal parti hai; takkar mein momentum poora. 155 parked gaariyan. Raat ko lamp, dukaanein, masjid; pahar se shehar ki battiyan dikhti hain. 1.4 shehar mein poora; valley road ke `Lamps` abhi baqi. Phone ka FPS abhi naapna hai.
- 2026-12-23, nayi screens aur upgrades (user ki farmaish), multiplayer branch: sab screens ek andaz mein (`look.gd`), naya showroom, garage mein har car ke liye ENGINE, BRAKES (asar physics par), PAINT, SPOILER, RIMS, BODY KIT (sirf nazar); 7 models ke parts Blender se. Sab unlock; prices 3.5 mein. Pause menu se CAR button hata. Phone par FPS aur feel abhi dekhni hai.
- 2026-12-24, multiplayer takkar, braking, band sarkein, HIGHWAY (user ki farmaish): cars ab ek doosre ko dhakka deti hain, dono phones par barabar (`bump_test`: 126 se 90 km/h par -5.9 / +5.9 m/s, chahe sirf ek phone takkar dekhe). `brake` har car ka +15 %, MUSCLE GT aur WRC RALLY samet: 100-0 km/h 31.8 m se 28.2 m (RED ARROW), 42.5 se 37.9 m (MUSCLE GT), 42.0 se 37.5 m (WRC RALLY). CITY race mein 43 deewarein baqi har sarak band karti hain. Naya map HIGHWAY 3.2 km. Room `VERSION` 6. Phone par takkar ka ehsaas aur FPS abhi dekhna hai.
- 2026-12-24, baarish ki nazar (user ki farmaish): geeli road (dhabbe, chhalle), paint ki chamak (`gleam`, sirf reflections mein), headlight glow quads, 1200 boondein, pahiyon se spray. User ne phone par FPS theek bataya. Height fog aazmayi, baarish mein nazar nahi aati, nikal di.
- 2026-12-24, desert map (user ki farmaish): FREE DRIVE ab poochta hai CITY ya DESERT. Alag map 3 x 3 km, 7 km ki band sarak (sab se tang mor 49 m, charhai 9.7 %): purana rally camp, tiilay, 240 sample lamba laal canyon aur us ki mehrab, namak ki jheel, nakhlistan. Ret par grip 0.55, canyon mein rail, kinare ya talab mein jao to sarak par wapas. Mausam CLEAR/STORM/NIGHT. Story, traffic aur multiplayer race is mein abhi nahi. Laptop par frame: canyon 17.3 ms, city 18.1 ms. Phone par abhi nahi dekha
- 2026-12-24, SEHRABAD (user ki farmaish: "desert city, pura city village type look"): desert ke andar 424 x 360 m ka deewar wala shehar: 2 bare darwaze aur ring sarak se 2 sarkein, bazaar (dukanein, awning, kapre ke saaye, bulb), chowk (neem, kunwan), masjid, 340 ke qareeb ghar, 14 kachi galiyan, teele par qila, bahar jhonpriyan, oont aur khajoor ka baagh. Raat ko khirkiyan aur lantern jalte hain (roshni vertex mein, asli lights nahi). Deewarein `rail`. Log aur chalta traffic abhi nahi. Laptop par bazaar 17.6 ms, city 18.1 ms. Phone par abhi nahi dekha
- 2026-12-24, SEHRABAD ki tafseel aur desert cars (user ki farmaish): 164 log (khare, baithe, chalte; gaari aaye to hat jate hain), kabootar, dukaanon mein bhare shelf, qaleen, seerhiyan, chhaton par dish / solar / mirchein, sabzi ke khet, nalkay, motorcycle, pani ki tanki, janoobi darwaze ke bahar SEHRA 4X4 ADDA. Do nayi cars: SEHRA 4X4 aur BAGOLA BUGGY (apni awaaz aur upgrades ke sath). `Room.VERSION` 7. Phone par abhi nahi dekha.
- 2026-12-24, desert cars ki tafseel aur takkar (user ki farmaish): buggy ke arms aur springs, SEHRA ke axle, steering aur antenna ab hilte hain; dhancha car ke apne naap ka (pehle 5.5 m, ab 4.6-4.7 m, SEHRA ki chhat samet); SEHRA charon pahiyon se chalti hai; suspension lambi aur narm (`rest`, `travel`). Ret par tyre ke nishan aur phuwar. 17 qism ki cheezein (cactus, matke, charpai, drum, thela, lamp...) apne wazan se tootti ya urti hain, bakriyan hat jati hain. Baqi cars ka chalna nahi badla (WRC RALLY aur MUSCLE GT ke numbers hoobahoo). Test: `desert_test.gd` ke `things` aur `body`. Phone par abhi nahi dekha.
