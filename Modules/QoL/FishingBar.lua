--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/QoL/FishingBar.lua
	Purpose:
		Two buttons that show while a fishing pole is in your main hand: Fish,
		which casts Fishing, and Lure, which puts the best lure in your bags on
		the pole and shows the minutes the current lure has left. Fish has its own
		key binding (Key Bindings, AddOns, KkthnxUI) and the pair has its own mover.

		The bar shows through a state driver on [equipped:<Fishing Poles>], so it
		follows a pole swap even in combat. What the buttons cast can only change
		out of combat, so a change found in a fight waits for it to end.

		Lures are the items whose use puts a Fishing Lure enchant on the pole, from
		the Forever 1.60.1.71309 item tables. The best one you can use (some need
		Fishing skill) comes first. The lure is applied by a macro that uses the
		item and then the main hand slot, as the game asks for a target slot.

		Fishing Sounds (its own option) turns effects to full and music and
		ambience off while you fish, so the bite splash is easy to hear, and puts
		them back when you stop or a fight starts. The old values are kept in
		saved data, so a reload or crash mid cast still puts them back next login.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("QoL")

local _G = _G
local format = string.format
local ipairs = ipairs
local math_ceil = math.ceil
local pairs = pairs

local C_Item = C_Item
local C_Spell = C_Spell
local C_SpellBook = C_SpellBook
local C_Timer = C_Timer
local CreateFrame = CreateFrame
local GameTooltip = GameTooltip
local GameTooltip_Hide = GameTooltip_Hide
local GetBindingKey = GetBindingKey
local GetBindingText = GetBindingText
local GetCVar = GetCVar
local GetInventoryItemID = GetInventoryItemID
local GetProfessionInfo = GetProfessionInfo
local GetProfessions = GetProfessions
local InCombatLockdown = InCombatLockdown
local RegisterStateDriver = RegisterStateDriver
local SetCVar = SetCVar
local UIParent = UIParent

local FISH_NAME = "KKUI_FishingButton"
local LURE_NAME = "KKUI_FishingLureButton"
local MAIN_HAND = 16
local PLAYER_BANK = Enum.SpellBookSpellBank.Player
local SIZE = 40
local SPACING = 6

-- Names for the Key Bindings window, set at load so the entry has a label.
_G["BINDING_NAME_CLICK " .. FISH_NAME .. ":LeftButton"] = L["Cast Fishing"]

-- item ID, lure bonus. Best first.
local LURES = {
	{ 6533, 100 }, -- Aquadynamic Fish Attractor, 5 min
	{ 6532, 75 }, -- Bright Baubles
	{ 7307, 75 }, -- Flesh Eating Worm
	{ 291005, 60 }, -- Camper's Lure, Forever's own, 5 min, Fishing 50
	{ 6530, 50 }, -- Nightcrawlers
	{ 6811, 50 }, -- Aquadynamic Fish Lens
	{ 6529, 25 }, -- Shiny Bauble
}

-- Enchant ID of each Fishing Lure enchant, to tell a lure from a weapon buff.
local LURE_ENCHANTS = { [263] = true, [264] = true, [265] = true, [266] = true, [8773] = true }

-- Sound settings turned up while fishing.
local SOUND_CVARS = {
	Sound_EnableSFX = "1",
	Sound_SFXVolume = "1",
	Sound_MusicVolume = "0",
	Sound_AmbienceVolume = "0",
}
-- Seconds after the last cast before the sound goes back. A cast lasts up to 21.
local SOUND_HOLD = 25

local holder, fishButton, lureButton, barWatcher, soundWatcher
local barRunning = false
local lureItem -- the lure the Lure button uses, nil when there is none

-- ---------------------------------------------------------------------------
-- Reading
-- ---------------------------------------------------------------------------

local function FishingSkill()
	local _, _, _, fishing = GetProfessions()
	if not fishing then
		return nil
	end
	local name, _, rank, maxRank = GetProfessionInfo(fishing)
	return name, rank, maxRank
end

