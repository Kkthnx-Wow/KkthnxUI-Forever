--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/ActionBars/Masque.lua
	Purpose:
		Hands the numbered, pet and stance bars to Masque when that addon is
		installed, as three groups in its options. A button is styled our way
		first and our own art then steps aside, so a bar switched off in Masque
		keeps our look, and without Masque nothing here runs.
-----------------------------------------------------------------------------]]

local K, L = KkthnxUI[1], KkthnxUI[3]

local Module = K:GetModule("ActionBars")

local ipairs = ipairs
local pairs = pairs
local type = type

-- The name Masque shows for each group, by the button type it knows.
local GROUP_NAMES = { Action = "Action Bars", Pet = "Pet Bar", Stance = "Stance Bar" }
local BAR_TYPES = { PetBar = "Pet", StanceBar = "Stance" }
for _, def in ipairs(Module.BarDefs) do
	BAR_TYPES[def.key] = "Action"
end

local groups = {}
-- Whether each group was off in Masque when its buttons were handed over.
local wasDisabled = {}
-- bar -> the button size its skin was made for.
local skinnedSize = {}

-- Our art is put away or left up when the buttons are handed over, so a group
-- that is switched on or off since then needs a reload.
local function AskReload()
	for kind, disabled in pairs(wasDisabled) do
		if (groups[kind].db.Disabled or false) ~= disabled then
			K.Confirm(L["Reload the UI now to apply this?"], ReloadUI)
			return
		end
	end
end

-- Switching all of them at once calls this for each, for one question.
local function OnSwitched()
	K.Coalesce("MasqueReload", 0, AskReload)
end

local function GetGroup(kind)
	if groups[kind] == nil then
		local Masque = LibStub and LibStub("Masque", true)
		local group = Masque and Masque:Group("KkthnxUI", L[GROUP_NAMES[kind]], kind)
		groups[kind] = group or false
		if group then
			wasDisabled[kind] = group.db.Disabled or false
			group:RegisterCallback(OnSwitched, "Disabled")
			-- A change of Masque profile switches groups without that callback. This
			-- one is internal to Masque, so it may be gone in another version.
			if type(group.__Update) == "function" then
				hooksecurefunc(group, "__Update", OnSwitched)
			end
		end
	end
	return groups[kind]
end

local function HandOver(group, button, kind)
	if not group.db.Disabled then
		K.ReleaseButtonArt(button)
		local slot = Module.SlotArt[button]
		if slot then
			slot:Hide()
		end
		-- Some skins, the Blizzard Classic one among them, draw their border on the
		-- button's own normal texture and skip a button that has none.
		if not button:GetNormalTexture() then
			button:SetNormalTexture("Interface\\Buttons\\UI-Quickslot2")
		end
		-- The equipped mark. Ours is a flat green wash, a skin brings white art and
		-- leaves the colour to the bar.
		if kind == "Action" then
			button.Border:SetVertexColor(0, 1, 0, 0.5)
		end
	end
	-- Masque leaves out its look for empty slots when it is told "Action", and
	-- finds out by itself that these are action buttons.
	group:AddButton(button, nil, kind ~= "Action" and kind or nil)
end

-- The empty slot under a pet button. With a skin it only shows while the button
-- is hidden, or a filled slot would have the skin's art twice.
local function HandOverSlot(group, backing, button, kind)
	group:AddButton(backing, { Normal = backing:CreateTexture(nil, "ARTWORK") }, kind, true)
	if group.db.Disabled then
		return
	end
	K.ReleaseButtonArt(backing)
	Module.SlotArt[backing]:Hide()
	LibStub("Masque"):SetEmpty(backing, true)
	backing:SetShown(not button:IsShown())
	button:HookScript("OnShow", function()
		backing:Hide()
	end)
	button:HookScript("OnHide", function()
		backing:SetShown(not button:IsShown())
	end)
end

-- Called with every grid layout, so out of combat and with the buttons at their
-- final size, which Masque scales a skin from.
function Module:SkinBar(bar, size)
	local kind = BAR_TYPES[bar.key]
	local group = kind and GetGroup(kind)
	if not group then
		return
	end
	-- The empty slots are stretched over their buttons. They get a size of their
	-- own here, since a skin is scaled from it.
	for i, backing in ipairs(bar.backings or {}) do
		backing:ClearAllPoints()
		backing:SetPoint("CENTER", bar.buttons[i])
		backing:SetSize(size, size)
	end
	local last = skinnedSize[bar]
	if not last then
		for _, button in ipairs(bar.buttons) do
			HandOver(group, button, kind)
		end
		for i, backing in ipairs(bar.backings or {}) do
			HandOverSlot(group, backing, bar.buttons[i], kind)
		end
	elseif last ~= size then
		for _, button in ipairs(bar.buttons) do
			group:ReSkin(button)
		end
		for _, backing in ipairs(bar.backings or {}) do
			group:ReSkin(backing)
		end
	end
	skinnedSize[bar] = size
end
