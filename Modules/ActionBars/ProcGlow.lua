--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/ActionBars/ProcGlow.lua
	Purpose:
		Draw the spell activation (proc) glow on our action buttons.
		LibActionButtonKit tracks which buttons should glow and reports it through
		its GlowShown and GlowHidden callbacks. We draw the glow with LibGlowKit in
		the chosen style: a pixel ring or an autocast sparkle in the palette gold,
		or the client's own spell alert for "Default".
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("ActionBars")

local ipairs = ipairs
local next = next
local pairs = pairs

local Glow = LibStub and LibStub("LibGlowKit-1.0", true)
local GLOW_KEY = "KKUI_Proc"
-- How far the Pixel ring's frame sits outside the button edge. Our border art
-- draws its solid line from about 1.6px outside the button edge to 0.6px inside
-- it, and the 2px ring runs from this offset inward, so 1 lays it on the line.
local PIXEL_OFFSET = 1
-- Frame levels above the button for the glow. The border is drawn on the
-- button itself and the hover highlight sits 3 above it, so the glow goes
-- above both.
local GLOW_LEVEL = 4

-- The saved style names stay as they were, so existing settings keep working.
local function Styles(color)
	local options = {
		Default = { key = GLOW_KEY, level = GLOW_LEVEL },
		Autocast = { key = GLOW_KEY, level = GLOW_LEVEL, color = color },
		-- A ring of moving segments around the button, pushed PIXEL_OFFSET out
		-- from the edge so it runs on our border band rather than over the icon.
		Pixel = { key = GLOW_KEY, level = GLOW_LEVEL, color = color, lines = 8, thickness = 2, period = 4, offset = PIXEL_OFFSET },
	}
	local kit = { Default = "Proc", Autocast = "Sparkle", Pixel = "Pixel" }
	local styles = {}
	for name, opts in pairs(options) do
		local kind = kit[name]
		styles[name] = {
			start = function(button)
				Glow.Show(button, kind, opts)
			end,
			stop = function(button)
				Glow.Hide(button, GLOW_KEY)
			end,
		}
	end
	return styles
end

-- Buttons a real proc is lighting right now, so the test never switches one off.
local procLit = {}
-- Buttons the test lit, to undo exactly those.
local testLit = {}
-- How many bar 1 buttons the test lights.
local TEST_BUTTONS = 3

function Module:SetupProcGlow()
	if not Glow then
		return
	end
	local color = { K.Colors.gold[1], K.Colors.gold[2], K.Colors.gold[3], 1 }
	local styles = Styles(color)
	-- Auto matches the border. The Pixel ring is drawn to sit on the thin pixel
	-- border line, so it goes with the thin line styles. The thicker KkthnxUI and
	-- AzeriteUI borders take the game's own alert, which is made for a framed
	-- button.
	local choice = C.ActionBar.ProcGlow or "Auto"
	if choice == "Auto" then
		local border = K.GetBorderStyle()
		choice = (border == "KkthnxUI_Pixel" or border == "KkthnxUI_Blank" or border == "ShestakUI" or border == "ShestakUI_Shadow") and "Pixel" or "Default"
	end
	local style = styles[choice] or styles.Default
	self.procStyle = style

	self.Kit.RegisterCallback(self, "GlowShown", function(_, button)
		procLit[button] = true
		style.start(button)
	end)
	self.Kit.RegisterCallback(self, "GlowHidden", function(_, button)
		procLit[button] = nil
		-- A button the test is lighting keeps its glow until the test ends.
		if not testLit[button] then
			style.stop(button)
		end
	end)
end

-- /kk proctest. Lights the first few shown bar 1 buttons with the chosen glow
-- style, so it can be checked without waiting for a proc. Run it again to stop.
-- The glow is drawn on its own frames, so this is safe in combat.
function Module:ToggleProcTest()
	local style = self.procStyle
	local bar = self.bars and self.bars.Bar1
	if not (style and bar) then
		K.Print(L["The proc glow needs the KkthnxUI action bars."])
		return
	end

	if next(testLit) then
		for button in pairs(testLit) do
			testLit[button] = nil
			if not procLit[button] then
				style.stop(button)
			end
		end
		K.Print(L["Proc glow test off."])
		return
	end

	local lit = 0
	for _, button in ipairs(bar.buttons) do
		if lit >= TEST_BUTTONS then
			break
		end
		if button:IsShown() then
			testLit[button] = true
			style.start(button)
			lit = lit + 1
		end
	end
	if lit == 0 then
		K.Print(L["Bar 1 has no shown buttons to light."])
		return
	end
	K.Print(L["Proc glow test on. Type /kk proctest again to stop."])
end