-- The Fishing cast from the spell book. nil when not known. On Forever the
-- first entry of the skill line is "Bait and Tackle", which only opens the
-- profession window, so take the entry named after the profession and fall
-- back to the last active one.
local function FishingSpellID()
	local _, _, _, fishing = GetProfessions()
	if not fishing then
		return
	end
	local profName, _, _, _, numSpells, spellOffset = GetProfessionInfo(fishing)
	if not numSpells or numSpells < 1 or not spellOffset then
		return
	end
	local fallback
	for slot = spellOffset + 1, spellOffset + numSpells do
		local info = C_SpellBook.GetSpellBookItemInfo(slot, PLAYER_BANK)
		if info and info.spellID and not info.isPassive then
			if info.name == profName then
				return info.spellID
			end
			fallback = info.spellID
		end
	end
	return fallback
end

-- The best lure in your bags that you can use now.
local function BestLure()
	for _, lure in ipairs(LURES) do
		local id = lure[1]
		if C_Item.GetItemCount(id) > 0 and C_Item.IsUsableItem(id) then
			return id
		end
	end
end

-- Seconds left on a lure on the main hand, nil when it has none.
local function LureTimeLeft()
	local info = C_PaperDollInfo.GetTemporaryEnchantmentInfo(MAIN_HAND)
	if not info then
		return
	end
	local left, enchantID = info.remainingTimeMs, info.enchantID
	if left and (not enchantID or LURE_ENCHANTS[enchantID]) then
		return left / 1000
	end
end

-- ---------------------------------------------------------------------------
-- Buttons
-- ---------------------------------------------------------------------------

local function UpdateLureText()
	local left = LureTimeLeft()
	if left and left > 0 then
		lureButton.Time:SetText(format("%dm", math_ceil(left / 60)))
		lureButton.icon:SetDesaturated(false)
	else
		lureButton.Time:SetText("")
		lureButton.icon:SetDesaturated(lureItem == nil)
	end
	local count = lureItem and C_Item.GetItemCount(lureItem) or 0
	lureButton.Count:SetText(count > 1 and count or "")
end

-- Whether a fishing pole is in the main hand, the only time the bar shows.
local function PoleEquipped()
	local itemID = GetInventoryItemID("player", MAIN_HAND)
	if not itemID then
		return false
	end
	local _, _, _, _, _, classID, subclassID = C_Item.GetItemInfoInstant(itemID)
	return classID == Enum.ItemClass.Weapon and subclassID == Enum.ItemWeaponSubclass.Fishingpole
end

-- What the buttons were last given, so an unchanged value is not written again.
-- False until the first write, which nil (no spell, no lure) must still trigger.
local appliedSpell, appliedLure = false, false

