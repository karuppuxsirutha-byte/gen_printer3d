fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'gen_printer3d'
description 'Battery-powered 3D printer: placeable animated prop, touchscreen, print jobs, filament, swappable battery. Synced and saved.'
version '2.0.0'

shared_scripts {
    '@ox_lib/init.lua',
    'config.lua',
}

client_scripts {
    'bridge/inventory_client.lua',
    'bridge/target.lua',
    'client/main.lua',
    'client/parts.lua',
    'client/screen.lua',
    'client/touch.lua',
    'client/panel.lua',
    'client/placement.lua',
    'client/placed.lua',
    'client/blocks.lua',
}

server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'bridge/inventory_server.lua',
    'server/main.lua',
    'server/blocks.lua',
    'server/placed.lua',
}

ui_page 'html/index.html'

files {
    'html/index.html',
    'html/style.css',
    'html/app.js',
    'html/screen.html',
    'html/atlas.js',
    'html/archivo.woff2',
}

data_file 'DLC_ITYP_REQUEST' 'stream/kar_printer3d_props.ytyp'

dependencies {
    'ox_lib',
    'ox_target',
    'oxmysql',
}
