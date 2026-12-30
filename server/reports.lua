-- NYRA-I admin: player reports and report conversations.
local core = exports.core
local Guard = require '@core.modules.guard'

local MAX_OPEN_REPORTS = 3

local function isReportStaff(src)
    return Admin.HasPermission(src, 'admin.reports')
end

local function eachStaff(fn)
    for _, id in ipairs(GetPlayers()) do
        local src = tonumber(id)
        if isReportStaff(src) then fn(src) end
    end
end

local function decodeMeta(raw)
    if not raw then return {} end
    local ok, decoded = pcall(json.decode, raw)
    return ok and type(decoded) == 'table' and decoded or {}
end

local function reportObject(row, messages)
    return {
        id = row.id,
        reason = row.reason,
        description = row.description or '',
        status = row.status == 'resolved' and 'Resolved' or 'Open',
        timestamp = tonumber(row.ts) or os.time(),
        createdBy = { userId = row.reporter_id, username = row.reporter_name or 'Player', avatar = core:GetAvatar(decodeMeta(row.reporter_meta)) },
        reported = row.reported ~= '' and { userId = row.reported_id, username = row.reported_name or 'Player' } or nil,
        resolvedBy = row.resolved_by and { username = row.resolved_by } or nil,
        messages = messages or {},
    }
end

local REPORT_SELECT = [[
    SELECT r.id, r.reason, r.description, r.status, r.reporter, r.reported, r.reporter_name, r.reported_name, r.resolved_by,
        UNIX_TIMESTAMP(r.created_at) AS ts, ru.id AS reporter_id, ru.metadata AS reporter_meta, tu.id AS reported_id
    FROM admin_reports r
    LEFT JOIN users ru ON ru.identifier = r.reporter
    LEFT JOIN users tu ON tu.identifier = r.reported
]]

local function messagesFor(reportId)
    local rows = MySQL.query.await([[SELECT m.author_name, m.is_staff, m.message, UNIX_TIMESTAMP(m.created_at) AS ts, u.metadata
        FROM admin_report_messages m LEFT JOIN users u ON u.identifier = m.author_identifier
        WHERE m.report_id = ? ORDER BY m.id ASC LIMIT 200]], { reportId }) or {}
    local list = {}
    for _, row in ipairs(rows) do
        list[#list + 1] = {
            username = row.author_name, avatar = core:GetAvatar(decodeMeta(row.metadata)), timestamp = tonumber(row.ts) or 0,
            text = row.message, tag = row.is_staff == 1 and { text = 'Staff', color = '#49C0D2' } or nil,
        }
    end
    return list
end

local function loadReport(id)
    return MySQL.single.await(REPORT_SELECT .. ' WHERE r.id = ?', { id })
end

lib.callback.register('admin:server:submitReport', function(source, data)
    if not Guard.rateLimit(source, 'submitReport', 1, 60000) then return false, 'You can submit one report per minute.' end
    data = type(data) == 'table' and data or {}
    local reporter = core:GetPlayer(source)
    if not reporter then return false, 'Player not loaded' end
    local reason = Guard.text(data.reason, 1, 64)
    local description = Guard.text(data.description, 1, 2000)
    if not reason or not description then return false, 'Please describe what happened.' end
    local open = tonumber(MySQL.scalar.await("SELECT COUNT(*) FROM admin_reports WHERE reporter = ? AND status = 'open'", { reporter.identifier })) or 0
    if open >= MAX_OPEN_REPORTS then return false, 'You already have several open reports. Please wait for staff.' end

    local reportedIdentifier, reportedName = '', nil
    if data.playerId ~= nil then
        local row = MySQL.single.await('SELECT identifier, username FROM users WHERE id = ?', { tonumber(data.playerId) or -1 })
        if not row then return false, 'Reported player not found.' end
        if row.identifier == reporter.identifier then return false, 'You cannot report yourself.' end
        reportedIdentifier, reportedName = row.identifier, row.username
    end

    local id = MySQL.insert.await('INSERT INTO admin_reports (reporter, reported, reason, description, status, reporter_name, reported_name) VALUES (?, ?, ?, ?, ?, ?, ?)', {
        reporter.identifier, reportedIdentifier, reason, description, 'open', reporter.username, reportedName,
    })
    if not id then return false, 'Unable to save your report.' end
    local report = reportObject(loadReport(id), {})
    TriggerClientEvent('admin:addMyReport', source, report)
    eachStaff(function(src) TriggerClientEvent('admin:addAdminReport', src, report) end)
    core:Log('INFO', ('Report #%s from %s: %s'):format(id, reporter.username, reason), source)
    return true
end)

