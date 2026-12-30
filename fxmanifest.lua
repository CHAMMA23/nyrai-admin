fx_version 'cerulean'
game 'gta5'

name 'admin'
description 'NYRA-I admin'
version '1.0.0'

dependencies {
    'ox_lib',
    'core',
}

shared_scripts {
    '@ox_lib/init.lua',
    'shared/main.lua',
}

server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server/main.lua',
    'server/listing.lua',
    'server/reports.lua',
    'server/commands.lua',
}

client_scripts {
    '@core/client/init.lua',
    'vendor/freecam/utils.lua',
    'vendor/freecam/config.lua',
    'vendor/freecam/main.lua',
    'vendor/freecam/camera.lua',
    'client/instructional_ui.lua',
    'client/self-options.lua',
    'client/player-mode.lua',
    'client/reports.lua',
    'client/nametags.lua',
    'client/spectate.lua',
    'client/events.lua',
    'client/coords.lua',
    'client/main.lua',
    'client/integration.lua',
}

files {
    'config/**/*.lua',
    'client/modules/*.lua',
    'shared/*.lua',
    'locales/*.json',
}

lua54 'yes'
use_experimental_fxv2_oal 'yes'
