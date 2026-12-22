--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Bags/Viewer.lua
	Purpose:
		The storage window. It shows what Storage.lua remembers: the bank away from
		a banker, and the bags, bank, worn gear and mail of your other characters.
		It opens from the bag window's toolbar or with /kk bank.

		Nothing in it can be used or moved. The squares are plain buttons drawn from
		the saved text, so the window works in a fight too.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("Bags", true)
if not (Module and Module.Storage) then
	return
end

local ipairs = ipairs
local type = type
local time = time
local format = string.format
local floor = math.floor
local ceil = math.ceil
local max = math.max
local min = math.min
local tsort = table.sort
local tinsert = table.insert
local wipe = wipe

local CreateFrame = CreateFrame
local GameTooltip = GameTooltip
local MenuUtil = MenuUtil
local C_Item = C_Item
local IsSecret = K.IsSecret

local Storage = Module.Storage

local MARGIN = 12
local GAP = 6
local BUTTON_HEIGHT = 20
-- The character button and the search box, then the tabs, then the grid.
local TAB_TOP = 36
local GRID_TOP = 66
local FOOTER = 28
-- The narrowest window: the character button, the search box and the close button.
local MIN_WIDTH = 360
-- Rows shown at once, fewer on a screen without the room. The wheel scrolls.
local MAX_ROWS = 14
local MIN_ROWS = 4
-- What a window at its default spot leaves free of the screen's height.
local SCREEN_ROOM = 250
local WEAPON, ARMOR = 2, 4
local ARROW = K.MediaFolder .. "Textures\\DropdownArrow.tga"

local EMPTY = {
	bags = L["Nothing saved yet. Log in to this character once."],
	worn = L["Nothing saved yet. Log in to this character once."],
	bank = L["Nothing saved yet. Visit a bank with this character once."],
	mail = L["Nothing saved yet. Open a mailbox with this character once."],
}

local viewer

-- ---------------------------------------------------------------------------
-- The items of one place
-- ---------------------------------------------------------------------------

local function SortItems(a, b)
	if a.quality ~= b.quality then
		return a.quality > b.quality
	end
	if a.classID ~= b.classID then
		return a.classID < b.classID
	end
	if a.itemID ~= b.itemID then
		return a.itemID < b.itemID
	end
	return a.payload < b.payload
end

-- An item the client has not loaded yet is asked for here and drawn again once
-- its data arrives (ItemInfoArrived in Core.lua).
local function AddItems(list, text)
	local complete = true
	for payload, itemID, count in Storage.Each(text) do
		local link = "item:" .. payload
		local name, fullLink, quality = C_Item.GetItemInfo(link)
		if not name then
			Module.pendingItems[itemID] = true
			complete = false
		end
		local _, _, _, _, icon, classID = C_Item.GetItemInfoInstant(itemID)
		list[#list + 1] = {
			payload = payload,
			itemID = itemID,
			count = count,
			link = link,
			-- What the search reads (Search.LinkFacts).
			info = { itemID = itemID, itemName = name, hyperlink = fullLink or link, quality = quality, stackCount = count },
			icon = icon,
			classID = classID or 0,
			quality = quality or 1,
		}
	end
	return complete
end

-- The list each tab was last drawn from, kept while the saved text is the same,
-- so a letter typed in the search reads nothing again. Emptied when the window
-- hides. A list with an item still loading is never kept.
local kept = {}

local function ReadPlace(entry, place)
	local text, keys = entry[place], place == "bags" and entry.keys or nil
	local last = kept[place]
	if last and last.text == text and last.keys == keys then
		return last.list
	end
	local list = {}
	local complete = AddItems(list, text)
	complete = AddItems(list, keys) and complete
	-- Worn gear stays in the order of its slots.
	if place ~= "worn" then
		tsort(list, SortItems)
	end
	kept[place] = complete and { text = text, keys = keys, list = list } or nil
	return list
end

-- ---------------------------------------------------------------------------
-- Squares
-- ---------------------------------------------------------------------------

