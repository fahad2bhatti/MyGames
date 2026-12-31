# Desert: toofan, nishaan, dhool, golden hour

User ki farmaish (2026-12-31): 12 points ki desert list, "desert shuru karo, or usme desert storm bhi add karo".
Maqsad: desert asli off-road video jaisa lage. Sirf nazar aur awaaz: tyre grip, brake aur car ki takkar wahi rehti hai.

## Kya banega (GRAPHICS HIGH; LOW ka look wahi, sirf toofan wahan bhi aata hai)
1. **Toofan khud aata hai:** din mein 3 dafa (24 minute ke din mein har 8 minute). Ret ki oonchi deewar maghrib se uthti hai,
   poore map par se guzarti hai, andar ~70 s: nazar kam, headlights khud, hawa ki awaaz, phir aasman saaf. Waqt ghari
   (`main.hour`) se nikalta hai, is liye multiplayer free roam mein dono phones par ek hi waqt par. Race mein ghari ruki hoti
   hai: wahan khud nahi aata. Pause menu ka STORM = hamesha toofan, pehle jaisa.
2. **Nishaan:** charon pahiyon ke, dabe hue, ubhre kinare, tyre ka pattern; wahi ret ka rang. Toofan inhein mita deta hai.
3. **Dhool:** har pahiye se, sooraj ki taraf roshan, hawa ke sath behti hui.
4. **Headlights** dhool mein nazar aati hain (raat halki, toofan mein tez).
5. **Golden hour:** haze sooraj ki taraf chamakta hai, teelon ke lambe narm saaye, jhaariyon ke neeche chhaon.
6. **Uchhaal:** body aur pahiye ret ki lehron par hilte hain; physics wahi.

## Tareeqe jo soche
- **Forward+ (volumetric fog, SSAO, SSR):** chhora. Phone par docs khud mana karti hain, Pixel pehle hi bhara hua hai.
- **Zameen waqai dabti ho (heightfield har pal badle):** chhora. Physics ki ek thos zameen ka usool toot-ta, aur bhaari hai.
- **Shader aur chand sheets (chuna):** jo desert.gd pehle se karta hai, usi ka agla hissa. Kharch naapa ja sakta hai.

## Hadein
- 600 draws / 440 hazaar triangles (tests/budget_test.gd). Pixel par pehle/baad FPS; jo bhari ho wo halka ya bahar.
- Hawa gaari ko nahi dhakelti (user chahe to baad mein). Naya addon ya asset nahi.
