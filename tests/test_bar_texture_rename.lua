-- The "KkthnxUI" bar texture shipped in 1.1.17 and is now "KkthnxUI Blizzard",
-- the same picture at a higher resolution (Core/Media.lua). A saved profile that
-- picked it must keep that look, not fall back to the default bar.

local env = sandbox.env
sandbox:loadCore()
local C = sandbox:setupConfig({
	profiles = { Default = { Unitframe = { Texture = "KkthnxUI" } } },
})
local K = env.KkthnxUI[1]

check(C.Unitframe.Texture == "KkthnxUI Blizzard", "a saved KkthnxUI bar loads as KkthnxUI Blizzard")
check(env.KkthnxUIDB.profiles.Default.Unitframe.Texture == "KkthnxUI Blizzard", "the saved profile is rewritten")
check(K.GetTexture(C.Unitframe.Texture):find("KkthnxUI_Blizzard", 1, true) ~= nil, "the bar art is the Blizzard file")
check(#sandbox.errors == 0, "no errors")
