-- gen_printer3d client: sand blocks in the world: place, crack open with a hammer, take the print out of the rubble.

if not Config.SandBlock then return end

local MODELS = { [0] = 'kar_printer3d_sand', 'kar_printer3d_crack1', 'kar_printer3d_crack2', 'kar_printer3d_rubble' }
local OPEN = 3
local Blocks = {}                         -- id -> { id, recipe, item, pieces, coords, heading, stage, obj, shown, parts }
local busy = false

-- effects ---------------------------------------------------------------------------------------------------------

local function dust(c, big)
    CreateThread(function()
        lib.requestNamedPtfxAsset('core', 3000)
        for i = 1, big and 3 or 1 do
            UseParticleFxAsset('core')
            StartParticleFxNonLoopedAtCoord('ent_dst_concrete_large', c.x, c.y, c.z + 0.04 * i, 0.0, 0.0, 0.0, big and 0.35 or 0.18, false, false, false)
            UseParticleFxAsset('core')
            StartParticleFxNonLoopedAtCoord('bul_sand_loose', c.x, c.y, c.z + 0.05, 0.0, 0.0, 0.0, big and 1.6 or 1.0, false, false, false)
            Wait(60)
        end
    end)
    local d = #(GetEntityCoords(cache.ped) - c)
    if Config.Sound and d < 15.0 then
        SendNUIMessage({ type = 'crack', volume = (1.0 - d / 15.0) ^ 2 * 0.5, big = big })
    end
end

-- cracking --------------------------------------------------------------------------------------------------------

local hammer                              -- the hammer in the hand while cracking

local function dropHammer()
    if hammer and DoesEntityExist(hammer) then DeleteEntity(hammer) end
    hammer = nil
end

local function holdHammer(ped)
    local h = Config.Hammer
    local hash = joaat(h.model)
    if not IsModelInCdimage(hash) or not pcall(lib.requestModel, hash, 3000) then return end
    local p = GetEntityCoords(ped)
    hammer = CreateObject(hash, p.x, p.y, p.z - 3.0, true, true, false)
    SetModelAsNoLongerNeeded(hash)
    SetEntityCollision(hammer, false, false)
    AttachEntityToEntity(hammer, ped, GetPedBoneIndex(ped, h.bone), h.pos.x, h.pos.y, h.pos.z, h.rot.x, h.rot.y, h.rot.z, true, true, false, true, 1, true)
end

-- The custom animation (stream/kar_printer3d_hammer.ycd, made by anim_hammer/author.py): kneel on the right knee next to
-- the block and hit it with the hammer. One loop is 1.2 s; the hammer lands at half of it, REACH from the clip's origin.
local HAMMER_DICT, HAMMER_CLIP = 'kar_printer3d_hammer', 'hit'
local HIT_PHASE = 0.5
local REACH = vec2(0.099, 0.66)                                   -- where the hammer face lands (x right, y forward)

--- Returns true when it ran (false: the animation did not load, use the old swing).
local function kneelAndHammer(ped, id)
    local b = Blocks[id]
    if not b or not pcall(lib.requestAnimDict, HAMMER_DICT, 5000) then return false end
    local c, p = b.coords, GetEntityCoords(ped)
    local h = GetHeadingFromVector_2d(c.x - p.x, c.y - p.y)
    local r = math.rad(h)
    local ox = c.x - (REACH.x * math.cos(r) - REACH.y * math.sin(r))
    local oy = c.y - (REACH.x * math.sin(r) + REACH.y * math.cos(r))
    TaskGoStraightToCoord(ped, ox, oy, p.z, 1.0, 4000, h, 0.05)  -- step to the spot first, so the hammer lands on the block
    local t = GetGameTimer() + 4000
    while GetGameTimer() < t and #(GetEntityCoords(ped).xy - vec2(ox, oy)) > 0.12 do Wait(50) end
    holdHammer(ped)
    TaskPlayAnimAdvanced(ped, HAMMER_DICT, HAMMER_CLIP, ox, oy, c.z, 0.0, 0.0, h, 2.0, 1.5, -1, 1, 0.0, 0, 0)
    local last, started = 0.0, GetGameTimer()
    while Blocks[id] and Blocks[id].stage < OPEN and not IsEntityDead(ped) do
        if not IsEntityPlayingAnim(ped, HAMMER_DICT, HAMMER_CLIP, 3) then
            if GetGameTimer() - started > 1500 then break end    -- interrupted (ragdoll, another task)
        else
            local now = GetEntityAnimCurrentTime(ped, HAMMER_DICT, HAMMER_CLIP)
            if last < HIT_PHASE and now >= HIT_PHASE then        -- the hammer is on the block now
                local ok, msg = lib.callback.await('gen_printer3d:hitBlock', false, id)
                if not ok then
                    Notify(msg)
                    break
                end
            end
            last = now
        end
        if IsControlJustPressed(0, 73) or IsControlJustPressed(0, 177) then break end   -- X / Backspace: stop
        Wait(0)
    end
    Wait(250)
    StopAnimTask(ped, HAMMER_DICT, HAMMER_CLIP, 1.5)
    RemoveAnimDict(HAMMER_DICT)
    dropHammer()
    return true
