-- gen_printer3d server: owns every printer (state, jobs, battery, materials), validates every action and saves.

local RES = GetCurrentResourceName()
local Printers = {}                       -- id -> printer
local Recipes, RecipeOrder = {}, {}
local loaded = false

-- helpers ---------------------------------------------------------------------------------------------

local function identifier(src)
    return GetPlayerIdentifierByType(src, 'license2')
        or GetPlayerIdentifierByType(src, 'license')
        or ('src:' .. src)
end

local function notify(src, msg, kind)
    TriggerClientEvent('ox_lib:notify', src, { title = '3D Printer', description = msg, type = kind or 'error' })
end

local function notifyOwner(p, msg, kind)
    if not Config.NotifyOwner or not p.owner then return end
    for _, id in ipairs(GetPlayers()) do
        if identifier(id) == p.owner then notify(tonumber(id), msg, kind or 'inform') end
    end
end

local function isAdmin(src) return IsPlayerAceAllowed(src, Config.AdminAce) end

local function finite(n) return type(n) == 'number' and n == n and n ~= math.huge and n ~= -math.huge end
local function clamp(v, lo, hi) return v < lo and lo or v > hi and hi or v end
local function round(v, d) local m = 10 ^ (d or 0) return math.floor(v * m + 0.5) / m end
local function coordsOf(p) return vec3(p.x, p.y, p.z) end

local cooldown = {}
local function tooSoon(src, action, ms)
    local now, c = GetGameTimer(), cooldown[src]
    if not c then c = {} cooldown[src] = c end
    if c[action] and now - c[action] < ms then return true end
    c[action] = now
    return false
end
AddEventHandler('playerDropped', function() cooldown[source] = nil end)

local function jobOf(src)
    local ok, name, grade = pcall(function()
        if GetResourceState('qbx_core') == 'started' then
            local j = exports.qbx_core:GetPlayer(src).PlayerData.job
            return j.name, j.grade.level
        elseif GetResourceState('qb-core') == 'started' then
            local j = exports['qb-core']:GetCoreObject().Functions.GetPlayer(src).PlayerData.job
            return j.name, j.grade.level
        elseif GetResourceState('es_extended') == 'started' then
            local j = exports.es_extended:getSharedObject().GetPlayerFromId(src).job
            return j.name, j.grade
        end
    end)
    if ok then return name, tonumber(grade) or 0 end
end

local function itemLabel(item)
    if KarInv.name() == 'ox_inventory' then
        local ok, r = pcall(function() return exports.ox_inventory:Items(item) end)
        if ok and type(r) == 'table' and r.label then return r.label end
    end
    return item
end

local function recipeAllowed(src, r)
    if not r.jobs then return true end
    local name, grade = jobOf(src)
    local min = name and r.jobs[name]
    return min ~= nil and grade >= min
end

--- Is the player's job in `list` (job name -> lowest grade)?
local function jobIn(src, list)
    if type(list) ~= 'table' then return false end
    local name, grade = jobOf(src)
    local min = name and list[name]
    return min ~= nil and grade >= min
end

local function typeOf(p) return Config.Types[p.type] or Config.Types[Config.DefaultType] end

--- May printers of this type print the recipe?
local function typeAllows(p, rid)
    local list = typeOf(p).recipes
    if not list then return true end
    for _, id in ipairs(list) do if id == rid then return true end end
    return false
end

local function historyOf(p)
    local now, list = os.time(), {}
    for i, h in ipairs(p.history) do
        list[i] = { label = h.label, count = h.count, stopped = h.stopped, ago = math.floor((now - h.at) / 60) }
    end
    return list
end

-- state sent to clients --------------------------------------------------------------------------------

local function public(p)
    local j = p.job
    return {
        id = p.id, coords = coordsOf(p), heading = p.h, tilt = p.tilt, name = p.name, locked = p.locked, mode = p.mode,
        type = p.type, typeLabel = typeOf(p).label, model = typeOf(p).model or Config.Model,
        permanent = p.permanent or nil, powered = p.powered or nil,
        seize = typeOf(p).seize and true or nil,
        battery = p.battery and round(p.battery, 1), charging = p.charging, filament = MaterialRounded(p.filament),
        status = p.status, reason = p.reason,
        job = j and { recipe = j.recipe, label = j.label, item = j.item, qty = j.qty, material = MaterialKey(j.material), progress = round(j.progress, 2), total = j.total,
                      left = math.ceil((j.total - j.progress) / Config.Modes[p.mode].speed) } or nil,
        output = p.output and { recipe = p.output.recipe, item = p.output.item, label = p.output.label, count = p.output.count,
                            pieces = p.output.pieces or 1 } or nil,
        history = historyOf(p),
    }
end

local function push(p)                    -- something changed: everyone
    p.dirty = true
    TriggerClientEvent('gen_printer3d:state', -1, public(p))
