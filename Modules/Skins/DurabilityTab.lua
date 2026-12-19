--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Skins/DurabilityTab.lua
	Purpose:
		A tab under the character window with the durability of the most worn piece
		you have on, the same number the character button, the AFK screen and the low
		durability warning use. Pointing at it lists every damaged piece, worst
		first, with the repair cost, and lights up their slots. It is centred under
		the stats pane, or at the window's bottom right while that pane is folded away.

		The tab is drawn with the art of the game's own window tabs, so it looks
		like one. It does not use Blizzard's tab template, which adds each tab to a
		list on its parent and would write to the character window.

		It is not a row in the stats list. The game builds that list in one pass over
		a shared table, so a row of ours in there would taint the reading of every
		stat, and those can be secret.

		It hangs from the paper doll page, so it is only there on that tab of the
		window, and it listens to events only while it can be seen.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:NewModule("DurabilityTab")

local _G = _G
local floor = math.floor
local format = string.format
local ipairs = ipairs
local pairs = pairs
local sort = table.sort
local CreateFrame = CreateFrame
local GameTooltip = GameTooltip
local GetInventoryItemDurability = GetInventoryItemDurability
local GetInventoryItemLink = GetInventoryItemLink
local GetInventoryItemTexture = GetInventoryItemTexture
local IsReadable = K.IsReadable

-- The height of the game's window tabs, and how far their art reaches up under
-- the window's border.
local TAB_HEIGHT = 32
local TAB_OVERLAP = 2
-- In from the window's corner while the stats pane is folded away.
local TAB_RIGHT = -18
local TEXT_PADDING = 14
local TEXT_GAP = 8
local TEXT_Y = 2

-- The gear that wears, by inventory slot id.
local SLOTS = {
	[1] = "CharacterHeadSlot",
	[3] = "CharacterShoulderSlot",
	[5] = "CharacterChestSlot",
	[6] = "CharacterWaistSlot",
	[7] = "CharacterLegsSlot",
	[8] = "CharacterFeetSlot",
	[9] = "CharacterWristSlot",
	[10] = "CharacterHandsSlot",
	[16] = "CharacterMainHandSlot",
	[17] = "CharacterSecondaryHandSlot",
	[18] = "CharacterRangedSlot",
}
local FIRST_SLOT, LAST_SLOT = 1, 18

local watcher, tab
local glows = {}

local function Percent(share)
	return format("%d%%", floor(share * 100 + 1e-9))
end

-- ---------------------------------------------------------------------------
-- What is damaged
-- ---------------------------------------------------------------------------

local function WorstFirst(a, b)
	if a.share ~= b.share then
		return a.share < b.share
	end
	return a.slot < b.slot
end

