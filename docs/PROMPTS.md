# Claude Code ke Prompts

Terminal mein `cd MyGames`, phir `claude`. Copy, paste, bas.

## Roz ka tareeqa
1. `/next` likhein: Claude plan se agla step uthayega. Khaas step ke liye `/next 1.3`.
2. Plan parh kar "haan" kahein ya badlao batayein.
3. Kaam khatam hone par phone par chalayein.
4. Masla ho to neeche wala prompt. Theek ho to: `commit karo`, phir khud `git push`.
5. Naye step se pehle `/clear`. Lambi chat mein Claude purani baaton mein uljhta hai, aur plan to file mein mehfooz hai.

## Pehla prompt
```
CLAUDE.md aur docs/GAME_PLAN.md padho. Koi code mat badlo. 5 lines mein batao: game abhi kahan khara hai, agla step kya hai, aur mujh se kaun se faislay chahiye.
```

## Bug batane ke liye
```
Bug: [kya hua]
Map/car: [open world, MUSCLE GT]
Kab: [bridge ke baad, ~200 km/h par]
Hona chahiye tha: [kya]
Kitni dafa: [har baar / 5 mein se 1]
Pehle isay test mein pakro, wajah batao, phir theek karo.
```

## Driving ka feel badalne ke liye
```
[CAR] ka feel theek karo. Masla: [mor mein bohat slide hoti hai / steering dheemi hai].
Sirf is car ka spec badlo, baqi cars nahi. Purani aur nayi values table mein dikhao, phir tests chalao.
```

## Graphics ke liye
```
[road / darakht / pahar] behtar karo. Screenshot laga raha hoon, masla ye hai: [kya]. Reference: [kaisa chahiye].
Sirf isi cheez ko badlo. Batao ke phone ki speed par kya asar ho sakta hai.
```

## Jab Claude bhatak jaye
```
Ruko. Sirf step [1.3] ka kaam karo. Jo is step se bahar badla hai wo dikhao, main batata hoon kya wapas karna hai.
```

## Kaam check karwane ke liye
```
Is step ki har "Done" shart ke samne likho: poori hui ya nahi, aur saboot (test output). Jo check nahi kar sake wo saaf batao.
```

## Bare steps ke khaas prompts

**1.2 Car spec**
```
Step 1.2 karo. Pehle run_all.sh ke numbers save karo. Refactor ke baad wahi numbers dobara dikhao: farq na hone ke barabar hona chahiye. Is step mein kisi car ki feel mat badlo.
```

**1.3 Har car alag**
```
Step 1.3 karo. Ek ek car lo, STREET COUPE se shuru. Har car ke baad 0-100, top speed, 100-0 braking aur gravel ka natija table mein do.
```

**2.1 Main menu**
```
Step 2.1 ka pehle design batao: kaun si screens, kaun sa button kahan jata hai, kaun si nayi files. Meri haan ke baad code likho.
```

**3.1 AI car**
```
Step 3.1 karo. Sirf EK AI car, sirf circuit par. Jab tak ye 3 laps saaf poore na kare, zyada cars mat dalo.
```

**5.2 Play Store export**
```
Step 5.2 karo. Package name: [aap ka naam]. App name: [naam]. Keystore ko haath mat lagao, uske steps mujhe likh kar do, main khud karunga.
```

**6.2 Multiplayer ki tayyari**
```
Step 6.2 karo. Abhi koi networking mat likho. Pehle dikhao ke car.gd mein input, physics aur visuals kahan mile hue hain, phir alag karne ka plan do.
```
