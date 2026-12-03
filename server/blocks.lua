-- gen_printer3d server: sand blocks. A finished print leaves the printer as a block item; placed in the world it is cracked
-- open with a few hits (everyone sees it) and the print is taken out of the rubble.

if not Config.SandBlock then return end

local RES = GetCurrentResourceName()
local HITS = 3                            -- stage 0 whole, 1 cracked, 2 breaking, 3 open (the print lies in the rubble)
local Blocks = {}                         -- id -> { id, recipe, item, label, count, pieces, x, y, z, h, owner, stage }
local loaded = false
local last, lastHit = {}, {}
local cracking = {}                       -- src -> block id, allowed by a hammer the ped was holding

--- Has the player a hammer? Any Config.CrackItem item in the inventory (case ignored), or the hammer weapon in the hand.
local function hasHammer(src)
    local want = Config.CrackItem
    if not want then return true end
    if type(want) ~= 'table' then want = { want } end
    local names = {}
    for _, n in ipairs(want) do names[n:lower()] = true end
    for _, item in ipairs(KarInv.items(src)) do
        if names[tostring(item.name):lower()] and (item.count or 1) > 0 then return true end
    end
    local ped = GetPlayerPed(src)
    if ped ~= 0 then
        local w = GetSelectedPedWeapon(ped)
        for n in pairs(names) do
            if w == joaat(n:upper()) then return true end
        end
    end
    return false
end

local function identifier(src)
    return GetPlayerIdentifierByType(src, 'license2') or GetPlayerIdentifierByType(src, 'license') or ('src:' .. src)
end

local function finite(n) return type(n) == 'number' and n == n and n ~= math.huge and n ~= -math.huge end
local function coordsOf(b) return vec3(b.x, b.y, b.z) end

local function tooSoon(src, ms)
    local now = GetGameTimer()
    if last[src] and now - last[src] < ms then return true end
    last[src] = now
    return false
end
AddEventHandler('playerDropped', function() last[source], lastHit[source], cracking[source] = nil, nil, nil end)

local function public(b)
    return { id = b.id, recipe = b.recipe, item = b.item, label = b.label, count = b.count, pieces = b.pieces,
             coords = coordsOf(b), heading = b.h, stage = b.stage }
end

local function canUse(src, b)
    return Config.AnyoneCanOpenBlocks or b.owner == identifier(src) or IsPlayerAceAllowed(src, Config.AdminAce)
end

local function near(src, b)
    local ped = GetPlayerPed(src)
    return ped ~= 0 and #(GetEntityCoords(ped) - coordsOf(b)) <= Config.UseDistance + 2.5
end

--- Metadata of a block item (used by server/main.lua when a print is taken out).
function BlockMeta(o)
    return { recipe = o.recipe, item = o.item, label = o.label, count = o.count, pieces = o.pieces or 1,
             description = ('Inside: %dx %s'):format(o.count, o.label) }
end

--- What is inside: read from the item's metadata, but only things a recipe really makes.
local function contents(m)
    if type(m) ~= 'table' then return nil end
    for _, r in ipairs(Config.Recipes) do
        if r.id == m.recipe and r.item == m.item then
            local pieces = math.tointeger(tonumber(m.pieces) or 0) or 0
            if pieces >= 1 and pieces <= Config.MaxQuantity then
                return { recipe = r.id, item = r.item, label = r.label, pieces = pieces, count = pieces * (r.count or 1) }
            end
        end
    end
end

CreateThread(function()
    MySQL.query.await([[
        CREATE TABLE IF NOT EXISTS `kar_sand_blocks` (
            `id` INT NOT NULL AUTO_INCREMENT,
            `recipe` VARCHAR(64) NOT NULL, `item` VARCHAR(64) NOT NULL, `pieces` INT NOT NULL DEFAULT 1,
            `x` DOUBLE NOT NULL, `y` DOUBLE NOT NULL, `z` DOUBLE NOT NULL, `h` DOUBLE NOT NULL,
            `owner` VARCHAR(80) NULL, `stage` TINYINT NOT NULL DEFAULT 0,
            PRIMARY KEY (`id`)
        )]])
    local n = 0
    for _, row in ipairs(MySQL.query.await('SELECT * FROM kar_sand_blocks') or {}) do
        local c = contents(row)
        if c then
            c.id, c.x, c.y, c.z, c.h, c.owner, c.stage = row.id, row.x, row.y, row.z, row.h, row.owner, row.stage
            Blocks[row.id] = c
            n = n + 1
        end
    end
    loaded = true
    print(('[%s] loaded %d sand blocks'):format(RES, n))
    TriggerClientEvent('gen_printer3d:blockReset', -1)
end)

