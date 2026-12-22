-- The settings window on the whole addon, logged in: fonts and bar textures from
-- media addons that load later are offered and survive an import, and an opened
-- page shows what a setting is now, not what it was when the page was built.
local G = getfenv(0)
local WoWAPI = G.require("wowapi")
local env = sandbox.env

local errors = {}
WoWAPI.install(sandbox, { class = "WARRIOR" })
env.geterrorhandler = function()
	return function(message)
		errors[#errors + 1] = tostring(message)
	end
end
for _, path in ipairs(sandbox.loadList) do
	local chunk = assert(G.loadfile(path))
	setfenv(chunk, env)
	chunk("KkthnxUI", sandbox.ns)
end

local function Drain()
	local left = 2000
	while sandbox.timers and #sandbox.timers > 0 and left > 0 do
		table.remove(sandbox.timers, 1)()
		left = left - 1
	end
end

local function Fire(event, ...)
	local frames = {}
	for i, frame in ipairs(sandbox.frames) do
		frames[i] = frame
	end
	for _, frame in ipairs(frames) do
		if frame.__events[event] and frame.__scripts.OnEvent then
			frame.__scripts.OnEvent(frame, event, ...)
		end
	end
	Drain()
end

Fire("ADDON_LOADED", "KkthnxUI", false)
WoWAPI.setLoggedIn(sandbox)
Fire("PLAYER_LOGIN")
Fire("PLAYER_ENTERING_WORLD", true, false)

local K, C = sandbox.ns[1], sandbox.ns[2]
local GUI = K.GUI
local controls, pages = {}, {}
for _, entry in ipairs(GUI.Index()) do
	if entry.control.path then
		local key = table.concat(entry.control.path, ".")
		controls[key], pages[key] = entry.control, entry.category.name
	end
end

local function Offers(key, value)
	local count = 0
	for _, option in ipairs(controls[key].options) do
		if option.value == value then
			count = count + 1
		end
	end
	return count == 1
end

-- ---------------------------------------------------------------------------
-- Media that comes after the options were read
-- ---------------------------------------------------------------------------

local FONTS = { "General.Font", "ActionBar.Font", "Chat.Font" }
K.LibSharedMedia:Register("font", "LateFont", "Fonts\\Late.ttf")
K.LibSharedMedia:Register("statusbar", "LateBar", "Interface\\LateBar")
K.ToggleConfigGUI()
for _, key in ipairs({ FONTS[1], FONTS[2], FONTS[3], "Unitframe.Texture" }) do
	GUI.SelectPage(pages[key])
	Drain()
	local late = key == "Unitframe.Texture" and "LateBar" or "LateFont"
	check(Offers(key, late), key .. " offers " .. late)
	check(not Offers(key, "NoSuchMedia") and #controls[key].options > 5, key .. " still offers the rest")
end
for _, option in ipairs(controls["Unitframe.Texture"].options) do
	check(option.bar ~= nil, option.text .. " can be drawn in the list")
end

-- ---------------------------------------------------------------------------
-- Import
-- ---------------------------------------------------------------------------

-- The game's own packing, replaced by a copy.
local packed
env.C_EncodingUtil = {
	SerializeCBOR = function(data)
		packed = K.DeepCopy(data)
		return "x"
	end,
	DeserializeCBOR = function()
		return K.DeepCopy(packed)
	end,
	CompressString = function(text)
		return text
	end,
	DecompressString = function(text)
		return text
	end,
	EncodeBase64 = function()
		return "QUJD"
	end,
	DecodeBase64 = function(text)
		return text
	end,
}
K:SetConfig({ "General", "Font" }, "LateFont")
K:SetConfig({ "Chat", "Font" }, "FontOfAnotherPlayer")
K:SetConfig({ "Unitframe", "Texture" }, "LateBar")
K:SetConfig({ "General", "BorderStyle" }, "NoSuchStyle")
K:ImportProfile(K:ExportProfile(), "Imported")
local imported = env.KkthnxUIDB.profiles.Imported
check(imported ~= nil, "the profile is imported")
imported = imported or { General = {}, Chat = {}, Unitframe = {} }
check(imported.General.Font == "LateFont", "its font comes along")
check((imported.Unitframe or {}).Texture == "LateBar", "so does its bar texture")
check((imported.Chat or {}).Font == "FontOfAnotherPlayer", "and a font this player does not have, for when it is installed")
check(imported.General.BorderStyle == nil, "a value no list has ever offered still goes back to the default")
check(type(K.GetFont("FontOfAnotherPlayer")) == "string", "a missing font falls back to one that is there")
K:SetConfig({ "General", "BorderStyle" }, "KkthnxUI")

-- Entries no option covers, edited by hand.
packed.settings.Unitframe = packed.settings.Unitframe or {}
packed.settings.Unitframe.ReactionColors = { [2] = { 0.1, 0.2, 0.3 }, [7] = "red", [9] = true }
packed.settings.Bags = packed.settings.Bags or {}
packed.settings.Bags.SortOrder = { Junk = "x", Equipment = 3 }
packed.settings.Bags.CustomCategories = { one = "Mine", two = true }
K:ImportProfile("KKUI1:QUJD", "Edited")
local whole = packed
packed = { v = 1 }
check(K:CheckProfileString("KKUI1:QUJD") == false, "a string without settings is refused")
packed = whole
local edited = env.KkthnxUIDB.profiles.Edited
check(edited ~= nil, "an edited profile is imported")
if edited then
	local colors, bags = edited.Unitframe.ReactionColors, edited.Bags
	check(colors[2] and colors[2][1] == 0.1 and colors[7] == nil and colors[9] == nil, "without reaction colors that are none")
	check(bags.SortOrder.Equipment == 3 and bags.SortOrder.Junk == nil, "without a sort position that is no number")
	check(bags.CustomCategories.one == "Mine" and bags.CustomCategories.two == nil, "and without a section name that is no text")
end

-- ---------------------------------------------------------------------------
-- A page that was opened before
-- ---------------------------------------------------------------------------

for _, key in ipairs({ "WorldMap.Reveal", "General.ForeverGold" }) do
	local control = controls[key]
	GUI.SelectPage(pages[key])
	Drain()
	local box = GUI.controlWidgets[control].widget
	local was = GUI.GetValue(control.path)
	check((box:GetChecked() and true or false) == was, key .. " shows its value")
	K.ToggleConfigGUI()
	K:SetConfig(control.path, not was)
	K.ToggleConfigGUI()
	-- The fake frames run no scripts on their own.
	GUI.window.__scripts.OnShow(GUI.window)
	Drain()
	check((box:GetChecked() and true or false) == not was, key .. " shows a change made elsewhere once the window opens again")
	check(GUI.GetValue(control.path) == not was, key .. " is not changed by that")
end
check(not GUI.NextUndo(), "and there is nothing to undo")

check(not controls["Automation.BattlegroundRelease"].reload, "Release in Battlegrounds asks for no reload")
check(#errors == 0, "no errors: " .. tostring(errors[1]))
