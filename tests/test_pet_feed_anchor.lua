-- The hunter pet feed row (UnitFrames/Elements/PetFeed.lua) holds secure food
-- buttons, and the game refuses to place a protected frame whose anchors lead,
-- through any frame in between, to a texture or a font string: "Cannot anchor
-- protected frames to regions". The row once hung from the happiness icon (a
-- texture), so the first click on the icon failed on every food button (seen
-- in game on 1.60.1, KkthnxUI 1.1.15).

local env = sandbox.env
local REGIONS = { Texture = true, FontString = true, MaskTexture = true, Line = true }
local REFUSED = "Action[SetPoint] failed because[Cannot anchor protected frames to regions]"

-- Where a stored SetPoint leads: a named frame, the parent when none is given.
local function RelativeOf(frame, p)
	local rel = p[2]
	if type(rel) == "string" then
		return env[rel]
	elseif type(rel) == "table" then
		return rel
	end
	return frame:GetParent()
end

local function ReachesRegion(frame, seen)
	if type(frame) ~= "table" or seen[frame] then
		return false
	end
	seen[frame] = true
	if REGIONS[rawget(frame, "__type")] then
		return true
	end
	for _, p in ipairs(rawget(frame, "__points") or {}) do
		if ReachesRegion(RelativeOf(frame, p), seen) then
			return true
		end
	end
	return false
end

local secureButtons = {}
sandbox.onCreateFrame = function(frame, _, _, _, template)
	if template and template:find("Secure") then
		secureButtons[#secureButtons + 1] = frame
		local attributes = {}
		rawset(frame, "SetAttribute", function(_, k, v)
			attributes[k] = v
		end)
		rawset(frame, "GetAttribute", function(_, k)
			return attributes[k]
		end)
		local store = frame.SetPoint
		rawset(frame, "SetPoint", function(self, ...)
			store(self, ...)
			if ReachesRegion(self, {}) then
				error(REFUSED, 2)
			end
		end)
	end
end

-- The game, as PetFeed.lua reads it at load time.
local BAG = { [0] = { 8952, 4537 } }
env.NUM_BAG_SLOTS = 4
env.C_Container = {
	GetContainerNumSlots = function(bag)
		return BAG[bag] and #BAG[bag] or 0
	end,
	GetContainerItemID = function(bag, slot)
		return BAG[bag] and BAG[bag][slot]
	end,
}
env.C_Item = {
	GetItemCount = function()
		return 5
	end,
	GetItemIconByID = function()
		return 134004
	end,
}
env.C_PetInfo = {
	CanPetEatItem = function()
		return true
	end,
	GetPetHappiness = function()
		return 2, 100, 0
	end,
	GetPetFoodTypes = function()
		return {}
	end,
}
env.C_Spell = {
	GetSpellName = function()
		return "Feed Pet"
	end,
}
env.C_SpellBook = {
	IsSpellKnown = function()
		return true
	end,
}
env.InCombatLockdown = function()
	return false
end

sandbox:loadCore()
sandbox:setupConfig()
sandbox:load("Modules/UnitFrames/Core.lua")
sandbox:load("Modules/UnitFrames/Elements/Forever.lua")
sandbox:load("Modules/UnitFrames/Elements/PetFeed.lua")
local Module = sandbox:module("UnitFrames")
local K, C = env.KkthnxUI[1], env.KkthnxUI[2]
K.Class = "HUNTER"
C.Unitframe.Pet.Happiness = true
C.Unitframe.Pet.FeedMenu = true

-- The pet frame and its health bar, which hangs from it.
local toggle
local trackToggle = sandbox.onCreateFrame
sandbox.onCreateFrame = function(frame, frameType, name, parent, template)
	trackToggle(frame, frameType, name, parent, template)
	if frameType == "Button" and not template and not toggle then
		toggle = frame
	end
end
local frame = sandbox.newFrame(sandbox, "Button", "KKUI_Pet", env.UIParent)
frame:SetPoint("CENTER", env.UIParent, "CENTER", 0, -200)
frame.Health = sandbox.newFrame(sandbox, "StatusBar", nil, frame)
frame.Health:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
frame.Health:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)

Module.Build.PetHappiness(frame)
check(frame.Happiness ~= nil, "the happiness icon is built")
check(toggle ~= nil, "the icon gets a feed button")

-- Click the icon: the row fills with the two foods and opens.
local ok, err = pcall(toggle:GetScript("OnClick"), toggle, "LeftButton")
check(ok, "clicking the icon places the food buttons: " .. tostring(err))
check(#secureButtons == 2, "one secure button per food")
-- Release-only buttons must not wait for a key-down press, or they never cast.
for i, b in ipairs(secureButtons) do
	check(b:GetAttribute("useOnKeyDown") == false, "food button " .. i .. " acts on release")
end
local menu = env.KKUI_PetFeedMenu
check(menu and menu:IsShown(), "the row opens")
check(menu and not ReachesRegion(menu, {}), "the row hangs from frames only")

-- A second fill (bags changed) re-places the buttons the same way.
ok, err = pcall(menu:GetScript("OnEvent"), menu, "BAG_UPDATE_DELAYED")
check(ok, "a refill places the buttons again: " .. tostring(err))
