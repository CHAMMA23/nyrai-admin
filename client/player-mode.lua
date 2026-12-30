-- https://github.com/citizenfx/txAdmin/blob/master/resource/menu/client/cl_player_mode.lua

local core = exports.core

local adminGodMode = false
local noClipEnabled = false
local noClipDisabled = false

---@param enabled boolean
local function toggleGodMode(enabled)
    adminGodMode = enabled
    SetEntityInvincible(cache.ped, enabled)
end

-- Calculated in python using sklearn.linear_model.LinearRegression with the points:
-- H: 10, F: 20
-- H: 150, F: 250
local function getFallImpulse(H)
    local coefficient = 1.6428571428571428
    local intercept = 3.5714285714285836
    return coefficient * H + intercept
end

-- NOTE: this depends on toggleGodMode(false) running _first_ before disabling noclip
local function disableRagdollingWhileFall()
    CreateThread(function()
        -- Check if ped is too close to the ground
        local pedHeight = GetEntityHeightAboveGround(cache.ped)
        if pedHeight == nil or pedHeight < 4.0 then
            lib.print.debug('Ped is too close to the ground, returning')
            return
        end

        -- Disable ragdolling
        SetEntityInvincible(cache.ped, true)
        SetPlayerFallDistance(cache.playerId, 9000.0)

        -- Fall from big heights take forever, so force the ped down
        -- Note, force is clamped to -250.0 by the engine
        -- Note2, this needs to be applied before the fall starts
        local downForce = getFallImpulse(pedHeight)
        local force = vec3(0.0, 0.0, -downForce)
        local offset = vec3(0.0, 0.0, 0.0)

        ApplyForceToEntity(
            cache.ped,
            3, --MaxForceRot2
            force.x,
            force.y,
            force.z, --force
            offset.x,
            offset.y,
            offset.z, --offset
            0, --boneIndex
            true, --isDirectionRel
            true, --ignoreUpVec
            true, --isForceRel
            false, --p12
            true --p13
        )
        lib.print.debug('Ped should fall, applying down force:', downForce)

        --Await for ped to start falling for up to 1 second
        --If it doesn't, asume that it is not going to fall and return
        local fallAwaitLimit = 1000
        local fallAwaitStep = 25
        local fallAwaitElapsed = 0
        while not IsPedFalling(cache.ped) do
            if fallAwaitElapsed >= fallAwaitLimit then
                lib.print.debug('Ped did not fall, returning')
                SetEntityInvincible(cache.ped, false)
                SetPlayerFallDistance(cache.playerId, -1)
                return
            end
            fallAwaitElapsed += fallAwaitStep
            Wait(fallAwaitStep)
        end
        lib.print.debug('Ped is falling, disabling ragdolling')

        -- Wait until ped stops falling
        repeat
            Wait(50)
        until not IsPedFalling(cache.ped)
        lib.print.debug('Ped stopped falling, re-enabling ragdolling')

        -- Re-enable ragdolling
        Wait(750) --Probably not needed, but just in case
        lib.print.debug('Re-enabling ragdolling')
        SetEntityInvincible(cache.ped, false)
        SetPlayerFallDistance(cache.playerId, -1)
    end)
end

local freecamVeh = 0
local setLocallyInvisibleFunc = SetEntityLocallyInvisible

