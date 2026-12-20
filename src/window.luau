
------------------------------------------------------------------ window state (1080p units)

local COLS, VIEW = 4, 7
local CW, CH = 140, 98
local GRID_Y, SLOT_Y = 204, 962
local TABS = { "All", "Slots", "Favorites", "Unique" }
local DIR = "gun_locker/" -- the plugin puts the fonts there

type Drag = { guid: string, x: number, y: number, dx: number, dy: number, on: boolean, digit: number? }
local open = false
local scale = 1.0 -- pixels per unit
local screen_w = 1920.0
local mx, my = 960.0, 540.0
local cursor_seen = -1.0 -- clock of the last cursor event
local system_arrow = false -- the plugin shows the real one
local opened_at = 0.0
local scroll = 0 -- rows
local wheel = 0.0 -- notches not used yet
local tab = 1 -- of TABS
local bar = false -- the scroll bar is being dragged
local read_locker = true
local selected = ""
local drag: Drag? = nil
local jobs: { (any, number) -> () } = {}
local hidden = false -- pause menu, cutscene, black screen: no slots
local frame_count, frame_at = -1, 0.0
local release_until = 0.0

-- ViceHook knows fewer key names, and its scripts do not see the mouse: the plugin sends the buttons.
local KEYS: { [string]: number } = { ESC = 27, PGUP = 33, PGDN = 34 }
local buttons, buttons_before = 0, 0 -- bit 0 left, bit 1 right
local function pressed(key: string): boolean
    if VICEHOOK and key == "RMB" then
        return bit32.btest(buttons, 2) and not bit32.btest(buttons_before, 2)
    end
    return vise.input.just_pressed(VICEHOOK and KEYS[key] or key :: any)
end

local function bag_x(): number
    return screen_w - 640
end

local function slot_x(index: number): number -- 0..9
    return screen_w / 2 - 547 + index * 110
end

local function in_tab(g: Gun, which: number): boolean
    if which == 2 then
        return g.digit ~= nil
    elseif which == 3 then
        return g.fav == true
    elseif which == 4 then
        local look = looks[g.guid]
        return look ~= nil and look.unique ~= nil
    end
    return true
end