local function OnEnter(self)
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	GameTooltip:SetHyperlink(self.link)
	GameTooltip:Show()
end

-- Shift-click links the item, control-click tries it on, as anywhere else.
local function OnClick(self)
	local _, link = C_Item.GetItemInfo(self.link)
	if link then
		HandleModifiedItemClick(link)
	end
end

local function CreateSquare(f)
	local button = CreateFrame("Button", nil, f)
	K.CreateBackground(button, K.Colors.bg[1], K.Colors.bg[2], K.Colors.bg[3], 0.9)
	K.CreateBorder(button)
	K.StyleButtonStates(button, 1)
	local icon = button:CreateTexture(nil, "ARTWORK")
	icon:SetPoint("TOPLEFT", 1, -1)
	icon:SetPoint("BOTTOMRIGHT", -1, 1)
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	button.Icon = icon
	local count = button:CreateFontString(nil, "OVERLAY")
	K.SetFont(count, 14, K.FontOutlineStyle())
	count:SetPoint("BOTTOMRIGHT", -2, 2)
	button.Count = count
	local level = button:CreateFontString(nil, "OVERLAY")
	K.SetFont(level, 12, K.FontOutlineStyle())
	level:SetPoint("TOPLEFT", 1, -1)
	button.Level = level
	button:HookScript("OnEnter", OnEnter)
	button:HookScript("OnLeave", GameTooltip_Hide)
	button:SetScript("OnClick", OnClick)
	return button
end

local function FillSquare(button, item, size)
	button.link = item.link
	button:SetSize(size, size)
	button.Icon:SetTexture(item.icon)
	button.Count:SetText(item.count > 1 and item.count or "")
	K.FitCountText(button.Count, size - 4)
	K.SetQualityBorder(button.KKUI_Border, item.info.quality)
	local text = ""
	if C.Bags.ShowItemLevel and (item.classID == WEAPON or item.classID == ARMOR) then
		local level = C_Item.GetDetailedItemLevelInfo(item.link)
		if not IsSecret(level) and type(level) == "number" and level > 1 then
			local r, g, b, isQuality = K.ItemQualityColor(item.info.quality)
			if not isQuality then
				r, g, b = 1, 1, 1
			end
			button.Level:SetTextColor(r, g, b)
			text = level
		end
	end
	button.Level:SetText(text)
end

-- ---------------------------------------------------------------------------
-- The window
-- ---------------------------------------------------------------------------

local function TextButton(f, onClick)
	local button = CreateFrame("Button", nil, f)
	button:SetHeight(BUTTON_HEIGHT)
	button.Text = button:CreateFontString(nil, "OVERLAY")
	K.SetFont(button.Text, 12, K.FontOutlineStyle())
	button.Text:SetPoint("CENTER")
	button:SetFontString(button.Text)
	K.SkinButton(button)
	button:SetScript("OnClick", onClick)
	return button
end

local function Select(key)
	viewer.key = key
	viewer.offset = 0
	Module:RefreshViewer()
end

local function CharacterMenu(button)
	if not (MenuUtil and MenuUtil.CreateContextMenu) or K.MenuBlocked() then
		return
	end
	local list = Module:StoredCharacters()
	local realm = GetRealmName()
	MenuUtil.CreateContextMenu(button, function(_, root)
		root:CreateTitle(L["Characters"])
		local shown
		for _, char in ipairs(list) do
			local text = K.ClassColorText(char.class, char.name)
			if char.level then
				text = text .. "  " .. char.level
			end
			if char.realm and char.realm ~= realm then
				text = text .. "  " .. K.ColorText("muted", char.realm)
			end
			root:CreateRadio(text, function()
				return viewer.key == char.key
			end, function()
				Select(char.key)
			end)
			if char.key == viewer.key then
				shown = char
			end
		end
		if shown and not shown.own then
			root:CreateDivider()
			root:CreateButton(format(L["Remove %s"], shown.name), function()
				K.Confirm(format(L["Forget everything saved about the items of %s?"], shown.name), function()
					Module:ForgetStored(shown.key)
					Select(K.GetCharKey())
				end)
			end)
		end
	end)
