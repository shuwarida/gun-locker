--!strict
-- Gun locker anywhere: every gun in a grid (B), quick slots 1-0, one gun on the character.
-- A gun is never deleted or re-created: the game's own "weapon storage" move clears who
-- carries it and the same item comes back, so attachments and magazine stay on it.
-- Built by build.py from src/model.luau + src/window.luau.
-- w, h: size of the picture. mm: its pixels per real millimetre. muzzle, top, low: where on it
-- a silencer, a sight and a light go. scoped: a scope is already drawn on it.
type Weapon = {
    name: string, w: number?, h: number?, mm: number?, scoped: boolean?,
    muzzle: { number }?, top: { number }?, low: { number }?,
}
local WEAPONS: { [number]: Weapon } = {
@@WEAPONS@@
}

-- What the game calls the attachments: kind, name, item codes. The names are from Kerosene (MIT), weapon_mods_catalog.inc.
local PARTS: { [number]: { kind: string, name: string } } = {}
for _, row in {
@@PARTS@@
} :: { { any } } do
    for _, item in row[3] do
        PARTS[item] = { kind = row[1], name = row[2] }
    end
end

local UNARMED = 0x5595784F -- empty hands as the game reports them
local SLOT_ARSENAL = 0x7A78C04D -- purchased gun
local SLOT_BODY = 0x1D2757A5 -- picked-up gun
local SLOT_BODY2 = 0x2AE8F328
local SLOT_AWAY = 0xB0D77466 -- picked-up gun after its first trip to the locker
local JASON = -1073741821
local LUCIA = -1073741822

-- One known gun. It always has its own cell; digit = also in that quick slot;
-- away = not on the character; fav = marked by the player.
type Gun = { guid: string, hash: number, cell: number?, digit: number?, fav: boolean?, away: boolean, parts: number, sum: number }
type Info = { parts: number, clip: number, ammo: number }

local function log(text: string)
    vise.log(string.sub("[gun-locker] " .. text, 1, 250))
end

-- ViceHook runs VISE's scripts too, with some differences: see "ViceHook" in window.luau.
local VICEHOOK = vise.version ~= nil and string.find(vise.version().engine or "", "ViceHook", 1, true) ~= nil
-- Functions that have no name there, or another one.
local CODES: { [string]: string } = {
    ["ANIMSCENE::_IS_CUTSCENE_PLAYING"] = "0x5729033625EDA6F2",
    ["CAMERA::IS_SCREEN_FADED_OUT"] = "0x20D007B80AB8D37F",
    ["INVENTORY::_INVENTORY_FIND_GUID_AT_SLOT"] = "0x1CBF7518D855D957",
    ["INVENTORY::_REMOVE_INVENTORY_GUID_FOR_MOVE"] = "0xD7510256C5C1AE15",
    ["INVENTORY::_REMOVE_INVENTORY_ITEMS_BY_GUID"] = "0x462AB879AFF3BBB1",
    ["WEAPON::GET_AMMO_IN_CLIP_BY_INVENTORY_UID"] = "0x767F0AE99870FF7A",
    ["WEAPON::_GET_CURRENT_PED_WEAPON_GUID"] = "0xC498B5E24B6DE1D7",
}

local function call(name: string, sig: string, ...: any): any
    local ok, result = pcall(vise.native.call, VICEHOOK and CODES[name] or name, sig, ...)
    if not ok then
        log(name .. " failed: " .. tostring(result))
        return nil
    end
    return result
end

local clock = 0.0

-- The runner reports a hitch, but not what caused it, so slow steps are named in the log.
local mark, next_slow = 0.0, 0.0
local function lap(step: string)
    local now = vise.perf.now_ms()
    local ms = now - mark
    mark = now
    if ms > 6 and clock >= next_slow then
        next_slow = clock + 2
        log(string.format("slow: %s %.1f ms", step, ms))
    end
end

local function pause()
    vise.wait(0)
    mark = vise.perf.now_ms()
end

local toast, toast_until = "", 0.0
local function say(text: string)
    toast, toast_until = text, clock + 2.2
    log(text)
end

local function name_of(hash: number): string
    local w = WEAPONS[hash]
    return if w then w.name else string.format("0x%08X", hash)
end

------------------------------------------------------------------ game inventory

local function to_hex(b: buffer): string
    local out = {}
    for i = 0, 15 do
        table.insert(out, string.format("%02X", buffer.readu8(b, i)))
    end
    return table.concat(out)
end

