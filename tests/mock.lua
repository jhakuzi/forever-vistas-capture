-- Run from repository root with Lua 5.1 or later.
local unpack = table.unpack or unpack
local frames, screenshots = {}, 0
local timers = {}
C_Timer = { After = function(seconds, callback) timers[#timers + 1] = {seconds = seconds, callback = callback} end }
local function runTimer(seconds)
    for _, timer in ipairs(timers) do
        if not timer.ran and timer.seconds == seconds then
            timer.ran = true
            timer.callback()
            return
        end
    end
    error("no pending timer for " .. seconds .. " seconds")
end
local methods = {}
function methods:SetScript(name, fn) self.scripts[name] = fn end
function methods:RegisterEvent(name) self.events[name] = true end
function methods:Show()
    self.shown = true
    if self.scripts.OnShow then self.scripts.OnShow(self) end
end
function methods:Hide()
    self.shown = false
    if self.scripts.OnHide then self.scripts.OnHide(self) end
end
function methods:IsShown() return self.shown end
function methods:GetAlpha() return self.alpha or 1 end
function methods:SetAlpha(alpha) self.alpha = alpha end
function methods:GetParent() return rawget(self, "parent") end
function methods:SetIgnoreParentAlpha(ignore) self.ignoreParentAlpha = ignore == true end
function methods:SetIgnoreParentScale(ignore) self.ignoreParentScale = ignore == true end
function methods:IsIgnoringParentScale() return rawget(self, "ignoreParentScale") == true end
function methods:GetEffectiveAlpha()
    local alpha = self:GetAlpha()
    local parent = self:GetParent()
    if parent and rawget(self, "ignoreParentAlpha") ~= true then
        return alpha * parent:GetEffectiveAlpha()
    end
    return alpha
end
function methods:GetEffectiveScale()
    local scale = rawget(self, "scale") or 1
    local parent = self:GetParent()
    if parent and rawget(self, "ignoreParentScale") ~= true then
        return scale * parent:GetEffectiveScale()
    end
    return scale
end
function methods:SetEnabled(enabled) self.enabled = enabled end
function methods:SetText(text) self.text = text end
function methods:SetFocus() self.focused = true end
function methods:ClearFocus() self.focused = false end
function methods:HighlightText() self.highlighted = true end
function methods:CreateFontString() return CreateFrame("FontString", nil, self) end
function methods:CreateTexture() return CreateFrame("Texture", nil, self) end
function methods:SetSize(w, h) self.width = w; self.height = h end
function methods:SetScale(s) self.scale = s end
function methods:SetColorTexture(r, g, b, a) self.color = {r, g, b, a} end
function methods:ClearAllPoints() self.points = {} end
function methods:SetPoint(...) self.points = self.points or {}; self.points[#self.points + 1] = {...} end
local noop = function() end
local mt = {__index = function(_, k) return methods[k] or noop end}

function CreateFrame(kind, name, parent, template)
    local frame = setmetatable({scripts = {}, events = {}, points = {}, kind = kind, name = name, parent = parent, template = template, alpha = 1, enabled = true}, mt)
    if template == "BasicFrameTemplateWithInset" then frame.TitleText = CreateFrame("FontString") end
    frames[#frames + 1] = frame
    return frame
end

WorldFrame = CreateFrame("Frame")
WorldFrame:Show()
UIParent = CreateFrame("Frame")
UIParent:Show()
MinimapCluster = CreateFrame("Frame", "MinimapCluster", UIParent)
MinimapCluster:Show()
-- Model native map layers and reparented overlays that can survive UIParent:SetAlpha(0).
Minimap = CreateFrame("Minimap", "Minimap", WorldFrame)
Minimap:Show()
local captureAction = "FOREVERVISTAS_CAPTURE"
local captureKeys, savedKeys = {}, {}
local inCombat, modifier, rejectedKey, failBindingSave
C_KeyBindings = {GetBindingContextForAction = function(action)
    assert(action == captureAction)
    return 7
end}
InCombatLockdown = function() return inCombat end
GetBindingKey = function(action, _, context)
    assert(action == captureAction and context == 7)
    return unpack(captureKeys)
end
GetBindingAction = function(key, checkOverride, context)
    assert(checkOverride or context == 7)
    if key == "W" then return "MOVEFORWARD" end
    if key == "F9" and checkOverride then return "CLICK OtherAddon:LeftButton" end
    for _, captureKey in ipairs(captureKeys) do
        if captureKey == key then return captureAction end
    end
    return ""
end
GetBindingText = function(key) return key end
GetConvertedKeyOrButton = function(key) return key end
IsKeyPressIgnoredForBinding = function(key) return key == "LCTRL" end
CreateKeyChordStringUsingMetaKeyState = function(key) return (modifier or "") .. key end
SetBinding = function(key, action, context)
    assert(context == 7 and key ~= "W" and key ~= "F9")
    assert(action == nil or action == captureAction)
    if key == rejectedKey then return false end
    for index, captureKey in ipairs(captureKeys) do
        if captureKey == key then
            table.remove(captureKeys, index)
            break
        end
    end
    if action then captureKeys[#captureKeys + 1] = key end
    return true
end
GetCurrentBindingSet = function() return 2 end
SaveBindings = function(bindingSet)
    assert(bindingSet == 2)
    if failBindingSave then return false end
    savedKeys = {unpack(captureKeys)}
end
local baseCVars = {
    ObjectSelectionCircle = "1",
    UnitNameOwn = "1",
    UnitNameNPC = "1",
    UnitNameHostleNPC = "1",
    UnitNameForceHideMinus = "0",
    nameplateShowAll = "1",
    nameplateShowEnemies = "1",
    nameplateShowFriendlyPlayers = "1",
    nameplateShowFriendlyNpcs = "1",
    nameplateShowSelf = "1",
    nameplateShowEnemyPets = "1",
    SoftTargetIconInteract = "1",
    SoftTargetIconGameObject = "1",
    SoftTargetNameplateEnemy = "1",
    chatBubbles = "1",
    chatBubblesParty = "1",
    ShowQuestUnitCircles = "1",
    findYourselfInRaid = "1",
    targetHighlightAlwaysShown = "1",
}
local temporaryCVars = {}
local persistedCVars = {screenshotFormat = "png", screenshotQuality = "3"}
local secureCVars = {
    nameplateShowEnemyGuardians = true,
    nameplateShowEnemyMinions = true,
    nameplateShowEnemyPets = true,
    nameplateShowEnemyTotems = true,
    nameplateShowFriendlyPlayerGuardians = true,
    nameplateShowFriendlyPlayerMinions = true,
    nameplateShowFriendlyPlayerPets = true,
    nameplateShowFriendlyPlayerTotems = true,
}
local failCVarName
local failPersistentWrites = {}
local gamepadEnabled = false
local function setGamepadMode(enabled)
    gamepadEnabled = enabled
    local gamepadCVars = {
        SoftTargetIconEnemy = "0",
        SoftTargetIconFriend = "0",
        SoftTargetIconInteract = "1",
        SoftTargetIconGameObject = "1",
        SoftTargetNameplateEnemy = "0",
        SoftTargetNameplateInteract = "0",
        SoftTargetTooltipEnemy = "0",
        SoftTargetTooltipFriend = "0",
    }
    for name, value in pairs(gamepadCVars) do
        temporaryCVars[name] = enabled and value or nil
    end
end
local function currentCVar(name)
    if persistedCVars[name] then return persistedCVars[name] end
    return temporaryCVars[name] or baseCVars[name] or "1"
end
C_CVar = {
    GetCVar = function(name) return currentCVar(name) end,
    GetCVarInfo = function(name)
        return currentCVar(name), "0", false, false, false, secureCVars[name] or false, false
    end,
    SetTempCVar = function(name, value)
        if name == failCVarName then return false end
        temporaryCVars[name] = value
        return true
    end,
    RemoveTempCVar = function(name) temporaryCVars[name] = nil end,
    SetCVar = function(name, value)
        if failPersistentWrites[name .. ":" .. value] then return false end
        persistedCVars[name] = value
        return true
    end,
}
InputUtil = {IsGamepadUIEnabled = function() return gamepadEnabled end}
SlashCmdList = {}
GetRealZoneText = function() return "Test zone" end
Screenshot = function() screenshots = screenshots + 1 end
GetPhysicalScreenSize = function() return 1920, 1080 end
time = function() return 1700000000 end
date = function(format, timestamp)
    assert(format == "%x %H:%M:%S" and type(timestamp) == "number")
    return "11/14/23 22:13:20"
end
C_Map = {
    GetBestMapForUnit = function() return 37 end,
    GetMapInfo = function(id) return {mapID = id, mapType = 3} end,
    GetPlayerMapPosition = function()
        return {GetXY = function() return 0.1234, 0.5678 end}
    end,
}

local addon = {}
assert(loadfile("ForeverVistasCapture/QR.lua"))("ForeverVistasCapture", addon)
assert(loadfile("ForeverVistasCapture/Core.lua"))("ForeverVistasCapture", addon)
assert(loadfile("ForeverVistasCapture/UI.lua"))("ForeverVistasCapture", addon)

local eventFrame
for _, frame in ipairs(frames) do
    if frame.events.ADDON_LOADED then eventFrame = frame end
end
ForeverVistasCaptureDB = {history = {"bad", {mapID = 1, x = 2, y = 3, zone = "Old"}}}
eventFrame.scripts.OnEvent(eventFrame, "ADDON_LOADED", "ForeverVistasCapture")
assert(#ForeverVistasCaptureDB.history == 1)
for _, frame in ipairs(frames) do assert(frame.name ~= "ForeverVistasCaptureWelcome") end
local optimizeQualityButton, revertQualityButton
for _, frame in ipairs(frames) do
    if frame.text == "Optimise Screenshot Quality" then optimizeQualityButton = frame end
    if frame.text == "Revert Screenshot Quality" then revertQualityButton = frame end
end
assert(optimizeQualityButton and revertQualityButton and not revertQualityButton.enabled)
optimizeQualityButton.scripts.OnClick()
assert(persistedCVars.screenshotFormat == "jpeg" and persistedCVars.screenshotQuality == "10")
assert(ForeverVistasCaptureDB.screenshotQualityBackup.format == "png")
assert(ForeverVistasCaptureDB.screenshotQualityBackup.quality == "3" and revertQualityButton.enabled)

persistedCVars.screenshotFormat = "webp"
persistedCVars.screenshotQuality = "6"
optimizeQualityButton.scripts.OnClick()
assert(ForeverVistasCaptureDB.screenshotQualityBackup.format == "png")
assert(ForeverVistasCaptureDB.screenshotQualityBackup.quality == "3")
assert(persistedCVars.screenshotFormat == "jpeg" and persistedCVars.screenshotQuality == "10")

eventFrame.scripts.OnEvent(eventFrame, "ADDON_LOADED", "ForeverVistasCapture") -- SavedVariables survive a UI reload.
for _, frame in ipairs(frames) do
    if frame.text == "Revert Screenshot Quality" then revertQualityButton = frame end
end
assert(revertQualityButton.enabled)
revertQualityButton.scripts.OnClick()
assert(persistedCVars.screenshotFormat == "png" and persistedCVars.screenshotQuality == "3")
assert(ForeverVistasCaptureDB.screenshotQualityBackup == nil and not revertQualityButton.enabled)

persistedCVars.screenshotFormat = "jpg"
persistedCVars.screenshotQuality = "10"
optimizeQualityButton.scripts.OnClick()
assert(ForeverVistasCaptureDB.screenshotQualityBackup.format == "jpg")
assert(persistedCVars.screenshotFormat == "jpg" and persistedCVars.screenshotQuality == "10")
revertQualityButton.scripts.OnClick()
assert(persistedCVars.screenshotFormat == "jpg" and persistedCVars.screenshotQuality == "10")
persistedCVars.screenshotFormat = "png"
persistedCVars.screenshotQuality = "3"

failPersistentWrites["screenshotQuality:10"] = true
optimizeQualityButton.scripts.OnClick()
assert(persistedCVars.screenshotFormat == "png" and persistedCVars.screenshotQuality == "3")
assert(ForeverVistasCaptureDB.screenshotQualityBackup == nil and not revertQualityButton.enabled)
failPersistentWrites["screenshotQuality:10"] = nil

failPersistentWrites["screenshotQuality:10"] = true
failPersistentWrites["screenshotFormat:png"] = true
optimizeQualityButton.scripts.OnClick()
assert(persistedCVars.screenshotFormat == "jpeg" and persistedCVars.screenshotQuality == "3")
assert(ForeverVistasCaptureDB.screenshotQualityBackup.format == "png" and revertQualityButton.enabled)
failPersistentWrites["screenshotQuality:10"] = nil
failPersistentWrites["screenshotFormat:png"] = nil
revertQualityButton.scripts.OnClick()
assert(persistedCVars.screenshotFormat == "png" and persistedCVars.screenshotQuality == "3")
assert(ForeverVistasCaptureDB.screenshotQualityBackup == nil and not revertQualityButton.enabled)

optimizeQualityButton.scripts.OnClick()
failPersistentWrites["screenshotQuality:3"] = true
revertQualityButton.scripts.OnClick()
assert(persistedCVars.screenshotFormat == "jpeg" and persistedCVars.screenshotQuality == "10")
assert(ForeverVistasCaptureDB.screenshotQualityBackup.format == "png" and revertQualityButton.enabled)
failPersistentWrites["screenshotQuality:3"] = nil
revertQualityButton.scripts.OnClick()
assert(persistedCVars.screenshotFormat == "png" and persistedCVars.screenshotQuality == "3")
assert(ForeverVistasCaptureDB.screenshotQualityBackup == nil and not revertQualityButton.enabled)

local oldRow
local currentWindow
for _, frame in ipairs(frames) do
    if frame.name == "ForeverVistasCaptureWindow" then currentWindow = frame end
end

do
    local keybindButton, listener, bindingEvents, historyEdit
    for _, frame in ipairs(frames) do
        if frame.parent == currentWindow then
            if frame.text == "Set Capture Keybind: Unbound" then keybindButton = frame end
            if frame.kind == "Frame" then listener = frame end
            if frame.kind == "EditBox" then historyEdit = frame end
        end
        if frame.events.UPDATE_BINDINGS then bindingEvents = frame end
    end
    assert(keybindButton and listener and bindingEvents and historyEdit)
    SlashCmdList.FOREVERVISTAS("")
    historyEdit:SetFocus()
    keybindButton.scripts.OnClick()
    assert(not historyEdit.focused and listener.scripts.OnKeyDown)
    listener.scripts.OnKeyDown(listener, "LCTRL")
    assert(#captureKeys == 0 and listener.scripts.OnKeyDown)
    listener.scripts.OnKeyDown(listener, "W")
    assert(#captureKeys == 0 and keybindButton.text:find("already assigned"))
    listener.scripts.OnKeyDown(listener, "F9")
    assert(#captureKeys == 0 and listener.scripts.OnKeyDown)

    modifier = "CTRL-SHIFT-"
    listener.scripts.OnKeyDown(listener, "K")
    modifier = nil
    assert(savedKeys[1] == "CTRL-SHIFT-K" and not listener.scripts.OnKeyDown)
    assert(keybindButton.text == "Set Capture Keybind: CTRL-SHIFT-K")

    captureKeys = {"F7", "F8", "F10"}
    bindingEvents.scripts.OnEvent(bindingEvents, "UPDATE_BINDINGS")
    assert(keybindButton.text == "Set Capture Keybind: F7")
    for _, key in ipairs({"F11", "F12"}) do
        keybindButton.scripts.OnClick()
        listener.scripts.OnKeyDown(listener, key)
        assert(table.concat(savedKeys, ",") == key .. ",F8,F10")
    end

    keybindButton.scripts.OnClick()
    rejectedKey = "P"
    listener.scripts.OnKeyDown(listener, "P")
    rejectedKey = nil
    assert(table.concat(captureKeys, ",") == "F12,F8,F10")
    failBindingSave = true
    listener.scripts.OnKeyDown(listener, "P")
    failBindingSave = false
    assert(table.concat(captureKeys, ",") == "F12,F8,F10" and savedKeys[1] == "F12")
    listener.scripts.OnKeyDown(listener, "ESCAPE")
    assert(not listener.scripts.OnKeyDown and keybindButton.text == "Set Capture Keybind: F12")

    keybindButton.scripts.OnClick()
    inCombat = true
    bindingEvents.scripts.OnEvent(bindingEvents, "PLAYER_REGEN_DISABLED")
    assert(not listener.scripts.OnKeyDown)
    keybindButton.scripts.OnClick()
    assert(not listener.scripts.OnKeyDown and keybindButton.text:find("after combat"))
    inCombat = false
    bindingEvents.scripts.OnEvent(bindingEvents, "PLAYER_REGEN_ENABLED")
    keybindButton.scripts.OnClick()
    SlashCmdList.FOREVERVISTAS("")
    assert(not listener.scripts.OnKeyDown and not currentWindow.shown)
end

for _, frame in ipairs(frames) do
    if frame.parent == currentWindow and frame.template == "UIPanelButtonTemplate" and frame.text == "Old  |  2.00, 3.00" then
        oldRow = frame
        break
    end
end
assert(oldRow.text == "Old  |  2.00, 3.00")

SlashCmdList.FOREVERVISTAS("capture")
assert(screenshots == 0 and UIParent:GetAlpha() == 0)
assert(not MinimapCluster:IsShown() and not Minimap:IsShown(), "minimap must be hidden even when it ignores UIParent alpha")
assert(currentCVar("ObjectSelectionCircle") == "0")
assert(currentCVar("UnitNameHostleNPC") == "0" and currentCVar("UnitNameNPC") == "0")
assert(currentCVar("nameplateShowEnemies") == "0" and currentCVar("nameplateShowFriendlyPlayers") == "0")
assert(currentCVar("chatBubbles") == "0" and currentCVar("ShowQuestUnitCircles") == "0")
assert(currentCVar("findYourselfInRaid") == "0" and currentCVar("targetHighlightAlwaysShown") == "0")
assert(currentCVar("nameplateShowEnemyPets") == "1") -- This client protects the individual pet setting.
runTimer(0.2)
assert(screenshots == 1 and UIParent:GetAlpha() == 0 and #ForeverVistasCaptureDB.history == 2)
assert(ForeverVistasCaptureDB.history[1].timestamp == 1700000000)
assert(oldRow.text == "Test zone  |  12.34, 56.78  |  11/14/23 22:13:20")
local markerFrame
for _, frame in ipairs(frames) do
    if frame.name == "ForeverVistasCaptureMarker" then markerFrame = frame end
end
assert(markerFrame and markerFrame:GetParent() == WorldFrame and markerFrame:GetEffectiveAlpha() == 1 and markerFrame.shown and markerFrame.code == "FV2:37:12.34:56.78")
assert(markerFrame.format == "datamatrix" and markerFrame.compact == "7000370123405678")
assert(markerFrame.width == 32 and markerFrame.height == 32)
local markerTex
for _, frame in ipairs(frames) do
    if frame.parent == markerFrame and frame.kind == "Texture" then markerTex = frame; break end
end
assert(markerTex and markerTex.color and markerTex.color[4] == 0.30)
eventFrame.scripts.OnEvent(eventFrame, "SCREENSHOT_SUCCEEDED")
assert(not markerFrame.shown)
assert(UIParent:GetAlpha() == 1)
assert(MinimapCluster:IsShown() and Minimap:IsShown())
assert(currentCVar("ObjectSelectionCircle") == "1")
assert(currentCVar("UnitNameHostleNPC") == "1" and currentCVar("nameplateShowEnemies") == "1")
assert(currentCVar("chatBubbles") == "1" and currentCVar("ShowQuestUnitCircles") == "1")
assert(currentCVar("findYourselfInRaid") == "1" and currentCVar("targetHighlightAlwaysShown") == "1")

failCVarName = "UnitNameHostleNPC"
local screenshotCount = screenshots
ForeverVistasCapture_Capture()
assert(screenshots == screenshotCount and UIParent:GetAlpha() == 1)
assert(currentCVar("ObjectSelectionCircle") == "1" and currentCVar("UnitNameOwn") == "1")
failCVarName = nil

Minimap.Hide = function() end
ForeverVistasCapture_Capture()
Minimap.Hide = nil
assert(screenshots == screenshotCount and UIParent:GetAlpha() == 1)
assert(MinimapCluster:IsShown() and Minimap:IsShown(), "capture cancellation must restore visibility")
assert(currentCVar("ObjectSelectionCircle") == "1")

local row, edit
local mainWindow, copyWindow, copyEdit
for _, frame in ipairs(frames) do
    if frame.name == "ForeverVistasCaptureWindow" then mainWindow = frame end
    if not row and frame.parent == mainWindow and frame.template == "UIPanelButtonTemplate" then row = frame end
    if frame.name == "ForeverVistasCaptureCopyWindow" then copyWindow = frame end
    if frame.kind == "EditBox" and frame.parent == mainWindow then edit = frame end
    if frame.kind == "EditBox" and frame.parent == copyWindow then copyEdit = frame end
end
copyEdit.scripts.OnEscapePressed()
assert(not mainWindow.shown and not copyWindow.shown)
UIParent:SetAlpha(0.6)
ForeverVistasCapture_Capture()
assert(screenshots == 1 and UIParent:GetAlpha() == 0 and not copyWindow.shown)
eventFrame.scripts.OnEvent(eventFrame, "SCREENSHOT_SUCCEEDED")
assert(UIParent:GetAlpha() == 0)
runTimer(0.2)
assert(screenshots == 2 and UIParent:GetAlpha() == 0)
eventFrame.scripts.OnEvent(eventFrame, "SCREENSHOT_SUCCEEDED")
assert(UIParent:GetAlpha() == 0.6)
UIParent:SetAlpha(1)
-- Marked capture does not show the copy popup; manual copy from /fv history still works.
assert(not copyWindow.shown and not mainWindow.shown and not markerFrame.shown)
row.scripts.OnClick(row)
assert(edit.text == "FV2:37:12.34:56.78")
Screenshot = function()
    assert(not copyWindow.shown)
    assert(markerFrame and markerFrame.shown)
    assert(not MinimapCluster:IsShown() and not Minimap:IsShown())
    assert(currentCVar("UnitNameHostleNPC") == "0")
    assert(currentCVar("nameplateShowEnemies") == "0" and currentCVar("nameplateShowFriendlyPlayers") == "0")
    assert(currentCVar("ObjectSelectionCircle") == "0")
    screenshots = screenshots + 1
end
ForeverVistasCapture_Capture()
assert(markerFrame.shown)
runTimer(0.2)
assert(screenshots == 3 and UIParent:GetAlpha() == 0 and ForeverVistasCaptureDB.history[1].timestamp == 1700000000)
assert(not copyWindow.shown and not mainWindow.shown)
eventFrame.scripts.OnEvent(eventFrame, "SCREENSHOT_SUCCEEDED")
assert(UIParent:GetAlpha() == 1 and not markerFrame.shown)
assert(not copyWindow.shown and not mainWindow.shown)

-- Fallback: when a marker cannot be embedded, the copy popup is still shown.
local realShowMarker = addon.ShowMarker
addon.ShowMarker = function() return false end
Screenshot = function()
    assert(not markerFrame.shown and not copyWindow.shown)
    screenshots = screenshots + 1
end
ForeverVistasCapture_Capture()
runTimer(0.2)
eventFrame.scripts.OnEvent(eventFrame, "SCREENSHOT_SUCCEEDED")
assert(copyWindow.shown and copyEdit.text == "FV2:37:12.34:56.78")
assert(copyEdit.focused and copyEdit.highlighted and not mainWindow.shown)
runTimer(5) -- An old timeout must not clear a newer capture or close its popup.
assert(copyEdit.text == "FV2:37:12.34:56.78" and copyEdit.focused and copyEdit.highlighted)
copyEdit.scripts.OnEscapePressed()
assert(not copyWindow.shown)
addon.ShowMarker = realShowMarker
Screenshot = function() error("failed") end
ForeverVistasCapture_Capture()
assert(markerFrame.shown)
runTimer(0.2)
assert(UIParent:GetAlpha() == 1 and not markerFrame.shown and not copyWindow.shown and #ForeverVistasCaptureDB.history == 5)
Screenshot = function() screenshots = screenshots + 1 end
SlashCmdList.FOREVERVISTAS("capture")
assert(markerFrame.shown)
runTimer(0.2)
eventFrame.scripts.OnEvent(eventFrame, "SCREENSHOT_FAILED")
assert(UIParent:GetAlpha() == 1 and not markerFrame.shown and not copyWindow.shown and #ForeverVistasCaptureDB.history == 6)
eventFrame.scripts.OnEvent(eventFrame, "SCREENSHOT_SUCCEEDED")
assert(not copyWindow.shown)
SlashCmdList.FOREVERVISTAS("capture")
runTimer(0.2)
local timedOut
for _, timer in ipairs(timers) do
    if not timer.ran and timer.seconds == 5 then timedOut = timer end
end
assert(timedOut)
timers[2].ran = true
timers[2].callback() -- A stale callback cannot clear the pending capture.
ForeverVistasCapture_Capture()
assert(screenshots == 6 and UIParent:GetAlpha() == 0)
timedOut.ran = true
timedOut.callback()
assert(UIParent:GetAlpha() == 1 and not markerFrame.shown)
ForeverVistasCapture_Capture()
runTimer(0.2)
assert(screenshots == 7 and UIParent:GetAlpha() == 0 and not copyWindow.shown)
eventFrame.scripts.OnEvent(eventFrame, "SCREENSHOT_SUCCEEDED")
assert(UIParent:GetAlpha() == 0) -- A late completion event must not end a fallback capture.
runTimer(0.5)
eventFrame.scripts.OnEvent(eventFrame, "SCREENSHOT_SUCCEEDED")
assert(UIParent:GetAlpha() == 1 and not markerFrame.shown and not copyWindow.shown)

setGamepadMode(true)
ForeverVistasCapture_Capture()
assert(currentCVar("SoftTargetIconGameObject") == "0")
runTimer(0.2)
runTimer(0.5)
assert(currentCVar("SoftTargetIconGameObject") == "1")
assert(currentCVar("SoftTargetIconInteract") == "1")
setGamepadMode(false)

ForeverVistasCapture_Capture()
assert(currentCVar("SoftTargetIconGameObject") == "0")
runTimer(0.2)
setGamepadMode(true) -- Blizzard's input-mode handler installs its own temporary values.
runTimer(0.5)
assert(currentCVar("SoftTargetIconGameObject") == "1")
assert(currentCVar("SoftTargetIconInteract") == "1")
setGamepadMode(false)

ForeverVistasCapture_Capture()
runTimer(0.2)
assert(markerFrame.shown)
eventFrame.scripts.OnEvent(eventFrame, "PLAYER_LOGOUT")
assert(UIParent:GetAlpha() == 1 and not markerFrame.shown and currentCVar("ObjectSelectionCircle") == "1")
assert(MinimapCluster:IsShown() and Minimap:IsShown())
assert(currentCVar("UnitNameHostleNPC") == "1" and currentCVar("nameplateShowEnemies") == "1")
runTimer(0.5)

UIParent:Hide()
MinimapCluster:Hide()
ForeverVistasCapture_Capture()
runTimer(0.2)
assert(not UIParent:IsShown() and not MinimapCluster:IsShown() and not Minimap:IsShown())
runTimer(0.5)
assert(not UIParent:IsShown() and not MinimapCluster:IsShown() and Minimap:IsShown())
UIParent:Show()
MinimapCluster:Show()
eventFrame.scripts.OnEvent(eventFrame, "ADDON_LOADED", "ForeverVistasCapture")
assert(ForeverVistasCaptureDB.history[1].timestamp == 1700000000)
ForeverVistasCapture_CompartmentClick()

ForeverVistasCaptureDB = nil
eventFrame.scripts.OnEvent(eventFrame, "ADDON_LOADED", "ForeverVistasCapture")
local welcome, dismiss, instructions
for _, frame in ipairs(frames) do
    if frame.name == "ForeverVistasCaptureWelcome" then welcome = frame end
    if welcome and frame.parent == welcome and frame.text == "Got it" then dismiss = frame end
    if welcome and frame.parent == welcome and frame.kind == "FontString" then instructions = frame end
end
assert(welcome and welcome.shown and dismiss and instructions)
assert(instructions.text:find("/fv capture", 1, true) and instructions.text:find("forevervistas.org", 1, true))
dismiss.scripts.OnClick()
assert(not welcome.shown)
local frameCount = #frames
eventFrame.scripts.OnEvent(eventFrame, "ADDON_LOADED", "ForeverVistasCapture")
for i = frameCount + 1, #frames do assert(frames[i].name ~= "ForeverVistasCaptureWelcome") end

-- A continent result must use the matching zone's own coordinates, never continent coordinates.
C_Map.GetBestMapForUnit = function() return 1414 end
C_Map.GetMapInfo = function(id) assert(id == 1414); return {mapID=id, mapType=2} end
C_Map.GetMapChildrenInfo = function(id, kind, descendants)
    assert(id == 1414 and kind == 3 and descendants == false)
    return {{mapID=1413, mapType=3, name="Test zone"}, {mapID=1440, mapType=3, name="Other zone"}}
end
C_Map.GetPlayerMapPosition = function(id)
    assert(id == 1413)
    return {GetXY = function() return 0.1234, 0.5678 end}
end
local before = screenshots
ForeverVistasCapture_Capture()
runTimer(0.2)
assert(screenshots == before + 1 and addon.Encode(ForeverVistasCaptureDB.history[1]) == "FV2:1413:12.34:56.78")
eventFrame.scripts.OnEvent(eventFrame, "SCREENSHOT_SUCCEEDED")
runTimer(0.5)
C_Map.GetMapChildrenInfo = function() return {{mapID=1413, mapType=3, name="Test zone"}, {mapID=1440, mapType=3, name="Test zone"}} end
GetInstanceInfo = function() return "The Deadmines", "party" end
before = screenshots
ForeverVistasCapture_Capture()
assert(markerFrame.shown and markerFrame.format == "qr" and markerFrame.width == 66 and markerFrame.height == 66)
runTimer(0.2)
assert(screenshots == before + 1 and addon.Encode(ForeverVistasCaptureDB.history[1]) == "FV3:DUNGEON:The%20Deadmines")
eventFrame.scripts.OnEvent(eventFrame, "SCREENSHOT_SUCCEEDED")
runTimer(0.5)
GetInstanceInfo = function() return "Molten Core", "raid" end
before = screenshots
ForeverVistasCapture_Capture()
runTimer(0.2)
assert(screenshots == before + 1 and addon.Encode(ForeverVistasCaptureDB.history[1]) == "FV3:RAID:Molten%20Core")
eventFrame.scripts.OnEvent(eventFrame, "SCREENSHOT_SUCCEEDED")
runTimer(0.5)
GetInstanceInfo = nil
before = screenshots
ForeverVistasCapture_Capture()
runTimer(0.2)
assert(screenshots == before + 1 and addon.Encode(ForeverVistasCaptureDB.history[1]) == "FV3:UNKNOWN:")
eventFrame.scripts.OnEvent(eventFrame, "SCREENSHOT_SUCCEEDED")
runTimer(0.5)
C_Map.GetMapChildrenInfo = function() return {} end
before = screenshots
ForeverVistasCapture_Capture()
runTimer(0.2)
assert(screenshots == before + 1 and addon.Encode(ForeverVistasCaptureDB.history[1]) == "FV3:UNKNOWN:")
eventFrame.scripts.OnEvent(eventFrame, "SCREENSHOT_SUCCEEDED")
runTimer(0.5)
C_Map.GetMapChildrenInfo = function() return {{mapID=1413, mapType=3, name="Test zone"}} end
C_Map.GetPlayerMapPosition = function() return nil end
before = screenshots
ForeverVistasCapture_Capture()
runTimer(0.2)
assert(screenshots == before + 1 and addon.Encode(ForeverVistasCaptureDB.history[1]) == "FV3:UNKNOWN:")
eventFrame.scripts.OnEvent(eventFrame, "SCREENSHOT_SUCCEEDED")
runTimer(0.5)
C_Map.GetPlayerMapPosition = function() return {GetXY = function() return 1.01, 0.5 end} end
before = screenshots
ForeverVistasCapture_Capture()
runTimer(0.2)
assert(screenshots == before + 1 and addon.Encode(ForeverVistasCaptureDB.history[1]) == "FV3:UNKNOWN:")
eventFrame.scripts.OnEvent(eventFrame, "SCREENSHOT_SUCCEEDED")
runTimer(0.5)
C_Map.GetMapChildrenInfo = nil
before = screenshots
ForeverVistasCapture_Capture()
runTimer(0.2)
assert(screenshots == before + 1 and addon.Encode(ForeverVistasCaptureDB.history[1]) == "FV3:UNKNOWN:")
eventFrame.scripts.OnEvent(eventFrame, "SCREENSHOT_SUCCEEDED")
runTimer(0.5)

-- The eighth GetInstanceInfo result is kept across SavedVariables cleanup.
ForeverVistasCaptureDB = {history = {
    {kind="DUNGEON", name="Die Todesminen"},
    {mapID=1429, x=12.34, y=56.78, zone="Elwynn"},
}}
eventFrame.scripts.OnEvent(eventFrame, "ADDON_LOADED", "ForeverVistasCapture")
GetInstanceInfo = function() return "Die Versunkene Stadt", "party", 1, "Normal", 5, false, false, 2970, 5 end
ForeverVistasCapture_Capture()
runTimer(0.2)
eventFrame.scripts.OnEvent(eventFrame, "SCREENSHOT_SUCCEEDED")
runTimer(0.5)
local previousFrameCount = #frames
eventFrame.scripts.OnEvent(eventFrame, "ADDON_LOADED", "ForeverVistasCapture")
assert(#ForeverVistasCaptureDB.history == 3)
assert(ForeverVistasCaptureDB.history[1].name == "Die Versunkene Stadt")
local historyWindow, historyEdit, historyRows = nil, nil, {}
for i = previousFrameCount + 1, #frames do
    local frame = frames[i]
    if frame.name == "ForeverVistasCaptureWindow" then historyWindow = frame end
    if frame.parent == historyWindow and frame.kind == "EditBox" then historyEdit = frame end
    if frame.parent == historyWindow and frame.template == "UIPanelButtonTemplate" then
        historyRows[#historyRows + 1] = frame
    end
end
for i, expected in ipairs({"FV4:DUNGEON:2970", "FV3:DUNGEON:Die%20Todesminen", "FV2:1429:12.34:56.78"}) do
    historyRows[i].scripts.OnClick(historyRows[i])
    assert(historyEdit.text == expected)
end

-- If a marker frame inherits alpha 0 (e.g. client parents to UIParent without SetIgnoreParentAlpha),
-- ShowMarker must hide it and return false so Core falls back to the copy popup.
do
    local savedWorldFrame = WorldFrame
    local savedSetIgnoreParentAlpha = methods.SetIgnoreParentAlpha
    local savedSetIgnoreParentScale = methods.SetIgnoreParentScale
    local savedCreateFrame = CreateFrame
    WorldFrame = nil
    methods.SetIgnoreParentAlpha = nil
    methods.SetIgnoreParentScale = nil
    CreateFrame = function(kind, name, parent, template)
        -- Simulate current WoW clients parenting nil-parent frames to UIParent.
        return savedCreateFrame(kind, name, parent or UIParent, template)
    end
    local freshAddon = {}
    assert(loadfile("ForeverVistasCapture/QR.lua"))("ForeverVistasCapture", freshAddon)
    UIParent:SetAlpha(0)
    assert(freshAddon.ShowMarker("FV2:1429:12.34:56.78") == false)
    UIParent:SetAlpha(1)
    UIParent:SetScale(0.75)
    assert(freshAddon.ShowMarker("FV2:1429:12.34:56.78") == true)
    local hiddenMarker = frames[#frames]
    for i = #frames, 1, -1 do
        if frames[i].name == "ForeverVistasCaptureMarker" then hiddenMarker = frames[i]; break end
    end
    assert(math.abs(hiddenMarker:GetEffectiveScale() - (768 / 1080)) < 1e-6)
    UIParent:SetScale(1)
    WorldFrame = savedWorldFrame
    methods.SetIgnoreParentAlpha = savedSetIgnoreParentAlpha
    methods.SetIgnoreParentScale = savedSetIgnoreParentScale
    CreateFrame = savedCreateFrame
end

print("mock client tests passed")
