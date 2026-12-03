-- gen_printer3d client: spawns the props, plays their clips from the server state, target options.

Printers = {}                             -- id -> { id, coords, heading, status, ..., obj, pose, token }
local RES = GetCurrentResourceName()
local DICT = Config.AnimDict

function Notify(msg, kind)
    if msg then lib.notify({ title = '3D Printer', description = msg, type = kind or 'error' }) end
end

--- Ask the server to do something with a printer. Returns ok, message.
function Act(id, action, arg)
    local ok, msg = lib.callback.await('gen_printer3d:act', false, id, action, arg)
    return ok, msg
end

-- animation ----------------------------------------------------------------------------------------------
-- A pose is a clip the printer rests in (looped). Going from one pose to another plays a transition first.
-- The print pose has one clip per bed level (client/parts.lua); p.level is the one that is playing.

local POSES = { idle = 'idle', done = 'idle', nobattery = 'battery_out' }
local TRANSITIONS = {
    ['idle>print'] = { 'print_start', 4000 },
    ['print>idle'] = { 'print_end', 4000 },
    ['print>done'] = { 'print_end', 4000 },
    ['done>idle'] = { 'collect', 4667 },
    ['idle>nobattery'] = { 'battery_remove', 4000 },
    ['nobattery>idle'] = { 'battery_insert', 4000 },
}
local TAKEN = 2300                        -- ms into 'collect' when the part is taken off the bed

local function poseOf(p)
    if p.status == 'printing' or p.status == 'paused' then return 'print' end
    if p.status == 'done' then return 'done' end
    return p.battery and 'idle' or 'nobattery'
end

local function play(obj, clip, loop, phase)
    PlayEntityAnim(obj, clip, DICT, 1000.0, loop, true, false, phase or 0.0, 0)
end

local function setSpeed(p, speed)
    if p.pose == 'print' and not p.moving and p.obj then
        SetEntityAnimSpeed(p.obj, DICT, LevelClip(p.level or 0), speed or (p.status == 'paused' and 0.0 or 1.0))
    end
end

--- Change the bed level; the head carries on where it was.
local function setLevel(p, level)
    if p.level == level then return end
    local phase = p.level and GetEntityAnimCurrentTime(p.obj, DICT, LevelClip(p.level)) or 0.0
    p.level = level
    play(p.obj, LevelClip(level), true, phase)
    setSpeed(p)
end

--- The part that belongs on the bed right now.
local function updateParts(p)
    local j, o = p.job, p.output
    if j then
        CreateParts(p, j.recipe, j.item, j.qty)
    elseif p.status == 'done' and o then
        CreateParts(p, o.recipe, o.item, o.pieces or 1)
    elseif p.parts and not p.holdParts then
        RemoveParts(p)
    end
end

--- Bring the prop to the pose of its state; `instant` skips the transition (just spawned).
local function updatePose(p, instant)
    if not p.obj or not DoesEntityExist(p.obj) then return end
    local want = poseOf(p)
    if p.want == want then                                    -- already there or on the way
        setSpeed(p)
        if want == 'print' or want == 'done' then CreateThread(function() updateParts(p) end) end
        return
    end
    local from = p.pose
    p.want = want
    local tr = not instant and from and TRANSITIONS[from .. '>' .. want] or nil
    p.token = (p.token or 0) + 1
    local token, obj = p.token, p.obj
    local function valid() return p.token == token and DoesEntityExist(obj) end
    p.moving = tr ~= nil
    p.holdParts = from == 'done' and want == 'idle' and tr ~= nil or nil
    CreateThread(function()
        lib.requestAnimDict(DICT, 10000)
        if not valid() then return end
        if from == 'print' and tr then                       -- lower the bed to the bottom, then let the head finish its loop
            for l = (p.level or 0) + 1, PART_LEVELS do
                setLevel(p, l)
                Wait(35)
                if not valid() then return end
            end
            SetEntityAnimSpeed(obj, DICT, LevelClip(PART_LEVELS), 4.0)
            local stop, last = GetGameTimer() + 2500, 0.0
            while GetGameTimer() < stop do
                local t = GetEntityAnimCurrentTime(obj, DICT, LevelClip(PART_LEVELS))
                if t > 0.985 or t < last then break end
                last = t
                Wait(0)
                if not valid() then return end
            end
        end
        p.pose = want
        if want == 'print' then p.level = nil end
        updateParts(p)
        if not valid() then return end
        if tr then
            play(obj, tr[1], false)
            if p.holdParts then
                Wait(TAKEN)
                if not valid() then return end
                p.holdParts = nil
                RemoveParts(p)
                Wait(tr[2] - TAKEN)
            else
                Wait(tr[2])
            end
            if not valid() then return end
        end
        p.moving = false
        if want == 'print' then
            setLevel(p, PartLevel(p))
        else
            play(obj, POSES[want], true)
        end
        Wait(50)
        if valid() then setSpeed(p) end
    end)
