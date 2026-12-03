-- gen_printer3d placement: see-through prop without collision where the player looks, scroll to rotate, E to place
-- (floors and tables). Used for printers and for printed props.

local placing, ghost = false, nil

local function rotToDir(rot)
    local rx, rz = math.rad(rot.x), math.rad(rot.z)
    local c = math.abs(math.cos(rx))
    return vec3(-math.sin(rz) * c, math.cos(rz) * c, math.sin(rx))
end

local function aimPoint()
    local from = GetGameplayCamCoord()
    local to = from + rotToDir(GetGameplayCamRot(2)) * 10.0
    local ray = StartExpensiveSynchronousShapeTestLosProbe(from.x, from.y, from.z, to.x, to.y, to.z, 1 | 16, ghost, 4)
    local _, hit, coords, normal, ent = GetShapeTestResult(ray)
    if hit ~= 1 or normal.z < 0.9 then return nil end                       -- flat surfaces only
    if ent ~= 0 and GetEntityType(ent) == 3 then                             -- not on top of another printer
        local m = GetEntityModel(ent)
        for _, t in pairs(Config.Types) do if m == joaat(t.model or Config.Model) then return nil end end
    end
    if #(coords - GetEntityCoords(cache.ped)) > Config.PlaceMaxDistance then return nil end
    return coords
end

--- Place `modelName`. confirm(pos, heading) -> ok, message; pos is where the model's origin goes (it stands on the surface).
function PlaceGhost(modelName, confirm)
    if placing then return end
    local model = joaat(modelName)
    if not IsModelInCdimage(model) then return Notify(('Model %s is not streamed.'):format(modelName)) end
    placing = true
    if not pcall(lib.requestModel, model, 10000) then
        placing = false
        return Notify('The model did not load.')
    end
    local start = GetEntityCoords(cache.ped)
    local low = GetModelDimensions(model)
    ghost = CreateObjectNoOffset(model, start.x, start.y, start.z - 5.0, false, false, false)
    SetModelAsNoLongerNeeded(model)
    SetEntityCollision(ghost, false, false)
    FreezeEntityPosition(ghost, true)
    local heading = GetEntityHeading(cache.ped)                              -- front is -Y: faces the player
    lib.showTextUI('[E] Place  \n[Scroll] Rotate  \n[Backspace] Cancel')

    while placing do
        for _, c in ipairs({ 14, 15, 16, 17, 24, 25, 37 }) do DisableControlAction(0, c, true) end
        if IsDisabledControlJustPressed(0, 14) then heading = heading - 7.5 end
        if IsDisabledControlJustPressed(0, 15) then heading = heading + 7.5 end

        local pos = aimPoint()
        if pos then
            pos = vec3(pos.x, pos.y, pos.z - low.z)                          -- models whose origin is not at their bottom
            SetEntityCoordsNoOffset(ghost, pos.x, pos.y, pos.z, false, false, false)
            SetEntityHeading(ghost, heading % 360.0)
        end
        SetEntityAlpha(ghost, pos and 170 or 0, false)

        if pos and IsControlJustPressed(0, 38) then                          -- E
            local ok, err = confirm(pos, heading % 360.0)
            if not ok then Notify(err or 'Could not place it here.') end
            placing = false
        elseif IsControlJustPressed(0, 177) or IsControlJustPressed(0, 194) or IsEntityDead(cache.ped) then
            placing = false
        end
        Wait(0)
    end

    lib.hideTextUI()
    DeleteEntity(ghost)
    ghost = nil
end

--- Place a printer of type `key`. Admins pass opts { type, permanent, powered, locked, name }.
function PlacePrinter(slot, admin, key, opts)
    local t = Config.Types[key] or Config.Types[Config.DefaultType]
    PlaceGhost(t.model or Config.Model, function(pos, heading)
        return lib.callback.await('gen_printer3d:place', false, pos, heading, slot, admin, opts)
    end)
end

local function typeOfItem(name)
    for key, t in pairs(Config.Types) do if t.item and t.item == name then return key end end
end

-- ox_inventory: items.lua -> client = { export = 'gen_printer3d.usePrinter' } (the same export for every printer item)
exports('usePrinter', function(data, slot)
    local s = type(slot) == 'table' and slot.slot or tonumber(slot) or (type(data) == 'table' and data.slot) or nil
    local name = type(data) == 'table' and data.name or type(slot) == 'table' and slot.name or nil
    CreateThread(function() PlacePrinter(s, false, typeOfItem(name)) end)
end)

-- every other inventory: the server bridge sends the use here
for _, t in pairs(Config.Types) do
    if t.item then KarUseExport(t.item, 'usePrinter') end
end

RegisterNetEvent('gen_printer3d:adminPlace', function(opts)
    opts = type(opts) == 'table' and opts or {}
    if opts.type and not Config.Types[opts.type] then return Notify(('Unknown printer type "%s".'):format(opts.type)) end
    CreateThread(function() PlacePrinter(nil, true, opts.type, opts) end)
end)

AddEventHandler('onResourceStop', function(name)
    if name ~= GetCurrentResourceName() or not placing then return end
    lib.hideTextUI()
    if ghost and DoesEntityExist(ghost) then DeleteEntity(ghost) end
end)