lib.callback.register('gen_printer3d:blockList', function()
    while not loaded do Wait(100) end
    local list = {}
    for _, b in pairs(Blocks) do list[#list + 1] = public(b) end
    return list
end)

lib.callback.register('gen_printer3d:placeBlock', function(src, slot, pos, heading)
    if not loaded or tooSoon(src, 500) then return false, 'Slow down.' end
    if type(pos) ~= 'vector3' or not (finite(pos.x) and finite(pos.y) and finite(pos.z) and finite(heading)) then return false, 'Invalid position.' end
    local ped = GetPlayerPed(src)
    if ped == 0 or #(GetEntityCoords(ped) - pos) > Config.PlaceMaxDistance + 2.0 then return false, 'Too far away.' end
    local me, mine = identifier(src), 0
    for _, b in pairs(Blocks) do if b.owner == me then mine = mine + 1 end end
    if mine >= Config.MaxPlacedPrints then return false, 'You have too many blocks lying around.' end
    local item = slot and KarInv.getSlot(src, slot)
    if not item or item.name ~= Config.BlockItem then item = KarInv.find(src, Config.BlockItem)[1] end
    if not item then return false, 'You have no sand block.' end
    local b = contents(item.metadata)
    if not b then return false, 'This block is empty.' end
    if not KarInv.remove(src, Config.BlockItem, 1, nil, item.slot) then return false, 'You have no sand block.' end
    b.x, b.y, b.z, b.h, b.owner, b.stage = pos.x, pos.y, pos.z, heading % 360.0, me, 0
    b.id = MySQL.insert.await('INSERT INTO kar_sand_blocks (recipe, item, pieces, x, y, z, h, owner) VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
        { b.recipe, b.item, b.pieces, b.x, b.y, b.z, b.h, b.owner })
    if not b.id then
        KarInv.add(src, Config.BlockItem, 1, BlockMeta(b))
        return false, 'Could not place it here.'
    end
    Blocks[b.id] = b
    TriggerClientEvent('gen_printer3d:blockState', -1, public(b))
    return true
end)

--- May this player crack it? Asked before the animation starts.
lib.callback.register('gen_printer3d:canCrack', function(src, id)
    local b = type(id) == 'number' and Blocks[id]
    if not b or b.stage >= HITS then return false, 'It is gone.' end
    if not canUse(src, b) then return false, 'This is not yours.' end
    if not hasHammer(src) then return false, 'You need a hammer.' end
    cracking[src] = id
    return true
end)

--- One hit with the hammer.
lib.callback.register('gen_printer3d:hitBlock', function(src, id)
    local b = type(id) == 'number' and Blocks[id]
    if not b or b.stage >= HITS then return false end
    local now = GetGameTimer()
    if lastHit[src] and now - lastHit[src] < 500 then return false end
    lastHit[src] = now
    if not near(src, b) then return false, 'You are too far away.' end
    if not canUse(src, b) then return false, 'This is not yours.' end
    if cracking[src] ~= id and not hasHammer(src) then return false, 'You need a hammer.' end
    b.stage = b.stage + 1
    MySQL.update('UPDATE kar_sand_blocks SET stage = ? WHERE id = ?', { b.stage, id })
    TriggerClientEvent('gen_printer3d:blockState', -1, public(b), true)
    return true, b.stage
end)

--- Whole block: back into the inventory. Open block: the print.
lib.callback.register('gen_printer3d:takeBlock', function(src, id)
    local b = type(id) == 'number' and Blocks[id]
    if not b then return false, 'It is gone.' end
    if tooSoon(src, 500) then return false, 'Slow down.' end
    if not near(src, b) then return false, 'You are too far away.' end
    if not canUse(src, b) then return false, 'This is not yours.' end
    if b.stage > 0 and b.stage < HITS then return false, 'Crack it open first.' end
    local item, count, meta = b.item, b.count, nil
    if b.stage == 0 then item, count, meta = Config.BlockItem, 1, BlockMeta(b) end
    if not KarInv.canCarry(src, item, count) then return false, 'You cannot carry that.' end
    Blocks[id] = nil                              -- first: two players can never take the same one
    if not KarInv.add(src, item, count, meta) then
        Blocks[id] = b
        return false, 'You cannot carry that.'
    end
    MySQL.update('DELETE FROM kar_sand_blocks WHERE id = ?', { id })
    TriggerClientEvent('gen_printer3d:blockRemove', -1, id)
    return true, b.stage == 0 and 'Block picked up.' or ('You took %dx %s.'):format(b.count, b.label)
end)

KarInv.usable({ Config.BlockItem })
