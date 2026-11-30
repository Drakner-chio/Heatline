-- Heatline: translations. L["English text"] gives the text in the game's
-- language, or the English key itself. Keys are whole English texts; format
-- codes stay in the same order (Lua's format has no positional %1$s).
local _, ns = ...

ns.TRANSLATIONS = ns.TRANSLATIONS or {}

local L = setmetatable({}, {
    __index = function(t, key)
        local lang = ns.TRANSLATIONS[ns.locale or (GetLocale and GetLocale()) or "enUS"]
        local v = lang and lang[key]
        return v or key
    end,
})
ns.L = L
