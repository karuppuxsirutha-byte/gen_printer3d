-- gen_printer3d server: printed props that players placed in the world.

if not Config.PlacePrints then return end

local RES = GetCurrentResourceName()
local Placed = {}                         -- id -> { id, recipe, item, x, y, z, h, owner }
local loaded = false
local last = {}

local function identifier(src)
    return GetPlayerIdentifierByType(src, 'license2') or GetPlayerIdentifierByType(src, 'license') or ('src:' .. src)
end

local function finite(n) return type(n) == 'number' and n == n and n ~= math.huge and n ~= -math.huge end
local function coordsOf(o) return vec3(o.x, o.y, o.z) end

local function tooSoon(src, ms)
    local now = GetGameTimer()
    if last[src] and now - last[src] < ms then return true end
    last[src] = now
    return false
end
AddEventHandler('playerDropped', function() last[source] = nil end)

local function recipeById(id)
    for _, r in ipairs(Config.Recipes) do if r.id == id then return r end end
end

--- The recipe whose printed item can be placed: it needs a prop and `place = true`.
local function placeable(item)
    for _, r in ipairs(Config.Recipes) do
        if r.item == item and r.prop and r.place then return r end
    end
end

local function public(o) return { id = o.id, recipe = o.recipe, coords = coordsOf(o), heading = o.h } end

local function canTake(src, o)
    return Config.AnyoneCanTakePrints or o.owner == identifier(src) or IsPlayerAceAllowed(src, Config.AdminAce)
end

CreateThread(function()
    MySQL.query.await([[
        CREATE TABLE IF NOT EXISTS `kar_printed_props` (
            `id` INT NOT NULL AUTO_INCREMENT,
            `recipe` VARCHAR(64) NOT NULL, `item` VARCHAR(64) NOT NULL,
            `x` DOUBLE NOT NULL, `y` DOUBLE NOT NULL, `z` DOUBLE NOT NULL, `h` DOUBLE NOT NULL,
            `owner` VARCHAR(80) NULL,
            PRIMARY KEY (`id`)
        )]])
    local n = 0
    for _, row in ipairs(MySQL.query.await('SELECT * FROM kar_printed_props') or {}) do
        if recipeById(row.recipe) then            -- recipes removed from the config stay in the database, unspawned
            Placed[row.id] = { id = row.id, recipe = row.recipe, item = row.item, x = row.x, y = row.y, z = row.z, h = row.h, owner = row.owner }
            n = n + 1
        end
    end
    loaded = true
    print(('[%s] loaded %d placed prints'):format(RES, n))
    TriggerClientEvent('gen_printer3d:placedReset', -1)
end)

lib.callback.register('gen_printer3d:placedList', function()
    while not loaded do Wait(100) end
    local list = {}
    for _, o in pairs(Placed) do list[#list + 1] = public(o) end
    return list
end)

lib.callback.register('gen_printer3d:placePrint', function(src, item, pos, heading)
    if not loaded or tooSoon(src, 500) then return false, 'Slow down.' end
    if type(item) ~= 'string' or type(pos) ~= 'vector3' or not (finite(pos.x) and finite(pos.y) and finite(pos.z) and finite(heading)) then
        return false, 'Invalid position.'
    end
    local r = placeable(item)
    if not r then return false, 'This cannot be placed.' end
    local ped = GetPlayerPed(src)
    if ped == 0 or #(GetEntityCoords(ped) - pos) > Config.PlaceMaxDistance + 2.0 then return false, 'Too far away.' end
    local me, mine = identifier(src), 0
    for _, o in pairs(Placed) do if o.owner == me then mine = mine + 1 end end
    if mine >= Config.MaxPlacedPrints then return false, ('You can only place %d prints.'):format(Config.MaxPlacedPrints) end
    if not KarInv.remove(src, item, 1) then return false, 'You do not have this item.' end
    local o = { recipe = r.id, item = item, x = pos.x, y = pos.y, z = pos.z, h = heading % 360.0, owner = me }
    o.id = MySQL.insert.await('INSERT INTO kar_printed_props (recipe, item, x, y, z, h, owner) VALUES (?, ?, ?, ?, ?, ?, ?)',
        { o.recipe, o.item, o.x, o.y, o.z, o.h, o.owner })
    if not o.id then
        KarInv.add(src, item, 1)
        return false, 'Could not place it here.'
    end
    Placed[o.id] = o
    TriggerClientEvent('gen_printer3d:placedAdd', -1, public(o))
    return true
end)

lib.callback.register('gen_printer3d:takePrint', function(src, id)
    local o = type(id) == 'number' and Placed[id]
    if not o then return false, 'It is gone.' end
    if tooSoon(src, 500) then return false, 'Slow down.' end
    local ped = GetPlayerPed(src)
    if ped == 0 or #(GetEntityCoords(ped) - coordsOf(o)) > Config.UseDistance + 2.5 then return false, 'You are too far away.' end
    if not canTake(src, o) then return false, 'This is not yours.' end
    if not KarInv.canCarry(src, o.item, 1) then return false, 'You cannot carry that.' end
    Placed[id] = nil                              -- first: two players can never take the same one
    if not KarInv.add(src, o.item, 1) then
        Placed[id] = o
        return false, 'You cannot carry that.'
    end
    MySQL.update('DELETE FROM kar_printed_props WHERE id = ?', { id })
    TriggerClientEvent('gen_printer3d:placedRemove', -1, id)
    return true
end)

do
    local items, seen = {}, {}
    for _, r in ipairs(Config.Recipes) do
        if r.place and r.prop and not seen[r.item] then
            seen[r.item] = true
            items[#items + 1] = r.item
        end
    end
    if #items > 0 then KarInv.usable(items) end
end
