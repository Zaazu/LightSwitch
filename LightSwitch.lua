local addonName, ns = ...
local L = ns.L

-------------------------------------------------------------------------------
-- Constants & Defaults
-------------------------------------------------------------------------------
local ICON_OFF      = "Interface\\AddOns\\LightSwitch\\Media\\Lightbulb_off.blp"
local ICON_ON       = "Interface\\AddOns\\LightSwitch\\Media\\Lightbulb_on.blp"
local SOUND_ON      = "Interface\\AddOns\\LightSwitch\\Media\\Light_On.mp3"
local SOUND_OFF     = "Interface\\AddOns\\LightSwitch\\Media\\Light_Off.mp3"
local SOUND_CHANNEL = "SFX"

local DEFAULTS = {
    enabled = false,
    contrast = 83,    -- Percentage: 0 to 100
    brightness = 63,  -- Percentage: 0 to 100
    gamma = 1.1,      -- Range: 0.3 to 2.8
    soundOn = SOUND_ON,
    soundOff = SOUND_OFF,
    minimap = {
        hide = false,
        minimapPos = 225,
    },
    backup = nil,     -- Populated from live system CVars before enabling
}

-- Stable internal Settings variable IDs (never localize)
local SETTING_VAR = {
    ENABLED    = "LIGHTSWITCH_ENABLED",
    CONTRAST   = "LIGHTSWITCH_CONTRAST",
    BRIGHTNESS = "LIGHTSWITCH_BRIGHTNESS",
    GAMMA      = "LIGHTSWITCH_GAMMA",
    MINIMAP    = "LIGHTSWITCH_SHOW_MINIMAP",
}

-- Map lower-case CVar names/keys from CVAR_UPDATE to canonical CVar names
local TRACKED_CVARS = {
    contrast = "contrast",
    brightness = "brightness",
    gamma = "gamma",
}

-- Tolerance when comparing floating-point CVar values
local EPSILON = {
    contrast = 0.5,
    brightness = 0.5,
    gamma = 0.05,
}

ns.db = nil
ns.ldbObject = nil
ns.ldbi = nil
ns.settingsCategory = nil
ns.isApplyingCVars = false
ns.isSyncingSettings = false
ns.combatQueue = {}

-------------------------------------------------------------------------------
-- Capability Probes & Secret-Value Guards (Forever 1.60.1)
-------------------------------------------------------------------------------

-- Guard against secret values before any comparison, branch, or print
local function IsSecret(value)
    if type(issecretvalue) == "function" then
        return issecretvalue(value)
    end
    return false
end

-- Probe C_CVar API availability (Forever 1.60.1)
local function SafeGetCVar(name)
    local rawValue
    if type(C_CVar) == "table" and type(C_CVar.GetCVar) == "function" then
        rawValue = C_CVar.GetCVar(name)
    elseif type(GetCVar) == "function" then
        rawValue = GetCVar(name)
    end

    if IsSecret(rawValue) or rawValue == nil then
        return nil
    end
    return tonumber(rawValue)
end

local function SafeSetCVar(name, value)
    if value == nil or IsSecret(value) then
        return false
    end

    local strValue = tostring(value)
    if type(C_CVar) == "table" and type(C_CVar.SetCVar) == "function" then
        return C_CVar.SetCVar(name, strValue) == true
    elseif type(SetCVar) == "function" then
        return SetCVar(name, strValue) == true
    end
    return false
end

local function SafePlaySound(soundPath)
    if not soundPath or IsSecret(soundPath) then
        return
    end
    if type(PlaySoundFile) == "function" then
        PlaySoundFile(soundPath, SOUND_CHANNEL)
    end
end

local function PrintMessage(msg)
    if IsSecret(msg) then
        return
    end
    if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
        DEFAULT_CHAT_FRAME:AddMessage(L.CHAT_PREFIX .. tostring(msg))
    end
end

