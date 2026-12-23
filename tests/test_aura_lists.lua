-- The player's own Aura Watch list and the hidden buffs: the ranks of a spell
-- (Core/SpellRanks.lua), the saved text (UnitFrames/AuraWatchList.lua), the dots
-- that follow a change without a reload, and the options page that edits it.

local env = sandbox.env
local names = {
	[139] = "Renew",
	[6074] = "Renew",
	[425268] = "Renew",
	[1243] = "Power Word: Fortitude",
	[1244] = "Power Word: Fortitude",
	[33076] = "Lucky Charm",
	[1300000] = "Lucky Charm",
	[6788] = "Weakened Soul",
}
env.C_Spell.GetSpellName = function(id)
	return names[id]
end
env.C_Spell.DoesSpellExist = function(id)
	return names[id] ~= nil
end
env.C_Spell.GetSpellInfo = function(id)
	return names[id] and { name = names[id], iconID = 1 }
end
local known = {}
env.C_SpellBook.IsSpellKnown = function(id)
	return known[id] or false
end
local build = "71346"
env.GetBuildInfo = function()
	return "1.60.1", build, "", 16001
end
-- Each look at the clock is a millisecond, so a pass takes several frames.
local clock = 0
env.debugprofilestop = function()
	clock = clock + 1
	return clock
