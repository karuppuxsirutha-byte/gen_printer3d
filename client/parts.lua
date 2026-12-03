-- gen_printer3d: the real prop of the job on the print bed. It grows with the progress while the bed sinks layer by layer
-- (clips print_l00 .. print_l36: the same head movement, the bed 3 mm lower each time), so the nozzle stays at its top.

local STEP, LEVELS = 0.003, 36            -- must match build.py
local BED_Y, BED_Z, LIFT = -0.015, 0.3318, 0.1082      -- bed centre / surface at rest / lift at level 0
local MAX_HEIGHT = STEP * LEVELS - 0.004
local FALLBACK = 'kar_printer3d_gear'

local specs = {}                          -- recipe id -> { hash, min, max, scale, height, rot }

local function dims(hash)
    local a, b = GetModelDimensions(hash)
    return a, b, b - a
end

local function recipeOf(id, item)
    for _, r in ipairs(Config.Recipes) do
        if r.id == id then return r end
    end
    for _, r in ipairs(Config.Recipes) do                  -- jobs saved by an older version: by item
        if r.item == item then return r end
    end
end

--- Model and size of a recipe's prop for `copies` pieces on the bed. Loads the model (call from a thread).
local function specOf(id, item, copies)
    local key = ('%s:%d'):format(id or item or '?', copies)
    if specs[key] then return specs[key] end
    local r = recipeOf(id, item) or {}
    local hash = joaat(r.prop or FALLBACK)
    if not IsModelInCdimage(hash) or not IsModelValid(hash) then
        print(('[%s] prop "%s" of recipe "%s" does not exist, using %s'):format(GetCurrentResourceName(), tostring(r.prop), tostring(id), FALLBACK))
        hash = joaat(FALLBACK)
        if not IsModelInCdimage(hash) then return nil end
    end
    if not pcall(lib.requestModel, hash, 8000) then return nil end
    local lo, hi, size = dims(hash)
    local cell = Config.PrintArea / (copies > 1 and 2 or 1) * (copies > 1 and 0.9 or 1.0)
    local fit = math.min(cell / math.max(size.x, 0.001), cell / math.max(size.y, 0.001),
        math.min(Config.PrintHeight, MAX_HEIGHT) / math.max(size.z, 0.001))
    local scale = math.min(r.scale or 1.0, fit)             -- real size (or the configured one), smaller only if it does not fit
    specs[key] = { hash = hash, lo = lo, hi = hi, size = size, scale = scale, height = size.z * scale, rot = r.rot or 0.0,
                   step = math.max(size.x, size.y) * scale + 0.012, copies = copies }
    return specs[key]
end

local GRID = { { { 0.0, 0.0 } }, { { -0.5, 0.0 }, { 0.5, 0.0 } }, { { -0.5, -0.5 }, { 0.5, -0.5 }, { 0.0, 0.5 } },
               { { -0.5, -0.5 }, { 0.5, -0.5 }, { -0.5, 0.5 }, { 0.5, 0.5 } } }

PartSpec = specOf
function PartCell(n, i) return GRID[n][i] end

--- The sand block around the print: always the full chamber, it hides the print until it is cracked open.
local function blockSpec()
    if specs.block then return specs.block end
    local hash = joaat('kar_printer3d_sand')
    if not IsModelInCdimage(hash) or not pcall(lib.requestModel, hash, 8000) then return nil end
    local lo, hi, size = dims(hash)
    if size.z < 0.05 or size.z > 0.2 or math.abs(lo.z) > 0.01 then   -- a wrong bounding box in the ytyp: use the model's real size
        lo, hi = vec3(-0.0905, -0.0905, 0.0), vec3(0.0905, 0.0905, 0.101)
        size = hi - lo
    end
    specs.block = { hash = hash, lo = lo, hi = hi, size = size, scale = 1.0, height = size.z, rot = 0.0, step = 0.0, copies = 1, block = true }
    return specs.block
end

