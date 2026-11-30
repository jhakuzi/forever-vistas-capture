local _, addon = ...
BINDING_HEADER_FOREVERVISTAS = "Forever Vistas Capture"
BINDING_NAME_FOREVERVISTAS_CAPTURE = "Capture Vista"

local function finite(n)
    return type(n) == "number" and n == n and n > -math.huge and n < math.huge
end

local function mapID(n)
    return finite(n) and n >= 0 and n <= 2147483647 and n == math.floor(n)
end

function addon.Clean(c)
    if type(c) ~= "table" then return nil end
    local cleaned = {zone = type(c.zone) == "string" and c.zone:sub(1, 120) or "", timestamp = finite(c.timestamp) and c.timestamp >= 0 and c.timestamp <= 253402300799 and c.timestamp or nil}
    if mapID(c.mapID) and finite(c.x) and finite(c.y) and c.x >= 0 and c.x <= 100 and c.y >= 0 and c.y <= 100 then
        cleaned.mapID, cleaned.x, cleaned.y = c.mapID, c.x, c.y
        return cleaned
    end
    local indoor = c.kind == "DUNGEON" or c.kind == "RAID"
    local validName = type(c.name) == "string" and #c.name <= 120 and not c.name:find("[%c]")
    if indoor and mapID(c.instanceID) and c.instanceID > 0 then
        cleaned.kind, cleaned.instanceID = c.kind, c.instanceID
        if validName then cleaned.name = c.name end
        return cleaned
    end
    if (indoor or c.kind == "UNKNOWN") and validName then
        cleaned.kind, cleaned.name = c.kind, c.name
        return cleaned
    end
    return nil
end

-- The numeric UI map ID identifies the zone. The site resolves it to its zone map.
function addon.Encode(c)
    c = addon.Clean(c)
    if not c then return nil end
    if c.mapID then return string.format("FV2:%d:%.2f:%.2f", c.mapID, c.x, c.y) end
    if c.instanceID then return string.format("FV4:%s:%d", c.kind, c.instanceID) end
    local encoded = c.name:gsub("([^%w%-_%.~])", function(char) return string.format("%%%02X", string.byte(char)) end)
    return "FV3:" .. c.kind .. ":" .. encoded
end

local function placeName()
    if type(GetRealZoneText) == "function" then local ok, name = pcall(GetRealZoneText); if ok and type(name) == "string" and name ~= "" then return name:sub(1, 120) end end
    if type(GetSubZoneText) == "function" then local ok, name = pcall(GetSubZoneText); if ok and type(name) == "string" and name ~= "" then return name:sub(1, 120) end end
    return ""
end

local location
local function captureLocation()
    local name = placeName()
    if type(GetInstanceInfo) == "function" then
        -- GetInstanceInfo's eighth result is the instance's Map ID.
        local ok, instance, instanceType, _, _, _, _, _, instanceID = pcall(GetInstanceInfo)
        if ok and (instanceType == "party" or instanceType == "raid") then
            local kind = instanceType == "party" and "DUNGEON" or "RAID"
            if type(instance) == "string" and instance ~= "" then
                instance = instance:gsub("[%c]", ""):sub(1, 120)
            else
                instance = nil
            end
            local capture = addon.Clean({kind=kind, name=instance, instanceID=instanceID})
            if capture then return capture end
        end
    end
    local ok, capture = pcall(location)
    if ok and capture then return capture end
    return addon.Clean({kind="UNKNOWN", name="", zone=name})
end

local HISTORY_LIMIT = 10

function addon.AddHistory(history, capture)
    table.insert(history, 1, capture)
    while #history > HISTORY_LIMIT do table.remove(history) end
end

local function message(s)
    print("|cff66ccffForever Vistas:|r " .. s)
end

local function readScreenshotQuality()
    if type(C_CVar) ~= "table" or type(C_CVar.GetCVar) ~= "function" then return nil end
    local formatOK, format = pcall(C_CVar.GetCVar, "screenshotFormat")
    local qualityOK, quality = pcall(C_CVar.GetCVar, "screenshotQuality")
    if not formatOK or type(format) ~= "string" or not qualityOK or type(quality) ~= "string" then return nil end
    return format, quality
end