local function DamagedItems()
	local list = {}
	for slot = FIRST_SLOT, LAST_SLOT do
		local current, maximum = GetInventoryItemDurability(slot)
		if SLOTS[slot] and IsReadable(current) and IsReadable(maximum) and maximum > 0 and current < maximum then
			list[#list + 1] = { slot = slot, current = current, maximum = maximum, share = current / maximum }
		end
	end
	sort(list, WorstFirst)
	return list
end

-- What a vendor asks for one piece. The game puts it in the item's tooltip data
-- and shows it only in repair mode.
local function RepairCost(slot)
	local info = _G.C_TooltipInfo
	local data = info and info.GetInventoryItem and info.GetInventoryItem("player", slot)
	local cost = IsReadable(data) and data.repairCost
	return IsReadable(cost) and cost or 0
end

-- ---------------------------------------------------------------------------
-- Slots
-- ---------------------------------------------------------------------------

local function HideGlows()
	for _, glow in pairs(glows) do
		glow:Hide()
	end
end

-- Our own frames laid over the slots, so nothing is put on Blizzard's buttons.
local function ShowGlow(item)
	local button = _G[SLOTS[item.slot]]
	if not button then
		return
	end
	local glow = glows[item.slot]
	if not glow then
		local host = CreateFrame("Frame", nil, watcher)
		host:SetAllPoints(button)
		host:SetFrameLevel(button:GetFrameLevel() + 5)
		glow = K.CreateHighlightBorder(host)
		glows[item.slot] = glow
	end
	local color = K.Colors[item.current == 0 and "negative" or "warning"]
	K.SetBorderColor(glow.Glow, color[1], color[2], color[3], 1)
	glow:Show()
end

-- ---------------------------------------------------------------------------
-- Tooltip
-- ---------------------------------------------------------------------------

local function ItemLabel(slot)
	local link = GetInventoryItemLink("player", slot)
	link = IsReadable(link) and link:gsub("[%[%]]", "") or _G.UNKNOWN
	local icon = GetInventoryItemTexture("player", slot)
	if IsReadable(icon) then
		-- Cropped like the icons on the slots.
		return format("|T%s:16:16:0:0:64:64:5:59:5:59|t %s", icon, link)
	end
	return link
end

local function ShowTooltip()
	HideGlows()
	GameTooltip:SetOwner(tab, "ANCHOR_NONE")
	GameTooltip:ClearAllPoints()
	GameTooltip:SetPoint("TOPLEFT", tab, "TOPRIGHT", 12, 0)
	GameTooltip:AddLine(L["Durability"], 1, 1, 1)

	local list = DamagedItems()
	if #list == 0 then
		local c = K.Colors.positive
		GameTooltip:AddLine(L["Nothing you have on is damaged."], c[1], c[2], c[3])
	end

	local cost = 0
	for _, item in ipairs(list) do
		local right
		if item.current == 0 then
			right = K.ColorText("negative", L["Broken"])
		else
			right = K.ColorText("muted", item.current .. " / " .. item.maximum) .. "  " .. K.ColorText(K.DurabilityColor(item.share), Percent(item.share))
		end
		GameTooltip:AddDoubleLine(ItemLabel(item.slot), right, 1, 1, 1, 1, 1, 1)
		ShowGlow(item)
		cost = cost + RepairCost(item.slot)
	end
	if cost > 0 then
		GameTooltip:AddLine(" ")
		GameTooltip:AddDoubleLine(L["Repair cost"], K.CoinString(cost), nil, nil, nil, 1, 1, 1)
	end
	GameTooltip:Show()
end

local function HideTooltip()
	HideGlows()
	if GameTooltip:GetOwner() == tab then
		GameTooltip:Hide()
	end
end

-- ---------------------------------------------------------------------------
-- Tab
-- ---------------------------------------------------------------------------

-- The stats pane keeps its place while hidden, so the tab has to be moved off it.
local function Place()
	local window = _G.CharacterFrame
	local pane = window.RightPaneHost
	tab:ClearAllPoints()
	if pane and pane:IsShown() then
		tab:SetPoint("TOP", pane, "BOTTOM", 0, TAB_OVERLAP)
	else
		tab:SetPoint("TOPRIGHT", window, "BOTTOMRIGHT", TAB_RIGHT, TAB_OVERLAP)
	end
end

-- Nothing on that can wear means no tab.
local function Update()
	local lowest = K.LowestDurability()
	tab:SetShown(lowest ~= nil)
	if not lowest then
		return
	end
	-- White like the stats while the gear is fine.
	local color, text = K.DurabilityColor(lowest), Percent(lowest)
	tab.Value:SetText(color == "text" and text or K.ColorText(color, text))
	tab:SetWidth((tab.Label:GetStringWidth() or 0) + TEXT_GAP + (tab.Value:GetStringWidth() or 0) + TEXT_PADDING * 2)
	if GameTooltip:GetOwner() == tab then
		ShowTooltip()
	end
end

-- The three pieces of a window tab, at the offsets Blizzard gives them.
local function AddArt(layer)
	local left = tab:CreateTexture(nil, layer)
	left:SetAtlas("uiframe-tab-left", true)
	left:SetPoint("TOPLEFT", -3, 0)
	local right = tab:CreateTexture(nil, layer)
	right:SetAtlas("uiframe-tab-right", true)
	right:SetPoint("TOPRIGHT", 7, 0)
	local middle = tab:CreateTexture(nil, layer)
	middle:SetAtlas("_uiframe-tab-center", true)
	middle:SetHorizTile(true)
	middle:SetPoint("TOPLEFT", left, "TOPRIGHT")
	middle:SetPoint("TOPRIGHT", right, "TOPLEFT")
	return left, right, middle
end

local function Create()
	local page, window = _G.PaperDollFrame, _G.CharacterFrame
	if not (page and window) then
		return false
	end

	watcher = CreateFrame("Frame", nil, page)
	watcher:Hide()

	tab = CreateFrame("Frame", nil, watcher)
	tab:SetHeight(TAB_HEIGHT)
	tab:EnableMouse(true)
	AddArt("BACKGROUND")
	for _, piece in ipairs({ AddArt("HIGHLIGHT") }) do
		piece:SetBlendMode("ADD")
		piece:SetAlpha(0.4)
	end

	-- The fonts and the colon of the game's stat rows.
	tab.Label = tab:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	tab.Label:SetPoint("LEFT", TEXT_PADDING, TEXT_Y)
	tab.Label:SetText(format(_G.STAT_FORMAT or "%s:", L["Durability"]))
	tab.Value = tab:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	tab.Value:SetPoint("RIGHT", -TEXT_PADDING, TEXT_Y)

	tab:SetScript("OnEnter", ShowTooltip)
	tab:SetScript("OnLeave", HideTooltip)
	tab:SetScript("OnHide", HideTooltip)

	Place()
	if window.RightPaneHost then
		window.RightPaneHost:HookScript("OnShow", Place)
		window.RightPaneHost:HookScript("OnHide", Place)
		-- A pane saved as folded is only hidden as the window opens, which may not
		-- fire its OnHide.
		window:HookScript("OnShow", Place)
	end

	watcher:SetScript("OnEvent", Update)
	watcher:SetScript("OnShow", function(self)
		self:RegisterEvent("UPDATE_INVENTORY_DURABILITY")
		self:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
		Update()
	end)
	watcher:SetScript("OnHide", watcher.UnregisterAllEvents)
	return true
end

-- ---------------------------------------------------------------------------
-- Lifecycle
-- ---------------------------------------------------------------------------

function Module:Refresh()
	local on = C.Skins.DurabilityTab
	if on and not watcher and not Create() then
		return
	end
	if watcher then
		watcher:SetShown(on and true or false)
	end
end

function Module:OnEnable()
	self:Refresh()
end
