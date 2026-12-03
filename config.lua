Config = {}

-- Prop ---------------------------------------------------------------------------------------------
Config.Model = 'kar_printer3d'            -- the standard printer (every type below can use its own model)
Config.AnimDict = 'kar_printer3d_anims'

-- Printer types --------------------------------------------------------------------------------------
-- label    name shown in menus           model   prop of this type (kar_printer3d = white, kar_printer3d_dark = black)
-- item     inventory item that places a printer of this type (false = only admins can place it)
-- recipes  ids of Config.Recipes this type can print (nil = all)
-- alert    optional: chance (0-1) that starting a print alerts these jobs, with a blip for `blip` seconds
-- seize    optional: jobs (name -> lowest grade) that may seize the printer (it is destroyed, its print is lost)
-- noUse    optional: jobs that cannot use the touchscreen of this type
Config.Types = {
    standard = { label = '3D Printer', model = 'kar_printer3d', item = 'printer3d',
                 recipes = { 'keychain', 'figurine', 'vase', 'stand', 'gear' } },
    illegal  = { label = 'Modified 3D Printer', model = 'kar_printer3d_dark', item = 'printer3d_illegal',
                 recipes = { 'lockpick', 'pistol_frame', 'suppressor', 'skimmer' },
                 alert = { chance = 0.25, jobs = { 'police', 'sheriff' }, blip = 90 },
                 seize = { police = 0, sheriff = 0 },
                 noUse = { police = 0, sheriff = 0 } },
}
Config.TypeOrder = { 'standard', 'illegal' }
Config.DefaultType = 'standard'

-- Admin menu -----------------------------------------------------------------------------------------
Config.AdminCommand = 'printeradmin'      -- admin menu: place permanent printers of every type, list / teleport / refill /
                                          -- change / delete every printer (false = off). Needs Config.AdminAce.

-- Items (add them to your inventory, see install/) ---------------------------------------------------
Config.Item = 'printer3d'                 -- places a standard printer (the item of every type is in Config.Types)
Config.BatteryItem = 'printer_battery'    -- unique item, charge is stored in its metadata
Config.Charger = false                    -- true: players can connect a charger to the printer (target + touchscreen)
Config.ChargerItem = false                -- with Config.Charger: item needed for it (not used up), false = anyone can

-- Placing --------------------------------------------------------------------------------------------
Config.AdminAce = 'printer3d.admin'       -- may use, unlock and pick up every printer, and use /placeprinter
Config.PlaceCommand = 'placeprinter'      -- admin: places a full printer without an item (false = off)
Config.PlaceMaxDistance = 3.0
Config.MaxPerPlayer = 3
Config.MinSpacing = 0.7                   -- metres between two printers
Config.StartWithBattery = 100             -- battery charge of a brand-new printer (false = comes without one)
Config.StartMaterial = { plastic = 250 }  -- grams of each material in a brand-new printer
Config.LockedByDefault = false            -- true: only the owner can use a new printer

-- Printing -------------------------------------------------------------------------------------------
Config.MaterialCapacity = 2000            -- grams of EACH material the printer can hold
Config.LoadItems = 10                     -- items put in at once (fewer when they would not fit)
Config.MaxQuantity = 10                   -- items in one job
Config.Modes = {                          -- speed = print speed, drain = battery use (1.0 = normal)
    eco         = { label = 'Eco',         speed = 0.7, drain = 0.5 },
    balanced    = { label = 'Balanced',    speed = 1.0, drain = 1.0 },
    performance = { label = 'Performance', speed = 1.5, drain = 2.0 },
}
Config.ModeOrder = { 'eco', 'balanced', 'performance' }
Config.DefaultMode = 'balanced'