local function NotifyBlizzardSetting(variable)
    if ns.isSyncingSettings then
        return
    end
    if Settings and type(Settings.NotifyUpdate) == "function" then
        Settings.NotifyUpdate(variable)
    end
end

-- Queue closures if a protected frame operation needs to wait for combat end
function ns:RunOrDefer(func)
    if type(InCombatLockdown) == "function" and InCombatLockdown() then
        table.insert(ns.combatQueue, func)
    else
        func()
    end
end

-------------------------------------------------------------------------------
-- Core CVar & State Management
-------------------------------------------------------------------------------

local function RoundToStep(value, step)
    return math.floor((value / step) + 0.5) * step
end

local function Clamp(value, minVal, maxVal)
    if value < minVal then
        return minVal
    elseif value > maxVal then
        return maxVal
    end
    return value
end

-- Snapshot the user's current system CVars before LightSwitch applies its own
function ns:SaveOriginalCVars()
    if not ns.db then
        return
    end

    local currentContrast = SafeGetCVar("contrast")
    local currentBrightness = SafeGetCVar("brightness")
    local currentGamma = SafeGetCVar("gamma")

    ns.db.backup = {
        contrast = currentContrast or 50,
        brightness = currentBrightness or 50,
        gamma = currentGamma or 1.0,
    }
end

-- Apply the custom slider values to the game's system CVars
function ns:ApplyCustomCVars()
    if not ns.db then
        return
    end

    ns.isApplyingCVars = true
    SafeSetCVar("contrast", RoundToStep(ns.db.contrast, 1))
    SafeSetCVar("brightness", RoundToStep(ns.db.brightness, 1))
    SafeSetCVar("gamma", tonumber(string.format("%.1f", ns.db.gamma)))
    ns.isApplyingCVars = false
end

-- Restore the user's original system CVars from the saved backup
function ns:RestoreOriginalCVars()
    if not ns.db or not ns.db.backup then
        return
    end

    ns.isApplyingCVars = true
    if ns.db.backup.contrast ~= nil then
        SafeSetCVar("contrast", ns.db.backup.contrast)
    end
    if ns.db.backup.brightness ~= nil then
        SafeSetCVar("brightness", ns.db.backup.brightness)
    end
    if ns.db.backup.gamma ~= nil then
        SafeSetCVar("gamma", ns.db.backup.gamma)
    end
    ns.isApplyingCVars = false
end

-- Set the addon's active state (ON or OFF)
-- @param enable (boolean): Target state
-- @param isStartup (boolean): True when resuming state upon login/reload
-- @param isManualOverride (boolean): True when triggered by CVAR_UPDATE override
-- @param silent (boolean): True to suppress ON/OFF chat output
function ns:SetEnabled(enable, isStartup, isManualOverride, silent)
    if not ns.db then
        return
    end

    enable = not not enable

    if enable then
        -- Only capture a new backup when transitioning from OFF to ON
        -- (On reload/restart while already ON, preserve the existing pre-addon backup)
        if not isStartup or not ns.db.backup then
            ns:SaveOriginalCVars()
        end
        ns.db.enabled = true
        ns:ApplyCustomCVars()
        if not isStartup then
            SafePlaySound(ns.db.soundOn or SOUND_ON)
            if not silent then
                PrintMessage(L.MSG_ENABLED)
            end
        end
    else
        ns.db.enabled = false
        ns:RestoreOriginalCVars()
        if not isStartup then
            SafePlaySound(ns.db.soundOff or SOUND_OFF)
        end
        if isManualOverride then
            PrintMessage(L.MSG_MANUAL_OVERRIDE)
        elseif not isStartup and not silent then
            PrintMessage(L.MSG_DISABLED)
        end
    end

    ns:UpdateMinimapButton()
    NotifyBlizzardSetting(SETTING_VAR.ENABLED)
end

function ns:ToggleAddon(silent)
    if not ns.db then
        return
    end
    ns:SetEnabled(not ns.db.enabled, false, false, silent)
