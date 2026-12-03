# gen_printer3d

Placeable, animated, battery-powered 3D printer. Everyone sees the same printer, and everything is saved to the database.

## What players can do
- **Place** the `printer3d` item on a floor or table (scroll to rotate, `E` to place). Owners pick it up again from the touchscreen; the battery charge and filament stay with the item.
- **Use the touchscreen** on the prop itself (target the printer; the camera moves in, tap with the cursor, right click or ESC leaves): choose a design and quantity, pause, resume or stop, change the power mode, rename, lock.
- **Materials:** the printer melts normal inventory items (plastic, rubber, aluminum, steel, metalscrap; `Config.Materials`). Each design uses one material; a print pauses when it runs out.
- **Battery:** printing drains it; it can be taken out and swapped for a charged one (`Config.Charger = true` adds a connect-charger option). The charge is stored on the `printer_battery` item. A print pauses when the battery is empty.
- **Sand block** (`Config.SandBlock`): the print grows hidden in a block of sand. Take the block out, use the item to place it, crack it open with three hammer hits (needs the `hammer` item, `Config.CrackItem`) (cracks, breaking, rubble, dust and sound for everyone) and take the print out of the rubble.
- **Place printed props** in the world: use the printed item (recipes with `place = true`). A see-through preview without collision follows the cursor; once placed the prop is solid, saved and visible to everyone, and can be picked up again.
- **Take the finished print** out of the machine: the door opens and the part is taken from the bed.

The **real prop** of the design grows on the print bed (`prop` of each recipe in `config.lua`: any model of the game or your server). It is printed at real size and shrunk only if it would not fit; the bed sinks layer by layer so the nozzle stays on top of it. Several pieces are shown next to each other.

The prop animates with its state, and its own screens and LEDs show the live progress and charge.

## Printer types
`Config.Types` defines what kinds of printer exist. Each type has its own model, item and designs:
- **standard** (`printer3d`): the white printer. Keychains, figurines, vases, phone stands, gears.
- **illegal** (`printer3d_illegal`): the black "modified" printer. Lockpicks, pistol frames, suppressor shells, card skimmers (they need materials: `metalscrap`, `steel`, `plastic`, `aluminum`, `electronickit`).
  Starting a print has a 25% chance to alert police and sheriff with a map blip. Police and sheriff can **seize** it (target option), and cannot use its touchscreen.

Add your own types the same way (any model, any recipe list, optional `alert`, `seize`, `noUse`).

## Admin panel
`/printeradmin` (ace `printer3d.admin`) opens the admin panel:
- **All Printers**: every printer on the server, nearest first, with search and type filters. Pick one to see what it prints (progress, time left), owner, battery, filament and position, and to teleport, set a waypoint, move it, refill it, change its type, switch permanent / mains power / locked, rename or delete it. The list updates live.
- **Place New**: pick a type, a name and the switches **permanent** (no owner, players cannot pick it up), **mains power** (never needs a battery) and **locked**, then place it where you aim.

## Check print
Every printer has the target option **Check print**: a card at the side of the screen shows what it is printing, live (picture, progress, time left, filament, battery). It closes when you walk away or after 15 seconds; choose the option again to close it at once.

`/placeprinter [type]` still places a printer quickly (owned by the admin).

## Requirements
OneSync, ox_lib, ox_target, oxmysql. Any inventory works (see `bridge/`); none is a dependency.

## Install
1. Put `gen_printer3d` in `resources/` and `ensure gen_printer3d` after ox_lib, ox_target and oxmysql. The tables `kar_printers`, `kar_sand_blocks` and `kar_printed_props` are created automatically.
2. ox_inventory: add `install/ox_items.lua` (the printers, battery, filament, hammer and every printed item) to `ox_inventory/data/items.lua` and copy `install/images` to `ox_inventory/web/images`. Other inventories: add the same items as normal items; `printer3d` and `printer_battery` must be unique (not stackable).
3. Give admins the ace: `add_ace group.admin printer3d.admin allow`. They may manage every printer and use `/placeprinter`, which places a full printer without an item.
4. Restart the inventory first, then `gen_printer3d` (print designs whose item is not registered yet are hidden until the next restart).

Cracking a sand block needs a `hammer` item (included in `install/ox_items.lua`) or the `WEAPON_HAMMER` weapon (`Config.CrackItem`).

Everything else is in `config.lua`: recipes (with optional extra items and job limits), power modes, battery drain and charge speed, limits, distances, sound.

## Notes
- All printers share one screen texture, so every printer in view shows the state of the **nearest** one.
- Printing stops while the server is off and continues where it was.
- Stopping a print keeps the finished pieces; extra items of pieces that had not started come back, filament that was used does not.
- The streamed models keep the `kar_printer3d*` names (`kar_printer3d`, `_dark`, `_auto`, `_sand`, `_crack1`, `_crack2`, `_rubble`, `_gear`, `_stand`, `_anims`, `_props.ytyp`).
- The prop `kar_printer3d_auto` plays the printing loop on its own: place it in a ymap as decoration, no script involved.

## Exports (client)
`GetPrinters()` returns id, coords, status, battery, filament and entity of every printer. `OpenPrinter(id)` opens its touchscreen.
