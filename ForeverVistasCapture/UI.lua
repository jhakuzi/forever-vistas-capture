local _, addon = ...
local window, edit, rows, db, copyWindow, copyEdit, qualityRevertButton
local keybindButton, keybindListener, bindingEvents
local listeningForCaptureKey = false
local captureBindingAction = "FOREVERVISTAS_CAPTURE"

local function captureBindingContext()
    return C_KeyBindings.GetBindingContextForAction(captureBindingAction)
end

local function captureBindingKeys(context)
    return {GetBindingKey(captureBindingAction, nil, context)}
end

local function refreshCaptureKeybindButton()
    local primary = GetBindingKey(captureBindingAction, nil, captureBindingContext())
    local shortcut = primary and (GetBindingText(primary) or primary) or "Unbound"
    keybindButton:SetText("Set Capture Keybind: " .. shortcut)
end

local function stopCaptureKeyListening()
    listeningForCaptureKey = false
    keybindListener:SetScript("OnKeyDown", nil)
    refreshCaptureKeybindButton()
end

local function changeBinding(key, action, context)
    local ok, changed = pcall(SetBinding, key, action, context)
    return ok and changed
end

local function sameBindingKeys(actual, expected)
    if #actual ~= #expected then return false end
    for index, key in ipairs(expected) do
        if actual[index] ~= key then return false end
    end
    return true
end

-- Reinsert the keys in order so replacing the primary keeps any alternate shortcuts.
local function setCaptureBindingKeys(context, keys)
    local current = captureBindingKeys(context)
    if sameBindingKeys(current, keys) then return true end
    for _, key in ipairs(current) do
        if not changeBinding(key, nil, context) then return false end
    end
    for _, key in ipairs(keys) do
        if not changeBinding(key, captureBindingAction, context) then return false end
    end

    return sameBindingKeys(captureBindingKeys(context), keys)
end

local function assignCaptureKey(key)
    local context = captureBindingContext()
    local oldKeys = captureBindingKeys(context)
    if key == oldKeys[1] then
        stopCaptureKeyListening()
        return
    end

    local conflict = GetBindingAction(key, nil, context)
    local activeAction = GetBindingAction(key, true)
    if (conflict and conflict ~= "" and conflict ~= captureBindingAction)
        or (activeAction and activeAction ~= "" and activeAction ~= captureBindingAction) then
        keybindButton:SetText("Key already assigned. Try another key or Esc")
        return
    end

    local newKeys = {key}
    local replacesPrimary = true
    for _, oldKey in ipairs(oldKeys) do
        if oldKey == key then replacesPrimary = false end
    end
    for index, oldKey in ipairs(oldKeys) do
        if oldKey ~= key and (index > 1 or not replacesPrimary) then
            newKeys[#newKeys + 1] = oldKey
        end
    end

    local bindingSet = GetCurrentBindingSet()
    local changed = setCaptureBindingKeys(context, newKeys)
    local saved = false
    if changed then
        local ok, result = pcall(SaveBindings, bindingSet)
        saved = ok and result ~= false
    end
    if saved then
        stopCaptureKeyListening()
        return
    end

    local restored = setCaptureBindingKeys(context, oldKeys)
    if changed and restored then pcall(SaveBindings, bindingSet) end
    if restored then
        keybindButton:SetText("Could not save keybind. Try another key or Esc")
    else
        stopCaptureKeyListening()
        keybindButton:SetText("Could not restore keybind. Check WoW settings")
    end
end

local function onCaptureKeyInput(_, input)
    if InCombatLockdown() or input == "ESCAPE" then
        stopCaptureKeyListening()
        return
    end
    local key = GetConvertedKeyOrButton(input)
    if not IsKeyPressIgnoredForBinding(key) then
        assignCaptureKey(CreateKeyChordStringUsingMetaKeyState(key))
    end
end

local function startCaptureKeyListening()
    if listeningForCaptureKey then
        stopCaptureKeyListening()
        return
    end
    if InCombatLockdown() then
        keybindButton:SetText("Change the capture keybind after combat")
        return
    end
    edit:ClearFocus()
    if copyEdit then copyEdit:ClearFocus() end
    listeningForCaptureKey = true
    keybindListener:SetScript("OnKeyDown", onCaptureKeyInput)
    keybindButton:SetText("Press a key or Esc to cancel")
end

local function registerBindingEvents()
    if bindingEvents then return end
    bindingEvents = CreateFrame("Frame")
    bindingEvents:RegisterEvent("UPDATE_BINDINGS")
    bindingEvents:RegisterEvent("PLAYER_REGEN_DISABLED")
    bindingEvents:RegisterEvent("PLAYER_REGEN_ENABLED")
    bindingEvents:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_REGEN_DISABLED" then
            stopCaptureKeyListening()
        elseif not listeningForCaptureKey then
            refreshCaptureKeybindButton()
        end
    end)
