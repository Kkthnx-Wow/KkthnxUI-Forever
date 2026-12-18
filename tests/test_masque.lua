-- Masque on the numbered, pet and stance bars (Modules/ActionBars/Masque.lua):
-- our art steps aside on a skinned bar, stays on one switched off in Masque and
-- on the bars Masque is not given, and nothing changes without Masque.
local G = getfenv(0)
local WoWAPI = G.require("wowapi")

local function Drain(sb)
	for _ = 1, 2000 do
		local fn = sb.timers and table.remove(sb.timers, 1)
		if not fn then
			return
		end
		fn()
	end
end

-- Logs a warrior in with the whole addon loaded. AddMasque runs once LibStub is
-- there, the way Masque, loading first as an optional dependency, would be.
local function Login(sb, AddMasque)
	local env = sb.env
	WoWAPI.install(sb, { class = "WARRIOR" })
	-- The fake frames answer unknown keys with a stand-in child. The marks this
	-- test is about have to read as nil until they are set, as on a real one.
	local OURS = { KKUI_Border = true, KKUI_HoverGlow = true, __styled = true, __auxStyled = true }
	local lookup = sb.frameIndex
	sb.frameIndex = function(self, key)
		if OURS[key] then
			return sb.frameIndexNil
		end
		return lookup(self, key)
	end
	-- The game's own pet and stance buttons, which our bars reuse.
	for _, name in ipairs({ "PetActionButton", "StanceButton" }) do
		for i = 1, 10 do
			env.CreateFrame("CheckButton", name .. i, env.UIParent)
		end
	end
	-- The fake always has a normal texture. Here 0 takes it away, as the bars do.
	local createFrame = env.CreateFrame
	env.CreateFrame = function(...)
		local frame = createFrame(...)
		rawset(frame, "GetNormalTexture", function(self)
			return rawget(self, "__NormalTexture")
		end)
		rawset(frame, "SetNormalTexture", function(self, texture)
			rawset(self, "__NormalTexture", texture ~= 0 and { texture } or nil)
		end)
		return frame
	end
	env.geterrorhandler = function()
		return function(err)
			sandbox.errors[#sandbox.errors + 1] = tostring(err)
		end
	end
	for _, path in ipairs(sb.loadList) do
		sb:load(path)
		if AddMasque and path:find("LibStub.lua", 1, true) then
			AddMasque(sb)
		end
	end
	env.KkthnxUIDB = nil
	sb:fire("ADDON_LOADED", "KkthnxUI", false)
	Drain(sb)
	sb.ns[2].ActionBar.ShowGrid = true
	WoWAPI.setLoggedIn(sb)
	sb:fire("PLAYER_LOGIN")
	Drain(sb)
	sb:fire("PLAYER_ENTERING_WORLD", true, false)
	Drain(sb)
	local K = sb.ns[1]
	return K, K:GetModule("ActionBars"), sb.ns[2]
end

-- A stand-in for the parts of Masque's group object the bars use.
local function FakeMasque(disabled)
	local groups = {}
	return groups, function(sb)
		local lib = sb.env.LibStub:NewLibrary("Masque", 1)
		lib.empty = {}
		function lib:SetEmpty(button, isEmpty)
			self.empty[button] = isEmpty
		end
		function lib:Group(addon, name, id)
			local group = { addon = addon, name = name, db = { Disabled = disabled[id] or false }, buttons = {}, count = 0, reskins = 0 }
			function group:AddButton(button, regions, kind, strict)
				self.count = self.count + 1
				self.buttons[button] = { regions = regions, kind = kind, strict = strict, width = button:GetWidth() }
			end
			function group:ReSkin(button)
				self.reskins = self.reskins + (self.buttons[button] and 1 or 0)
			end
			function group:RegisterCallback(fn, option)
				self.callback, self.option = fn, option
			end
			function group:__Update() end
			groups[id] = group
			return group
		end
	end
end

-- ---------------------------------------------------------------------------
-- With Masque, the stance bar switched off there
-- ---------------------------------------------------------------------------

local groups, add = FakeMasque({ Stance = true })
local K, AB, C = Login(sandbox, add)
local bar1, pet, stance = AB.bars.Bar1, AB.bars.PetBar, AB.bars.StanceBar

check(groups.Action and groups.Pet and groups.Stance, "there is a group for each kind of bar")
local button = bar1.buttons[1]
local entry = groups.Action.buttons[button]
check(entry and entry.kind == nil, "a numbered button is handed over without a type, which keeps the empty look")
check(groups.Action.name == "Action Bars" and groups.Pet.name == "Pet Bar" and groups.Stance.name == "Stance Bar", "each group has its own name")
local _, _, _, alpha = button.Border:GetVertexColor()
check(select(2, button.Border:GetVertexColor()) == 1 and alpha == 0.5, "the equipped mark is green")
check(entry.width == C.ActionBar.Bar1.Size, "at its final size")
check(not K.GetBorder(button).TOP:IsShown(), "our border is put away")
check(not AB.SlotArt[button]:IsShown(), "and our slot art")
check(button.KKUI_HoverGlow:GetAlpha() == 0, "the hover glow stays invisible")
check(rawget(button, "__NormalTexture") ~= nil, "the skin has a normal texture to draw its border on")

button.GetChecked = function()
	return true
end
button:SetChecked(true)
button:SetChecked(false)
button:SetChecked(true)
local lit = false
for _, frame in ipairs(sandbox.frames) do
	if frame.__parent == button and rawget(frame, "Glow") and frame ~= button.KKUI_HoverGlow and frame:IsShown() then
		lit = true
	end
end
check(not lit, "a checked button does not light our checked border")

check(groups.Pet.buttons[pet.buttons[1]].kind == "Pet", "the pet buttons go over as pet buttons")
local backing = groups.Pet.buttons[pet.backings[1]]
check(backing and backing.strict and backing.regions.Normal, "the empty pet slots get the skin's border")
check(not AB.SlotArt[pet.backings[1]]:IsShown(), "in place of ours")
check(backing.width == groups.Pet.buttons[pet.buttons[1]].width and backing.width > 0, "at the size of the pet button")
check(not K.GetBorder(pet.backings[1]).TOP:IsShown(), "nor our border on them")
check(sandbox.env.LibStub("Masque").empty[pet.backings[1]], "they are marked empty, so no gloss or shadow")
pet.buttons[1]:Hide()
pet.buttons[1].__scripts.OnHide(pet.buttons[1])
check(pet.backings[1]:IsShown(), "an empty slot shows while its button is hidden")
pet.buttons[1]:Show()
pet.buttons[1].__scripts.OnShow(pet.buttons[1])
check(not pet.backings[1]:IsShown(), "and makes way for the button")

local stanceButton = stance.buttons[1]
check(groups.Stance.buttons[stanceButton] ~= nil, "a switched off bar is still handed over, so it can be switched on")
check(K.GetBorder(stanceButton).TOP:IsShown(), "but keeps our border")
check(AB.SlotArt[stanceButton]:IsShown(), "and our slot art")

-- Live changes.
local added = groups.Action.count
AB:UpdateBar("Bar1")
check(groups.Action.reskins == 0 and groups.Action.count == added, "a layout at the same size leaves the skin alone")
C.ActionBar.Bar1.Size = C.ActionBar.Bar1.Size + 4
AB:UpdateBar("Bar1")
check(groups.Action.reskins == 12, "a new size is skinned again, on that bar only")

C.ActionBar.PetBar.Size = C.ActionBar.PetBar.Size + 4
AB:LayoutPetBar()
check(groups.Pet.reskins == 20, "the pet buttons and their empty slots follow a new size")

local asked = 0
K.Confirm = function()
	asked = asked + 1
end
for _, group in pairs(groups) do
	check(group.option == "Disabled", "each group reports being switched off or on")
	group.callback(group, "Disabled", true)
end
Drain(sandbox)
check(asked == 0, "switched off and on again: nothing to ask")
for _, group in pairs(groups) do
	group.db = { Disabled = not group.db.Disabled }
	group.callback(group, "Disabled", true)
end
Drain(sandbox)
check(asked == 1, "switching every group at once asks for one reload")
groups.Action:__Update()
Drain(sandbox)
check(asked == 2, "a change of Masque profile asks as well")

-- The pet bar switched off in Masque keeps our empty slots.
local other = G.require("sandbox").new(sandbox.loadList)
local petGroups, addPetOff = FakeMasque({ Pet = true })
local K3, AB3 = Login(other, addPetOff)
local slot = AB3.bars.PetBar.backings[1]
check(petGroups.Pet.buttons[slot] and K3.GetBorder(slot).TOP:IsShown() and AB3.SlotArt[slot]:IsShown() and slot:IsShown(), "a switched off pet bar keeps our empty slots")
local toc = G.io.open("KkthnxUI.toc"):read("*a")
check(toc:find("## OptionalDeps:[^\n]*Masque"), "Masque loads first")

-- ---------------------------------------------------------------------------
-- Without Masque
-- ---------------------------------------------------------------------------

local plain = G.require("sandbox").new(sandbox.loadList)
local K2, AB2 = Login(plain)
local own = AB2.bars.Bar1.buttons[1]
check(K2.GetBorder(own).TOP:IsShown() and AB2.SlotArt[own]:IsShown(), "without Masque the bars keep our look")
check(own.KKUI_HoverGlow:GetAlpha() == 1, "hover glow included")
