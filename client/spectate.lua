local core = exports.core

local isThreadRunning = false
---@type Source?
local spectatePlayerSrc = nil

local camera = 0
local intructionalScaleform = 0

local polarAngleDeg = 0
local azimuthAngleDeg = 90
local radius = -3.5

local lastRequestPositionTime = 0
---@type vector3?
local returnCoordinates = nil

local CONTROLS = {
    next = 187, --INPUT_FRONTEND_DOWN
    prev = 188, --INPUT_FRONTEND_UP
    exit = 194, --INPUT_FRONTEND_RRIGHT
}

local keysTable = {
    { 'Exit Spectate', CONTROLS.exit },
    { 'Previous Player', CONTROLS.prev },
    { 'Next Player', CONTROLS.next },
}

---@param playerSrc integer
local function getSpectatorPed(playerSrc)
    local playerIndex = GetPlayerFromServerId(playerSrc)
    if playerIndex >= 0 then
        return GetPlayerPed(playerIndex)
    end
    return 0
end

local function polar3DToWorld3D(entityPosition, inRadius, inPolarAngleDeg, inAzimuthAngleDeg)
    local polarAngleRad = math.rad(inPolarAngleDeg)
    local azimuthAngleRad = math.rad(inAzimuthAngleDeg)

    return vector3(
        entityPosition.x + inRadius * (math.sin(azimuthAngleRad) * math.cos(polarAngleRad)),
        entityPosition.y - inRadius * (math.sin(azimuthAngleRad) * math.sin(polarAngleRad)),
        entityPosition.z - inRadius * math.cos(azimuthAngleRad)
    )
end

---@param targetPed integer
local function runSpectatorCamera(targetPed)
    local coords = GetEntityCoords(targetPed)

    DisableControlAction(2, 15, true)
    DisableControlAction(2, 17, true)
    if IsControlPressed(2, 241) then
        radius = radius + 0.5
    end

    DisableControlAction(2, 14, true)
    DisableControlAction(2, 16, true)
    if IsControlPressed(2, 242) then
        radius = radius - 0.5
    end

    if radius > -1 then
        radius = -1
    end

    local xMagnitude = GetDisabledControlNormal(0, 1)
    local yMagnitude = GetDisabledControlNormal(0, 2)

    polarAngleDeg = polarAngleDeg + xMagnitude * 10
    if polarAngleDeg >= 360 then
        polarAngleDeg = 0
    end

    azimuthAngleDeg = azimuthAngleDeg - yMagnitude * 10
    if azimuthAngleDeg >= 360 then
        azimuthAngleDeg = 0
    end

    local nextCamLocation = polar3DToWorld3D(coords, radius, polarAngleDeg, azimuthAngleDeg)

    SetCamCoord(camera, nextCamLocation.x, nextCamLocation.y, nextCamLocation.z)
    PointCamAtEntity(camera, targetPed, 0.0, 0.0, 0.0, false)

    SetFocusPosAndVel(coords.x, coords.y, coords.z, 0.0, 0.0, 0.0)
    LockMinimapPosition(coords.x, coords.y)
    SetPlayerBlipPositionThisFrame(coords.x, coords.y)
end

local function stopSpectating()
    isThreadRunning = false
    spectatePlayerSrc = nil

    ClearFocus()
    UnlockMinimapPosition()

    if camera ~= 0 then
        SetCamActive(camera, false)
        RenderScriptCams(false, false, 0, false, false)
        DestroyCam(camera, false)
        camera = 0
    end

    local playerPed = PlayerPedId()
    SetEntityInvincible(playerPed, false)
    SetEntityVisible(playerPed, true, false)
    SetEntityCollision(playerPed, true, true)
    FreezeEntityPosition(playerPed, false)

    ToggleShowPlayerIDs(false, false, nil)

    TriggerServerEvent('admin:server:spectateEnd')

    core:TeleportToCoords(returnCoordinates)
end

exports('stopSpectating', stopSpectating)

---@param playerSrc Source
---@param isNext boolean
local function handlePlayerCycle(playerSrc, isNext)
    if IsMenuVisible or IsPauseMenuActive() then
        return
    end

    TriggerServerEvent('admin:server:spectateCycle', playerSrc, isNext)
end

local function checkExitBind()
    if IsControlJustPressed(0, CONTROLS.exit) then
        stopSpectating()
    end
end

---@param playerSrc Source
local function checkControl(playerSrc)
    if IsControlJustPressed(0, CONTROLS.next) then
        handlePlayerCycle(playerSrc, true)
    end

    if IsControlJustPressed(0, CONTROLS.prev) then
        handlePlayerCycle(playerSrc, false)
    end

    checkExitBind()