-- Which gun is in which place of the grid, and the last place taken. The first tab shows
-- the guns where the player put them, the others one after another.
local function layout(): ({ [number]: Gun }, number)
    local places: { [number]: Gun } = {}
    local list: { Gun } = {}
    local last = 0
    for _, g in guns do
        if g.cell and shown(g) and in_tab(g, tab) then
            if tab == 1 then
                places[g.cell] = g
                last = math.max(last, g.cell)
            else
                table.insert(list, g)
            end
        end
    end
    if tab == 1 then
        return places, last
    end
    table.sort(list, function(a, b)
        if tab == 2 then
            return ((a.digit or 0) + 9) % 10 < ((b.digit or 0) + 9) % 10
        end
        return (a.cell or 0) < (b.cell or 0)
    end)
    for i, g in list do
        places[i - 1] = g
    end
    return places, math.max(0, #list - 1)
end

-- One empty row to drop into, and always something to scroll.
local function row_count(): number
    local _, last = layout()
    return math.max(VIEW + 1, last // COLS + 2)
end

local function scroll_to(row: number)
    scroll = math.clamp(math.round(row), 0, row_count() - VIEW)
end

local function on_bar(x: number, y: number): boolean
    return x >= bag_x() + 572 and x < bag_x() + 592 and y >= GRID_Y and y < GRID_Y + CH * VIEW
end

local function cell_at(x: number, y: number): number?
    local cx, cy = math.floor((x - bag_x() - 12) / CW), math.floor((y - GRID_Y) / CH)
    if cx >= 0 and cx < COLS and cy >= 0 and cy < VIEW then
        return (cy + scroll) * COLS + cx
    end
    return nil
end

local function digit_at(x: number, y: number): number?
    for i = 0, 9 do
        local sx = slot_x(i)
        if x >= sx and x < sx + 104 and y >= SLOT_Y and y < SLOT_Y + 84 then
            return (i + 1) % 10
        end
    end
    return nil
end

local function gun_under(x: number, y: number): Gun?
    local digit = digit_at(x, y)
    if digit then
        return at_digit(digit)
    end
    local cell = cell_at(x, y)
    return if cell then (layout())[cell] else nil
end

local function tab_at(x: number, y: number): number?
    local i = math.floor((x - bag_x() - 12) / CW) + 1
    return if y >= 150 and y < 200 and TABS[i] then i else nil
end

local function open_tab(i: number)
    if tab ~= i then
        tab, scroll = i, 0
    end
end

local function on_sort(x: number, y: number): boolean
    return tab == 1 and x >= bag_x() + 430 and x < bag_x() + 584 and y >= 90 and y < 150
end

local function set_open(on: boolean)
    open = on
    drag, bar, wheel = nil, false, 0
    if on then
        read_locker = true
        looked = {}
        opened_at = clock
    else
        release_until = clock + 0.35
        buttons = 0 -- the plugin sends them only while the window is open
    end
    vise.events.emit("gun_locker.open", on)
end

vise.events.on("gun_locker.cursor", function(p: any)
    if type(p) == "table" and type(p.x) == "number" and type(p.y) == "number" and type(p.h) == "number" and p.h > 0 then
        mx, my = p.x * 1080 / p.h, p.y * 1080 / p.h
        cursor_seen = clock
        system_arrow = p.arrow == true
        buttons = p.buttons or 0
        if type(p.wheel) == "number" then -- 120 is one notch
            wheel += p.wheel / 120
        end
    end
end)

-- Gameplay actions off while the window is open; walking stays on.
local BLOCK = {
    0x4CF871D0, 0x0F39B3D4, 0x972F8D1E, 0xE8342FF2, 0x580C4473, 0xAC4BD4F1, 0xCEFD9220, 0x07CE1E61, 0xF84FA74F,
    0xB2F377E8, 0xE30CD707, 0xDE794E3E, 0xB73BCA77, 0xF19BE385, 0x9469BE68, 0xCEE12B50, 0xD0842EDF, 0xF78D7337,
    0xF8982F00, 0xF6BB7378, 0x424BD2D2, 0x889A626F,
    @@LOOK@@, -- look left-right, up-down: the mouse belongs to the window
}

local function mouse_down()
    local g, to_tab = gun_under(mx, my), tab_at(mx, my)
    if to_tab then
        open_tab(to_tab)
    elseif on_sort(mx, my) then
        sort_cells()
    elseif on_bar(mx, my) then
        bar = true
    elseif g then
        local dx, dy = CW / 2, CH / 2
        if cell_at(mx, my) then
            dx, dy = (mx - bag_x() - 12) % CW, (my - GRID_Y) % CH
        end
        drag = { guid = g.guid, x = mx, y = my, dx = dx, dy = dy, on = false, digit = digit_at(mx, my) }
        selected = g.guid
    end
end

local function mouse_up()
    local d = drag
    drag = nil
    if not d then
        return
    end
    local g = find(d.guid)
    if not g then
        return
    end
    local digit, cell, from = digit_at(mx, my), cell_at(mx, my), d.digit
    if not d.on then
        if from then
            table.insert(jobs, function(ped, inv)
                use(ped, inv, from)
            end)
        end
    elseif digit then
        to_digit(g, digit)
    elseif cell and from then
        table.insert(jobs, function(ped, inv)
            clear_digit(ped, inv, g)
        end)
    elseif cell and tab == 1 then
        to_cell(g, cell)
    end
end

------------------------------------------------------------------ pictures

-- The plugin takes the guns' pictures out of the game and tells where they are in memory:
-- small ones on one sheet, full-size ones next to it. The sheet's free rows hold the mod's own
-- pictures. Drawing files instead made the runner look each path up on the disk every time.
local SHEET, OWN_Y = 1024, 920 -- as in plugin/game_icons.hpp
local BIG_W, BIG_H = 512, 256
type Icon = { x: number, y: number, w: number, h: number, full_w: number, full_h: number, at: number }
local sheet: number? = nil
local icons: { [number]: Icon } = {}
local own: { [string]: { number } } = {} -- x, y, w, h
local big: number? = nil -- a canvas with one full-size picture
local big_item = 0 -- whose

-- Attachments, signs and the arrow: name, x, y, w, h, palette, pixels. Made by tools/draw_own.py.
local OWN: { { any } } = {
@@OWN@@
}

local own_pixels: buffer? = nil -- ViceHook only: the sheet's rows from OWN_Y on

local function unpack_own(pixels: buffer)
    for _, s in OWN do
        local x0, y0, w, h, data = s[2], s[3] + OWN_Y, s[4], s[5], buffer.fromstring(s[7])
        own[s[1]] = { x0, y0, w, h }
        local colors = {}
        for i = 0, #s[6] // 8 - 1 do
            local c = tonumber(string.sub(s[6], i * 8 + 1, i * 8 + 8), 16) or 0
            -- "#" is the first character, "\\" is not used
            colors[if i + 35 < 92 then i + 35 else i + 36] = bit32.byteswap(c)
        end
        local at = 0
        local i, n = 0, buffer.len(data)
        while i < n do
            local c = buffer.readu8(data, i)
            if c == 33 then
                i += 1
                c = buffer.readu8(data, i)
                at += if c < 92 then c - 34 else c - 35
            else
                buffer.writeu32(pixels, ((y0 + at // w) * SHEET + x0 + at % w) * 4, colors[c])
                at += 1
            end
            i += 1
        end
        lap("own pictures")
        pause()
    end
end

-- Pixels from the plugin's memory; the runner gives at most 4096 bytes at a time.
local function copy(from: number, to: buffer, at: number, size: number): boolean
    for done = 0, size - 1, 4096 do
        local piece = vise.memory.read(from + done, math.min(4096, size - done))
        if not piece then
            return false
        end
        buffer.copy(to, at + done, piece)
    end
    return true
end

local answer: any = nil
vise.events.on("gun_locker.icons", function(p: any)
    answer = p
end)

-- Spread over frames: a script gets a limited time per frame.
local function load_pictures()
    local pixels = buffer.create(SHEET * SHEET * 4)
    unpack_own(pixels)
    if VICEHOOK then
        own_pixels = buffer.create(SHEET * (SHEET - OWN_Y) * 4)
        buffer.copy(own_pixels :: buffer, 0, pixels, SHEET * OWN_Y * 4)
    end
    -- The runner starts drawing only some seconds after the game's first frame; no canvas before that.
    local id: number? = nil
    while true do
        id = id or vise.ui.canvas_create(SHEET, SHEET)
        if id and vise.ui.canvas_update(id, pixels, SHEET * 4) then
            break
        end
        vise.wait(250)
    end
    mark = vise.perf.now_ms()
    sheet = id
    vise.events.emit("gun_locker.ask_icons", true)
    local asked = clock
    while not answer and clock - asked < 20 do
        pause()
    end
    if not answer then
        log("no answer from the plugin, names are shown")
        return
    end
    local from, full = tonumber(answer.atlas, 16), tonumber(answer.full, 16)
    local list, count = tonumber(answer.entries, 16), answer.count or 0
    local entries = buffer.create(count * 32)
    if not from or not full or not list or count == 0 or not copy(list, entries, 0, count * 32) then
        log("no gun pictures from the plugin, names are shown")
        return
    end
    for y = 0, OWN_Y - 1, 40 do
        if not copy(from + y * SHEET * 4, pixels, y * SHEET * 4, 40 * SHEET * 4) then
            log("the pictures cannot be read")
            return
        end
        lap("pictures")
        pause()
    end
    if not id or not vise.ui.canvas_update(id, pixels, SHEET * 4) then
        log("the pictures cannot be drawn")
        return
    end
    for at = 0, count * 32 - 1, 32 do
        local function field(i: number): number
            return buffer.readu32(entries, at + i * 4)
        end
        icons[field(0)] = { x = field(1), y = field(2), w = field(3), h = field(4), full_w = field(5), full_h = field(6), at = full + field(7) * 4 }
    end
    big = vise.ui.canvas_create(BIG_W, BIG_H)
    log("pictures are in memory")
end

-- The full-size picture for the card of the selected gun.
local function load_big(item: number)
    local e = icons[item]
    big_item = item
    if not e or not big or e.full_w > BIG_W or e.full_h > BIG_H then
        return
    end
    local rows, pixels = buffer.create(e.full_w * e.full_h * 4), buffer.create(BIG_W * BIG_H * 4)
    if copy(e.at, rows, 0, buffer.len(rows)) then
        for y = 0, e.full_h - 1 do
            buffer.copy(pixels, y * BIG_W * 4, rows, y * e.full_w * 4, e.full_w * 4)
        end
        vise.ui.canvas_update(big, pixels, BIG_W * 4)
    end
end

------------------------------------------------------------------ ticks

vise.on_tick(function(dt)
    clock += dt
    mark = vise.perf.now_ms()
    -- The pause menu stops the game's frame counter, but not the scripts.
    local count = call("MISC::GET_FRAME_COUNT", "->i32") or 0
    if count ~= frame_count then
        frame_count, frame_at = count, clock
    end
    hidden = clock - frame_at > 0.2
        or call("ANIMSCENE::_IS_CUTSCENE_PLAYING", "->b") == true
        or call("CAMERA::IS_SCREEN_FADED_OUT", "->b") == true
    if not open and clock > release_until then
        return
    end
    for _, action in BLOCK do
        call("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, action, false)
    end
    lap("controls")
end)

-- The next gun whose attachments should be read: slots and visible cells first, the rest with the window open.
local function next_look(): Gun?
    local later: Gun? = nil
    local near: { [string]: boolean } = {}
    if open then
        local places = layout()
        for i = scroll * COLS, (scroll + VIEW) * COLS - 1 do
            local g = places[i]
            if g then
                near[g.guid] = true
            end
        end
    end
    for _, g in guns do
        if not looked[g.guid] and shown(g) then
            if g.digit or near[g.guid] then
                return g
            end
            later = later or g
        end
    end
    return if open then later else nil
end

-- Keys and mouse. Moves in the game take time, so they go to the job loop below.
local was_left = false
vise.on_tick(function()
    mark = vise.perf.now_ms()
    if pressed("B") then
        set_open(not open)
    elseif open and pressed("ESC") then
        set_open(false)
    end
    for digit = 0, 9 do
        if pressed(tostring(digit)) then
            local g = if open and cursor_seen >= opened_at then gun_under(mx, my) else nil
            if g then
                to_digit(g, digit)
            else
                if #jobs < 2 then
                    table.insert(jobs, function(ped, inv)
                        use(ped, inv, digit)
                    end)
                end
            end
        end
    end
    local left = if VICEHOOK then bit32.btest(buttons, 1) else vise.input.is_down("LMB")
    if open then
        if left and not was_left then
            mouse_down()
        elseif not left and was_left then
            mouse_up()
        end
        local d = drag
        local g = gun_under(mx, my)
        bar = bar and left
        if bar then
            local rows = row_count()
            scroll_to((my - GRID_Y) / (CH * VIEW) * rows - VIEW / 2)
        elseif d then
            if math.abs(mx - d.x) + math.abs(my - d.y) > 8 then
                d.on = true
            end
        elseif g then
            selected = g.guid
            if pressed("RMB") then
                toggle_fav(g)
            end
        end
        local notches = if wheel >= 0 then math.floor(wheel) else math.ceil(wheel)
        wheel -= notches
        if notches ~= 0 and not bar then
            scroll_to(scroll - notches)
        elseif pressed("PGDN") then
            scroll_to(scroll + VIEW - 1)
        elseif pressed("PGUP") then
            scroll_to(scroll - VIEW + 1)
        elseif pressed("DOWN") then
            scroll_to(scroll + 1)
        elseif pressed("UP") then
            scroll_to(scroll - 1)
        else
            scroll_to(scroll) -- the list may have become shorter
        end
    end
    was_left, buttons_before = left, buttons
    lap("input")
end)

-- Apart from the main loop: the locker works while the pictures are on their way.
vise.on_tick(function()
    load_pictures()
    while true do
        vise.wait(60000)
    end
end)

vise.on_tick(function()
    vise.events.emit("gun_locker.open", false)
    log("loaded")
    local next_sync, extra_since = 0.0, -1.0
    while true do
        mark = vise.perf.now_ms()
        local ped = call("PLAYER::PLAYER_PED_ID", "->h")
        local inv = ped and call("INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_PED", "h->i32", ped)
        if ped and (inv == JASON or inv == LUCIA) then
            if inv ~= inv_now then
                read_locker = true
                scroll = 0
            end
            if clock >= next_sync or #jobs > 0 or inv ~= inv_now then
                sync(ped, inv)
                lap("sync")
                next_sync = clock + 0.5
                -- A second gun on the character (picked up): the one in hand stays, the rest go in.
                local body = on_body(ped, inv)
                if #body < 2 or #jobs > 0 then
                    extra_since = -1
                elseif extra_since < 0 then
                    extra_since = clock
                elseif clock - extra_since > 1.5 then
                    extra_since = -1
                    local keep = body[1].guid
                    if hand == "" then
                        for _, b in body do
                            local g = find(b.guid)
                            if g and g.digit then
                                keep = b.guid
                                break
                            end
                        end
                    end
                    table.insert(jobs, function(p, i)
                        if stow_others(p, i, keep) then
                            say("Second gun put into the locker")
                        end
                    end)
                end
            end
            if read_locker and inv == inv_now then
                read_locker = false
                add_locker(inv)
            end
            if unsaved and not open and #jobs == 0 and clock - changed_at > 1 then
                mark = vise.perf.now_ms()
                write_changes()
                lap("write")
            end
            local job = table.remove(jobs, 1)
            if job then
                local started = clock
                local ok, err = pcall(job, ped, inv)
                if not ok then
                    say("Script error, see vise.log")
                    log(tostring(err))
                end
                hand = hand_guid(ped)
                infos = {}
                log(string.format("done in %.2f s", clock - started))
            end
            local unread = next_look()
            if unread and inv == inv_now then
                read_look(inv, unread) -- one gun per frame
                lap("parts")
            end
            if open and selected ~= "" and not infos[selected] then
                local g = find(selected)
                if g then
                    read_info(ped, inv, g)
                    lap("ammo")
                end
            end
            local shown_gun = if open then find(selected) else nil
            if shown_gun and shown_gun.hash ~= big_item then
                load_big(shown_gun.hash)
                lap("big picture")
            end
        else
            table.clear(jobs)
        end
        vise.wait(0)
    end
end)

------------------------------------------------------------------ drawing

@@VICEHOOK@@
local fonts: { [string]: number } = {}
local function font(bold: boolean, size: number): number?
    local px = math.clamp(math.round(size * scale), 6, 128)
    local key = (if bold then "b" else "t") .. px
    if not fonts[key] then
        local id = ui.load_font(DIR .. (if bold then "bold.ttf" else "text.ttf"), px)
        if id then
            fonts[key] = id
        end
    end
    return fonts[key]
end

local function box(x: number, y: number, w: number, h: number, r: number, g: number, b: number, a: number)
    ui.draw_rect(x * scale, y * scale, w * scale, h * scale, r / 255, g / 255, b / 255, a, 0)
end

local function frame(x: number, y: number, w: number, h: number, a: number)
    ui.draw_rect_outline(x * scale, y * scale, w * scale, h * scale, 1, 1, 1, a, 0, math.max(1, scale))
end

-- A rectangle of a canvas, drawn through a clip rectangle.
local function cut(canvas: number, side_w: number, side_h: number, from: { number }, x: number, y: number, w: number, h: number, r: number, g: number, b: number, a: number)
    x, y, w, h = x * scale, y * scale, w * scale, h * scale
    if part then
        part(canvas, from, x, y, w, h, a)
        return
    end
    local kx, ky = w / from[3], h / from[4]
    ui.push_clip_rect(x, y, w, h)
    ui.canvas_draw(canvas, x - from[1] * kx, y - from[2] * ky, side_w * kx, side_h * ky, r, g, b, a)
    ui.pop_clip_rect()
end

-- One of the mod's own pictures.
local function image(name: string, x: number, y: number, w: number, h: number, r: number, g: number, b: number, a: number)
    if sheet and own[name] then
        local id = if VICEHOOK and (r ~= 1 or g ~= 1 or b ~= 1) then recolor(name, r, g, b) else nil
        if id then
            part(id, { 0, 0, own[name][3], own[name][4] }, x * scale, y * scale, w * scale, h * scale, a)
            return
        end
        cut(sheet, SHEET, SHEET, own[name], x, y, w, h, r, g, b, a)
    end
end

local function width(value: string, size: number, bold: boolean): number
    local w = ui.measure_text(value, font(bold, size))
    return w / scale
end

-- align: 0 left, 1 right, 0.5 centre
local function text(x: number, y: number, value: string, size: number, bold: boolean, shade: number, align: number?)
    local left = if align then x - width(value, size, bold) * align else x
    local s = shade / 255
    ui.draw_text(left * scale, y * scale, value, s, s, s, 1, font(bold, size))
end

-- Attachments drawn over the gun: kind, size in mm, where it goes, shift in mm, and which of
-- its own points lands there (0 left or top, 1 right or bottom). Pictures: tools/draw_own.py.
type Piece = { kind: string, w: number, h: number, at: string, dx: number, dy: number, ax: number, ay: number }
local GUN_PARTS: { Piece } = {
    { kind = "grip", w = 40, h = 95, at = "low", dx = -70, dy = -10, ax = 0.5, ay = 0 },
    { kind = "light", w = 95, h = 40, at = "low", dx = 25, dy = -6, ax = 0.5, ay = 0 },
    { kind = "silencer", w = 180, h = 40, at = "muzzle", dx = -8, dy = 0, ax = 0, ay = 0.5 },
    { kind = "muzzle", w = 60, h = 34, at = "muzzle", dx = -8, dy = 0, ax = 0, ay = 0.5 },
    { kind = "optic", w = 75, h = 62, at = "top", dx = 0, dy = 8, ax = 0.5, ay = 1 },
    { kind = "scope", w = 290, h = 78, at = "top", dx = 0, dy = 8, ax = 0.5, ay = 1 },
}

-- Factory flash hiders are in the gun's picture already, and a choke is inside the barrel.
local function notable(kind: string, name: string?): boolean
    return name ~= nil and not (kind == "muzzle" and (string.find(name, "Flash Hider$") or string.find(name, "Choke$")))
end

-- The gun as it is now, fitted into the box together with what sticks out of it.
local function picture(g: Gun, x: number, y: number, w: number, h: number, alpha: number): boolean
    local weapon, look, icon = WEAPONS[g.hash], looks[g.guid], icons[g.hash]
    local iw, ih = weapon and weapon.w, weapon and weapon.h
    if not (weapon and icon and sheet and iw and ih) then
        return false
    end
    local x0, y0, x1, y1 = 0, 0, iw, ih
    local pieces: { { file: string, x: number, y: number, w: number, h: number } } = {}
    local mm = weapon.mm
    if look and mm then
        for _, p in GUN_PARTS do
            local at: { number }? = (weapon :: any)[p.at]
            if at and notable(p.kind, look[p.kind]) and not (p.kind == "scope" and weapon.scoped) then
                local pw, ph = p.w * mm, p.h * mm
                local px, py = at[1] + p.dx * mm - pw * p.ax, at[2] + p.dy * mm - ph * p.ay
                table.insert(pieces, { file = p.kind, x = px, y = py, w = pw, h = ph })
                x0, y0 = math.min(x0, px), math.min(y0, py)
                x1, y1 = math.max(x1, px + pw), math.max(y1, py + ph)
            end
        end
    end
    local k = math.min(w / (x1 - x0), h / (y1 - y0))
    local ox, oy = x + (w - (x1 - x0) * k) / 2 - x0 * k, y + (h - (y1 - y0) * k) / 2 - y0 * k
    if big and w > 200 and big_item == g.hash and icon.full_w <= BIG_W and icon.full_h <= BIG_H then
        cut(big, BIG_W, BIG_H, { 0, 0, icon.full_w, icon.full_h }, ox, oy, iw * k, ih * k, 1, 1, 1, alpha)
    else
        cut(sheet, SHEET, SHEET, { icon.x, icon.y, icon.w, icon.h }, ox, oy, iw * k, ih * k, 1, 1, 1, alpha)
    end
    for _, p in pieces do
        image(p.file, ox + p.x * k, oy + p.y * k, p.w * k, p.h * k, 1, 1, 1, alpha)
    end
    return true
end

local function heart(x: number, y: number, size: number, dark: boolean)
    image("fav", x, y, size, size, if dark then 0.13 else 1, if dark then 0.13 else 0.42, if dark then 0.13 else 0.6, 1)
end

-- What the picture does not show: a star on a unique gun and, in the grid, rounds in the magazine.
local function badges(g: Gun, right: number, y: number, size: number, dark: boolean, with_mag: boolean)
    local look = looks[g.guid]
    if not look then
        return
    end
    local shade = if dark then 32 else 249
    local s = shade / 255
    local rounds = if with_mag and look.mag then string.match(look.mag, "%d+") else nil
    if rounds then
        text(right, y - 3, rounds, 17, true, shade, 1)
        right -= width(rounds, 17, true) + size + 1
        image("mag", right, y, size, size, s, s, s, 1)
        right -= 3
    end
    if look.unique then
        image("unique", right - size, y, size, size,
            if dark then s else 1, if dark then s else 0.82, if dark then s else 0.36, 1)
    end
end

local function clipped(x: number, y: number, w: number, h: number, body: () -> ())
    ui.push_clip_rect(x * scale, y * scale, w * scale, h * scale)
    body()
    ui.pop_clip_rect()
end

local function lifted(g: Gun): number
    return if drag and drag.on and drag.guid == g.guid then 0.25 else 1
end

-- Full size in the window, half size during play.
local function draw_slots()
    local dragging = drag ~= nil and drag.on
    local target = if dragging then digit_at(mx, my) else nil
    local k = if open then 1 else 0.5
    local y, sw, sh = SLOT_Y + 84 * (1 - k), 104 * k, 84 * k
    for i = 0, 9 do
        local digit = (i + 1) % 10
        local x = screen_w / 2 + (slot_x(i) - screen_w / 2) * k
        local g = at_digit(digit)
        local in_hand = g ~= nil and g.guid == hand
        if target == digit then
            box(x, y, sw, sh, 120, 116, 140, 0.95)
        elseif in_hand then
            box(x, y, sw, sh, 253, 138, 180, 0.95)
        else
            box(x, y, sw, sh, 22, 21, 31, if open then 0.88 else 0.6)
        end
        local lit = target == digit or (open and g ~= nil and g.guid == selected)
        frame(x, y, sw, sh, if lit then 1 elseif dragging then 0.6 else 0.16)
        local shade = if in_hand and target ~= digit then 32 else 249
        local drawn = g ~= nil and picture(g, x + 10 * k, y + 22 * k, 84 * k, 54 * k, lifted(g))
        text(x + 7 * k, y + k, tostring(digit), if open then 21 else 14, true, shade)
        if g then
            badges(g, x + sw - 4 * k, y + 5 * k, if open then 17 else 11, shade == 32, false)
            if g.fav and open then
                heart(x + sw - 18, y + sh - 18, 14, shade == 32)
            end
        end
        if g and not drawn then
            clipped(x + 4 * k, y, 96 * k, sh, function()
                text(x + 7 * k, y + 40 * k, name_of(g.hash), if open then 17 else 12, false, shade)
            end)
        end
    end
end

local function draw_bag()
    local x, gx = bag_x(), bag_x() + 12
    local places = layout()
    local counts = { 0, 0, 0, 0 }
    for _, g in guns do
        if g.cell and shown(g) then
            for i in TABS do
                counts[i] += if in_tab(g, i) then 1 else 0
            end
        end
    end
    box(x, 90, 584, 852, 22, 21, 31, 0.88)
    text(x + 18, 103, if inv_now == LUCIA then "Lucia's Locker" else "Jason's Locker", 30, true, 249)
    if tab == 1 then
        text(x + 566, 108, "Sort", 22, false, if on_sort(mx, my) then 249 else 185, 1)
    end
    box(x, 149, 584, 1, 255, 255, 255, 0.11)
    for i, name in TABS do
        local lit = i == tab or tab_at(mx, my) == i
        text(gx + (i - 0.5) * CW, 161, name .. " " .. counts[i], 21, i == tab, if lit then 249 else 185, 0.5)
        if i == tab then
            box(gx + (i - 1) * CW + 8, 194, CW - 16, 3, 253, 138, 180, 1)
        end
    end
    box(gx, GRID_Y, CW * COLS, CH * VIEW, 255, 255, 255, 0.045)
    for i = 0, COLS do
        box(gx + i * CW, GRID_Y, 1, CH * VIEW, 255, 255, 255, 0.11)
    end
    for i = 0, VIEW do
        box(gx, GRID_Y + i * CH, CW * COLS, 1, 255, 255, 255, 0.11)
    end
    for i = 0, VIEW * COLS - 1 do
        local g = places[scroll * COLS + i]
        if g then
            local cx, cy = gx + i % COLS * CW + 1, GRID_Y + i // COLS * CH + 1
            local in_hand, picked = g.guid == hand, g.guid == selected
            if in_hand then
                box(cx, cy, CW - 1, CH - 1, 253, 138, 180, 0.9)
            elseif picked then
                box(cx, cy, CW - 1, CH - 1, 92, 88, 110, 0.96)
            else
                box(cx, cy, CW - 1, CH - 1, 62, 60, 76, 0.94)
            end
            frame(cx, cy, CW - 1, CH - 1, if picked then 1 else 0.2)
            picture(g, cx + 8, cy + 23, CW - 17, CH - 49, lifted(g))
            badges(g, cx + CW - 7, cy + 5, 16, in_hand, true)
            if g.digit then
                -- In a quick slot: a pink frame and the digit.
                for n = 0, 2 do
                    ui.draw_rect_outline((cx + n) * scale, (cy + n) * scale, (CW - 1 - n * 2) * scale, (CH - 1 - n * 2) * scale,
                        253 / 255, 138 / 255, 180 / 255, 1, 0, math.max(1, scale))
                end
                box(cx, cy, 24, 26, 253, 138, 180, 1)
                text(cx + 12, cy, tostring(g.digit), 21, true, 32, 0.5)
            end
            if g.fav then
                heart(cx + CW - 21, cy + CH - 21, 15, in_hand)
            end
            clipped(cx + 4, cy, CW - (if g.fav then 27 else 9), CH, function()
                text(cx + 6, cy + CH - 24, title_of(g), 17, false, if in_hand then 32 else 222)
            end)
        end
    end
    if counts[tab] == 0 then
        text(gx + CW * COLS / 2, GRID_Y + CH * 3, if tab == 3 then "Empty: right-click a gun to add it here" else "Empty", 22, false, 185, 0.5)
    end
    local cell = if drag and drag.on and (tab == 1 or drag.digit) then cell_at(mx, my) else nil
    if cell then
        local cx, cy = gx + cell % COLS * CW, GRID_Y + (cell // COLS - scroll) * CH
        box(cx, cy, CW, CH, 255, 255, 255, 0.26)
        frame(cx, cy, CW, CH, 1)
    end
    local track, rows = CH * VIEW, row_count()
    box(gx + CW * COLS + 3, GRID_Y, 8, track, 255, 255, 255, 0.12)
    box(gx + CW * COLS + 3, GRID_Y + track * scroll / rows, 8, track * VIEW / rows, 255, 255, 255,
        if bar or on_bar(mx, my) then 0.9 else 0.55)
    text(x + 18, 903, "Guns: " .. counts[tab], 22, false, 185)
    text(x + 566, 903, "Scroll: wheel, bar, PgUp, PgDn", 22, false, 185, 1)
end

local CARD = { { "unique", "Version" }, { "scope", "Optic" }, { "optic", "Optic" }, { "silencer", "Muzzle" }, { "muzzle", "Muzzle" },
    { "mag", "Magazine" }, { "light", "Light" }, { "grip", "Foregrip" } }
local function draw_info()
    local g = find(selected)
    if not g or not shown(g) then
        return
    end
    local info, look = infos[g.guid], looks[g.guid]
    local rows: { { string } } = {}
    for _, row in CARD do
        local name = look and look[row[1]]
        if name then
            table.insert(rows, { row[2], name })
        end
    end
    table.insert(rows, { "Loaded", if info then tostring(info.clip) else "" })
    table.insert(rows, { "Ammo", if info then tostring(info.ammo) else "" })
    table.insert(rows, { "Slot", if g.digit then tostring(g.digit) else "none" })
    local h = 240 + #rows * 34
    box(56, 90, 400, h, 22, 21, 31, 0.88)
    clipped(56, 90, 396, h, function()
        text(74, 103, name_of(g.hash), 30, true, 249)
    end)
    text(74, 142, if g.guid == hand then "In hand" elseif not g.away then "On the character" else "In the locker", 22, false, 185)
    picture(g, 74, 184, 364, 120, 1)
    for i, row in rows do
        text(74, 286 + i * 34, row[1], 22, false, 185)
        text(438, 286 + i * 34, row[2], 22, false, 249, 1)
    end
end

ui.on_hud(function()
    local w, h = ui.viewport_size()
    if h <= 0 then
        return
    end
    scale = h / 1080
    screen_w = w / scale
    if open then
        box(0, 0, screen_w, 1080, 14, 10, 20, 0.34)
        draw_info()
        draw_bag()
        text(56, 962, "Drag: to a slot and back", 20, false, 249)
        text(56, 988, "Right-click: favorite on / off", 20, false, 249)
        text(56, 1014, "1-0: gun under the cursor to a slot", 20, false, 249)
    end
    if open or (not hidden and inv_now ~= 0) then
        draw_slots()
    end
    if clock < toast_until then
        local tw = width(toast, 22, false)
        local y = if open then 900 else 948
        box(screen_w / 2 - tw / 2 - 18, y, tw + 36, 44, 22, 21, 31, 0.88)
        text(screen_w / 2, y + 8, toast, 22, false, 249, 0.5)
    end
    if not open then
        return
    end
    if cursor_seen < opened_at then
        if clock - opened_at > 0.5 then
            text(screen_w / 2, 520, "No cursor: restart the game so that its plugin loads", 24, true, 249, 0.5)
        end
        return
    end
    local d = drag
    local g = if d and d.on then find(d.guid) else nil
    if d and g then
        picture(g, mx - d.dx + 8, my - d.dy + 6, CW - 17, CH - 31, 1)
    end
    if not system_arrow then
        image("arrow", mx - 2, my - 1.5, 24, 32, 1, 1, 1, 1)
    end
end)
