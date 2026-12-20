
local function ok(c, what) if not c then print("FAIL " .. what) for i = math.max(1, #G.logs - 8), #G.logs do print("   " .. G.logs[i]) end else print("ok   " .. what) end end
local A = 0x7A78C04D
local hs = { 0x9FCAD864, 0x362C337E, 0x63701876, 0x58A6DAA2, 0x40C2BFB8, 0x796A1F2A, 0x298D4E30, 0xF238661C, 0xACBF3E81, 0x6B992EEE }
for i, h in hs do G.add(i, h, if i == 9 then 0x1D2757A5 else A, i) end
local g = {} for i = 1, 10 do g[i] = string.format("%032X", i) end
local bag = {} for i = 1, 8 do bag[i] = { guid = g[i], hash = hs[i], away = true, parts = i, sum = 0 } if i <= 3 then bag[i].digit = i else bag[i].cell = i - 4 end end
for _, b in bag do local r = buffer.create(256) tobuf(r, b.guid) buffer.writeu32(r, 0x38, b.parts) local _, s = parts_of(0, r) b.sum = s end
G.storage["bag-1073741821"] = bag
G.step(10) ok(sheet == nil and #guns == 8, "guns are there before the runner can draw") G.step(90) ok(G.asked == true and #G.canvas == 1 and sheet ~= nil and next(icons) == nil, "the plugin is asked, the mod's own pictures are there")
G.handlers["gun_locker.icons"](ICONS) G.step(120) ok(next(icons) ~= nil and #G.canvas == 2, "pictures are in memory")
do local px, list, n = buffer.fromstring(G.canvas[1].px), G.mem[0x30000000], 0 for _ in icons do n += 1 end local at = (buffer.readu32(list, 8) * 1024 + buffer.readu32(list, 4) + 40) * 4 ok(n == ICONS.count and buffer.readu32(px, at) == buffer.readu32(G.mem[0x10000000], at) and own.fav[2] == 920, "and at their places") end
ok(#guns == 8, "8 guns loaded") 
G.press("1") ok(G.handg == g[1] and #G.carry == 1, "1 takes gun 1")
G.press("2") ok(G.handg == g[2] and #G.carry == 1, "2 swaps, one gun on body")
G.press("2") ok(G.handg == nil and #G.carry == 1, "2 again empties hands, gun stays on body")
G.press("2") ok(G.handg == g[2], "2 again takes it back")
G.press("9") ok(G.handg == g[2], "empty slot does nothing")
for i = 1, 30 do G.pressed[tostring(i % 3 + 1)] = true G.step(i % 4 + 1) end G.step(60) ok(#G.carry == 1, "fast key mashing keeps one gun")
G.press("2") if G.handg ~= g[2] then G.press("2") end
table.insert(G.carry, g[9]) G.step(200) ok(#G.carry == 1 and find(g[9]) and (find(g[9]) :: any).away, "picked-up gun goes to the bag")
ok(G.handg == g[2], "hand gun stays")
G.press("B") G.mouse(960, 500) G.step(3) ok(open and G.window == true, "B opens")
G.mouse(1300, 200) G.step(20) G.shot("open")
local c9 = (find(g[9]) :: any).cell
local bx = 1280 + 12 + (c9 % 4) * 140 + 70 local by = GRID_Y + (c9 // 4) * CH + 50
G.dragto(bx, by, 413 + 4 * 110 + 50, 1000) ok((find(g[9]) :: any).digit == 5 and (find(g[9]) :: any).cell == c9, "drag to slot 5, the gun keeps its cell")
G.dragto(413 + 4 * 110 + 50, 1000, 413 + 50, 1000) ok((find(g[9]) :: any).digit == 1 and (find(g[1]) :: any).digit == 5, "drag slot -> slot swaps")
G.mouse(413 + 50, 1000) G.step() G.keys.LMB = true G.step() G.keys.LMB = false G.step(40) ok(G.handg == g[9] and #G.carry == 1, "click on slot takes the gun")
G.step(60) ok(G.items[g[9]].slot == 0xB0D77466, "picked-up gun keeps the away slot")
G.dragto(413 + 50, 1000, 1292 + 3 * 140 + 70, GRID_Y + 3 * CH + 50) ok((find(g[9]) :: any).cell == c9 and not (find(g[9]) :: any).digit and G.handg == nil and #G.carry == 0, "drag slot -> grid clears the slot and takes it off the body")
G.dragto(1292 + 70, 240, 1292 + 210, 240) ok((find(g[4]) :: any).cell == 1 and (find(g[5]) :: any).cell == 0, "cells swap")
G.mouse(1292 + 70, 240) G.step() G.press("RMB") ok((find(g[5]) :: any).fav == true and not (find(g[5]) :: any).digit, "right click marks a favourite") G.press("RMB") ok((find(g[5]) :: any).fav == nil, "and again unmarks it") G.press("1") ok((find(g[5]) :: any).digit == 1, "digit over a gun assigns to a free slot")
G.mouse(1292 + 210, 240) G.step() G.press("7") ok((find(g[4]) :: any).digit == 7, "digit over a gun assigns")
G.mouse(1280 + 500, 120) G.step() G.keys.LMB = true G.step() G.keys.LMB = false G.step(5) ok(at_cell(0) ~= nil and at_cell(1) ~= nil, "sort packs cells")
G.keys.LMB = true G.mouse(1292 + 70, 240) G.keys.LMB = false G.step(3)
G.mouse(1292 + 70, 240) G.step() G.keys.LMB = true G.step() G.mouse(700, 950) G.step(2) G.mouse(413 + 8 * 110 + 50, 1000) G.step(2) G.shot("drag") G.mouse(700, 500) G.step() local before = #guns G.keys.LMB = false G.step(10) ok(at_cell(0) ~= nil and #guns == before, "drop outside changes nothing")
G.vw, G.vh = 3440, 1440 G.step(2) G.shot("wide") G.vw, G.vh = 1920, 1080
G.press("B") ok(not open and G.window == false, "B closes")
local saved = G.items[g[3]] G.items[g[3]] = nil G.step(400) G.press("3") ok(toast == "Slot 3 is empty" , "gun absent in this save is hidden") G.items[g[3]] = saved G.step(400) ok(at_digit(3) ~= nil, "and comes back")
G.inv = -1073741822 G.carry = {} G.handg = nil G.step(60) ok(#guns == 0, "Lucia has her own bag") G.inv = -1073741821 G.step(60) ok(#guns == 9, "Jason's bag is intact")
local names = {} for h in WEAPONS do table.insert(names, h) end table.sort(names)
for i = 1, 73 do G.add(100 + i, names[i], if i % 7 == 0 then 0xB0D77466 else A, 5) table.insert(G.order, string.format("%032X", 100 + i)) end
G.add(200, 12345, A, 1) table.insert(G.order, string.format("%032X", 200)) G.add(201, names[1], 5, 1) table.insert(G.order, string.format("%032X", 201))
G.press("B") G.mouse(960, 500) G.step(60) ok(#guns == 9 + 73, "locker guns are added, other items are not") G.step(60)
G.press("B") G.press("B") G.mouse(960, 500) G.step(60) ok(#guns == 9 + 73, "reading it again adds nothing")
G.press("PGDN") ok(scroll == 6, "page down") G.mouse(1280 + 576, GRID_Y + CH * VIEW - 5) G.step() G.keys.LMB = true G.step(3) ok(scroll == row_count() - VIEW and scroll > 6, "scroll bar goes to the end") G.keys.LMB = false G.step(3)
G.mouse(960, 500) G.step(20) G.shot("locker") G.mouse(1280 + 576, GRID_Y + 5) G.step() G.keys.LMB = true G.step(3) G.keys.LMB = false G.step(3) ok(scroll == 0, "and back to the top")
local pick = find(string.format("%032X", 107)) :: any scroll_to(pick.cell // 4) local px, py = 1292 + (pick.cell % 4) * 140 + 70, GRID_Y + (pick.cell // 4 - scroll) * CH + 50
G.dragto(px, py, 413 + 9 * 110 + 50, 1000) ok(pick.digit == 0, "locker gun to slot 0") G.mouse(960, 500) G.press("0") G.step(60) ok(G.handg == pick.guid and #G.carry == 1 and pick.parts == 5, "and into the hands") G.press("B")
local pd = pick.digit to_digit(pick, 6) ok(pick.digit == 6 and at_digit(pd) == nil, "a gun in a slot moves to the new slot, never two")
scroll_to(0) G.press("B") G.mouse(960, 500) G.step(60) G.shot("slots") G.press("B")
G.step(120) local w0 = G.writes G.press("6") G.press("1") G.press("2") G.step(200) ok(G.writes == w0, "changing guns writes nothing to disk")
G.press("B") to_digit(pick, 9) to_digit(pick, 8) G.step(100) ok(G.writes == w0, "nothing is written while the window is open") G.press("B") G.step(120) ok(G.writes == w0 + 1, "one write after closing")
local stored = false for _, x in G.storage["bag-1073741821"] do if x.guid == pick.guid and x.digit == 8 then stored = true end end ok(stored, "and it has the new slot")
G.step(200) G.shot("play") local function drawn() G.draw = {} G.rec = true G.hud() G.rec = false return #G.draw end ok(drawn() > 10, "slots are shown during play")
G.paused = true G.step(60) ok(drawn() == 0, "hidden in the pause menu") G.paused = false G.cut = true G.step(5) ok(drawn() == 0, "hidden in a cutscene") G.cut = false G.step(5) ok(drawn() > 10, "and back")
-- Attachments: a stock gun, a unique one, a fully equipped one.
G.real = {} local function equip(x, list) local k = x.guid G.items[k].parts = #list G.real[k] = list end
local s1, s2, s3 = guns[1], guns[2], guns[3] for i, x in { s1, s2, s3 } do x.hash = 0xA4C51AAE G.items[x.guid].hash = 0xA4C51AAE to_cell(x, i - 1) end
equip(s1, { { 0x12E4FF6F, 1 }, { 0x153ADEB3, 0 } })
equip(s2, { { 0x12E4FF6F, 1 }, { 0x153ADEB3, 1 }, { 0x055ADE9A, 1 }, { 0x4024A027, 1 } })
equip(s3, { { 0x00AD4B14, 1 }, { 0x565D5D55, 1 }, { 0x04FB457E, 1 }, { 0x04F63E8D, 1 }, { 0xB9B8643E, 1 } })
scroll_to(0) G.press("B") G.mouse(1292 + 210, 240) G.step(200)
ok(looks[s1.guid].mag == "7-Round" and not looks[s1.guid].silencer, "a part that is off is not shown")
ok(title_of(s2) == "Bruiser Super400" and title_of(s1) == "Girardi Super400", "a unique gun has its own name")
ok(looks[s2.guid].silencer == "Suppressor" and looks[s3.guid].scope == "Aftermath 3-9× Variable Zoom", "silencer and scope are read")
local all = true for _, x in guns do if shown(x) and not looks[x.guid] then all = false end end ok(all, "every gun is read while the window is open")
G.shot("badges") to_digit(s2, 4) to_digit(s3, 5) G.mouse(960, 500) G.step(5) G.press("4") G.step(60) G.shot("badges2") G.press("B") G.step(200) G.shot("badges-play")
equip(s1, { { 0x153ADEB3, 1 } }) G.press("B") G.mouse(960, 500) G.step(200) ok(looks[s1.guid].silencer ~= nil, "a change made elsewhere is seen when the window opens") G.press("B")
-- Tabs: 1 all, 2 slots, 3 favourites, 4 unique ones.
local function click(x, y) G.mouse(x, y) G.step() G.keys.LMB = true G.step() G.keys.LMB = false G.step(3) end
local function to_tab(i) click(1292 + (i - 0.5) * CW, 175) end
G.press("B") G.step(60) to_tab(3) ok(tab == 3 and select(2, layout()) == 0 and (layout())[0] == nil, "no favourites yet") G.shot("fav-empty")
for _, i in { 3, 7, 12, 20, 21 } do guns[i].fav = true end G.mouse(960, 500) G.step(5) G.shot("fav")
local placed, last = layout() local right = last == 4 for i = 0, 4 do right = right and placed[i] ~= nil and placed[i].fav == true end ok(right, "favourites stand one after another")
local a, b = placed[0], placed[1] local ac, bc = a.cell, b.cell
G.dragto(1292 + 70, 240, 1292 + 210, 240) ok(a.cell == ac and b.cell == bc, "dragging inside a filtered tab moves nothing")
G.dragto(1292 + 210, 240, 413 + 8 * 110 + 50, 1000) ok(b.digit == 9, "but a gun goes to a slot from there") G.step(5) G.shot("fav2")
G.dragto(413 + 8 * 110 + 50, 1000, 1292 + 210, 240) ok(b.digit == nil and b.cell == bc, "and back, keeping its cell")
G.mouse(1292 + 70, 240) G.step() G.press("RMB") ok(a.fav == nil and (layout())[0] == b, "an unmarked one leaves the tab")
to_tab(2) local sl, n2 = layout() local order = true for i = 1, n2 do order = order and (sl[i - 1].digit + 9) % 10 < (sl[i].digit + 9) % 10 end ok(n2 > 1 and order, "slots are in the order of the keys") G.mouse(960, 500) G.step(3) G.shot("tab-slots")
to_tab(4) ok((layout())[0] == s2 and select(2, layout()) == 0, "unique guns only") G.mouse(960, 500) G.step(3) G.shot("unique")
click(1780, 120) ok(s2.cell == 1, "the hidden sort button does nothing") to_tab(1) ok(tab == 1 and scroll == 0, "back to all")
-- Wheel.
G.mouse(960, 500, -120) G.step() ok(scroll == 1, "wheel: one notch, one row") G.mouse(960, 500, -60) G.step() ok(scroll == 1, "half a notch waits") G.mouse(960, 500, -60) G.step(2) ok(scroll == 2, "for the other half")
G.mouse(960, 500, 12000) G.step() ok(scroll == 0, "stops at the top") G.mouse(960, 500, -12000) G.step() ok(scroll == row_count() - VIEW, "and at the bottom") to_tab(3) ok(scroll == 0 and row_count() > VIEW, "a short list still has a scroll bar") to_tab(1)
G.press("B") G.mouse(960, 500, -240) G.step() G.press("B") G.step(2) ok(scroll == 0, "wheel with the window closed is forgotten") G.press("B")
-- A knife that is put away is on the character, at no attach point, and blocks other knives.
G.step(100) local k1, k2 = guns[30], guns[31] G.knife = { [k1.hash] = true, [k2.hash] = true } ok(k1.hash ~= k2.hash, "two kinds of knife")
for _, x in guns do x.digit = nil end k1.digit, k2.digit, s3.digit = 1, 2, 3 s3.parts = 0 -- its parts were replaced by the test
G.carry, G.handg = {}, nil G.press("1") G.step(60) ok(G.handg == k1.guid, "knife in hand") G.press("1") G.step(60) ok(G.handg == nil and G.oncarry(k1.guid) ~= nil, "knife put away, still on the character")
G.press("2") G.step(200) ok(G.handg == k2.guid and #G.carry == 1, "another knife comes out, the first one goes to the locker")
G.press("3") G.step(200) ok(G.handg == s3.guid and #G.carry == 1, "then a gun")
table.insert(G.carry, k1.guid) k1.away = true G.press("2") G.step(200) ok(G.handg == k2.guid and G.oncarry(k1.guid) == nil, "a knife the game itself gave is found too")
local cells, digits, dup = {}, {}, false for _, x in guns do if not x.cell or cells[x.cell] or (x.digit and digits[x.digit]) then dup = true end cells[x.cell or -1] = true if x.digit then digits[x.digit] = true end end ok(not dup, "every gun has its own cell, every digit one gun")
local bad = 0 for _, l in G.logs do if string.find(l, "failed") or string.find(l, "Script error") or string.find(l, "CHANGED") then bad += 1 print(l) end end ok(bad == 0, "no errors in log")
G.draw = {} G.rec = true G.hud() G.rec = false local n = 0 for _, l in G.draw do if string.sub(l, 1, 4) == "img\t" then n += 1 end end ok(n == 0, "nothing is drawn from a file")
G.press("B") G.step(60) selected = guns[1].guid G.step(5) local e = icons[guns[1].hash] ok(big_item == guns[1].hash and buffer.readu32(buffer.fromstring(G.canvas[2].px), 512 * 4 * 9 + 80) == buffer.readu32(G.mem[0x20000000], e.at - 0x20000000 + (e.full_w * 9 + 20) * 4), "the card has the full-size picture")
