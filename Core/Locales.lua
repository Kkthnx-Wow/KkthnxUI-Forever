--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Core/Locales.lua
	Purpose:
		L is a table whose missing keys fall back to the key itself, so enUS
		strings need no file and untranslated keys still read well. The files
		under Locales/ only fill in the active client language, which keeps
		memory and load time low.
-----------------------------------------------------------------------------]]

local K, L = KkthnxUI[1], KkthnxUI[3]

setmetatable(L, {
	__index = function(_, key)
		return key
	end,
})

K.GameLocale = GetLocale()

function K:RegisterLocale(locale, entries)
	if locale ~= K.GameLocale then
		return
	end
	for key, value in pairs(entries) do
		if value == true then
			-- true means "same as the key".
			value = key
		end
		rawset(L, key, value)
	end
end
