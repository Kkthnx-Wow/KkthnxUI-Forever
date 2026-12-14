-- The damage meter skin (Skins/DamageMeter.lua). In a fight the game hands back
-- the session timer's text as a secret, so a layout that read it to decide
-- where the title button goes left the button over the timer (seen in game on
-- 1.1.15). The timer now sits at the right of the header and nothing reads its
-- text. The breakdown window keeps a gap from the list, and each bar's trough
-- takes a dark shade of its colour like the unit frame bars.

local env = sandbox.env
sandbox:loadCore()
sandbox:setupConfig()
local K, C = env.KkthnxUI[1], env.KkthnxUI[2]
C.Unitframe.BarBackdrop = true
-- The shared button and border skins have their own tests, and reach into
-- Blizzard template parts these stand-ins do not have.
K.SkinButton = function() end
K.SkinCloseButton = function() end
K.SkinFoldButton = function() end
K.CreateBorder = function() end

local function Frame(kind, parent)
	return sandbox.newFrame(sandbox, kind or "Frame", nil, parent or env.UIParent)
end

-- A session window with the keys the skin reads.
local window = Frame("Frame")
window.Header = window:CreateTexture()
window.SessionTimer = window:CreateFontString()
window.MinimizeButton = Frame("Button", window)
window.SettingsDropdown = Frame("Button", window)
window.SessionDropdown = Frame("Button", window)
window.DamageMeterTypeDropdown = Frame("Button", window)
window.DamageMeterTypeDropdown.TypeName = window.DamageMeterTypeDropdown:CreateFontString()
window.MinimizeContainer = Frame("Frame", window)
window.MinimizeContainer.Background = window.MinimizeContainer:CreateTexture()
window.MinimizeContainer.NotActive = window.MinimizeContainer:CreateFontString()
window.SessionDropdown.SessionName = window.SessionDropdown:CreateFontString()
-- Keys a real window or entry may lack read as nil there, not as a method.
for _, key in ipairs({ "ForEachEntryFrame", "GetLocalPlayerEntry" }) do
	rawset(window, key, false)
end
window.IsMinimized = function()
	return false
end
window.SetMinimized = function() end

local source = Frame("Frame")
source.Background = source:CreateTexture()
rawset(source, "CloseButton", false)
rawset(source, "ForEachEntryFrame", false)
source.AnchorToSessionWindow = function(self, sessionWindow)
	self:ClearAllPoints()
	self:SetPoint("TOPLEFT", sessionWindow, "TOPRIGHT")
	self:SetPoint("BOTTOMLEFT", sessionWindow, "BOTTOMRIGHT")
end
window.GetSourceWindow = function()
	return source
end

env.DamageMeterEntryMixin = {
	UpdateStyle = function() end,
	SetStatusBarColor = function(self, color)
		self.statusBarColor = color
	end,
}
env.DamageMeter = {
	SetupSessionWindow = function() end,
	ForEachSessionWindow = function(_, fn)
		fn(window)
	end,
}
env.EventUtil = {
	ContinueOnAddOnLoaded = function(_, fn)
		fn()
	end,
}

sandbox:load("Modules/Skins/DamageMeter.lua")
local Module = sandbox:module("DamageMeterSkin")
Module:OnEnable()

local function PointTo(region, relative)
	for i = 1, region:GetNumPoints() do
		local _, rel = region:GetPoint(i)
		if rel == relative then
			return region:GetPoint(i)
		end
	end
end

local timer, button = window.SessionTimer, window.DamageMeterTypeDropdown
check(PointTo(timer, window.SessionDropdown) == "RIGHT", "the timer sits right, before the session button")
check(PointTo(button, timer) == nil, "the title button never hangs off the timer")
timer:SetText("[01:23] ")
check(PointTo(button, timer) == nil, "and stays put when the timer gets text")
check(PointTo(button.TypeName, timer) == "RIGHT", "the title ends where the timer starts")
check(timer:GetParent() ~= window, "the timer moves onto the header strip, above its fill")

-- The breakdown window keeps one gap from the list on the side it opens.
source:AnchorToSessionWindow(window)
local _, _, _, x = PointTo(source, window)
check(x == 6, "the breakdown window opens one gap away from the list")

-- A bar's trough takes a dark shade of the bar's colour.
local entry = Frame("Button")
entry.StatusBar = Frame("StatusBar", entry)
entry.StatusBar.Name = entry.StatusBar:CreateFontString()
entry.StatusBar.Value = entry.StatusBar:CreateFontString()
for _, key in ipairs({ "Background", "BackgroundEdge" }) do
	rawset(entry.StatusBar, key, false)
end
for _, key in ipairs({ "Icon", "GetIconAttachmentAnchor", "statusBarColor" }) do
	rawset(entry, key, false)
end
local made = {}
local create = entry.StatusBar.CreateTexture
rawset(entry.StatusBar, "CreateTexture", function(self, ...)
	local texture = create(self, ...)
	rawset(texture, "SetVertexColor", function(t, ...)
		rawset(t, "__color", { ... })
	end)
	rawset(texture, "GetVertexColor", function(t)
		return unpack(rawget(t, "__color") or {})
	end)
	made[#made + 1] = texture
	return texture
end)
entry.UpdateStyle = env.DamageMeterEntryMixin.UpdateStyle
entry.SetStatusBarColor = env.DamageMeterEntryMixin.SetStatusBarColor
entry:UpdateStyle()
entry:SetStatusBarColor({
	GetRGB = function()
		return 1, 0.5, 0
	end,
})
local trough
for _, region in ipairs(made) do
	local r, g, b, alpha = region:GetVertexColor()
	if r and math.abs(r - 0.22) < 0.001 and math.abs(g - 0.11) < 0.001 and b == 0 and alpha == 0.9 then
		trough = region
	end
end
check(trough ~= nil, "the trough takes a dark shade of the bar colour")

check(#sandbox.errors == 0, "no errors")
