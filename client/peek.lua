-- gen_printer3d: "Check print" (target). A small card at the side of the screen shows what the printer is doing, live:
-- design, item picture, progress, time left, filament, battery. No cursor; it closes when you walk away or after a while.

local peeking, token = nil, 0
local SHOW_FOR = 15000                    -- ms
local RANGE = 4.5                         -- metres

local function data(p)
    local s = ScreenState(p)
    local t = Config.Types[p.type] or Config.Types[Config.DefaultType]
    local j = s.job
    return {
        name = s.name, typeLabel = p.typeLabel or t.label, status = s.status, reason = s.reason,
        job = j and { label = j.label, item = j.item, qty = j.qty, percent = j.percent, left = j.left } or nil,
        output = s.output and { label = s.output.label, item = s.output.item, count = s.output.count } or nil,
        filament = math.floor((s.filament or 0) + 0.5), battery = s.battery, powered = s.powered, modeLabel = s.modeLabel,
        block = s.block, images = Config.ItemImages, illegal = (t.alert or t.seize or t.noUse) and true or false,
    }
end

function ClosePeek()
    if not peeking then return end
    peeking = nil
    token = token + 1
    SendNUIMessage({ type = 'peekClose' })
end

function PeekPrinter(id)
    if peeking == id then return ClosePeek() end           -- the same option again: close
    ClosePeek()
    local p = Printers[id]
    if not p then return end
    peeking = id
    token = token + 1
    local mine, stop = token, GetGameTimer() + SHOW_FOR
    CreateThread(function()
        while token == mine do
            p = Printers[id]
            if not p or GetGameTimer() > stop or #(GetEntityCoords(cache.ped) - p.coords) > RANGE or IsEntityDead(cache.ped) then break end
            SendNUIMessage({ type = 'peek', data = data(p) })
            Wait(250)
        end
        if token == mine then ClosePeek() end
    end)
end

AddEventHandler('gen_printer3d:gone', function(id) if id == peeking then ClosePeek() end end)