end

local function createWindow(name, title, width, height)
    local frame = CreateFrame("Frame", name, UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    frame:SetSize(width, height)
    frame:SetPoint("CENTER")
    frame:SetBackdrop({
        bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        tile = true, tileSize = 32, edgeSize = 32,
        insets = {left = 8, right = 8, top = 8, bottom = 8},
    })
    frame:SetBackdropColor(0.40, 0.28, 0.18, 1)
    frame:SetBackdropBorderColor(0.78, 0.61, 0.38, 1)
    local heading = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    heading:SetPoint("TOP", 0, -14)
    heading:SetText(title)
    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -4, -4)
    close:SetScript("OnClick", function() frame:Hide() end)
    return frame
end

function addon.Refresh()
    if not rows then return end
    for i, row in ipairs(rows) do
        local capture = db.history[i]
        if capture then
            local zone = capture.name and capture.name ~= "" and capture.name or (capture.zone ~= "" and capture.zone or "Unknown location")
            local text = capture.x and capture.y and string.format("%s  |  %.2f, %.2f", zone, capture.x, capture.y) or zone
            if capture.timestamp then
                local ok, timestamp = pcall(date, "%x %H:%M:%S", capture.timestamp)
                if ok and timestamp then text = text .. "  |  " .. timestamp end
            end
            row:SetText(text)
            row:Show()
        else
            row:Hide()
        end
    end
end

