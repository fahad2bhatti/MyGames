# Game test: jo abhi baqi hai

Jo test PASS ho jaye us ki line yahan se hata do. FAIL ho to line rehne do aur sath likh do kya hua. File khali = sab ho gaya.

Likha: 2026-12-26, naye darakhton ke baad (sab ilaqon ke purane pine/gol/acacia darakht ab `fantasy_tree` wale hain).

## Laptop par
Sab ek saath: `bash tests/run_all.sh` (ek waqt mein ek hi Godot). Ek ek kar ke:
`godot --headless --fixed-fps 60 --path . --script res://tests/<file>.gd -- <lafz>`

Pehle ye (darakhton ka asar in par hai; kinare ke darakht aakhri dafa peeche karne ke baad nahi chale):
- [ ] sarak par darakht ya ghaas nahi: `road_clear`
- [ ] northern road ke kinare: `north_test` life
- [ ] northern road ke pump: `north_test` stops
- [ ] shehar ki lanes: `city_test` ground
- [ ] slow phone ki halki tasveer: `gfx_test`

Northern road aur ilaqe:
- [ ] `north_test` south
- [ ] `north_test` 0 up, 0 down
- [ ] `north_test` 1 up, 1 down
- [ ] `north_test` 2 up, 2 down
- [ ] `north_test` dry, far
- [ ] `travel_test` north, desert, home

Shehar, valley, pahar:
- [ ] `city_test` walls, lap, tour
- [ ] `city_traffic_test`, `traffic_test`
- [ ] `highway_test` cars 0 3 4 / 5 6 7 / 8 9 10 / 11 12
- [ ] `mountain_test` rest, walls, north, south, trail
- [ ] `ground_test`, `barrier_test`, `road_sweep`

Desert:
- [ ] `desert_test` land, walls, lost, weather
- [ ] `desert_test` town, streets, folk, things
- [ ] `desert_test` body 11, body 12, lap, lap 7, lap 11, lap 12

Gaariyan, menu, multiplayer:
- [ ] `drive_test` har car, circuit aur open (run_all.sh khud chalata hai)
- [ ] `menu_test`, `screens_test`, `settings_test`, `tuning_test`, `sound_test`
- [ ] `ghost_test`, `bump_test`, `bash tests/net_test.sh`
- [ ] `tracks_test` 0, 1, 2, 3
- [ ] `delivery_test`, `weather_test`
- [ ] selftest circuit aur open: `godot --headless --fixed-fps 60 --path . -- --selftest`

## Phone par (TRAFFIC OFF)
- [ ] naya APK banao aur lagao (`adb install -r`, saves pehle backup)
- [ ] FPS: valley ka jangal, shehar, barf wala pahar, SEHRABAD
- [ ] darakht kaise lagte hain: valley, highway, FALCON PASS, northern road, shehar, desert
- [ ] darakht paas aate hue achanak badalte to nahi dikhte
- [ ] race track (story chapter 5 aur 6) ke darakht
- [ ] raat ko shehar ke darakht (lamp ki roshni)

## Purani khamiyan, abhi khuli
- [ ] GPU crash (DEVICE_LOST) phone par lambi drive mein: wajah nahi mili
- [ ] STREET COUPE STAGE 3 valley ke pul ke paas (sample 456-472) rail se lag kar phansti ya ulatti hai
