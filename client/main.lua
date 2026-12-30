local ui = exports.ui

local playerState = LocalPlayer.state

MenuPermissions = nil
IsMenuVisible = false

---@param enabled boolean
function SetMenuVisible(enabled)
    if not playerState.uisReady then
        return
    end

    ui:setAdminMenuVisible(enabled)
    IsMenuVisible = enabled
end

--- Used for local feedback and permission checks. Checks are still performed on the server.
---@param perm string The specific permission
---@return boolean
function DoesPlayerHavePerm(perm)
    if type(MenuPermissions) ~= 'table' then
        return false
    end

    if MenuPermissions[perm] == true then
        return true
    end

    return false
end

---@param data table
RegisterNetEvent('admin:initPermissions', function(data)
    if type(data) ~= 'table' then
        return
    end

    MenuPermissions = data
end)

lib.addKeybind({
    name = 'admin',
    description = 'Open admin menu',
    defaultKey = 'F11',
    onPressed = function()
        if not DoesPlayerHavePerm('admin.menu') then
            return
        end

        SetMenuVisible(true)
    end,
})

CreateThread(function()
    while not playerState.uisReady do
        Wait(0)
    end

    while not playerState.isLoaded do
        Wait(0)
    end

    local staffChatHistory = lib.callback.await('admin:server:getAllStaffChatHistory', false)

    ui:setStaffChatMessages(staffChatHistory)
end)

CreateThread(function()
    TriggerEvent('chat:addSuggestion', '/refreshperms', 'Refresh your Discord staff and clothing permissions')
end)