---@param enabled boolean
local function toggleFreecam(enabled)
    noClipEnabled = enabled

    SetEntityVisible(cache.ped, not enabled, false)
    SetEntityInvincible(cache.ped, enabled)
    FreezeEntityPosition(cache.ped, enabled)

    if enabled then
        freecamVeh = GetVehiclePedIsIn(cache.ped, false)
        if freecamVeh > 0 then
            NetworkSetEntityInvisibleToNetwork(freecamVeh, true)
            SetEntityCollision(freecamVeh, false, false)
            SetEntityVisible(freecamVeh, false, false)
            FreezeEntityPosition(freecamVeh, true)
            SetVehicleCanBreak(freecamVeh, false)
            SetVehicleWheelsCanBreak(freecamVeh, false)
        end
    end

    local function enableNoClip()
        core:SetLastTpCoords(GetEntityCoords(cache.ped))

        SetFreecamActive(true)
        StartFreecamThread()

        CreateThread(function()
            while IsFreecamActive() do
                setLocallyInvisibleFunc(cache.ped)
                if freecamVeh > 0 then
                    if DoesEntityExist(freecamVeh) then
                        setLocallyInvisibleFunc(freecamVeh) -- only works for players in RedM, but to prevent errors.
                    else
                        freecamVeh = 0
                    end
                end
                Wait(0)
            end

            if freecamVeh > 0 and DoesEntityExist(freecamVeh) then
                local coords = GetEntityCoords(cache.ped)
                NetworkSetEntityInvisibleToNetwork(freecamVeh, false)
                SetEntityCoords(freecamVeh, coords[1], coords[2], coords[3], false, false, false, false)
                SetVehicleOnGroundProperly(freecamVeh)
                SetEntityCollision(freecamVeh, true, true)
                SetEntityVisible(freecamVeh, true, false)
                FreezeEntityPosition(freecamVeh, false)

                SetEntityAlpha(freecamVeh, 125, false)
                SetPedIntoVehicle(cache.ped, freecamVeh, -1)
                local persistVeh = freecamVeh --since freecamVeh is erased down below
                CreateThread(function()
                    Wait(2000)
                    ResetEntityAlpha(persistVeh)
                    SetVehicleCanBreak(persistVeh, true)
                    SetVehicleWheelsCanBreak(persistVeh, true)
                end)
            end
            freecamVeh = 0
        end)
    end

    local function disableNoClip()
        SetFreecamActive(false)
        SetGameplayCamRelativeHeading(0)
        if freecamVeh == 0 then
            disableRagdollingWhileFall()
        end
    end

    if not IsFreecamActive() and enabled then
        enableNoClip()
    end

    if IsFreecamActive() and not enabled then
        disableNoClip()
    end
end

---@param mode 'godmode' | 'noclip' | 'none'
local function askChangePlayerMode(mode)
    lib.print.debug('Requesting player mode change to ' .. mode)

    if mode ~= 'none' then
        if not lib.callback.await('admin:server:authorizePlayerMode', false, mode) then
            return
        end

        if mode == 'noclip' and noClipDisabled then
            return
        end
    end

    --FIXME: Refactor this file:
    -- * keep state of the current game mode in a var
    -- * when changing mode, disable the current mode
    -- * and only then enable the new mode
    -- * separate the noclip enable and disable functions
    -- * rename 'freecam' to 'noclip' in the code

    --NOTE: always do the toggleX(true) at the bottom to prevent
    --conflict with some other native like toggleGodMode(false) after toggleFreecam(true)
    --which disables the SetEntityInvincible(true)

    --FIXME: for now, always disable godmode before disabling noclip
    if mode == 'godmode' then
        toggleFreecam(false)
        toggleGodMode(true)
    elseif mode == 'noclip' then
        toggleGodMode(false)
        toggleFreecam(true)
    elseif mode == 'none' then
        toggleGodMode(false)
        toggleFreecam(false)
    end
end

RegisterNetEvent('admin:initPermissions', function(data)
    if type(data) ~= 'table' then
        return
    end
    if (noClipEnabled and not data['admin.noclip']) or (not noClipEnabled and not data['admin.godmode']) then
        -- Only reset modes this resource enabled; leave ordinary gameplay invulnerability alone.
        if noClipEnabled or adminGodMode then
            askChangePlayerMode('none')
        end
    end
end)

RegisterCommand('noclip', function()
    askChangePlayerMode(noClipEnabled and 'none' or 'noclip')
end, false)

CreateThread(function()
    TriggerEvent('chat:addSuggestion', '/noclip', 'Toggle staff noclip', {})
end)

lib.addKeybind({
    name = 'noclip',
    description = 'Toggle admin noclip',
    defaultKey = 'G',
    onPressed = function()
        askChangePlayerMode(noClipEnabled and 'none' or 'noclip')
    end,
})

---@param toggle boolean
exports('setNoClipDisabled', function(toggle)
    if noClipEnabled then
        askChangePlayerMode('none')
    end

    noClipDisabled = toggle
end)