end

function ns:SetContrast(value)
    if not ns.db or type(value) ~= "number" then
        return
    end
    ns.db.contrast = Clamp(RoundToStep(value, 1), 0, 100)
    if ns.db.enabled then
        ns:ApplyCustomCVars()
    end
    ns:RefreshSlidersFromDB()
    NotifyBlizzardSetting(SETTING_VAR.CONTRAST)
end

function ns:SetBrightness(value)
    if not ns.db or type(value) ~= "number" then
        return
    end
    ns.db.brightness = Clamp(RoundToStep(value, 1), 0, 100)
    if ns.db.enabled then
        ns:ApplyCustomCVars()
    end
    ns:RefreshSlidersFromDB()
    NotifyBlizzardSetting(SETTING_VAR.BRIGHTNESS)
end

function ns:SetGamma(value)
    if not ns.db or type(value) ~= "number" then
        return
    end
    local rounded = tonumber(string.format("%.1f", Clamp(RoundToStep(value, 0.1), 0.3, 2.8)))
    ns.db.gamma = rounded
    if ns.db.enabled then
        ns:ApplyCustomCVars()
    end
    ns:RefreshSlidersFromDB()
    NotifyBlizzardSetting(SETTING_VAR.GAMMA)
end

function ns:SetMinimapShown(show)
    if not ns.db then
        return
    end
    if type(ns.db.minimap) ~= "table" then
        ns.db.minimap = { hide = false, minimapPos = DEFAULTS.minimap.minimapPos }
    end

    ns.db.minimap.hide = not show
    if ns.ldbi then
        if show and type(ns.ldbi.Show) == "function" then
            ns.ldbi:Show(addonName)
        elseif not show and type(ns.ldbi.Hide) == "function" then
            ns.ldbi:Hide(addonName)
        end
    end
    NotifyBlizzardSetting(SETTING_VAR.MINIMAP)
end

-------------------------------------------------------------------------------
-- Minimap Button UI (LibDBIcon-1.0)
-------------------------------------------------------------------------------

function ns:UpdateMinimapButton()
    local isOn = ns.db and ns.db.enabled
    local currentIcon = isOn and ICON_ON or ICON_OFF

    -- Update the LDB data object icon
    if ns.ldbObject then
        ns.ldbObject.icon = currentIcon
    end

    -- Also update the LibDBIcon button texture directly in case LibDataBroker-1.1
    -- callbacks are not present
    if ns.ldbi and type(ns.ldbi.GetMinimapButton) == "function" then
        local button = ns.ldbi:GetMinimapButton(addonName)
        if button and button.icon and button.icon.SetTexture then
            button.icon:SetTexture(currentIcon)
        end
    end
end

function ns:CreateMinimapButton()
    if ns.ldbi or not LibStub then
        return
    end

    local ldbi = LibStub("LibDBIcon-1.0", true)
    if not ldbi then
        PrintMessage(L.MSG_LIBDBICON_MISSING)
        return
    end

    local ldb = LibStub("LibDataBroker-1.1", true)
    local isOn = ns.db and ns.db.enabled

    local dataObjectSpec = {
        type = "launcher",
        text = L.ADDON_TITLE,
        icon = isOn and ICON_ON or ICON_OFF,
        OnClick = function(_, mouseButton)
            if IsSecret(mouseButton) then
                return
            end
            if mouseButton == "LeftButton" then
                ns:ToggleAddon(true)
            elseif mouseButton == "RightButton" then
                ns:ToggleSettingsPanel()
            end
        end,
        OnTooltipShow = function(tooltip)
            if not tooltip or not tooltip.AddLine then
                return
            end
            local stateText = (ns.db and ns.db.enabled) and L.STATE_ON or L.STATE_OFF
            tooltip:AddLine(string.format(L.TOOLTIP_TITLE, stateText), 1, 1, 1)
            tooltip:AddLine(L.TOOLTIP_LEFT_CLICK, 0.8, 0.8, 0.8)
            tooltip:AddLine(L.TOOLTIP_RIGHT_CLICK, 0.8, 0.8, 0.8)
        end,
    }

    if ldb and type(ldb.NewDataObject) == "function" then
        ns.ldbObject = ldb:NewDataObject(addonName, dataObjectSpec)
    else
        ns.ldbObject = dataObjectSpec
    end

    ns.ldbi = ldbi
    ldbi:Register(addonName, ns.ldbObject, ns.db.minimap)
    ns:UpdateMinimapButton()
