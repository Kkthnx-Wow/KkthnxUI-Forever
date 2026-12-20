-- Minimap and bag tint: the map tells other addons its shape, calendar
-- reminders still arrive, the queue popup opens where we put it, and a bag item
-- is not judged before its data has loaded.
local env = sandbox.env
local K, C = sandbox:loadCore()

local function NewFrame()
	return sandbox.newFrame(sandbox, "Button")
end

-- ---------------------------------------------------------------------------
-- The shape other addons ask for
-- ---------------------------------------------------------------------------

env.Minimap = NewFrame()
env.Minimap.ZoomIn, env.Minimap.ZoomOut = false, false
local clock, calendar, eye, popup = NewFrame(), NewFrame(), NewFrame(), NewFrame()
env.TimeManagerClockButton, env.GameTimeFrame = clock, calendar
env.QueueStatusButton, env.QueueStatusFrame = eye, popup
for _, frame in ipairs({ clock, calendar }) do
	frame.UnregisterAllEvents = function(self)
		rawset(self, "deaf", true)
	end
end
calendar.deaf, clock.deaf = false, false

local other = "CORNER-TOPLEFT"
env.GetMinimapShape = function()
	return other
end
sandbox:load("Modules/Minimap/Core.lua")
local Map = sandbox:module("Minimap")
local shape = env.GetMinimapShape
sandbox:setupConfig({})
C.Minimap.Enable, C.Minimap.Square = true, true
check(shape() == "SQUARE", "the square map says so")
C.Minimap.Square = false
check(shape() == "ROUND", "the round one too")
C.Minimap.Enable = false
check(shape() == "CORNER-TOPLEFT", "with our map off another addon's answer stands")
Map:OnEnable()
C.Minimap.Enable = true
check(shape() == "CORNER-TOPLEFT", "also when it is turned on, until the reload that builds it")

-- ---------------------------------------------------------------------------
-- Blizzard's pieces
-- ---------------------------------------------------------------------------

C.Minimap.Enable, C.Minimap.Square = true, true
K.CreateMover = function()
	return NewFrame()
end
for _, name in ipairs({ "CreateLocation", "CreateClock", "CreateCoords", "CreatePerformance", "SetupClickMenu", "CollectButtons" }) do
	Map[name] = function() end
end
eye.__scripts.OnEnter = function()
	popup:ClearAllPoints()
	popup:SetPoint("RIGHT", eye, "LEFT", 0, 28)
end
Map:OnEnable()
C.Minimap.Square = false
check(shape() == "SQUARE", "a new shape waits for the reload, like the map itself")
check(calendar:GetParent() == K.HiddenParent and not calendar.deaf, "the calendar button is hidden and still hears its reminders")
check(clock.deaf == true, "the game's clock is still silenced")
eye.__scripts.OnEnter(eye)
local point, anchor = popup:GetPoint(popup:GetNumPoints())
check(point == "BOTTOMRIGHT" and anchor == eye, "hovering the eye keeps the popup above it")

-- ---------------------------------------------------------------------------
-- Gear whose data has not loaded
-- ---------------------------------------------------------------------------

local RED, WHITE = { r = 1, g = 0.125, b = 0.125 }, { r = 1, g = 1, b = 1 }
local loaded, reads, asked = {}, 0, {}
local CLOTH, PLATE = 101, 102
env.Enum = {
	ItemClass = { Armor = 4, Weapon = 2 },
	ItemArmorSubclass = { Leather = 2, Mail = 3, Plate = 4, Shield = 6, Libram = 7, Idol = 8, Totem = 9, Sigil = 10 },
	ItemWeaponSubclass = {
		Axe1H = 0, Axe2H = 1, Bows = 2, Guns = 3, Mace1H = 4, Mace2H = 5, Polearm = 6, Sword1H = 7, Sword2H = 8,
		Warglaive = 9, Staff = 10, Unarmed = 13, Dagger = 15, Thrown = 16, Crossbow = 18, Wand = 19,
	},
}
env.C_Item = {
	GetItemInfoInstant = function(id)
		return id, nil, nil, "INVTYPE_CHEST", nil, 4, id == PLATE and 4 or 1
	end,
	GetItemInfo = function(id)
		asked[id] = true
	end,
	IsItemDataCachedByID = function(id)
		return loaded[id] or false
	end,
}
env.C_TooltipInfo = {
	GetBagItem = function(_, slot)
		reads = reads + 1
		local id = slot == 1 and CLOTH or PLATE
		-- The line that stands in while an item loads is red.
		local red = not loaded[id] or id == PLATE
		return { lines = { { leftText = "Line", leftColor = red and RED or WHITE } } }
	end,
}
env.UnitClassBase = function()
	return "MAGE"
end
env.LibStub = { libs = {}, minors = {}, minor = 0 }
sandbox:load("Libraries/LibStub/LibStub.lua")
sandbox:load("Libraries/LibUnfitKit-1.0/LibUnfitKit-1.0.lua")
local Bags = K:NewModule("Bags")
Bags.pendingItems = {}
Bags.MarkDirty = function() end
sandbox:load("Modules/Bags/Unusable.lua")

check(not Bags:IsUnusableGear(0, 1, CLOTH), "a robe that is still loading is not red")
check(reads == 0, "its tooltip is not read yet")
check(Bags.pendingItems[CLOTH] and asked[CLOTH], "its data is asked for and the bag draws it again then")
check(Bags:IsUnusableGear(0, 2, PLATE), "plate is red for a mage even before it loads")
check(Bags.pendingItems[PLATE] and asked[PLATE], "and it is looked at again too, as the class rule is a guess")
loaded[CLOTH], loaded[PLATE] = true, true
Bags.pendingItems = {}
check(not Bags:IsUnusableGear(0, 1, CLOTH), "loaded, the robe is fine")
check(Bags:IsUnusableGear(0, 2, PLATE), "and the plate stays red")
check(next(Bags.pendingItems) == nil, "nothing waits any more")
local before = reads
Bags:IsUnusableGear(0, 1, CLOTH)
check(reads == before, "and the answer is remembered")