end

-- bed levels follow the progress of the print
CreateThread(function()
    while true do
        local wait = 1000
        for _, p in pairs(Printers) do
            if p.obj and p.pose == 'print' and not p.moving and p.level then
                wait = 150
                if p.status == 'printing' and DoesEntityExist(p.obj) then
                    local level = PartLevel(p)
                    if level ~= p.level then setLevel(p, level) end
                end
            end
        end
        Wait(wait)
    end
end)

-- player gestures --------------------------------------------------------------------------------------------

local function face(p)
    TaskTurnPedToFaceCoord(cache.ped, p.coords.x, p.coords.y, p.coords.z, 600)
    Wait(500)
end

--- Server action with a small hand animation.
local function gesture(p, action, arg, ms)
    if p.using then return end
    p.using = true
    face(p)
    local ok, msg = Act(p.id, action, arg)
    Notify(msg, ok and 'success' or 'error')
    if ok and ms then
        lib.requestAnimDict('mini@repair', 5000)
        TaskPlayAnim(cache.ped, 'mini@repair', 'fixing_a_ped', 4.0, -4.0, ms, 49, 0.0, false, false, false)
        Wait(ms)
        StopAnimTask(cache.ped, 'mini@repair', 'fixing_a_ped', 2.0)
        RemoveAnimDict('mini@repair')
    end
    p.using = nil
    return ok
end

-- the player's job (for the seize option; the server checks it again) ------------------------------------------

function PlayerJob()
    local ok, name, grade = pcall(function()
        if GetResourceState('qbx_core') == 'started' then
            local j = exports.qbx_core:GetPlayerData().job
            return j.name, j.grade.level
        elseif GetResourceState('qb-core') == 'started' then
            local j = exports['qb-core']:GetCoreObject().Functions.GetPlayerData().job
            return j.name, j.grade.level
        elseif GetResourceState('es_extended') == 'started' then
            local j = exports.es_extended:getSharedObject().GetPlayerData().job
            return j.name, j.grade
        end
    end)
    if ok then return name, tonumber(grade) or 0 end
end

local function jobIn(list)
    if type(list) ~= 'table' then return false end
    local name, grade = PlayerJob()
    local min = name and list[name]
    return min ~= nil and grade >= min
end

local function typeOf(p) return Config.Types[p.type] or Config.Types[Config.DefaultType] end

local function seize(id)
    local p = Printers[id]
    if not p or p.using then return end
    local ok = lib.progressBar({ duration = 6000, label = 'Seizing the printer', useWhileDead = false, canCancel = true,
        disable = { move = true, car = true, combat = true }, anim = { dict = 'mini@repair', clip = 'fixing_a_ped' } })
    if not ok then return end
    local done, msg = lib.callback.await('gen_printer3d:seize', false, id)
    Notify(msg, done and 'success' or 'error')
end

-- target -----------------------------------------------------------------------------------------------------

