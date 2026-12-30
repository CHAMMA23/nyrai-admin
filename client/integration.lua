RegisterNetEvent('admin:openMenu', function()
    if DoesPlayerHavePerm('admin.menu') then
        SetMenuVisible(true)
    end
end)

local locations = (require 'config.client').teleportLocations
local spawn = (require '@core.config.client').spawnLocation
for _, location in ipairs(locations) do
    if location.label == 'Spawn' then
        location.coords = spawn
    end
end

RegisterNetEvent('admin:stopSpectating', function()
    if IsSpectating() then
        exports.admin:stopSpectating()
    end
end)

RegisterNetEvent('admin:initPermissions', function(data)
    if type(data) == 'table' then
        MenuPermissions = data
        if not data['admin.menu'] and IsMenuVisible then
            SetMenuVisible(false)
        end
    end
end)

CreateThread(function()
    while not LocalPlayer.state.isLoaded do
        Wait(100)
    end
    TriggerServerEvent('admin:server:requestPermissions')
    while true do
        Wait(30000)
        if DoesPlayerHavePerm('admin.menu') then
            TriggerServerEvent('admin:server:requestPermissions')
        end
    end
end)

AddStateBagChangeHandler('adminFrozen', ('player:%s'):format(cache.serverId), function(_, _, value)
    FreezeEntityPosition(cache.ped, value == true)
end)
