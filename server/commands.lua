-- NYRA-I admin console & chat commands.
local core = exports.core

local function reply(source, text, kind)
    if source == 0 then
        print(('[admin] %s'):format(text))
    else
        TriggerClientEvent('uis:notify', source, { type = kind or 'inform', text = text })
    end
end

local function parseDuration(value)
    -- Accepts plain hours (legacy) or 30m / 12h / 7d / perm.
    if not value or value == 'perm' or value == '0' then return 0 end
    local amount, unit = tostring(value):match('^(%d+)([mhd]?)$')
    amount = tonumber(amount)
    if not amount then return nil end
    local scale = unit == 'm' and 60 or unit == 'd' and 86400 or 3600
    return amount * scale
end

RegisterCommand('kick', function(source, args)
    if not Admin.HasPermission(source, 'admin.kick') then return reply(source, 'You do not have permission.', 'error') end
    local target = Admin.ResolveOnline(args[1], true)
    if not target then return reply(source, 'Usage: /kick <server id> <reason>', 'error') end
    local ok, err = Admin.Kick(source, target, table.concat(args, ' ', 2))
    reply(source, ok and 'Player kicked.' or err, ok and 'success' or 'error')
end, false)

RegisterCommand('ban', function(source, args)
    if not Admin.HasPermission(source, 'admin.ban') then return reply(source, 'You do not have permission.', 'error') end
    local target, player = Admin.ResolveOnline(args[1], true)
    local seconds = parseDuration(args[2])
    if not target or not seconds then return reply(source, 'Usage: /ban <server id> <30m|12h|7d|perm> <reason>', 'error') end
    local ok, err = Admin.BanIdentifier(source, player.identifier, player.username, seconds, table.concat(args, ' ', 3), target)
    reply(source, ok and 'Player banned.' or err, ok and 'success' or 'error')
end, false)

RegisterCommand('unban', function(source, args)
    if not Admin.HasPermission(source, 'admin.ban') then return reply(source, 'You do not have permission.', 'error') end
    local userId = tonumber(args[1])
    local row = userId and MySQL.single.await('SELECT identifier, username FROM users WHERE id = ?', { userId })
    if not row then return reply(source, 'Usage: /unban <user id>', 'error') end
    local changed = MySQL.update.await('UPDATE admin_bans SET expire_time = UNIX_TIMESTAMP() WHERE identifier = ? AND (expire_time = 0 OR expire_time > UNIX_TIMESTAMP())', { row.identifier })
    core:Log('WARN', ('Unbanned %s'):format(row.username), source)
    reply(source, (changed or 0) > 0 and ('%s unbanned.'):format(row.username) or 'That player has no active ban.', 'success')
end, false)

RegisterCommand('refreshperms', function(source)
    if source == 0 then return end
    Admin.Refresh(source)
    TriggerClientEvent('gangclothing:refreshPermissions', source)
    reply(source, 'Permissions refreshed.', 'success')
end, false)

RegisterCommand('admin', function(source)
    if source == 0 or not Admin.HasPermission(source, 'admin.menu') then return end
    TriggerClientEvent('admin:openMenu', source)
end, false)

RegisterCommand('report', function(source)
    if source == 0 then return end
    TriggerClientEvent('admin:openReportMenu', source)
end, false)

RegisterCommand('tpm', function(source)
    if source == 0 or not Admin.HasPermission(source, 'command.tpm') then return end
    if Player(source).state.activityOwner and not Admin.HasPermission(source, 'nyra-i.admin') then
        return reply(source, 'Leave your activity first.', 'error')
    end
    TriggerClientEvent('admin:tpToWaypoint', source)
end, false)

RegisterCommand('back', function(source)
    if source == 0 or not Admin.HasPermission(source, 'command.back') then return end
    TriggerClientEvent('admin:tpBack', source)
end, false)

RegisterCommand('coords', function(source, args)
    if source == 0 or not Admin.HasPermission(source, 'command.coords') then return end
    TriggerClientEvent('admin:copyCurrentCoords', source, args[1] == 'ground')
end, false)

RegisterCommand('tp', function(source, args)
    if source == 0 or not Admin.HasPermission(source, 'admin.goto') then return end
    local x, y, z = tonumber(args[1]), tonumber(args[2]), tonumber(args[3])
    if not x or not y or not z then return reply(source, 'Usage: /tp <x> <y> <z>', 'error') end
    TriggerClientEvent('admin:tpToCoords', source, x, y, z)
end, false)

CreateThread(function()
    Wait(1000)
    TriggerClientEvent('chat:addSuggestion', -1, '/report', 'Open the report menu')
end)