local function options(id)
    local d = Config.UseDistance
    local function when(fn)
        return function()
            local p = Printers[id]
            return p ~= nil and not p.using and fn(p) and true or false
        end
    end
    local list = {
        { name = 'gen_printer3d_peek', icon = 'fa-solid fa-eye', label = 'Check print', distance = d + 1.0,
          canInteract = function() return Printers[id] ~= nil end,
          onSelect = function() PeekPrinter(id) end },
        { name = 'gen_printer3d_open', icon = 'fa-solid fa-tablet-screen-button', label = 'Use touchscreen', distance = d,
          canInteract = when(function(p) return HasPower(p) end),
          onSelect = function() OpenPanel(id) end },
        { name = 'gen_printer3d_collect', icon = 'fa-solid fa-hand', label = Config.SandBlock and 'Take sand block out' or 'Take finished print', distance = d,
          canInteract = when(function(p) return p.status == 'done' end),
          onSelect = function() CreateThread(function() gesture(Printers[id], 'collect', nil, 2200) end) end },
        { name = 'gen_printer3d_batin', icon = 'fa-solid fa-car-battery', label = 'Insert battery', distance = d,
          canInteract = when(function(p) return not p.battery end),
          onSelect = function() CreateThread(function() gesture(Printers[id], 'batteryIn', nil, 3500) end) end },
        { name = 'gen_printer3d_batout', icon = 'fa-solid fa-car-battery', label = 'Remove battery', distance = d,
          canInteract = when(function(p) return p.battery and (p.status == 'idle' or p.powered) end),
          onSelect = function() CreateThread(function() gesture(Printers[id], 'batteryOut', nil, 3500) end) end },
        { name = 'gen_printer3d_swap', icon = 'fa-solid fa-arrows-rotate', label = 'Swap battery', distance = d,
          canInteract = when(function(p) return p.battery and p.battery < 100 and (p.status ~= 'printing' or p.powered) end),
          onSelect = function() CreateThread(function() gesture(Printers[id], 'batterySwap', nil, 3000) end) end },
        { name = 'gen_printer3d_filament', icon = 'fa-solid fa-cubes', label = 'Load material', distance = d,
          canInteract = when(function(p)
              for k, m in pairs(Config.Materials) do
                  if (p.filament and p.filament[k] or 0) + m.grams <= Config.MaterialCapacity then return true end
              end
              return false
          end),
          onSelect = function() CreateThread(function() gesture(Printers[id], 'filament', nil, 2000) end) end },
    }
    list[#list + 1] = { name = 'gen_printer3d_seize', icon = 'fa-solid fa-handcuffs', label = 'Seize printer', distance = d,
          canInteract = when(function(p) return p.seize and not p.permanent and jobIn(typeOf(p).seize) end),
          onSelect = function() CreateThread(function() seize(id) end) end }
    if Config.Charger then
        list[#list + 1] = { name = 'gen_printer3d_plug', icon = 'fa-solid fa-plug', label = 'Connect charger', distance = d,
              canInteract = when(function(p) return not p.powered and p.battery and not p.charging end),
              onSelect = function() CreateThread(function() gesture(Printers[id], 'charger', true, 1200) end) end }
        list[#list + 1] = { name = 'gen_printer3d_unplug', icon = 'fa-solid fa-plug-circle-xmark', label = 'Disconnect charger', distance = d,
              canInteract = when(function(p) return p.charging end),
              onSelect = function() CreateThread(function() gesture(Printers[id], 'charger', false, 1200) end) end }
    end
    return list
end

-- spawn / despawn ----------------------------------------------------------------------------------------------

local function spawn(p)
    local name = p.model or Config.Model
    local model = joaat(name)
    if not IsModelInCdimage(model) then
        if not p.warned then print(('[%s] model %s is not streamed'):format(RES, name)) end
        p.warned = true
        return
    end
    lib.requestModel(model, 10000)
    if Printers[p.id] ~= p or p.obj then return SetModelAsNoLongerNeeded(model) end      -- removed while loading
    local c = p.coords
    local obj = CreateObjectNoOffset(model, c.x, c.y, c.z, false, false, false)
    SetModelAsNoLongerNeeded(model)
    if obj == 0 then return end
    p.spawnedModel = name
    SetEntityHeading(obj, p.heading)
    if p.tilt then SetEntityRotation(obj, p.tilt.x, p.tilt.y, p.heading, 2, true) end   -- fitted to sloped ground
    FreezeEntityPosition(obj, true)
    SetEntityInvincible(obj, true)
    p.obj, p.pose, p.want, p.moving, p.level = obj, nil, nil, false, nil
    KarTarget.addLocalEntity(obj, options(p.id))
    updatePose(p, true)
end

local function despawn(p)
    if not p.obj then return end
    p.token = (p.token or 0) + 1
    RemoveParts(p)
    p.holdParts, p.level, p.want, p.moving = nil, nil, nil, false
    KarTarget.removeLocalEntity(p.obj, options(p.id))
    if DoesEntityExist(p.obj) then DeleteEntity(p.obj) end
    p.obj, p.pose = nil, nil
end

