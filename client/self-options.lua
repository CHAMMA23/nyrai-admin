local utils = require 'client.modules.utils'
local config = require 'config.client'

local core = exports.core
local ui = exports.ui

---@param vehicle integer
local function handleVehicleSpawn(vehicle)
    SetPedIntoVehicle(cache.ped, vehicle, -1)
    SetVehicleEngineOn(vehicle, true, true, false)
    SetVehicleDirtLevel(vehicle, 0.0)
    SetEntityAlpha(vehicle, 125, false)
    SetVehRadioStation(vehicle, 'OFF')
    SetVehicleNeedsToBeHotwired(vehicle, false)
    SetVehicleFuelLevel(vehicle, 100.0)

    CreateThread(function()
        Wait(2500)
        ResetEntityAlpha(vehicle)
    end)
end

RegisterNUICallback('selfHeal', function(_, cb)
    local success, resp = lib.callback.await('admin:server:selfHeal', false)

    if not success then
        ui:notify({ type = 'error', text = resp })
    else
        ui:notify({ type = 'success', text = 'Healed' })
    end

    cb(1)
end)

RegisterNUICallback('selfArmor', function(_, cb)
    local success, resp = lib.callback.await('admin:server:selfArmor', false)

    if not success then
        ui:notify({ type = 'error', text = resp })
    else
        SetPedArmour(cache.ped, GetPlayerMaxArmour(cache.playerId))
        ui:notify({ type = 'success', text = 'Applied armor' })
    end

    cb(1)
end)

RegisterNUICallback('selfRevive', function(_, cb)
    local success, resp = lib.callback.await('admin:server:selfRevive', false)

    if not success then
        ui:notify({ type = 'error', text = resp })
    else
        ui:notify({ type = 'success', text = 'Revived' })
    end

    cb(1)
end)

---@param index number
RegisterNUICallback('handleTeleport', function(index, cb)
    local coords = config.teleportLocations[index].coords.xyz

    core:TeleportToCoords(coords.xyz, true)

    cb(1)
end)

RegisterNUICallback('getTeleportOptions', function(_, cb)
    local options = {}

    for i = 1, #config.teleportLocations do
        local location = config.teleportLocations[i]

        options[i] = { label = location.label, index = i }
    end

    cb(options)
end)

RegisterNUICallback('spawnVehicle', function(_, cb)
    cb(1)

    SetNuiFocusKeepInput(false)

    local input = lib.inputDialog('Spawn Vehicle', {
        {
            type = 'input',
            label = 'Vehicle Name',
            description = 'Enter the vehicle model name or hash you want to spawn',
            required = true,
            min = 1,
        },
    })

    if IsMenuVisible then
        SetNuiFocusKeepInput(true)
    end

    if not input then
        return
    end

    local vehicleModel = input[1]
    local vehicleType = utils.getVehicleType(vehicleModel)

    if not vehicleType then
        return ui:notify({ type = 'error', text = 'Invalid vehicle model' })
    end

    local netId, err = lib.callback.await('admin:server:spawnVehicle', false, vehicleModel, vehicleType)
    if not netId then
        return ui:notify({ type = 'error', text = err or 'Something went wrong' })
    end

    lib.waitFor(function()
        if NetworkDoesNetworkIdExist(netId) and NetworkDoesEntityExistWithNetworkId(netId) then
            return true
        end
    end, 'failed to spawn admin vehicle', 5000)

    local vehicle = NetworkGetEntityFromNetworkId(netId)
    if vehicle == 0 then
        return
    end

    handleVehicleSpawn(vehicle)
end)

RegisterNUICallback('deleteVehicle', function(_, cb)
    local success = lib.callback.await('admin:server:deleteVehicle', false)

    if success then
        ui:notify({ type = 'success', text = 'Vehicle deleted' })
    end

    cb(1)
end)

RegisterNUICallback('carWipe', function(_, cb)
    local success, count = lib.callback.await('admin:server:carWipe', false)

    if success then
        ui:notify({ type = 'success', text = 'Deleted ' .. count .. ' vehicles' })
    end

    cb(1)
end)

---@param netId integer
RegisterNetEvent('admin:enterVehicle', function(netId)
    if type(netId) ~= 'number' then
        return
    end

    lib.waitFor(function()
        if NetworkDoesNetworkIdExist(netId) and NetworkDoesEntityExistWithNetworkId(netId) then
            return true
        end
    end, 'failed to spawn admin vehicle from command', 5000)

    local vehicle = NetworkGetEntityFromNetworkId(netId)
    if vehicle == 0 then
        return
    end

    handleVehicleSpawn(vehicle)
end)