-- Materials ------------------------------------------------------------------------------------------------
-- What the printer melts down and prints with: normal items of your inventory (nothing new to register).
-- item   the inventory item          grams   material one item gives          color   shown on the touchscreen
Config.Materials = {
    plastic    = { label = 'Plastic',     item = 'plastic',    grams = 100, color = '#e8edf0' },
    rubber     = { label = 'Rubber',      item = 'rubber',     grams = 100, color = '#4a4f57' },
    aluminum   = { label = 'Aluminium',   item = 'aluminum',   grams = 100, color = '#b8c6cf' },
    steel      = { label = 'Steel',       item = 'steel',      grams = 100, color = '#7f8a94' },
    metalscrap = { label = 'Scrap Metal', item = 'metalscrap', grams = 50,  color = '#a27c5a' },
}
Config.MaterialOrder = { 'plastic', 'rubber', 'aluminum', 'steel', 'metalscrap' }
Config.DefaultMaterial = 'plastic'        -- recipes without `material`

-- Battery (percent per minute) -------------------------------------------------------------------------
Config.DrainPerMinute = 4.0               -- while printing on battery: 100 % = 25 minutes in balanced
Config.ChargePerMinute = 10.0             -- while the charger is plugged in
Config.MainsCharges = false               -- true: a battery inside a mains-powered printer charges (ChargePerMinute)

-- Recipes ------------------------------------------------------------------------------------------------
-- id       unique key                    item / count   what one print gives
-- prop     model shown on the print bed: ANY prop of the game or of your server (empty = a gear)
-- scale    optional size of that prop (1.0 = real size). It is always shrunk if it would not fit the printer.
-- place    true = the printed item can be placed in the world as this prop (using the item), at real size
-- rot      optional rotation of the prop on the bed, degrees
-- material which of Config.Materials it prints with (default Config.DefaultMaterial)
-- grams    material per print            time           seconds per print in balanced mode
-- needs    optional extra items per print, e.g. { metalscrap = 2 } (taken when the job starts)
-- jobs     optional { police = 0, mechanic = 2 } = job name -> lowest grade
-- Recipes whose item is not registered in ox_inventory are hidden (a warning is printed in the console).
Config.Recipes = {
    { id = 'keychain',  label = 'Keychain',        item = 'printed_keychain',  count = 1, grams = 8,   time = 30,  category = 'Decor', material = 'aluminum',
      prop = 'p_car_keys_01', place = true },
    { id = 'figurine',  label = 'Figurine',        item = 'printed_figurine',  count = 1, grams = 35,  time = 90,  category = 'Decor', material = 'plastic',
      prop = 'vw_prop_vw_colle_alien', place = true },
    { id = 'vase',      label = 'Vase',            item = 'printed_vase',      count = 1, grams = 60,  time = 120, category = 'Decor', material = 'plastic',
      prop = 'apa_mp_h_acc_vase_02', place = true },
    { id = 'stand',     label = 'Phone Stand',     item = 'printed_stand',     count = 1, grams = 40,  time = 80,  category = 'Useful', material = 'rubber',
      prop = 'kar_printer3d_stand', place = true },
    { id = 'gear',      label = 'Gear Set',        item = 'printed_gear',      count = 1, grams = 25,  time = 60,  category = 'Parts', material = 'steel',
      prop = 'kar_printer3d_gear', place = true },
    -- modified printer (Config.Types.illegal)
    { id = 'lockpick',     label = 'Lockpick Handle', item = 'lockpick',            count = 1, grams = 20, time = 75,  category = 'Tools', material = 'metalscrap',
      needs = { plastic = 1 }, prop = 'prop_tool_screwdvr01' },
    { id = 'pistol_frame', label = 'Pistol Frame',    item = 'printed_pistolframe', count = 1, grams = 90, time = 300, category = 'Weapon Parts', material = 'plastic',
      needs = { steel = 2 }, prop = 'w_pi_pistol' },
    { id = 'suppressor',   label = 'Suppressor Shell', item = 'printed_suppressor', count = 1, grams = 45, time = 200, category = 'Weapon Parts', material = 'aluminum',
      needs = { rubber = 1 }, prop = 'w_at_pi_supp' },
    { id = 'skimmer',      label = 'Card Skimmer',    item = 'printed_skimmer',     count = 1, grams = 15, time = 150, category = 'Electronics', material = 'plastic',
      needs = { electronickit = 1 }, prop = 'prop_cs_credit_card' },
}