end

local function BuildViewer()
	local f = CreateFrame("Frame", "KKUI_StorageFrame", UIParent)
	f:SetFrameStrata("HIGH")
	f:SetSize(MIN_WIDTH, 300)
	f:Hide()
	K.CreateGradientBackground(f, 0.95)
	K.CreateBorder(f)
	-- A click brings it in front of the bags and the bank, and the bank's own spot
	-- in the corner stays free.
	f:SetToplevel(true)
	K.MakeWindowDraggable(f, "StorageWindow", { "TOP", UIParent, "TOP", 0, -140 })
	tinsert(UISpecialFrames, "KKUI_StorageFrame")

	local close = CreateFrame("Button", "KKUI_StorageFrameClose", f, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -MARGIN, -9)
	K.SkinCloseButton(close)
	K.RegisterGamepadFrame(f, close)

	-- The character, which opens the list of them.
	local char = TextButton(f, CharacterMenu)
	char:SetPoint("TOPLEFT", f, "TOPLEFT", MARGIN, -10)
	char:SetWidth(170)
	char.Text:ClearAllPoints()
	char.Text:SetPoint("LEFT", 6, 0)
	char.Text:SetPoint("RIGHT", -18, 0)
	char.Text:SetJustifyH("LEFT")
	char.Text:SetWordWrap(false)
	local arrow = char:CreateTexture(nil, "OVERLAY")
	arrow:SetTexture(ARROW)
	arrow:SetSize(12, 12)
	arrow:SetPoint("RIGHT", -4, 0)
	-- A long name ends in dots on the button.
	char:HookScript("OnEnter", function(self)
		if self.Text:IsTruncated() then
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:SetText(self.Text:GetText())
			GameTooltip:Show()
		end
	end)
	char:HookScript("OnLeave", GameTooltip_Hide)
	f.Character = char

	local search = CreateFrame("EditBox", "KKUI_StorageFrameSearch", f)
	search:SetHeight(BUTTON_HEIGHT)
	search:SetPoint("LEFT", char, "RIGHT", GAP, 0)
	search:SetPoint("RIGHT", close, "LEFT", -GAP, 0)
	search:SetAutoFocus(false)
	K.SetFont(search, 12, "")
	search:SetTextInsets(4, 4, 0, 0)
	search:SetScript("OnEscapePressed", search.ClearFocus)
	search:SetScript("OnEnterPressed", search.ClearFocus)
	K.SkinEditBox(search)
	local placeholder = search:CreateFontString(nil, "ARTWORK")
	K.SetFont(placeholder, 12, "")
	placeholder:SetPoint("LEFT", search, "LEFT", 4, 0)
	placeholder:SetTextColor(K.Colors.muted[1], K.Colors.muted[2], K.Colors.muted[3])
	placeholder:SetText(L["Search"])
	local function Redraw()
		f.offset = 0
		Module:RefreshViewer()
	end
	search:SetScript("OnTextChanged", function(self)
		placeholder:SetShown(self:GetText() == "")
		K.Coalesce("Bags.ViewerSearch", 0, Redraw)
	end)
	f.Search = search

	f.Tabs = {}
	for i, place in ipairs(Storage.PLACES) do
		local tab = CreateFrame("Button", nil, f)
		tab:SetHeight(BUTTON_HEIGHT)
		tab.Text = tab:CreateFontString(nil, "OVERLAY")
		K.SetFont(tab.Text, 12, K.FontOutlineStyle())
		tab.Text:SetPoint("CENTER")
		-- The look of the tabs in the options, where the open one is pushed in.
		K.GUI.SetupStateButton(tab)
		K.GUI.HookStateButton(tab, K.GUI.PaintStateButton)
		tab:SetScript("OnClick", function()
			f.place = place
			f.offset = 0
			Module:RefreshViewer()
		end)
		if i == 1 then
			tab:SetPoint("TOPLEFT", f, "TOPLEFT", MARGIN, -TAB_TOP)
		else
			tab:SetPoint("LEFT", f.Tabs[i - 1], "RIGHT", GAP, 0)
		end
		tab.place = place
		f.Tabs[i] = tab
	end

	local note = f:CreateFontString(nil, "OVERLAY")
	K.SetFont(note, 13, "")
	-- Level with the middle of the grid, not of the window.
	note:SetPoint("LEFT", MARGIN, (FOOTER - GRID_TOP) / 2)
	note:SetPoint("RIGHT", -MARGIN, (FOOTER - GRID_TOP) / 2)
	note:SetTextColor(K.Colors.muted[1], K.Colors.muted[2], K.Colors.muted[3])
	f.Note = note

	local left = f:CreateFontString(nil, "OVERLAY")
	K.SetFont(left, 12, K.FontOutlineStyle())
	left:SetPoint("BOTTOMLEFT", MARGIN, 8)
	left:SetTextColor(K.Colors.silver[1], K.Colors.silver[2], K.Colors.silver[3])
	f.Room = left
	local right = f:CreateFontString(nil, "OVERLAY")
	K.SetFont(right, 12, K.FontOutlineStyle())
	right:SetPoint("BOTTOMRIGHT", -MARGIN, 8)
	right:SetTextColor(K.Colors.muted[1], K.Colors.muted[2], K.Colors.muted[3])
	f.Age = right

	-- A thin track on the right edge, shown while there is more than fits.
	local track = f:CreateTexture(nil, "ARTWORK")
	track:SetColorTexture(1, 1, 1, 0.05)
	track:SetPoint("TOPRIGHT", -4, -GRID_TOP)
	track:SetWidth(3)
	f.Track = track
	local thumb = f:CreateTexture(nil, "OVERLAY")
	thumb:SetColorTexture(K.Colors.muted[1], K.Colors.muted[2], K.Colors.muted[3], 0.6)
	thumb:SetWidth(3)
	f.Thumb = thumb
	f:EnableMouseWheel(true)
	f:SetScript("OnMouseWheel", function(self, delta)
		self.offset = self.offset - delta
		Module:RefreshViewer()
	end)

	f.squares = {}
	f.offset = 0
	f.place = "bank"
	f:SetScript("OnShow", function()
		Module:RefreshViewer()
	end)
	f:SetScript("OnHide", function()
		wipe(kept)
	end)
	return f
