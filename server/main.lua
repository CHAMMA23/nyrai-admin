-- NYRA-I admin: permissions, staff labels and player moderation actions.
local core = exports.core
local Guard = require '@core.modules.guard'
local permConfig = require 'config.permissions'
local limits = require 'config.action-limits'

Admin = Admin or {}

---------------------------------------------------------------------------
-- Permissions
---------------------------------------------------------------------------

local PRESET_RANK = { special = 0, support = 1, moderator = 2, admin = 3, manager = 4 }
local PRESET_LABEL = {
    support = { text = 'Support', color = '#49C0D2' },
    moderator = { text = 'Moderator', color = '#3E9EFF' },
    admin = { text = 'Admin', color = '#F76B15' },
    manager = { text = 'Manager', color = '#E5484D' },
}

local ALL_PERMS = {}
for _, perms in pairs(permConfig.presets) do
    for _, perm in ipairs(perms) do ALL_PERMS[perm] = true end
end
for _, perm in ipairs({
    'admin.menu', 'admin.players', 'admin.reports', 'admin.staffchat', 'admin.spectate', 'admin.noclip', 'admin.godmode',
    'admin.teleport', 'admin.goto', 'admin.bring', 'admin.assist', 'admin.kick', 'admin.ban', 'admin.warn', 'admin.freeze',
    'admin.kill', 'admin.heal', 'admin.revive', 'admin.mute', 'admin.nametags', 'admin.vehicles', 'admin.carwipe',
    'admin.tournaments', 'command.tpm', 'command.back', 'command.coords', 'nyra-i.admin.override',
}) do
    ALL_PERMS[perm] = true
end

local function roleMap()
    local map = {}
    for roleId, preset in pairs(permConfig.roles or {}) do map[tostring(roleId)] = preset end
    local raw = GetConvar('nyra-i_adminDiscordRoles', '')
    if raw ~= '' then
        local ok, decoded = pcall(json.decode, raw)
        if ok and type(decoded) == 'table' then
            for roleId, preset in pairs(decoded) do
                if permConfig.presets[preset] then map[tostring(roleId)] = preset end
            end
        else
            print('^1[admin] nyra-i_adminDiscordRoles must be JSON like {"123456789012345678":"moderator"}^7')
        end
    end
    return map
end
local ROLE_MAP = roleMap()

local cache = {} -- [src] = { perms = {}, preset = string? }

local function compute(src)
    local perms, best = {}, nil
    local function grant(preset)
        for _, perm in ipairs(permConfig.presets[preset] or {}) do perms[perm] = true end
        if not best or (PRESET_RANK[preset] or 0) > (PRESET_RANK[best] or 0) then best = preset end
    end
    if IsPlayerAceAllowed(src, 'nyra-i.admin') then
        for perm in pairs(ALL_PERMS) do perms[perm] = true end
        perms['nyra-i.admin'], perms['nyra-i.manage'] = true, true
        best = 'manager'
    else
        for preset in pairs(permConfig.presets) do
            if IsPlayerAceAllowed(src, 'nyra-i.preset.' .. preset) then grant(preset) end
        end
        for perm in pairs(ALL_PERMS) do
            if IsPlayerAceAllowed(src, perm) then perms[perm] = true end
        end
        if GetResourceState('discord') == 'started' then
            local ok, roles = pcall(function() return exports.discord:GetPlayerRoles(src) end)
            if ok and type(roles) == 'table' then
                for roleId, preset in pairs(ROLE_MAP) do
                    if roles[roleId] then grant(preset) end
                end
            end
        end
        if perms['nyra-i.admin'] then
            for perm in pairs(ALL_PERMS) do perms[perm] = true end
        end
    end
    if not best and perms['admin.menu'] then best = 'support' end
    cache[src] = { perms = perms, preset = best, at = GetGameTimer() }
    return cache[src]
end

local function entry(src)
    local cached = cache[src]
    if not cached or GetGameTimer() - cached.at > 60000 then cached = compute(src) end
    return cached