end
local reader
local plainCreate = env.CreateFrame
local containers = {}
env.CreateFrame = function(kind, ...)
	local frame = plainCreate(kind, ...)
	reader = frame
	if kind == "AuraContainer" then
		containers[#containers + 1] = frame
		frame.slots = {}
		frame.AddAuraSlot = function(_, key, filter, opts)
			assert(not frame.slots[key], "that slot exists")
			frame.slots[key] = { filter = filter, ids = opts.candidateFilters.includeSpellIDs, on = true }
			opts.initializeFrame(sandbox.newFrame(sandbox, "Button", nil, frame))
		end
		frame.SetAuraSlotFilterString = function(_, key, filter)
			frame.slots[key].filter = filter
		end
		frame.SetAuraSlotCandidateFilters = function(_, key, filters)
			frame.slots[key].ids = filters.includeSpellIDs
		end
		frame.SetAuraSlotEnabled = function(_, key, on)
			frame.slots[key].on = on
		end
	end
	return frame
end

local K, C = sandbox:loadCore()
sandbox:setupConfig({})
K.Class = "PRIEST"
C.Unitframe.AuraWatchDots.PRIEST = ""
K.AurasSecret = function()
	return false
end

-- Ranks

sandbox:load("Core/SpellRanks.lua")
local ready = 0
local function Ready()
	ready = ready + 1
end
local function ReadAll()
	local frames = 0
	while reader and reader:IsShown() and reader.asked and frames < 5000 do
		reader.__scripts.OnUpdate(reader, 0.01)
		frames = frames + 1
	end
	return frames
end
local function Text(list)
	local out = {}
	for index, id in ipairs(list) do
		out[index] = id
	end
	table.sort(out)
	return table.concat(out, ",")
end
check(Text(K.SpellRanks(33076, Ready)) == "33076", "at first a spell is only itself")
local ranksReader = reader
K.SpellRanks(1243, Ready)
check(ReadAll() > 10 and ready == 1, "the names are read over many frames, then the asker is told once")
reader = ranksReader
ReadAll()
check(Text(K.SpellRanks(33076)) == "33076,1300000", "every ID of that name is found")
check(Text(K.SpellRanks(1243)) == "1243,1244", "one asked for in the meantime gets the next pass")
check(Text(K.SpellRanks(999999)) == "999999" and not ranksReader:IsShown(), "an unknown spell starts nothing")
local set = K.SpellRankSet("1243, 33076")
check(set[1244] and set[1300000] and K.SpellRankSet("") == nil, "a list setting is widened to all ranks")
build = "80000"
check(Text(K.SpellRanks(33076)) == "33076", "a patched game is read again")
build = "71346"
reader = ranksReader
ReadAll()
env.KkthnxUIDB.spellRanks = nil

-- The saved text

K.oUF = {
	Tags = { Methods = {}, Events = {} },
	AddElement = function() end,
}
sandbox:load("Core/AuraContainer.lua")
sandbox:load("Modules/UnitFrames/Core.lua")
sandbox:load("Modules/UnitFrames/AuraWatchList.lua")
local start = K.ReadAuraWatch("")
check(#start == 5 and start[1].corner == "TOPLEFT" and start[1].id == 139, "an empty setting is the list of the class, in order")
check(K.WriteAuraWatch(start) == "", "and unchanged it stays empty")
check(K.WriteAuraWatch({}) == "none" and #K.ReadAuraWatch("none") == 0, "a list emptied on purpose stays empty")
local own = K.ReadAuraWatch("6074:CENTER:ff0080:0, 33076:TOPLEFT:00ff00:1, 139:TOPLEFT:ffffff:1, 5:NOWHERE:ffffff:1, junk")
check(#own == 2 and own[1].id == 139 and own[1].corner == "CENTER" and not own[1].mine, "any rank stands for the spell, repeats and junk are dropped")
check(own[2].mine and own[2].color[2] == 1 and own[2].color[1] == 0, "with its color and whose it is")
check(K.WriteAuraWatch(own) == "139:CENTER:ff0080:0, 33076:TOPLEFT:00ff00:1", "it is written as it was read")
check(K.ReadAuraWatch("6788:CENTER:ffffff:0")[1].debuff, "Weakened Soul is still known as a debuff")
local many = {}
for id = 1, 30 do
	many[id] = (id + 50000) .. ":CENTER:ffffff:1"
end
check(#K.ReadAuraWatch(table.concat(many, ",")) == K.AURA_WATCH_MAX, "an imported list cannot be endless")
check(#K.ReadAuraWatch(5) == 5, "nor something else than text")

-- Dots on a frame

local tracked
K.TrackAuraContainer = function(_, container)
	tracked = container
end
sandbox:load("Modules/UnitFrames/Elements/AuraWatch.lua")
local Frames = sandbox:module("UnitFrames")
local frame = sandbox.newFrame(sandbox, "Frame", nil, env.UIParent)
frame.unit = "party1"
frame.IsElementEnabled = function()
	return false
end
frame.Health = sandbox.newFrame(sandbox, "Frame", nil, frame)
Frames.Build.AuraWatch(frame, 8)
local slots = containers[1] and containers[1].slots or {}
local function On()
	local count = 0
	for _, slot in pairs(slots) do
		count = count + (slot.on and 1 or 0)
	end
	return count
end
check(tracked == containers[1] and On() == 4, "the four buffs of a priest are dots, got " .. On())
check(slots.watch1.ids[139] and slots.watch1.ids[6074] and slots.watch1.filter == "HELPFUL|PLAYER", "Renew counts from you, in every rank")
check(frame.AuraWatch.filters[1] == "HARMFUL" and #frame.AuraWatch.filters == 1, "only Weakened Soul is left to read")

C.Unitframe.AuraWatchDots.PRIEST = "33076:BOTTOMLEFT:ff0000:0"
Frames.RefreshAuraWatch()
local dot = frame.AuraWatch.dots[1]
local point, relative, relativePoint = dot.skin:GetPoint(1)
local sends = 0
local container = containers[1]
local send = container.SetAuraSlotCandidateFilters
container.SetAuraSlotCandidateFilters = function(...)
	sends = sends + 1
	return send(...)
end
C.Unitframe.AuraWatchDots.PRIEST = "33076:BOTTOMLEFT:00ff00:0"
Frames.RefreshAuraWatch()
check(sends == 0 and dot.entry.color[2] == 1, "a new color alone sends the game no filter")
check(On() == 1 and slots.watch1.ids[33076] and slots.watch1.filter == "HELPFUL", "a new list uses the same button and switches the rest off")
check(point == "BOTTOMLEFT" and relative == frame.Health and relativePoint == "BOTTOMLEFT", "the dot moves to its place")
check(#frame.AuraWatch.filters == 0, "and nothing is left to read")
check(not slots.watch1.ids[1300000], "its other ranks are not known yet")
reader = ranksReader
ReadAll()
check(slots.watch1.ids[1300000], "they follow by themselves")

sandbox.inCombat = true
C.Unitframe.AuraWatchDots.PRIEST = "none"
Frames.RefreshAuraWatch()
check(On() == 1, "in a fight the buttons are left alone")
sandbox.inCombat = false
sandbox:fire("PLAYER_REGEN_ENABLED")
check(On() == 0, "and follow when it ends")
C.Unitframe.AuraWatchDots.PRIEST = ""
Frames.RefreshAuraWatch()
check(On() == 4 and #containers == 1, "back on the class list, still with the one container")

-- Hidden buffs

sandbox:load("Modules/Auras/Core.lua")
local Auras = sandbox:module("Auras")
local sent
Auras.Buffs = {
	SetAuraGroupCandidateFilters = function(_, key, filters)
		sent = { key = key, ids = filters.excludeSpellIDs }
	end,
}
C.Auras.HiddenBuffs = "1243"
Auras.ApplyHiddenBuffs()
check(sent.key == "buffs" and sent.ids[1243], "a listed buff is left out")
reader = ranksReader
ReadAll()
check(sent.ids[1244], "its other ranks as soon as they are known")
C.Auras.HiddenBuffs = ""
Auras.ApplyHiddenBuffs()
check(sent and sent.ids == nil, "an empty list hides nothing")

-- The options page

sandbox:load("Config/GUI/Widgets.lua")
sandbox:load("Config/GUI/State.lua")
sandbox:load("Config/GUI/ListEditor.lua")
sandbox:load("Config/GUI/AuraWatchEditor.lua")
local GUI = K.GUI
local buttons = {}
local function Plain() end
K.SkinEditBox, K.SkinCloseButton, K.CreateBackground, K.CreateBorder, K.AddBorderHover = Plain, Plain, Plain, Plain, Plain
K.CreateButton = function(parent, label, width)
	local button = sandbox.newFrame(sandbox, "Button", nil, parent)
	button:SetWidth(width)
	buttons[label] = button
	return button
end
local menu
env.MenuUtil = {
	CreateContextMenu = function(_, build)
		menu = {}
		local function Item(_, label, a, b)
			menu[#menu + 1] = label
			menu[label] = { a = a, b = b }
			return { SetEnabled = function() end }
		end
		build(nil, { CreateTitle = function() end, CreateDivider = function() end, SetScrollMode = function() end, CreateButton = Item, CreateRadio = Item, CreateCheckbox = Item })
	end,
}
local auras = {
	{ spellId = 1244, name = "Power Word: Fortitude", icon = 1 },
	{ spellId = 33076, name = "Lucky Charm", icon = 2 },
	{ spellId = 1300000, name = "Lucky Charm", icon = 2 },
}
K.GetAuraData = function(_, index)
	return auras[index]
end
C.Unitframe.AuraWatchDots.PRIEST = "none"
local control = { kind = "list", entry = "watch", label = "x", help = "y", path = { "Unitframe", "AuraWatchDots", "PRIEST" }, apply = Frames.RefreshAuraWatch }
local function Saved()
	return C.Unitframe.AuraWatchDots.PRIEST
end
local made = {}
local create = env.CreateFrame
env.CreateFrame = function(kind, ...)
	local new = create(kind, ...)
	made[#made + 1] = new
	return new
end
sandbox:load("Config/GUI/AuraWatchEditor.lua")
local outer = sandbox.newFrame(sandbox, "Frame", nil, env.UIParent)
local middle = sandbox.newFrame(sandbox, "Frame", nil, outer)
local child = sandbox.newFrame(sandbox, "Frame", nil, middle)
local changes = 0
-- The row on the options page redraws it after an undo.
GUI.refreshers[control] = GUI.BuildAuraWatchPage(child, control, function()
	changes = changes + 1
end)
buttons["Your Buffs"].__scripts.OnClick(buttons["Your Buffs"])
check(#menu == 2 and menu[1]:find("Lucky Charm", 1, true) and menu[2]:find("Fortitude", 1, true), "the menu lists the buffs on you once each, by name")
menu[menu[1]].a()
check(Saved() == "33076:TOPLEFT:4dff4d:0" and On() == 1, "a picked buff is added and its dot is there at once, got " .. tostring(Saved()))
known[1243] = true
local edit
for _, candidate in ipairs(made) do
	if candidate.__scripts.OnEnterPressed then
		edit = candidate
	end
end
local function Type(id)
	edit:SetText(id)
	buttons.Add.__scripts.OnClick(buttons.Add)
end
Type("1243")
check(Saved() == "33076:TOPLEFT:4dff4d:0, 1243:TOPRIGHT:ffd133:1", "a spell of yours counts from you, in the next free place and color, got " .. tostring(Saved()))
Type("1243")
Type("1244")
Type("777")
Type("9999999999")
check(changes == 2, "a repeat, another rank and an unknown ID change nothing")
local row
for _, candidate in ipairs(made) do
	if rawget(candidate, "swatch") and candidate.id == 33076 then
		row = candidate
	end
end
row.place.__scripts.OnClick(row.place)
check(menu["Top Left"].a() and not menu.Center.a(), "the menu marks where the dot is")
menu.Center.b()
menu["Only Your Own"].b()
check(Saved():find("33076:CENTER:4dff4d:1", 1, true), "place and whose it is follow the menu, got " .. Saved())
local picker
local shade = { 0.3, 1, 0.3 }
env.ColorPickerFrame = {
	SetupColorPickerAndShow = function(_, info)
		picker = info
	end,
	GetColorRGB = function()
		return shade[1], shade[2], shade[3]
	end,
}
local before = Saved()
row.swatch.__scripts.OnClick(row.swatch)
picker.swatchFunc()
check(Saved() == before, "opening the picker changes nothing")
shade = { 1, 0, 0 }
picker.swatchFunc()
check(Saved():find("33076:CENTER:ff0000:1", 1, true), "a color is taken over as it is picked")
shade = { 1, 0.5, 0 }
picker.swatchFunc()
GUI.Undo()
check(Saved() == before, "a drag is one step to undo")
shade = { 1, 0, 0 }
row.swatch.__scripts.OnClick(row.swatch)
picker.swatchFunc()
picker.cancelFunc()
check(Saved() == before, "and cancel puts the old one back")
row.remove.__scripts.OnClick(row.remove)
check(Saved() == "1243:TOPRIGHT:ffd133:1" and GUI.CountEntries(Saved(), "watch") == 1, "a removed one is gone")
GUI.Undo()
check(Saved() == before, "undo brings it back")
K.Class = "MAGE"
C.Unitframe.AuraWatchDots.MAGE = "none"
control.path = { "Unitframe", "AuraWatchDots", "MAGE" }
Type("6074")
check(C.Unitframe.AuraWatchDots.MAGE:match("^139:%u+:%x+:0$"), "another class's heal counts from anyone, got " .. C.Unitframe.AuraWatchDots.MAGE)
K.Class = "PRIEST"
check(#sandbox.errors == 0, "no errors: " .. tostring(sandbox.errors[1]))
