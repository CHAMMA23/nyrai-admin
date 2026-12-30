-- https://github.com/citizenfx/txAdmin/blob/d8c5515b5db2f0cf6dd1cd0edc1ec3b0ec1a1442/resource/menu/client/cl_player_ids.lua#L155

local ui = exports.ui

local DEFAULT_DISTANCE_CHECK = 150
local DEFAULT_VISIBLE_DISTANCE = 100.0

-- Variables
local isPlayerIdsEnabled = false
local playerGamerTags = {}
local distanceToCheck = DEFAULT_DISTANCE_CHECK

-- Game consts
local fivemGamerTagCompsEnum = {
    GamerName = 0,
    CrewTag = 1,
    HealthArmour = 2,
    BigText = 3,
    AudioIcon = 4,
    UsingMenu = 5,
    PassiveMode = 6,
    WantedStars = 7,
    Driver = 8,
    CoDriver = 9,
    Tagged = 12,
    GamerNameNearby = 13,
    Arrow = 14,
    Packages = 15,
    InvIfPedIsFollowing = 16,
    RankText = 17,
    Typing = 18,
}

--- Removes all cached tags
local function cleanAllGamerTags()
    for _, v in pairs(playerGamerTags) do
        if IsMpGamerTagActive(v.gamerTag) then
            RemoveMpGamerTag(v.gamerTag)
        end
    end

    playerGamerTags = {}
end

--- Draws a single gamer tag (fivem)
local function setGamerTagFivem(targetTag, pid)
    -- Setup name
    SetMpGamerTagVisibility(targetTag, fivemGamerTagCompsEnum.GamerName, 1)

    -- Setup Health
    SetMpGamerTagHealthBarColor(targetTag, 129)
    SetMpGamerTagAlpha(targetTag, fivemGamerTagCompsEnum.HealthArmour, 255)
    SetMpGamerTagVisibility(targetTag, fivemGamerTagCompsEnum.HealthArmour, 1)

    -- Setup AudioIcon
    SetMpGamerTagAlpha(targetTag, fivemGamerTagCompsEnum.AudioIcon, 255)
    if NetworkIsPlayerTalking(pid) then
        SetMpGamerTagVisibility(targetTag, fivemGamerTagCompsEnum.AudioIcon, true)
        SetMpGamerTagColour(targetTag, fivemGamerTagCompsEnum.AudioIcon, 12) --HUD_COLOUR_YELLOW
        SetMpGamerTagColour(targetTag, fivemGamerTagCompsEnum.GamerName, 12) --HUD_COLOUR_YELLOW
    else
        SetMpGamerTagVisibility(targetTag, fivemGamerTagCompsEnum.AudioIcon, false)
        SetMpGamerTagColour(targetTag, fivemGamerTagCompsEnum.AudioIcon, 0)
        SetMpGamerTagColour(targetTag, fivemGamerTagCompsEnum.GamerName, 0)
    end
end

--- Clears a single gamer tag (fivem)
local function clearGamerTagFivem(targetTag)
    -- Cleanup name
    SetMpGamerTagVisibility(targetTag, fivemGamerTagCompsEnum.GamerName, 0)
    -- Cleanup Health
    SetMpGamerTagVisibility(targetTag, fivemGamerTagCompsEnum.HealthArmour, 0)
    -- Cleanup AudioIcon
    SetMpGamerTagVisibility(targetTag, fivemGamerTagCompsEnum.AudioIcon, 0)
end

--- Loops through every player, checks distance and draws or hides the tag
local function showGamerTags()
    local curCoords = IsSpectating() and GetFinalRenderedCamCoord() or GetEntityCoords(cache.ped)
    -- Per infinity this will only return players within 300m
    local allActivePlayers = GetActivePlayers()
    local seen = {}

    for _, pid in ipairs(allActivePlayers) do
        seen[pid] = true
        -- Resolving player
        local targetPed = GetPlayerPed(pid)
        if not targetPed or targetPed == 0 then
            goto continue
        end

        -- If we have not yet indexed this player or their tag has somehow dissapeared (pause, etc)
        if
            not playerGamerTags[pid]
            or playerGamerTags[pid].ped ~= targetPed --ped can change if it leaves the networked area and back
            or not IsMpGamerTagActive(playerGamerTags[pid].gamerTag)
        then
            local targetId = GetPlayerServerId(pid)
            local targetState = Player(targetId).state

            if targetState.userId and targetState.username then
                local playerName = string.sub(targetState.username, 1, 75)
                local playerStr = '[' .. targetId .. ']' .. ' ' .. playerName

                local previous = playerGamerTags[pid]
                if previous then
                    RemoveMpGamerTag(previous.gamerTag)
                end
                playerGamerTags[pid] = {
                    gamerTag = CreateFakeMpGamerTag(targetPed, playerStr, false, false, 0),
                    ped = targetPed,
                }
            end
        end

        local tagEntry = playerGamerTags[pid]
        if not tagEntry or not tagEntry.gamerTag then
            goto continue
        end

        local targetTag = tagEntry.gamerTag

        -- Distance Check
        local targetPedCoords = GetEntityCoords(targetPed)
        if #(targetPedCoords - curCoords) <= distanceToCheck then
            setGamerTagFivem(targetTag, pid)
        else
            clearGamerTagFivem(targetTag)
        end

        ::continue::
    end
    for pid, entry in pairs(playerGamerTags) do
        if not seen[pid] then
            RemoveMpGamerTag(entry.gamerTag)
            playerGamerTags[pid] = nil
        end
    end
end

--- Starts the gamer tag thread
--- Increasing/decreasing the delay realistically only reflects on the
--- delay for the VOIP indicator icon, 250 is fine
local function createGamerTagThread()
    CreateThread(function()
        while isPlayerIdsEnabled do
            showGamerTags()
            Wait(250)
        end

        -- Remove all gamer tags and clear out active table
        cleanAllGamerTags()
    end)
end

--- Sends perms request to the server to enable player ids
local function togglePlayerIDsHandler()
    local enabled = not isPlayerIdsEnabled

    local success, err = lib.callback.await('admin:server:showPlayerIDs', false, enabled)
    if not success then
        return ui:notify({ type = 'error', text = err or 'Something went wrong' })
    end

    ToggleShowPlayerIDs(enabled, true)
end

---Function to enable or disable the player ids
---@param enabled boolean
---@param showNotification boolean
---@param distanceOverride number?
function ToggleShowPlayerIDs(enabled, showNotification, distanceOverride)
    isPlayerIdsEnabled = enabled

    if not enabled or not distanceOverride then
        distanceToCheck = DEFAULT_DISTANCE_CHECK
        SetMpGamerTagsVisibleDistance(DEFAULT_VISIBLE_DISTANCE)
    else
        distanceToCheck = distanceOverride
        SetMpGamerTagsVisibleDistance(distanceOverride)
    end

    local snackMessage
    if isPlayerIdsEnabled then
        snackMessage = locale('nametags_enabled')
        createGamerTagThread()
    else
        snackMessage = locale('nametags_disabled')
    end

    if showNotification then
        ui:notify({
            type = 'success',
            text = snackMessage,
        })
    end
end

---@param resource string
AddEventHandler('onResourceStop', function(resource)
    if resource ~= cache.resource then
        return
    end

    cleanAllGamerTags()
end)

lib.addKeybind({
    name = 'nametags',
    description = 'Toggle admin nametags',
    onPressed = function()
        if not DoesPlayerHavePerm('admin.nametags') then
            return
        end

        togglePlayerIDsHandler()
    end,
})

SetMpGamerTagsUseVehicleBehavior(false)

