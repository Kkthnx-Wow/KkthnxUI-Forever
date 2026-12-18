-- The Test border style shipped in 1.1.17 and is now Rounded, in its own
-- folder (Core/Config.lua, Core/Border.lua). A saved profile that picked it
-- must keep it, not drop back to the default style.

local env = sandbox.env
sandbox:loadCore()
local C = sandbox:setupConfig({
	profiles = { Default = { General = { BorderStyle = "KkthnxUI_Test" } } },
})
local K = env.KkthnxUI[1]

check(C.General.BorderStyle == "KkthnxUI_Rounded", "a saved Test style loads as Rounded")
check(env.KkthnxUIDB.profiles.Default.General.BorderStyle == "KkthnxUI_Rounded", "the saved profile is rewritten")

local path = K.GetBorderMedia("Border")
check(path:find("\\KkthnxUI_Rounded\\Border.tga", 1, true) ~= nil, "the border art comes from the Rounded folder")