-- Sand block -------------------------------------------------------------------------------------------------
-- The print grows hidden inside a block of sand. The block is taken out as an item, placed and cracked open with a hammer;
-- the real prop is inside. Works with every prop.
Config.SandBlock = true                   -- false: the prop itself is shown on the bed (settings below) and taken directly
Config.BlockItem = 'printer_sandblock'
Config.CrackItem = { 'hammer', 'WEAPON_HAMMER' }   -- any one of these cracks a block (not used up; the weapon also counts when it is on the ped), false = nothing needed
Config.Hammer = { model = 'w_me_hammer', bone = 28422, pos = vec3(0.0, 0.0, 0.0), rot = vec3(0.0, 0.0, 0.0) }   -- the hammer in the hand
Config.AnyoneCanOpenBlocks = false        -- false: only the owner (and admins) can crack and take a placed block

-- The prop on the print bed ---------------------------------------------------------------------------------
Config.PrintProps = true                  -- false: nothing is shown on the bed
Config.PrintArea = 0.17                   -- metres: largest width / depth on the bed
Config.PrintHeight = 0.10                 -- metres: largest height (the printer cannot do more than 0.104)
Config.PrintCopies = 4                    -- a job of several pieces shows up to this many next to each other (max 4)
Config.PrintGhost = 70                    -- the part that is not printed yet: a see-through copy of the whole prop (0-255, false = none)
Config.PrintAlpha = false                 -- the printed part: false = normal, or { 90, 200 } = see-through at the start / at the end
Config.PartCollision = true               -- the prop has no collision while it prints and becomes solid once it is finished
                                          -- (only at real size: GTA cannot shrink collision, a shrunk prop stays without)
Config.PartDistance = 25.0                -- the prop on the bed is drawn inside this range

-- Placing printed props in the world (recipes with place = true) --------------------------------------------
Config.PlacePrints = true
Config.MaxPlacedPrints = 20               -- per player
Config.AnyoneCanTakePrints = false        -- false: only the owner (and admins) can pick a placed print up

-- Distances & performance ----------------------------------------------------------------------------------
Config.SpawnDistance = 70.0               -- props exist client-side inside this range
Config.SyncDistance = 60.0                -- live progress is sent to players inside this range
Config.SyncEvery = 3                      -- seconds between progress updates
Config.UseDistance = 2.2
Config.SaveInterval = 30                  -- seconds between database saves of changed printers
Config.Touch = 'panel'                    -- 'screen': use the touchscreen on the prop itself | 'panel': a window on the player's screen
Config.TouchZoom = 0.55                    -- how much of the view's height the touchscreen fills (0.3 = far, 0.9 = very close)
Config.LiveScreen = false                 -- the prop's own screens show the real progress / battery of the nearest printer
Config.ScreenDistance = 10.0
Config.Sound = true                       -- soft printing sound near a running printer
Config.SoundDistance = 8.0
Config.SoundVolume = 0.25
Config.NotifyOwner = true                 -- tell the owner when a print is finished or paused

-- Bridges (bridge/): any inventory (none is a dependency); ox_target is the default target.
Config.Inventory = 'auto'   -- 'auto' | 'ox_inventory' | 'qs-inventory' | 'qb-inventory' | 'ps-inventory' | 'lj-inventory'
                            -- | 'codem-inventory' | 'tgiann-inventory' | 'origen_inventory' | 'core_inventory' | 'none'
Config.Target = 'auto'      -- 'auto' (ox_target first) | 'ox_target' | 'qb-target' | 'qtarget' | 'none' (built-in: help text + E)
Config.ItemImages = 'nui://ox_inventory/web/images/%s.png'

-- ------------------------------------------------------------------------------------------------------------------
-- Helpers (do not edit below)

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