function addon.InitUI(saved)
    db = saved
    window = createWindow("ForeverVistasCaptureWindow", "Forever Vistas Capture", 500, 465)
    keybindListener = CreateFrame("Frame", nil, window)
    window:SetScript("OnHide", stopCaptureKeyListening)
    window:SetScript("OnShow", refreshCaptureKeybindButton)

    rows = {}
    for i = 1, 10 do
        local index = i
        local row = CreateFrame("Button", nil, window, "UIPanelButtonTemplate")
        row:SetSize(460, 22)
        row:SetPoint("TOPLEFT", 20, -35 - (i - 1) * 25)
        row:SetScript("OnClick", function()
            local capture = db.history[index]
            if capture then
                edit:SetText(addon.Encode(capture))
                edit:SetFocus()
                edit:HighlightText()
            end
        end)
        rows[i] = row
    end

    local optimizeQualityButton = CreateFrame("Button", nil, window, "UIPanelButtonTemplate")
    optimizeQualityButton:SetSize(220, 22)
    optimizeQualityButton:SetPoint("BOTTOMLEFT", 20, 112)
    optimizeQualityButton:SetText("Optimise Screenshot Quality")
    optimizeQualityButton:SetScript("OnClick", function()
        addon.OptimizeScreenshotQuality()
        addon.RefreshScreenshotQualityControls()
    end)

    qualityRevertButton = CreateFrame("Button", nil, window, "UIPanelButtonTemplate")
    qualityRevertButton:SetSize(220, 22)
    qualityRevertButton:SetPoint("BOTTOMRIGHT", -20, 112)
    qualityRevertButton:SetText("Revert Screenshot Quality")
    qualityRevertButton:SetScript("OnClick", function()
        addon.RevertScreenshotQuality()
        addon.RefreshScreenshotQualityControls()
    end)

    keybindButton = CreateFrame("Button", nil, window, "UIPanelButtonTemplate")
    keybindButton:SetSize(460, 22)
    keybindButton:SetPoint("BOTTOMLEFT", 20, 76)
    keybindButton:SetScript("OnClick", startCaptureKeyListening)
    refreshCaptureKeybindButton()
    registerBindingEvents()

    local label = window:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    label:SetPoint("BOTTOMLEFT", 20, 47)
    label:SetText("Select a capture, then press Ctrl+C:")

    edit = CreateFrame("EditBox", nil, window, "InputBoxTemplate")
    edit:SetHeight(24)
    edit:SetPoint("BOTTOMLEFT", 20, 17)
    edit:SetPoint("BOTTOMRIGHT", -20, 17)
    edit:SetAutoFocus(false)
    edit:SetScript("OnEscapePressed", edit.ClearFocus)

    addon.RefreshScreenshotQualityControls()

    copyWindow = createWindow("ForeverVistasCaptureCopyWindow", "Copy capture code", 420, 110)

    local copyLabel = copyWindow:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    copyLabel:SetPoint("TOPLEFT", 20, -35)
    copyLabel:SetText("Press Ctrl+C to copy:")

    copyEdit = CreateFrame("EditBox", nil, copyWindow, "InputBoxTemplate")
    copyEdit:SetSize(380, 24)
    copyEdit:SetPoint("BOTTOMLEFT", 20, 17)
    copyEdit:SetAutoFocus(false)
    copyEdit:SetScript("OnEscapePressed", function() copyWindow:Hide() end)
    copyWindow:Hide()

    addon.Refresh()
    window:Hide()
end

function addon.RefreshScreenshotQualityControls()
    if not qualityRevertButton then return end
    local backup = db and db.screenshotQualityBackup
    local canRevert = type(backup) == "table"
        and type(backup.format) == "string"
        and type(backup.quality) == "string"
    qualityRevertButton:SetEnabled(canRevert)
end

function addon.ShowWelcome()
    local welcome = createWindow("ForeverVistasCaptureWelcome", "Welcome to Forever Vistas Capture", 460, 330)

    local instructions = welcome:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    instructions:SetPoint("TOPLEFT", 20, -40)
    instructions:SetPoint("RIGHT", -20, 0)
    instructions:SetJustifyH("LEFT")
    instructions:SetText("|cffffd1001. Capture a vista|r\nType /fv capture or use your assigned keybinding. The addon takes a screenshot and records your current zone and coordinates.\n\n|cffffd1002. Copy your location|r\nType /fv or open the addon through the Addon Compartment. Select your capture and press Ctrl+C to copy its location code.\n\n|cffffd1003. Share your screenshot|r\nVisit forevervistas.org, upload your screenshot, and paste the location code. Your zone and coordinates will be filled in automatically.")

    local close = CreateFrame("Button", nil, welcome, "UIPanelButtonTemplate")
    close:SetSize(100, 22)
    close:SetPoint("BOTTOM", 0, 16)
    close:SetText("Got it")
    close:SetScript("OnClick", function() welcome:Hide() end)
    welcome:Show()
end

function addon.ShowCopy(capture)
    if not copyWindow then return end
    copyEdit:SetText(addon.Encode(capture))
    copyWindow:Show()
    copyEdit:SetFocus()
    copyEdit:HighlightText()
end

function addon.HideCopy()
    if copyWindow then copyWindow:Hide() end
end

function addon.Toggle()
    if not window then return end
    if window:IsShown() then window:Hide() else addon.Refresh(); window:Show() end
end

function ForeverVistasCapture_CompartmentClick()
    addon.Toggle()
end