end

local function pushNear(p)                -- progress only: players close by
    local c, pub = coordsOf(p), nil
    for _, id in ipairs(GetPlayers()) do
        local ped = GetPlayerPed(id)
        if ped ~= 0 and #(GetEntityCoords(ped) - c) <= Config.SyncDistance then
            pub = pub or public(p)
            TriggerClientEvent('gen_printer3d:state', id, pub)
        end
    end
end

-- access -------------------------------------------------------------------------------------------------

local function near(src, p, extra)
    local ped = GetPlayerPed(src)
    return ped ~= 0 and #(GetEntityCoords(ped) - coordsOf(p)) <= Config.UseDistance + (extra or 2.0)
end

local function canManage(src, p) return isAdmin(src) or p.owner == identifier(src) end
local function canUse(src, p) return not p.locked or canManage(src, p) end

-- persistence --------------------------------------------------------------------------------------------

--- Tilt from the client (ground fit): { x = pitch, y = roll } in degrees, small, or nil.
local function tiltOf(t)
    if type(t) ~= 'table' and type(t) ~= 'vector2' then return nil end
    local x, y = tonumber(t.x), tonumber(t.y)
    if not x or not y or x ~= x or y ~= y or math.abs(x) > 15 or math.abs(y) > 15 then return nil end
    if math.abs(x) < 0.05 and math.abs(y) < 0.05 then return nil end
    return { x = x + 0.0, y = y + 0.0 }
end

local function dataOf(p)
    return json.encode({ type = p.type, permanent = p.permanent, powered = p.powered, tilt = p.tilt,
                         name = p.name, locked = p.locked, mode = p.mode, battery = p.battery or false, charging = p.charging,
                         filament = p.filament, status = p.status, reason = p.reason, job = p.job, output = p.output, history = p.history })
end

local function save(p, wait)
    p.dirty = false
    local fn = wait and MySQL.update.await or MySQL.update
    fn('UPDATE kar_printers SET data = ? WHERE id = ?', { dataOf(p), p.id })
end

local function apply(p, d)
    p.type = Config.Types[d.type] and d.type or Config.DefaultType
    p.permanent = d.permanent == true                     -- placed by an admin: nobody owns it, it cannot be picked up
    p.powered = d.powered == true                         -- mains power: runs without a battery (one can still be put in)
    p.name = type(d.name) == 'string' and d.name or Config.Types[p.type].label
    p.locked = d.locked == true
    p.tilt = tiltOf(d.tilt)
    p.mode = Config.Modes[d.mode] and d.mode or Config.DefaultMode
    p.battery = tonumber(d.battery) and clamp(tonumber(d.battery), 0.0, 100.0) or nil
    p.charging = Config.Charger and d.charging == true or false
    p.filament = MaterialTable(d.filament)                -- material -> grams (Config.Materials)
    p.status = d.status or 'idle'
    p.reason = d.reason
    p.job = type(d.job) == 'table' and d.job or nil
    p.output = type(d.output) == 'table' and d.output or nil
    p.history = {}
    for _, h in ipairs(type(d.history) == 'table' and d.history or {}) do
        if type(h) == 'table' and h.label and tonumber(h.at) and #p.history < 6 then p.history[#p.history + 1] = h end
    end
    -- never start from an impossible combination
    if (p.status == 'printing' or p.status == 'paused') and not p.job then p.status = 'idle' end
    if p.status ~= 'printing' and p.status ~= 'paused' then p.job = nil end
    if p.status == 'done' and not p.output then p.status = 'idle' end
    return p
end

local function newId()
    local id
    repeat id = ('p%x%04x'):format(os.time(), math.random(0, 0xffff)) until not Printers[id]
    return id
end

-- recipes: hide the ones whose item does not exist (ox_inventory can tell us) --------------------------------

