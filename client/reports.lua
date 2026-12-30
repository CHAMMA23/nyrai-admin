local playerState = LocalPlayer.state

local ui = exports.ui

RegisterNetEvent('admin:openReportMenu', function()
    ui:setReportsMenuVisible(true)
end)

---@param data table
RegisterNetEvent('admin:addMyReport', function(data)
    ui:addMyReport(data)
end)

---@param data table
RegisterNetEvent('admin:addAdminReport', function(data)
    ui:notify({ type = 'error', text = 'A new report has been created' })
    ui:addAdminReport(data)
end)

---@param data table
RegisterNetEvent('admin:addMyReportMessage', function(data)
    ui:addMyReportMessage(data)

    if not ui:isReportsMenuVisible() then
        ui:notify({
            type = 'warning',
            duration = 3000,
            text = ('%s replied in your report, use /report to respond.'):format(
                data.message.username,
                data.reportId
            ),
        })
    end
end)

---@param data table
RegisterNetEvent('admin:addAdminReportMessage', function(data)
    ui:addAdminReportMessage(data)
end)

---@param data table
RegisterNetEvent('admin:markMyReportAsResolved', function(data)
    ui:markMyReportAsResolved(data)
end)

---@param data table
RegisterNetEvent('admin:markAdminReportAsResolved', function(data)
    ui:markAdminReportAsResolved(data)
end)

CreateThread(function()
    while not playerState.uisReady do
        Wait(0)
    end

    while not playerState.isLoaded do
        Wait(0)
    end

    local reports = lib.callback.await('admin:server:getAllMyReports', false)

    ui:setMyReports(reports)
end)
