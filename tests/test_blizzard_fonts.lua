-- Use Font in Blizzard Windows: only fonts in the game's standard face change,
-- each keeps its size and outline, and nothing happens while it is off or the
-- chosen font is the game's own.

local env = sandbox.env
local FRIZ, ARIAL, PICK = "Fonts\\FRIZQT__.TTF", "Fonts\\ARIALN.TTF", "Interface\\AddOns\\Test\\Pick.ttf"

local function newFont(file, size, flags)
	local state = { file = file, size = size, flags = flags }
	return {
		GetObjectType = function()
			return "Font"
		end,
		GetFont = function()
			return state.file, state.size, state.flags
		end,
		SetFont = function(_, f, s, fl)
			state.file, state.size, state.flags = f, s, fl
		end,
	}
end

env.STANDARD_TEXT_FONT = FRIZ
-- The scan also looks at _G itself. The sandbox stores every unknown name it is
-- asked for, and a name added in the middle of the walk can make it skip a font.
env.GetObjectType = false
env.TestFontNormal = newFont(FRIZ, 12, "")
env.TestFontOutline = newFont("fonts/frizqt__.ttf", 18, "OUTLINE") -- other case and slash
env.TestNumberFont = newFont(ARIAL, 14, "OUTLINE")
-- A global table that throws on any unknown key must not stop the scan.
env.TestAngryTable = setmetatable({}, {
	__index = function()
		error("no")
	end,
})

local K = sandbox:loadCore()
local C = sandbox:setupConfig({})
K.GetFont = function(name)
	return name == "Pick" and PICK or FRIZ
end
local module = {
	RegisterEvent = function(self, event)
		self.event = event
	end,
}

-- Off: nothing changes.
C.General.BlizzardFonts = false
C.General.Font = "Pick"
K.SetupBlizzardFonts(module)
check(env.TestFontNormal:GetFont() == FRIZ, "off leaves Blizzard's fonts alone")
check(module.event == nil, "off listens for nothing")

-- On, but the chosen font is the game's own: nothing to do.
C.General.BlizzardFonts = true
C.General.Font = "Normal"
K.SetupBlizzardFonts(module)
check(env.TestFontNormal:GetFont() == FRIZ and module.event == nil, "the game font picked does nothing")

-- On with another font: standard-face fonts swap, keeping size and outline.
C.General.Font = "Pick"
K.SetupBlizzardFonts(module)
local file, size, flags = env.TestFontNormal:GetFont()
check(file == PICK and size == 12 and flags == "", "a standard font takes the chosen face, same size")
file, size, flags = env.TestFontOutline:GetFont()
check(file == PICK and size == 18 and flags == "OUTLINE", "path case and slashes don't matter, outline kept")
file, size, flags = env.TestNumberFont:GetFont()
check(file == ARIAL and size == 14, "a font in another face is left alone")
check(module.event == "ADDON_LOADED", "Blizzard addons loading later are picked up")

-- A font object a Blizzard addon brings later is swapped by the next scan;
-- ones already done are not looked at again.
env.TestLateFont = newFont(FRIZ, 16, "")
check(K.ScanBlizzardFonts() == 1, "the next scan only looks at the new font")
check(env.TestLateFont:GetFont() == PICK, "a late font is swapped")