local function from_hex(text: string): buffer
    local b = buffer.create(32)
    for i = 0, 15 do
        buffer.writeu8(b, i, tonumber(string.sub(text, i * 2 + 1, i * 2 + 2), 16) or 0)
    end
    return b
end

local function record(inv: number, guid: string): buffer?
    local rec = buffer.create(256)
    if call("INVENTORY::INVENTORY_GET_INVENTORY_ITEM", "i32,buf,buf,b->b", inv, from_hex(guid), rec, false) == true then
        return rec
    end
    return nil
end

-- Number of parts and a checksum of which part sits where and whether it is on.
-- look: filled with the names of the attachments that are on, by kind.
local function parts_of(inv: number, rec: buffer, look: { [string]: string }?): (number, number)
    local count, sum = 0, 0
    local function walk(parent: buffer, depth: number, mounted: boolean)
        for i = 0, math.min(buffer.readu32(parent, 0x38), 64) - 1 do
            local child = buffer.create(256)
            if call("INVENTORY::_INVENTORY_GET_INVENTORY_ITEM_CHILD", "i32,buf,i32,buf->b", inv, parent, i, child) == true then
                count += 1
                sum = (sum + bit32.bxor(buffer.readu32(child, 0x10), bit32.lrotate(buffer.readu32(child, 0x24), 7))
                    + buffer.readu8(child, 0x28)) % 4294967296
                local on = mounted and buffer.readu8(child, 0x28) == 1
                local part = PARTS[buffer.readu32(child, 0x10)]
                if look and on and part then
                    look[part.kind] = part.name
                end
                if depth < 5 then
                    walk(child, depth + 1, on)
                end
            end
        end
    end
    walk(rec, 1, true)
    return count, sum
end

local function hand_guid(ped: any): string
    local out = buffer.create(16)
    if call("WEAPON::GET_CURRENT_PED_WEAPON", "h,buf,i32,b->b", ped, out, 0, false) ~= true
        or buffer.readu32(out, 0) == UNARMED then
        return ""
    end
    local guid = buffer.create(32)
    if call("WEAPON::_GET_CURRENT_PED_WEAPON_GUID", "h,buf->b", ped, guid) == true then
        return to_hex(guid)
    end
    return ""
end

local function carries(ped: any, hash: number): boolean
    return call("WEAPON::IS_PED_CARRYING_WEAPON", "h,u32->b", ped, hash) == true
end

-- Guns on the character, the one in hand first. Grenades, fists and unknown items are left out.
-- A knife that is put away is at none of these points, see free_hidden.
local function on_body(ped: any, inv: number): { { guid: string, hash: number } }
    local found: { { guid: string, hash: number } } = {}
    local seen: { [string]: boolean } = {}
    for _, point in { 0, 2, 3, 9, 10 } do
        local out = buffer.create(32)
        if call("WEAPON::GET_PED_WEAPON_GUID_AT_ATTACH_POINT", "h,buf,i32,b->b", ped, out, point, false) == true then
            local guid = to_hex(out)
            if not seen[guid] then
                seen[guid] = true
                local rec = record(inv, guid)
                if rec then
                    local hash, slot = buffer.readu32(rec, 0x10), buffer.readu32(rec, 0x24)
                    if WEAPONS[hash] and (slot == SLOT_ARSENAL or slot == SLOT_BODY or slot == SLOT_BODY2 or slot == SLOT_AWAY) then
                        table.insert(found, { guid = guid, hash = hash })
                    end
                end
            end
        end
    end
    return found
end

local function is_on_body(ped: any, inv: number, guid: string): boolean
    for _, g in on_body(ped, inv) do
        if g.guid == guid then
            return true
        end
    end
    return false
end

local function wait_until(ms: number, test: () -> boolean): boolean
    local stop = clock + ms / 1000
    while not test() do
        if clock >= stop then
            return false
        end
        pause()
    end
    return true
end

------------------------------------------------------------------ locker model

local inv_now = 0 -- whose locker is shown
local guns: { Gun } = {}
local missing: { [string]: boolean } = {} -- saved by the mod, but not in this game save
local hand = "" -- gun in hand
local infos: { [string]: Info } = {}
local looks: { [string]: { [string]: string } } = {} -- attachments that are on, by kind
local looked: { [string]: boolean } = {} -- read since the window was opened

-- Writing the file costs a visible hitch, so changes wait until the window is closed.
-- Only places matter: the guns themselves are in the game's own save.
local unsaved = false
local changed_at = 0.0
local function save()
    unsaved = true
    changed_at = clock