lib.callback.register('admin:server:getAllMyReports', function(source)
    local player = core:GetPlayer(source)
    if not player then return {} end
    local rows = MySQL.query.await(REPORT_SELECT .. ' WHERE r.reporter = ? ORDER BY r.id DESC LIMIT 25', { player.identifier }) or {}
    local list = {}
    for _, row in ipairs(rows) do list[#list + 1] = reportObject(row, messagesFor(row.id)) end
    return list
end)

lib.callback.register('admin:server:getAllAdminReports', function(source)
    if not isReportStaff(source) then return {} end
    local rows = MySQL.query.await(REPORT_SELECT .. " ORDER BY (r.status = 'open') DESC, r.id DESC LIMIT 100") or {}
    local list = {}
    for _, row in ipairs(rows) do list[#list + 1] = reportObject(row) end
    return list
end)

lib.callback.register('admin:server:fetchReportMessages', function(source, reportId)
    if not isReportStaff(source) then return {} end
    return messagesFor(tonumber(reportId) or -1)
end)

local function addMessage(source, reportId, text, asStaff)
    local player = core:GetPlayer(source)
    local report = loadReport(tonumber(reportId) or -1)
    text = Guard.text(text, 1, 1000)
    if not player or not report or not text then return false end
    if report.status ~= 'open' then return false end
    if not asStaff and report.reporter ~= player.identifier then return false end
    MySQL.insert.await('INSERT INTO admin_report_messages (report_id, author_identifier, author_name, is_staff, message) VALUES (?, ?, ?, ?, ?)', {
        report.id, player.identifier, player.username, asStaff and 1 or 0, text,
    })
    local message = { username = player.username, avatar = core:GetAvatar(player), timestamp = os.time(), text = text, tag = asStaff and { text = 'Staff', color = '#49C0D2' } or nil }
    local payload = { reportId = report.id, message = message }
    local reporter = core:GetPlayerByIdentifier(report.reporter)
    if asStaff and reporter then TriggerClientEvent('admin:addMyReportMessage', reporter.source, payload) end
    eachStaff(function(src)
        if src ~= source then TriggerClientEvent('admin:addAdminReportMessage', src, payload) end
    end)
    return true
end

lib.callback.register('admin:server:sendAdminReportMessage', function(source, data)
    if not isReportStaff(source) then return false end
    if not Guard.rateLimit(source, 'reportMessage', 6, 5000) then return false end
    data = type(data) == 'table' and data or {}
    return addMessage(source, data.reportId, data.text, true)
end)

lib.callback.register('admin:server:sendReportMessage', function(source, data)
    if not Guard.rateLimit(source, 'reportMessage', 4, 5000) then return false end
    data = type(data) == 'table' and data or {}
    return addMessage(source, data.reportId, data.text, false)
end)

lib.callback.register('admin:server:markReportAsResolved', function(source, reportId)
    if not isReportStaff(source) then return false end
    local staff = core:GetPlayer(source)
    local report = loadReport(tonumber(reportId) or -1)
    if not staff or not report or report.status == 'resolved' then return false end
    MySQL.update.await("UPDATE admin_reports SET status = 'resolved', resolved_by = ?, resolved_at = CURRENT_TIMESTAMP WHERE id = ?", { staff.username, report.id })
    local resolvedBy = { username = staff.username, avatar = core:GetAvatar(staff), timestamp = os.time(), tag = Admin.StaffLabel(source) }
    local payload = { reportId = report.id, resolvedBy = resolvedBy }
    local reporter = core:GetPlayerByIdentifier(report.reporter)
    if reporter then TriggerClientEvent('admin:markMyReportAsResolved', reporter.source, payload) end
    eachStaff(function(src) TriggerClientEvent('admin:markAdminReportAsResolved', src, payload) end)
    core:Log('INFO', ('Report #%s resolved'):format(report.id), source)
    return true
end)