end

local function crack(id)
    local b = Blocks[id]
    if busy or not b or b.stage >= OPEN then return end
    busy = true
    local hw = joaat('WEAPON_HAMMER')                              -- hammer weapon on the ped (not in the inventory): hold it so the server sees it
    if HasPedGotWeapon(cache.ped, hw, false) and GetSelectedPedWeapon(cache.ped) ~= hw then
        SetCurrentPedWeapon(cache.ped, hw, true)
        Wait(300)
    end
    local ok, msg = lib.callback.await('gen_printer3d:canCrack', false, id)
    if not ok then
        busy = false
        return Notify(msg)
    end
    local ped = cache.ped
    SetCurrentPedWeapon(ped, joaat('WEAPON_UNARMED'), true)
    local low = b.coords.z < GetEntityCoords(ped).z - 0.45          -- on the floor: hit downwards
    if low and kneelAndHammer(ped, id) then                        -- on the floor: kneel down and hammer (custom animation)
        busy = false
        return
    end
    TaskTurnPedToFaceCoord(ped, b.coords.x, b.coords.y, b.coords.z, 700)
    Wait(600)
    local dict, clip = 'melee@large_wpn@streamed_core', low and 'ground_attack_on_spot' or 'ground_attack_0'
    lib.requestAnimDict(dict, 5000)
    holdHammer(ped)
    while Blocks[id] and Blocks[id].stage < OPEN and not IsEntityDead(ped) do
        TaskPlayAnim(ped, dict, clip, 6.0, -6.0, 1200, 0, 0.0, false, false, false)
        Wait(620)                                                  -- the hammer comes down
        ok, msg = lib.callback.await('gen_printer3d:hitBlock', false, id)
        if not ok then
            Notify(msg)
            break
        end
        Wait(650)
    end
    StopAnimTask(ped, dict, clip, 2.0)
    RemoveAnimDict(dict)
    dropHammer()
    busy = false
end

local function take(id)
    if busy then return end
    busy = true
    lib.requestAnimDict('pickup_object', 3000)
    TaskPlayAnim(cache.ped, 'pickup_object', 'pickup_low', 6.0, -6.0, 900, 0, 0.0, false, false, false)
    Wait(600)
    local ok, msg = lib.callback.await('gen_printer3d:takeBlock', false, id)
    Notify(msg, ok and 'success' or 'error')
    busy = false
end

local function options(id)
    local d = Config.UseDistance
    local function at(fn)
        return function()
            local b = Blocks[id]
            return b ~= nil and not busy and fn(b.stage)
        end
    end
    return {
        { name = 'gen_printer3d_crack', icon = 'fa-solid fa-hammer', label = Config.CrackItem and 'Crack open (hammer)' or 'Crack open', distance = d,
          canInteract = at(function(s) return s < OPEN end), onSelect = function() CreateThread(function() crack(id) end) end },
        { name = 'gen_printer3d_blockup', icon = 'fa-solid fa-hand', label = 'Pick up block', distance = d,
          canInteract = at(function(s) return s == 0 end), onSelect = function() CreateThread(function() take(id) end) end },
        { name = 'gen_printer3d_blocktake', icon = 'fa-solid fa-hand-holding', label = 'Take print', distance = d,
          canInteract = at(function(s) return s >= OPEN end), onSelect = function() CreateThread(function() take(id) end) end },
    }
end

-- props -----------------------------------------------------------------------------------------------------------

local function despawn(b)
    if b.obj then
        KarTarget.removeLocalEntity(b.obj, options(b.id))
        if DoesEntityExist(b.obj) then DeleteEntity(b.obj) end
    end
    for _, o in ipairs(b.parts or {}) do if DoesEntityExist(o) then DeleteEntity(o) end end
    b.obj, b.parts, b.shown = nil, nil, nil
end