end

function Admin.HasPermission(src, perm)
    if src == 0 then return true end
    if not src or GetPlayerPing(src) <= 0 then return false end
    local perms = entry(src).perms
    return perms['nyra-i.admin'] == true or perms[perm or 'admin.menu'] == true
end

function Admin.Rank(src)
    if src == 0 then return 99 end
    local e = entry(src)
    if e.perms['nyra-i.admin'] then return 4 end
    return e.preset and PRESET_RANK[e.preset] or -1
end

function Admin.StaffLabel(src)
    local e = entry(src)
    if not e.perms['admin.menu'] and not e.perms['nyra-i.admin'] then return nil end
    return PRESET_LABEL[e.preset or 'support']
end

local function countStaff()
    local n = 0
    for _, id in ipairs(GetPlayers()) do
        if Admin.HasPermission(tonumber(id), 'admin.menu') then n = n + 1 end
    end
    GlobalState.ActiveAdmins = n
    GlobalState.NvmAdminListingPlayers = #GetPlayers()
end

function Admin.SendPermissions(src)
    local perms = {}
    for perm in pairs(ALL_PERMS) do perms[perm] = Admin.HasPermission(src, perm) end
    TriggerClientEvent('admin:initPermissions', src, perms)
end

function Admin.Refresh(src)
    if GetResourceState('discord') == 'started' then
        pcall(function() exports.discord:RefreshPlayerRoles(src) end)
    end
    compute(src)
    Admin.SendPermissions(src)
    countStaff()
end

exports('HasPermission', Admin.HasPermission)
exports('GetStaffLabel', Admin.StaffLabel)
exports('IsStaff', function(src) return Admin.HasPermission(src, 'admin.menu') end)
exports('RefreshPermissions', Admin.Refresh)

RegisterNetEvent('admin:server:requestPermissions', function()
    local src = source
    if not Guard.rateLimit(src, 'adminPerms', 3, 10000) then return end
    compute(src)
    Admin.SendPermissions(src)
    countStaff()
end)

AddEventHandler('playerDropped', function()
    cache[source] = nil
    SetTimeout(500, countStaff)
end)

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------

local ACTIVITY_LABELS = { ranked = 'In ranked lobby', hopouts = 'In a match', gamemodes = 'In game modes', aimtraining = 'Aim training', sns = 'Shooting scenes', wars = 'In a war', lobby = 'In a custom lobby' }

function Admin.ActivityLabel(src)
    local activity = Player(src).state.activityOwner
    if not activity then
        local bucket = GetPlayerRoutingBucket(src)
        if bucket >= 2000 and bucket < 3000 then return 'In a match' end
        return 'Free roam'
    end
    return ACTIVITY_LABELS[activity] or activity
end

--- NUI player actions pass user ids; server ids are accepted as a fallback.
function Admin.ResolveOnline(target, preferSource)
    target = tonumber(target)
    if not target then return nil end
    if preferSource and GetPlayerPing(target) > 0 then
        local player = core:GetPlayer(target)
        if player then return target, player end
    end
    local player = core:GetPlayerByUserId(target)
    if player and GetPlayerPing(player.source) > 0 then return player.source, player end
    if GetPlayerPing(target) > 0 then
        player = core:GetPlayer(target)
        if player then return target, player end
    end
    return nil
end

local function actorName(src)
    if src == 0 then return 'Console' end
    local player = core:GetPlayer(src)
    return player and player.username or GetPlayerName(src) or 'Staff'
end

local function actorIdentifier(src)
    if src == 0 then return 'console' end
    local player = core:GetPlayer(src)
    return player and player.identifier or ('src:' .. src)
end

local function outranks(src, target)
    if src == 0 then return true end
    return Admin.Rank(src) > Admin.Rank(target)
end

