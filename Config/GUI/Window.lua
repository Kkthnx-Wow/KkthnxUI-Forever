--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Config/GUI/Window.lua
	Purpose:
		The options window: a movable, resizable panel with a grouped page list on
		the left and a scrollable content area on the right. Pages are laid out from
		the schema, or by a custom builder in GUI.CustomPanels (Profiles, Move UI,
		What's New, About).

		The search box lists matching settings. Picking one opens its page, scrolls
		to it and lights it up. The window size and position are remembered.
-----------------------------------------------------------------------------]]

local K, L = KkthnxUI[1], KkthnxUI[3]

local tinsert = table.insert
local max, min = math.max, math.min
local format = string.format
local ipairs, pairs = ipairs, pairs
local C_Timer = C_Timer
local InCombatLockdown = InCombatLockdown

local ACCENT = K.Colors.accent
local PANEL = K.Colors.panel

local DEFAULT_WIDTH, DEFAULT_HEIGHT = 900, 640
local MIN_WIDTH, MIN_HEIGHT = 700, 440
local NAV_WIDTH = 170
-- Space between neighboring bordered buttons, the same 6 the unit frames and movers
-- use.
local GAP = 6
local NAV_BUTTON_HEIGHT = 30
-- Page labels end here, or further in while the new-settings dot or count at -8 is
-- showing.
local NAV_TEXT_RIGHT = -8
local NAV_TEXT_RIGHT_MARKED = -20
-- Search and Changed rows shown at most.
local MAX_RESULTS = 60
-- The panels keep EDGE to the window's sides and end FOOTER_ROOM above its bottom.
-- The footer row stands in the middle of that room, and the hint and the legend
-- center on it.
local EDGE, FOOTER_ROOM = 12, 44
local FOOTER_H = 26
local FOOTER_Y = (FOOTER_ROOM - FOOTER_H) / 2
local NEW_COLOR = K.Colors.highlight

-- Category name to one of the client's own icons. A category with no entry falls
-- back to the icon its Schema entry names, and draws none without one.
local CATEGORY_ICON = {
	WhatsNew = "INV_Misc_Note_05",
	About = "INV_Misc_Book_11",
	General = "INV_Misc_Gear_01",
	ActionBar = "INV_Misc_EngGizmos_30",
	Unitframe = "Achievement_Character_Human_Male",
	Minimap = "INV_Misc_Map_01",
	WorldMap = "INV_Misc_Map02",
	Auras = "Spell_Holy_PowerWordShield",
	Cooldown = "Spell_Nature_TimeStop",
	CombatText = "Ability_Warrior_Rampage",
	Chat = "INV_Letter_15",
	Nameplate = "Ability_Hunter_MarkedForDeath",
	Tooltip = "INV_Misc_Note_01",
	ExperienceBar = "Achievement_Level_10",
	GroupTools = "INV_Misc_GroupLooking",
	Loot = "INV_Box_01",
	MicroMenu = "INV_Misc_Book_09",
	Bags = "INV_Misc_Bag_08",
	CursorTrail = "Spell_Arcane_Arcane01",
	Questing = "INV_Misc_Book_08",
	QuestTracker = "INV_Misc_Note_02",
	Alerts = "INV_Misc_Bell_01",
	Automation = "Trade_Engineering",
	QoL = "INV_Misc_Gear_08",
	Skins = "Trade_Engraving",
	Movers = "Ability_Hunter_Pathfinding",
	Profiles = "INV_Misc_ScrollUnrolled01",
}

-- Pages not named here land in a final Other group, so a page added to the schema
-- is never lost from the list.
local TOP_PAGES = { "WhatsNew", "About", "General" }
local GROUPS = {
	{ title = L["Combat"], pages = { "Unitframe", "Nameplate", "ActionBar", "Auras", "Cooldown", "CombatText", "Alerts" } },
	{ title = L["Interface"], pages = { "Minimap", "WorldMap", "Chat", "Tooltip", "Bags", "Loot", "MicroMenu", "ExperienceBar", "Skins", "CursorTrail" } },
	{ title = L["Gameplay"], pages = { "Questing", "QuestTracker", "Automation", "GroupTools", "QoL" } },
	{ title = L["Setup"], pages = { "Movers", "Profiles" } },
}

local GUI = K.GUI
GUI.CustomPanels = GUI.CustomPanels or {}
-- Shared with What's New, which marks each row with its page's icon.
GUI.CATEGORY_ICON = CATEGORY_ICON

-- control -> { widget, card, category }, so search can find and light a setting.
GUI.controlWidgets = {}
-- category name -> NEW labels drawn on that page, hidden once the page is seen.
GUI.badges = {}

local window, reloadHint, reloadGlow

-- Blizzard's own NewFeatureLabel, or plain text if the template is missing.
local function CreateNewBadge(parent, animate)
	local ok, badge = pcall(CreateFrame, "Frame", nil, parent, animate and "NewFeatureLabelTemplate" or "NewFeatureLabelNoAnimateTemplate")
	if ok and badge then
		badge:SetFrameLevel(parent:GetFrameLevel() + 5)
		badge:Show()
		return badge
	end
	badge = CreateFrame("Frame", nil, parent)
	badge:SetSize(40, 20)
	local fs = badge:CreateFontString(nil, "OVERLAY")
	K.SetFont(fs, 11, "OUTLINE")
	fs:SetTextColor(NEW_COLOR[1], NEW_COLOR[2], NEW_COLOR[3])
	fs:SetPoint("CENTER")
	fs:SetText(L["NEW"])
	return badge
end

local function AddBadge(category, badge)
	GUI.badges[category.name] = GUI.badges[category.name] or {}
	tinsert(GUI.badges[category.name], badge)
end

function GUI.HideBadges(name)
	for key, list in pairs(GUI.badges) do
		if not name or key == name then
			for _, badge in ipairs(list) do
				badge:Hide()
			end
		end
	end
end

-- Panel layout

