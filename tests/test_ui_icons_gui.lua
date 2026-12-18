-- The options window draws its arrows, grips, padlock, reload and changed
-- marks and cog from the UI icon sheet (K.Icon). Pins which icon each widget
-- asks for, and the tint it starts with.

local env = sandbox.env
sandbox:loadCore()
local C = sandbox:setupConfig({})
local K = env.KkthnxUI[1]

-- Record every icon set, by texture, and every tint, on top of the real helper.
local icons = {}
local realIcon = K.Icon
K.Icon = function(tex, name)
	if tex then
		icons[tex] = name
		local setColor = tex.SetVertexColor
		if not rawget(tex, "__tintSpy") then
			rawset(tex, "__tintSpy", true)
			rawset(tex, "SetVertexColor", function(self, r, g, b)
				rawset(self, "__tint", { r, g, b })
				if setColor then
					setColor(self, r, g, b)
				end
			end)
		end
	end
	return realIcon(tex, name)
end
local function Tinted(tex, color)
	local t = rawget(tex, "__tint")
	return t and t[1] == color[1] and t[2] == color[2] and t[3] == color[3]
end

sandbox:load("Config/GUI/Widgets.lua")
local GUI = K.GUI

-- Reload and changed marks.
local tex = env.UIParent:CreateTexture()
GUI.SetReloadIcon(tex)
check(icons[tex] == "reset", "the reload mark is the reset icon, got " .. tostring(icons[tex]))
check(Tinted(tex, K.Colors.warning), "tinted the warning colour")

tex = env.UIParent:CreateTexture()
GUI.SetChangedIcon(tex)
check(icons[tex] == "warning", "the changed mark is the warning icon, got " .. tostring(icons[tex]))
check(Tinted(tex, K.Colors.warning), "tinted the warning colour")

local markup = GUI.ReloadIconMarkup()
check(markup:find(C.Media.Textures.UIIcons, 1, true) == 3, "the footer hint shows the sheet inline: " .. markup)

-- Padlock on a row locked by dependsOn.
local widget = env.CreateFrame("Frame", nil, env.UIParent)
rawset(widget, "KKUI_LockIcon", false)
rawset(widget, "KKUI_LockAnchor", false)
GUI.SetLocked(widget, true)
local lock = rawget(widget, "KKUI_LockIcon")
check(lock and icons[lock] == "lock", "a locked row shows the lock icon")
check(lock and Tinted(lock, K.Colors.muted), "the padlock is the muted grey")

tex = env.UIParent:CreateTexture()
GUI.SetLockIcon(tex)
check(icons[tex] == "lock", "the window key draws the same padlock")

-- Dropdown chevron, flipped while the list is open. No choices: the fake
-- frames have no highlight texture for the menu rows.
C.General = C.General or {}
local control = { label = "Pick", path = { "General", "IconTest" }, options = {} }
local before = {}
for t in pairs(icons) do
	before[t] = true
end
local holder = GUI.CreateDropdown(env.UIParent, control)
local arrow
for t, name in pairs(icons) do
	if not before[t] then
		arrow = t
	end
end
check(arrow and icons[arrow] == "chevron-down", "a closed dropdown points down")
check(arrow and Tinted(arrow, K.Colors.muted), "at rest it is the muted grey")

-- The menu is the frame whose OnShow flips the chevron.
local menu
for _, f in ipairs(sandbox.frames) do
	if f.__scripts.OnShow and f.__scripts.OnHide and f.__parent and f.__parent.__parent == holder then
		menu = f
	end
end
check(menu ~= nil, "found the dropdown menu")
if menu then
	pcall(menu.__scripts.OnShow, menu)
	check(icons[arrow] == "chevron-up", "an open dropdown points up")
	pcall(menu.__scripts.OnHide, menu)
	check(icons[arrow] == "chevron-down", "closing it points down again")
end

-- Slider thumb.
before = {}
for t in pairs(icons) do
	before[t] = true
end
-- The fake slider has no value to read back, so the build stops after the
-- thumb; the thumb is all this looks at.
pcall(GUI.CreateSlider, env.UIParent, { label = "Size", path = { "General", "IconSize" }, min = 1, max = 10, step = 1 })
local thumb
for t in pairs(icons) do
	if not before[t] then
		thumb = t
	end
end
check(thumb and icons[thumb] == "grip-tall", "the slider thumb is the tall grip")

-- The list editor cog.
sandbox:load("Config/GUI/ListEditor.lua")
tex = env.UIParent:CreateTexture()
GUI.SetCogIcon(tex)
check(icons[tex] == "gear", "the list cog is the gear icon, got " .. tostring(icons[tex]))
check(Tinted(tex, K.Colors.muted), "the cog rests muted")

-- No file of the window still names the art these replace. The sandbox has no
-- io, so it comes from the runner's own globals.
local io = getfenv(0).io
local function Read(path)
	local fh = io.open(path, "rb")
	check(fh ~= nil, "can read " .. path)
	local text = fh and fh:read("*a") or ""
	if fh then
		fh:close()
	end
	return text
end
local window = Read("Config/GUI/Window.lua")
check(not window:find("SizeGrabber", 1, true), "the resize grip no longer uses the chat size grabber")
check(window:find('K.Icon(', 1, true) ~= nil, "the window draws from the icon sheet")
local widgets = Read("Config/GUI/Widgets.lua")
check(not widgets:find("DropdownArrow", 1, true), "the dropdown no longer loads its own arrow file")
check(not widgets:find("legionmission-lock", 1, true), "the padlock atlas is gone")
local movers = Read("Core/Movers.lua")
check(not movers:find("SquareButtonTextures", 1, true), "the Move UI nudge pad draws arrows from the sheet")

check(#sandbox.errors == 0, "no errors")
