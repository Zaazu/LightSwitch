local _, ns = ...

-- Complete English fallback catalog (Forever 1.60.1).
-- Keep SavedVariables keys, Settings variable IDs, and slash command tokens unlocalized.
local L = {
    ADDON_TITLE = "LightSwitch",
    STATE_ON = "ON",
    STATE_OFF = "OFF",

    -- Chat messages
    CHAT_PREFIX = "|cff33ff99LightSwitch:|r ",
    MSG_ENABLED = "ON",
    MSG_DISABLED = "OFF",
    MSG_MANUAL_OVERRIDE = "Manual video setting adjustment detected. LightSwitch toggled OFF.",
    MSG_LIBDBICON_MISSING = "LibDBIcon-1.0 not found. Check your Libs folder and .toc paths.",
    MSG_RESET_DEFAULTS = "Sliders reset to default values (Contrast: %d%%, Brightness: %d%%, Gamma: %.1f).",
    MSG_USAGE = "Usage: /light or /lightswitch to toggle, /light settings for quick panel, or /light options for Blizzard Options.",
    MSG_OPTIONS_UNAVAILABLE = "Blizzard Options panel is unavailable in this client state. Use /light settings instead.",
    MSG_CANNOT_OPEN_IN_COMBAT = "Cannot open Blizzard Options during combat.",

    -- Minimap tooltip
    TOOLTIP_TITLE = "LightSwitch: %s",
    TOOLTIP_LEFT_CLICK = "Left-click to toggle",
    TOOLTIP_RIGHT_CLICK = "Right-click to open settings",

    -- Settings & Controls
    SETTINGS_TITLE = "LightSwitch Settings",
    SETTING_ENABLED = "Enable LightSwitch",
    SETTING_ENABLED_TOOLTIP = "Toggle your custom Contrast, Brightness, and Gamma preset on or off.",
    SETTING_CONTRAST = "Contrast",
    SETTING_CONTRAST_TOOLTIP = "Custom Contrast percentage applied while LightSwitch is ON.",
    SETTING_BRIGHTNESS = "Brightness",
    SETTING_BRIGHTNESS_TOOLTIP = "Custom Brightness percentage applied while LightSwitch is ON.",
    SETTING_GAMMA = "Gamma",
    SETTING_GAMMA_TOOLTIP = "Custom Gamma value applied while LightSwitch is ON.",
    SETTING_SHOW_MINIMAP = "Show Minimap Button",
    SETTING_SHOW_MINIMAP_TOOLTIP = "Show or hide the LightSwitch minimap button.",
    BUTTON_RESET_DEFAULTS = "Reset to Defaults",
    BUTTON_RESET_DEFAULTS_TOOLTIP = "Reset Contrast, Brightness, and Gamma sliders to their default values.",
}

ns.L = setmetatable(L, {
    __index = function(_, key)
        return key
    end,
})
