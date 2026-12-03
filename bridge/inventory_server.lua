-- KarInv (server): one item API over the common FiveM inventories. No inventory is a dependency.
-- Supported: ox_inventory, qs-inventory (Quasar), qb-inventory, ps-inventory, lj-inventory, codem-inventory,
-- tgiann-inventory, origen_inventory, core_inventory, plus the qb-core / qbx_core / ESX player inventory as
-- a fallback. Config.Inventory = 'auto' (first one running) | a resource name | 'none'.
--
-- Items are returned as { name, slot, count, metadata } (metadata = ox "metadata" or qb/qs "info").
-- Every call is protected: a missing export falls back to the next way, never errors.

KarInv = {}

local RES = GetCurrentResourceName()
local ORDER = { 'ox_inventory', 'qs-inventory', 'tgiann-inventory', 'codem-inventory', 'origen_inventory',
                'core_inventory', 'ps-inventory', 'lj-inventory', 'qb-inventory' }

local function started(n) return GetResourceState(n) == 'started' end

local function try(fn, ...)
    local ok, a, b = pcall(fn, ...)
    if ok then return true, a, b end
    return false
end

function KarInv.name()
    local want = Config.Inventory or 'auto'
    if want == 'none' then return nil end
    if want ~= 'auto' then return started(want) and want or nil end
    for _, n in ipairs(ORDER) do
        if started(n) then return n end
    end
end

-- framework player objects (fallback for qb-style inventories that live in PlayerData.items)
local function qbPlayer(src)
    if started('qbx_core') then
        local ok, p = try(function() return exports.qbx_core:GetPlayer(src) end)
        if ok and p then return p end
    end
    if started('qb-core') then
        local ok, p = try(function() return exports['qb-core']:GetCoreObject().Functions.GetPlayer(src) end)
        if ok and p then return p end
    end
end

local function esxPlayer(src)
    if not started('es_extended') then return nil end
    local ok, p = try(function() return exports.es_extended:getSharedObject().GetPlayerFromId(src) end)
    return ok and p or nil
end

local function norm(item, slot)
    if type(item) ~= 'table' or not item.name then return nil end
    local meta = item.metadata or item.info
    return { name = item.name, slot = tonumber(item.slot) or slot, count = item.count or item.amount or 1,
             metadata = type(meta) == 'table' and meta or {} }
end