local function record(identifier, action, reason, src)
    MySQL.insert('INSERT INTO admin_actions (identifier, action, reason, admin_identifier, admin_name) VALUES (?, ?, ?, ?, ?)', {
        identifier, action, reason, actorIdentifier(src), actorName(src),
    })
end

local recentActions = {} -- [actorIdentifier] = { kick = {times}, ban = {times} }

--- Enforces config/action-limits.lua. Exceeding it bans the staff member (abuse protection).
local function withinLimit(src, kind)
    if src == 0 or Admin.HasPermission(src, 'nyra-i.admin.override') then return true end
    local key = actorIdentifier(src)
    recentActions[key] = recentActions[key] or { kick = {}, ban = {} }
    local list = recentActions[key][kind]
    local now, window = os.time(), limits.windowSeconds or 60
    for i = #list, 1, -1 do
        if now - list[i] > window then table.remove(list, i) end
    end
    local max = kind == 'ban' and (limits.maxBans or 3) or (limits.maxKicks or 3)
    if #list >= max then
        local identifier = actorIdentifier(src)
        MySQL.insert.await('INSERT INTO admin_bans (identifier, reason, banned_by, expire_time) VALUES (?, ?, ?, 0)', {
            identifier, ('Automatic: exceeded %s %ss per %ss'):format(max, kind, window), 'System',
        })
        record(identifier, 'ban', 'Automatic staff action limit', 0)
        core:Log('ERROR', ('Staff %s exceeded the %s limit and was banned'):format(actorName(src), kind), src)
        DropPlayer(src, 'You were banned automatically for exceeding staff action limits.')
        return false
    end
    list[#list + 1] = now
    return true
end

local function deny(msg) return false, msg or 'You do not have permission.' end

local function lobbyPlayer(src, player)
    local state = Player(src).state
    local label = Admin.StaffLabel(src)
    return {
        userId = player.userId, source = src, username = player.username, avatar = core:GetAvatar(player),
        activity = Admin.ActivityLabel(src), role = label and label.text or 'Player', ping = GetPlayerPing(src),
        isDead = state.isDead == true,
    }
end
Admin.PlayerRow = lobbyPlayer

---------------------------------------------------------------------------
-- Listing and info
---------------------------------------------------------------------------

lib.callback.register('admin:server:getConnected', function(source)
    if not Admin.HasPermission(source, 'admin.players') and not Admin.HasPermission(source, 'admin.menu') then return nil, 'You do not have permission.' end
    local list = {}
    for _, id in ipairs(GetPlayers()) do
        local src = tonumber(id)
        local player = core:GetPlayer(src)
        if player then list[#list + 1] = lobbyPlayer(src, player) end
    end
    return list
end)

local function history(identifier, action)
    local rows = MySQL.query.await('SELECT reason, admin_name, UNIX_TIMESTAMP(created_at) AS ts FROM admin_actions WHERE identifier = ? AND action = ? ORDER BY id DESC LIMIT 25', { identifier, action }) or {}
    local list = {}
    for _, row in ipairs(rows) do list[#list + 1] = { timestamp = (tonumber(row.ts) or 0) * 1000, adminUsername = row.admin_name, reason = row.reason } end
    return list
end

function Admin.PlayerInfo(identifier, src)
    local row = MySQL.single.await('SELECT id, username, metadata, UNIX_TIMESTAMP(created_at) AS created FROM users WHERE identifier = ?', { identifier })
    if not row then return nil end
    local meta = {}
    if row.metadata then
        local ok, decoded = pcall(json.decode, row.metadata)
        meta = ok and type(decoded) == 'table' and decoded or {}
    end
    local groups = {}
    if src then
        local label = Admin.StaffLabel(src)
        if label then groups[#groups + 1] = { name = 'staff', label = label.text, type = 'staff', color = label.color } end
        local gang = Player(src).state.gang
        if type(gang) == 'table' then groups[#groups + 1] = { name = 'gang:' .. tostring(gang.name), label = gang.label or gang.tag or gang.name, type = 'gang', color = gang.color } end
    end
    local discordId
    if src and GetResourceState('discord') == 'started' then
        local ok, id = pcall(function() return exports.discord:GetDiscordId(src) end)
        discordId = ok and id or nil
    end
    local bans = MySQL.query.await('SELECT reason, banned_by, UNIX_TIMESTAMP(created_at) AS ts FROM admin_bans WHERE identifier = ? ORDER BY id DESC LIMIT 25', { identifier }) or {}
    local banHistory = {}
    for _, ban in ipairs(bans) do banHistory[#banHistory + 1] = { timestamp = (tonumber(ban.ts) or 0) * 1000, adminUsername = ban.banned_by, reason = ban.reason } end
    local sessionStart = src and Admin.SessionStart and Admin.SessionStart(src) or nil
    return {
        userId = row.id, username = row.username,
        groups = groups,
        playtimeSeconds = (tonumber(meta.playtimeSeconds) or 0) + (sessionStart and (os.time() - sessionStart) or 0),
        accountCreatedAt = (tonumber(row.created) or 0) * 1000,
        discord = discordId and { id = tostring(discordId), username = meta.discordUsername or tostring(discordId) } or nil,
        banHistory = banHistory, kickHistory = history(identifier, 'kick'), warningHistory = history(identifier, 'warn'),
        ping = src and GetPlayerPing(src) or 0,
    }
end

lib.callback.register('admin:server:getSelectedPlayerInfo', function(source, target)
    if not Admin.HasPermission(source, 'admin.players') and not Admin.HasPermission(source, 'admin.menu') then return nil end
    local src, player = Admin.ResolveOnline(target)
    if not src then return nil end
    return Admin.PlayerInfo(player.identifier, src)
end)

---------------------------------------------------------------------------
-- Player actions
---------------------------------------------------------------------------

local function coordsOf(src)
    local ped = GetPlayerPed(src)
    return ped ~= 0 and DoesEntityExist(ped) and GetEntityCoords(ped) or nil
end

lib.callback.register('admin:server:gotoPlayer', function(source, target)
    if not Admin.HasPermission(source, 'admin.goto') then return deny() end
    local src, player = Admin.ResolveOnline(target)
    if not src or src == source then return false, 'Player not found.' end
    local coords = coordsOf(src)
    if not coords then return false, 'Player not found.' end
    core:SetPlayerRoutingBucket(source, GetPlayerRoutingBucket(src))
    TriggerClientEvent('admin:tpToCoords', source, coords.x, coords.y, coords.z)
    core:Log('INFO', ('Staff teleported to %s'):format(player.username), source)
    return true, ('Teleported to %s'):format(player.username)
end)

lib.callback.register('admin:server:bringPlayer', function(source, target)
    if not Admin.HasPermission(source, 'admin.bring') then return deny() end
    local src, player = Admin.ResolveOnline(target)
    if not src or src == source then return false, 'Player not found.' end
    if Player(src).state.activityOwner and not Admin.HasPermission(source, 'nyra-i.admin') then
        return false, 'That player is in an activity. Ask them to /leave first.'
    end
    local coords = coordsOf(source)
    if not coords then return false, 'Unable to read your position.' end
    core:SetPlayerRoutingBucket(src, GetPlayerRoutingBucket(source))
    CreateThread(function() pcall(lib.callback.await, 'admin:bringPlayer', src, coords) end)
    core:Log('INFO', ('Staff brought %s'):format(player.username), source)
    return true, ('Brought %s'):format(player.username)
end)

lib.callback.register('admin:server:assistPlayer', function(source, target)
    if not Admin.HasPermission(source, 'admin.assist') then return deny() end
    local src, player = Admin.ResolveOnline(target)
    if not src or src == source then return false, 'Player not found.' end
    local coords = coordsOf(src)
    if not coords then return false, 'Player not found.' end
    core:SetPlayerRoutingBucket(source, GetPlayerRoutingBucket(src))
    TriggerClientEvent('admin:tpToCoords', source, coords.x, coords.y, coords.z)
    TriggerClientEvent('uis:notify', src, { type = 'inform', text = ('%s from staff is here to help you.'):format(actorName(source)) })
    return true, ('Assisting %s'):format(player.username)
end)

lib.callback.register('admin:server:revivePlayer', function(source, target)
    if not Admin.HasPermission(source, 'admin.revive') then return deny() end
    local src, player = Admin.ResolveOnline(target)
    if not src then return false, 'Player not found.' end
    TriggerClientEvent('core:client:revive', src)
    core:Log('INFO', ('Staff revived %s'):format(player.username), source)
    return true, ('Revived %s'):format(player.username)
end)

lib.callback.register('admin:server:healPlayer', function(source, target)
    if not Admin.HasPermission(source, 'admin.heal') then return deny() end
    local src, player = Admin.ResolveOnline(target)
    if not src then return false, 'Player not found.' end
    TriggerClientEvent('core:client:recover', src, 'health')
    TriggerClientEvent('core:client:recover', src, 'armour')
    return true, ('Healed %s'):format(player.username)
end)

lib.callback.register('admin:server:freezePlayer', function(source, target)
    if not Admin.HasPermission(source, 'admin.freeze') then return deny() end
    local src, player = Admin.ResolveOnline(target)
    if not src or src == source then return false, 'Player not found.' end
    if not outranks(source, src) then return false, 'You cannot freeze this staff member.' end
    local frozen = not Player(src).state.adminFrozen
    Player(src).state:set('adminFrozen', frozen, true)
    core:Log('WARN', ('Staff %s %s'):format(frozen and 'froze' or 'unfroze', player.username), source)
    return true, ('%s %s'):format(player.username, frozen and 'frozen' or 'unfrozen')
end)

lib.callback.register('admin:server:killPlayer', function(source, target)
    if not Admin.HasPermission(source, 'admin.kill') then return deny() end
    local src, player = Admin.ResolveOnline(target)
    if not src then return false, 'Player not found.' end
    if not outranks(source, src) then return false, 'You cannot kill this staff member.' end
    TriggerClientEvent('core:client:applyHeadshotKill', src, source)
    core:Log('WARN', ('Staff killed %s'):format(player.username), source)
    return true, ('Killed %s'):format(player.username)
end)

function Admin.Kick(source, src, reason)
    local player = core:GetPlayer(src)
    if not player then return false, 'Player not found.' end
    if src == source then return false, 'You cannot kick yourself.' end
    if not outranks(source, src) then return false, 'You cannot kick this staff member.' end
    if not withinLimit(source, 'kick') then return false, 'Action limit exceeded.' end
    reason = Guard.text(reason, 1, 250) or 'Kicked by staff'
    record(player.identifier, 'kick', reason, source)
    core:Log('WARN', ('%s kicked %s: %s'):format(actorName(source), player.username, reason), source)
    DropPlayer(src, ('[Kicked by %s] %s'):format(actorName(source), reason))
    return true
end

--- seconds = 0 bans permanently.
function Admin.BanIdentifier(source, identifier, username, seconds, reason, onlineSrc)
    if onlineSrc and onlineSrc == source then return false, 'You cannot ban yourself.' end
    if onlineSrc and not outranks(source, onlineSrc) then return false, 'You cannot ban this staff member.' end
    if not withinLimit(source, 'ban') then return false, 'Action limit exceeded.' end
    seconds = math.max(0, math.floor(tonumber(seconds) or 0))
    reason = Guard.text(reason, 1, 250) or 'Rule violation'
    local expire = seconds > 0 and (os.time() + seconds) or 0
    MySQL.insert.await('INSERT INTO admin_bans (identifier, reason, banned_by, expire_time) VALUES (?, ?, ?, ?)', { identifier, reason, actorName(source), expire })
    core:Log('ERROR', ('%s banned %s (%s): %s'):format(actorName(source), username or identifier, seconds > 0 and (seconds .. 's') or 'permanent', reason), source)
    if onlineSrc then DropPlayer(onlineSrc, ('[Banned] %s'):format(reason)) end
    return true
end

lib.callback.register('admin:server:kickPlayer', function(source, data)
    if not Admin.HasPermission(source, 'admin.kick') then return deny() end
    data = type(data) == 'table' and data or {}
    local src = Admin.ResolveOnline(data.target)
    if not src then return false, 'Player not found.' end
    return Admin.Kick(source, src, data.reason)
end)

lib.callback.register('admin:server:banPlayer', function(source, data)
    if not Admin.HasPermission(source, 'admin.ban') then return deny() end
    data = type(data) == 'table' and data or {}
    if data.isOffline then
        local row = MySQL.single.await('SELECT identifier, username FROM users WHERE id = ?', { tonumber(data.target) or -1 })
        if not row then return false, 'Player not found.' end
        local online = core:GetPlayerByIdentifier(row.identifier)
        return Admin.BanIdentifier(source, row.identifier, row.username, data.seconds, data.reason, online and online.source or nil)
    end
    local src, player = Admin.ResolveOnline(data.target, true)
    if not src then return false, 'Player not found.' end
    return Admin.BanIdentifier(source, player.identifier, player.username, data.seconds, data.reason, src)
end)

lib.callback.register('admin:server:warnPlayer', function(source, data)
    if not Admin.HasPermission(source, 'admin.warn') then return false end
    data = type(data) == 'table' and data or {}
    local src, player = Admin.ResolveOnline(data.target)
    if not src then return false end
    local reason = Guard.text(data.reason, 1, 250)
    if not reason then return false end
    record(player.identifier, 'warn', reason, source)
    TriggerClientEvent('admin:warnPlayer', src, reason, actorName(source))
    core:Log('WARN', ('%s warned %s: %s'):format(actorName(source), player.username, reason), source)
    return true
end)

---------------------------------------------------------------------------
-- Staff chat
---------------------------------------------------------------------------

local function staffMessage(player, src, message, ts)
    local label = src and Admin.StaffLabel(src)
    return { message = message, username = player.username, avatar = core:GetAvatar(player), timestamp = ts or os.time(), tag = label }
end

lib.callback.register('admin:server:sendStaffChatMessage', function(source, message)
    if not Admin.HasPermission(source, 'admin.staffchat') then return false end
    if not Guard.rateLimit(source, 'staffChat', 5, 5000) then return false end
    message = Guard.text(message, 1, 500)
    local player = core:GetPlayer(source)
    if not message or not player then return false end
    MySQL.insert('INSERT INTO admin_staff_chat (identifier, username, message) VALUES (?, ?, ?)', { player.identifier, player.username, message })
    local payload = staffMessage(player, source, message)
    for _, id in ipairs(GetPlayers()) do
        local src = tonumber(id)
        if src ~= source and Admin.HasPermission(src, 'admin.staffchat') then TriggerClientEvent('admin:addStaffChatMessage', src, payload) end
    end
    return true
end)

lib.callback.register('admin:server:getAllStaffChatHistory', function(source)
    if not Admin.HasPermission(source, 'admin.staffchat') then return {} end
    local rows = MySQL.query.await([[SELECT c.username, c.message, UNIX_TIMESTAMP(c.created_at) AS ts, u.metadata FROM admin_staff_chat c
        LEFT JOIN users u ON u.identifier = c.identifier ORDER BY c.id DESC LIMIT 100]]) or {}
    local list = {}
    for i = #rows, 1, -1 do
        local row = rows[i]
        local meta = {}
        if row.metadata then
            local ok, decoded = pcall(json.decode, row.metadata)
            meta = ok and type(decoded) == 'table' and decoded or {}
        end
        list[#list + 1] = { message = row.message, username = row.username, avatar = core:GetAvatar(meta), timestamp = tonumber(row.ts) or 0 }
    end
    return list
end)

---------------------------------------------------------------------------
-- Self options, modes, ids
---------------------------------------------------------------------------

lib.callback.register('admin:server:showPlayerIDs', function(source)
    if not Admin.HasPermission(source, 'admin.nametags') then return false, 'You do not have permission.' end
    return true
end)

local MODE_PERMS = { noclip = 'admin.noclip', godmode = 'admin.godmode' }
lib.callback.register('admin:server:authorizePlayerMode', function(source, mode)
    local perm = MODE_PERMS[mode]
    if not perm then return false end
    if not Admin.HasPermission(source, perm) then return false end
    -- Competitive activities stay fair: no noclip/godmode inside matches.
    if Player(source).state.activityOwner and not Admin.HasPermission(source, 'nyra-i.admin') then
        TriggerClientEvent('uis:notify', source, { type = 'error', text = 'Leave your activity before using staff modes.' })
        return false
    end
    core:Log('INFO', ('Staff enabled %s'):format(mode), source)
    return true
end)

lib.callback.register('admin:server:selfHeal', function(source)
    if not Admin.HasPermission(source, 'admin.heal') then return deny() end
    TriggerClientEvent('core:client:recover', source, 'health')
    return true, 'Healed'
end)

lib.callback.register('admin:server:selfArmor', function(source)
    if not Admin.HasPermission(source, 'admin.heal') then return deny() end
    TriggerClientEvent('core:client:recover', source, 'armour')
    return true, 'Armour applied'
end)

lib.callback.register('admin:server:selfRevive', function(source)
    if not Admin.HasPermission(source, 'admin.revive') then return deny() end
    TriggerClientEvent('core:client:revive', source)
    return true, 'Revived'
end)

---------------------------------------------------------------------------
-- Vehicles
---------------------------------------------------------------------------

local VEHICLE_TYPES = { automobile = true, bike = true, boat = true, heli = true, plane = true, submarine = true, trailer = true, train = true }
local spawnedBy = {} -- [src] = entity

lib.callback.register('admin:server:spawnVehicle', function(source, model, vehicleType)
    if not Admin.HasPermission(source, 'admin.vehicles') then return deny() end
    if not Guard.rateLimit(source, 'adminVehicle', 3, 5000) then return false, 'Please wait a moment.' end
    if type(model) ~= 'string' or #model > 32 or not model:match('^[%w_]+$') then return false, 'Invalid vehicle model' end
    if not VEHICLE_TYPES[vehicleType] then return false, 'Invalid vehicle type' end
    if Player(source).state.activityOwner and not Admin.HasPermission(source, 'nyra-i.admin') then return false, 'Leave your activity first.' end
    local ped = GetPlayerPed(source)
    local coords, heading = GetEntityCoords(ped), GetEntityHeading(ped)
    if spawnedBy[source] and DoesEntityExist(spawnedBy[source]) then DeleteEntity(spawnedBy[source]) end
    local vehicle = CreateVehicleServerSetter(joaat(model), vehicleType, coords.x, coords.y, coords.z + 0.5, heading)
    local timeout = GetGameTimer() + 3000
    while not DoesEntityExist(vehicle) and GetGameTimer() < timeout do Wait(0) end
    if not DoesEntityExist(vehicle) then return false, 'The vehicle could not be created.' end
    SetEntityRoutingBucket(vehicle, GetPlayerRoutingBucket(source))
    spawnedBy[source] = vehicle
    core:Log('INFO', ('Staff spawned vehicle %s'):format(model), source)
    return NetworkGetNetworkIdFromEntity(vehicle)
end)

lib.callback.register('admin:server:deleteVehicle', function(source)
    if not Admin.HasPermission(source, 'admin.vehicles') and not Admin.HasPermission(source, 'admin.carwipe') then return false end
    local vehicle = GetVehiclePedIsIn(GetPlayerPed(source), false)
    if vehicle == 0 then vehicle = spawnedBy[source] or 0 end
    if vehicle == 0 or not DoesEntityExist(vehicle) then return false end
    DeleteEntity(vehicle)
    if spawnedBy[source] == vehicle then spawnedBy[source] = nil end
    return true
end)

lib.callback.register('admin:server:carWipe', function(source)
    if not Admin.HasPermission(source, 'admin.carwipe') then return false, 0 end
    if not Guard.rateLimit(source, 'carWipe', 1, 30000) then return false, 0 end
    local count = 0
    for _, vehicle in ipairs(GetAllVehicles()) do
        local bucket = GetEntityRoutingBucket(vehicle)
        local occupied = false
        for seat = -1, 6 do
            local ped = GetPedInVehicleSeat(vehicle, seat)
            if ped ~= 0 and IsPedAPlayer(ped) then occupied = true break end
        end
        -- Match vehicles (2000+) belong to running games and are left alone.
        if not occupied and bucket < 2000 and DoesEntityExist(vehicle) then
            DeleteEntity(vehicle)
            count = count + 1
        end
    end
    core:Log('WARN', ('Staff wiped %s vehicles'):format(count), source)
    TriggerClientEvent('uis:notify', -1, { type = 'inform', text = 'Unoccupied vehicles were cleared by staff.' })
    return true, count
end)

AddEventHandler('playerDropped', function()
    local src = source
    if spawnedBy[src] and DoesEntityExist(spawnedBy[src]) then DeleteEntity(spawnedBy[src]) end
    spawnedBy[src] = nil
end)

---------------------------------------------------------------------------
-- Spectate
---------------------------------------------------------------------------

local spectateReturn = {} -- [staff] = bucket

local function startSpectate(src, target)
    local ped = GetPlayerPed(target)
    if ped == 0 or not DoesEntityExist(ped) then return end
    if spectateReturn[src] == nil then spectateReturn[src] = GetPlayerRoutingBucket(src) end
    core:SetPlayerRoutingBucket(src, GetEntityRoutingBucket(ped))
    Player(src).state:set('adminSpectating', target, true)
    TriggerClientEvent('admin:spectateStart', src, target, GetEntityCoords(ped))
end

lib.callback.register('admin:server:fetchPlayerPosition', function(source, target)
    if not Admin.HasPermission(source, 'admin.spectate') then return nil end
    target = tonumber(target)
    if not target or GetPlayerPing(target) <= 0 then return nil end
    return coordsOf(target)
end)

RegisterNetEvent('admin:server:spectateStart', function(target)
    local src = source
    if not Admin.HasPermission(src, 'admin.spectate') then return end
    local targetSrc = Admin.ResolveOnline(target)
    if not targetSrc or targetSrc == src then return end
    startSpectate(src, targetSrc)
    core:Log('INFO', ('Staff started spectating %s'):format(GetPlayerName(targetSrc)), src)
end)

RegisterNetEvent('admin:server:spectateEnd', function()
    local src = source
    if spectateReturn[src] == nil then return end
    core:SetPlayerRoutingBucket(src, spectateReturn[src])
    spectateReturn[src] = nil
    Player(src).state:set('adminSpectating', nil, true)
end)

RegisterNetEvent('admin:server:spectateCycle', function(currentPlayerSrc, isNext)
    local src = source
    if not Admin.HasPermission(src, 'admin.spectate') then return end
    local players = {}
    for _, id in ipairs(GetPlayers()) do
        local p = tonumber(id)
        if p ~= src then players[#players + 1] = p end
    end
    if #players == 0 then return end
    table.sort(players)
    local index = 1
    for i, p in ipairs(players) do
        if p == tonumber(currentPlayerSrc) then index = i end
    end
    index = isNext and index + 1 or index - 1
    if index > #players then index = 1 elseif index < 1 then index = #players end
    startSpectate(src, players[index])
end)

AddEventHandler('playerDropped', function()
    spectateReturn[source] = nil
end)