end

---@param targetCoords vector3
local function setFocusPosition(targetCoords)
    SetFocusPosAndVel(targetCoords.x, targetCoords.y, targetCoords.z, 0.0, 0.0, 0.0)
    SetCamCoord(camera, targetCoords.x, targetCoords.y, targetCoords.z)
    lastRequestPositionTime = GetGameTimer()
end

---@param playerSrc Source
local function tryFetchPosition(playerSrc)
    if GetGameTimer() - lastRequestPositionTime < 1000 then
        return
    end

    local targetCoords = lib.callback.await('admin:server:fetchPlayerPosition', false, playerSrc)
    if targetCoords then
        setFocusPosition(targetCoords)
    end
end

---@param vehicle integer
---@return boolean
local function isAnyPlayerNearbyToVehicle(vehicle)
    local vehicleCoords = GetEntityCoords(vehicle)

    for _, playerIndex in pairs(GetActivePlayers()) do
        local playerPed = GetPlayerPed(playerIndex)
        if playerPed ~= 0 then
            local playerCoords = GetEntityCoords(playerPed)
            local distance = #(playerCoords - vehicleCoords)
            if distance < 20.0 then
                return true
            end
        end
    end

    return false
end

local function tryCheckOwnershipHack()
    if GetConvarInt('admin_ownershipHackDisabled', 0) == 1 then
        return
    end

    for _, vehicle in pairs(GetGamePool('CVehicle')) do
        if
            NetworkGetEntityIsNetworked(vehicle)
            and NetworkHasControlOfEntity(vehicle)
            and isAnyPlayerNearbyToVehicle(vehicle)
        then
            local myCoords = GetEntityCoords(cache.ped)
            local camCoords = GetCamCoord(camera)

            SetCamCoord(camera, myCoords.x, myCoords.y, myCoords.z)

            lib.print.info(
                ('[Ownership Hack] Temporarily moving self out of scope to allow players to assume control of Vehicle %s, Net ID %s.'):format(
                    vehicle,
                    NetworkGetNetworkIdFromEntity(vehicle)
                )
            )

            while DoesEntityExist(vehicle) and isThreadRunning and spectatePlayerSrc do
                checkExitBind()
                Wait(0)
            end

            Wait(1000)

            lib.print.info('[Ownership Hack] Returning back to original position.')

            if camera ~= 0 then
                SetCamCoord(camera, camCoords.x, camCoords.y, camCoords.z)
            end

            break
        end
    end
end

local function runThread()
    if isThreadRunning then
        return
    end

    isThreadRunning = true

    while isThreadRunning and spectatePlayerSrc do
        DrawScaleformMovieFullscreen(intructionalScaleform, 255, 255, 255, 255, 0)

        local targetPed = getSpectatorPed(spectatePlayerSrc)

        if targetPed == 0 then
            tryFetchPosition(spectatePlayerSrc)
        else
            runSpectatorCamera(targetPed)
        end

        tryCheckOwnershipHack()

        checkControl(spectatePlayerSrc)

        Wait(0)
    end
end

RegisterNetEvent('admin:spectateStart', function(targetSrc, targetCoords)
    if camera == 0 then
        ToggleShowPlayerIDs(true, false, 250.0)

        returnCoordinates = GetEntityCoords(cache.ped)

        FreezeEntityPosition(cache.ped, true)
        SetEntityCollision(cache.ped, false, false)
        SetEntityVisible(cache.ped, false, false)
        SetEntityInvincible(cache.ped, true)

        local randomX = math.random(7500, 8900)
        local randomY = math.random(7500, 8900)

        local isNegative = math.random(1, 2) == 2
        if isNegative then
            randomX = -randomX
            randomY = -randomY
        end

        SetEntityCoordsNoOffset(cache.ped, randomX + 0.0, randomY + 0.0, 1000.0, false, false, false)

        camera = CreateCamWithParams(
            'DEFAULT_SCRIPTED_CAMERA',
            targetCoords.x,
            targetCoords.y,
            targetCoords.z,
            0.0,
            0.0,
            0.0,
            GetGameplayCamFov(),
            false,
            2
        )
        SetCamActive(camera, true)
        RenderScriptCams(true, false, 0, true, true)

        intructionalScaleform = MakeFivemInstructionalScaleform(keysTable)
    end

    spectatePlayerSrc = targetSrc
    setFocusPosition(targetCoords)

    runThread()
end)

---@return boolean
function IsSpectating()
    return spectatePlayerSrc ~= nil
end
