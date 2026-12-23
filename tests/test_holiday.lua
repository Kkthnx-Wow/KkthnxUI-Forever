-- December decorations on the options window: on every December, gone from
-- January 1st.

local env = sandbox.env
local month = 12
env.date = function(fmt)
	if fmt == "*t" then
		return { year = 2026, month = month, day = 1 }
	end
	return ""
end

local K = sandbox:loadCore()
sandbox:setupConfig({})
K.GUI = K.GUI or {} -- Widgets.lua makes it in game
-- The file keeps CreateFrame from load time, so the stand-in goes in first.
local realCreateFrame, standIn = env.CreateFrame, nil
env.CreateFrame = function(...)
	return (standIn or realCreateFrame)(...)
end
local mouseX, mouseY = 0, 5000
env.GetCursorPosition = function()
	return mouseX, mouseY
end
sandbox:load("Config/GUI/Holiday.lua")
local GUI = K.GUI

month = 12
check(GUI.IsHolidaySeason() == true, "December shows the decorations")
month = 1
check(GUI.IsHolidaySeason() == false, "January 1st takes them away")
month = 11
check(GUI.IsHolidaySeason() == false, "November has none")

-- Out of season nothing is built and the window keeps its normal clamp.
local clamp
local window = {
	GetFrameLevel = function()
		return 5
	end,
	SetClampRectInsets = function(_, ...)
		clamp = { ... }
	end,
}
GUI.AddHolidayDecor(window)
check(clamp == nil, "out of season the window is left alone")

-- Snow: built in season only, between the panels' fill and what is on them.
local function Frame(level, w, h)
	local f = realCreateFrame("Frame")
	f.level, f.w, f.h, f.textures = level, w or 900, h or 600, {}
	function f:GetFrameLevel()
		return self.level
	end
	function f:SetFrameLevel(n)
		self.level = n
	end
	function f:GetWidth()
		return self.w
	end
	function f:GetHeight()
		return self.h
	end
	function f:GetLeft()
		return 100
	end
	function f:GetTop()
		return 800
	end
	function f:GetEffectiveScale()
		return 0.5
	end
	function f:SetScript(name, fn)
		self[name] = fn
	end
	function f:SetShown(v)
		self.shownNow = v and true or false
	end
	function f:CreateTexture()
		local t = {}
		function t:SetTexture(v)
			self.file = v
		end
		function t:SetSize(v)
			self.size = v
		end
		function t:SetPoint(_, _, _, x, y)
			self.x, self.y = x, y
		end
		function t:SetAlpha(v)
			self.alpha = v
		end
		function t:SetRotation(v)
			self.rotation = v
		end
		function t:SetShown(v)
			self.shown = v
		end
		function t:Show()
			self.shown = true
		end
		function t:Hide()
			self.shown = false
		end
		function t:SetHeight(v)
			self.height = v
		end
		function t:SetWidth() end
		function t:SetTexCoord(_, right)
			self.right = right
		end
		function t:SetParent(v)
			self.parent = v
		end
		function t:ClearAllPoints() end
		function t:SetAllPoints() end
		self.textures[#self.textures + 1] = t
		return t
	end
	return f
end
local made = {}
standIn = function()
	local f = Frame(0)
	made[#made + 1] = f
	return f
end
local C = env.KkthnxUI[2]
local main, nav, content, close = Frame(5), Frame(6), Frame(6), Frame(6)
nav.KKUI_Background, content.KKUI_Background = nav:CreateTexture(), content:CreateTexture()

GUI.AddHolidaySnow(main, { nav, content }, { close })
check(#made == 0 and nav.level == 6 and close.level == 6, "out of season the panels are left alone")

month = 12
C.General.HolidaySnow = false
GUI.AddHolidaySnow(main, { nav, content }, { close })
check(#made == 0, "switched off, no snow is built")
C.General.HolidaySnow = true
GUI.UpdateHolidaySnow()
local snow = made[4]
check(snow and snow.shownNow, "the switch starts the snow at once")
check(nav.KKUI_Background.parent.level < snow.level and snow.level < nav.level and snow.level < content.level and snow.level < close.level, "it falls over the fill and behind the panels and buttons")
check(#snow.textures == math.floor(900 * 600 / 6000), "the window's size sets how much: " .. #snow.textures)

local function Inside()
	for _, t in ipairs(snow.textures) do
		if t.y > 20 or t.y < -snow.h - 50 or t.x < -50 or t.x > snow.w + 50 or t.alpha < 0 or t.alpha > 0.5 then
			return false
		end
	end
	return true
end
snow:OnUpdate(0.02)
local first = snow.textures[1].y
snow:OnUpdate(0.02)
check(snow.textures[1].y < first, "flakes fall")
local inside = true
for _ = 1, 6000 do
	snow:OnUpdate(0.05)
	inside = inside and Inside()
end
check(inside, "five minutes on, every flake is still in the window")
local low, high = 0, 0
for _, t in ipairs(snow.textures) do
	if -t.y < 300 then
		high = high + 1
	else
		low = low + 1
	end
end
check(low > 12 and high > 12, "and still spread from top to bottom: " .. high .. "/" .. low)
local before = snow.textures[1].y
snow:OnUpdate(5)
check(math.abs(snow.textures[1].y - before) < 6 or snow.textures[1].y > before, "a long hitch does not throw them down the window")

snow.w, snow.h = 4000, 2000
snow:OnSizeChanged()
check(#snow.textures == 150, "a huge window stops at the limit")
snow.w, snow.h = 900, 600
snow:OnSizeChanged()
local visible = 0
for _, t in ipairs(snow.textures) do
	visible = visible + (t.shown and 1 or 0)
end
check(visible == 90, "and a smaller one hides the rest: " .. visible)

-- The piles: three pieces on each panel, after the fill.
local pile = nav.textures[3]
check(pile.y == 1.25 and nav.textures[4].y == 1.25, "it rests on the border line")
check(nav.textures[2].right % 0.5 == 0, "its middle stops where the end pieces fit")
check(pile.height == 8, "five minutes of snow has piled up to its full height")
snow:OnShow()
snow:OnUpdate(0.02)
check(pile.height == 8 and pile.shown, "and it is still there when the window opens again")

-- The mouse: cursor at 450, 300 in the window, which is (550, 500) at half scale.
mouseX, mouseY = 550 * 0.5, 500 * 0.5
for _ = 1, 200 do
	snow:OnUpdate(0.02)
end
local near = 0
for _, t in ipairs(snow.textures) do
	if t.shown and (t.x - 450) ^ 2 + (-t.y - 300) ^ 2 < 15 ^ 2 then
		near = near + 1
	end
end
check(near == 0, "flakes keep off the cursor")
mouseX, mouseY = 0, 5000

-- The blizzard.
local function Falling()
	local n = 0
	for _, t in ipairs(snow.textures) do
		n = n + (t.shown and 1 or 0)
	end
	return n
end
GUI.StartBlizzard()
check(Falling() == 270, "a blizzard has three times the snow: " .. Falling())
GUI.StartBlizzard()
check(Falling() == 270, "clicking again does not add more")
for _ = 1, 1500 do
	snow:OnUpdate(0.05)
end
check(Falling() == 90, "and only the usual snow is left after it: " .. Falling())

C.General.HolidaySnow = false
GUI.UpdateHolidaySnow()
check(pile.shown == false, "the switch clears the piles")
GUI.StartBlizzard()
check(Falling() == 90, "and the snowman does nothing without snow")
check(snow.shownNow == false, "the switch stops it at once")
standIn = nil
