------------------------------------------------------------------ ViceHook

-- ViceHook's ViceLuau runs this script as it is, but draws all text in one size, cannot colour
-- a canvas and cuts pictures roughly. ViceHook itself can do it all, so there the plugin draws:
-- this part only writes down what, and sends it when it has changed.
local ui: any = vise.ui
local part: any = nil -- draws a rectangle of a canvas
if VICEHOOK then
    -- Width of each character in 1/1000 of the font's size, made by build.py.
    local WIDTHS: { { [string]: number } } = {
@@WIDTHS@@
    }
    local CHAR = "[\0-\127\194-\244][\128-\191]*" -- one character in UTF-8
    local EM = 1 / 1.2 -- VISE counts a font's size from its top to its bottom
    local PART = 24000 -- an event holds 32 KiB
    local view_w, view_h = 0, 0
    local fonts_made: { { bold: boolean, px: number } } = {}
    local list: { string } = {}
    local sent, sent_at = "", -1.0
    local clip: { number }? = nil

    vise.events.on("gun_locker.screen", function(p: any)
        if type(p) == "table" and type(p.w) == "number" and type(p.h) == "number" then
            view_w, view_h = p.w, p.h
        end
    end)

    local function rgba(r: number, g: number, b: number, a: number): string
        local function byte(v: number): number
            return math.clamp(math.round(v * 255), 0, 255)
        end
        return string.format("%02X%02X%02X%02X", byte(r), byte(g), byte(b), byte(a))
    end

    local function measure(value: string, f: any): number
        local widths, sum = WIDTHS[if f.bold then 2 else 1], 0
        for char in string.gmatch(value, CHAR) do
            sum += widths[char] or 500
        end
        return sum / 1000 * f.px * EM
    end

    local function rect(x: number, y: number, w: number, h: number, color: string)
        local x0, y0 = math.round(x), math.round(y)
        local x1, y1 = math.max(x0 + 1, math.round(x + w)), math.max(y0 + 1, math.round(y + h))
        table.insert(list, string.format("R|%d|%d|%d|%d|%s", x0, y0, x1 - x0, y1 - y0, color))
    end

    part = function(canvas: number, from: { number }, x: number, y: number, w: number, h: number, a: number)
        table.insert(list, string.format("P|%d|%g|%g|%g|%g|%.1f|%.1f|%.1f|%.1f|%.2f", canvas, from[1], from[2], from[3], from[4], x, y, w, h, a))
    end

    ui = {
        viewport_size = function(): (number, number)
            return view_w, view_h
        end,
        load_font = function(path: string, px: number): number
            table.insert(fonts_made, { bold = string.find(path, "bold", 1, true) ~= nil, px = px })
            return #fonts_made
        end,
        measure_text = function(value: string, id: number): number
            return measure(value, fonts_made[id])
        end,
        draw_rect = function(x: number, y: number, w: number, h: number, r: number, g: number, b: number, a: number)
            rect(x, y, w, h, rgba(r, g, b, a))
        end,
        draw_rect_outline = function(x: number, y: number, w: number, h: number, r: number, g: number, b: number, a: number, _: number, line: number)
            local color, t = rgba(r, g, b, a), math.max(1, math.round(line))
            local x0, y0, x1, y1 = math.round(x), math.round(y), math.round(x + w), math.round(y + h)
            rect(x0, y0, x1 - x0, t, color)
            rect(x0, y1 - t, x1 - x0, t, color)
            rect(x0, y0 + t, t, y1 - y0 - t * 2, color)
            rect(x1 - t, y0 + t, t, y1 - y0 - t * 2, color)
        end,
        draw_text = function(x: number, y: number, value: string, r: number, g: number, b: number, a: number, id: number)
            local f = fonts_made[id]
            if clip then -- only names too long for their place are clipped: leave out what does not fit
                local room = clip[1] + clip[3] - x
                while value ~= "" and measure(value, f) > room do
                    value = string.match(value, "^(.*)" .. CHAR .. "$") or ""
                end
            end
            table.insert(list, string.format("T|%.1f|%.1f|%.2f|%d|%s|%s", x, y, f.px * EM, if f.bold then 1 else 0, rgba(r, g, b, a), value))
        end,
        push_clip_rect = function(x: number, y: number, w: number, h: number)
            clip = { x, y, w, h }
        end,
        pop_clip_rect = function()
            clip = nil
        end,
        on_hud = function(draw: () -> ())
            vise.ui.on_hud(function()
                table.clear(list)
                draw()
                local all = table.concat(list, "\n")
                if all == sent and clock - sent_at < 0.5 then -- again now and then: the plugin forgets a silent script
                    return
                end
                sent, sent_at = all, clock
                local from, size = 1, 0
                for i, line in list do
                    if size + #line > PART then
                        vise.events.emit("gun_locker.draw", "+\n" .. table.concat(list, "\n", from, i - 1))
                        from, size = i, 0
                    end
                    size += #line + 2
                end
                vise.events.emit("gun_locker.draw", string.format(".|%d|%d\n", view_w, view_h) .. table.concat(list, "\n", from))
            end)
        end,
    }
end

-- The same small picture in another colour, as a canvas of its own (ViceHook only).
local recolored: { [string]: number } = {}
local function recolor(name: string, r: number, g: number, b: number): number?
    local key = string.format("%s %.2f %.2f %.2f", name, r, g, b)
    local source, at = own_pixels, own[name]
    if not recolored[key] and source then
        local w, h = at[3], at[4]
        local pixels = buffer.create(w * h * 4)
        for i = 0, w * h - 1 do
            local from = ((at[2] - OWN_Y + i // w) * SHEET + at[1] + i % w) * 4
            for c, tint in { r, g, b, 1 } do
                buffer.writeu8(pixels, i * 4 + c - 1, math.round(buffer.readu8(source, from + c - 1) * tint))
            end
        end
        local id = vise.ui.canvas_create(w, h)
        if id and vise.ui.canvas_update(id, pixels, w * 4) then
            recolored[key] = id
        end
    end
    return recolored[key]
end