local function loadRecipes()
    local ox = KarInv.name() == 'ox_inventory'
    local function known(item)
        if not ox then return true end
        local ok, r = pcall(function() return exports.ox_inventory:Items(item) end)
        return not ok or r ~= nil
    end
    local list, order = {}, {}
    for _, r in ipairs(Config.Recipes) do
        local missing = not known(r.item) and r.item or nil
        for item in pairs(r.needs or {}) do if not known(item) then missing = item end end
        local mat = Config.Materials[MaterialKey(r.material)].item
        if not known(mat) then missing = mat end
        if missing then
            print(('[%s] recipe "%s" hidden: item "%s" is not registered'):format(RES, r.id, missing))
        elseif list[r.id] then
            print(('[%s] recipe id "%s" is used twice'):format(RES, r.id))
        else
            list[r.id] = r
            order[#order + 1] = r.id
        end
    end
    Recipes, RecipeOrder = list, order
end

CreateThread(function()
    MySQL.query.await([[
        CREATE TABLE IF NOT EXISTS `kar_printers` (
            `id` VARCHAR(32) NOT NULL,
            `x` DOUBLE NOT NULL, `y` DOUBLE NOT NULL, `z` DOUBLE NOT NULL, `h` DOUBLE NOT NULL,
            `owner` VARCHAR(80) NULL,
            `data` LONGTEXT NULL,
            `updated_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
            PRIMARY KEY (`id`)
        )]])
    local n = 0
    for _, row in ipairs(MySQL.query.await('SELECT * FROM kar_printers') or {}) do
        local ok, d = pcall(json.decode, row.data or '{}')
        Printers[row.id] = apply({ id = row.id, x = row.x, y = row.y, z = row.z, h = row.h, owner = row.owner },
            ok and type(d) == 'table' and d or {})
        n = n + 1
    end
    loadRecipes()
    loaded = true
    print(('[%s] loaded %d printers'):format(RES, n))
    TriggerClientEvent('gen_printer3d:reset', -1)
end)

AddEventHandler('onResourceStart', function(r)
    if r == 'ox_inventory' and loaded then SetTimeout(2000, loadRecipes) end
end)

CreateThread(function()
    while true do
        Wait(Config.SaveInterval * 1000)
        for _, p in pairs(Printers) do if p.dirty then save(p) end end
    end
end)

AddEventHandler('onResourceStop', function(name)
    if name ~= RES then return end
    for _, p in pairs(Printers) do if p.dirty then save(p) end end
end)

AddEventHandler('txAdmin:events:serverShuttingDown', function()
    for _, p in pairs(Printers) do if p.dirty then save(p) end end
end)

-- printing -----------------------------------------------------------------------------------------------

local function pause(p, reason, msg)
    p.status, p.reason = 'paused', reason
    if msg then notifyOwner(p, ('%s: %s'):format(p.name, msg), 'warning') end
    push(p)
end

local function finish(p, units)
    local j = p.job
    p.job, p.reason = nil, nil
    table.insert(p.history, 1, { label = j.label, count = units * j.count, stopped = units < j.qty or nil, at = os.time() })
    p.history[7] = nil
    if units > 0 then
        p.status = 'done'
        p.output = { recipe = j.recipe, item = j.item, label = j.label, count = units * j.count, pieces = units }
    else
        p.status, p.output = 'idle', nil
    end
    push(p)
end

--- One step of `dt` seconds. Exposed for tests.
function PrinterTick(p, dt)
    local before = p.battery
    if p.battery and (p.charging or (p.powered and Config.MainsCharges)) then
        p.battery = math.min(100.0, p.battery + Config.ChargePerMinute / 60.0 * dt)
    end
    if p.status == 'printing' then
        local j, m = p.job, Config.Modes[p.mode]
        if not p.charging and not p.powered then
            p.battery = math.max(0.0, (p.battery or 0.0) - Config.DrainPerMinute * m.drain / 60.0 * dt)
            if p.battery <= 0.0 then return pause(p, 'battery', 'the battery is empty.') end
        end
        local step = math.min(dt * m.speed, j.total - j.progress)
        local grams, key = j.gramsPerSecond * step, MaterialKey(j.material)
        local have = p.filament[key] or 0.0
        if grams > have then
            step = j.gramsPerSecond > 0 and have / j.gramsPerSecond or 0.0
            p.filament[key] = 0.0
            j.progress = j.progress + step
            return pause(p, 'filament', ('out of %s.'):format(Config.Materials[key].label:lower()))
        end
        p.filament[key] = have - grams
        j.progress = j.progress + step
        if j.total - j.progress <= 1e-6 then
            notifyOwner(p, ('%s: %dx %s is ready.'):format(p.name, j.qty * j.count, j.label), 'success')
            return finish(p, j.qty)
        end
        return true
    end
    return p.battery ~= before
end

CreateThread(function()
    local last, n = GetGameTimer(), 0
    while true do
        Wait(1000)
        local now = GetGameTimer()
        local dt = math.min((now - last) / 1000.0, 5.0)
        last, n = now, n + 1
        for _, p in pairs(Printers) do
            if not p.busy and (p.status == 'printing' or p.charging) and PrinterTick(p, dt) then
                p.dirty = true
                if n % Config.SyncEvery == 0 then pushNear(p) end
            end
        end
    end
end)

-- actions ------------------------------------------------------------------------------------------------
-- every handler: (src, printer, argument) -> ok, message

local Actions = {}

function Actions.print(src, p, arg)
    if type(arg) ~= 'table' then return false, 'Invalid job.' end
    local r = Recipes[arg.recipe]
    local qty = math.tointeger(tonumber(arg.qty) or 0)
    if not r or not qty or qty < 1 or qty > Config.MaxQuantity then return false, 'Invalid job.' end
    if p.status == 'done' then return false, 'Take the finished print out first.' end
    if p.status ~= 'idle' then return false, 'The printer is busy.' end
    if not recipeAllowed(src, r) or not typeAllows(p, r.id) then return false, 'You do not know this design.' end
    if not p.powered then
        if not p.battery then return false, 'There is no battery in the printer.' end
        if p.battery <= 0 and not p.charging then return false, 'The battery is empty.' end
    end
    local mat = MaterialKey(r.material)
    if (p.filament[mat] or 0) < r.grams * qty then
        return false, ('Not enough %s (%d g needed).'):format(Config.Materials[mat].label:lower(), r.grams * qty)
    end
    for item, n in pairs(r.needs or {}) do
        if KarInv.count(src, item) < n * qty then return false, ('You need %dx %s.'):format(n * qty, itemLabel(item)) end
    end
    local taken = {}
    for item, n in pairs(r.needs or {}) do
        if KarInv.remove(src, item, n * qty) then
            taken[item] = n * qty
        else
            for it, c in pairs(taken) do KarInv.add(src, it, c) end
            return false, ('You need %dx %s.'):format(n * qty, itemLabel(item))
        end
    end
    p.job = { recipe = r.id, label = r.label, item = r.item, count = r.count or 1, qty = qty, progress = 0.0,
              unit = r.time, total = r.time * qty, gramsPerSecond = r.grams / r.time, needs = r.needs, material = mat }
    p.status, p.reason = 'printing', nil
    push(p)
    AlertJobs(p)
    return true, ('Printing %dx %s.'):format(qty * p.job.count, r.label)
end

function Actions.pause(_, p)
    if p.status ~= 'printing' then return false, 'Nothing is printing.' end
    pause(p, 'user')
    return true
end

function Actions.resume(_, p)
    if p.status ~= 'paused' then return false, 'Nothing is paused.' end
    if not p.powered then
        if not p.battery then return false, 'There is no battery in the printer.' end
        if p.battery <= 0 and not p.charging then return false, 'The battery is empty.' end
    end
    local mat = MaterialKey(p.job and p.job.material)
    if (p.filament[mat] or 0) <= 0 then return false, ('Load %s first.'):format(Config.Materials[mat].label:lower()) end
    p.status, p.reason = 'printing', nil
    push(p)
    return true
end

function Actions.stop(src, p)
    local j = p.job
    if not j or (p.status ~= 'printing' and p.status ~= 'paused') then return false, 'Nothing is printing.' end
    local units = math.floor(j.progress / j.unit + 1e-6)
    local started = math.ceil(j.progress / j.unit - 1e-6)
    local unused = j.qty - math.max(started, units)         -- pieces that were never started: their extra items come back
    finish(p, units)
    if unused > 0 then
        for item, n in pairs(j.needs or {}) do KarInv.add(src, item, n * unused) end
    end
    return true, 'Print stopped.'
end

function Actions.collect(src, p)
    local o = p.output
    if p.status ~= 'done' or not o then return false, 'There is nothing to take.' end
    local item, count, meta = o.item, o.count, nil
    if Config.SandBlock and BlockMeta and o.recipe then item, count, meta = Config.BlockItem, 1, BlockMeta(o) end
    if not KarInv.canCarry(src, item, count) then return false, 'You cannot carry that.' end
    if not KarInv.add(src, item, count, meta) then return false, 'You cannot carry that.' end
    p.output, p.status = nil, 'idle'
    push(p)
    if meta then return true, 'You took the sand block. Place it and crack it open.' end
    return true, ('You took %dx %s.'):format(o.count, o.label)
end

--- Put material items in (arg = material key; none = the first one the player has that still fits).
function Actions.filament(src, p, key)
    local function room(k) return math.floor((Config.MaterialCapacity - (p.filament[k] or 0)) / Config.Materials[k].grams + 1e-6) end
    if not Config.Materials[key] then
        key = nil
        for _, k in ipairs(Config.MaterialOrder) do
            if Config.Materials[k] and room(k) > 0 and KarInv.count(src, Config.Materials[k].item) > 0 then key = k break end
        end
        if not key then return false, 'You have no material that fits in the printer.' end
    end
    local m = Config.Materials[key]
    local n = math.min(Config.LoadItems, room(key), KarInv.count(src, m.item))
    if room(key) < 1 then return false, ('The printer is full of %s.'):format(m.label:lower()) end
    if n < 1 then return false, ('You need %s.'):format(itemLabel(m.item)) end
    if not KarInv.remove(src, m.item, n) then return false, ('You need %s.'):format(itemLabel(m.item)) end
    p.filament[key] = math.min(Config.MaterialCapacity, (p.filament[key] or 0) + n * m.grams)
    push(p)
    return true, ('%dx %s in: %s %d g.'):format(n, itemLabel(m.item), m.label, math.floor(p.filament[key] + 0.5))
end

local function batteryMeta(charge)
    charge = math.floor(charge + 0.5)
    return { charge = charge, description = ('Charge: %d%%'):format(charge) }
end

local function bestBattery(src)
    local best
    for _, item in ipairs(KarInv.find(src, Config.BatteryItem)) do
        local c = clamp(tonumber(item.metadata.charge) or 100, 0, 100)
        if not best or c > best.charge then best = { slot = item.slot, charge = c } end
    end
    return best
end

--- Exchange the battery in one step; also works while a print is paused (e.g. because the battery is empty).
function Actions.batterySwap(src, p)
    if not p.battery then return false, 'There is no battery in the printer.' end
    if p.status == 'printing' and not p.powered then return false, 'Pause the print first.' end
    local best = bestBattery(src)
    if not best then return false, 'You need a printer battery.' end
    if best.charge <= p.battery then return false, 'You have no battery with more charge.' end
    if not KarInv.remove(src, Config.BatteryItem, 1, nil, best.slot) then return false, 'You need a printer battery.' end
    if not KarInv.add(src, Config.BatteryItem, 1, batteryMeta(p.battery)) then
        KarInv.add(src, Config.BatteryItem, 1, batteryMeta(best.charge))
        return false, 'You cannot carry the battery.'
    end
    p.battery = best.charge + 0.0
    push(p)
    return true, ('Battery swapped (%d%%).'):format(best.charge)
end

function Actions.batteryIn(src, p)
    if p.battery then return false, 'There is already a battery in the printer.' end
    local best = bestBattery(src)
    if not best then return false, 'You need a printer battery.' end
    if not KarInv.remove(src, Config.BatteryItem, 1, nil, best.slot) then return false, 'You need a printer battery.' end
    p.battery = best.charge + 0.0
    push(p)
    return true, ('Battery inserted (%d%%).'):format(best.charge)
end

function Actions.batteryOut(src, p)
    if not p.battery then return false, 'There is no battery in the printer.' end
    if not p.powered then                                   -- on mains power the print keeps going without it
        if p.status == 'done' then return false, 'Take the finished print out first.' end
        if p.status ~= 'idle' then return false, 'Stop the print first.' end
    end
    local meta = batteryMeta(p.battery)
    if not KarInv.canCarry(src, Config.BatteryItem, 1) or not KarInv.add(src, Config.BatteryItem, 1, meta) then
        return false, 'You cannot carry the battery.'
    end
    p.battery, p.charging = nil, false
    push(p)
    return true, 'Battery removed.'
end

function Actions.charger(src, p, on)
    on = on == true
    if not Config.Charger then return false, 'Not available.' end
    if on == p.charging then return true end
    if on then
        if not p.battery then return false, 'There is no battery in the printer.' end
        if Config.ChargerItem and KarInv.count(src, Config.ChargerItem) < 1 then return false, 'You need a charger.' end
    end
    p.charging = on
    push(p)
    return true, on and 'Charger connected.' or 'Charger disconnected.'
end

function Actions.mode(_, p, mode)
    if type(mode) ~= 'string' or not Config.Modes[mode] then return false, 'Unknown mode.' end
    p.mode = mode
    push(p)
    return true
end

function Actions.rename(src, p, name)
    if not canManage(src, p) then return false, 'Only the owner can do that.' end
    if type(name) ~= 'string' then return false, 'Invalid name.' end
    name = name:gsub('[%c<>~^]', ''):gsub('^%s+', ''):gsub('%s+$', '')
    local len = utf8.len(name)
    if not len or len < 1 or len > 24 then return false, 'Use 1 to 24 characters.' end
    p.name = name
    push(p)
    return true
end

function Actions.lock(src, p, locked)
    if not canManage(src, p) then return false, 'Only the owner can do that.' end
    p.locked = locked == true
    push(p)
    return true, p.locked and 'Printer locked.' or 'Printer unlocked.'
end

function Actions.pickup(src, p)
    if not canManage(src, p) then return false, 'Only the owner can do that.' end
    if p.permanent then return false, 'This printer is fixed in place.' end
    if p.status == 'done' then return false, 'Take the finished print out first.' end
    if p.status ~= 'idle' then return false, 'Stop the print first.' end
    local pickItem = typeOf(p).item
    if not pickItem then return false, 'Printers cannot be picked up.' end
    local lines = {}
    for _, k in ipairs(Config.MaterialOrder) do
        local g = math.floor((p.filament[k] or 0) + 0.5)
        if g > 0 and Config.Materials[k] then lines[#lines + 1] = ('%s: %d g'):format(Config.Materials[k].label, g) end
    end
    local meta = { battery = p.battery and math.floor(p.battery + 0.5) or false, filament = MaterialRounded(p.filament),
                   mode = p.mode, name = p.name,
                   description = ('Battery: %s  \n%s'):format(p.battery and ('%d%%'):format(math.floor(p.battery + 0.5)) or 'none',
                       #lines > 0 and table.concat(lines, '  \n') or 'No material') }
    if not KarInv.canCarry(src, pickItem, 1) or not KarInv.add(src, pickItem, 1, meta) then
        return false, 'You cannot carry the printer.'
    end
    Printers[p.id] = nil
    p.removed = true
    MySQL.update('DELETE FROM kar_printers WHERE id = ?', { p.id })
    TriggerClientEvent('gen_printer3d:removed', -1, p.id)
    return true, 'Printer picked up.'
end

lib.callback.register('gen_printer3d:act', function(src, id, action, arg)
    local p = type(id) == 'string' and Printers[id]
    local fn = type(action) == 'string' and rawget(Actions, action)
    if not p or not fn then return false, 'This printer no longer exists.' end
    if tooSoon(src, 'act', 250) then return false, 'Slow down.' end
    if not near(src, p) then return false, 'You are too far away.' end
    if not canUse(src, p) then return false, 'This printer is locked.' end
    if not isAdmin(src) and jobIn(src, typeOf(p).noUse) then return false, 'You cannot use this printer.' end
    if p.busy then return false, 'Someone else is using it.' end
    p.busy = true                               -- inventory calls may yield: nobody else acts on this printer meanwhile
    local ok, res, msg = pcall(fn, src, p, arg)
    p.busy = nil
    if not ok then
        print(('[%s] action %s failed: %s'):format(RES, action, res))
        return false, 'Something went wrong.'
    end
    return res, msg
end)

lib.callback.register('gen_printer3d:list', function()
    while not loaded do Wait(100) end
    local list = {}
    for _, p in pairs(Printers) do list[#list + 1] = public(p) end
    return list
end)

--- Everything the touchscreen needs.
lib.callback.register('gen_printer3d:open', function(src, id)
    local p = type(id) == 'string' and Printers[id]
    if not p then return nil, 'This printer no longer exists.' end
    if not near(src, p) then return nil, 'You are too far away.' end
    if not canUse(src, p) then return nil, 'This printer is locked.' end
    if not isAdmin(src) and jobIn(src, typeOf(p).noUse) then return nil, 'You cannot use this printer.' end
    local recipes, have = {}, {}
    local function count(item)
        if have[item] == nil then have[item] = KarInv.count(src, item) end
        return have[item]
    end
    for _, rid in ipairs(RecipeOrder) do
        local r = Recipes[rid]
        if recipeAllowed(src, r) and typeAllows(p, rid) then
            local needs = {}
            for item, n in pairs(r.needs or {}) do needs[#needs + 1] = { item = item, label = itemLabel(item), count = n, have = count(item) } end
            local mat = MaterialKey(r.material)
            recipes[#recipes + 1] = { id = r.id, label = r.label, item = r.item, count = r.count or 1, grams = r.grams, time = r.time,
                                      category = r.category or 'Other', needs = needs, material = mat, materialLabel = Config.Materials[mat].label }
        end
    end
    return { state = public(p), recipes = recipes, manage = canManage(src, p), pickup = typeOf(p).item and not p.permanent or false,
             materials = (function()
                 local out = {}
                 for _, k in ipairs(Config.MaterialOrder) do
                     local m = Config.Materials[k]
                     if m then out[#out + 1] = { key = k, label = m.label, item = m.item, itemLabel = itemLabel(m.item), grams = m.grams,
                                                 color = m.color, have = count(m.item) } end
                 end
                 return out
             end)(),
             batteries = count(Config.BatteryItem) }
end)

-- placing --------------------------------------------------------------------------------------------------

local function createPrinter(src, pos, heading, d)
    local owner = not d.permanent and src and identifier(src) or nil
    local p = apply({ id = newId(), x = pos.x, y = pos.y, z = pos.z, h = heading % 360.0, owner = owner }, d)
    Printers[p.id] = p
    MySQL.insert('INSERT INTO kar_printers (id, x, y, z, h, owner, data) VALUES (?, ?, ?, ?, ?, ?, ?)',
        { p.id, p.x, p.y, p.z, p.h, p.owner, dataOf(p) })
    push(p)
    p.dirty = false
    return p
end

--- The type an inventory item places (nil = not a printer item).
local function typeOfItem(name)
    for key, t in pairs(Config.Types) do if t.item and t.item == name then return key end end
end

lib.callback.register('gen_printer3d:place', function(src, pos, heading, slot, admin, opts, tilt)
    if not loaded then return false, 'Not ready yet.' end
    if tooSoon(src, 'place', 1000) then return false, 'Slow down.' end
    if type(pos) ~= 'vector3' or not (finite(pos.x) and finite(pos.y) and finite(pos.z) and finite(heading)) then
        return false, 'Invalid position.'
    end
    local ped = GetPlayerPed(src)
    if ped == 0 or #(GetEntityCoords(ped) - pos) > Config.PlaceMaxDistance + 2.0 then return false, 'Too far away.' end
    admin = admin == true
    if admin and not isAdmin(src) then return false, 'You are not allowed to do that.' end
    opts = type(opts) == 'table' and opts or {}
    local me, mine = identifier(src), 0
    for _, p in pairs(Printers) do
        if #(coordsOf(p) - pos) < Config.MinSpacing then return false, 'Too close to another printer.' end
        if p.owner == me then mine = mine + 1 end
    end
    if not admin and mine >= Config.MaxPerPlayer then
        return false, ('You can only place %d printers.'):format(Config.MaxPerPlayer)
    end

    local d = { mode = Config.DefaultMode, locked = Config.LockedByDefault, battery = Config.StartWithBattery, filament = Config.StartMaterial, tilt = tiltOf(tilt) }
    if admin then
        d.type = Config.Types[opts.type] and opts.type or Config.DefaultType
        d.battery, d.filament = 100, MaterialFull()
        d.permanent, d.powered, d.locked = opts.permanent == true, opts.powered == true, opts.locked == true
        if type(opts.name) == 'string' and opts.name:match('%S') then d.name = opts.name:sub(1, 24) end
    else
        local item = slot and KarInv.getSlot(src, slot)
        if not item or not typeOfItem(item.name) then
            for _, key in ipairs(Config.TypeOrder) do
                local t = Config.Types[key]
                item = t and t.item and KarInv.find(src, t.item)[1]
                if item then break end
            end
        end
        if not item then return false, 'You need a 3D printer.' end
        d.type = typeOfItem(item.name)
        local m = item.metadata
        if m.filament ~= nil then               -- it was picked up before: same battery, filament, name and mode
            d.battery, d.filament, d.mode, d.name = m.battery, m.filament, m.mode, m.name
        end
        if not KarInv.remove(src, item.name, 1, nil, item.slot) then return false, 'You need a 3D printer.' end
    end
    local p = createPrinter(src, pos, heading, d)
    if admin then print(('[%s] %s placed printer %s (%s%s)'):format(RES, GetPlayerName(src) or src, p.id, p.type, p.permanent and ', permanent' or '')) end
    return true
end)

if Config.PlaceCommand then
    lib.addCommand(Config.PlaceCommand, { help = 'Place a 3D printer (admin)', restricted = 'group.admin',
        params = { { name = 'type', type = 'string', help = 'printer type (standard, illegal, ...)', optional = true } } }, function(src, args)
        if src > 0 then TriggerClientEvent('gen_printer3d:adminPlace', src, { type = args.type }) end
    end)
end
lib.addAce('group.admin', Config.AdminAce)

do
    local items = {}
    for _, t in pairs(Config.Types) do if t.item then items[#items + 1] = t.item end end
    if #items > 0 then KarInv.usable(items) end
end

-- police alert / seizing ---------------------------------------------------------------------------------------

--- A print started on a printer whose type has `alert`: with its chance, tell everyone with one of its jobs.
function AlertJobs(p)
    local a = typeOf(p).alert
    if not a or math.random() > (a.chance or 0) then return end
    local jobs = {}
    for _, j in ipairs(a.jobs or {}) do jobs[j] = true end
    for _, id in ipairs(GetPlayers()) do
        local name = jobOf(tonumber(id))
        if name and jobs[name] then TriggerClientEvent('gen_printer3d:alert', id, coordsOf(p), a.blip or 60) end
    end
end

lib.callback.register('gen_printer3d:seize', function(src, id)
    local p = type(id) == 'string' and Printers[id]
    if not p then return false, 'This printer no longer exists.' end
    if tooSoon(src, 'seize', 1000) then return false, 'Slow down.' end
    if not near(src, p) then return false, 'You are too far away.' end
    if not (jobIn(src, typeOf(p).seize) or isAdmin(src)) then return false, 'You are not allowed to do that.' end
    if p.permanent and not isAdmin(src) then return false, 'This printer is fixed in place.' end
    if p.busy then return false, 'Someone is using it.' end
    Printers[p.id] = nil
    p.removed = true
    MySQL.update('DELETE FROM kar_printers WHERE id = ?', { p.id })
    TriggerClientEvent('gen_printer3d:removed', -1, p.id)
    notifyOwner(p, ('%s was seized.'):format(p.name), 'error')
    print(('[%s] %s seized printer %s (%s)'):format(RES, GetPlayerName(src) or src, p.id, p.type))
    return true, 'Printer seized.'
end)

-- admin menu -----------------------------------------------------------------------------------------------------

lib.callback.register('gen_printer3d:adminList', function(src)
    if not isAdmin(src) then return nil end
    local ped, list = GetPlayerPed(src), {}
    local me = ped ~= 0 and GetEntityCoords(ped) or vec3(0, 0, 0)
    local online = {}                                       -- owner identifier -> player name
    for _, id in ipairs(GetPlayers()) do online[identifier(tonumber(id))] = GetPlayerName(id) end
    for _, p in pairs(Printers) do
        local j, o = p.job, p.output
        list[#list + 1] = { id = p.id, name = p.name, type = p.type, typeLabel = typeOf(p).label, owner = p.owner,
                            ownerName = p.owner and online[p.owner] or nil,
                            job = j and { label = j.label, item = j.item, qty = j.qty, percent = j.total > 0 and j.progress / j.total * 100 or 0,
                                          left = math.ceil((j.total - j.progress) / Config.Modes[p.mode].speed) } or nil,
                            output = o and { label = o.label, item = o.item, count = o.count } or nil,
                            permanent = p.permanent, powered = p.powered, locked = p.locked, status = p.status, reason = p.reason,
                            battery = p.battery and math.floor(p.battery + 0.5), filament = MaterialRounded(p.filament),
                            coords = coordsOf(p), heading = p.h, distance = math.floor(#(coordsOf(p) - me) + 0.5) }
    end
    table.sort(list, function(a, b) return a.distance < b.distance end)
    return list
end)

local Admin = {}
function Admin.refill(p)
    p.battery, p.filament = 100.0, MaterialFull()
    if p.status == 'paused' and (p.reason == 'battery' or p.reason == 'filament') then p.status, p.reason = 'printing', nil end
    return 'Battery and materials refilled.'
end
function Admin.type(p, key)
    if not Config.Types[key] then return nil, 'Unknown type.' end
    if p.job and not typeAllows({ type = key }, p.job.recipe) then return nil, 'Stop the print first: that type cannot print it.' end
    p.type = key
    return ('Type: %s.'):format(Config.Types[key].label)
end
function Admin.permanent(p, on)
    p.permanent = on == true
    if p.permanent then p.owner = nil end
    return p.permanent and 'The printer is permanent now.' or 'The printer is no longer permanent (no owner: only admins manage it).'
end
function Admin.powered(p, on)
    p.powered = on == true
    return p.powered and 'Mains power on: it runs without a battery.' or 'Mains power off: it runs on its battery.'
end
function Admin.lock(p, on)
    p.locked = on == true
    return p.locked and 'Printer locked.' or 'Printer unlocked.'
end
function Admin.rename(p, name)
    if type(name) ~= 'string' then return nil, 'Invalid name.' end
    name = name:gsub('[%c<>~^]', ''):gsub('^%s+', ''):gsub('%s+$', '')
    local len = utf8.len(name)
    if not len or len < 1 or len > 24 then return nil, 'Use 1 to 24 characters.' end
    p.name = name
    return 'Renamed.'
end
function Admin.move(p, arg)
    if type(arg) ~= 'table' or type(arg.pos) ~= 'vector3' or not finite(tonumber(arg.heading) or 0 / 0) then return nil, 'Invalid position.' end
    p.x, p.y, p.z, p.h = arg.pos.x, arg.pos.y, arg.pos.z, arg.heading % 360.0
    p.tilt = tiltOf(arg.tilt)
    MySQL.update('UPDATE kar_printers SET x = ?, y = ?, z = ?, h = ? WHERE id = ?', { p.x, p.y, p.z, p.h, p.id })
    return 'Printer moved.'
end

lib.callback.register('gen_printer3d:adminDo', function(src, id, op, arg)
    if not isAdmin(src) then return false, 'You are not allowed to do that.' end
    local p = type(id) == 'string' and Printers[id]
    if not p then return false, 'This printer no longer exists.' end
    if op == 'delete' then
        Printers[p.id] = nil
        p.removed = true
        MySQL.update('DELETE FROM kar_printers WHERE id = ?', { p.id })
        TriggerClientEvent('gen_printer3d:removed', -1, p.id)
        print(('[%s] %s deleted printer %s'):format(RES, GetPlayerName(src) or src, p.id))
        return true, 'Printer deleted.'
    end
    local fn = type(op) == 'string' and rawget(Admin, op)
    if not fn then return false, 'Unknown action.' end
    if p.busy then return false, 'Someone is using it, try again.' end
    local msg, err = fn(p, arg)
    if not msg then return false, err end
    push(p)
    save(p)
    return true, msg
end)

if Config.AdminCommand then
    lib.addCommand(Config.AdminCommand, { help = '3D printer admin menu', restricted = 'group.admin' }, function(src)
        if src > 0 then TriggerClientEvent('gen_printer3d:adminMenu', src) end
    end)
end
