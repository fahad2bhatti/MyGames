# FREE ROAM (multiplayer) aur poora naqsha: design

Status: Fahad ne 2026-12-27 ko haan kaha, aur naqshe wala hissa khud joda.

## Maqsad
Aap aur dost ek room mein hon aur poora map (shehar, valley, FALCON PASS, northern road, desert) saath ghoomein. Koi race, gate, ghari ya jeet nahi.

**Fahad ke faisle**
- Abhi sirf hotspot / same Wi-Fi. Server wala kaam baad mein.
- Host room banata hai aur FREE ROAM chunta hai, dost us mein aate hain. Race koi nahi.
- Chhote map par tap karo to poora map khule, aur us par jagah chun kar nishan lagaya ja sake.

**Ye nahi banega**: internet par khelna, traffic aur police (har phone par alag hotin), sab ka ek mausam, nishan tak rasta dikhane wali line, chat, room mein wapas ja kar race chunna (naya room banao).

**Nakami kya hogi**: race ya akela FREE DRIVE badal jaye; ek dost ke aane jaane se baqi ka khel ruke; kamzor phone par map load hote hue dost nikal diya jaye.

## Player ko kya nazar aayega
```
ROOM K7PXM  2/8     < MAP: FREE ROAM >
  FAHAD   SHAHEEN V12     HOST
  AHMED   TOOFAN          READY           [START]
```
- Host akela bhi START kar sakta hai. Jo READY hai wo saath aata hai; baqi (aur baad mein aane wale) JOIN dabayein.
- Sab shehar mein ek qataar mein khare hote hain aur foran chal sakte hain. Waqt ki had nahi.
- Koi bhi jab chahe aaye ya jaye. Host nikle to room khatam.
- Har car ke upar naam aur faasla (`AHMED 1.2 km`), chhote map par rang wale nishan (door wale kinare par). Takkar race jaisi.
- Pause menu: RESTART ki jagah GO TO FRIEND, jo poora naqsha kholta hai.

**Poora naqsha** (chhote map par tap; akele FREE DRIVE, story aur delivery mein bhi, race mein nahi)
```
[X]  MAP                                       [+] [-] [ALL]
      desert ---- northern road ---- shehar -- valley       | GO TO AHMED  1.2 km
                      o AHMED              > main           | GO TO ALI    8 km
      tap = nishan                                          | [REMOVE PIN]
```
- Duniya 28 km lambi aur 2 km chauri hai, is liye naqsha leta hua hai: shumal **baayen**. Khulte hi poori duniya, + / - ya do unglion se zoom, ungli se khiskana.
- Tap = nishan. Sarak qareeb ho to nishan sarak par baithta hai. Har player ka ek nishan, us ke rang mein; dost ko bhi nazar aata hai. Screen par us ka faasla, chhote map par bhi. 40 m qareeb pohanch jao to apna nishan khud hat jata hai.
- Akele khelte hue naqsha game rokta hai, dost ke sath nahi.
- GO TO: dost se 14 m peeche, sarak par. Us ka ilaqa abhi bana na ho to "LOADING" likha aata hai aur bante hi car wahan pohanch jati hai.

## Tareeqe jo dekhe
1. **Mojooda room mein naya "map" (chuna gaya).** Room, dhoondna, dobara jurna, doosri car aur takkar wahi. Race aur roam ka sanjha hissa (`net_drive.gd`) alag, dono us par.
2. Alag nayi system: race ko koi khatra nahi, magar sab kuch dobara likhna.
3. `net_race.gd` ke andar `if roam`: kam files, magar grid, gates, result har jagah do hisson mein.

## Andar
- `net_tracks.gd`: `NAMES` ke aakhir mein FREE ROAM (`ROAM`), map `open`. `Room.VERSION` 12.
- `room.gd`: roam mein START seedha `race` phase; `racing` tab lagta hai jab player READY/JOIN de. `load` ka intezar, GO, 10 minute aur result nahi. Jab tak koi map load kar raha ho khamoshi ki had 60 s; dobara jurne ki koshish 60 s (race mein 8 s). Room bhar jaye to gaye hue player ki jagah naye ko milti hai. Har player ka nishan (`pin`) usi paigham mein jata hai jo second mein 4 dafa jata hai.
- `net_drive.gd` (naya): doosri cars, apni halat bhejna, takkar. `net_race.gd` aur `net_roam.gd` is se bante hain.
- `ghost_car.gd`: 20 km se door ki halat phenkta tha; desert 27 km par hai, is liye had 40 km. Bhejne wale ki ghari peeche jaye (dost dobara aaya) to purani halat bhool jaye.
- `world_map.gd` (naya): naqsha, nishan, screen par naam/faasla, GO TO.
- `regions.gd`: `want`: ek ilaqa jo parosi na ho phir bhi banana hai (dost shehar se desert mein ho).

## Test
`tests/roam_test.sh` (teen game: host, dost, baad mein aane wala) aur `tests/map_test.gd` (naqsha, nishan, GO TO, har ilaqa). Purane: `net_test.sh`, `ghost`, `bump`, `tracks`, `menu`, `screens`, `travel`.

**Sirf phone par**: do phones par haath ka ehsaas, FPS, do unglion ka zoom, kamzor phone par teeno ilaqon ki RAM.