-- The spell and the lure macro, out of combat only. Bags change all the time
-- while questing, so nothing is read or written while no pole is in hand; the
-- bar is hidden then, and equipping one runs this again.
local function Apply()
	if not barRunning or not PoleEquipped() then
		return
	end
	if InCombatLockdown() then
		K.DeferCombat("FishingBar", Apply)
		return
	end
	local spellID = FishingSpellID()
	if spellID ~= appliedSpell then
		appliedSpell = spellID
		fishButton:SetAttribute("spell", spellID)
		local info = spellID and C_Spell.GetSpellInfo(spellID)
		fishButton.icon:SetTexture(info and info.iconID or 136245)
	end

	lureItem = BestLure()
	if lureItem ~= appliedLure then
		appliedLure = lureItem
		if lureItem then
			lureButton:SetAttribute("macrotext1", format("/use item:%d\n/use %d", lureItem, MAIN_HAND))
			lureButton.icon:SetTexture(C_Item.GetItemIconByID(lureItem))
		else
			lureButton:SetAttribute("macrotext1", nil)
			lureButton.icon:SetTexture(C_Item.GetItemIconByID(LURES[#LURES][1]))
		end
	end
	UpdateLureText()
end

local function FishTooltip(self)
	GameTooltip:SetOwner(self, "ANCHOR_TOP")
	local name, rank, maxRank = FishingSkill()
	if not name then
		GameTooltip:SetText(L["You have not learned Fishing."], 1, 1, 1)
	else
		GameTooltip:SetText(name, 1, 1, 1)
		GameTooltip:AddLine(format(L["Skill %d / %d"], rank or 0, maxRank or 0), 1, 0.82, 0)
	end
	GameTooltip:Show()
end

local function LureTooltip(self)
	GameTooltip:SetOwner(self, "ANCHOR_TOP")
	if lureItem then
		GameTooltip:SetItemByID(lureItem)
	else
		GameTooltip:SetText(L["No lure you can use in your bags."], 1, 1, 1)
	end
	local left = LureTimeLeft()
	if left and left > 0 then
		GameTooltip:AddLine(format(L["Lure on the pole for %d more minutes."], math_ceil(left / 60)), 0.5, 1, 0.5)
	end
	GameTooltip:Show()
end

local function NewButton(name, kind)
	local button = CreateFrame("Button", name, holder, "SecureActionButtonTemplate")
	button:SetSize(SIZE, SIZE)
	button:RegisterForClicks("AnyUp", "AnyDown")
	button:SetAttribute("type1", kind)
	button.icon = button:CreateTexture(nil, "ARTWORK")

	local text = CreateFrame("Frame", nil, button)
	text:SetAllPoints()
	text:SetFrameLevel(button:GetFrameLevel() + 3)
	local font = K.GetFont(C.ActionBar.Font)
	local flag = C.ActionBar.FontFlag ~= "NONE" and C.ActionBar.FontFlag or ""

	local count = text:CreateFontString(nil, "OVERLAY")
	count:SetFont(font, C.ActionBar.FontSize, flag)
	count:SetPoint("BOTTOMRIGHT", -2, 3)
	button.Count = count

	local time = text:CreateFontString(nil, "OVERLAY")
	time:SetFont(font, C.ActionBar.FontSize, flag)
	time:SetPoint("TOPLEFT", 2, -3)
	time:SetTextColor(0.5, 1, 0.5)
	button.Time = time

	local hotkey = text:CreateFontString(nil, "OVERLAY")
	hotkey:SetFont(font, C.ActionBar.FontSize, flag)
	hotkey:SetPoint("TOPRIGHT", -2, -3)
	button.HotKey = hotkey

	button:SetScript("OnLeave", GameTooltip_Hide)
	local bars = K:GetModule("ActionBars", true)
	if bars and bars.StyleAuxButton then
		bars:StyleAuxButton(button)
	else
		button.icon:SetAllPoints()
		K.CreateBorder(button)
	end
	return button
end

local function UpdateHotKey()
	local key = GetBindingKey("CLICK " .. FISH_NAME .. ":LeftButton")
	fishButton.HotKey:SetText(key and GetBindingText(key, true) or "")
end

local function Build()
	holder = CreateFrame("Frame", "KKUI_FishingBar", UIParent)
	holder:SetSize(SIZE * 2 + SPACING, SIZE)
	K.CreateMover(holder, "FishingBar", L["Fishing Bar"], { "BOTTOM", UIParent, "BOTTOM", 0, 260 }, SIZE * 2 + SPACING, SIZE)

	fishButton = NewButton(FISH_NAME, "spell")
	fishButton:SetPoint("LEFT", holder, "LEFT", 0, 0)
	fishButton:HookScript("OnEnter", FishTooltip)

	lureButton = NewButton(LURE_NAME, "macro")
	lureButton:SetPoint("LEFT", fishButton, "RIGHT", SPACING, 0)
	lureButton:HookScript("OnEnter", LureTooltip)

	-- The minutes left tick from a plain child, so the secure button runs nothing.
	K.NewTicker(CreateFrame("Frame", nil, lureButton), 1, UpdateLureText)
end

-- ---------------------------------------------------------------------------
-- Fishing sounds
-- ---------------------------------------------------------------------------

local soundTimer

local function RestoreSound()
	if soundTimer then
		soundTimer:Cancel()
		soundTimer = nil
	end
	local db = _G.KkthnxUIDB
	local saved = db and db.fishingSoundRestore
	if not saved then
		return
	end
	for cvar, value in pairs(saved) do
		SetCVar(cvar, value)
	end
	db.fishingSoundRestore = nil
end
-- Also run at login with the option off, for values left when it was on.
Module.RestoreFishingSound = RestoreSound

local function BoostSound()
	local db = _G.KkthnxUIDB
	if not db then
		return
	end
	if not db.fishingSoundRestore then
		local saved = {}
		for cvar in pairs(SOUND_CVARS) do
			saved[cvar] = GetCVar(cvar)
		end
		db.fishingSoundRestore = saved
	end
	for cvar, value in pairs(SOUND_CVARS) do
		SetCVar(cvar, value)
	end
	if soundTimer then
		soundTimer:Cancel()
	end
	soundTimer = C_Timer.NewTimer(SOUND_HOLD, RestoreSound)
end

local function OnChannelStart(_, _, unit, _, spellID)
	if K.IsSecret(unit) or unit ~= "player" or not K.IsReadable(spellID) then
		return
	end
	local fishing = FishingSpellID()
	if fishing and spellID == fishing then
		BoostSound()
	end
end

-- ---------------------------------------------------------------------------
-- Setup
-- ---------------------------------------------------------------------------

local function OnBarEvent(_, event)
	if event == "UPDATE_BINDINGS" then
		UpdateHotKey()
	else
		Apply()
	end
end

-- Put the bar in line with its option. The buttons are secure, so in a fight
-- this waits for the end of it and reads the option again then.
local function SyncBar()
	if InCombatLockdown() then
		K.DeferCombat("FishingBar.Sync", SyncBar)
		return
	end
	local on = C.QoL.FishingBar and true or false
	if on == barRunning then
		return
	end
	barRunning = on
	if not on then
		barWatcher:UnregisterAllEvents()
		UnregisterStateDriver(holder, "visibility")
		holder:Hide()
		K.SetMoverEnabled("FishingBar", false)
		return
	end
	if not holder then
		Build()
		barWatcher = CreateFrame("Frame")
		barWatcher:SetScript("OnEvent", OnBarEvent)
	end
	K.SetMoverEnabled("FishingBar", true)
	-- Localized subclass name, as the macro condition wants it.
	local poles = C_Item.GetItemSubClassInfo(Enum.ItemClass.Weapon, Enum.ItemWeaponSubclass.Fishingpole)
	RegisterStateDriver(holder, "visibility", format("[petbattle][vehicleui][overridebar] hide; [equipped:%s] show; hide", poles or "Fishing Poles"))
	barWatcher:RegisterEvent("PLAYER_ENTERING_WORLD")
	barWatcher:RegisterEvent("BAG_UPDATE_DELAYED")
	barWatcher:RegisterEvent("SKILL_LINES_CHANGED")
	barWatcher:RegisterEvent("LEARNED_SPELL_IN_SKILL_LINE")
	barWatcher:RegisterUnitEvent("UNIT_INVENTORY_CHANGED", "player")
	barWatcher:RegisterEvent("UPDATE_BINDINGS")
	UpdateHotKey()
	Apply()
end

function Module:SetupFishingBar()
	if GetProfessions and C_PaperDollInfo and C_PaperDollInfo.GetTemporaryEnchantmentInfo and C_Item.GetItemSubClassInfo then
		SyncBar()
	end
end

function Module:StopFishingBar()
	if holder or barRunning then
		SyncBar()
	end
end

function Module:SetupFishingSounds()
	-- Values left from a reload or crash in the middle of a cast go back first.
	RestoreSound()
	if not soundWatcher then
		soundWatcher = CreateFrame("Frame")
		soundWatcher:SetScript("OnEvent", function(self, event, ...)
			if event == "UNIT_SPELLCAST_CHANNEL_START" then
				OnChannelStart(self, event, ...)
			else
				RestoreSound()
			end
		end)
	end
	soundWatcher:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_START", "player")
	soundWatcher:RegisterEvent("PLAYER_REGEN_DISABLED")
	soundWatcher:RegisterEvent("PLAYER_LOGOUT")
end

function Module:StopFishingSounds()
	soundWatcher:UnregisterAllEvents()
	RestoreSound()
end