end

local function write_changes()
    if unsaved and inv_now ~= 0 then
        unsaved = false
        if not vise.storage.set("bag" .. inv_now, guns :: any) then
            say("Could not save the locker layout")
        end
    end
end

local function shown(g: Gun): boolean
    return not missing[g.guid]
end

local function find(guid: string): Gun?
    for _, g in guns do
        if g.guid == guid then
            return g
        end
    end
    return nil
end

local function at_digit(digit: number): Gun?
    for _, g in guns do
        if g.digit == digit and shown(g) then
            return g
        end
    end
    return nil
end

local function at_cell(cell: number): Gun?
    for _, g in guns do
        if g.cell == cell and shown(g) then
            return g
        end
    end
    return nil
end

local function free_cell(): number
    local used: { [number]: boolean } = {}
    for _, g in guns do
        if g.cell and shown(g) then
            used[g.cell] = true
        end
    end
    local cell = 0
    while used[cell] do
        cell += 1
    end
    return cell
end

-- Adds everything the game keeps for this character (the gun locker and stored finds).
-- Takes a few frames: the list is long and a script gets a limited time per frame.
local function add_locker(inv: number)
    local guid, root = buffer.create(32), buffer.create(256)
    if call("INVENTORY::_INVENTORY_FIND_GUID_AT_SLOT", "i32,i32,buf->b", inv, 1, guid) ~= true
        or call("INVENTORY::INVENTORY_GET_INVENTORY_ITEM", "i32,buf,buf,b->b", inv, guid, root, false) ~= true then
        log("the gun locker cannot be read")
        return
    end
    local found: { Gun } = {}
    for i = 0, math.min(buffer.readu32(root, 0x38), 2000) - 1 do
        local child = buffer.create(256)
        if call("INVENTORY::_INVENTORY_GET_INVENTORY_ITEM_CHILD", "i32,buf,i32,buf->b", inv, root, i, child) == true then
            local hash, slot = buffer.readu32(child, 0x10), buffer.readu32(child, 0x24)
            if WEAPONS[hash] and (slot == SLOT_ARSENAL or slot == SLOT_AWAY) then
                table.insert(found, { guid = to_hex(child), hash = hash, away = true, parts = 0, sum = 0 })
            end
        end
        if i % 25 == 24 then
            lap("locker")
            pause()
        end
    end
    if inv ~= inv_now then
        return
    end
    table.sort(found, function(a, b)
        local x, y = name_of(a.hash), name_of(b.hash)
        return if x ~= y then x < y else a.guid < b.guid
    end)
    local known: { [string]: boolean } = {}
    local used: { [number]: boolean } = {}
    for _, g in guns do
        known[g.guid] = true
        if g.cell and shown(g) then
            used[g.cell] = true
        end
    end
    local cell, added = 0, 0
    for _, g in found do
        if not known[g.guid] then
            while used[cell] do
                cell += 1
            end
            used[cell] = true
            g.cell = cell
            table.insert(guns, g)
            added += 1
        end
    end
    if added > 0 then
        log(string.format("locker: %d guns, %d new", #found, added))
        save()
    end
end

local function read_look(inv: number, g: Gun)
    looked[g.guid] = true
    local rec = record(inv, g.guid)
    if rec then
        local look = {}
        parts_of(inv, rec, look)
        if g.digit and not looks[g.guid] then
            local list = {}
            for kind, name in look do
                table.insert(list, kind .. "=" .. name)
            end
            log(string.format("slot %d %s: %s", g.digit, name_of(g.hash), table.concat(list, ", ")))
        end
        looks[g.guid] = look
    end
end

-- A unique gun has its own name.
local function title_of(g: Gun): string
    local look = looks[g.guid]
    return look and look.unique or name_of(g.hash)
end

local function read_info(ped: any, inv: number, g: Gun)
    local rec = record(inv, g.guid)
    if rec then
        local count = parts_of(inv, rec)
        local clip = buffer.create(16)
        local has = call("WEAPON::GET_AMMO_IN_CLIP_BY_INVENTORY_UID", "h,buf,buf->b", ped, clip, from_hex(g.guid))
        local ammo_type = call("WEAPON::GET_PED_AMMO_TYPE_FROM_WEAPON", "h,u32->u32", ped, g.hash) or 0
        infos[g.guid] = {
            parts = count,
            clip = if has == true then buffer.readi32(clip, 0) else 0,
            ammo = if ammo_type ~= 0 then call("WEAPON::GET_PED_AMMO_BY_TYPE", "h,u32->i32", ped, ammo_type) or 0 else 0,
        }
    end
end

local next_check = 0.0 -- the whole list is long, so it is compared less often

-- Brings the list in line with the game: another save may have been loaded.
local function sync(ped: any, inv: number)
    local all = clock >= next_check
    if inv ~= inv_now then
        write_changes()
        all = true
        inv_now = inv
        guns = {}
        for _, g in (vise.storage.get("bag" .. inv) or {}) :: any do
            if WEAPONS[g.hash] then
                table.insert(guns, g)
            end
        end
        infos = {}
    end
    local changed = false
    local missed = missing
    local gone: { [string]: boolean } = {}
    for i, g in if all then table.clone(guns) else {} do
        if i % 15 == 0 then
            lap("check")
            pause()
        end
        local rec = record(inv, g.guid)
        if not rec or buffer.readu32(rec, 0x10) ~= g.hash then
            gone[g.guid] = true
            if not missed[g.guid] then
                log("not in the game: " .. name_of(g.hash) .. " " .. g.guid)
            end
        elseif missed[g.guid] then
            log(string.format("back in the game: %s %s slot=%08X", name_of(g.hash), g.guid, buffer.readu32(rec, 0x24)))
        end
    end
    if all then
        missing = gone
        next_check = clock + 5
    end
    for _, b in on_body(ped, inv) do
        local g = find(b.guid)
        if not g then
            table.insert(guns, { guid = b.guid, hash = b.hash, cell = free_cell(), away = false, parts = 0, sum = 0 })
            log("new gun " .. name_of(b.hash) .. " " .. b.guid)
            changed = true
        else
            g.away = false
        end
    end
    -- One gun per cell and per digit. A gun that came back with another save may find its place taken.
    local cells: { [number]: boolean } = {}
    local digits: { [number]: boolean } = {}
    local homeless: { Gun } = {}
    for _, g in guns do
        if shown(g) then
            if g.digit and digits[g.digit] then
                g.digit = nil
                changed = true
            elseif g.digit then
                digits[g.digit] = true
            end
            if g.cell and not cells[g.cell] then
                cells[g.cell] = true
            else
                g.cell = nil
                table.insert(homeless, g)
            end
        end
    end
    for _, g in homeless do
        g.cell = free_cell()
        changed = true
    end
    hand = hand_guid(ped)
    if all then
        looked[hand] = nil -- the gun in hand may have been to a shop
    end
    if changed then
        save()
    end
end

-- Off the character, into the locker. The item itself stays in the game's inventory.
local function stow(ped: any, inv: number, g: Gun): boolean
    local rec = record(inv, g.guid)
    if not rec or buffer.readu32(rec, 0x10) ~= g.hash then
        say(name_of(g.hash) .. ": no data from the game, left alone")
        return false
    end
    g.parts, g.sum = parts_of(inv, rec)
    g.away = true
    call("INVENTORY::_REMOVE_INVENTORY_ITEMS_BY_GUID", "i32,buf->i32", inv, from_hex(g.guid))
    if not wait_until(2000, function()
        return not is_on_body(ped, inv, g.guid)
    end) then
        g.away = false
        say(name_of(g.hash) .. ": cannot be put away")
        return false
    end
    if not record(inv, g.guid) then
        say("WARNING: the game lost " .. name_of(g.hash) .. ", do not save")
        return false
    end
    log(string.format("stowed %s parts=%d slot=%08X", name_of(g.hash), g.parts, buffer.readu32(rec, 0x24)))
    return true
end

-- A knife that is put away stays on the character unseen and keeps every other knife from
-- being taken. The game still says it is carried, so it is found by kind and stowed.
local function free_hidden(ped: any, inv: number, g: Gun): boolean
    local freed = false
    for _, other in table.clone(guns) do
        if other.guid ~= g.guid and other.hash ~= g.hash and shown(other) and carries(ped, other.hash)
            and not is_on_body(ped, inv, other.guid) then
            log("in the way: " .. name_of(other.hash))
            if stow(ped, inv, other) then
                freed = wait_until(1000, function()
                    return not carries(ped, other.hash)
                end) or freed
            end
        end
    end
    return freed
end

local function bring(ped: any, inv: number, g: Gun, from_bag: boolean, ms: number): boolean
    if from_bag then
        call("INVENTORY::_REMOVE_INVENTORY_GUID_FOR_MOVE", "i32,buf->i32", inv, from_hex(g.guid))
        wait_until(2000, function()
            return carries(ped, g.hash)
        end)
    end
    call("WEAPON::SET_CURRENT_PED_WEAPON_BY_GUID", "h,buf,b,i32,b,b,i32->", ped, from_hex(g.guid), true, 0, false, false, 0)
    return wait_until(ms, function()
        return hand_guid(ped) == g.guid
    end)
end

local function take(ped: any, inv: number, g: Gun): boolean
    local rec = record(inv, g.guid)
    if not rec or buffer.readu32(rec, 0x10) ~= g.hash then
        missing[g.guid] = true
        say(name_of(g.hash) .. ": not in this save")
        return false
    end
    local from_bag = not is_on_body(ped, inv, g.guid)
    if from_bag and g.parts == 0 then
        g.parts, g.sum = parts_of(inv, rec)
    end
    -- A gun comes out in 0.3 s, so after a second something is in the way.
    local done = bring(ped, inv, g, from_bag, 1000)
    if not done and not is_on_body(ped, inv, g.guid) then
        if free_hidden(ped, inv, g) then
            done = bring(ped, inv, g, from_bag, 2500)
        else
            done = wait_until(1500, function()
                return hand_guid(ped) == g.guid
            end)
        end
    end
    if not done and not is_on_body(ped, inv, g.guid) then
        say(name_of(g.hash) .. ": cannot be taken, stays in the locker")
        return false
    end
    g.away = false
    local now = if from_bag and g.parts > 0 then record(inv, g.guid) else nil
    if now then
        local count, sum = parts_of(inv, now)
        log(string.format("took %s parts=%d of %d %s", name_of(g.hash), count, g.parts, if sum == g.sum then "same" else "CHANGED"))
        if sum ~= g.sum then
            say(string.format("%s: parts CHANGED, %d of %d", name_of(g.hash), count, g.parts))
        end
    end
    return done
end

local function holster(ped: any, g: Gun): boolean
    local unarmed = call("WEAPON::_GET_DEFAULT_UNARMED_WEAPON_HASH", "h->u32", ped) or UNARMED
    call("WEAPON::SET_CURRENT_PED_WEAPON", "h,u32,b,i32,b,b,i32->", ped, unarmed, true, 0, false, false, 0)
    return wait_until(1000, function()
        return hand_guid(ped) ~= g.guid
    end)
end

-- Only one gun may be on the character: the game's second slot stays empty.
local function stow_others(ped: any, inv: number, keep: string): boolean
    for _, b in on_body(ped, inv) do
        if b.guid ~= keep then
            local g = find(b.guid)
            if g and not stow(ped, inv, g) then
                return false
            end
        end
    end
    return true
end

local function use(ped: any, inv: number, digit: number)
    local g = at_digit(digit)
    if not g then
        say(string.format("Slot %d is empty", digit))
    elseif hand_guid(ped) == g.guid then
        if not holster(ped, g) then
            say(name_of(g.hash) .. ": cannot be lowered")
        end
    elseif stow_others(ped, inv, g.guid) then
        take(ped, inv, g)
    end
end

-- Into a quick slot. A gun has one slot at most: from another slot it moves, swapping with who is there.
local function to_digit(g: Gun, digit: number)
    local old = at_digit(digit)
    if old == g then
        return
    end
    if old then
        old.digit = g.digit
    end
    g.digit = digit
    save()
    say(string.format("%s: slot %d", name_of(g.hash), digit))
end

-- Out of its quick slot, and off the character with it. The gun keeps its cell.
local function clear_digit(ped: any, inv: number, g: Gun)
    g.digit = nil
    save()
    if not is_on_body(ped, inv, g.guid) or stow(ped, inv, g) then
        say(name_of(g.hash) .. ": removed from its slot")
    end
end

local function to_cell(g: Gun, cell: number)
    local old = at_cell(cell)
    if old then
        old.cell = g.cell
    end
    g.cell = cell
    save()
end

local function toggle_fav(g: Gun)
    g.fav = if g.fav then nil else true
    save()
    say(name_of(g.hash) .. (if g.fav then ": added to favorites" else ": removed from favorites"))
end

local function sort_cells()
    local list: { Gun } = {}
    for _, g in guns do
        if g.cell and shown(g) then
            table.insert(list, g)
        end
    end
    table.sort(list, function(a, b)
        local x, y = name_of(a.hash), name_of(b.hash)
        return if x ~= y then x < y else a.guid < b.guid
    end)
    for i, g in list do
        g.cell = i - 1
    end
    save()
end