end

-------------------------------------------------------------------------------
-- Built-in Blizzard Options Menu (Options -> AddOns -> LightSwitch)
-------------------------------------------------------------------------------

function ns:RegisterBlizzardSettings()
    if ns.settingsCategory or not ns.db then
        return
    end

    if not (Settings
        and type(Settings.RegisterVerticalLayoutCategory) == "function"
        and type(Settings.RegisterProxySetting) == "function"
        and type(Settings.RegisterAddOnCategory) == "function"
        and type(Settings.VarType) == "table") then
        return
    end

    local category, layout = Settings.RegisterVerticalLayoutCategory(L.ADDON_TITLE)
    if not category then
        return
    end

    local rightLabel = MinimalSliderWithSteppersMixin
        and MinimalSliderWithSteppersMixin.Label
        and MinimalSliderWithSteppersMixin.Label.Right

    -- 1. Enable LightSwitch
    if type(Settings.CreateCheckbox) == "function" then
        local enabledSetting = Settings.RegisterProxySetting(
            category,
            SETTING_VAR.ENABLED,
            Settings.VarType.Boolean,
            L.SETTING_ENABLED,
            DEFAULTS.enabled,
            function()
                return ns.db and ns.db.enabled or false
            end,
            function(value)
                ns.isSyncingSettings = true
                ns:SetEnabled(value, false, false, true)
                ns.isSyncingSettings = false
            end
        )
        Settings.CreateCheckbox(category, enabledSetting, L.SETTING_ENABLED_TOOLTIP)
    end

    -- 2. Contrast, Brightness, Gamma sliders
    if type(Settings.CreateSlider) == "function" and type(Settings.CreateSliderOptions) == "function" then
        local contrastSetting = Settings.RegisterProxySetting(
            category,
            SETTING_VAR.CONTRAST,
            Settings.VarType.Number,
            L.SETTING_CONTRAST,
            DEFAULTS.contrast,
            function()
                return ns.db and ns.db.contrast or DEFAULTS.contrast
            end,
            function(value)
                ns.isSyncingSettings = true
                ns:SetContrast(value)
                ns.isSyncingSettings = false
            end
        )
        local contrastOpts = Settings.CreateSliderOptions(0, 100, 1)
        if rightLabel and type(contrastOpts.SetLabelFormatter) == "function" then
            contrastOpts:SetLabelFormatter(rightLabel, function(v)
                return string.format("%d%%", RoundToStep(v, 1))
            end)
        end
        Settings.CreateSlider(category, contrastSetting, contrastOpts, L.SETTING_CONTRAST_TOOLTIP)

        local brightnessSetting = Settings.RegisterProxySetting(
            category,
            SETTING_VAR.BRIGHTNESS,
            Settings.VarType.Number,
            L.SETTING_BRIGHTNESS,
            DEFAULTS.brightness,
            function()
                return ns.db and ns.db.brightness or DEFAULTS.brightness
            end,
            function(value)
                ns.isSyncingSettings = true
                ns:SetBrightness(value)
                ns.isSyncingSettings = false
            end
        )
        local brightnessOpts = Settings.CreateSliderOptions(0, 100, 1)
        if rightLabel and type(brightnessOpts.SetLabelFormatter) == "function" then
            brightnessOpts:SetLabelFormatter(rightLabel, function(v)
                return string.format("%d%%", RoundToStep(v, 1))
            end)
        end
        Settings.CreateSlider(category, brightnessSetting, brightnessOpts, L.SETTING_BRIGHTNESS_TOOLTIP)

        local gammaSetting = Settings.RegisterProxySetting(
            category,
            SETTING_VAR.GAMMA,
            Settings.VarType.Number,
            L.SETTING_GAMMA,
            DEFAULTS.gamma,
            function()
                return ns.db and ns.db.gamma or DEFAULTS.gamma
            end,
            function(value)
                ns.isSyncingSettings = true
                ns:SetGamma(value)
                ns.isSyncingSettings = false
            end
        )
        local gammaOpts = Settings.CreateSliderOptions(0.3, 2.8, 0.1)
        if rightLabel and type(gammaOpts.SetLabelFormatter) == "function" then
            gammaOpts:SetLabelFormatter(rightLabel, function(v)
                return string.format("%.1f", RoundToStep(v, 0.1))
            end)
        end
        Settings.CreateSlider(category, gammaSetting, gammaOpts, L.SETTING_GAMMA_TOOLTIP)
    end

    -- 3. Show Minimap Button
    if type(Settings.CreateCheckbox) == "function" then
        local minimapSetting = Settings.RegisterProxySetting(
            category,
            SETTING_VAR.MINIMAP,
            Settings.VarType.Boolean,
            L.SETTING_SHOW_MINIMAP,
            not DEFAULTS.minimap.hide,
            function()
                return not (ns.db and ns.db.minimap and ns.db.minimap.hide)
            end,
            function(value)
                ns.isSyncingSettings = true
                ns:SetMinimapShown(value)
                ns.isSyncingSettings = false
            end
        )
        Settings.CreateCheckbox(category, minimapSetting, L.SETTING_SHOW_MINIMAP_TOOLTIP)
    end

    -- 4. Reset to Defaults Button
    if layout and type(layout.AddInitializer) == "function" and type(CreateSettingsButtonInitializer) == "function" then
        local resetInitializer = CreateSettingsButtonInitializer(
            "",
            L.BUTTON_RESET_DEFAULTS,
            function()
                ns:ResetToDefaults()
            end,
            L.BUTTON_RESET_DEFAULTS_TOOLTIP,
            true
        )
        layout:AddInitializer(resetInitializer)
    end

    Settings.RegisterAddOnCategory(category)
    ns.settingsCategory = category
