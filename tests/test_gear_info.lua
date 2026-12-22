-- Enchant markers on the equipment slots: which slots count, and that a missing
-- enchant is only marked at the level cap.
local env = sandbox.env
local K, C = sandbox:loadCore()
sandbox:setupConfig({})
local Module = K:NewModule("CharacterSlots")

local level = 60
env.UnitLevel = function()
	return level
end
env.GetMaxLevelForPlayerExpansion = function()
	return 60
end
env.Enum = env.Enum or {}
env.Enum.ItemClass = { Weapon = 2, Armor = 4 }
local class, subclass = 4, 0
local quality
env.GetInventoryItemQuality = function()
	return quality
end
env.C_Item = {
	GetItemInfoInstant = function()
		return nil, nil, nil, nil, nil, class, subclass
	end,
	GetItemNumSockets = function()
		return 0
	end,
}
-- The module keeps CreateFrame as a local, so the wrapper goes in first.
local created = {}
local create = env.CreateFrame
env.CreateFrame = function(...)
	local frame = create(...)
	created[#created + 1] = frame
	return frame
end

env.ENCHANTED_TOOLTIP_LINE = "Enchanted: %s"
sandbox:load("Modules/Skins/GearInfo.lua")

-- "enchanted", "missing" or nil for one item in one slot.
local function Marker(id, link)
	created = {}
	local slot = create("Button")
	Module.UpdateGear(slot, "player", id, link)
	for _, frame in ipairs(created) do
		if frame:IsShown() and frame.isEnchanted then
			return "enchanted"
		elseif frame:IsShown() and frame.isMissing then
			return "missing"
		end
	end
end

local PLAIN, ENCHANTED = "item:100::::::::60", "item:100:2503:::::::60"
check(Marker(5, ENCHANTED) == "enchanted", "an enchanted chest shows so")
check(Marker(2, ENCHANTED) == "enchanted", "so does a necklace")
check(Marker(2, PLAIN) == "missing", "a necklace without one is marked at the cap")
check(Marker(17, ENCHANTED) == "enchanted", "a held off hand can carry one")
check(Marker(17, PLAIN) == "missing", "and is marked without")
check(Marker(11, PLAIN) == nil, "rings are never marked")
class, subclass = 2, 19
check(Marker(18, PLAIN) == nil, "a wand takes no scope")
subclass = 2
check(Marker(18, PLAIN) == "missing", "a bow does")
quality = 1
check(Marker(2, PLAIN) == nil, "white gear is not worth a warning")
check(Marker(2, ENCHANTED) == "enchanted", "but its enchant still shows")
quality = 2
check(Marker(2, PLAIN) == "missing", "green gear is")
level = 40
check(Marker(2, PLAIN) == nil, "nothing is marked below the cap")
check(#sandbox.errors == 0, "no errors")
