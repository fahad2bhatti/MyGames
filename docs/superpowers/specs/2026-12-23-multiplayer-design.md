# Multiplayer: design

Status: Fahad ki manzoori ka intezar. Plan ka Phase 6 (6.1 - 6.6).

## Maqsad
Dost apne apne phone se ek hi race chalayein. Paas hon to hotspot / same Wi-Fi par, door hon to online.

**Fahad ke faisle**
- Dono option: hotspot / same Wi-Fi, aur online.
- Hotspot se jure sab log khel sakein, sirf 2 nahi.
- Same Wi-Fi ho to seedha phone se phone; warna Render par apna server.
- Phone ka GPU crash saath saath alag session mein theek hota rahega; ye kaam us ka intezar nahi karta.

**Ye nahi banega (pehla version)**: shehar ki saath free drive, cars ki aapas mein takkar (2026-12-24 ko bani, neeche dekho), ajnabi logon se matchmaking, chat, accounts, host badalna, cheating ki poori rok.

**Nakami kya hogi**: akele khelne wali game ya car ki physics badal jaye; doosri car jhatke mare; hotspot wala khel internet mange.

## Tareeqe jo dekhe
1. **Host phone + apna chhota relay (chuna gaya).** Host phone room chalata hai; online mein server sirf paighaam aage deta hai. Phone mein koi plugin nahi.
2. Epic Online Services: free, magar bahar ka plugin aur Epic ka developer account.
3. Poori game server par: cheating kam, kharcha aur kaam sab se zyada.

## Player ko kya nazar aayega
```
MULTIPLAYER        naam: [FAHAD]    car: < RETRO GT >
  [ HOST ]
  Paas ke rooms:   AHMED  3/8  [JOIN]
  Code: [_____]    [JOIN]

ROOM  code K7PXM                      (HOST)
  FAHAD   RETRO GT      host
  AHMED   MUSCLE GT     READY
  ALI     JDM DRIFT     ...
  [ START ]        [ LEAVE ]
```
- START sirf host ke paas, jab kam az kam 2 log hon aur baqi sab READY hon. Race ke dauran koi naya join nahi.
- Sab ke phone par map load ho jaye to ek saath 3-2-1-GO. 20 s mein load na hone wala race se bahar.
- **Race**: valley road, START arch se FINISH arch tak 7 gates (4.6 km), jo pehle pohanche wo jeeta. (Pehle 10 gates thay: sarak 5.3 km ka chakkar hai, is liye finish raste mein pehle hi guzar jata tha.) Map par poora rasta, START, FINISH aur sab cars. Gate ki ghari (60 s, +18 s) band.
- HUD: position (2/5) aur gate; har car ke upar naam; minimap par sab cars.
- Pehle player ke finish ke 60 s baad race khatam; jo reh jaye DNF. Phir result aur wapas room mein.
- Traffic band. Cars ek doosre ke aar paar (ghost).
- Pause sirf menu kholta hai, game chalti rehti hai. RESTART ki jagah LEAVE.

## Connection
**HOST** dabate hi dono raste khulte hain:
- Local: phone khud server (Godot ENet, UDP). Internet na ho to bhi chalta hai.
- Online: Render se `wss` connection, jo 5 harfon ka code deta hai. Na mile to room sirf local rehta hai aur screen par likha hota hai.

**JOIN** khud rasta chunta hai:
1. Paas ke rooms list mein: dabao, seedha connection.
2. Code likha: wahi code paas ke rooms mein mile to seedha, warna Render se.

Is liye ek hi room mein kuch log hotspot se aur kuch online ho sakte hain.

**Paas ke rooms dhoondna**: guest har 2 s baad apne /24 network ke 254 pates par chhota sawal bhejta hai, host seedha jawab deta hai. Broadcast nahi, kyunke Android par wo aksar ruk jata hai aur hotspot wale phone par mobile data ki taraf nikal sakta hai. Jis router par phones ek doosre se baat nahi kar sakte (hotel, office) wahan list khaali rahegi: code istemal karein.

## Data
- Har phone sirf apni car ki physics chalata hai. Bhejta hai: waqt, jagah, rukh, raftaar, steer, brake, gate (taqreeban 20-30 byte).
- Host sab ki halat ek packet mein jor kar har guest ko bhejta hai. Local 20 dafa/s, online 10 dafa/s.
- Koi baat sirf ek dafa nahi kahi jati: host aur har guest apni poori halat number ke saath second mein 4 dafa bhejta hai (unreliable). Gum hua paigham agla wala theek kar deta hai; purana number phenk diya jata hai. (Reliable paighaam map load ke baad kai second atak jate the aur GO nahi pohanchta tha.)
- Khud theek hona: host 5 s chup ho to guest 8 s tak dobara jurta hai aur token se apni jagah wapas leta hai. Car raste se 80 m door 6 s, gas ke bawajood ruki 4 s, ya ulti 2 s rahe to raste par wapas. Gate raste par aage barhne se ginta hai, is liye atakne se gate nahi chhutta. Race 10 minute mein khatam ho jati hai.
- Khud theek nahi hota: host ka phone band ho jaye to race khatam (host badalna nahi banaya).
- Doosri car thora peeche dikhti hai (local 0.12 s, online 0.25 s) taake do maloom jaghon ke beech smooth chale. Packet na aaye to 0.25 s tak andaze se, phir ruk jati hai.
- GO ka waqt ping se milaya jata hai. Finish ka waqt har phone GO se khud naapta hai; host tarteeb banata hai.