-- objects ---------------------------------------------------------------------------------------------------

function RemoveParts(p)
    local s = p.parts
    p.parts = nil
    if not s then return end
    for _, o in ipairs(s.objs) do if DoesEntityExist(o) then DeleteEntity(o) end end
    for _, o in ipairs(s.ghosts) do if DoesEntityExist(o) then DeleteEntity(o) end end
end

--- Show the prop(s) of the job / the finished print on the bed of printer p.
function CreateParts(p, id, item, pieces)
    if not p.obj or not (Config.SandBlock or Config.PrintProps) then return end
    local copies = Config.SandBlock and 1 or math.max(1, math.min(pieces, Config.PrintCopies, #GRID))
    local key = Config.SandBlock and 'block' or ('%s:%d'):format(id or item or '?', copies)
    if p.parts and p.parts.key == key then return end
    RemoveParts(p)
    if p.loadingParts then return end
    p.loadingParts = true
    local spec
    if Config.SandBlock then spec = blockSpec() else spec = specOf(id, item, copies) end
    if spec and p.obj and not p.parts then
        lib.requestModel(spec.hash, 8000)
        local c, objs, ghosts = p.coords, {}, {}
        local function make(list)
            local o = CreateObjectNoOffset(spec.hash, c.x, c.y, c.z - 2.0, false, false, false)
            if o == 0 then return end
            SetEntityCollision(o, false, false)
            FreezeEntityPosition(o, true)
            SetEntityVisible(o, false, false)
            list[#list + 1] = o
            return o
        end
        for _ = 1, copies do
            make(objs)
            if Config.PrintGhost and p.job and not Config.SandBlock then
                local g = make(ghosts)
                if g then SetEntityAlpha(g, Config.PrintGhost, false) end
            end
        end
        SetModelAsNoLongerNeeded(spec.hash)
        p.parts = { key = key, objs = objs, ghosts = ghosts, spec = spec, level = 0, growth = 0.0, solid = false }
        if not p.obj then RemoveParts(p) end
    end
    p.loadingParts = nil
end

--- Progress 0..1 of the running job.
local function growthOf(p)
    if p.status == 'done' then return 1.0 end
    local j = p.job
    if not j or j.total <= 0 then return 0.0 end
    return math.max(0.0, math.min(1.0, JobProgress(p) / j.total))
end

--- Bed level that puts the nozzle on top of the part.
function PartLevel(p)
    if p.status ~= 'printing' and p.status ~= 'paused' then return LEVELS end
    local s = p.parts
    if not s then return 0 end
    return math.max(0, math.min(LEVELS, math.ceil(s.spec.height * growthOf(p) / STEP)))
end

function LevelClip(level) return ('print_l%02d'):format(level) end

PART_LEVELS = LEVELS

--- Put object o at an offset (lx, ly, lz) of a frame, scaled like spec; `growth` squeezes its height.
-- (an object is scaled through its matrix)
function PlacePart(o, coords, heading, lx, ly, lz, spec, growth, shrink, frame)
    local s = spec.scale * (shrink or 1.0)
    local sz = s * growth
    local r = math.rad(spec.rot)
    local cr, sr = math.cos(r), math.sin(r)
    local R, F, U, P                                        -- the frame's right, forward, up and origin
    if frame and DoesEntityExist(frame) then               -- a tilted printer: follow its real axes
        F, R, U, P = GetEntityMatrix(frame)
    else
        local h = math.rad(heading)
        R, F, U, P = vec3(math.cos(h), math.sin(h), 0.0), vec3(-math.sin(h), math.cos(h), 0.0), vec3(0.0, 0.0, 1.0), coords
    end
    local fwd = F * cr - R * sr                             -- part's forward
    local rgt = R * cr + F * sr                             -- part's right
    local mx, my = (spec.lo.x + spec.hi.x) / 2 * s, (spec.lo.y + spec.hi.y) / 2 * s      -- centre the model on its cell
    local pos = P + R * lx + F * ly + U * (lz - spec.lo.z * sz) - rgt * mx - fwd * my
    SetEntityMatrix(o, fwd.x * s, fwd.y * s, fwd.z * s, rgt.x * s, rgt.y * s, rgt.z * s, U.x * sz, U.y * sz, U.z * sz, pos.x, pos.y, pos.z)
end

local function place(p, o, spec, cell, growth, bed, shrink)
    PlacePart(o, p.coords, p.heading, cell[1] * spec.step, BED_Y + cell[2] * spec.step, BED_Z + bed, spec, growth, shrink,
              p.tilt and p.obj or nil)
end

local function solidNow(p, spec)
    return Config.PartCollision and not spec.block and p.status == 'done' and p.pose == 'done' and not p.moving and not p.holdParts
        and math.abs(spec.scale - 1.0) < 0.01
end

local function setSolid(s, solid)
    if s.solid == solid then return end
    s.solid = solid
    for _, o in ipairs(s.objs) do
        if DoesEntityExist(o) then SetEntityCollision(o, solid, solid) end
    end
end

--- See-through while it prints, normal once the print is finished.
local function alphaOf(p, growth)
    local a = Config.PrintAlpha
    if not a or Config.SandBlock or p.pose ~= 'print' or p.status == 'done' then return 255 end
    return math.floor(a[1] + (a[2] - a[1]) * math.max(0.0, math.min(1.0, growth)) + 0.5)
end

local function setAlpha(s, alpha)
    if s.alpha == alpha then return end
    s.alpha = alpha
    for _, o in ipairs(s.objs) do
        if DoesEntityExist(o) then
            if alpha >= 255 then ResetEntityAlpha(o) else SetEntityAlpha(o, alpha, false) end
        end
    end
end

--- The not yet printed part: a see-through copy of the whole prop. A hair smaller, so the printed part always covers it.
local function drawGhosts(p, s, growth, bed)
    local show = p.pose == 'print' and not p.moving and growth < 0.985 and (p.status == 'printing' or p.status == 'paused')
    for i, o in ipairs(s.ghosts) do
        if DoesEntityExist(o) then
            if s.ghostVisible ~= show then SetEntityVisible(o, show, false) end
            if show then place(p, o, s.spec, GRID[#s.objs][i], 0.985, bed, 0.985) end
        end
    end
    s.ghostVisible = show
end

local function draw(p)
    local s = p.parts
    local growth = growthOf(p)
    -- while it prints the part must not be taller than the nozzle allows at the bed level that is showing
    local bed = p.pose == 'print' and (LIFT - STEP * (p.level or 0)) or 0.0
    if p.pose == 'print' then growth = math.min(growth, (p.level or 0) * STEP / math.max(s.spec.height, 0.001)) end
    local visible = not p.moving and growth > 0.004 or p.status == 'done' or p.holdParts == true
    if p.holdParts then growth = s.growth end
    s.growth = growth
    local solid = solidNow(p, s.spec)
    if solid and s.solid then return end                     -- finished and standing still: nothing to move
    setAlpha(s, alphaOf(p, growth))
    if not solid then setSolid(s, false) end                 -- off before it moves
    for i, o in ipairs(s.objs) do
        if DoesEntityExist(o) then
            if s.visible ~= visible then SetEntityVisible(o, visible, false) end
            if visible then place(p, o, s.spec, GRID[#s.objs][i], math.max(growth, 0.004), bed) end
        end
    end
    s.visible = visible
    drawGhosts(p, s, growth, bed)
    if solid then setSolid(s, true) end                      -- on once it is in its final place
end

CreateThread(function()
    if not (Config.SandBlock or Config.PrintProps) then return end
    while true do
        local wait = 400
        local pos = GetEntityCoords(cache.ped)
        for _, p in pairs(Printers) do
            if p.parts and p.obj and #(pos - p.coords) <= Config.PartDistance then
                draw(p)
                wait = 0
            end
        end
        Wait(wait)
    end
end)
