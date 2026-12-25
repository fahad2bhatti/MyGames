# Game test: jo abhi baqi hai

Jo kaam ho jaye us ki line yahan se hata do. FAIL ho to line rehne do aur sath likh do kya hua.

Likha: 2026-12-26, naye darakhton ke baad (sab ilaqon ke purane pine/gol/acacia darakht ab `fantasy_tree` wale hain).

## Nayi session: pehle ye parho

**Haal (2026-12-26 raat):** `main` mein do kaam poore test ke baghair mile hain, kyunke user ne kaha tha: abhi commit + push + merge, test subah.
1. Naye darakht har ilaqe mein (commit `b13746a`; tafseel neeche).
2. Doosri session ki 8 nayi gaariyan, SARDAR V8 se BAAZ R (merge `6ef7d6c`; memory `new-luxury-cars`).

Dono mila kar abhi koi test nahi chala. Us session ke mutabiq phone par jo APK hai us mein gaariyan hain, naye darakht nahi.

**Agla kaam, is tarteeb se:** 1) `my-game-all` mein import (`flock /tmp/godot.lock godot --headless --path . --import`: nayi gaariyon ke models), phir laptop tests, 2) jo FAIL ho theek karo (test dheela mat karo), 3) APK banao aur phone par lagao, 4) user dekhe, 5) un ke OK par commit; push sirf jab wo kahein.

**Kahan kaam karna hai**
- `/home/fahad/games/my-game-all` (branch `all-maps`): tests, tasveerein aur APK yahin se.
- `/home/fahad/games/my-game` (branch `main`): yahan user ki apni bina commit ki files hain (`.blend`, `renders` waghera): mat chhero. Import yahan `.blend` files par ruk jata hai, is liye test yahan mat chalao.
- `main` mein milana: `my-game` mein `git merge --ff-only all-maps`. Na mile to doosri session `main` badal chuki hai: pehle `my-game-all` mein `git merge main`.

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

List: `docs/PENDING_TESTS.md` (darakht aur gaariyan dono ke liye wahi ek list). PASS hone par line wahan se hatao.

Pehle ye chalao, darakhton ka asar in par sab se zyada hai aur kinare ke darakht aakhri dafa peeche karne ke baad ye nahi chale:
`bash /home/fahad/games/my-game/build/tools/test.sh road_clear "north life" "north stops" "city ground" gfx`

## Phone par (TRAFFIC OFF)
- [ ] 8 nayi gaariyan: garage mein aur chala kar
- [ ] naya APK banao aur lagao (`adb install -r`, saves pehle backup)
- [ ] FPS: valley ka jangal, shehar, barf wala pahar, SEHRABAD
- [ ] darakht kaise lagte hain: valley, highway, FALCON PASS, northern road, shehar, desert
- [ ] darakht paas aate hue achanak badalte to nahi dikhte
- [ ] race track (story chapter 5 aur 6) ke darakht
- [ ] raat ko shehar ke darakht (lamp ki roshni)

## Purani khamiyan, abhi khuli
- [ ] GPU crash (DEVICE_LOST) phone par lambi drive mein: wajah nahi mili
- [ ] STREET COUPE STAGE 3 valley ke pul ke paas (sample 456-472) rail se lag kar phansti ya ulatti hai