end

function ns:OpenBlizzardSettings()
    if type(InCombatLockdown) == "function" and InCombatLockdown() then
        PrintMessage(L.MSG_CANNOT_OPEN_IN_COMBAT)
        return
    end
    if ns.settingsCategory and Settings and type(Settings.OpenToCategory) == "function" then
        Settings.OpenToCategory(ns.settingsCategory:GetID())
    else
        PrintMessage(L.MSG_OPTIONS_UNAVAILABLE)
        ns:OpenSettingsPanel()
    end
end

-------------------------------------------------------------------------------
-- Quick Settings Popup UI (/light settings or Minimap Right-Click)
-------------------------------------------------------------------------------

-- Creates a self-contained Slider widget without relying on deprecated XML templates
local function CreateCustomSlider(parent, name, labelText, minVal, maxVal, step, formatFunc, onValueChanged)
    local container = CreateFrame("Frame", nil, parent)
    container:SetSize(240, 46)

    local title = container:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", container, "TOPLEFT", 0, 0)
    title:SetText(labelText)

    local valueText = container:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    valueText:SetPoint("TOPRIGHT", container, "TOPRIGHT", 0, 0)

    local slider = CreateFrame("Slider", name, container)
    slider:SetPoint("TOPLEFT", container, "TOPLEFT", 0, -18)
    slider:SetPoint("TOPRIGHT", container, "TOPRIGHT", 0, -18)
    slider:SetHeight(16)
    slider:SetOrientation("HORIZONTAL")
    slider:SetMinMaxValues(minVal, maxVal)
    slider:SetValueStep(step)
    if slider.SetObeyStepOnDrag then
        slider:SetObeyStepOnDrag(true)
    end
    slider:EnableMouse(true)

    -- Track background texture
    local trackBg = slider:CreateTexture(nil, "BACKGROUND")
    trackBg:SetPoint("LEFT", slider, "LEFT", 0, 0)
    trackBg:SetPoint("RIGHT", slider, "RIGHT", 0, 0)
    trackBg:SetHeight(6)
    trackBg:SetColorTexture(0.2, 0.2, 0.2, 0.9)

    -- Track border highlight
    local trackBorder = slider:CreateTexture(nil, "BORDER")
    trackBorder:SetPoint("TOPLEFT", trackBg, "TOPLEFT", -1, 1)
    trackBorder:SetPoint("BOTTOMRIGHT", trackBg, "BOTTOMRIGHT", 1, -1)
    trackBorder:SetColorTexture(0.45, 0.45, 0.45, 0.8)

    -- Thumb texture
    slider:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
    local thumb = slider:GetThumbTexture()
    if thumb then
        thumb:SetSize(24, 24)
    end

    local lowLabel = container:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    lowLabel:SetPoint("TOPLEFT", slider, "BOTTOMLEFT", 0, -1)
    lowLabel:SetText(formatFunc(minVal))

    local highLabel = container:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    highLabel:SetPoint("TOPRIGHT", slider, "BOTTOMRIGHT", 0, -1)
    highLabel:SetText(formatFunc(maxVal))

    slider:SetScript("OnValueChanged", function(self, rawVal)
        if IsSecret(rawVal) or rawVal == nil then
            return
        end
        local rounded = RoundToStep(rawVal, step)
        valueText:SetText(formatFunc(rounded))
        if not self.isUpdatingProgrammatically then
            onValueChanged(rounded)
        end
    end)

    container.slider = slider
    container.valueText = valueText
    container.step = step
    container.formatFunc = formatFunc

    function container:SetSliderValue(val)
        local rounded = RoundToStep(val, self.step)
        self.slider.isUpdatingProgrammatically = true
        if math.abs((self.slider:GetValue() or 0) - rounded) > 1e-6 then
            self.slider:SetValue(rounded)
        end
        self.valueText:SetText(self.formatFunc(rounded))
        self.slider.isUpdatingProgrammatically = false
    end

    return container