-- Every "header" starts a new section with its label as the title. Controls before
-- the first header form an untitled section.
local function SplitSections(controls)
	local sections, current = {}, nil
	for _, control in ipairs(controls) do
		if control.kind == "header" then
			current = { title = control.label, fullWidth = control.fullWidth, controls = {} }
			sections[#sections + 1] = current
		else
			if not current then
				current = { controls = {} }
				sections[#sections + 1] = current
			end
			current.controls[#current.controls + 1] = control
		end
	end
	-- A header with nothing under it would draw an empty card.
	local kept = {}
	for _, section in ipairs(sections) do
		if #section.controls > 0 then
			kept[#kept + 1] = section
		end
	end
	return kept
end

-- The widgets are made once here and placed by FitCard, which can run again at
-- another width.
local function BuildCard(host, section, category)
	local card = CreateFrame("Frame", nil, host)
	K.GradientBG(card, 0.16, 0.17, 0.19, 0.55, 0.10, 0.10, 0.12, 0.55)

	card.hasTitle = section.title ~= nil
	if section.title then
		local fs = card:CreateFontString(nil, "OVERLAY")
		K.SetFont(fs, 13, "OUTLINE")
		fs:SetTextColor(ACCENT[1], ACCENT[2], ACCENT[3])
		fs:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -10)
		fs:SetText(section.title)
		card.titleText = fs

		local rule = card:CreateTexture(nil, "ARTWORK")
		K.StyleLine(rule, ACCENT[1], ACCENT[2], ACCENT[3], 0.6)
		rule:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -29)
		rule:SetPoint("TOPRIGHT", card, "TOPRIGHT", -12, -29)
	end

	card.items = {}
	local sectionHasNew = false
	for _, control in ipairs(section.controls) do
		local builder = GUI.Builders[control.kind]
		if builder then
			local widget = builder(card, control)
			card.items[#card.items + 1] = { widget = widget, control = control }
			-- The width the label needs, kept before FitCard resizes the button, so
			-- every later fit can tell whether two of them share a row.
			if control.kind == "button" or control.kind == "extra" then
				card.items[#card.items].natural = widget:GetWidth()
			end

			if control.path or control.label then
				GUI.controlWidgets[control] = { widget = widget, card = card, category = category }
			end

			-- The changed and reload marks follow the label (GUI.PlaceRowMarks). A
			-- control with no label to follow keeps them in the gutter on its left.
			local anchor = widget.KKUI_LockAnchor

			-- Takes the place of the changed dot, which it implies.
			if control.reload and control.path then
				local mark = card:CreateTexture(nil, "OVERLAY")
				GUI.SetReloadIcon(mark)
				if not anchor then
					mark:SetPoint("CENTER", widget, "LEFT", -2 - GUI.MARK_SIZE / 2, 0)
				end
				mark:SetShown(GUI.pendingReload[control] == true)
				GUI.reloadMarks[control] = mark
				widget.KKUI_ReloadMark = mark
			end

			if control.path then
				local dot = card:CreateTexture(nil, "OVERLAY")
				GUI.SetChangedIcon(dot)
				if not anchor then
					dot:SetPoint("CENTER", widget, "LEFT", -2 - GUI.MARK_SIZE / 2, 0)
				end
				dot:SetShown(GUI.IsModified(control) and not GUI.pendingReload[control])
				GUI.modifiedDots[control] = dot
				widget.KKUI_ChangedMark = dot
			end
			if anchor then
				GUI.PlaceRowMarks(widget)
			end

			if GUI.IsNew(control) then
				sectionHasNew = true
				local badge = CreateNewBadge(card, true)
				if control.kind == "button" or control.kind == "extra" then
					-- On the button's top corner. Buttons share rows, so a tag
					-- beside one would land on its neighbor.
					badge:SetPoint("CENTER", widget, "TOPRIGHT", -16, 2)
				elseif widget.KKUI_LockAnchor then
					-- Right after the label, because a slider keeps its value box
					-- in the top right corner.
					widget.KKUI_NewBadge = badge
					GUI.PlaceNewBadge(widget)
				else
					badge:SetPoint("TOPRIGHT", widget, "TOPRIGHT", -24, 2)
				end
				AddBadge(category, badge)
			end
		end
	end

	-- A quiet NEW beside the card title, to find a new setting while scrolling.
	if sectionHasNew and card.titleText then
		local badge = CreateNewBadge(card, false)
		badge:SetPoint("LEFT", card.titleText, "RIGHT", 16, 0)
		AddBadge(category, badge)
	end
	return card
end

local BUTTON_GAP = GAP

-- Two to a row at half width when every label fits, otherwise one per row at full
-- width.
local function PlaceButtonRun(card, run, contentWidth, y, x)
	local half = math.floor((contentWidth - BUTTON_GAP) / 2)
	local paired = #run > 1
	for _, item in ipairs(run) do
		if item.natural > half then
			paired = false
			break
		end
	end
	local perRow = paired and 2 or 1
	local width = paired and half or contentWidth
	for i, item in ipairs(run) do
		local col = (i - 1) % perRow
		local widget = item.widget
		widget:SetWidth(width)
		widget:ClearAllPoints()
		widget:SetPoint("TOPLEFT", card, "TOPLEFT", x + 16 + col * (half + BUTTON_GAP), y)
		if col == perRow - 1 or i == #run then
			y = y - (widget.height or 30)
		end
	end
	return y
end

-- Stacks widgets down one column of a card. Returns the y under the last one.
local function StackItems(card, items, x, contentWidth, y)
	local run = {}
	for index, item in ipairs(items) do
		local widget, control = item.widget, item.control
		if item.natural then
			run[#run + 1] = item
			local nextItem = items[index + 1]
			if not (nextItem and nextItem.natural) then
				y = PlaceButtonRun(card, run, contentWidth, y, x)
				run = {}
			end
		else
			-- Sliders and dropdowns fill the column, so their edges line up.
			if widget.KKUI_SetWidth then
				widget.KKUI_SetWidth(contentWidth)
			end
			-- Descriptions wrap, so the stored height has to match the wrapped
			-- text.
			if control.kind == "description" and widget.SetWidth then
				widget:SetWidth(contentWidth)
				widget.height = (widget:GetStringHeight() or 12) + 8
			end
			widget:ClearAllPoints()
			widget:SetPoint("TOPLEFT", card, "TOPLEFT", x + (control.kind == "description" and 12 or 16), y)
			y = y - (widget.height or 28)
		end
	end
	return y
end

local SPLIT_GAP = 24

-- Returns the card's height. With split set, the rows flow down two columns inside
-- the card, so a page with a single section fills the width.
local function FitCard(card, width, split)
	card:SetWidth(width)
	local contentWidth = width - 30
	local top = card.hasTitle and -40 or -10
	local items = card.items
	if not split or #items < 4 then
		local height = -StackItems(card, items, 0, contentWidth, top) + 10
		card:SetHeight(height)
		return height
	end

	-- A run of buttons is one block, so a split never breaks it apart.
	local colWidth = math.floor((contentWidth - SPLIT_GAP) / 2)
	local blocks, heights, total = {}, {}, 0
	for index, item in ipairs(items) do
		local previous = items[index - 1]
		if item.natural and previous and previous.natural then
			local block = blocks[#blocks]
			block[#block + 1] = item
		else
			blocks[#blocks + 1] = { item }
		end
	end
	for i, block in ipairs(blocks) do
		heights[i] = -StackItems(card, block, 0, colWidth, 0)
		total = total + heights[i]
	end

	-- The left column takes blocks in order until the taller side is as short as it
	-- can be.
	local best, bestTall, sum = 1, math.huge, 0
	for i = 1, #blocks - 1 do
		sum = sum + heights[i]
		local tall = max(sum, total - sum)
		if tall < bestTall then
			best, bestTall = i, tall
		end
	end
	local left, right = {}, {}
	for i, block in ipairs(blocks) do
		local side = i <= best and left or right
		for _, item in ipairs(block) do
			side[#side + 1] = item
		end
	end
	local leftY = StackItems(card, left, 0, colWidth, top)
	local rightY = StackItems(card, right, colWidth + SPLIT_GAP, colWidth, top)
	local height = -min(leftY, rightY) + 10
	card:SetHeight(height)
	return height
end

-- The next card always goes into the shortest column. A header may set `fullWidth`
-- to span all columns, and a full width card splits its own rows.
local function PlaceCards(host, hostWidth)
	if hostWidth <= 1 then
		hostWidth = 520
	end
	-- A page that does not fix its column count uses as many as fit.
	local columns = host.KKUI_columns
	if host.KKUI_auto then
		columns = (hostWidth >= 1100 and 3) or (hostWidth >= 660 and 2) or 1
	end
	local gutter = 12
	local colWidth = math.floor((hostWidth - gutter * (columns - 1)) / columns)
	local topPad, cardGap = 6, 12
	local used = {}
	for i = 1, columns do
		used[i] = 0
	end

	-- A single card takes the full width and splits its own rows.
	local lone = columns > 1 and #host.KKUI_cards == 1

	for _, entry in ipairs(host.KKUI_cards) do
		local card = entry.card
		card:ClearAllPoints()
		if entry.fullWidth or columns == 1 or lone then
			local height = FitCard(card, hostWidth, columns > 1)
			local top = 0
			for i = 1, columns do
				top = max(top, used[i])
			end
			card:SetPoint("TOPLEFT", host, "TOPLEFT", 0, -(topPad + top))
			for i = 1, columns do
				used[i] = top + height + cardGap
			end
		else
			local col = 1
			for i = 2, columns do
				if used[i] < used[col] then
					col = i
				end
			end
			local height = FitCard(card, colWidth)
			card:SetPoint("TOPLEFT", host, "TOPLEFT", (col - 1) * (colWidth + gutter), -(topPad + used[col]))
			used[col] = used[col] + height + cardGap
		end
	end

	local total = 0
	for i = 1, columns do
		total = max(total, used[i])
	end
	host:SetHeight(total + topPad)
	host.KKUI_placedWidth = hostWidth
	return total + topPad
end

-- Also used by the flyouts, which pass no opts and get one column at their width.
-- opts.category names the page for NEW labels and search, "flyout" when none is
-- given.
function GUI.LayoutControls(host, controls, opts)
	opts = opts or {}
	local category = opts.category or { name = "flyout" }
	host.KKUI_columns = opts.columns or 1
	host.KKUI_auto = opts.columns == nil
	host.KKUI_cards = {}
	for _, section in ipairs(SplitSections(controls)) do
		host.KKUI_cards[#host.KKUI_cards + 1] = { card = BuildCard(host, section, category), fullWidth = section.fullWidth }
	end
	host.KKUI_Place = function(width)
		return PlaceCards(host, width)
	end
	return PlaceCards(host, host:GetWidth())
end

-- Page buttons and tabs

-- One look for the page list and the tabs inside a page. The open one sits pushed
-- in with its border lit in the accent. Hover lights the border only, so the button
-- under the mouse never reads as the open one.
local function SetupStateButton(btn)
	K.GradientBG(btn)
	K.CreateBorder(btn)
	btn.KKUI_HoverGlow = K.CreateHighlightBorder(btn, ACCENT[1], ACCENT[2], ACCENT[3], 0.45)
end

local function PaintStateButton(btn)
	local P = K.Colors
	local pressed = btn.KKUI_Pressed and btn.KKUI_Hover
	if btn.KKUI_Active or pressed then
		K.ApplyGradient(btn.KKUI_Background, "buttonPressed")
	else
		K.ApplyGradient(btn.KKUI_Background, "buttonRest")
	end
	if btn.KKUI_Active or btn.KKUI_Hover then
		K.SetBorderColor(btn.KKUI_Border, ACCENT[1], ACCENT[2], ACCENT[3], 1)
	else
		K.ResetBorderColor(btn.KKUI_Border)
	end
	local text = btn.KKUI_Active and P.info or P.offWhite
	btn.Text:SetTextColor(text[1], text[2], text[3])
	btn.KKUI_HoverGlow:SetShown(btn.KKUI_Hover == true)
end

-- Hover and press go through paint, because a HIGHLIGHT texture washes over the
-- open button's look.
local function HookStateButton(btn, paint)
	btn:HookScript("OnEnter", function(self)
		self.KKUI_Hover = true
		paint(self)
	end)
	btn:HookScript("OnLeave", function(self)
		self.KKUI_Hover = nil
		paint(self)
	end)
	btn:HookScript("OnMouseDown", function(self)
		self.KKUI_Pressed = true
		paint(self)
	end)
	btn:HookScript("OnMouseUp", function(self)
		self.KKUI_Pressed = nil
		paint(self)
	end)
	paint(btn)
end

-- The setup wizard's step list uses the same look.
GUI.SetupStateButton = SetupStateButton
GUI.PaintStateButton = PaintStateButton
GUI.HookStateButton = HookStateButton

-- Pages

local pages = {} -- category name -> { scroll, child, category, tabs }

local TAB_TOP, TAB_HEIGHT = -34, 22

-- Splits a long page into tabs. A header names its tab with `tab`, and headers
-- without one stay on the tab before them. Grouping by name lets a section join a
-- tab without moving it in the schema. Returns nil for a page with fewer than two
-- tabs.
local function SplitTabs(controls)
	local tabs, byLabel, lead, current = {}, {}, {}, nil
	for _, control in ipairs(controls) do
		if control.kind == "header" and control.tab then
			current = byLabel[control.tab]
			if not current then
				current = { label = control.tab, controls = {} }
				byLabel[control.tab] = current
				tabs[#tabs + 1] = current
			end
		end
		local list = current and current.controls or lead
		list[#list + 1] = control
	end
	if #tabs < 2 then
		return nil
	end
	-- Anything above the first named header belongs to the first tab.
	for i = #lead, 1, -1 do
		tinsert(tabs[1].controls, 1, lead[i])
	end
	return tabs
end

-- Flyout settings included, so search can open the tab.
local function MapTabs(tabOf, controls, index)
	for _, control in ipairs(controls or {}) do
		tabOf[control] = index
		MapTabs(tabOf, control.searchControls, index)
	end
end

local function HasNew(controls)
	for _, control in ipairs(controls or {}) do
		if GUI.IsNew(control) or HasNew(control.searchControls) then
			return true
		end
	end
	return false
end

local function RefreshTabDots(info)
	for index, tab in ipairs(info.tabs or {}) do
		tab.button.Dot:SetShown(index ~= info.tab and HasNew(tab.controls))
	end
end

local function SelectTab(info, index)
	local tab = info.tabs and info.tabs[index]
	if not tab then
		return
	end
	info.tab = index
	for i, other in ipairs(info.tabs) do
		other.host:SetShown(i == index)
		other.button.KKUI_Active = i == index
		PaintStateButton(other.button)
	end
	-- A tab built or last seen at another width reflows when it comes up.
	local width = info.child:GetWidth()
	if tab.host.KKUI_placedWidth ~= width then
		tab.host:SetWidth(width)
		tab.host.KKUI_Place(width)
	end
	info.child:SetHeight(tab.host:GetHeight())
	info.scroll:SetVerticalScroll(0)
	RefreshTabDots(info)
end

local function BuildTabs(parent, info, tabs)
	local bar = CreateFrame("Frame", nil, parent)
	bar:SetPoint("TOPLEFT", parent, "TOPLEFT", 8, TAB_TOP)
	bar:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -8, TAB_TOP)
	bar:SetHeight(TAB_HEIGHT)
	-- The bar lives on the content area, outside the scroll frame's clipping, and
	-- follows its page in and out of view.
	info.scroll:HookScript("OnShow", function()
		bar:Show()
	end)
	info.scroll:HookScript("OnHide", function()
		bar:Hide()
	end)
	bar:Hide()

	info.tabs = tabs
	info.tabOf = {}
	local width = info.child:GetWidth()
	local previous
	for index, tab in ipairs(tabs) do
		local btn = CreateFrame("Button", nil, bar)
		btn:SetHeight(TAB_HEIGHT)
		SetupStateButton(btn)
		local text = btn:CreateFontString(nil, "OVERLAY")
		K.SetFont(text, 12)
		text:SetPoint("CENTER")
		text:SetText(tab.label)
		btn.Text = text
		btn:SetWidth(math.ceil(text:GetStringWidth()) + 28)
		if previous then
			btn:SetPoint("LEFT", previous, "RIGHT", GAP, 0)
		else
			btn:SetPoint("LEFT", bar, "LEFT", 0, 0)
		end
		previous = btn

		local dot = btn:CreateTexture(nil, "OVERLAY")
		dot:SetSize(6, 6)
		dot:SetColorTexture(NEW_COLOR[1], NEW_COLOR[2], NEW_COLOR[3], 1)
		dot:SetPoint("TOPRIGHT", btn, "TOPRIGHT", -4, -4)
		dot:Hide()
		btn.Dot = dot

		HookStateButton(btn, PaintStateButton)
		btn:SetScript("OnClick", function()
			SelectTab(info, index)
		end)
		tab.button = btn

		local host = CreateFrame("Frame", nil, info.child)
		host:SetPoint("TOPLEFT", info.child, "TOPLEFT", 0, 0)
		host:SetWidth(width)
		GUI.LayoutControls(host, tab.controls, { columns = info.category.columns, category = info.category })
		host:Hide()
		tab.host = host
		MapTabs(info.tabOf, tab.controls, index)
	end

	-- FitPage reflows through this. Only the open tab is placed, the others catch
	-- up in SelectTab.
	info.child.KKUI_Place = function(newWidth)
		info.child.KKUI_placedWidth = newWidth
		local open = tabs[info.tab]
		open.host:SetWidth(newWidth)
		info.child:SetHeight(open.host.KKUI_Place(newWidth))
	end
	SelectTab(info, 1)
end

local function BuildPanel(parent, category)
	local scroll = CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
	local tabs = not category.custom and category.controls and SplitTabs(category.controls)
	-- Room at the top for the page title and its rule, and the tab bar under them.
	scroll:SetPoint("TOPLEFT", 4, tabs and (TAB_TOP - TAB_HEIGHT - 6) or -34)
	scroll:SetPoint("BOTTOMRIGHT", -26, 4)

	-- The template hides the bar when the page fits, but only with this flag set.
	-- Its OnLoad already ran without it, and a page that always fits never sends a
	-- range change, so start hidden and let the first real range show it.
	scroll.scrollBarHideable = true
	scroll.ScrollBar:Hide()
	K.SkinScrollBar(scroll.ScrollBar)

	local child = CreateFrame("Frame", nil, scroll)
	child:SetSize(1, 1)
	scroll:SetScrollChild(child)
	child:SetWidth(parent:GetWidth() - 34)

	local info = { scroll = scroll, child = child, category = category }
	if category.custom and GUI.CustomPanels[category.custom] then
		GUI.CustomPanels[category.custom](child)
	elseif tabs then
		BuildTabs(parent, info, tabs)
	else
		GUI.LayoutControls(child, category.controls, { columns = category.columns, category = category })
	end

	scroll:Hide()
	pages[category.name] = info
	return scroll
end

-- Pages that are not showing wait until they are opened, so dragging the corner
-- only reflows what is on screen.
local function FitPage(info)
	local width = info.scroll:GetParent():GetWidth() - 34
	if width < 100 or info.child.KKUI_placedWidth == width then
		return
	end
	info.child:SetWidth(width)
	if info.child.KKUI_Place then
		info.child.KKUI_Place(width)
	end
end

-- Jump to a setting

local function Flash(widget)
	local anchor = widget:GetParent()
	local glow = widget.KKUI_Flash
	if not glow then
		glow = anchor:CreateTexture(nil, "BACKGROUND", nil, 3)
		glow:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.4)
		glow:SetPoint("TOPLEFT", widget, "TOPLEFT", -6, 3)
		glow:SetPoint("BOTTOMRIGHT", widget, "BOTTOMRIGHT", 6, -3)
		local group = glow:CreateAnimationGroup()
		local out = group:CreateAnimation("Alpha")
		out:SetFromAlpha(1)
		out:SetToAlpha(0)
		out:SetDuration(1.6)
		out:SetStartDelay(0.6)
		group:SetScript("OnFinished", function()
			glow:Hide()
		end)
		glow.group = group
		widget.KKUI_Flash = glow
	end
	glow:Show()
	glow.group:Stop()
	glow.group:Play()
end

local function ScrollTo(info, widget)
	local top, widgetTop = info.child:GetTop(), widget:GetTop()
	if not top or not widgetTop then
		return
	end
	local range = info.scroll:GetVerticalScrollRange()
	info.scroll:SetVerticalScroll(min(max(top - widgetTop - 60, 0), range))
end

function GUI.JumpTo(entry)
	GUI.SelectPage(entry.category.name)
	local info = pages[entry.category.name]
	-- A setting on a tabbed page opens its tab first. A flyout setting opens the
	-- tab that holds the flyout's button.
	local tab = info and info.tabOf and info.tabOf[entry.extra or entry.control]
	if tab and tab ~= info.tab then
		SelectTab(info, tab)
	end
	if entry.extra then
		local holder = GUI.controlWidgets[entry.extra]
		if holder and holder.widget.Click then
			holder.widget:Click()
			if not (GUI.controlWidgets[entry.control] and GUI.controlWidgets[entry.control].widget:IsVisible()) then
				holder.widget:Click()
			end
		end
	end
	C_Timer.After(0.05, function()
		local holder = GUI.controlWidgets[entry.control]
		if holder and holder.widget:IsVisible() then
			if not entry.extra and info then
				ScrollTo(info, holder.widget)
			end
			Flash(holder.widget)
		end
	end)
end

-- Window

local function SaveWindow()
	local state = GUI.State()
	if not state or not window then
		return
	end
	local cx, cy = window:GetCenter()
	local ux, uy = UIParent:GetCenter()
	if not cx or not ux then
		return
	end
	state.window = { width = window:GetWidth(), height = window:GetHeight(), x = cx - ux, y = cy - uy }
end

local function RestoreWindow()
	local state = GUI.State()
	local saved = state and state.window
	local maxW, maxH = UIParent:GetWidth() * 0.95, UIParent:GetHeight() * 0.95
	local width = min(max(saved and saved.width or DEFAULT_WIDTH, MIN_WIDTH), maxW)
	local height = min(max(saved and saved.height or DEFAULT_HEIGHT, MIN_HEIGHT), maxH)
	window:SetSize(width, height)
	window:ClearAllPoints()
	window:SetPoint("CENTER", UIParent, "CENTER", saved and saved.x or 0, saved and saved.y or 0)
	K.SnapFrame(window)
end

-- Key to the marks

-- Opened from the info button in the window's top left corner. Each mark is drawn
-- by the same function that draws it on the rows.

local INFO_ATLAS = "glueannouncementpopup-icon-info"
local LEGEND_WIDTH = 340
-- The column the marks sit in, wide enough for the NEW word.
local LEGEND_MARKS = 34

local function BuildLegend(owner, anchor)
	local panel = CreateFrame("Frame", nil, owner)
	panel:SetFrameLevel(owner:GetFrameLevel() + 40)
	panel:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -6)
	panel:SetWidth(LEGEND_WIDTH)
	-- Takes the mouse so a click on the key never lands on the page under it.
	panel:EnableMouse(true)
	K.CreateGradientBackground(panel, 0.97)
	K.CreateBorder(panel)
	panel:Hide()

	local title = panel:CreateFontString(nil, "OVERLAY")
	K.SetFont(title, 13, "OUTLINE")
	title:SetTextColor(ACCENT[1], ACCENT[2], ACCENT[3])
	title:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, -10)
	title:SetText(L["Key"])

	local markX = 12 + LEGEND_MARKS / 2
	local textX = 12 + LEGEND_MARKS + 8
	local y = -34

	-- paint draws the mark centered on the text's first line.
	local function Row(paint, text)
		local fs = panel:CreateFontString(nil, "OVERLAY")
		K.SetFont(fs, 12)
		fs:SetTextColor(K.Colors.offWhite[1], K.Colors.offWhite[2], K.Colors.offWhite[3])
		fs:SetJustifyH("LEFT")
		fs:SetWidth(LEGEND_WIDTH - textX - 12)
		fs:SetPoint("TOPLEFT", panel, "TOPLEFT", textX, y)
		fs:SetText(text)
		if paint then
			paint(y - 7)
		end
		y = y - max(22, fs:GetStringHeight() + 10)
	end

	local function Icon(setter)
		return function(centerY)
			local tex = panel:CreateTexture(nil, "OVERLAY")
			setter(tex)
			tex:SetPoint("CENTER", panel, "TOPLEFT", markX, centerY)
		end
	end

	local function NewWord(centerY)
		local fs = panel:CreateFontString(nil, "OVERLAY")
		K.SetFont(fs, 11, "OUTLINE")
		fs:SetTextColor(NEW_COLOR[1], NEW_COLOR[2], NEW_COLOR[3])
		fs:SetPoint("CENTER", panel, "TOPLEFT", markX, centerY)
		fs:SetText(L["NEW"])
	end

	Row(Icon(GUI.SetChangedIcon), L["Changed from the default. Click the key at the bottom of the window to list every changed setting."])
	Row(Icon(GUI.SetReloadIcon), L["Changed and waiting on a reload. Reload UI at the bottom applies it."])
	Row(NewWord, L["New since your last update. It clears once you have opened its page."])
	Row(Icon(GUI.SetLockIcon), L["Cannot change right now because of another setting. Point at it to see which."])
	if GUI.SetCogIcon then
		Row(Icon(GUI.SetCogIcon), L["Opens a list you can add to and remove from."])
	end
	Row(nil, K.ColorText("accent", L["Right click"]) .. " " .. L["a setting to put it back to its default."])
	Row(nil, K.ColorText("accent", L["Shift + wheel"]) .. " " .. L["over a slider or dropdown changes it. The plain wheel scrolls the page."])

	panel:SetHeight(-y + 4)
	return panel
end

-- The title banner: a faint accent wash across the top, then the logo, the two-tone
-- name and a version tag, centered.
local BANNER_HEIGHT = 40
local BANNER_LOGO = 28
-- 64 px art, near the size it is drawn, because textures have no mipmaps.
local BANNER_LOGO_FILE = "Interface\\AddOns\\KkthnxUI\\Media\\KkthnxUI_Forever_Logo64"

local function BuildBanner(owner)
	local accent = K.Colors.accent
	local wash = CreateFrame("Frame", nil, owner)
	wash:SetPoint("TOPLEFT", 1, -1)
	wash:SetPoint("TOPRIGHT", -1, -1)
	wash:SetHeight(BANNER_HEIGHT)
	K.GradientBG(wash, 0, 0, 0, 0, accent[1] * 0.45, accent[2] * 0.45, accent[3] * 0.45, 0.55)

	local group = CreateFrame("Frame", nil, wash)
	group:SetPoint("CENTER", 0, -2)

	local logo = group:CreateTexture(nil, "ARTWORK")
	logo:SetSize(BANNER_LOGO, BANNER_LOGO)
	logo:SetPoint("LEFT")
	logo:SetTexture(BANNER_LOGO_FILE)

	local title = group:CreateFontString(nil, "OVERLAY")
	K.SetFont(title, 18, "OUTLINE")
	title:SetPoint("LEFT", logo, "RIGHT", 8, 0)
	title:SetText(K.BrandText())

	local tag = CreateFrame("Frame", nil, group)
	K.GradientBG(tag, 0.16, 0.17, 0.19, 0.9, 0.10, 0.10, 0.12, 0.9)
	K.CreateBorder(tag)
	local version = tag:CreateFontString(nil, "OVERLAY")
	K.SetFont(version, 11)
	version:SetPoint("CENTER")
	local silver = K.Colors.secondary
	version:SetTextColor(silver[1], silver[2], silver[3])
	version:SetText(K.Version)
	tag:SetSize(math.floor(version:GetStringWidth() + 16 + 0.5), 18)
	tag:SetPoint("LEFT", title, "RIGHT", 10, 0)

	group:SetSize(BANNER_LOGO + 8 + title:GetStringWidth() + 10 + tag:GetWidth(), BANNER_LOGO)
	wash.group = group
	return wash
end

local function BuildInfoButton(owner)
	local button = CreateFrame("Button", nil, owner)
	button:SetSize(21, 21)
	button:SetPoint("TOPLEFT", owner, "TOPLEFT", 10, -10)

	-- The game's own code does not use the info atlas here, so a client without it
	-- gets a question mark.
	local art
	if GUI.HasAtlas(INFO_ATLAS) then
		art = button:CreateTexture(nil, "ARTWORK")
		art:SetAllPoints()
		art:SetAtlas(INFO_ATLAS, false)
	else
		art = button:CreateFontString(nil, "OVERLAY")
		K.SetFont(art, 16, "OUTLINE")
		art:SetPoint("CENTER")
		art:SetTextColor(ACCENT[1], ACCENT[2], ACCENT[3])
		art:SetText("?")
	end
	art:SetAlpha(0.75)

	local legend = BuildLegend(owner, button)
	local function Light()
		art:SetAlpha((button:IsMouseOver() or legend:IsShown()) and 1 or 0.75)
	end

	button:SetScript("OnClick", function()
		legend:SetShown(not legend:IsShown())
		Light()
	end)
	button:SetScript("OnEnter", function(self)
		Light()
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
		GameTooltip:SetText(L["Key"], 1, 1, 1)
		GameTooltip:AddLine(L["What the marks beside each setting mean."], K.Colors.muted[1], K.Colors.muted[2], K.Colors.muted[3], true)
		GameTooltip:Show()
	end)
	button:SetScript("OnLeave", function()
		GameTooltip_Hide()
		Light()
	end)
	owner:HookScript("OnHide", function()
		legend:Hide()
		Light()
	end)
	return button
end

local function BuildWindow()
	window = CreateFrame("Frame", "KKUI_ConfigWindow", UIParent)
	window:SetFrameStrata("HIGH")
	window:EnableMouse(true)
	window:SetMovable(true)
	window:SetResizable(true)
	window:SetClampedToScreen(true)
	window:SetResizeBounds(MIN_WIDTH, MIN_HEIGHT, UIParent:GetWidth() * 0.95, UIParent:GetHeight() * 0.95)
	window:RegisterForDrag("LeftButton")
	window:SetScript("OnDragStart", window.StartMoving)
	window:SetScript("OnDragStop", function(self)
		K.StopDrag(self)
		SaveWindow()
	end)
	RestoreWindow()
	K.CreateGradientBackground(window)
	K.CreateBorder(window)
	tinsert(UISpecialFrames, "KKUI_ConfigWindow")
	GUI.window = window

	local banner = BuildBanner(window)

	local close = CreateFrame("Button", nil, window, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", -6, -6)
	K.SkinCloseButton(close)
	K.RegisterGamepadFrame(window, close)

	local infoButton = BuildInfoButton(window)
	if GUI.AddHolidayDecor then
		GUI.AddHolidayDecor(window, { banner.group, infoButton, close })
	end

	-- Scrollable, so it never runs into the footer.
	local nav = CreateFrame("Frame", nil, window)
	nav:SetPoint("TOPLEFT", 12, -46)
	nav:SetPoint("BOTTOMLEFT", EDGE, FOOTER_ROOM)
	nav:SetWidth(NAV_WIDTH)
	K.CreateBackground(nav, PANEL[1], PANEL[2], PANEL[3], 0.85)
	K.CreateBorder(nav)

	-- Matching settings take the place of the page list.
	local search = CreateFrame("EditBox", nil, nav, "InputBoxTemplate")
	search:SetHeight(20)
	search:SetPoint("TOPLEFT", nav, "TOPLEFT", 8, -6)
	search:SetPoint("TOPRIGHT", nav, "TOPRIGHT", -8, -6)
	search:SetAutoFocus(false)
	search:SetTextInsets(4, 4, 0, 0)
	K.SkinEditBox(search)

	local searchHint = search:CreateFontString(nil, "OVERLAY")
	K.SetFont(searchHint, 11)
	searchHint:SetTextColor(K.Colors.muted[1], K.Colors.muted[2], K.Colors.muted[3])
	searchHint:SetPoint("LEFT", search, "LEFT", 4, 0)
	searchHint:SetText(L["Search settings..."])

	local navScroll = CreateFrame("ScrollFrame", nil, nav)
	navScroll:SetPoint("TOPLEFT", 3, -32)
	navScroll:SetPoint("BOTTOMRIGHT", -3, 4)
	navScroll:EnableMouseWheel(true)
	navScroll:SetScript("OnMouseWheel", function(self, delta)
		local range = self:GetVerticalScrollRange()
		self:SetVerticalScroll(min(max(self:GetVerticalScroll() - delta * 34, 0), range))
	end)

	local navChild = CreateFrame("Frame", nil, navScroll)
	navChild:SetSize(NAV_WIDTH - 12, 1)
	navScroll:SetScrollChild(navChild)

	local content = CreateFrame("Frame", nil, window)
	content:SetPoint("TOPLEFT", nav, "TOPRIGHT", 12, 0)
	content:SetPoint("BOTTOMRIGHT", -EDGE, FOOTER_ROOM)
	K.CreateBackground(content, PANEL[1], PANEL[2], PANEL[3], 0.85)
	K.CreateBorder(content)
	if GUI.AddHolidaySnow then
		GUI.AddHolidaySnow(window, { nav, content }, { banner.group, infoButton, close })
	end

	local contentTitle = content:CreateFontString(nil, "OVERLAY")
	K.SetFont(contentTitle, 15, "OUTLINE")
	contentTitle:SetTextColor(ACCENT[1], ACCENT[2], ACCENT[3])
	contentTitle:SetPoint("TOPLEFT", content, "TOPLEFT", 12, -6)
	local titleRule = content:CreateTexture(nil, "ARTWORK")
	K.StyleLine(titleRule, ACCENT[1], ACCENT[2], ACCENT[3], 0.75)
	titleRule:SetPoint("TOPLEFT", content, "TOPLEFT", 12, -27)
	titleRule:SetPoint("TOPRIGHT", content, "TOPRIGHT", -12, -27)

	-- Resets the whole page.
	local resetSection = CreateFrame("Button", nil, content, "UIPanelButtonTemplate")
	resetSection:SetSize(112, 18)
	resetSection:SetPoint("TOPRIGHT", content, "TOPRIGHT", -12, -3)
	resetSection:SetText(L["Reset Page"])
	K.SkinButton(resetSection)
	local resetFont = resetSection:GetFontString()
	if resetFont then
		K.SetFont(resetFont, 11, "")
	end
	-- Longer in other languages
	resetSection:SetWidth(math.max(112, math.ceil(resetSection:GetTextWidth() or 0) + 12))

	local buttons = {}
	local currentName
	local currentCategory
	local undo

	-- One place draws a page button from its state, so hover, press and the open
	-- page never fight over the same textures. A press also nudges the label down a
	-- pixel.
	local function PlaceNavText(btn)
		local pressed = btn.KKUI_TextPressed
		local dx, dy = pressed and 1 or 0, pressed and -1 or 0
		btn.Text:SetPoint("LEFT", btn.KKUI_TextX + dx, dy)
		btn.Text:SetPoint("RIGHT", btn.KKUI_TextRight + dx, dy)
	end

	local function StyleNavButton(btn)
		PaintStateButton(btn)
		local pressed = btn.KKUI_Pressed and btn.KKUI_Hover
		if btn.KKUI_TextPressed ~= pressed then
			btn.KKUI_TextPressed = pressed
			PlaceNavText(btn)
		end
	end

	-- A count of new settings on What's New, a small dot on a page that holds some.
	function GUI.UpdateNav()
		for name, btn in pairs(buttons) do
			local category = GUI.categoryByName[name]
			local marked
			if name == "WhatsNew" then
				local total = GUI.CountNewTotal()
				marked = total > 0
				btn.Count:SetText(marked and total or "")
				btn.Count:SetShown(marked)
			else
				marked = GUI.CountNew(category) > 0 and name ~= currentName
				btn.Dot:SetShown(marked)
				-- A page whose main switch is off says so.
				local off = category.enable ~= nil and not GUI.GetValue(category.enable)
				btn.Count:SetText(off and not marked and L["Off"] or "")
				btn.Count:SetShown(off and not marked)
				marked = marked or off
				btn.Icon:SetDesaturated(off)
			end
			local right = marked and NAV_TEXT_RIGHT_MARKED or NAV_TEXT_RIGHT
			-- A word takes more room than the dot, and how much depends on the
			-- language.
			if marked and btn.Count:IsShown() then
				right = math.min(right, -(math.ceil(btn.Count:GetStringWidth() or 0) + 12))
			end
			if btn.KKUI_TextRight ~= right then
				btn.KKUI_TextRight = right
				PlaceNavText(btn)
			end
		end
		for _, info in pairs(pages) do
			RefreshTabDots(info)
		end
	end

	-- Leaving a page counts as having seen what was new on it.
	local function CommitSeen(name)
		local category = name and GUI.categoryByName[name]
		if category and category.controls and GUI.MarkPageSeen(category) then
			GUI.HideBadges(name)
			-- Flyout cards file NEW labels under "flyout" rather than the page. A
			-- flyout only opens from the page being left, so its labels go with
			-- that page's.
			GUI.HideBadges("flyout")
		end
	end

	-- Scrolls the page list far enough to show the open page's button, which can be
	-- out of view when a search result or a reload opened it.
	local function RevealPage()
		local btn = buttons[currentName]
		local top, listTop = btn and btn:IsShown() and btn:GetTop(), navChild:GetTop()
		if type(top) ~= "number" or type(listTop) ~= "number" then
			return
		end
		local view = navScroll:GetHeight()
		local offset = listTop - top
		local scroll = navScroll:GetVerticalScroll()
		local range = max(navChild:GetHeight() - view, 0)
		if offset < scroll then
			navScroll:SetVerticalScroll(max(offset - 8, 0))
		elseif offset + btn:GetHeight() > scroll + view then
			navScroll:SetVerticalScroll(min(offset + btn:GetHeight() + 8 - view, range))
		end
	end

	function GUI.SelectPage(name)
		if name ~= currentName then
			CommitSeen(currentName)
			-- A flyout belongs to the page it was opened from.
			if currentName and GUI.HideExtras then
				GUI.HideExtras()
			end
		end
		currentName = name
		-- Built the first time it is shown. Building every page at once can hit
		-- "script ran too long" on a slower machine.
		if not pages[name] and GUI.categoryByName[name] then
			BuildPanel(content, GUI.categoryByName[name])
			GUI.RefreshDependencies()
		end
		for key, info in pairs(pages) do
			local active = key == name
			info.scroll:SetShown(active)
			if active then
				FitPage(info)
				if info.child.KKUI_Refresh then
					info.child.KKUI_Refresh()
				end
			end
		end
		-- Every button, not only those with a built page, or unvisited buttons keep
		-- their creation color.
		for key, btn in pairs(buttons) do
			btn.KKUI_Active = key == name
			StyleNavButton(btn)
		end
		contentTitle:SetText(GUI.categoryTitles[name] or "")
		currentCategory = GUI.categoryByName[name]
		-- A custom page has no control list, so nothing to reset or undo.
		local hasSettings = currentCategory ~= nil and currentCategory.controls ~= nil
		resetSection:SetShown(hasSettings)
		undo:SetShown(hasSettings)
		GUI.UpdateNav()
		GUI.UpdatePageButtons()
		RevealPage()
		-- Kept, so a reload brings the player back to this page.
		local state = GUI.State()
		if state then
			state.page = name
		end
	end

	window:HookScript("OnShow", GUI.RefreshControls)
	window:HookScript("OnShow", RevealPage)
	window:HookScript("OnHide", function()
		-- A window closed under the cursor may never send OnLeave or OnMouseUp, so
		-- a button would reopen still lit or pressed.
		for _, btn in pairs(buttons) do
			if btn.KKUI_Hover or btn.KKUI_Pressed then
				btn.KKUI_Hover, btn.KKUI_Pressed = nil, nil
				StyleNavButton(btn)
			end
		end
		for _, info in pairs(pages) do
			for _, tab in ipairs(info.tabs or {}) do
				local btn = tab.button
				if btn.KKUI_Hover or btn.KKUI_Pressed then
					btn.KKUI_Hover, btn.KKUI_Pressed = nil, nil
					PaintStateButton(btn)
				end
			end
		end
		CommitSeen(currentName)
		GUI.UpdateNav()
		if GUI.HideExtras then
			GUI.HideExtras()
		end
	end)

	resetSection:SetScript("OnClick", function()
		if currentCategory then
			-- The page it was asked for, as the list stays clickable behind the
			-- question.
			local category = currentCategory
			K.Confirm(L["Put every setting on this page back to its default?"], function()
				local count = GUI.ResetCategory(category)
				if count > 0 then
					K.Print(L["Reset %d settings on this page."], count)
				end
			end)
		end
	end)

	-- Steps back through the changes made this session, one press each.
	undo = CreateFrame("Button", nil, content, "UIPanelButtonTemplate")
	undo:SetSize(84, 18)
	undo:SetPoint("RIGHT", resetSection, "LEFT", -6, 0)
	undo:SetText(L["Undo"])
	K.SkinButton(undo)
	local undoFont = undo:GetFontString()
	if undoFont then
		K.SetFont(undoFont, 11, "")
	end
	undo:SetMotionScriptsWhileDisabled(true)
	local function ShowUndoTip(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText(L["Undo"], 1, 1, 1)
		local label, count = GUI.NextUndo()
		local text = L["Nothing to undo yet."]
		if label then
			text = count > 1 and format(L["Puts back the %d settings the last reset changed."], count) or format(L["Puts back your last change: %s."], label)
		end
		GameTooltip:AddLine(text, K.Colors.muted[1], K.Colors.muted[2], K.Colors.muted[3], true)
		GameTooltip:Show()
	end
	undo:HookScript("OnEnter", ShowUndoTip)
	undo:HookScript("OnLeave", GameTooltip_Hide)
	-- A press outside an open color picker cancels it and puts the color back, so
	-- the same press must not undo the change before it too. Both land on one
	-- frame, in either order.
	local pressedAt
	undo:SetScript("OnMouseDown", function()
		pressedAt = GetTime()
	end)
	undo:SetScript("OnClick", function(self)
		local cancelled = pressedAt and pressedAt == GUI.cancelledAt
		pressedAt = nil
		if cancelled then
			ShowUndoTip(self)
			return
		end
		local control = GUI.Undo()
		if control then
			-- What went back can be on another page by now.
			for _, entry in ipairs(GUI.Index()) do
				if entry.control == control then
					GUI.JumpTo(entry)
					break
				end
			end
		end
		ShowUndoTip(self)
	end)

	local function UpdatePageButtons()
		undo:SetEnabled(GUI.NextUndo() ~= nil)
		resetSection:SetEnabled(currentCategory ~= nil and currentCategory.controls ~= nil and GUI.CountChanged(currentCategory) > 0)
	end
	GUI.UpdatePageButtons = UpdatePageButtons

	GUI.categoryTitles = {}
	GUI.categoryByName = {}

	-- The page itself is built by SelectPage.
	for _, category in ipairs(GUI.schema) do
		GUI.categoryTitles[category.name] = category.title
		GUI.categoryByName[category.name] = category
	end

	for _, category in ipairs(GUI.schema) do
		local btn = CreateFrame("Button", nil, navChild)
		btn:SetSize(NAV_WIDTH - 18, NAV_BUTTON_HEIGHT)
		SetupStateButton(btn)

		local iconName = CATEGORY_ICON[category.name]
		local hasIcon = iconName ~= nil or category.icon
		if hasIcon then
			local chip = K.CreateIconChip(btn, 24)
			chip:SetPoint("LEFT", 6, 0)
			local icon = chip.Icon
			if iconName and K.SetGUIIcon then
				K.SetGUIIcon(icon, iconName)
			else
				icon:SetTexture(category.icon)
				icon:SetTexCoord(0.1, 0.9, 0.1, 0.9)
			end
			btn.Icon = icon
		end

		local text = btn:CreateFontString(nil, "OVERLAY")
		K.SetFont(text, 12)
		btn.KKUI_TextX = hasIcon and 34 or 12
		-- A page may give the sidebar a shorter name than its title. A long one
		-- still wraps to a second line.
		btn.KKUI_TextRight = NAV_TEXT_RIGHT
		text:SetPoint("LEFT", btn.KKUI_TextX, 0)
		text:SetPoint("RIGHT", NAV_TEXT_RIGHT, 0)
		text:SetJustifyH("LEFT")
		text:SetWordWrap(true)
		text:SetMaxLines(2)
		text:SetText(category.navTitle or category.title)
		btn.Text = text

		-- New settings: a dot, or a count on What's New.
		local dot = btn:CreateTexture(nil, "OVERLAY")
		dot:SetSize(8, 8)
		dot:SetColorTexture(NEW_COLOR[1], NEW_COLOR[2], NEW_COLOR[3], 1)
		dot:SetPoint("RIGHT", btn, "RIGHT", -8, 0)
		dot:Hide()
		btn.Dot = dot

		local count = btn:CreateFontString(nil, "OVERLAY")
		K.SetFont(count, 11, "OUTLINE")
		count:SetTextColor(NEW_COLOR[1], NEW_COLOR[2], NEW_COLOR[3])
		count:SetPoint("RIGHT", btn, "RIGHT", -8, 0)
		count:Hide()
		if category.name ~= "WhatsNew" then
			count:SetTextColor(K.Colors.muted[1], K.Colors.muted[2], K.Colors.muted[3])
		end
		btn.Count = count

		HookStateButton(btn, StyleNavButton)

		btn:SetScript("OnClick", function()
			GUI.SelectPage(category.name)
		end)
		buttons[category.name] = btn
	end

	-- Top pages without a heading, then each named group, then anything left over
	-- under Other.
	local listed = {}
	local layout = {}
	for _, name in ipairs(TOP_PAGES) do
		if buttons[name] then
			listed[name] = true
			layout[#layout + 1] = { button = buttons[name] }
		end
	end
	local function AddGroup(title, names)
		local group = {}
		for _, name in ipairs(names) do
			if buttons[name] and not listed[name] then
				listed[name] = true
				group[#group + 1] = { button = buttons[name] }
			end
		end
		if #group == 0 then
			return
		end
		local heading = navChild:CreateFontString(nil, "OVERLAY")
		K.SetFont(heading, 11, "OUTLINE")
		heading:SetTextColor(K.Colors.muted[1], K.Colors.muted[2], K.Colors.muted[3])
		heading:SetText(K.Upper(title))
		layout[#layout + 1] = { heading = heading }
		for _, item in ipairs(group) do
			layout[#layout + 1] = item
		end
	end
	for _, group in ipairs(GROUPS) do
		AddGroup(group.title, group.pages)
	end
	local rest = {}
	for _, category in ipairs(GUI.schema) do
		if not listed[category.name] then
			rest[#rest + 1] = category.name
		end
	end
	AddGroup(L["Other"], rest)

	-- Where a setting lives: the page, the flyout it opens from, then the section
	-- when it adds something.
	local function WhereText(entry, separator, specificFirst)
		local parts = { entry.category.title }
		if entry.extra and entry.extra.label then
			parts[#parts + 1] = entry.extra.label
		end
		if entry.section and entry.section ~= entry.category.title and entry.section ~= (entry.extra and entry.extra.label) then
			parts[#parts + 1] = entry.section
		end
		if specificFirst then
			-- Reversed, so a narrow row cuts the page name and keeps the part that
			-- tells two settings called "Width" apart.
			for i = 1, math.floor(#parts / 2) do
				parts[i], parts[#parts - i + 1] = parts[#parts - i + 1], parts[i]
			end
		end
		return table.concat(parts, separator)
	end

	-- On and Off in the state colors, any other value as the tooltip words it. A
	-- long choice is cut, so the setting's name keeps most of the row.
	local VALUE_WIDTH = 60
	local function ShowValue(text, control)
		local value = control.path and GUI.GetValue(control.path)
		local shown
		if type(value) == "boolean" or control.kind == "slider" or control.kind == "dropdown" then
			shown = GUI.DescribeValue(control, value)
		end
		local color = value == true and K.Colors.info or K.Colors.muted
		text:SetTextColor(color[1], color[2], color[3])
		text:SetWidth(0)
		text:SetText(shown or "")
		if text:GetStringWidth() > VALUE_WIDTH then
			text:SetWidth(VALUE_WIDTH)
		end
	end

	local resultRows = {}
	local function ResultRow(i)
		local row = resultRows[i]
		if row then
			return row
		end
		row = CreateFrame("Button", nil, navChild)
		row:SetSize(NAV_WIDTH - 18, 38)
		K.CreateBackground(row, K.Colors.raised[1], K.Colors.raised[2], K.Colors.raised[3], 0.5)
		row.name = row:CreateFontString(nil, "OVERLAY")
		K.SetFont(row.name, 12)
		row.name:SetPoint("TOPLEFT", 8, -5)
		row.name:SetJustifyH("LEFT")
		row.name:SetWordWrap(false)
		-- The current value, so a search answers "is it on" without opening the
		-- page.
		row.value = row:CreateFontString(nil, "OVERLAY")
		K.SetFont(row.value, 11)
		row.value:SetPoint("TOPRIGHT", -6, -6)
		row.value:SetJustifyH("RIGHT")
		row.value:SetWordWrap(false)
		row.name:SetPoint("RIGHT", row.value, "LEFT", -4, 0)
		row.where = row:CreateFontString(nil, "OVERLAY")
		K.SetFont(row.where, 11)
		row.where:SetTextColor(K.Colors.muted[1], K.Colors.muted[2], K.Colors.muted[3])
		row.where:SetPoint("BOTTOMLEFT", 8, 5)
		row.where:SetPoint("RIGHT", row, "RIGHT", -6, 0)
		row.where:SetJustifyH("LEFT")
		row.where:SetWordWrap(false)
		local hl = row:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints()
		hl:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.2)
		row:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(self.entry.label, 1, 1, 1)
			GameTooltip:AddLine(self.fullWhere or "", K.Colors.muted[1], K.Colors.muted[2], K.Colors.muted[3])
			GameTooltip:Show()
		end)
		row:SetScript("OnLeave", GameTooltip_Hide)
		row:SetScript("OnClick", function(self)
			local entry = self.entry
			search:SetText("")
			search:ClearFocus()
			-- Clearing an already empty box fires no change, which is the case
			-- while the Changed list shows, so put the page list back by hand.
			GUI.RelayoutNav("")
			GUI.JumpTo(entry)
		end)
		resultRows[i] = row
		return row
	end

	local noResults = navChild:CreateFontString(nil, "OVERLAY")
	K.SetFont(noResults, 11)
	noResults:SetTextColor(K.Colors.muted[1], K.Colors.muted[2], K.Colors.muted[3])
	noResults:SetPoint("TOP", navChild, "TOP", 0, -14)
	noResults:SetWidth(NAV_WIDTH - 24)
	noResults:SetText(L["No settings found."])
	noResults:Hide()

	-- The Changed list replaces the page list, so it gets its own way back. Escape
	-- in the empty search box does the same.
	local backRow = CreateFrame("Button", nil, navChild)
	backRow:SetSize(NAV_WIDTH - 18, 24)
	K.CreateBackground(backRow, K.Colors.raised[1], K.Colors.raised[2], K.Colors.raised[3], 0.5)
	backRow.text = backRow:CreateFontString(nil, "OVERLAY")
	K.SetFont(backRow.text, 12)
	backRow.text:SetPoint("LEFT", 8, 0)
	backRow.text:SetTextColor(K.Colors.info[1], K.Colors.info[2], K.Colors.info[3])
	backRow.text:SetText(L["Back to pages"])
	local backHighlight = backRow:CreateTexture(nil, "HIGHLIGHT")
	backHighlight:SetAllPoints()
	backHighlight:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.2)
	backRow:SetScript("OnClick", function()
		GUI.RelayoutNav("")
	end)
	backRow:Hide()

	-- The page list, or the search results when there is a query.
	local function Relayout(query, forced)
		query = query and query:match("^%s*(.-)%s*$") or ""
		local y = -8
		local searching = query ~= "" or forced ~= nil
		for _, item in ipairs(layout) do
			local frame = item.button or item.heading
			if searching then
				frame:Hide()
			else
				frame:ClearAllPoints()
				if item.heading then
					frame:SetPoint("TOPLEFT", navChild, "TOPLEFT", 10, y - 6)
					y = y - 22
				else
					frame:SetPoint("TOP", navChild, "TOP", 0, y)
					y = y - NAV_BUTTON_HEIGHT - GAP
				end
				frame:Show()
			end
		end

		for _, row in ipairs(resultRows) do
			row:Hide()
		end
		noResults:Hide()
		backRow:Hide()
		if searching then
			local results = forced or GUI.Search(query, MAX_RESULTS + 1)
			local top = 0
			if forced then
				backRow:ClearAllPoints()
				backRow:SetPoint("TOP", navChild, "TOP", 0, -8)
				backRow:Show()
				top = 30
			end
			noResults:ClearAllPoints()
			noResults:SetPoint("TOP", navChild, "TOP", 0, -14 - top)
			noResults:SetText(forced and L["Nothing has been changed."] or L["No settings found."])
			noResults:SetShown(#results == 0)
			for i, entry in ipairs(results) do
				if i > MAX_RESULTS then
					break
				end
				local row = ResultRow(i)
				row.entry = entry
				row.name:SetText(entry.label)
				ShowValue(row.value, entry.control)
				row.where:SetText(WhereText(entry, " < ", true))
				row.fullWhere = WhereText(entry, " > ")
				row:ClearAllPoints()
				row:SetPoint("TOP", navChild, "TOP", 0, -8 - top - (i - 1) * 44)
				row:Show()
			end
			y = -8 - top - min(#results, MAX_RESULTS) * 44
			-- Say so when the list is cut.
			if #results > MAX_RESULTS then
				noResults:ClearAllPoints()
				noResults:SetPoint("TOP", navChild, "TOP", 0, y - 6)
				noResults:SetText(forced and format(L["Showing %d of %d."], MAX_RESULTS, #results) or format(L["Showing the first %d. Type more to narrow it."], MAX_RESULTS))
				noResults:Show()
				y = y - 30
			end
		end
		navChild:SetHeight(-y + 10)
		navScroll:SetVerticalScroll(0)
		RevealPage()
	end
	Relayout("")
	GUI.RelayoutNav = Relayout

	function GUI.RefreshResults()
		for _, row in ipairs(resultRows) do
			if row:IsShown() and row.entry then
				ShowValue(row.value, row.entry.control)
			end
		end
	end

	search:SetScript("OnTextChanged", function(self)
		local text = self:GetText()
		searchHint:SetShown(text == "")
		Relayout(text)
	end)
	search:SetScript("OnEnterPressed", function(self)
		local first = resultRows[1]
		if first and first:IsShown() and first.entry then
			first:Click()
		else
			self:ClearFocus()
		end
	end)
	search:SetScript("OnEscapePressed", function(self)
		self:SetText("")
		self:ClearFocus()
		-- An empty box fires no text change, which is the case while the
		-- Changed list shows, so put the page list back by hand.
		Relayout("")
	end)

	local reload = CreateFrame("Button", nil, window, "UIPanelButtonTemplate")
	reload:SetSize(140, FOOTER_H)
	reload:SetPoint("BOTTOMRIGHT", -EDGE, FOOTER_Y)
	reload:SetText(L["Reload UI"])
	reload:SetWidth(max(140, math.ceil(reload:GetTextWidth() or 0) + 16))
	K.SkinButton(reload, true)
	reload:SetScript("OnClick", function()
		-- Come back to this page after the reload, see ReopenAfterReload.
		local state = GUI.State()
		if state then
			state.reopen = true
		end
		ReloadUI()
	end)

	reloadGlow = reload:CreateTexture(nil, "BACKGROUND")
	reloadGlow:SetColorTexture(K.Colors.warning[1], K.Colors.warning[2], K.Colors.warning[3], 0.35)
	reloadGlow:SetPoint("TOPLEFT", -3, 3)
	reloadGlow:SetPoint("BOTTOMRIGHT", 3, -3)
	reloadGlow:Hide()
	local pulse = reloadGlow:CreateAnimationGroup()
	pulse:SetLooping("BOUNCE")
	local fade = pulse:CreateAnimation("Alpha")
	fade:SetFromAlpha(1)
	fade:SetToAlpha(0.25)
	fade:SetDuration(0.8)
	reloadGlow.pulse = pulse

	reloadHint = window:CreateFontString(nil, "OVERLAY")
	K.SetFont(reloadHint, 11)
	-- Centered on the button's middle. Pinned by its bottom edge it rides high,
	-- because the inline reload icon makes the line taller than the text.
	reloadHint:SetPoint("LEFT", window, "BOTTOMLEFT", EDGE, FOOTER_ROOM / 2)
	reloadHint:SetText(format(L["Changes marked %s take effect after /reload."], GUI.ReloadIconMarkup()))
	reloadHint.KKUI_RestColor = { reloadHint:GetTextColor() }

	-- Key to the mark beside a changed setting, drawn the same way as on the rows.
	local legendDot = window:CreateTexture(nil, "OVERLAY")
	GUI.SetChangedIcon(legendDot)
	legendDot:SetPoint("RIGHT", reload, "LEFT", -150, 0)
	local legend = window:CreateFontString(nil, "OVERLAY")
	K.SetFont(legend, 11)
	legend:SetTextColor(K.Colors.muted[1], K.Colors.muted[2], K.Colors.muted[3])
	legend:SetPoint("RIGHT", reload, "LEFT", -14, 0)
	legend:SetJustifyH("RIGHT")
	legendDot:ClearAllPoints()
	legendDot:SetPoint("RIGHT", legend, "LEFT", -5, 0)
	legend:SetText(L["Changed from the default"])
	-- Cut short rather than run into the key in a narrow window.
	reloadHint:SetPoint("RIGHT", legendDot, "LEFT", -8, 0)
	reloadHint:SetJustifyH("LEFT")
	reloadHint:SetWordWrap(false)

	-- Lists every setting that differs from its default in the page list.
	local legendButton = CreateFrame("Button", nil, window)
	legendButton:SetPoint("TOPLEFT", legendDot, "TOPLEFT", -4, 4)
	legendButton:SetPoint("BOTTOMRIGHT", legend, "BOTTOMRIGHT", 4, -4)
	local legendHover = legendButton:CreateTexture(nil, "HIGHLIGHT")
	legendHover:SetAllPoints()
	legendHover:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.2)
	legendButton:SetScript("OnClick", function()
		search:SetText("")
		search:ClearFocus()
		Relayout("", GUI.ChangedEntries())
	end)
	legendButton:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText(L["Changed settings"], 1, 1, 1)
		GameTooltip:AddLine(L["Click to list every setting that is not at its default."], K.Colors.muted[1], K.Colors.muted[2], K.Colors.muted[3], true)
		GameTooltip:Show()
	end)
	legendButton:SetScript("OnLeave", GameTooltip_Hide)

	local function UpdateLegend()
		local count = #GUI.ChangedEntries()
		legend:SetText(count > 0 and format(L["Changed from the default (%d)"], count) or L["Changed from the default"])
	end
	UpdateLegend()
	local function UpdateFooter()
		GUI.RefreshResults()
		UpdateLegend()
		GUI.UpdatePageButtons()
		GUI.UpdateNav()
	end
	-- The count walks every setting in the index, and a slider drag refreshes on
	-- each step, so it runs once on the next frame for the whole burst.
	local baseRefresh = GUI.RefreshModified
	GUI.RefreshModified = function()
		baseRefresh()
		K.Coalesce("GUI.Legend", 0, UpdateFooter)
	end

	-- The resize grip is the sheet's chevron, turned to point into the corner.
	local grip = CreateFrame("Button", nil, window)
	grip:SetSize(16, 16)
	-- The art has about 5 clear pixels around it, so this tucks the mark 3 off both
	-- edges. The clickable part ends where the reload button starts.
	grip:SetPoint("BOTTOMRIGHT", 2, -2)
	grip:SetHitRectInsets(2, 0, 0, 0)
	local gripArt = grip:CreateTexture(nil, "OVERLAY")
	gripArt:SetAllPoints()
	K.Icon(gripArt, "chevron-right")
	gripArt:SetRotation(-math.pi / 4)
	local function TintGrip(color)
		gripArt:SetVertexColor(color[1], color[2], color[3])
	end
	TintGrip(K.Colors.muted)
	grip:SetScript("OnEnter", function()
		TintGrip(ACCENT)
	end)
	grip:SetScript("OnLeave", function()
		TintGrip(K.Colors.muted)
	end)
	local reflowPending = false
	local function Reflow()
		reflowPending = false
		local info = pages[currentName]
		if info then
			FitPage(info)
		end
	end
	grip:SetScript("OnMouseDown", function()
		TintGrip(K.Colors.text)
		window:StartSizing("BOTTOMRIGHT")
	end)
	grip:SetScript("OnMouseUp", function(self)
		TintGrip(self:IsMouseOver() and ACCENT or K.Colors.muted)
		K.StopDrag(window)
		SaveWindow()
		Reflow()
	end)
	-- Reflows a moment after the size settles, so a drag stays smooth.
	window:SetScript("OnSizeChanged", function()
		if not reflowPending then
			reflowPending = true
			C_Timer.After(0.1, Reflow)
		end
	end)

	local state = GUI.State()
	local last = state and state.page
	GUI.SelectPage(last and GUI.categoryByName[last] and last or GUI.schema[1].name)
	GUI.SetSearch = function(text)
		search:SetText(text)
		search:SetCursorPosition(#text)
	end
	GUI.RefreshDependencies()
	window:Hide()
	return window
end

function GUI.MarkReload()
	-- Every change was set back.
	if GUI.pendingCount <= 0 then
		if reloadHint then
			local c = reloadHint.KKUI_RestColor
			if c then
				reloadHint:SetTextColor(c[1], c[2], c[3])
			end
			reloadHint:SetText(format(L["Changes marked %s take effect after /reload."], GUI.ReloadIconMarkup()))
		end
		if reloadGlow and reloadGlow:IsShown() then
			reloadGlow.pulse:Stop()
			reloadGlow:Hide()
		end
		return
	end
	if reloadHint then
		reloadHint:SetTextColor(K.Colors.warning[1], K.Colors.warning[2], K.Colors.warning[3])
		local count = GUI.pendingCount
		reloadHint:SetText(count == 1 and L["1 change needs a reload to apply."] or format(L["%d changes need a reload to apply."], count))
	end
	if reloadGlow and not reloadGlow:IsShown() then
		reloadGlow:Show()
		reloadGlow.pulse:Play()
	end
end

function K.ToggleConfigGUI()
	-- Every way in (game menu, slash command, chat button) comes through here.
	-- Closing is always allowed.
	if not (window and window:IsShown()) and InCombatLockdown() then
		K.Print(L["The options cannot open during combat."])
		return
	end
	if not window then
		BuildWindow()
	end
	window:SetShown(not window:IsShown())
end

-- Opens the window on what was typed after /kk: a page by its name, anything else
-- as a search. Returns false when nothing matches.
function GUI.OpenTo(text)
	if InCombatLockdown() then
		K.Print(L["The options cannot open during combat."])
		return true
	end
	text = K.Lower(text):match("^%s*(.-)%s*$")
	local page
	for _, category in ipairs(GUI.schema) do
		local title, short = K.Lower(category.title), category.navTitle and K.Lower(category.navTitle)
		if text == title or text == short or text == category.name:lower() then
			page = category.name
			break
		end
	end
	if not page and #GUI.Search(text, 1) == 0 then
		return false
	end
	if not window then
		BuildWindow()
	end
	window:Show()
	GUI.SetSearch(page and "" or text)
	-- An already empty box fires no change, so the Changed list would stay up.
	GUI.RelayoutNav(page and "" or text)
	if page then
		GUI.SelectPage(page)
	end
	return true
end

-- The Reload UI button asks for the window back once the new session is up.
local reopenFrame = CreateFrame("Frame")
reopenFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
reopenFrame:SetScript("OnEvent", function(self, _, isLogin, isReload)
	self:UnregisterAllEvents()
	local state = GUI.State()
	if not (state and state.reopen) then
		return
	end
	state.reopen = nil
	if isReload and not isLogin then
		C_Timer.After(1, function()
			if not InCombatLockdown() and not (window and window:IsShown()) then
				K.ToggleConfigGUI()
			end
		end)
	end
end)

-- For controls that hand the screen over to something else, like unlocking the
-- movers.
function GUI.Hide()
	if window then
		if GUI.HideExtras then
			GUI.HideExtras()
		end
		window:Hide()
	end
end
