-- Fake game + fake VISE for test.py: one inventory, guns with parts, two body slots.
local G = { canvas = {}, mem = {}, items = {}, storage = {}, keys = {}, pressed = {}, handlers = {}, ticks = {}, hud = nil, draw = {}, time = 0, logs = {}, order = {}, rec = false, carry = {}, handg = nil, knife = {} }
local function ghex(n) return string.format("%032X", n) end
local function tobuf(b, hex) for i = 0, 15 do buffer.writeu8(b, i, tonumber(string.sub(hex, i*2+1, i*2+2), 16)) end end
local function fromb(b) local t = {} for i = 0, 15 do t[i+1] = string.format("%02X", buffer.readu8(b, i)) end return table.concat(t) end
function G.add(n, hash, slot, parts) G.items[ghex(n)] = { hash = hash, slot = slot, parts = parts } end
function G.oncarry(g) return table.find(G.carry, g) end
local N = {}
N["PLAYER::PLAYER_PED_ID"] = function() return "ped" end
N["INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_PED"] = function() return G.inv or -1073741821 end
N["INVENTORY::INVENTORY_GET_INVENTORY_ITEM"] = function(_, guid, rec)
  if buffer.readu8(guid, 0) == 0xEE then buffer.fill(rec, 0, 0xEE, 16) buffer.writeu32(rec, 0x38, #G.order) return true end
  local it = G.items[fromb(guid)] if not it then return false end
  buffer.copy(rec, 0, guid, 0, 16) buffer.writeu32(rec, 0x10, it.hash) buffer.writeu32(rec, 0x24, it.slot) buffer.writeu32(rec, 0x38, it.parts) return true end
N["INVENTORY::_INVENTORY_FIND_GUID_AT_SLOT"] = function(_, root, guid) if root ~= 1 then return false end buffer.fill(guid, 0, 0xEE, 16) return true end
N["INVENTORY::_INVENTORY_GET_INVENTORY_ITEM_CHILD"] = function(_, rec, i, child) if buffer.readu8(rec, 0) == 0xEE then local k = G.order[i + 1] local it = k and G.items[k] if not it then return false end tobuf(child, k) buffer.writeu32(child, 0x10, it.hash) buffer.writeu32(child, 0x24, it.slot) buffer.writeu32(child, 0x38, it.parts) return true end
  local real = G.real and G.real[fromb(rec)] and G.real[fromb(rec)][i + 1]
  if real then buffer.writeu32(child, 0x10, real[1]) buffer.writeu32(child, 0x24, 77) buffer.writeu8(child, 0x28, real[2]) return true end
  buffer.writeu32(child, 0x10, 1000 + i) buffer.writeu32(child, 0x24, 77) buffer.writeu8(child, 0x28, 1) return true end
N["WEAPON::GET_CURRENT_PED_WEAPON"] = function(_, out) buffer.writeu32(out, 0, if G.handg then G.items[G.handg].hash else 0x5595784F) return true end
N["WEAPON::_GET_CURRENT_PED_WEAPON_GUID"] = function(_, out) if not G.handg then return false end tobuf(out, G.handg) return true end
N["WEAPON::GET_PED_WEAPON_GUID_AT_ATTACH_POINT"] = function(_, out, p)
  local g if p == 0 then g = G.handg else local rest = {} for _, c in G.carry do if c ~= G.handg and not G.knife[G.items[c].hash] then table.insert(rest, c) end end g = if p == 2 then rest[1] elseif p == 3 then rest[2] elseif p == 9 then rest[3] else nil end
  if not g then return false end tobuf(out, g) return true end
N["INVENTORY::_REMOVE_INVENTORY_ITEMS_BY_GUID"] = function(_, b) local g = fromb(b) local i = G.oncarry(g) if i then table.remove(G.carry, i) end if G.handg == g then G.handg = nil end if G.items[g].slot == 0x1D2757A5 then G.items[g].slot = 0xB0D77466 end return 1 end
N["INVENTORY::_REMOVE_INVENTORY_GUID_FOR_MOVE"] = function(_, b) local g = fromb(b) if not G.oncarry(g) then table.insert(G.carry, g) end return 1 end
N["WEAPON::IS_PED_CARRYING_WEAPON"] = function(_, h) for _, g in G.carry do if G.items[g].hash == h then return true end end return false end
N["WEAPON::SET_CURRENT_PED_WEAPON_BY_GUID"] = function(_, b) local g = fromb(b) if not G.oncarry(g) then return end
  for _, c in G.carry do if c ~= g and G.knife[G.items[c].hash] and G.knife[G.items[g].hash] then return end end G.handg = g end
N["WEAPON::SET_CURRENT_PED_WEAPON"] = function() G.handg = nil end
N["WEAPON::_GET_DEFAULT_UNARMED_WEAPON_HASH"] = function() return 0x5595784F end
N["WEAPON::GET_AMMO_IN_CLIP_BY_INVENTORY_UID"] = function(_, out) buffer.writei32(out, 0, 10) return true end
N["WEAPON::GET_PED_AMMO_TYPE_FROM_WEAPON"] = function() return 5 end
N["WEAPON::GET_PED_AMMO_BY_TYPE"] = function() return 120 end
N["MISC::GET_FRAME_COUNT"] = function() if not G.paused then G.frame = (G.frame or 0) + 1 end return G.frame end
N["ANIMSCENE::_IS_CUTSCENE_PLAYING"] = function() return G.cut == true end
N["CAMERA::IS_SCREEN_FADED_OUT"] = function() return false end
N["PAD::DISABLE_CONTROL_ACTION"] = function() end
local function deep(v) if type(v) ~= "table" then return v end local t = {} for k, x in v do t[k] = deep(x) end return t end
local function D(...) if G.rec then table.insert(G.draw, table.concat({ ... }, "\t")) end end
local function S(...) local t = { ... } for i, v in t do t[i] = tostring(v) end D(table.unpack(t)) end
local FW = 0.43
local fontsz = {}
local clock_s, os, io = os.clock, nil, nil -- the sandbox has none of them
local vise = {
  memory = { read = function(a, n) assert(n >= 1 and n <= 4096)
    for base, b in G.mem do if a >= base and a + n <= base + buffer.len(b) then local out = buffer.create(n) buffer.copy(out, 0, b, a - base, n) return out end end return nil end },
  perf = { now_ms = function() return clock_s() * 1000 end },
  log = function(s) table.insert(G.logs, s) end,
  wait = function() coroutine.yield() end,
  on_tick = function(f) table.insert(G.ticks, { f = f }) end,
  native = { call = function(name, sig, ...) local f = N[name] if not f then error("no native " .. name) end return f(...) end },
  storage = { get = function(k) return deep(G.storage[k]) end, set = function(k, v) G.writes = (G.writes or 0) + 1 G.storage[k] = deep(v) return true end },
  events = { on = function(n, f) G.handlers[n] = f return 1 end, emit = function(n, p) if n == "gun_locker.ask_icons" then G.asked = true else G.window = p end return 0 end },
  input = { is_down = function(k) return G.keys[k] == true end, just_pressed = function(k) return G.pressed[k] == true end },
  ui = {
    viewport_size = function() return G.vw or 1920, G.vh or 1080 end, on_hud = function(f) G.hud = f end,
    draw_rect = function(x,y,w,h,r,g,b,a) S("rect",x,y,w,h,r,g,b,a) end, draw_rect_outline = function(x,y,w,h,r,g,b,a) S("line",x,y,w,h,r,g,b,a) end,
    draw_text = function(x,y,t,r,g,b,a,f) S("text",x,y,t,r,g,b,fontsz[f]) end, draw_image = function(p,x,y,w,h,r,g,b,a) S("img",p,x,y,w,h,a,r,g,b) return true end,
    load_font = function(p, s) table.insert(fontsz, p .. "@" .. s) return #fontsz end,
    measure_text = function(t, f) return utf8.len(t) * tonumber(string.split(fontsz[f], "@")[2]) * FW, 20 end,
    canvas_create = function(w, h) G.tries = (G.tries or 0) + 1 if G.tries < 20 then return nil end table.insert(G.canvas, { w = w, h = h }) return #G.canvas end,
    canvas_update = function(id, px) G.tries += 1 if G.tries < 40 then return false end local c = G.canvas[id] assert(buffer.len(px) == c.w * c.h * 4) c.px, c.new = buffer.tostring(px), true return true end,
    canvas_draw = function(id, x, y, w, h, r, g, b, a) S("canvas", id, x, y, w, h, a, r, g, b) return true end,
    push_clip_rect = function(x,y,w,h) S("clip",x,y,w,h) end, pop_clip_rect = function() S("unclip") end,
  },
}
function G.step(n)
  for _ = 1, n or 1 do
    for _, t in G.ticks do
      if not t.co or coroutine.status(t.co) == "dead" then t.co = coroutine.create(t.f) end
      local ok, e = coroutine.resume(t.co, 1/60) if not ok then error(debug.traceback(t.co, e)) end
    end
    G.pressed = {} G.hud()
  end
end
function G.press(k) G.pressed[k] = true G.step(30) end
function G.mouse(x, y, wheel) local k = (G.vh or 1080) / 1080 G.handlers["gun_locker.cursor"]({ wheel = wheel, x = x * k, y = y * k, w = G.vw or 1920, h = G.vh or 1080 }) end
function G.dragto(x1, y1, x2, y2) G.mouse(x1, y1) G.step() G.keys.LMB = true G.step() G.mouse((x1+x2)/2, (y1+y2)/2) G.step() G.mouse(x2, y2) G.step() G.keys.LMB = false G.step(40) end
local HEX = {} for i = 0, 255 do HEX[string.char(i)] = string.format("%02x", i) end
function G.sheets() for id, c in G.canvas do if c.new then c.new = false print("CANVAS " .. id .. " " .. c.w .. " " .. c.h .. " " .. (string.gsub(c.px, ".", HEX))) end end end
function G.shot(name) G.sheets() G.draw = {} G.rec = true G.hud() G.rec = false print("SHOT " .. name) for _, l in G.draw do print(l) end print("END") end