--- All items of a player (list of normalized items).
function KarInv.items(src)
    local inv, raw = KarInv.name(), nil
    if inv == 'ox_inventory' then
        local _, r = try(function() return exports.ox_inventory:GetInventoryItems(src) end) raw = r
    elseif inv == 'qs-inventory' then
        local _, r = try(function() return exports['qs-inventory']:GetInventory(src) end) raw = r
    elseif inv == 'codem-inventory' then
        local _, r = try(function() return exports['codem-inventory']:GetInventory(nil, src) end) raw = r
    elseif inv == 'core_inventory' then
        local _, r = try(function() return exports.core_inventory:getInventory(src) end) raw = r
    end
    if type(raw) ~= 'table' then
        local p = qbPlayer(src)
        if p then raw = p.PlayerData.items
        else
            local x = esxPlayer(src)
            if x then local _, r = try(function() return x.getInventory() end) raw = r end
        end
    end
    local list = {}
    for k, item in pairs(raw or {}) do
        local n = norm(item, tonumber(k))
        if n then list[#list + 1] = n end
    end
    return list
end

local function matches(item, name, filter)
    if item.name ~= name then return false end
    for k, v in pairs(filter or {}) do
        if tostring(item.metadata[k]) ~= tostring(v) then return false end
    end
    return true
end

--- Items named `name` whose metadata contains every key/value of `filter`.
function KarInv.find(src, name, filter)
    local out = {}
    for _, item in ipairs(KarInv.items(src)) do
        if matches(item, name, filter) then out[#out + 1] = item end
    end
    return out
end

function KarInv.count(src, name, filter)
    local n = 0
    for _, item in ipairs(KarInv.find(src, name, filter)) do n = n + item.count end
    return n
end

function KarInv.getSlot(src, slot)
    slot = tonumber(slot)
    if KarInv.name() == 'ox_inventory' then
        local ok, item = try(function() return exports.ox_inventory:GetSlot(src, slot) end)
        if ok then return norm(item, slot) end
    end
    for _, item in ipairs(KarInv.items(src)) do
        if item.slot == slot then return item end
    end
end

function KarInv.setMetadata(src, slot, meta)
    local inv = KarInv.name()
    if inv == 'ox_inventory' then
        return (try(function() exports.ox_inventory:SetMetadata(src, slot, meta) end))
    end
    if inv and inv ~= 'qb-inventory' and inv ~= 'ps-inventory' and inv ~= 'lj-inventory' then
        if try(function() exports[inv]:SetItemMetadata(src, slot, meta) end) then return true end
    end
    if inv == 'codem-inventory' then
        local item = KarInv.getSlot(src, slot)
        if item and try(function()
            exports['codem-inventory']:SetItemBySlot(src, slot, { name = item.name, amount = item.count, info = meta, slot = slot })
        end) then return true end
    end
    local p = qbPlayer(src)                                       -- qb / ps / lj: items live in PlayerData
    if p and p.PlayerData.items and p.PlayerData.items[slot] then
        local items = p.PlayerData.items
        items[slot].info = meta
        if try(function() p.Functions.SetPlayerData('items', items) end) then return true end
    end
    print(('[%s] could not set item metadata with %s'):format(RES, tostring(inv)))
    return false
end

function KarInv.canCarry(src, name, count)
    local inv = KarInv.name()
    if inv == 'ox_inventory' then
        local ok, r = try(function() return exports.ox_inventory:CanCarryItem(src, name, count) end)
        return ok and r and true or false
    end
    if inv then
        local ok, r = try(function() return exports[inv]:CanCarryItem(src, name, count) end)
        if ok and r ~= nil then return r and true or false end
        ok, r = try(function() return exports[inv]:CanAddItem(src, name, count) end)
        if ok and r ~= nil then return r and true or false end
    end
    return true                                                   -- unknown: let AddItem decide
end

function KarInv.add(src, name, count, meta)
    local inv = KarInv.name()
    if inv == 'ox_inventory' then
        local ok, r = try(function() return exports.ox_inventory:AddItem(src, name, count, meta) end)
        return ok and r and true or false
    end
    if inv then
        local ok, r = try(function() return exports[inv]:AddItem(src, name, count, nil, meta, RES) end)
        if ok and r ~= false then return true end
    end
    local p = qbPlayer(src)
    if p then
        local ok, r = try(function() return p.Functions.AddItem(name, count, nil, meta) end)
        if ok and r ~= false then return true end
    end
    local x = esxPlayer(src)
    if x and try(function() x.addInventoryItem(name, count, meta) end) then return true end
    return false
end

--- Remove `count` of `name`; `slot` (and `filter`) pick which stack.
function KarInv.remove(src, name, count, filter, slot)
    local inv = KarInv.name()
    if not slot and filter then
        local found = KarInv.find(src, name, filter)[1]
        if not found then return false end
        slot = found.slot
    end
    if inv == 'ox_inventory' then
        -- the slot was found by our own (partial) metadata match; ox compares metadata strictly, so a partial
        -- filter (e.g. only noteId of { noteId, colour, description }) would make it refuse - remove by slot only
        local meta = filter
        if slot then meta = nil end                       -- (not `slot and nil or filter`: that is always filter)
        local ok, r = try(function() return exports.ox_inventory:RemoveItem(src, name, count, meta, slot) end)
        return ok and r and true or false
    end
    if inv then
        local ok, r = try(function() return exports[inv]:RemoveItem(src, name, count, slot, filter) end)
        if ok and r ~= false then return true end
    end
    local p = qbPlayer(src)
    if p then
        local ok, r = try(function() return p.Functions.RemoveItem(name, count, slot) end)
        if ok and r ~= false then return true end
    end
    local x = esxPlayer(src)
    if x and try(function() x.removeInventoryItem(name, count) end) then return true end
    return false
end

---------------------------------------------------------------------------------------------- usable items
-- ox_inventory calls the client export named in its items.lua. Every other inventory registers the item as
-- usable here; using it sends `<resource>:use` (item name, { slot, metadata }) to that player's client.

local usable = {}           -- item name -> true
local registered = {}       -- item name -> how

local function sendUse(src, item)
    local n = norm(item) or { name = item.name, metadata = {} }
    if not n.slot then                                            -- some frameworks pass no slot: use the first one
        local found = KarInv.find(src, n.name)[1]
        if found then n = found end
    end
    TriggerClientEvent(RES .. ':use', src, n.name, { slot = n.slot, metadata = n.metadata or {} })
end

local function registerOne(name)
    local inv = KarInv.name()
    if inv == 'ox_inventory' then return 'ox_inventory (client export)' end
    local cb = function(source, item)
        item = type(item) == 'table' and item or { name = name }
        item.name = item.name or name
        sendUse(source, item)
    end
    if inv == 'qs-inventory' and try(function() exports['qs-inventory']:CreateUsableItem(name, cb) end) then
        return 'qs-inventory'
    end
    if started('qbx_core') and try(function() exports.qbx_core:CreateUseableItem(name, cb) end) then return 'qbx_core' end
    if started('qb-core') and try(function()
        exports['qb-core']:GetCoreObject().Functions.CreateUseableItem(name, cb)
    end) then return 'qb-core' end
    if started('es_extended') and try(function()
        exports.es_extended:getSharedObject().RegisterUsableItem(name, function(source, _, item) cb(source, item) end)
    end) then return 'es_extended' end
end

local function registerAll()
    for name in pairs(usable) do
        if not registered[name] then registered[name] = registerOne(name) end
    end
end

--- Make these items usable on every supported inventory (call once at start).
function KarInv.usable(names)
    for _, n in ipairs(names) do usable[n] = true end
    CreateThread(function()
        for _ = 1, 30 do
            registerAll()
            local missing = false
            for n in pairs(usable) do if not registered[n] then missing = true end end
            if not missing then break end
            Wait(1000)
        end
        local inv = KarInv.name()
        print(('[%s] inventory: %s'):format(RES, inv or 'none found'))
        for n in pairs(usable) do
            if not registered[n] then print(('[%s] item "%s" could not be made usable'):format(RES, n)) end
        end
    end)
end

AddEventHandler('onResourceStart', function(res)
    if res == RES then return end
    for _, n in ipairs(ORDER) do
        if n == res then registered = {} registerAll() return end
    end
    if res == 'qb-core' or res == 'qbx_core' or res == 'es_extended' then registered = {} registerAll() end
end)
