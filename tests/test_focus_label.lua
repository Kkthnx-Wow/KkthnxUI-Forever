-- The focus frame and the hunter's Focus resource share an English word but
-- not a translation, so the frame's labels use their own "Focus Frame" key.
-- Each locale file is loaded as the game would and its table captured.
local K = sandbox:loadCore()
sandbox:setupConfig({})

local captured = {}
local realRegister = K.RegisterLocale
K.RegisterLocale = function(_, locale, data)
	captured[locale] = data
end
for _, locale in ipairs({ "deDE", "frFR", "koKR", "ruRU", "zhCN", "zhTW" }) do
	K.GameLocale = "enUS"
	sandbox:load("Locales/" .. locale .. ".lua")
	check(captured[locale] == nil, locale .. " is skipped on another client")
	K.GameLocale = locale
	sandbox:load("Locales/" .. locale .. ".lua")
	local data = captured[locale]
	check(data ~= nil, locale .. " registers its strings")
	if data then
		check(type(data["Focus Frame"]) == "string", locale .. " has Focus Frame")
		check(data["Focus Frame"] ~= data["Focus"], locale .. " translates Focus Frame apart from the resource")
	end
end
K.RegisterLocale = realRegister
check(#sandbox.errors == 0, "no errors loading the locales")
