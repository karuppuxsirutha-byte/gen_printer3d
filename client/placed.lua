-- gen_printer3d client: printed props in the world. A see-through preview without collision while placing, solid once placed.

if not Config.PlacePrints then return end

local Placed = {}                         -- id -> { id, recipe, coords, heading, obj }

local function recipeById(id)
    for _, r in ipairs(Config.Recipes) do if r.id == id then return r end end
end

local function options(id)
    return { { name = 'gen_printer3d_take', icon = 'fa-solid fa-hand', label = 'Pick up', distance = Config.UseDistance,
               onSelect = function()
                   CreateThread(function()
                       local ok, err = lib.callback.await('gen_printer3d:takePrint', false, id)
                       if not ok then Notify(err) end
                   end)
               end } }
end

local function spawn(o)
    local r = recipeById(o.recipe)
    local hash = r and r.prop and joaat(r.prop)
    if not hash or o.failed then return end
    if not IsModelInCdimage(hash) or not pcall(lib.requestModel, hash, 8000) then
        o.failed = true
        return
    end
    if Placed[o.id] ~= o or o.obj then return SetModelAsNoLongerNeeded(hash) end
    local obj = CreateObjectNoOffset(hash, o.coords.x, o.coords.y, o.coords.z, false, false, false)
    SetModelAsNoLongerNeeded(hash)
    if obj == 0 then return end
    SetEntityHeading(obj, o.heading)
    FreezeEntityPosition(obj, true)
    SetEntityCollision(obj, true, true)
    o.obj = obj
    KarTarget.addLocalEntity(obj, options(o.id))
end

local function despawn(o)
    if not o.obj then return end
    KarTarget.removeLocalEntity(o.obj, options(o.id))
    if DoesEntityExist(o.obj) then DeleteEntity(o.obj) end
    o.obj = nil
end

local function refresh()
    local list = lib.callback.await('gen_printer3d:placedList', false)
    if not list then return end
    for _, o in pairs(Placed) do despawn(o) end
    Placed = {}
    for _, o in ipairs(list) do Placed[o.id] = o end
end

RegisterNetEvent('gen_printer3d:placedReset', refresh)
RegisterNetEvent('gen_printer3d:placedAdd', function(o) Placed[o.id] = o end)
RegisterNetEvent('gen_printer3d:placedRemove', function(id)
    if Placed[id] then despawn(Placed[id]) end
    Placed[id] = nil
end)

CreateThread(function()
    refresh()
    while true do
        local pos = GetEntityCoords(cache.ped)
        local todo
        for _, o in pairs(Placed) do
            local d = #(pos - o.coords)
            if d <= Config.SpawnDistance then
                if o.obj and not DoesEntityExist(o.obj) then o.obj = nil end
                if not o.obj and not o.failed then todo = todo or o end
            elseif o.obj and d > Config.SpawnDistance + 10.0 then
                despawn(o)
            end
        end
        if todo then spawn(todo) end
        Wait(todo and 50 or 500)
    end
end)

AddEventHandler('onResourceStop', function(name)
    if name ~= GetCurrentResourceName() then return end
    for _, o in pairs(Placed) do despawn(o) end
end)

-- using a printed item ----------------------------------------------------------------------------------------

local function use(item)
    local r
    for _, x in ipairs(Config.Recipes) do
        if x.item == item and x.prop and x.place then r = x break end
    end
    if not r then return end
    PlaceGhost(r.prop, function(pos, heading)
        return lib.callback.await('gen_printer3d:placePrint', false, item, pos, heading)
    end)
end

-- ox_inventory: items.lua -> client = { export = 'gen_printer3d.usePrinted' }
exports('usePrinted', function(data, slot)
    local item = type(data) == 'table' and data.name or (type(slot) == 'table' and slot.name)
    if item then CreateThread(function() use(item) end) end
end)

-- every other inventory: the server bridge sends the use here
for _, r in ipairs(Config.Recipes) do
    if r.place and r.prop then KarUseExport(r.item, 'usePrinted') end
end
