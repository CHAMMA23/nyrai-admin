-- NYRA-I admin: connected/disconnected player feeds and playtime tracking.
local core = exports.core

local MAX_HISTORY = 100
local disconnected = {} -- newest first
local known = {}        -- [src] = { userId, username, avatar, identifier }
local sessionStart = {} -- [src] = os.time()

function Admin.SessionStart(src) return sessionStart[src] end

local function notifyStaff(event, ...)
    for _, id in ipairs(GetPlayers()) do
        local src = tonumber(id)
        if Admin.HasPermission(src, 'admin.players') or Admin.HasPermission(src, 'admin.menu') then
            TriggerClientEvent(event, src, ...)
        end
    end
end

RegisterNetEvent('core:server:onPlayerLoadedInternal', function()
    local src = source
    SetTimeout(1000, function()
        local player = core:GetPlayer(src)
        if not player then return end
        sessionStart[src] = sessionStart[src] or os.time()
        known[src] = { userId = player.userId, username = player.username, avatar = core:GetAvatar(player), identifier = player.identifier }
        GlobalState.NvmAdminListingPlayers = #GetPlayers()
        local removed = {}
        for i = #disconnected, 1, -1 do
            if disconnected[i].userId == player.userId then
                removed[#removed + 1] = player.userId
                table.remove(disconnected, i)
            end
        end
        if #removed > 0 then notifyStaff('admin:removeDisconnected', removed) end
        notifyStaff('admin:playerJoined', Admin.PlayerRow(src, player))
    end)
end)

AddEventHandler('playerDropped', function(reason)
    local src = source
    local info = known[src]
    local started = sessionStart[src]
    known[src], sessionStart[src] = nil, nil
    if not info then return end
    if started then
        local seconds = math.max(0, os.time() - started)
        MySQL.update([[UPDATE users SET metadata = JSON_SET(COALESCE(NULLIF(metadata, ''), '{}'), '$.playtimeSeconds',
            COALESCE(JSON_EXTRACT(NULLIF(metadata, ''), '$.playtimeSeconds'), 0) + ?) WHERE identifier = ?]], { seconds, info.identifier })
    end
    local row = {
        userId = info.userId, source = src, username = info.username, avatar = info.avatar,
        identifier = info.identifier, reason = tostring(reason or 'Disconnected'):sub(1, 200),
        time = os.date('%H:%M:%S'), timestamp = os.time(),
    }
    table.insert(disconnected, 1, row)
    if #disconnected > MAX_HISTORY then table.remove(disconnected) end
    local public = {}
    for k, v in pairs(row) do if k ~= 'identifier' then public[k] = v end end
    notifyStaff('admin:playerDropped', info.userId, public)
    SetTimeout(250, function() GlobalState.NvmAdminListingPlayers = #GetPlayers() end)
end)

lib.callback.register('admin:server:getDisconnected', function(source)
    if not Admin.HasPermission(source, 'admin.players') and not Admin.HasPermission(source, 'admin.menu') then return {} end
    local list = {}
    for _, row in ipairs(disconnected) do
        list[#list + 1] = { userId = row.userId, source = row.source, username = row.username, avatar = row.avatar, reason = row.reason, time = row.time, timestamp = row.timestamp }
    end
    return list
end)

lib.callback.register('admin:server:getSelectedDisconnectedInfo', function(source, userId)
    if not Admin.HasPermission(source, 'admin.players') and not Admin.HasPermission(source, 'admin.menu') then return nil end
    userId = tonumber(userId)
    for _, row in ipairs(disconnected) do
        if row.userId == userId then
            local info = Admin.PlayerInfo(row.identifier, nil) or {}
            info.reason, info.username, info.userId, info.avatar = row.reason, row.username, row.userId, row.avatar
            return info
        end
    end
    return nil
end)

-- Players already online when the resource (re)starts.
CreateThread(function()
    Wait(2000)
    for _, id in ipairs(GetPlayers()) do
        local src = tonumber(id)
        local player = core:GetPlayer(src)
        if player then
            sessionStart[src] = os.time()
            known[src] = { userId = player.userId, username = player.username, avatar = core:GetAvatar(player), identifier = player.identifier }
        end
    end
    GlobalState.NvmAdminListingPlayers = #GetPlayers()
end)
