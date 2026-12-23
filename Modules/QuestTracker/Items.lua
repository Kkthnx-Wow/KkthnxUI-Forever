--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/QuestTracker/Items.lua
	Purpose:
		The buttons for usable quest items beside their quests. They are secure, so
		nothing can place, show or hide them in combat. They hang from the tracker's
		mover and not from the tracker: a frame that a secure one is anchored to
		becomes protected too, and the tracker has to change in a fight. Count,
		cooldown and the range tint are plain textures and texts and stay current.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:GetModule("QuestTracker")

local match = string.match
local tonumber = tonumber

local CreateFrame = CreateFrame
local C_Item = C_Item
local GameTooltip = GameTooltip
local GetQuestLogSpecialItemInfo = GetQuestLogSpecialItemInfo
local InCombatLockdown = InCombatLockdown
local ChatFrameUtil = ChatFrameUtil
local IsModifiedClick = IsModifiedClick
local IsQuestLogSpecialItemInRange = IsQuestLogSpecialItemInRange
local UIParent = UIParent
local UnitExists = UnitExists

local RANGE_INTERVAL = 0.2

local holder, rangeFrame
local buttons = {}
local active = 0

local function OnEnter(self)
	if self.itemLink then
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:SetHyperlink(self.itemLink)
		GameTooltip:Show()
	end
end

local function OnLeave()
	GameTooltip:Hide()
end

-- Shift-click puts the item in an open chat box. With none open the item is used,
-- like on a plain click.
local function PreClick(self)
	if InCombatLockdown() then
		return
	end
	self.links = IsModifiedClick("CHATLINK") and ChatFrameUtil.GetActiveWindow() ~= nil
	self:SetAttribute("type", not self.links and "item" or nil)
end

local function PostClick(self)
	if self.links then
		self.links = nil
		ChatFrameUtil.InsertLink(self.itemLink)
		if not InCombatLockdown() then
			self:SetAttribute("type", "item")
		end
	end
end

local function NewButton()
	local button = CreateFrame("Button", nil, holder, "SecureActionButtonTemplate")
	button:SetSize(Module.ITEM_SIZE, Module.ITEM_SIZE)
	-- Acts on the release, whatever the key down setting says.
	button:RegisterForClicks("AnyUp")
	button:SetAttribute("useOnKeyDown", false)
	button:SetAttribute("type", "item")

	button.icon = button:CreateTexture(nil, "ARTWORK")
	button.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	button.icon:SetPoint("TOPLEFT", button, "TOPLEFT", 1, -1)
	button.icon:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -1, 1)

	button.cooldown = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
	button.cooldown:SetAllPoints(button.icon)
	K.StyleCooldownSwipe(button.cooldown)

	-- Above the cooldown, so the swipe never covers the number.
	local text = CreateFrame("Frame", nil, button)
	text:SetAllPoints(button)
	text:SetFrameLevel(button.cooldown:GetFrameLevel() + 1)
	button.Count = text:CreateFontString(nil, "OVERLAY")
	button.Count:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -1, 2)
	K.SetFont(button.Count, 11, "OUTLINE")

	button:SetScript("PreClick", PreClick)
	button:SetScript("PostClick", PostClick)
	button:SetScript("OnEnter", OnEnter)
	button:SetScript("OnLeave", OnLeave)
	K.StyleButtonStates(button, 1)
	K.CreateBorder(button)
	button:Hide()
	return button
end

local function UpdateCount(button)
	local count = C_Item.GetItemCount(button.itemID)
	button.Count:SetText(count > 1 and count or "")
end

local function UpdateCooldown(button)
	-- Not running yet means a cooldown that waits for the fight to end.
	local start, duration, running = C_Item.GetItemCooldown(button.itemID)
	if running and running ~= 0 and start and duration and duration > 0 then
		button.cooldown:SetCooldown(start, duration)
	else
		button.cooldown:Clear()
	end
end

-- The quest log can reorder in a fight while the button keeps its item, so the
-- index is checked against the item first.
local function UpdateRange(button)
	local index = button.record.logIndex
	local out = false
	if index and UnitExists("target") and GetQuestLogSpecialItemInfo(index) == button.itemLink then
		out = IsQuestLogSpecialItemInRange(index) == 0
	end
	if out ~= button.outOfRange then
		button.outOfRange = out
		if out then
			local color = C.ActionBar.RangeColor or K.Colors.negative
			button.icon:SetVertexColor(color[1], color[2], color[3])
		else
			button.icon:SetVertexColor(1, 1, 1)
		end
	end
end

local function UpdateRanges()
	for index = 1, active do
		UpdateRange(buttons[index])
	end
end

function Module:ItemCount()
	return active
end

-- x and y are where the list starts. Does nothing in combat, the refresh after the
-- fight calls again.
function Module:PlaceItems(rows, x, y)
	if InCombatLockdown() then
		return
	end
	local count = 0
	for index = 1, #rows do
		local row = rows[index]
		local link = row.record.item
		local itemID = tonumber(match(link, "item:(%d+)"))
		if itemID then
			count = count + 1
			local button = buttons[count]
			if not button then
				button = NewButton()
				buttons[count] = button
			end
			button.record = row.record
			if button.itemLink ~= link then
				button.itemLink, button.itemID = link, itemID
				button:SetAttribute("item", "item:" .. itemID)
				button.icon:SetTexture(C_Item.GetItemIconByID(itemID))
			end
			local top = y + row.y
			if button.x ~= x or button.y ~= top then
				button.x, button.y = x, top
				button:ClearAllPoints()
				button:SetPoint("TOPLEFT", holder, "TOPLEFT", x, -top)
			end
			UpdateCount(button)
			UpdateCooldown(button)
			UpdateRange(button)
			button:Show()
		end
	end
	for index = count + 1, active do
		buttons[index]:Hide()
	end
	active = count
	self:UpdateRangeWatch()
end

-- Range is only asked for while there is a button and a target.
function Module:UpdateRangeWatch()
	rangeFrame:SetShown(active > 0 and UnitExists("target") and true or false)
	UpdateRanges()
end

function Module:UpdateItems()
	for index = 1, active do
		UpdateCount(buttons[index])
		UpdateCooldown(buttons[index])
	end
end

-- Alpha is the one thing a protected frame takes in combat.
function Module:SetItemAlpha(alpha)
	holder:SetAlpha(alpha)
end

function Module:BuildItems()
	holder = CreateFrame("Frame", "KKUI_QuestTrackerItems", UIParent)
	holder:SetFrameStrata("MEDIUM")
	holder:SetSize(1, 1)
	holder:SetPoint("TOPLEFT", self.mover, "TOPLEFT", 0, 0)
	self.secureHolder = holder

	rangeFrame = CreateFrame("Frame", nil, UIParent)
	rangeFrame:Hide()
	K.NewTicker(rangeFrame, RANGE_INTERVAL, UpdateRanges)
end