end

-- How long ago a place was read, or nothing for what is current.
local function AgeText(entry, place, own)
	if own and (place == "bags" or place == "worn") then
		return ""
	end
	local seen = (place == "bank" and entry.bankSeen) or (place == "mail" and entry.mailSeen) or entry.seen
	if type(seen) ~= "number" then
		return ""
	end
	local age = time() - seen
	-- SecondsToTime starts counting minutes at a minute and a half.
	if age < 90 then
		return L["Seen just now"]
	end
	return format(L["Seen %s ago"], SecondsToTime(age, true, true, 1))
end

local function RoomText(entry, place)
	local size, free = entry.bagSize, entry.bagFree
	if place == "bank" then
		size, free = entry.bankSize, entry.bankFree
	elseif place ~= "bags" then
		return ""
	end
	return size and free and format(L["%d of %d slots free"], free, size) or ""
end

function Module:RefreshViewer()
	local f = viewer
	if not f or not f:IsShown() then
		return
	end
	local own = K.GetCharKey()
	local entry = self:StoredEntry(f.key)
	if not entry then
		f.key = own
		entry = self:StoredEntry(own) or {}
	end
	f.Character.Text:SetText(K.ClassColorText(entry.class or K.Class, entry.name or K.PlayerFullName()))

	local Search = self.Search
	local query = Search.Parse(f.Search:GetText() or "")
	local size = C.Bags.ButtonSize
	-- The same gap as in the bags, wider for the two border styles that reach out.
	local space = C.Bags.Spacing + Module.BorderRoom()
	local step = size + space

	-- Every place is read, for the tallest one and for how many a search finds in each.
	local tabsWidth, most, list, hits = -GAP, 0, nil, nil
	for _, tab in ipairs(f.Tabs) do
		local items, found = ReadPlace(entry, tab.place), 0
		if query then
			for _, item in ipairs(items) do
				item.facts = item.facts or Search.LinkFacts(item.info)
				item.hit = Search.Match(query, item.facts)
				found = found + (item.hit and 1 or 0)
			end
		end
		local open = tab.place == f.place
		if open then
			list, hits = items, found
		end
		most = max(most, #items)
		tab.KKUI_Active = open
		K.GUI.PaintStateButton(tab)
		local name = Storage.NAMES[tab.place]
		tab.Text:SetText(query and format("%s (%d)", name, found) or name)
		tab:SetWidth(ceil(tab.Text:GetStringWidth() or 0) + 20)
		tabsWidth = tabsWidth + tab:GetWidth() + GAP
	end

	local perRow = max(C.Bags.BagsPerRow, ceil((max(MIN_WIDTH - MARGIN * 2, tabsWidth) + space) / step))
	-- One height for every tab, so the window does not jump between them.
	local fits = max(MIN_ROWS, min(MAX_ROWS, floor((UIParent:GetHeight() - SCREEN_ROOM) / step)))
	local rows = min(fits, max(MIN_ROWS, ceil(most / perRow)))
	f:SetSize(perRow * step - space + MARGIN * 2, GRID_TOP + rows * step - space + 10 + FOOTER)

	-- The matches first, so none waits further down.
	if query and hits > 0 then
		local sorted = {}
		for _, item in ipairs(list) do
			if item.hit then
				sorted[#sorted + 1] = item
			end
		end
		for _, item in ipairs(list) do
			if not item.hit then
				sorted[#sorted + 1] = item
			end
		end
		list = sorted
	end

	local total = ceil(#list / perRow)
	f.offset = max(0, min(f.offset, total - rows))
	local first = f.offset * perRow
	local shown = min(#list - first, rows * perRow)
	for i = 1, shown do
		local button = f.squares[i]
		if not button then
			button = CreateSquare(f)
			f.squares[i] = button
		end
		button:ClearAllPoints()
		button:SetPoint("TOPLEFT", f, "TOPLEFT", MARGIN + ((i - 1) % perRow) * step, -GRID_TOP - floor((i - 1) / perRow) * step)
		local item = list[first + i]
		FillSquare(button, item, size)
		button:SetAlpha((not query or item.hit) and 1 or 0.25)
		button:Show()
	end
	for i = shown + 1, #f.squares do
		f.squares[i]:Hide()
	end

	f.Note:SetShown(#list == 0)
	f.Note:SetText(entry[f.place] and L["Nothing here."] or EMPTY[f.place])
	local scrolls = total > rows
	f.Track:SetShown(scrolls)
	f.Thumb:SetShown(scrolls)
	if scrolls then
		local height = rows * step - space
		local thumb = max(16, height * rows / total)
		f.Track:SetHeight(height)
		f.Thumb:SetHeight(thumb)
		f.Thumb:ClearAllPoints()
		f.Thumb:SetPoint("TOPRIGHT", f, "TOPRIGHT", -4, -GRID_TOP - (height - thumb) * f.offset / (total - rows))
	end
	f.Room:SetText(RoomText(entry, f.place))
	f.Age:SetText(entry[f.place] and AgeText(entry, f.place, f.key == own) or "")
end

function Module:ToggleViewer()
	if not viewer then
		viewer = BuildViewer()
		self.Viewer = viewer
	end
	if viewer:IsShown() then
		viewer:Hide()
		return
	end
	viewer.key = viewer.key or K.GetCharKey()
	viewer:Show()
end