local function writeScreenshotQuality(name, value, acceptsJpegAlias)
    if type(C_CVar) ~= "table" or type(C_CVar.SetCVar) ~= "function" then return false end
    local currentOK, current = pcall(C_CVar.GetCVar, name)
    if not currentOK or type(current) ~= "string" then return false end
    if acceptsJpegAlias and (current == "jpeg" or current == "jpg") then return true end
    if current == value then return true end
    local setOK, success = pcall(C_CVar.SetCVar, name, value)
    if not setOK or success == false then return false end
    local readOK, current = pcall(C_CVar.GetCVar, name)
    if not readOK or type(current) ~= "string" then return false end
    if acceptsJpegAlias and (current == "jpeg" or current == "jpg") then return true end
    return current == value
end

local function writeScreenshotQualityPair(format, quality, acceptsJpegAlias)
    local formatOK = writeScreenshotQuality("screenshotFormat", format, acceptsJpegAlias)
    local qualityOK = writeScreenshotQuality("screenshotQuality", quality, false)
    return formatOK and qualityOK
end

function addon.OptimizeScreenshotQuality()
    if type(ForeverVistasCaptureDB) ~= "table" then
        message("Screenshot quality settings are unavailable.")
        return false
    end

    local saved = ForeverVistasCaptureDB
    local hadBackup = saved.screenshotQualityBackup ~= nil
    if hadBackup then
        local backup = saved.screenshotQualityBackup
        if type(backup) ~= "table" or type(backup.format) ~= "string" or type(backup.quality) ~= "string" then
            message("The saved screenshot settings cannot be read.")
            return false
        end
    end

    local originalFormat, originalQuality = readScreenshotQuality()
    if not originalFormat then
        message("Screenshot format and quality settings could not be read.")
        return false
    end
    if not hadBackup then
        saved.screenshotQualityBackup = {format = originalFormat, quality = originalQuality}
    end

    if writeScreenshotQualityPair("jpeg", "10", true) then
        message("Screenshot quality optimised to JPEG at quality 10.")
        return true
    end

    local restored = writeScreenshotQualityPair(originalFormat, originalQuality, false)
    if not hadBackup and restored then saved.screenshotQualityBackup = nil end
    if restored then
        message("Screenshot quality could not be changed; the previous settings were restored.")
    else
        message("Screenshot quality change was incomplete; use Revert Screenshot Quality to restore the saved settings.")
    end
    return false
end

function addon.RevertScreenshotQuality()
    local saved = ForeverVistasCaptureDB
    local backup = type(saved) == "table" and saved.screenshotQualityBackup or nil
    if type(backup) ~= "table" or type(backup.format) ~= "string" or type(backup.quality) ~= "string" then
        message("There are no saved screenshot settings to revert.")
        return false
    end

    local previousFormat, previousQuality = readScreenshotQuality()
    if not previousFormat then
        message("Screenshot format and quality settings could not be read; the saved settings are still available.")
        return false
    end

    if writeScreenshotQualityPair(backup.format, backup.quality, false) then
        saved.screenshotQualityBackup = nil
        message("Screenshot format and quality were restored.")
        return true
    end

    local restored = writeScreenshotQualityPair(previousFormat, previousQuality, false)
    if restored then
        message("Screenshot settings could not be reverted; the current settings were restored. Try again later.")
    else
        message("Screenshot revert was incomplete; the saved original settings are still available for another attempt.")
    end
    return false
end

-- A continent is not a zone: its coordinates cannot be used on a zone map.
-- Only use a uniquely named child zone, and ask the client for its coordinates.
local function zoneMap(id, zone)
    if type(C_Map.GetMapInfo) ~= "function" then return nil end
    local ok, info = pcall(C_Map.GetMapInfo, id)
    if not ok or type(info) ~= "table" then return nil end
    local zoneType = Enum and Enum.UIMapType and Enum.UIMapType.Zone or 3
    local continentType = Enum and Enum.UIMapType and Enum.UIMapType.Continent or 2
    if info.mapType == zoneType then return id end
    if info.mapType ~= continentType or type(zone) ~= "string" or zone == "" or type(C_Map.GetMapChildrenInfo) ~= "function" then return nil end
    local got, children = pcall(C_Map.GetMapChildrenInfo, id, zoneType, false)
    if not got or type(children) ~= "table" then return nil end
    local found
    for _, child in ipairs(children) do
        if type(child) == "table" and child.mapType == zoneType and child.name == zone and mapID(child.mapID) then
            if found then return nil end
            found = child.mapID
        end
    end
    return found
