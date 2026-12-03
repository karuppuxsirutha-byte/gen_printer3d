-- gen_printer3d admin menu (/printeradmin, Config.AdminCommand): place permanent printers of every type and manage
-- every printer on the server. The server checks Config.AdminAce for every action.

local list = {}                           -- last list from the server
local STATUS = { idle = 'Idle', printing = 'Printing', paused = 'Paused', done = 'Finished' }

local function typeOptions()
    local opts = {}
    for _, key in ipairs(Config.TypeOrder) do
        local t = Config.Types[key]
        if t then opts[#opts + 1] = { value = key, label = t.label } end
    end
    return opts
end

local function fetch()
    list = lib.callback.await('gen_printer3d:adminList', false) or {}
    return list
end

local function find(id)
    for _, p in ipairs(list) do if p.id == id then return p end end
end

local openMain, openPrinter

local function run(id, op, arg)
    local ok, msg = lib.callback.await('gen_printer3d:adminDo', false, id, op, arg)
    Notify(msg, ok and 'success' or 'error')
    return ok
end

local function front(p, dist)              -- a point in front of the printer (its front is -Y)
    local h = math.rad(p.heading or 0.0)
    return vec3(p.coords.x + math.sin(h) * dist, p.coords.y - math.cos(h) * dist, p.coords.z)
end

-- place -----------------------------------------------------------------------------------------------------

local function place()
    local r = lib.inputDialog('Place a printer', {
        { type = 'select', label = 'Type', options = typeOptions(), default = Config.DefaultType, required = true },
        { type = 'input', label = 'Name', placeholder = 'empty = the name of the type', max = 24 },
        { type = 'checkbox', label = 'Permanent (nobody owns it, players cannot pick it up)', checked = true },
        { type = 'checkbox', label = 'Mains power (needs no battery)', checked = true },
        { type = 'checkbox', label = 'Locked (only admins can use it)', checked = false },
    })
    if not r then return openMain() end
    local opts = { type = r[1], name = r[2] ~= '' and r[2] or nil, permanent = r[3] == true, powered = r[4] == true, locked = r[5] == true }
    CreateThread(function() PlacePrinter(nil, true, opts.type, opts) end)
end

-- one printer -------------------------------------------------------------------------------------------------

local function teleport(p)
    local pos = front(p, 1.1)
    local ped = cache.ped
    DoScreenFadeOut(250)
    Wait(260)
    RequestCollisionAtCoord(pos.x, pos.y, pos.z)
    SetEntityCoords(ped, pos.x, pos.y, pos.z, false, false, false, false)
    SetEntityHeading(ped, ((p.heading or 0.0) + 180.0) % 360.0)        -- facing the printer
    local t = GetGameTimer() + 3000
    while not HasCollisionLoadedAroundEntity(ped) and GetGameTimer() < t do Wait(50) end
    DoScreenFadeIn(250)
end

local function move(p)
    local t = Config.Types[p.type] or Config.Types[Config.DefaultType]
    CreateThread(function()
        PlaceGhost(t.model or Config.Model, function(pos, heading)
            local ok, msg = lib.callback.await('gen_printer3d:adminDo', false, p.id, 'move', { pos = pos, heading = heading })
            return ok, msg
        end)
    end)
end

local function changeType(p)
    local opts = {}
    for _, key in ipairs(Config.TypeOrder) do
        local t = Config.Types[key]
        if t then
            opts[#opts + 1] = { title = t.label, icon = key == p.type and 'check' or 'print', disabled = key == p.type,
                description = t.recipes and ('%d designs'):format(#t.recipes) or 'every design',
                onSelect = function()
                    run(p.id, 'type', key)
                    fetch()
                    openPrinter(p.id)
                end }
        end
    end
    lib.registerContext({ id = 'gen_printer3d_admin_type', title = 'Printer type', menu = 'gen_printer3d_admin_printer', options = opts })
    lib.showContext('gen_printer3d_admin_type')
end

function openPrinter(id)
    local p = find(id)
    if not p then return openMain() end
    local function again(op, arg)
        return function()
            run(p.id, op, arg)
            fetch()
            openPrinter(p.id)
        end
    end
    local owner = p.permanent and 'Permanent (no owner)' or p.owner and ('Owner: %s'):format(p.owner) or 'No owner'
    lib.registerContext({
        id = 'gen_printer3d_admin_printer',
        title = ('%s (%s)'):format(p.name, p.typeLabel),
        menu = 'gen_printer3d_admin_list',
        options = {
            { title = ('%s, %d m away'):format(STATUS[p.status] or p.status, p.distance), icon = 'circle-info', readOnly = true,
              description = ('%s  |  battery %s  |  filament %d g'):format(owner, p.powered and 'mains' or p.battery and (p.battery .. '%') or 'none', p.filament) },
            { title = 'Teleport to it', icon = 'location-arrow', onSelect = function() CreateThread(function() teleport(p) end) end },
            { title = 'Set waypoint', icon = 'map-pin', onSelect = function() SetNewWaypoint(p.coords.x, p.coords.y) Notify('Waypoint set.', 'success') end },
            { title = 'Move it (place again)', icon = 'up-down-left-right', description = 'Stand where it should go.', onSelect = function() move(p) end },
            { title = 'Refill battery and filament', icon = 'battery-full', onSelect = again('refill') },
            { title = 'Change type', icon = 'shuffle', description = p.typeLabel, arrow = true, onSelect = function() changeType(p) end },
            { title = p.permanent and 'Permanent: on' or 'Permanent: off', icon = p.permanent and 'toggle-on' or 'toggle-off',
              description = 'Permanent printers have no owner and cannot be picked up.', onSelect = again('permanent', not p.permanent) },
            { title = p.powered and 'Mains power: on' or 'Mains power: off', icon = p.powered and 'plug' or 'car-battery',
              description = 'On mains power it needs no battery.', onSelect = again('powered', not p.powered) },
            { title = p.locked and 'Locked: on' or 'Locked: off', icon = p.locked and 'lock' or 'lock-open',
              description = 'Locked: only the owner and admins can use it.', onSelect = again('lock', not p.locked) },
            { title = 'Rename', icon = 'pen', onSelect = function()
                local r = lib.inputDialog('Rename printer', { { type = 'input', label = 'Name', default = p.name, required = true, min = 1, max = 24 } })
                if r then run(p.id, 'rename', r[1]) fetch() end
                openPrinter(p.id)
            end },
            { title = 'Delete', icon = 'trash', iconColor = '#e5484d', onSelect = function()
                local yes = lib.alertDialog({ header = 'Delete printer', content = ('Delete **%s**? Its print and filament are lost.'):format(p.name),
                                              centered = true, cancel = true })
                if yes == 'confirm' and run(p.id, 'delete') then
                    fetch()
                    return openMain()
                end
                openPrinter(p.id)
            end },
        },
    })
    lib.showContext('gen_printer3d_admin_printer')
end

-- lists ---------------------------------------------------------------------------------------------------------

local function openList()
    local opts = {}
    for _, p in ipairs(list) do
        opts[#opts + 1] = {
            title = ('%s  (%s)'):format(p.name, p.typeLabel),
            description = ('%d m  |  %s%s%s'):format(p.distance, STATUS[p.status] or p.status, p.permanent and '  |  permanent' or '',
                                                     p.powered and '  |  mains power' or ''),
            icon = p.permanent and 'thumbtack' or 'print', arrow = true,
            onSelect = function() openPrinter(p.id) end,
        }
    end
    if #opts == 0 then opts[1] = { title = 'No printers yet', icon = 'circle-info', readOnly = true } end
    lib.registerContext({ id = 'gen_printer3d_admin_list', title = ('All printers (%d)'):format(#list), menu = 'gen_printer3d_admin', options = opts })
    lib.showContext('gen_printer3d_admin_list')
end

function openMain()
    local n = #list
    local nearest = list[1]
    lib.registerContext({
        id = 'gen_printer3d_admin',
        title = '3D Printers',
        options = {
            { title = 'Place a printer', icon = 'plus', description = 'Any type, permanent, mains power, locked.', onSelect = place },
            { title = ('All printers (%d)'):format(n), icon = 'list', arrow = true, onSelect = function() fetch() openList() end },
            { title = 'Nearest printer', icon = 'crosshairs', arrow = true, disabled = nearest == nil,
              description = nearest and ('%s, %d m'):format(nearest.name, nearest.distance) or 'none',
              onSelect = function() openPrinter(nearest.id) end },
        },
    })
    lib.showContext('gen_printer3d_admin')
end

RegisterNetEvent('gen_printer3d:adminMenu', function()
    CreateThread(function()
        if not fetch() then return end
        openMain()
    end)
end)
