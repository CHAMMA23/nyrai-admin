-- https://github.com/citizenfx/txAdmin/blob/d8c5515b5db2f0cf6dd1cd0edc1ec3b0ec1a1442/resource/menu/client/cl_instructional_ui.lua

-- =============================================
--  Logic to create scaleform/prompt instructions
-- =============================================

--- Generates a instructional scaleform
---@param keysTable table
---@return integer scaleform
function MakeFivemInstructionalScaleform(keysTable)
    local scaleform = RequestScaleformMovie('instructional_buttons')
    while not HasScaleformMovieLoaded(scaleform) do
        Wait(10)
    end
    BeginScaleformMovieMethod(scaleform, 'CLEAR_ALL')
    EndScaleformMovieMethod()

    BeginScaleformMovieMethod(scaleform, 'SET_CLEAR_SPACE')
    ScaleformMovieMethodAddParamInt(200)
    EndScaleformMovieMethod()

    for btnIndex, keyData in ipairs(keysTable) do
        local btn = GetControlInstructionalButton(0, keyData[2], true)

        BeginScaleformMovieMethod(scaleform, 'SET_DATA_SLOT')
        ScaleformMovieMethodAddParamInt(btnIndex - 1)
        ScaleformMovieMethodAddParamPlayerNameString(btn)
        BeginTextCommandScaleformString('STRING')
        AddTextComponentSubstringKeyboardDisplay(keyData[1])
        EndTextCommandScaleformString()
        EndScaleformMovieMethod()
    end

    BeginScaleformMovieMethod(scaleform, 'DRAW_INSTRUCTIONAL_BUTTONS')
    EndScaleformMovieMethod()

    BeginScaleformMovieMethod(scaleform, 'SET_BACKGROUND_COLOUR')
    ScaleformMovieMethodAddParamInt(0)
    ScaleformMovieMethodAddParamInt(0)
    ScaleformMovieMethodAddParamInt(0)
    ScaleformMovieMethodAddParamInt(80)
    EndScaleformMovieMethod()

    return scaleform
end

-- NOTE: previously for spectate we used to use keymappings where we
-- would then map a key to a command (ex `txAdmin:menu:specNextPlayer`)
-- and when calling `ScaleformMovieMethodAddParamPlayerNameString()` we would
-- generate the JOAAT hash of the command name and pass to the function above
-- in this format: `~INPUT_698AE6AF~`.
-- Stopped using keymappings on spectate due to lack of support in RedM

-- NOTE: online JOAAT will not work, need to use the implementation
-- found in fivem/ext/sdk/resources/sdk-root/shell/src/utils/joaat.ts
