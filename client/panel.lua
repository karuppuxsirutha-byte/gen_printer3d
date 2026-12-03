-- gen_printer3d: a printer in use. The touchscreen on the prop itself (client/touch.lua); a printer without power has a black
-- screen, so it opens as a window on the player's screen (NUI) instead. Both show the same page (html/app.js).

local openId                              -- printer in use
local detail                              -- last answer of gen_printer3d:open
local touch                               -- true: on the prop, false: window
local opening

local function deliver(msg)
    if touch then ScreenSend(msg) else SendNUIMessage(msg) end
end

local function send(force)
    local p = openId and Printers[openId]
    if not p or not detail then return end
    if touch and not force then return end                   -- client/screen.lua sends the running numbers
    deliver({ type = 'state', state = ScreenState(p), detail = force and detail or nil })
end

function ClosePanel()
    if not openId then return end
    openId, detail = nil, nil
    if touch then
        TouchStop()
    else
        SetNuiFocus(false, false)
        SendNUIMessage({ type = 'close' })
    end
    ClearPedTasks(cache.ped)
end

--- Load recipes, item counts and rights again (after something changed).
local function reload()
    local id = openId
    if not id then return end
    local d, err = lib.callback.await('gen_printer3d:open', false, id)
    if openId ~= id then return end
    if not d then
        ClosePanel()
        return Notify(err)
    end
    detail = d
    send(true)
end

local function openMessage(p)
    local modes = {}
    for _, k in ipairs(Config.ModeOrder) do
        local m = Config.Modes[k]
        if m then modes[#modes + 1] = { id = k, label = m.label, speed = m.speed, drain = m.drain } end
    end
    return { type = 'open', state = ScreenState(p), detail = detail, modes = modes, capacity = Config.MaterialCapacity,
             maxQty = Config.MaxQuantity, images = Config.ItemImages, drain = Config.DrainPerMinute,
             pickup = detail and detail.pickup or false, charger = Config.Charger == true, mainsCharges = Config.MainsCharges == true }
end

function OpenPanel(id)
    if openId or opening or not Printers[id] then return end
    if ClosePeek then ClosePeek() end
    opening = true
    CreateThread(function()
        local d, err = lib.callback.await('gen_printer3d:open', false, id)
        local p = Printers[id]
        if not d or not p then
            opening = nil
            return Notify(err)
        end
        openId, detail, touch = id, d, HasPower(p)     -- no power: the prop's screen is off, use the window
        if not touch then TaskTurnPedToFaceCoord(cache.ped, p.coords.x, p.coords.y, p.coords.z, 800) end
        if touch and not TouchStart(p, ClosePanel) then touch = false end   -- the display did not start: use the window
        opening = nil
        if openId ~= id or not Printers[id] then return TouchStop() end     -- gone while the display was starting
        deliver(openMessage(p))
        if not touch then SetNuiFocus(true, true) end
        while openId == id do
            Wait(500)
            local q = Printers[id]
            if not q or #(GetEntityCoords(cache.ped) - q.coords) > Config.UseDistance + 1.5 or IsEntityDead(cache.ped) then
                ClosePanel()
            else
                send()
            end
        end
    end)
end

RegisterNUICallback('close', function(_, cb)
    cb({})
    ClosePanel()
end)

local allowed = { print = true, pause = true, resume = true, stop = true, collect = true, filament = true, batteryIn = true,
                  batteryOut = true, batterySwap = true, charger = true, mode = true, rename = true, lock = true, pickup = true }

RegisterNUICallback('act', function(data, cb)
    if not openId or type(data) ~= 'table' or not allowed[data.action] then return cb({ ok = false }) end
    local ok, msg = Act(openId, data.action, data.arg)
    cb({ ok = ok and true or false, msg = msg })
    -- things you watch happen on the prop itself: step back from the screen
    if ok and (data.action == 'pickup' or data.action == 'batteryIn' or data.action == 'batteryOut' or data.action == 'collect') then
        Notify(msg, 'success')
        ClosePanel()
    else
        reload()
    end
end)

AddEventHandler('gen_printer3d:changed', function(id)
    if id == openId then send() end
end)

AddEventHandler('gen_printer3d:gone', function(id)
    if id == openId then ClosePanel() end
end)

AddEventHandler('onResourceStop', function(name)
    if name == GetCurrentResourceName() and openId and not touch then SetNuiFocus(false, false) end
end)