end

function ns:RefreshSlidersFromDB()
    if not ns.settingsFrame or not ns.db then
        return
    end
    ns.settingsFrame.contrastSlider:SetSliderValue(ns.db.contrast)
    ns.settingsFrame.brightnessSlider:SetSliderValue(ns.db.brightness)
    ns.settingsFrame.gammaSlider:SetSliderValue(ns.db.gamma)
end

function ns:ResetToDefaults()
    if not ns.db then
        return
    end

    ns.db.contrast = DEFAULTS.contrast
    ns.db.brightness = DEFAULTS.brightness
    ns.db.gamma = DEFAULTS.gamma

    ns:RefreshSlidersFromDB()
    NotifyBlizzardSetting(SETTING_VAR.CONTRAST)
    NotifyBlizzardSetting(SETTING_VAR.BRIGHTNESS)
    NotifyBlizzardSetting(SETTING_VAR.GAMMA)

    if ns.db.enabled then
        ns:ApplyCustomCVars()
    end

    PrintMessage(string.format(L.MSG_RESET_DEFAULTS, DEFAULTS.contrast, DEFAULTS.brightness, DEFAULTS.gamma))
end

function ns:CreateSettingsPanel()
    if ns.settingsFrame then
        return ns.settingsFrame
    end

    -- Capability probe: use BackdropTemplate if available, with solid texture fallback
    local template = nil
    if BackdropTemplateMixin then
        template = "BackdropTemplate"
    end

    local frame = CreateFrame("Frame", "LightSwitchSettingsFrame", UIParent, template)
    frame:SetSize(280, 260)
    frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    frame:SetFrameStrata("DIALOG")
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    frame:Hide()

    if frame.SetBackdrop then
        frame:SetBackdrop({
            bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
            edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
            tile = true,
            tileSize = 32,
            edgeSize = 24,
            insets = { left = 6, right = 6, top = 6, bottom = 6 },
        })
    else
        local bg = frame:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(frame)
        bg:SetColorTexture(0.08, 0.08, 0.08, 0.92)
    end

    -- Title
    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", frame, "TOPLEFT", 18, -16)
    title:SetText(L.SETTINGS_TITLE)

    -- Close Button
    local closeBtn = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -4, -4)
    closeBtn:SetScript("OnClick", function()
        frame:Hide()
    end)

    -- 1. Contrast Slider (0 to 100, Default: 83)
    local contrastSlider = CreateCustomSlider(
        frame,
        "LightSwitchContrastSlider",
        L.SETTING_CONTRAST,
        0,
        100,
        1,
        function(v) return string.format("%d%%", v) end,
        function(val)
            ns:SetContrast(val)
        end
    )
    contrastSlider:SetPoint("TOPLEFT", frame, "TOPLEFT", 20, -48)
    frame.contrastSlider = contrastSlider

    -- 2. Brightness Slider (0 to 100, Default: 63)
    local brightnessSlider = CreateCustomSlider(
        frame,
        "LightSwitchBrightnessSlider",
        L.SETTING_BRIGHTNESS,
        0,
        100,
        1,
        function(v) return string.format("%d%%", v) end,
        function(val)
            ns:SetBrightness(val)
        end
    )
    brightnessSlider:SetPoint("TOPLEFT", contrastSlider, "BOTTOMLEFT", 0, -12)
    frame.brightnessSlider = brightnessSlider

    -- 3. Gamma Slider (0.3 to 2.8, Default: 1.1)
    local gammaSlider = CreateCustomSlider(
        frame,
        "LightSwitchGammaSlider",
        L.SETTING_GAMMA,
        0.3,
        2.8,
        0.1,
        function(v) return string.format("%.1f", v) end,
        function(val)
            ns:SetGamma(val)
        end
    )
    gammaSlider:SetPoint("TOPLEFT", brightnessSlider, "BOTTOMLEFT", 0, -12)
    frame.gammaSlider = gammaSlider

    -- Reset to Defaults Button
    local resetBtn = CreateFrame("Button", "LightSwitchResetButton", frame, "UIPanelButtonTemplate")
    resetBtn:SetSize(140, 24)
    resetBtn:SetPoint("BOTTOM", frame, "BOTTOM", 0, 16)
    resetBtn:SetText(L.BUTTON_RESET_DEFAULTS)
    resetBtn:SetScript("OnClick", function()
        ns:ResetToDefaults()
    end)

    -- Allow closing with Escape key
    if type(UISpecialFrames) == "table" then
        table.insert(UISpecialFrames, "LightSwitchSettingsFrame")
    end

    ns.settingsFrame = frame
    ns:RefreshSlidersFromDB()
    return frame
