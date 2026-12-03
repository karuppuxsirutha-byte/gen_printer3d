-- KarInv (client): routes "item used" to the resource's handler on every inventory.
--   ox_inventory  -> the client export named in its items.lua (exports.<resource>.<fn>)
--   anything else -> the server bridge sends `<resource>:use` (item name, { slot, metadata })
-- Register a handler once: KarUse('item_name', function(_, slot) ... end) - same arguments as ox's export.

local handlers = {}
local RES = GetCurrentResourceName()

function KarUse(name, fn)
    handlers[name] = fn
end

--- Same as KarUse, but calls one of this resource's own exports (the one ox_inventory's items.lua points at).
function KarUseExport(name, exportName)
    handlers[name] = function(data, slot) return exports[RES][exportName](nil, data, slot) end
end

local INVENTORIES = { 'ox_inventory', 'qs-inventory', 'tgiann-inventory', 'codem-inventory', 'origen_inventory',
                      'core_inventory', 'ps-inventory', 'lj-inventory', 'qb-inventory' }

--- Is any supported inventory running? (Config.Inventory = 'none' -> false)
function KarInventoryRunning()
    local want = Config.Inventory or 'auto'
    if want == 'none' then return false end
    if want ~= 'auto' then return GetResourceState(want) == 'started' end
    for _, n in ipairs(INVENTORIES) do
        if GetResourceState(n) == 'started' then return true end
    end
    return false
end

RegisterNetEvent(GetCurrentResourceName() .. ':use', function(name, slot)
    local fn = handlers[name]
    if fn then fn({ name = name }, slot) end
end)