## Game mein tabdeeli
- Doosri car sirf dikhawa hai: model, pahiye, brake light, naam. Collision aur physics nahi. Is liye `car.gd` ko chherna nahi parta aur plan ka 6.2 bohat chhota ho jata hai.
- Nayi files: `net.gd` (connection aur packets), `race_net.gd` (room, race, result), `ghost_car.gd` (doosri car). `menu.gd` mein button aur screens. `main.gd` mein sirf kam se kam jor: pause, gate ki ghari, minimap, traffic.
- Android ki INTERNET permission export preset mein on karni hogi.

## Server (`server/`, Render)
- Chhota Node server, `ws` library. Room banana, code dena, paighaam aage dena. Kuch save nahi karta.
- Hadein: room mein 8 log, paighaam ka size, paighaam ki raftaar, kul rooms. Code andaze se dhoondne ki koshish bhi mehdood.
- Region Singapore (baad mein badal nahi sakta).
- Fahad khud Render account banayega aur deploy karega; password / key Claude ko nahi.

**Render ki pabandiyan** (docs, 2026-12-23)
- Public web service HTTP / WebSocket ke liye hai, ek port. UDP ka zikr nahi, is liye online WebSocket par hai. WebSocket TCP hai: kharab network par doosri car thori der ruk kar aage aayegi. Ghost race mein qabool hai.
- Free: 15 minute khaali rehne par so jata hai, jagne mein taqreeban 1 minute. MULTIPLAYER screen khulte hi jagaya jayega, "server jaag raha hai" likha aayega. Hotspot wala khel is ka intezar nahi karta.
- Free: kisi bhi waqt restart ho sakta hai; us waqt ke online players ka connection tootega.
- Free: mahine ka 5 GB. Hisab se 8 players ki race taqreeban 50 MB/ghanta, yani andazan 100 ghante. Card na laga ho to had par server mahine ke aakhir tak band; laga ho to $0.15/GB.
- Render free ko asli release ke liye mana karta hai. Release par always-on $7/mahina.

## Jab kuch ghalat ho
- Guest 10 s chup: race se bahar (DNF), baqi khelte rahein.
- Host chala jaye: room khatam, saaf message, menu par wapas. App se bahar jana bhi yahi hai (Android rok sakta hai).
- Alag version ki game: "game update karein".
- Bahar se aaya har packet jaancha jata hai: size, qisam, had ke andar numbers, naam 12 harf. Ghalat packet phenk do; game crash na ho.

## Check
- Naya test do instances ek computer par: 100 ms delay, 2% loss, doosri car ka koi jhatka nahi; ek ka connection tootna; kharab packets.
- Server ka test: room, code, 9wan player, bara paighaam.
- `tests/run_all.sh` pehle jaisa: akele wali game na badle.
- **Sirf phone par**: hotspot par room milna, 8 cars ka FPS (kam az kam 2 phones), mobile data par online ka feel.

## Tarteeb
1. Doosri car network se (do instances)
2. Hotspot / Wi-Fi: room, list, lobby
3. Race: countdown, position, result -> **phone test: yahan hotspot wala khel poora**
4. Render server aur code -> phone test

## Claude ke apne faisle (badal sakte hain)
8 players ki had, 7 gates, 60 s ka intezar, 5 harfon ka code, online 10 dafa/s, race mein pause ka tareeqa, server Node mein.

## Izafa 2026-12-24: takkar, band sarkein, HIGHWAY

- **Takkar**: dono cars upar se dekhe hue do dabbe; dhakka wazan, raftaar aur lagne ki jagah se (`ghost_car.gd`, `hit`). Physics engine ko doosri car ka pata nahi: us ki jagah har packet par badalti hai aur wo car ko hawa mein phenk deta.
- **Deri**: 60 m ke andar doosri car 0.12 s purani nahi balke abhi wali jagah par dikhti hai (raftaar aur ghoomne se andaza). Phir bhi aksar sirf ek phone takkar dekhta hai, is liye har state mein doosri car ko diye gaye dhakkon ka jor hai; doosra phone wo hissa lagata hai jo us ne khud nahi lagaya. Packet 33 se 46 byte.
- **CITY**: line wahi; raaste ki har crossing par baqi sarkein, aur flyover ke saath wali do sarkein, deewar se band.
- **HIGHWAY**: valley road, daayein highway par, tunnel, shehar se 340 m pehle FINISH.
- `VERSION` 6: sab phones par naya build chahiye.