end

location = function()
    if type(C_Map) ~= "table" or type(C_Map.GetBestMapForUnit) ~= "function" or type(C_Map.GetPlayerMapPosition) ~= "function" then
        return nil
    end

    local ok, id = pcall(C_Map.GetBestMapForUnit, "player")
    if not ok or not mapID(id) then return nil end

    local zone = ""
    if type(GetRealZoneText) == "function" then
        local haveZone, name = pcall(GetRealZoneText)
        if haveZone and type(name) == "string" then zone = name end
    end
    id = zoneMap(id, zone)
    if not id then return nil end

    local got, position = pcall(C_Map.GetPlayerMapPosition, id, "player")
    if not got or not position then return nil end

    local haveXY, x, y = pcall(function() return position:GetXY() end)
    if not haveXY then return nil end

    return addon.Clean({mapID = id, x = x * 100, y = y * 100, zone = zone})
end

local pendingCapture
local completionUncertain = false
local screenshotDelay = 0.2
local fallbackRestoreDelay = 0.5
local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGOUT")
local screenshotEvents = pcall(function()
    events:RegisterEvent("SCREENSHOT_SUCCEEDED")
    events:RegisterEvent("SCREENSHOT_FAILED")
end)

local function hideCaptureMinimap(capture)
    -- Native minimap layers or reparented minimaps can remain visible through a UIParent fade.
    capture.hiddenMinimapFrames = {}
    for _, name in ipairs({"MinimapCluster", "Minimap"}) do
        local frame = _G[name]
        if frame and frame:IsShown() then
            pcall(frame.Hide, frame)
            if frame:IsShown() then return false end
            table.insert(capture.hiddenMinimapFrames, frame)
        end
    end
    return true
end

local function restoreCaptureUI(capture)
    if capture.hiddenMinimapFrames then
        for i = #capture.hiddenMinimapFrames, 1, -1 do
            local frame = capture.hiddenMinimapFrames[i]
            pcall(frame.Show, frame)
        end
    end
    if capture.uiAlpha ~= nil then
        pcall(UIParent.SetAlpha, UIParent, capture.uiAlpha)
        capture.uiAlpha = nil
    end
end

local captureCVars = {
    {"ObjectSelectionCircle", "0", true},
    {"findYourselfInRaid", "0"},
    {"findYourselfInRaidOnlyInCombat", "0"},
    {"findYourselfAnywhere", "0"},
    {"findYourselfAnywhereOnlyInCombat", "0"},
    {"findYourselfInBG", "0"},
    {"findYourselfInBGOnlyInCombat", "0"},
    {"findYourselfModeCircle", "0"},
    {"findYourselfModeIcon", "0"},
    {"findYourselfModeOutline", "0"},
    {"targetHighlightAlwaysShown", "0"},
    {"UnitNameOwn", "0", true},
    {"UnitNameNPC", "0", true},
    {"UnitNameHostleNPC", "0", true},
    {"UnitNameInteractiveNPC", "0", true},
    {"UnitNameNonCombatCreatureName", "0", true},
    {"UnitNameFriendlyPlayerName", "0", true},
    {"UnitNameEnemyPlayerName", "0", true},
    {"UnitNameFriendlySpecialNPCName", "0", true},
    {"UnitNameFriendlyPetName", "0", true},
    {"UnitNameFriendlyMinionName", "0", true},
    {"UnitNameFriendlyGuardianName", "0", true},
    {"UnitNameFriendlyTotemName", "0", true},
    {"UnitNameEnemyPetName", "0", true},
    {"UnitNameEnemyMinionName", "0", true},
    {"UnitNameEnemyGuardianName", "0", true},
    {"UnitNameEnemyTotemName", "0", true},
    {"UnitNameFocused", "0", true},
    {"UnitNameGuildTitle", "0", true},
    {"UnitNamePlayerGuild", "0", true},
    {"UnitNamePlayerPVPTitle", "0", true},
    {"UnitSurnameOwn", "0", true},
    {"UnitNameForceHideMinus", "1", true},
    {"nameplateShowAll", "0"},
    {"nameplateShowEnemies", "0", true},
    {"nameplateShowFriendlyPlayers", "0", true},
    {"nameplateShowFriendlyNpcs", "0", true},
    {"nameplateShowSelf", "0", true},
    {"nameplateShowEnemyGuardians", "0"},
    {"nameplateShowEnemyMinions", "0"},
    {"nameplateShowEnemyMinus", "0"},
    {"nameplateShowEnemyPets", "0"},
    {"nameplateShowEnemyTotems", "0"},
    {"nameplateShowFriendlyPlayerGuardians", "0"},
    {"nameplateShowFriendlyPlayerMinions", "0"},
    {"nameplateShowFriendlyPlayerPets", "0"},
    {"nameplateShowFriendlyPlayerTotems", "0"},
    {"SoftTargetIconEnemy", "0", false, true},
    {"SoftTargetIconFriend", "0", false, true},
    {"SoftTargetIconInteract", "0", false, true},
    {"SoftTargetIconGameObject", "0", false, true},
    {"SoftTargetNameplateEnemy", "0", false, true},
    {"SoftTargetNameplateFriend", "0"},
    {"SoftTargetNameplateInteract", "0", false, true},
    {"SoftTargetTooltipEnemy", "0", false, true},
    {"SoftTargetTooltipFriend", "0", false, true},
    {"SoftTargetTooltipInteract", "0"},
    {"SoftTargetTooltipLocked", "0"},
    {"chatBubbles", "0", true},
    {"chatBubblesParty", "0", true},
    {"chatBubblesRaid", "0", true},
    {"ShowQuestUnitCircles", "0", true},
}

