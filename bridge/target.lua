-- KarTarget (client): one targeting API over ox_target, qb-target and qtarget, with a built-in fallback
-- (help text + E) when none of them is running. No target resource is a dependency.
--
--   KarTarget.addLocalEntity(entity, options)      KarTarget.removeLocalEntity(entity)
--   KarTarget.addSphereZone({ coords, radius, options }) -> handle      KarTarget.removeZone(handle)
--
-- options use the ox_target format: { name, icon, label, distance, canInteract = fn(entity, distance), onSelect = fn(data) }
-- Config.Target = 'auto' | 'ox_target' | 'qb-target' | 'qtarget' | 'none'   ('none' = built-in fallback)

KarTarget = {}

local RES = GetCurrentResourceName()
local ORDER = { 'ox_target', 'qb-target', 'qtarget' }
local zoneCount = 0
local local_ = { entities = {}, zones = {} }   -- built-in fallback registry

local function started(n) return GetResourceState(n) == 'started' end

local function backend()
    local want = Config.Target or 'auto'
    if want == 'none' then return nil end
    if want ~= 'auto' then return started(want) and want or nil end
    for _, n in ipairs(ORDER) do
        if started(n) then return n end
    end
end

local function maxDistance(options)
    local d = 2.0
    for _, o in ipairs(options) do d = math.max(d, o.distance or 2.0) end
    return d
end

-- ox_target options -> qb-target / qtarget options
local function toQb(options)
    local list = {}
    for _, o in ipairs(options) do
        list[#list + 1] = {
            icon = o.icon, label = o.label, num = #list + 1,
            canInteract = function(entity, distance)
                if o.distance and distance and distance > o.distance then return false end
                return not o.canInteract or o.canInteract(entity, distance) ~= false
            end,
            action = function(entity) if o.onSelect then o.onSelect({ entity = entity }) end end,
        }
    end
    return list
end

local function labels(options)
    local l = {}
    for _, o in ipairs(options) do l[#l + 1] = o.label end
    return l
end

---------------------------------------------------------------------------------------------- entities

function KarTarget.addLocalEntity(entity, options)
    local b = backend()
    local h = { kind = 'entity', entity = entity, options = options, backend = b }
    if b == 'ox_target' then
        exports.ox_target:addLocalEntity(entity, options)
    elseif b then
        exports[b]:AddTargetEntity(entity, { options = toQb(options), distance = maxDistance(options) })
    else
        local_.entities[entity] = h
    end
    return h
end

function KarTarget.removeLocalEntity(entity, options)
    local h = local_.entities[entity]
    if h then local_.entities[entity] = nil return end
    local b = backend()
    if b == 'ox_target' then
        exports.ox_target:removeLocalEntity(entity)
    elseif b then
        pcall(function() exports[b]:RemoveTargetEntity(entity, options and labels(options) or nil) end)
    end
end

---------------------------------------------------------------------------------------------- sphere zones

function KarTarget.addSphereZone(z)
    local b = backend()
    local h = { kind = 'zone', coords = z.coords, radius = z.radius or 0.3, options = z.options, backend = b }
    if b == 'ox_target' then
        h.id = exports.ox_target:addSphereZone({ coords = z.coords, radius = h.radius, debug = false, options = z.options })
    elseif b then
        zoneCount = zoneCount + 1
        h.id = ('%s_zone_%d'):format(RES, zoneCount)
        exports[b]:AddCircleZone(h.id, z.coords, h.radius, { name = h.id, debugPoly = false, useZ = true },
            { options = toQb(z.options), distance = maxDistance(z.options) })
    else
        local_.zones[h] = true
    end
    return h
end

function KarTarget.removeZone(h)
    if type(h) ~= 'table' then return end
    if local_.zones[h] then local_.zones[h] = nil return end
    if h.backend == 'ox_target' and started('ox_target') then
        exports.ox_target:removeZone(h.id)
    elseif h.backend and started(h.backend) then
        pcall(function() exports[h.backend]:RemoveZone(h.id) end)
    end
end

---------------------------------------------------------------------------------------------- built-in fallback
-- No target resource: the nearest target in reach shows its options as help text.
-- E = select, arrow left / right = other option.

local pick = 1

local function nearest(me)
    local best, bestD, bestEnt
    for ent, h in pairs(local_.entities) do
        if DoesEntityExist(ent) then
            local d = #(me - GetEntityCoords(ent))
            if d <= maxDistance(h.options) and (not bestD or d < bestD) then best, bestD, bestEnt = h, d, ent end
        end
    end
    for h in pairs(local_.zones) do
        local d = #(me - h.coords) - h.radius
        if d <= maxDistance(h.options) and (not bestD or d < bestD) then best, bestD, bestEnt = h, d, nil end
    end
    return best, bestD, bestEnt
end

CreateThread(function()
    while true do
        local wait = 500
        if next(local_.entities) or next(local_.zones) then
            local me = GetEntityCoords(PlayerPedId())
            local h, d, ent = nearest(me)
            if h then
                local opts = {}
                for _, o in ipairs(h.options) do
                    if d <= (o.distance or 2.0) and (not o.canInteract or o.canInteract(ent, d) ~= false) then
                        opts[#opts + 1] = o
                    end
                end
                if #opts > 0 then
                    wait = 0
                    if IsControlJustPressed(0, 175) then pick = pick % #opts + 1 end
                    if IsControlJustPressed(0, 174) then pick = (pick - 2) % #opts + 1 end
                    if pick > #opts then pick = 1 end
                    local text = ('~INPUT_CONTEXT~ %s'):format(opts[pick].label)
                    if #opts > 1 then text = text .. ('~n~~INPUT_CELLPHONE_LEFT~ ~INPUT_CELLPHONE_RIGHT~ %d/%d'):format(pick, #opts) end
                    AddTextEntry('kar_target_help', text)
                    BeginTextCommandDisplayHelp('kar_target_help')
                    EndTextCommandDisplayHelp(0, false, false, -1)
                    if IsControlJustPressed(0, 38) and opts[pick].onSelect then
                        opts[pick].onSelect({ entity = ent, coords = h.coords })
                    end
                end
            end
        end
        Wait(wait)
    end
end)
