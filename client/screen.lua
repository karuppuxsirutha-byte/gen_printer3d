-- gen_printer3d: the prop's own screens and LEDs. All screens share the texture kar_printer3d/bp3d_screens_d; while a
-- printer is close it is replaced with a browser texture (html/screen.html): battery display, LEDs and the live touchscreen
-- of the nearest printer (or of the one being used, see client/touch.lua).

local RES = GetCurrentResourceName()
local TXDS, TEX = { 'kar_printer3d', 'kar_printer3d_dark' }, 'bp3d_screens_d'   -- every printer model's texture dictionary
local W, H = 1024, 2048                   -- atlas layout, see html/screen.html
local SESSION = tostring(GetGameTimer() % 1000000)
local IDLE_CLOSE = 20000

local dui, txdHandle, gen, ready, shownId, lastMsg, idleSince, forced = nil, nil, 0, false, nil, nil, nil, nil
local txdName = 'gen_printer3d_rt' .. SESSION

local function close()
    if not dui then return end
    for _, txd in ipairs(TXDS) do RemoveReplaceTexture(txd, TEX) end
    DestroyDui(dui)
    gen = gen + 1
    dui, ready, shownId, lastMsg, idleSince = nil, false, nil, nil, nil
end

local function open()
    if dui then return end
    gen = gen + 1
    local mine = gen
    txdHandle = txdHandle or CreateRuntimeTxd(txdName)
    dui = CreateDui(('nui://%s/html/screen.html?res=%s'):format(RES, RES), W, H)
    local tex = 'screen' .. mine
    CreateRuntimeTextureFromDuiHandle(txdHandle, tex, GetDuiHandle(dui))
    ready = false
    CreateThread(function()
        for _, txd in ipairs(TXDS) do RequestStreamedTextureDict(txd, false) end
        local function loaded()
            for _, txd in ipairs(TXDS) do if not HasStreamedTextureDictLoaded(txd) then return false end end
            return true
        end
        local t = GetGameTimer() + 8000
        while gen == mine and GetGameTimer() < t and not (loaded() and IsDuiAvailable(dui)) do Wait(50) end
        Wait(700)                          -- the page paints itself before the texture is swapped (no black flash)
        if gen ~= mine or not dui then return end
        ready = true
        Wait(250)
        if gen ~= mine or not dui then return end
        for _, txd in ipairs(TXDS) do
            RemoveReplaceTexture(txd, TEX)
            AddReplaceTexture(txd, TEX, txdName, tex)
        end
    end)
end

local function sendState(p)
    local msg = json.encode({ type = 'state', state = ScreenState(p) })
    if msg ~= lastMsg or shownId ~= p.id then
        shownId, lastMsg = p.id, msg
        SendDuiMessage(dui, msg)
    end
end

--- Show this printer on the screens and wait until the display is ready (call from a thread). nil = follow the nearest again.
function ScreenUse(id)
    forced = id
    if not id then return true end
    open()
    local t = GetGameTimer() + 9000
    while not ready and GetGameTimer() < t do Wait(50) end
    if not ready or not Printers[id] then return false end
    sendState(Printers[id])
    return true
end

--- Send a message to the touchscreen page.
function ScreenSend(msg)
    if dui and ready then SendDuiMessage(dui, json.encode(msg)) end
end

function ScreenMouse(x, y) if dui then SendDuiMouseMove(dui, math.floor(x), math.floor(y)) end end
function ScreenMouseDown() if dui then SendDuiMouseDown(dui, 'left') end end
function ScreenMouseUp() if dui then SendDuiMouseUp(dui, 'left') end end
function ScreenWheel(dy) if dui then SendDuiMouseWheel(dui, dy, 0) end end

CreateThread(function()
    while true do
        local best, bestD
        if forced then
            best = Printers[forced]
        else                                                        -- the nearest printer's live status
            local pos = GetEntityCoords(cache.ped)
            for _, p in pairs(Printers) do
                if p.obj then
                    local d = #(pos - p.coords)
                    if d <= Config.ScreenDistance and (not bestD or d < bestD) then best, bestD = p, d end
                end
            end
        end
        if best then
            idleSince = nil
            open()
            if ready then sendState(best) end
        elseif dui then
            idleSince = idleSince or GetGameTimer()
            if GetGameTimer() - idleSince > IDLE_CLOSE then close() end
        end
        Wait(best and 500 or 1000)
    end
end)

-- printing sound: the NUI page plays it, this only sends the volume by distance
CreateThread(function()
    if not Config.Sound then return end
    local last = 0.0
    while true do
        local vol = 0.0
        local pos = GetEntityCoords(cache.ped)
        for _, p in pairs(Printers) do
            if p.obj and p.status == 'printing' then
                local d = #(pos - p.coords)
                if d < Config.SoundDistance then
                    vol = math.max(vol, (1.0 - d / Config.SoundDistance) ^ 2 * Config.SoundVolume)
                end
            end
        end
        if IsPauseMenuActive() then vol = 0.0 end
        if math.abs(vol - last) > 0.004 or (vol == 0.0 and last ~= 0.0) then
            last = vol
            SendNUIMessage({ type = 'sound', volume = vol })
        end
        Wait(400)
    end
end)

AddEventHandler('onResourceStop', function(name)
    if name == RES then close() end
end)