local function gamepadUIEnabled()
    if type(InputUtil) ~= "table" or type(InputUtil.IsGamepadUIEnabled) ~= "function" then return false end
    local ok, enabled = pcall(InputUtil.IsGamepadUIEnabled)
    return ok and enabled == true
end

local function restoreCaptureCVars(capture)
    if not capture.cvars then return end
    local currentGamepadMode = gamepadUIEnabled()
    for i = #capture.cvars, 1, -1 do
        local cvar = capture.cvars[i]
        if not cvar.gamepadOwned or capture.gamepadUIEnabled == currentGamepadMode then
            if cvar.gamepadOwned and currentGamepadMode then
                pcall(C_CVar.SetTempCVar, cvar.name, cvar.value)
            else
                pcall(C_CVar.RemoveTempCVar, cvar.name)
            end
        end
    end
    capture.cvars = nil
end

local function applyCaptureCVars(capture)
    if type(C_CVar) ~= "table"
        or type(C_CVar.GetCVar) ~= "function"
        or type(C_CVar.GetCVarInfo) ~= "function"
        or type(C_CVar.SetTempCVar) ~= "function"
        or type(C_CVar.RemoveTempCVar) ~= "function" then
        return false
    end

    capture.cvars = {}
    capture.gamepadUIEnabled = gamepadUIEnabled()
    for _, setting in ipairs(captureCVars) do
        local name, desired, required, gamepadOwned = setting[1], setting[2], setting[3], setting[4]
        local infoOK, _, _, _, _, _, isSecure, isReadOnly = pcall(C_CVar.GetCVarInfo, name)
        local valueOK, current = pcall(C_CVar.GetCVar, name)
        if infoOK and valueOK and type(current) == "string" and not isSecure and not isReadOnly and current ~= desired then
            local change = {name = name, value = current, gamepadOwned = gamepadOwned}
            capture.cvars[#capture.cvars + 1] = change
            local setOK, success = pcall(C_CVar.SetTempCVar, name, desired)
            local verifyOK, updated = pcall(C_CVar.GetCVar, name)
            if not setOK or success == false or not verifyOK or updated ~= desired then
                if verifyOK and updated == current then
                    table.remove(capture.cvars)
                end
                if required then return false end
            end
        end
    end
    return true
end

local function finishCapture(capture, event)
    if pendingCapture ~= capture then return end
    pendingCapture = nil
    if type(addon.HideMarker) == "function" then addon.HideMarker() end
    restoreCaptureCVars(capture)
    restoreCaptureUI(capture)
    if event == "SCREENSHOT_SUCCEEDED" then
        if not capture.markerShown then
            addon.ShowCopy(capture.location)
        end
    elseif event == "SCREENSHOT_FAILED" then
        message("Screenshot failed; location remains in capture history.")
    end
end

function ForeverVistasCapture_Capture()
    if pendingCapture then
        message("A screenshot is already in progress.")
        return
    end
    if type(Screenshot) ~= "function" then
        message("Screenshot support is unavailable.")
        return
    end

    local capture = {location = captureLocation(), waitForEvent = screenshotEvents and not completionUncertain}
    capture.location.timestamp = time()
    addon.HideCopy()
    pendingCapture = capture

    if not applyCaptureCVars(capture) then
        finishCapture(capture)
        message("The game could not hide names and markers; screenshot cancelled.")
        return
    end

    if UIParent:IsShown() then
        local ok, alpha = pcall(UIParent.GetAlpha, UIParent)
        if not ok or type(alpha) ~= "number" then
            finishCapture(capture)
            message("The game UI could not be hidden; screenshot cancelled.")
            return
        elseif alpha > 0 then
            capture.uiAlpha = alpha
            local hidden = pcall(UIParent.SetAlpha, UIParent, 0)
            local alphaOK, hiddenAlpha = pcall(UIParent.GetAlpha, UIParent)
            if not hidden or not alphaOK or hiddenAlpha ~= 0 then
                finishCapture(capture)
                message("The game UI could not be hidden; screenshot cancelled.")
                return
            end
        end
    end

    if not hideCaptureMinimap(capture) then
        finishCapture(capture)
        message("The minimap could not be hidden; screenshot cancelled.")
        return
    end

    local code = addon.Encode(capture.location)
    if code and type(addon.ShowMarker) == "function" then
        capture.markerShown = addon.ShowMarker(code) == true
    else
        capture.markerShown = false
    end

    C_Timer.After(screenshotDelay, function()
        if pendingCapture ~= capture then return end

        capture.requested = true
        if capture.waitForEvent then
            C_Timer.After(5, function()
                if pendingCapture == capture then
                    finishCapture(capture)
                    completionUncertain = true
                    message("Screenshot completion timed out; copy capture codes from /fv until reload.")
                end
            end)
        end

        local tookScreenshot = pcall(Screenshot)
        if not tookScreenshot then
            finishCapture(capture)
            message("Screenshot request failed; location was not saved.")
            return
        end

        if not capture.waitForEvent then
            C_Timer.After(fallbackRestoreDelay, function()
                finishCapture(capture)
            end)
        end
        addon.AddHistory(ForeverVistasCaptureDB.history, capture.location)
        addon.Refresh()
        message("Vista captured.")
        if not capture.waitForEvent then
            message("Copy the capture code from /fv.")
        end
    end)
end

events:SetScript("OnEvent", function(_, event, name)
    if event == "PLAYER_LOGOUT" then
        if pendingCapture then finishCapture(pendingCapture) end
        return
    end
    if event == "SCREENSHOT_SUCCEEDED" or event == "SCREENSHOT_FAILED" then
        local capture = pendingCapture
        if capture and capture.requested and capture.waitForEvent then
            finishCapture(capture, event)
        end
        return
    end
    if event ~= "ADDON_LOADED" or name ~= "ForeverVistasCapture" then return end

    local firstInstall = ForeverVistasCaptureDB == nil
    ForeverVistasCaptureDB = type(ForeverVistasCaptureDB) == "table" and ForeverVistasCaptureDB or {}
    local history = {}
    if type(ForeverVistasCaptureDB.history) == "table" then
        for i = 1, math.min(#ForeverVistasCaptureDB.history, HISTORY_LIMIT) do
            local capture = addon.Clean(ForeverVistasCaptureDB.history[i])
            if capture then history[#history + 1] = capture end
        end
    end
    ForeverVistasCaptureDB.history = history

    local ok = pcall(addon.InitUI, ForeverVistasCaptureDB)
    if not ok then message("Capture window is unavailable on this client.") end
    if ok and firstInstall then addon.ShowWelcome() end
end)

SLASH_FOREVERVISTAS1 = "/fv"
SlashCmdList.FOREVERVISTAS = function(msg)
    if msg:lower():match("^%s*capture%s*$") then
        ForeverVistasCapture_Capture()
    elseif msg:match("^%s*$") then
        addon.Toggle()
    else
        message("Use /fv or /fv capture.")
    end
end