end

function ns:OpenSettingsPanel()
    ns:RunOrDefer(function()
        local frame = ns:CreateSettingsPanel()
        ns:RefreshSlidersFromDB()
        frame:Show()
    end)
end

function ns:ToggleSettingsPanel()
    ns:RunOrDefer(function()
        local frame = ns:CreateSettingsPanel()
        if frame:IsShown() then
            frame:Hide()
        else
            ns:RefreshSlidersFromDB()
            frame:Show()
        end
    end)
end

-------------------------------------------------------------------------------
-- Slash Commands (/light and /lightswitch)
-------------------------------------------------------------------------------

SLASH_LIGHTSWITCH1 = "/light"
SLASH_LIGHTSWITCH2 = "/lightswitch"

SlashCmdList["LIGHTSWITCH"] = function(msg)
    if IsSecret(msg) then
        return
    end

    local trimmed = string.lower(string.match(msg or "", "^%s*(.-)%s*$") or "")
    if trimmed == "settings" then
        ns:OpenSettingsPanel()
    elseif trimmed == "options" or trimmed == "config" then
        ns:OpenBlizzardSettings()
    elseif trimmed == "" then
        ns:ToggleAddon()
    else
        PrintMessage(L.MSG_USAGE)
    end
end

-------------------------------------------------------------------------------
-- Event Handling (Single Frame + Table Dispatch)
-------------------------------------------------------------------------------

