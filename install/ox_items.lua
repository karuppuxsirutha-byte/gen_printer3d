-- Add these to ox_inventory/data/items.lua (images: install/images -> ox_inventory/web/images)

['printer3d'] = {
    label = '3D Printer', weight = 12000, stack = false, close = true, consume = 0,
    client = { export = 'gen_printer3d.usePrinter' },
},
['printer3d_illegal'] = {
    label = 'Modified 3D Printer', weight = 12000, stack = false, close = true, consume = 0,
    description = 'Black, untraceable firmware. Prints what the normal one refuses.',
    client = { export = 'gen_printer3d.usePrinter' },
},
['printer_battery'] = { label = 'Printer Battery', weight = 3000, stack = false, close = true, description = 'Rechargeable pack for the 3D printer.' },
['pla_filament'] = { label = 'PLA Filament (white)', weight = 1000, stack = true, close = true, description = '1 kg spool.' },

['printer_sandblock'] = { label = 'Sand Block', weight = 1500, stack = false, close = true, consume = 0, description = 'There is a print inside. Place it and crack it open.',
    client = { export = 'gen_printer3d.useBlock' } },

-- printed things (change them together with Config.Recipes)
['printed_keychain'] = { label = 'Printed Keychain', weight = 10, stack = true, close = true, consume = 0, client = { export = 'gen_printer3d.usePrinted' } },
['printed_figurine'] = { label = 'Printed Figurine', weight = 40, stack = true, close = true, consume = 0, client = { export = 'gen_printer3d.usePrinted' } },
['printed_vase'] = { label = 'Printed Vase', weight = 60, stack = true, close = true, consume = 0, client = { export = 'gen_printer3d.usePrinted' } },
['printed_stand'] = { label = 'Printed Phone Stand', weight = 40, stack = true, close = true, consume = 0, client = { export = 'gen_printer3d.usePrinted' } },
['printed_gear'] = { label = 'Printed Gear Set', weight = 25, stack = true, close = true, consume = 0, client = { export = 'gen_printer3d.usePrinted' } },

-- tool to crack sand blocks open (Config.CrackItem); not used up
['hammer'] = { label = 'Hammer', weight = 800, stack = false, close = true, description = 'Cracks printed sand blocks open.' },

-- printed on the modified printer (Config.Types.illegal)
['printed_pistolframe'] = { label = 'Pistol Frame', weight = 300, stack = true, close = true, description = 'A printed, unregistered pistol frame.' },
['printed_suppressor'] = { label = 'Suppressor Shell', weight = 200, stack = true, close = true, description = 'A printed suppressor housing.' },
['printed_skimmer'] = { label = 'Card Skimmer', weight = 100, stack = true, close = true, description = 'Fits over an ATM card slot.' },
