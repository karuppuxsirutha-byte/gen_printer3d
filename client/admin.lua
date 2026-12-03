-- gen_printer3d admin panel (/printeradmin, Config.AdminCommand): a NUI window in the printer touchscreen style (html/admin.js) to place
-- permanent printers of every type and to manage every printer on the server. The server checks Config.AdminAce for every action.

local list, open = {}, false            -- list: array from the server (keep it an array: it goes to the page as JSON)

local function fetch()
    list = lib.callback.await('gen_printer3d:adminList', false) or {}
    return list
end

--- The same list for the page: vectors do not survive JSON (they arrive as null), so coords go as plain numbers.
local function nui(l)
    local out = {}
    for i, p in ipairs(l or list) do
        local c = {}
        for k, v in pairs(p) do c[k] = v end
        if p.coords then c.coords = { x = p.coords.x + 0.0, y = p.coords.y + 0.0, z = p.coords.z + 0.0 } end
        out[i] = c
    end
    return out
end

local function find(id)
    for _, p in ipairs(list) do if p.id == id then return p end end
end

local function types()
    local out = {}
    for _, key in ipairs(Config.TypeOrder) do
        local t = Config.Types[key]
        if t then
            local n = 0
            if t.recipes then n = #t.recipes else n = #Config.Recipes end
            out[#out + 1] = { key = key, label = t.label, item = t.item or nil, recipes = n,
                              alert = t.alert and math.floor((t.alert.chance or 0) * 100 + 0.5) or nil, seize = t.seize and true or nil,
                              illegal = (t.alert or t.seize or t.noUse) and true or nil,
                              dark = (t.model or Config.Model) ~= Config.Model or nil }
        end
    end
    return out
end

local function show()
    open = true
    SetNuiFocus(true, true)
    SendNUIMessage({ type = 'admin', list = nui(), types = types(), images = Config.ItemImages, defaultType = Config.DefaultType })
end

local function hide()
    open = false
    SetNuiFocus(false, false)
    SendNUIMessage({ type = 'adminHide' })
end

local function front(p, dist)              -- a point in front of the printer (its front is -Y)
    local h = math.rad(p.heading or 0.0)
    return vec3(p.coords.x + math.sin(h) * dist, p.coords.y - math.cos(h) * dist, p.coords.z)
end

local function teleport(p)
    local pos = front(p, 1.1)
    local ped = cache.ped
    DoScreenFadeOut(250)
    Wait(260)
    RequestCollisionAtCoord(pos.x, pos.y, pos.z)
    SetEntityCoords(ped, pos.x, pos.y, pos.z, false, false, false, false)
    SetEntityHeading(ped, ((p.heading or 0.0) + 180.0) % 360.0)       -- facing the printer
    local t = GetGameTimer() + 3000
    while not HasCollisionLoadedAroundEntity(ped) and GetGameTimer() < t do Wait(50) end
    DoScreenFadeIn(250)
end

RegisterNetEvent('gen_printer3d:adminMenu', function()
    CreateThread(function()
        fetch()
        show()
    end)
end)

RegisterNUICallback('admin_close', function(_, cb)
    cb({})
    open = false
    SetNuiFocus(false, false)
end)

RegisterNUICallback('admin_refresh', function(_, cb)
    fetch()
    cb({ list = nui() })
end)

RegisterNUICallback('admin_do', function(data, cb)
    if type(data) ~= 'table' then return cb({ ok = false }) end
    local ok, msg = lib.callback.await('gen_printer3d:adminDo', false, data.id, data.op, data.arg)
    fetch()
    cb({ ok = ok and true or false, msg = msg, list = nui() })
end)

RegisterNUICallback('admin_waypoint', function(data, cb)
    cb({})
    local p = type(data) == 'table' and find(data.id)
    if p then SetNewWaypoint(p.coords.x, p.coords.y) end
end)

RegisterNUICallback('admin_teleport', function(data, cb)
    cb({})
    local p = type(data) == 'table' and find(data.id)
    if not p then return end
    hide()
    CreateThread(function() teleport(p) end)
end)

--- Place it again where the admin aims, then back to the panel.
RegisterNUICallback('admin_move', function(data, cb)
    cb({})
    local p = type(data) == 'table' and find(data.id)
    if not p then return end
    hide()
    CreateThread(function()
        local t = Config.Types[p.type] or Config.Types[Config.DefaultType]
        PlaceGhost(t.model or Config.Model, function(pos, heading, tilt)
            local ok, msg = lib.callback.await('gen_printer3d:adminDo', false, p.id, 'move', { pos = pos, heading = heading, tilt = tilt })
            if ok then Notify(msg, 'success') end
            return ok, msg
        end, PRINTER_FEET)
        fetch()
        show()
    end)
end)

RegisterNUICallback('admin_place', function(data, cb)
    cb({})
    if type(data) ~= 'table' or not Config.Types[data.type] then return end
    local opts = { type = data.type, name = type(data.name) == 'string' and data.name or nil,
                   permanent = data.permanent == true, powered = data.powered == true, locked = data.locked == true }
    hide()
    CreateThread(function()
        PlacePrinter(nil, true, opts.type, opts)
        fetch()
        show()
    end)
end)

-- live: printers change while the panel is open
local lastLive = 0
AddEventHandler('gen_printer3d:changed', function()
    if not open or GetGameTimer() - lastLive < 2000 then return end
    lastLive = GetGameTimer()
    CreateThread(function()
        fetch()
        if open then SendNUIMessage({ type = 'adminList', list = nui() }) end
    end)
end)

AddEventHandler('onResourceStop', function(name)
    if name == GetCurrentResourceName() and open then SetNuiFocus(false, false) end
end)
