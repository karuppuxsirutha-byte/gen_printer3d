-- gen_printer3d: "Check print" (target). The camera moves to the printer and looks into the chamber, so you watch the real
-- print grow on the bed. Mouse = look around the printer, scroll = closer / further, Backspace / Esc / right click = back.
-- No window: only the game's own key hints.

local active, token = nil, 0
local CENTRE = vec3(0.0, -0.015, 0.40)    -- printer space: middle of the chamber, just above the bed (front = -Y)
local YAW0, PITCH0, DIST0 = 22.0, 14.0, 0.95
local YAW_MAX = 110.0                     -- front and both glass sides; the back is solid
local PITCH_MIN, PITCH_MAX = -8.0, 55.0
local DIST_MIN, DIST_MAX = 0.55, 1.6
local RANGE = 6.0                         -- the player must stay this close
local BOX_MIN, BOX_MAX = vec3(-0.42, -0.33, -0.05), vec3(0.42, 0.32, 0.80)   -- printer body + margin: the eye stays outside

--- How far along the ray from CENTRE (direction d) the ray leaves the box.
local function exitDist(d)
    local t = math.huge
    for _, a in ipairs({ 'x', 'y', 'z' }) do
        local v = d[a]
        if v > 1e-4 then t = math.min(t, (BOX_MAX[a] - CENTRE[a]) / v)
        elseif v < -1e-4 then t = math.min(t, (BOX_MIN[a] - CENTRE[a]) / v) end
    end
    return t
end

local function buttons()
    local sf = RequestScaleformMovie('INSTRUCTIONAL_BUTTONS')
    local t = GetGameTimer() + 2000
    while not HasScaleformMovieLoaded(sf) and GetGameTimer() < t do Wait(0) end
    if not HasScaleformMovieLoaded(sf) then return nil end
    local function call(name, ...)
        BeginScaleformMovieMethod(sf, name)
        for _, a in ipairs({ ... }) do
            if type(a) == 'number' then ScaleformMovieMethodAddParamInt(a)
            elseif type(a) == 'string' and a:sub(1, 2) == 't_' then ScaleformMovieMethodAddParamPlayerNameString(a)
            else ScaleformMovieMethodAddParamTextureNameString(a) end
        end
        EndScaleformMovieMethod()
    end
    local function key(slot, control, label)
        BeginScaleformMovieMethod(sf, 'SET_DATA_SLOT')
        ScaleformMovieMethodAddParamInt(slot)
        ScaleformMovieMethodAddParamPlayerNameString(GetControlInstructionalButton(2, control, true))
        BeginTextCommandScaleformString('STRING')
        AddTextComponentSubstringKeyboardDisplay(label)
        EndTextCommandScaleformString()
        EndScaleformMovieMethod()
    end
    call('CLEAR_ALL')
    key(0, 177, 'Back')
    key(1, 241, 'Zoom')
    key(2, 1, 'Look around')
    call('DRAW_INSTRUCTIONAL_BUTTONS')
    return sf
end

function ClosePeek()
    if not active then return end
    active = nil
    token = token + 1                      -- the camera thread sees it and cleans up
end

function PeekPrinter(id)
    if active then return ClosePeek() end
    local p = Printers[id]
    if not p or not p.obj or not DoesEntityExist(p.obj) then return end
    active = id
    token = token + 1
    local mine = token
    CreateThread(function()
        local obj = p.obj
        local yaw, pitch, dist = YAW0, PITCH0, DIST0
        local function place(cam)
            local cy, sy = math.cos(math.rad(yaw)), math.sin(math.rad(yaw))
            local cp, sp = math.cos(math.rad(pitch)), math.sin(math.rad(pitch))
            local d = vec3(sy * cp, -cy * cp, sp)
            local r = math.max(dist, exitDist(d) + 0.04)             -- never inside the printer
            local eye = GetOffsetFromEntityInWorldCoords(obj, CENTRE.x + d.x * r, CENTRE.y + d.y * r, CENTRE.z + d.z * r)
            local at = GetOffsetFromEntityInWorldCoords(obj, CENTRE.x, CENTRE.y, CENTRE.z)
            SetCamCoord(cam, eye.x, eye.y, eye.z)
            PointCamAtCoord(cam, at.x, at.y, at.z)
        end
        local cam = CreateCam('DEFAULT_SCRIPTED_CAMERA', false)
        SetCamFov(cam, 42.0)
        SetCamNearClip(cam, 0.02)
        SetCamUseShallowDofMode(cam, false)
        SetCamMotionBlurStrength(cam, 0.0)
        place(cam)
        SetCamActive(cam, true)
        RenderScriptCams(true, true, 700, true, false)
        local sf = buttons()
        local from = GetGameTimer()

        while token == mine do
            p = Printers[id]
            if not p or p.obj ~= obj or not DoesEntityExist(obj) or IsEntityDead(cache.ped)
                or #(GetEntityCoords(cache.ped) - p.coords) > RANGE then break end
            DisableAllControlActions(0)
            EnableControlAction(0, 249, true)                       -- push to talk
            EnableControlAction(0, 245, true)                       -- chat
            yaw = math.max(-YAW_MAX, math.min(YAW_MAX, yaw + GetDisabledControlNormal(0, 1) * 6.0))
            pitch = math.max(PITCH_MIN, math.min(PITCH_MAX, pitch + GetDisabledControlNormal(0, 2) * 4.0))
            if IsDisabledControlJustPressed(0, 241) then dist = math.max(DIST_MIN, dist - 0.1) end
            if IsDisabledControlJustPressed(0, 242) then dist = math.min(DIST_MAX, dist + 0.1) end
            place(cam)
            if not IsCamRendering(cam) and GetGameTimer() - from > 900 then   -- another script took the camera: take it back
                SetCamActive(cam, true)
                RenderScriptCams(true, false, 0, true, false)
            end
            if sf then DrawScaleformMovieFullscreen(sf, 255, 255, 255, 255, 0) end
            if GetGameTimer() - from > 300 and (IsDisabledControlJustPressed(0, 177) or IsDisabledControlJustPressed(0, 200)
                or IsDisabledControlJustPressed(0, 25) or IsDisabledControlJustPressed(0, 194)) then break end
            Wait(0)
        end

        if token == mine then active = nil end
        RenderScriptCams(false, true, 600, true, false)
        DestroyCam(cam, false)
        if sf then SetScaleformMovieAsNoLongerNeeded(sf) end
        local t = GetGameTimer() + 400                              -- Esc must not open the pause menu on the way out
        while GetGameTimer() < t do DisableControlAction(0, 200, true) Wait(0) end
    end)
end

AddEventHandler('gen_printer3d:gone', function(id) if id == active then ClosePeek() end end)

AddEventHandler('onResourceStop', function(name)
    if name == GetCurrentResourceName() and active then RenderScriptCams(false, false, 0, true, false) end
end)