local function spawnStage(b)
    local stage = b.stage
    local hash = joaat(MODELS[stage])
    if not IsModelInCdimage(hash) or not pcall(lib.requestModel, hash, 8000) then
        b.failed = true
        return
    end
    if Blocks[b.id] ~= b or b.stage ~= stage then return SetModelAsNoLongerNeeded(hash) end
    local c = b.coords
    local obj = CreateObjectNoOffset(hash, c.x, c.y, c.z, false, false, false)
    SetModelAsNoLongerNeeded(hash)
    if obj == 0 then return end
    SetEntityHeading(obj, b.heading)
    FreezeEntityPosition(obj, true)
    despawn(b)                                                     -- the new stage is there: now the old one can go
    b.obj, b.shown = obj, stage
    KarTarget.addLocalEntity(obj, options(b.id))
    if stage >= OPEN then                                          -- the print stands in the rubble, as big as it was printed
        local copies = math.max(1, math.min(b.pieces or 1, Config.PrintCopies, 4))
        local spec = PartSpec(b.recipe, b.item, copies)
        if not spec or b.obj ~= obj then return end
        lib.requestModel(spec.hash, 8000)
        b.parts = {}
        for i = 1, copies do
            local o = CreateObjectNoOffset(spec.hash, c.x, c.y, c.z, false, false, false)
            if o ~= 0 then
                SetEntityCollision(o, false, false)
                FreezeEntityPosition(o, true)
                local cell = PartCell(copies, i)
                PlacePart(o, c, b.heading, cell[1] * spec.step, cell[2] * spec.step, 0.005, spec, 1.0)
                b.parts[#b.parts + 1] = o
            end
        end
        b.spec, b.copies = spec, copies
        SetModelAsNoLongerNeeded(spec.hash)
    end
end

--- One at a time per block; a stage that changed meanwhile is picked up by the loop.
local function spawn(b)
    if b.spawning then return end
    b.spawning = true
    local ok, err = pcall(spawnStage, b)
    b.spawning = nil
    if not ok then print('[gen_printer3d] ' .. tostring(err)) end
    if Blocks[b.id] ~= b then despawn(b) end
end

local function refresh()
    local list = lib.callback.await('gen_printer3d:blockList', false)
    if not list then return end
    for _, b in pairs(Blocks) do despawn(b) end
    Blocks = {}
    for _, b in ipairs(list) do Blocks[b.id] = b end
end

RegisterNetEvent('gen_printer3d:blockReset', refresh)

RegisterNetEvent('gen_printer3d:blockState', function(pub, hit)
    local b = Blocks[pub.id]
    if not b then
        Blocks[pub.id] = pub
        return
    end
    b.stage = pub.stage
    if hit and b.obj then
        dust(b.coords, pub.stage >= OPEN)
        CreateThread(function() spawn(b) end)
    end
end)

RegisterNetEvent('gen_printer3d:blockRemove', function(id)
    local b = Blocks[id]
    if not b then return end
    Blocks[id] = nil
    despawn(b)
end)

CreateThread(function()
    refresh()
    while true do
        local pos, todo = GetEntityCoords(cache.ped), nil
        for _, b in pairs(Blocks) do
            local d = #(pos - b.coords)
            if d <= Config.SpawnDistance then
                if b.obj and not DoesEntityExist(b.obj) then b.obj = nil end
                if (not b.obj or b.shown ~= b.stage) and not b.failed then todo = todo or b end
                if b.parts and b.spec and d < 25.0 then            -- keep their size (the game can reset a scaled matrix)
                    for i, o in ipairs(b.parts) do
                        local cell = PartCell(b.copies, i)
                        if DoesEntityExist(o) then PlacePart(o, b.coords, b.heading, cell[1] * b.spec.step, cell[2] * b.spec.step, 0.005, b.spec, 1.0) end
                    end
                end
            elseif b.obj and d > Config.SpawnDistance + 10.0 then
                despawn(b)
            end
        end
        if todo then spawn(todo) end
        Wait(todo and 100 or 500)
    end
end)

AddEventHandler('onResourceStop', function(name)
    if name ~= GetCurrentResourceName() then return end
    dropHammer()
    for _, b in pairs(Blocks) do despawn(b) end
end)

-- ox_inventory: items.lua -> client = { export = 'gen_printer3d.useBlock' }
exports('useBlock', function(data, slot)
    local s = type(slot) == 'table' and slot.slot or (type(data) == 'table' and data.slot) or nil
    CreateThread(function()
        PlaceGhost(MODELS[0], function(pos, heading)
            return lib.callback.await('gen_printer3d:placeBlock', false, s, pos, heading)
        end)
    end)
end)

KarUseExport(Config.BlockItem, 'useBlock')