local eventFrame = CreateFrame("Frame")
local events = {}

function events:ADDON_LOADED(loadedAddon)
    if IsSecret(loadedAddon) or loadedAddon ~= addonName then
        return
    end

    -- Initialize or upgrade SavedVariables inside ADDON_LOADED
    if type(LightSwitchDB) ~= "table" then
        LightSwitchDB = {}
    end

    for k, v in pairs(DEFAULTS) do
        if type(v) == "table" then
            if type(LightSwitchDB[k]) ~= "table" then
                LightSwitchDB[k] = {}
            end
            for subK, subV in pairs(v) do
                if LightSwitchDB[k][subK] == nil then
                    LightSwitchDB[k][subK] = subV
                end
            end
        elseif LightSwitchDB[k] == nil then
            LightSwitchDB[k] = v
        end
    end

    ns.db = LightSwitchDB

    -- Create UI elements and register built-in Blizzard Options once SavedVariables are ready
    ns:CreateMinimapButton()
    ns:CreateSettingsPanel()
    ns:RegisterBlizzardSettings()

    eventFrame:UnregisterEvent("ADDON_LOADED")
end

function events:PLAYER_ENTERING_WORLD(isInitialLogin, isReloadingUi)
    if not ns.db then
        return
    end

    -- Resume saved ON/OFF state automatically across logins and UI reloads
    if (isInitialLogin or isReloadingUi) and ns.db.enabled then
        ns:SetEnabled(true, true, false)
    else
        ns:UpdateMinimapButton()
    end
end

function events:CVAR_UPDATE(cvarName, cvarValue)
    -- Ignore if LightSwitch is currently OFF or is in the middle of setting CVars itself
    if not ns.db or not ns.db.enabled or ns.isApplyingCVars then
        return
    end

    if IsSecret(cvarName) or IsSecret(cvarValue) or type(cvarName) ~= "string" then
        return
    end

    local key = TRACKED_CVARS[string.lower(cvarName)]
    if not key then
        return
    end

    -- Verify whether the live CVar value actually differs from our active slider target
    local liveValue = SafeGetCVar(key) or tonumber(cvarValue)
    local targetValue = ns.db[key]
    local tolerance = EPSILON[key] or 0.05

    if liveValue and targetValue and math.abs(liveValue - targetValue) > tolerance then
        -- Preserve the user's newly chosen value in the backup for the manually adjusted CVar
        -- so toggling OFF restores the other CVars without overwriting their manual change
        if type(ns.db.backup) == "table" then
            ns.db.backup[key] = liveValue
        end
        ns:SetEnabled(false, false, true)
    end
end

function events:PLAYER_REGEN_ENABLED()
    while #ns.combatQueue > 0 do
        local action = table.remove(ns.combatQueue, 1)
        if type(action) == "function" then
            action()
        end
    end
end

eventFrame:SetScript("OnEvent", function(self, event, ...)
    if IsSecret(event) then
        return
    end
    local handler = events[event]
    if handler then
        handler(self, ...)
    end
end)

eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
eventFrame:RegisterEvent("CVAR_UPDATE")
eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
