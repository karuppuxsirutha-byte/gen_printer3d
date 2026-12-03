-- gen_printer3d: using the touchscreen on the prop itself. The camera moves in front of the screen, the game cursor is
-- projected onto it and sent to the browser texture as mouse input.

-- touchscreen in the prop's space (must match build.py: TF, display 0.1232 x 0.0770 m, tilted 11 degrees)
local TILT = math.rad(11.0)
local N = vec3(0.0, -math.cos(TILT), math.sin(TILT))            -- out of the screen
local U = vec3(0.0, math.sin(TILT), math.cos(TILT))             -- up on the screen
local CENTRE = vec3(0.148, -0.2545, 0.112) + U * 0.001 + N * 0.0036
local HW, HH = 0.1232 / 2, 0.0770 / 2
local PX_W, PX_H = 1024, 640
local DIST = 0.42                         -- camera distance, metres (Config.TouchZoom sets how big the screen looks)

local cam, active

local function world(obj, v) return GetOffsetFromEntityInWorldCoords(obj, v.x, v.y, v.z) end

function TouchActive() return active ~= nil end

function TouchStop()
    if not active then return end
    active = nil
    RenderScriptCams(false, true, 400, true, false)
    if cam then
        DestroyCam(cam, false)
        cam = nil
    end
    ScreenSend({ type = 'close' })
    ScreenUse(nil)
end

--- Field of view that frames the whole screen on any monitor shape.
local function fovFor()
    local aspect = GetAspectRatio(false)
    local zoom = math.max(0.2, math.min(0.95, Config.TouchZoom or 0.55))
    local h = math.max(2 * HH / zoom, 2 * HW / 0.95 / aspect)
    return math.deg(2 * math.atan(h / 2 / DIST))
end

--- Camera straight in front of the screen, level with it.
local function makeCam(obj)
    local c, eye = world(obj, CENTRE), world(obj, CENTRE + N * DIST)
    local d = (c - eye) / #(c - eye)
    local pitch, yaw = math.deg(math.asin(d.z)), math.deg(math.atan(-d.x, d.y))
    local k = CreateCamWithParams('DEFAULT_SCRIPTED_CAMERA', eye.x, eye.y, eye.z, pitch, 0.0, yaw, fovFor(), false, 2)
    SetCamNearClip(k, 0.02)
    SetCamUseShallowDofMode(k, false)                          -- no blur
    SetCamDofStrength(k, 0.0)
    SetCamNearDof(k, 0.0)
    SetCamFarDof(k, 1000.0)
    SetCamMotionBlurStrength(k, 0.0)
    return k
end

--- Move in and hand the cursor to the screen of printer p (call from a thread). `onExit` = the player backed out.
function TouchStart(p, onExit)
    if active or not p.obj or not DoesEntityExist(p.obj) then return false end
    local obj = p.obj
    active = p.id
    ClearPedTasks(cache.ped)
    cam = makeCam(obj)
    SetCamActive(cam, true)
    RenderScriptCams(true, true, 500, true, false)
    SetCursorLocation(0.5, 0.5)
    if not ScreenUse(p.id) or not DoesEntityExist(obj) or active ~= p.id then
        print('[gen_printer3d] the display did not start, using the window instead')
        TouchStop()
        return false
    end

    CreateThread(function()
        local from, pressed = GetGameTimer(), false
        local tl, br = world(obj, CENTRE - vec3(HW, 0.0, 0.0) + U * HH), world(obj, CENTRE + vec3(HW, 0.0, 0.0) - U * HH)
        while active == p.id do
            Wait(0)
            DisableAllControlActions(0)
            EnableControlAction(0, 249, true)                                    -- push to talk
            HideHudAndRadarThisFrame()
            if cam then
                SetCamFov(cam, fovFor())
                if not IsCamRendering(cam) and GetGameTimer() - from > 700 then   -- another script took the camera away: take it back
                    SetCamActive(cam, true)
                    RenderScriptCams(true, false, 0, true, false)
                end
            end
            SetEntityLocallyInvisible(cache.ped)                                 -- you would stand in the picture
            if not DoesEntityExist(obj) then onExit() break end
            if GetGameTimer() - from > 450 then
                SetMouseCursorActiveThisFrame()
                local ok1, x0, y0 = GetScreenCoordFromWorldCoord(tl.x, tl.y, tl.z)
                local ok2, x1, y1 = GetScreenCoordFromWorldCoord(br.x, br.y, br.z)
                local cx, cy = GetDisabledControlNormal(0, 239), GetDisabledControlNormal(0, 240)
                local inside = false
                if ok1 and ok2 and x1 > x0 and y1 > y0 then                     -- the camera looks straight at it: a plain rectangle
                    local u, v = (cx - x0) / (x1 - x0), (cy - y0) / (y1 - y0)
                    inside = u >= 0.0 and u <= 1.0 and v >= 0.0 and v <= 1.0
                    if inside then ScreenMouse(u * (PX_W - 1), v * (PX_H - 1)) end
                end
                SetMouseCursorSprite(inside and 5 or 1)
                if inside and IsDisabledControlJustPressed(0, 24) then
                    pressed = true
                    ScreenMouseDown()
                end
                if pressed and IsDisabledControlJustReleased(0, 24) then
                    pressed = false
                    ScreenMouseUp()
                end
                if inside and IsDisabledControlJustPressed(0, 241) then ScreenWheel(120) end
                if inside and IsDisabledControlJustPressed(0, 242) then ScreenWheel(-120) end
            end
            -- ESC / Backspace / right mouse button
            if IsDisabledControlJustPressed(0, 200) or IsDisabledControlJustPressed(0, 177) or IsDisabledControlJustPressed(0, 25) then
                onExit()
            end
        end
        local t = GetGameTimer() + 300                                           -- the same key press must not open the pause menu
        while GetGameTimer() < t do
            DisableControlAction(0, 200, true)
            DisableControlAction(0, 24, true)
            DisableControlAction(0, 25, true)
            Wait(0)
        end
    end)
    return true
end

AddEventHandler('onResourceStop', function(name)
    if name ~= GetCurrentResourceName() or not active then return end
    RenderScriptCams(false, false, 0, true, false)
    if cam then DestroyCam(cam, false) end
end)
