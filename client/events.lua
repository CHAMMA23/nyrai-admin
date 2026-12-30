local utils = require 'client.modules.utils'

local core = exports.core
local ui = exports.ui

---@param x number
---@param y number
---@param z number
RegisterNetEvent('admin:tpToCoords', function(x, y, z)
    if GetInvokingResource() then
        return
    end

    core:TeleportToCoords(vec3(x, y, z), true)
end)

RegisterNetEvent('admin:tpToWaypoint', function()
    if GetInvokingResource() then
        return
    end

    if not DoesPlayerHavePerm('command.tpm') then
        return ui:notify({ type = 'error', text = locale('no_perms') })
    end

    if not IsWaypointActive() then
        return ui:notify({ type = 'error', text = locale('no_waypoint_set') })
    end

    local waypoint = GetFirstBlipInfoId(GetWaypointBlipEnumId())
    local destCoords = GetBlipInfoIdCoord(waypoint)

    core:TeleportToCoords(vec3(destCoords.x, destCoords.y, 0), true)
end)

RegisterNetEvent('admin:tpBack', function()
    if GetInvokingResource() then
        return
    end

    if not DoesPlayerHavePerm('command.back') then
        return ui:notify({ type = 'error', text = locale('no_perms') })
    end

    local lastTpCoords = core:GetLastTpCoords()
    if not lastTpCoords then
        return ui:notify({ type = 'error', text = locale('no_saved_coords') })
    end

    core:TeleportToCoords(lastTpCoords, true)
end)

---@param groundZ? boolean
RegisterNetEvent('admin:copyCurrentCoords', function(groundZ)
    local coords = GetEntityCoords(cache.ped)
    local heading = GetEntityHeading(cache.ped)

    if groundZ then
        local _, ground_z = GetGroundZFor_3dCoord(coords.x, coords.y, coords.z, false)
        coords = vec3(coords.x, coords.y, ground_z)
    end

    local stringCoords = ('%.4f, %.4f, %.4f, %.4f'):format(coords.x, coords.y, coords.z, heading)

    lib.setClipboard(stringCoords)

    ui:notify({ type = 'success', text = locale('coords_copied') })
end)

---@param modelName string
lib.callback.register('admin:getVehicleType', function(modelName)
    return utils.getVehicleType(modelName)
end)

---@param coords vector3
lib.callback.register('admin:bringPlayer', function(coords)
    if type(coords) ~= 'vector3' then
        return false
    end

    core:TeleportToCoords(coords, true)
    ui:notify({ type = 'warning', duration = 5000, text = locale('teleported') })

    return true
end)
