-- gen_printer3d: the materials a printer holds (Config.Materials), a table material -> grams.

--- A valid material key (unknown / nil = the default one).
function MaterialKey(k) return Config.Materials[k] and k or Config.DefaultMaterial end

--- Grams of every material from saved data. Old saves held one number (filament): it becomes the default material.
function MaterialTable(v)
    local out = {}
    if type(v) == 'number' then out[Config.DefaultMaterial] = v
    elseif type(v) == 'table' then
        for k, g in pairs(v) do if Config.Materials[k] and tonumber(g) then out[k] = tonumber(g) end end
    end
    for k in pairs(Config.Materials) do out[k] = math.max(0.0, math.min(Config.MaterialCapacity, (out[k] or 0) + 0.0)) end
    return out
end

--- Every material full (admin refill, admin-placed printers).
function MaterialFull()
    local out = {}
    for k in pairs(Config.Materials) do out[k] = Config.MaterialCapacity + 0.0 end
    return out
end

--- Same table with whole grams (to send / show).
function MaterialRounded(t)
    local out = {}
    for k, g in pairs(t or {}) do out[k] = math.floor(g + 0.5) end
    return out
end

function MaterialTotal(t)
    local s = 0
    for _, g in pairs(t or {}) do s = s + g end
    return s
end