local function merge(pub)
    local p = Printers[pub.id]
    if not p then
        p = {}
        Printers[pub.id] = p
    end
    local moved = p.coords and (#(p.coords - pub.coords) > 0.01 or math.abs((p.heading or 0) - pub.heading) > 0.01)
    local oldTilt = p.tilt and (p.tilt.x .. ',' .. p.tilt.y) or ''
    for _, k in ipairs({ 'battery', 'job', 'output', 'reason', 'permanent', 'powered', 'seize', 'tilt' }) do p[k] = nil end  -- fields that may be absent
    for k, v in pairs(pub) do p[k] = v end
    if p.job then p.job.at = GetGameTimer() end
    if p.coords and (p.tilt and (p.tilt.x .. ',' .. p.tilt.y) or '') ~= oldTilt then moved = true end
    if moved or (p.obj and p.spawnedModel ~= (p.model or Config.Model)) then despawn(p) end   -- moved or another type
    updatePose(p)
    TriggerEvent('gen_printer3d:changed', p.id)
end

--- Seconds of progress right now (the server sends it every few seconds; the rest is calculated).
function JobProgress(p)
    local j = p.job
    if not j then return 0.0 end
    local v = j.progress
    if p.status == 'printing' then
        v = v + (GetGameTimer() - j.at) / 1000.0 * Config.Modes[p.mode].speed
    end
    return math.min(v, j.total)
end

--- Data for the screens (touchscreen panel and the prop's own display).
--- Mains power, or a battery with charge (or on the charger). Without it the prop's screens are off (black).
function HasPower(p)
    return p.powered == true or (p.battery ~= nil and (p.battery > 0 or p.charging == true))
end

function ScreenState(p)
    local j = p.job
    local m = Config.Modes[p.mode]
    local progress = JobProgress(p)
    return {
        id = p.id, name = p.name, status = p.status, reason = p.reason, locked = p.locked, mode = p.mode, modeLabel = m.label,
        battery = p.battery, charging = p.charging, filament = p.filament, capacity = Config.MaterialCapacity,
        minutes = p.powered and 0 or p.battery and math.floor(p.battery / (Config.DrainPerMinute * m.drain) + 0.5) or 0,
        chargeMinutes = p.battery and math.ceil((100 - p.battery) / Config.ChargePerMinute) or 0,
        job = j and { label = j.label, item = j.item, qty = j.qty, material = j.material, percent = j.total > 0 and progress / j.total * 100 or 0,
                      left = math.max(0, math.ceil((j.total - progress) / m.speed)) } or nil,
        output = p.output, speed = m.speed, history = p.history, block = Config.SandBlock == true,
        powered = p.powered == true, permanent = p.permanent == true, typeLabel = p.typeLabel, power = HasPower(p),
    }
end

RegisterNetEvent('gen_printer3d:state', function(pub) merge(pub) end)

RegisterNetEvent('gen_printer3d:alert', function(coords, seconds)
    if type(coords) ~= 'vector3' then return end
    Notify('Suspicious 3D printing reported. Check your map.', 'warning')
    PlaySoundFrontend(-1, 'Event_Start_Text', 'GTAO_FM_Events_Soundset', false)
    local area = AddBlipForRadius(coords.x + math.random(-40, 40), coords.y + math.random(-40, 40), coords.z, 90.0)
    SetBlipColour(area, 1)
    SetBlipAlpha(area, 110)
    local blip = AddBlipForCoord(GetBlipCoords(area))
    SetBlipSprite(blip, 161)
    SetBlipColour(blip, 1)
    SetBlipScale(blip, 0.9)
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentSubstringPlayerName('Illegal 3D printing')
    EndTextCommandSetBlipName(blip)
    SetTimeout((tonumber(seconds) or 60) * 1000, function()
        RemoveBlip(area)
        RemoveBlip(blip)
    end)
end)

RegisterNetEvent('gen_printer3d:removed', function(id)
    local p = Printers[id]
    if not p then return end
    TriggerEvent('gen_printer3d:gone', id)
    despawn(p)
    Printers[id] = nil
end)

local function refresh()
    local list = lib.callback.await('gen_printer3d:list', false)
    if not list then return end
    local keep = {}
    for _, pub in ipairs(list) do
        keep[pub.id] = true
        merge(pub)
    end
    for id, p in pairs(Printers) do
        if not keep[id] then despawn(p) Printers[id] = nil end
    end
end

RegisterNetEvent('gen_printer3d:reset', refresh)

CreateThread(function()
    refresh()
    while true do
        local pos = GetEntityCoords(cache.ped)
        for _, p in pairs(Printers) do
            local d = #(pos - p.coords)
            if d <= Config.SpawnDistance then
                if p.obj and not DoesEntityExist(p.obj) then p.obj = nil end
                if not p.obj then spawn(p) break end          -- loading yields: look again in the next round
            elseif p.obj and d > Config.SpawnDistance + 10.0 then
                despawn(p)
            end
        end
        Wait(500)
    end
end)

AddEventHandler('onResourceStop', function(name)
    if name ~= RES then return end
    for _, p in pairs(Printers) do despawn(p) end
end)

-- exports for other scripts: the nearest printer and its state -----------------------------------------------------

exports('GetPrinters', function()
    local out = {}
    for id, p in pairs(Printers) do
        out[#out + 1] = { id = id, coords = p.coords, status = p.status, battery = p.battery, filament = p.filament, entity = p.obj }
    end
    return out
end)
exports('OpenPrinter', function(id) if Printers[id] then OpenPanel(id) end end)
