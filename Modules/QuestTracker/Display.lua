--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/QuestTracker/Display.lua
	Purpose:
		Draws the quest records: a header, zone headings, and a row per quest in a
		list that scrolls.

		Nothing secure hangs from these frames, so they can change in combat. The
		item buttons beside the rows (Items.lua) cannot move in a fight, so while any
		are up the list is held: texts and counts go on, but every row keeps its place
		and height until the fight ends.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("QuestTracker")

local _G = _G
local abs = math.abs
local ceil = math.ceil
local floor = math.floor
local max, min = math.max, math.min
local pi = math.pi
local format = string.format
local gsub = string.gsub
local ipairs, pairs = ipairs, pairs
local tremove = table.remove
local wipe = wipe

local CreateFrame = CreateFrame
local GameTooltip = GameTooltip
local GetRealZoneText = GetRealZoneText
local GetTime = GetTime
local InCombatLockdown = InCombatLockdown
local UIParent = UIParent

local P = K.Colors
local WHITE = { 1, 1, 1 }

local CHEVRON = K.MediaFolder .. "Textures\\DropdownArrow.tga"
local CHEVRON_SIZE = 14

local DONE_MARK = "|A:common-icon-checkmark:12:12|a"

-- The gap between neighbors everywhere in the UI. The lines of one quest stand at
-- half of it.
local GAP = 6
local PAD = GAP -- from the edge to the text, and between a text and its count
local INDENT = GAP * 2 -- objectives stand this far in from the title
local LINE_GAP = GAP / 2
local ROW_GAP = GAP
local ZONE_GAP = GAP / 2 -- a heading has as much again around its text
local ZONE_BREAK = GAP -- above every zone but the first, on top of ROW_GAP
local MARK_WIDTH = 2
local ICON_EXTRA = 2 -- a quest icon is this much larger than the text
local THUMB_WIDTH = K.LINE_SIZE
local THUMB_REACH = GAP + THUMB_WIDTH -- the scroll bar stands outside the list
local MIN_LIST = 100 -- what is left for quests, however tall a scenario above them gets
local URGENT = 60 -- seconds left at which a countdown turns red

local TOP = 280 -- how far below the top of the screen the list starts by default
local BOTTOM_ROOM = 40 -- the micro menu and the bars at the bottom edge

-- The item button's edge, and the space it takes from the text.
Module.ITEM_SIZE = 28
local GUTTER = Module.ITEM_SIZE + PAD
local OUTSIDE = Module.ITEM_SIZE + GAP -- how far left of the list a button starts
local PANEL = GAP * 2 -- from the text to the edge of the background
local PANEL_TOP = GAP * 1.5 -- above the header, whose text has 3 more inside it

local frame, header, scroll, content, thumb, track, panel
local ruler -- measures texts, never shown
local widths = {} -- shape of a text -> the room it takes
local rows = {} -- questID -> row
local freeRows = {}
local zoneRows = {}
local drawn = {}
local itemRows = {}
local usedZones = 0
local offset, contentHeight = 0, 0
local fullHeight = 0 -- the most the list may show
local viewHeight = 0 -- what it shows, cut to whole quests
local headerHeight = 0 -- from the top of the tracker to the list
local measured = 0 -- what those took when it was drawn
local measuredEnd -- where the first of them below the quests started, if any did
local revision = 0 -- raised when a setting changes how rows measure
local withItems = false -- a quest on show has an item button
local outside = OUTSIDE -- the same, past the background when that is on
local gutter = 0 -- the room kept for the buttons when they stand inside
local ends = {} -- where a quest or a folded zone ends, the places the view can end
local stops = {} -- where a zone or a quest starts, the places a scroll can rest

-- The settings the list is drawn with. A copy, because a slider moved in a fight
-- must not reach rows that cannot change size until it ends.
local layout = {}

-- Folding

-- Per character, because the zones are those of its own quests.
local function Folds()
	local store = KkthnxUIDB.questTracker
	if type(store) ~= "table" then
		store = {}
		KkthnxUIDB.questTracker = store
	end
	local key = K.GetCharKey()
	local mine = store[key]
	if type(mine) ~= "table" then
		mine = {}
		store[key] = mine
	end
	if type(mine.zones) ~= "table" then
		mine.zones = {}
	end
	return mine
end

-- The whole list, folded by the header or, in an instance, by the options. The
-- options' fold is not saved, and a click on the header beats it until you leave.
local autoFold, openedHere = false, false

function Module:SetAutoFold(on)
	if on ~= autoFold then
		autoFold, openedHere = on, false
	end
end

local function AllFolded()
	if autoFold then
		return not openedHere
	end
	return Folds().all and true or false
end

local function SetAllFolded(folded)
	if autoFold then
		openedHere = not folded
	else
		Folds().all = folded or nil
	end
end

-- Folding moves rows, so it waits while the list is held.
local function Blocked()
	if Module:IsHeld() then
		K.MenuBlocked()
		return true
	end
	return false
end

local function ToggleAll()
	if Blocked() then
		return
	end
	SetAllFolded(not AllFolded())
	Module:Refresh()
end

local function OnHeaderClick(self, mouseButton)
	if mouseButton == "RightButton" then
		Module:OpenHeaderMenu(self)
	else
		ToggleAll()
	end
end

-- For the header's menu. Opening every zone opens the list too.
function Module:FoldZones(folded)
	if Blocked() then
		return
	end
	local folds = Folds()
	wipe(folds.zones)
	if folded then
		for _, group in ipairs(self:Groups()) do
			if group.zone then
				folds.zones[group.zone] = true
			end
		end
	else
		SetAllFolded(false)
	end
	self:Refresh()
end

-- Entering a zone opens it and folds the rest, once for each change, so what the
-- player opens afterwards stays open, after a reload as well.
local function FoldOthers(groups, folds)
	if not (layout.FoldOthers and layout.GroupByZone) then
		folds.here = nil
		return
	end
	local here = GetRealZoneText()
	if not here or here == "" or here == folds.here then
		return
	end
	folds.here = here
	-- The zone may have no tracked quest yet, and the next one taken belongs in sight.
	for zone in pairs(folds.zones) do
		if Module.IsCurrentZone(zone) then
			folds.zones[zone] = nil
		end
	end
	for _, group in ipairs(groups) do
		-- Grouping can be switched in a fight, before the layout follows.
		if group.zone then
			folds.zones[group.zone] = not group.current or nil
		end
	end
end

local function ToggleZone(self)
	if Blocked() then
		return
	end
	local zones = Folds().zones
	zones[self.zone] = not zones[self.zone] or nil
	Module:Refresh()
end

-- Texts and colors

local function SetText(fontString, text)
	if fontString.current == text then
		return false
	end
	fontString.current = text
	fontString:SetText(text or "")
	return true
end

local function SetColor(fontString, color)
	if fontString.color ~= color then
		fontString.color = color
		fontString:SetTextColor(color.r or color[1], color.g or color[2], color.b or color[3])
	end
end

-- Gray until it is begun, then from gold to green. Red is kept for what went wrong
-- or is about to.
local shares = {}
local function ShareColor(share)
	if share <= 0 then
		return P.muted
	end
	local step = floor(share * 10 + 0.5)
	local color = shares[step]
	if not color then
		local from, to, part = P.highlight, P.positive, step / 10
		color = { from[1] + (to[1] - from[1]) * part, from[2] + (to[2] - from[2]) * part, from[3] + (to[3] - from[3]) * part }
		shares[step] = color
	end
	return color
end

local function Clock(seconds)
	seconds = max(0, ceil(seconds))
	if seconds >= 3600 then
		return format("%d:%02d:%02d", floor(seconds / 3600), floor(seconds / 60) % 60, seconds % 60)
	end
	return format("%d:%02d", floor(seconds / 60), seconds % 60)
end

local function NewText(parent, justify)
	local text = parent:CreateFontString(nil, "OVERLAY")
	text:SetJustifyH(justify or "LEFT")
	text:SetJustifyV("TOP")
	return text
end

-- Fonts follow the revision, so a pooled row picks up a change when it is used.
local function ApplyFont(fontString, size)
	if fontString.revision ~= revision then
		fontString.revision = revision
		K.SetFont(fontString, size, K.FontOutlineStyle())
	end
end

local function NewChevron(parent)
	local arrow = parent:CreateTexture(nil, "OVERLAY")
	arrow:SetTexture(CHEVRON)
	arrow:SetSize(CHEVRON_SIZE, CHEVRON_SIZE)
	arrow:SetPoint("RIGHT", parent, "RIGHT", 0, 0)
	arrow:SetVertexColor(P.muted[1], P.muted[2], P.muted[3])
	return arrow
end

-- Down while open, right while folded, like the options window's lists.
local function PointChevron(arrow, folded)
	if arrow.folded ~= folded then
		arrow.folded = folded
		arrow:SetRotation(folded and pi / 2 or 0)
	end
end

local function HeadingEnter(self)
	if self.hint or self.Text:IsTruncated() then
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:SetText(self.Text.current, 1, 1, 1)
		if self.hint then
			GameTooltip:AddLine(self.hint, P.muted[1], P.muted[2], P.muted[3], true)
		end
		GameTooltip:Show()
	end
	self.Text:SetTextColor(1, 1, 1)
	self.Chevron:SetVertexColor(P.accent[1], P.accent[2], P.accent[3])
end

local function HeadingRest(self)
	local color = self.restColor
	self.Text:SetTextColor(color[1], color[2], color[3])
	self.Chevron:SetVertexColor(P.muted[1], P.muted[2], P.muted[3])
end

local function HeadingLeave(self)
	HeadingRest(self)
	if GameTooltip:IsOwned(self) then
		GameTooltip:Hide()
	end
end

local function NewHeading(parent, onClick)
	local button = CreateFrame("Button", nil, parent)
	button:RegisterForClicks("LeftButtonUp")
	button.Chevron = NewChevron(button)
	button.Text = NewText(button)
	button.Text:SetJustifyV("MIDDLE")
	button.Text:SetWordWrap(false)
	button.Count = NewText(button, "RIGHT")
	button.Count:SetPoint("RIGHT", button.Chevron, "LEFT", -GAP, 0)
	button.Text:SetPoint("LEFT", button, "LEFT", 0, 0)
	button.Text:SetPoint("RIGHT", button.Count, "LEFT", -PAD, 0)
	button:SetScript("OnClick", onClick)
	button:SetScript("OnEnter", HeadingEnter)
	button:SetScript("OnLeave", HeadingLeave)
	return button
end

-- Rows

local function NewRow()
	local row = CreateFrame("Button", nil, content)
	row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	row.lines = {}

	row.Title = NewText(row)
	row.Icon = row:CreateTexture(nil, "ARTWORK")
	-- The time left, or how far away it is.
	row.Corner = NewText(row, "RIGHT")
	row.Corner:SetPoint("TOPRIGHT", row, "TOPRIGHT", 0, 0)

	-- The quest the game's arrow and map point at.
	local mark = row:CreateTexture(nil, "ARTWORK")
	mark:SetColorTexture(P.accent[1], P.accent[2], P.accent[3])
	mark:SetWidth(MARK_WIDTH)
	mark:SetPoint("TOPLEFT", row, "TOPLEFT", 1, 0)
	mark:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 1, 0)
	mark:Hide()
	row.Mark = mark
	-- A dark edge, or the mark is lost on sand and snow.
	local shade = row:CreateTexture(nil, "BORDER")
	shade:SetColorTexture(0, 0, 0, 0.8)
	shade:SetPoint("TOPLEFT", mark, "TOPLEFT", -1, 1)
	shade:SetPoint("BOTTOMRIGHT", mark, "BOTTOMRIGHT", 1, -1)
	shade:Hide()
	row.MarkShade = shade

	local flash = row:CreateTexture(nil, "BACKGROUND")
	flash:SetColorTexture(P.highlight[1], P.highlight[2], P.highlight[3])
	flash:SetAlpha(0)
	local fade = flash:CreateAnimationGroup()
	local alpha = fade:CreateAnimation("Alpha")
	alpha:SetFromAlpha(0.4)
	alpha:SetToAlpha(0)
	alpha:SetDuration(0.8)
	alpha:SetSmoothing("OUT")
	row.Flash, row.FlashFade = flash, fade

	row:SetScript("OnEnter", Module.OnRowEnter)
	row:SetScript("OnLeave", Module.OnRowLeave)
	row:SetScript("OnClick", Module.OnRowClick)
	return row
end

local function GetLine(row, index)
	local line = row.lines[index]
	if not line then
		line = NewText(row)
		line.Count = NewText(row, "RIGHT")
		if index > 1 then
			line:SetPoint("TOPLEFT", row.lines[index - 1], "BOTTOMLEFT", 0, -LINE_GAP)
		end
		row.lines[index] = line
	end
	return line
end

local function FlashAt(row, target)
	row.Flash:ClearAllPoints()
	row.Flash:SetPoint("TOPLEFT", target, "TOPLEFT", -LINE_GAP, 1)
	row.Flash:SetPoint("BOTTOM", target, "BOTTOM", 0, -1)
	row.Flash:SetPoint("RIGHT", row, "RIGHT", 0, 0)
	row.FlashFade:Stop()
	row.FlashFade:Play()
end

local function DrawLine(row, index, text, textColor, count, countColor)
	local size = layout.FontSize
	local line = GetLine(row, index)
	local fresh = line.revision ~= revision
	ApplyFont(line, size)
	ApplyFont(line.Count, size)
	local changed = SetText(line, text)
	changed = SetText(line.Count, count) or changed
	SetColor(line, textColor)
	if countColor then
		SetColor(line.Count, countColor)
	end
	if changed or fresh or line.space ~= row.space then
		line.space = row.space
		if index == 1 then
			line:SetPoint("TOPLEFT", row.Title, "BOTTOMLEFT", INDENT, -LINE_GAP)
		end
		local space = row.space - INDENT
		line.Count:ClearAllPoints()
		line.Count:SetPoint("TOPRIGHT", line, "TOPLEFT", space, 0)
		if count then
			space = space - ceil(line.Count:GetStringWidth()) - PAD
		end
		line:SetWidth(max(space, 1))
		changed = true
	end
	if not line.shown then
		line.shown = true
		line:Show()
		line.Count:Show()
		changed = true
	end
	return line, changed
end

local function HideLinesFrom(row, first)
	local changed = false
	for index = first, #row.lines do
		local line = row.lines[index]
		if line.shown then
			line.shown = false
			line:Hide()
			line.Count:Hide()
			changed = true
		end
	end
	return changed
end

-- How wide a text is with the widest digits, so one that only counts keeps its
-- room. Measured once for each shape.
local function RoomFor(text)
	if ruler.measured ~= revision then
		ruler.measured = revision
		wipe(widths)
	end
	local shape = gsub(text, "%d", "8")
	local width = widths[shape]
	if not width then
		ApplyFont(ruler, layout.FontSize)
		ruler:SetText(shape)
		width = ceil(ruler:GetStringWidth()) + PAD
		widths[shape] = width
	end
	return width
end

-- Returns the room it takes at the right end of the title.
local function DrawCorner(row, record)
	if record.ends then
		local left = record.ends - GetTime()
		local text = Clock(left)
		SetText(row.Corner, text)
		SetColor(row.Corner, left <= URGENT and P.negative or P.warning)
		return RoomFor(text)
	end
	local yards = layout.ShowDistance and Module.YardsTo(record.id)
	-- Up to 999 has one width, or titles would wrap anew as you walk.
	local room = yards and RoomFor(format(L["%d yds"], max(yards, 100))) or 0
	-- A held title keeps its width, so a distance too wide for it waits.
	local kept = Module:IsHeld() and row.corner
	SetText(row.Corner, yards and (not kept or room <= kept) and format(L["%d yds"], yards) or nil)
	SetColor(row.Corner, P.muted)
	return kept or room
end

local function ColorTitle(row)
	SetColor(row.Title, row.hovered and WHITE or row.record.color)
end

-- Where to turn a quest in. That can take two lines, so a held row says the short
-- words until the fight is over.
local function ReadyText(row, record)
	local short = L["Ready to turn in"]
	local line = row.lines[1]
	if not record.ready or (Module:IsHeld() and not (line and line.current == record.ready)) then
		return short
	end
	return record.ready
end

-- States have their color, the kinds of quest stay quiet.
local ICON_COLOR = {
	["quest-ready"] = P.positive,
	["quest-failed"] = P.negative,
	["quest-timed"] = P.warning,
}

local function IconRoom()
	return layout.ShowIcons and layout.FontSize + ICON_EXTRA + GAP or 0
end

local function DrawIcon(row, record)
	row.Icon:SetShown(layout.ShowIcons)
	if not layout.ShowIcons then
		return
	end
	local name = Module.QuestIcon(record)
	if row.icon ~= name then
		row.icon = name
		K.Icon(row.Icon, name)
		local color = ICON_COLOR[name] or P.secondary
		row.Icon:SetVertexColor(color[1], color[2], color[3])
	end
end

-- Measures the row again if its size changed. Returns the line that made progress,
-- for the flash.
local function DrawQuest(row, record)
	row.record = record
	local space = layout.Width - PAD - gutter - IconRoom()
	local changed = row.space ~= space or row.revision ~= revision
	row.space, row.revision = space, revision

	ApplyFont(row.Title, layout.FontSize)
	ApplyFont(row.Corner, layout.FontSize)
	changed = SetText(row.Title, Module.QuestTitle(record, layout.ShowLevel)) or changed
	ColorTitle(row)
	DrawIcon(row, record)
	local corner = DrawCorner(row, record)
	changed = changed or row.corner ~= corner
	row.corner = corner
	if changed then
		local size = layout.FontSize + ICON_EXTRA
		row.Icon:SetSize(size, size)
		row.Icon:SetPoint("TOPLEFT", row, "TOPLEFT", PAD + gutter, ICON_EXTRA / 2)
		row.Title:SetPoint("TOPLEFT", row, "TOPLEFT", PAD + gutter + IconRoom(), 0)
		row.Title:SetWidth(max(1, space - corner))
	end
	row.Mark:SetShown(record.focused)
	row.MarkShade:SetShown(record.focused)

	local count, moved = 1, nil
	if record.failed or record.complete then
		local line, lineChanged
		if record.failed then
			line, lineChanged = DrawLine(row, 1, _G.FAILED, P.negative)
		else
			line, lineChanged = DrawLine(row, 1, ReadyText(row, record), P.positive)
		end
		changed = lineChanged or changed
		moved = record.finishedNow and line
	else
		count = record.numLines
		for index = 1, count do
			local objective = record.lines[index]
			-- The mark tells a finished step without a count from an open one.
			local tally = objective.count or (objective.done and DONE_MARK) or nil
			local line, lineChanged = DrawLine(row, index, objective.text, objective.done and P.muted or P.text, tally, ShareColor(objective.done and 1 or objective.share))
			changed = lineChanged or changed
			moved = objective.moved and line or moved
		end
	end
	changed = HideLinesFrom(row, count + 1) or changed

	if changed or not row.height then
		local height = row.Title:GetStringHeight()
		for index = 1, count do
			height = height + LINE_GAP + row.lines[index]:GetStringHeight()
		end
		row.height = ceil(height)
	end
	return moved
end

-- A held row keeps its height. Lines that no longer fit wait for the end of the
-- fight and never run into the row below.
local function TrimRow(row)
	local bottom = row.Title:GetStringHeight()
	for index = 1, #row.lines do
		local line = row.lines[index]
		if line.shown then
			bottom = bottom + LINE_GAP + line:GetStringHeight()
			if bottom > row.placedHeight + 1 then
				HideLinesFrom(row, index)
				return
			end
		end
	end
end

local function AcquireRow(questID)
	local row = rows[questID]
	if not row then
		row = tremove(freeRows) or NewRow()
		rows[questID] = row
		row.y = nil
		row:SetAlpha(1)
		row:Show()
	end
	return row
end

local function ReleaseRow(questID, row)
	rows[questID] = nil
	row.record = nil
	row.hovered = nil
	row.FlashFade:Stop()
	row:Hide()
	freeRows[#freeRows + 1] = row
end

local function PlaceRow(row, y, height)
	if row.y ~= y then
		row.y = y
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
	end
	if row.placedHeight ~= height or row.placedWidth ~= layout.Width then
		row.placedHeight, row.placedWidth = height, layout.Width
		row:SetSize(row.placedWidth, height)
	end
end

local function FoldedCount(group)
	local ready = 0
	for index = 1, #group.quests do
		if group.quests[index].complete then
			ready = ready + 1
		end
	end
	if ready > 0 then
		return format("%s %d/%d", DONE_MARK, ready, #group.quests)
	end
	return format("%d", #group.quests)
end

local function DrawZone(group, y, folded)
	usedZones = usedZones + 1
	local row = zoneRows[usedZones]
	if not row then
		row = NewHeading(content, ToggleZone)
		zoneRows[usedZones] = row
	end
	-- A step larger than the quests, like the header, so a zone in plain color is
	-- not taken for an objective.
	local size = layout.FontSize + 1
	row.zone = group.zone
	row.restColor = group.current and P.highlight or P.secondary
	ApplyFont(row.Text, size)
	ApplyFont(row.Count, layout.FontSize)
	SetText(row.Text, group.zone)
	SetText(row.Count, folded and FoldedCount(group) or nil)
	row.Count:SetTextColor(P.muted[1], P.muted[2], P.muted[3])
	if not row:IsMouseOver() then
		HeadingRest(row)
	end
	PointChevron(row.Chevron, folded)
	PlaceRow(row, y, size + GAP)
	row:Show()
	return size + GAP
end

-- Scrolling

-- Only rows that stand fully inside the list get their button.
local function PlaceItemButtons()
	for index = #itemRows, 1, -1 do
		itemRows[index] = nil
	end
	if withItems and scroll:IsShown() then
		for index = 1, #drawn do
			local row = drawn[index]
			local top = row.y - offset
			if row.record.item and top >= 0 and top + Module.ITEM_SIZE <= viewHeight then
				itemRows[#itemRows + 1] = row
			end
		end
	end
	Module:PlaceItems(itemRows, gutter > 0 and PAD or -outside, headerHeight - offset)
end

-- The view ends under the last quest that fits whole. Only a quest taller than the
-- list is cut.
local function CutView()
	local bottom = 0
	for index = 1, #ends do
		local rowEnd = ends[index] - offset
		if rowEnd <= fullHeight then
			bottom = max(bottom, rowEnd)
		end
	end
	return bottom > 0 and bottom or fullHeight
end

-- The first stop from which the rest of the list fits.
local function LastStop()
	for index = 1, #stops do
		if contentHeight - stops[index] <= fullHeight then
			return stops[index]
		end
	end
	return stops[#stops] or 0
end

local function ApplyScroll()
	local last = contentHeight > fullHeight and LastStop() or 0
	-- Back onto a stop, because the rows may have moved.
	local rest = 0
	for index = 1, #stops do
		if stops[index] <= offset then
			rest = stops[index]
		end
	end
	offset = min(rest, last)
	viewHeight = last > 0 and CutView() or fullHeight
	scroll:SetHeight(max(1, viewHeight))
	scroll:SetVerticalScroll(offset)
	thumb:SetShown(last > 0)
	track:SetShown(last > 0)
	if last > 0 then
		local size = max(16, viewHeight * viewHeight / contentHeight)
		thumb:SetHeight(size)
		thumb:SetPoint("TOPRIGHT", frame, "TOPRIGHT", THUMB_REACH + K.LINE_SPARE, -headerHeight - (viewHeight - size) * offset / last)
		track:SetHeight(viewHeight)
		track:SetPoint("TOPRIGHT", frame, "TOPRIGHT", THUMB_REACH + K.LINE_SPARE, -headerHeight)
	end
	-- The background ends below the last quest on show. Folded, the header has its
	-- gap below it already.
	panel:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", last > 0 and THUMB_REACH + GAP or PANEL, fullHeight > 0 and fullHeight - viewHeight - PANEL or 0)
	-- Without a longer list the wheel stays with the camera.
	scroll:EnableMouseWheel(last > 0)
	Module:RefreshHover()
	PlaceItemButtons()
end

-- One turn goes to the next zone or quest.
local function OnWheel(_, delta)
	if Module:IsHeld() then
		return
	end
	local target = offset
	for index = 1, #stops do
		local stop = stops[index]
		if delta < 0 and stop > offset then
			target = stop
			break
		elseif delta > 0 and stop < offset then
			target = stop
		end
	end
	if target ~= offset then
		offset = target
		ApplyScroll()
	end
end

-- A held list cannot scroll, so the wheel goes to the camera for the fight. The
-- refresh after it takes the wheel back.
function Module:HoldScroll()
	if self:ItemCount() > 0 then
		scroll:EnableMouseWheel(false)
	end
end

-- Where a row stands from the top of the tracker, and how much of it shows. For the
-- click button laid over it.
function Module:RowRect(row)
	local top = max(row.y - offset, 0)
	local bottom = min(row.y - offset + row.placedHeight, viewHeight)
	return headerHeight + top, bottom - top
end

-- Drawing the list

-- With item buttons up in a fight, nothing may move.
function Module:IsHeld()
	return InCombatLockdown() and self:ItemCount() > 0
end

function Module.WatchLimit()
	local limits = _G.Constants and _G.Constants.QuestWatchConsts
	return limits and limits.MAX_QUEST_WATCHES or 25
end

local function DrawHeader(total, folded)
	ApplyFont(header.Text, layout.FontSize + 1)
	ApplyFont(header.Count, layout.FontSize)
	SetText(header.Text, L["Quests"])
	SetText(header.Count, format("%d/%d", total, Module.WatchLimit()))
	PointChevron(header.Chevron, folded)
end

-- Whether a quest in an open zone has a usable item.
local function AnyItem(groups, folds)
	for index = 1, #groups do
		local group = groups[index]
		if not (group.zone and folds.zones[group.zone]) then
			for at = 1, #group.quests do
				if group.quests[at].item then
					return true
				end
			end
		end
	end
	return false
end

function Module:HasRow(questID)
	return rows[questID] ~= nil
end

-- Whether what stays of Blizzard's tracker has grown or shrunk since the list was
-- drawn.
function Module:RoomChanged()
	if not frame:IsShown() then
		return false
	end
	local last = self:RoomEnd(frame)
	return abs(self:RoomForBlizzard(frame, self:HasLooseTimer()) - measured) > 0.5 or abs((last or 0) - (measuredEnd or 0)) > 0.5
end

function Module:Render(groups, total, again)
	local folds = Folds()
	FoldOthers(groups, folds)
	if total == 0 then
		for questID, row in pairs(rows) do
			ReleaseRow(questID, row)
		end
		for index = #drawn, 1, -1 do
			drawn[index] = nil
		end
		contentHeight, fullHeight, viewHeight = 0, 0, 0
		thumb:Hide()
		track:Hide()
		scroll:Hide()
		frame:Hide()
		self:DropHover()
		self:PlaceItems(drawn)
		return
	end

	local db = layout
	local allFolded = AllFolded()
	local loose = self:HasLooseTimer()
	measured = self:RoomForBlizzard(frame, loose)
	-- Left free above the header for parts of Blizzard's tracker.
	local room = measured > 0 and ceil(measured) + GAP + (db.Background and PANEL_TOP or 0) or 0
	local headingHeight = db.FontSize + 1 + GAP
	headerHeight = room + headingHeight + K.LINE_SIZE + GAP
	header:SetHeight(headingHeight)
	header:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -room)
	header:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, -room)
	local most = db.MaxHeight - headerHeight
	-- A tracked recipe stands below Blizzard's quests. A longer list scrolls above it.
	measuredEnd = self:RoomEnd(frame)
	if measuredEnd then
		most = min(most, floor(measuredEnd) - GAP - (db.Background and PANEL or 0) - headerHeight)
	end
	most = max(MIN_LIST, most)
	DrawHeader(total, allFolded)

	-- Item buttons stand left of the list, so the titles stay in line with their
	-- zone. At the left edge of the screen, where they would be cut off, they get a
	-- column inside. In combat no button can be placed, so this stays as it is.
	if not InCombatLockdown() then
		withItems = db.ItemButtons and not allFolded and AnyItem(groups, folds)
		local left = frame:GetLeft()
		gutter = withItems and left and left < outside and GUTTER or 0
	end

	for index = #drawn, 1, -1 do
		drawn[index] = nil
	end
	for _, row in pairs(rows) do
		row.used = false
	end
	for index = #stops, 1, -1 do
		stops[index] = nil
	end
	for index = #ends, 1, -1 do
		ends[index] = nil
	end
	usedZones = 0
	local y = 0
	if not allFolded then
		for index = 1, #groups do
			local group = groups[index]
			local folded = group.zone and folds.zones[group.zone] and true or false
			if group.zone then
				if index > 1 then
					y = y + ZONE_BREAK
				end
				stops[#stops + 1] = y
				y = y + DrawZone(group, y, folded)
				if folded then
					ends[#ends + 1] = y
				end
				y = y + ZONE_GAP
			end
			if not folded then
				for at = 1, #group.quests do
					local record = group.quests[at]
					local row = AcquireRow(record.id)
					row.used = true
					local moved = DrawQuest(row, record)
					if moved then
						FlashAt(row, moved)
					end
					local height = row.height
					if withItems and record.item then
						height = max(height, Module.ITEM_SIZE)
					end
					PlaceRow(row, y, height)
					-- The first quest of a zone goes with its heading.
					if at > 1 or not group.zone then
						stops[#stops + 1] = y
					end
					ends[#ends + 1] = y + height
					-- A quest taller than the list has stops inside, a view apart.
					local stop = stops[#stops]
					while stop + most < y + height do
						stop = min(stop + most, y + height - most)
						stops[#stops + 1] = stop
					end
					row:SetAlpha(1)
					drawn[#drawn + 1] = row
					y = y + height + ROW_GAP
				end
			end
		end
	end
	for questID, row in pairs(rows) do
		if not row.used then
			ReleaseRow(questID, row)
		end
	end
	for index = usedZones + 1, #zoneRows do
		zoneRows[index]:Hide()
	end

	contentHeight = max(1, ends[#ends] or 0)
	fullHeight = allFolded and 0 or min(contentHeight, most)
	content:SetSize(db.Width, contentHeight)
	scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -headerHeight)
	scroll:SetWidth(db.Width)
	scroll:SetShown(not allFolded)
	frame:SetSize(db.Width, headerHeight + fullHeight)
	frame:Show()
	ApplyScroll()

	-- Whether a timed quest has a row is only known now, and the game's timer box
	-- needs its room if one has none.
	if not again and self:HasLooseTimer() ~= loose then
		self:Render(groups, total, true)
	end
end

-- The rows on screen are filled again where they stand. A quest that is gone is
-- dimmed, a new one waits.
function Module:RenderHeld(byID, total)
	DrawHeader(total, false)
	for index = 1, #drawn do
		local row = drawn[index]
		local record = byID[row.record.id]
		if record then
			local moved = DrawQuest(row, record)
			TrimRow(row)
			if moved and moved.shown then
				FlashAt(row, moved)
			end
			row:SetAlpha(1)
		else
			row:SetAlpha(0.4)
		end
	end
end

function Module:TickTimers()
	for index = 1, #drawn do
		local row = drawn[index]
		if row.record.ends then
			DrawCorner(row, row.record)
		end
	end
end

-- Only a distance that needs another width moves anything, and in a held list that
-- waits.
function Module:TickDistances()
	local moved = false
	for index = 1, #drawn do
		local row = drawn[index]
		if not row.record.ends then
			moved = DrawCorner(row, row.record) ~= row.corner or moved
		end
	end
	if moved and not self:IsHeld() then
		self:Refresh()
	end
end

-- Beside the list and clear of the item buttons, on the side with more room.
function Module:AnchorTooltip(tooltip, row)
	tooltip:SetOwner(row, "ANCHOR_NONE")
	tooltip:ClearAllPoints()
	local left, right = frame:GetLeft(), frame:GetRight()
	if left and right and left < UIParent:GetWidth() - right then
		tooltip:SetPoint("TOPLEFT", row, "TOPRIGHT", THUMB_REACH + GAP + (layout.Background and GAP or 0), 0)
	else
		tooltip:SetPoint("TOPRIGHT", row, "TOPLEFT", -(withItems and gutter == 0 and outside or layout.Background and PANEL or 0) - GAP, 0)
	end
end

function Module:LightRow(row, on)
	row.hovered = on
	if row.record then
		ColorTitle(row)
	end
end

-- Fading

local glide, watching

local function SetFade(alpha)
	frame:SetAlpha(alpha)
	Module:SetItemAlpha(alpha)
end

local function WantsFull()
	return not C.QuestTracker.Fade or (frame:IsShown() and frame:IsMouseOver(PANEL_TOP, -PANEL, withItems and gutter == 0 and -outside or -PANEL, THUMB_REACH + GAP))
end

local function OnHover(over)
	glide:SetTarget(over and 1 or C.QuestTracker.FadeAlpha)
end

local function ApplyFade()
	if C.QuestTracker.Fade and not watching then
		watching = true
		K.WatchHover(WantsFull, OnHover)
	end
	if watching then
		OnHover(WantsFull())
	end
end

-- Building

-- MaxHeight, but no higher than the room below the default place under the minimap.
-- The box is kept on the screen, so a taller one would be pushed up over the
-- minimap.
local function CopyLayout()
	for key, value in pairs(C.QuestTracker) do
		layout[key] = value
	end
	layout.MaxHeight = min(layout.MaxHeight, max(150, floor(UIParent:GetHeight()) - TOP - BOTTOM_ROOM))
end

function Module:BuildDisplay()
	CopyLayout()
	local db = layout
	frame = CreateFrame("Frame", "KKUI_QuestTracker", UIParent)
	frame:SetFrameStrata("LOW")
	frame:SetSize(db.Width, db.MaxHeight)
	-- Below the minimap and clear of the two bars at the right edge, with the
	-- background as well.
	self.mover = K.CreateMover(frame, "QuestTracker", L["Quest Tracker"], { "TOPRIGHT", UIParent, "TOPRIGHT", -110, -TOP }, db.Width, db.MaxHeight)

	ruler = NewText(frame)
	ruler:Hide()

	header = NewHeading(frame, OnHeaderClick)
	header:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	header.hint = L["Click to fold, right-click for more."]
	header.restColor = P.text
	header.Count:SetTextColor(P.muted[1], P.muted[2], P.muted[3])
	local line = header:CreateTexture(nil, "ARTWORK")
	K.StyleLine(line, 1, 1, 1)
	line:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, 0)
	line:SetPoint("TOPRIGHT", header, "BOTTOMRIGHT", 0, 0)
	K.TintWithBorder(line)

	scroll = CreateFrame("ScrollFrame", nil, frame)
	scroll:SetScript("OnMouseWheel", OnWheel)
	content = CreateFrame("Frame", nil, scroll)
	content:SetSize(db.Width, 1)
	scroll:SetScrollChild(content)

	thumb = frame:CreateTexture(nil, "OVERLAY")
	K.StyleLine(thumb, P.muted[1], P.muted[2], P.muted[3], 1, true)
	thumb:Hide()
	track = frame:CreateTexture(nil, "BORDER")
	K.StyleLine(track, P.muted[1], P.muted[2], P.muted[3], 0.25, true)
	track:Hide()

	-- Starts at the header, so what stays of Blizzard's tracker is above it.
	panel = CreateFrame("Frame", nil, frame)
	panel:SetFrameLevel(max(0, frame:GetFrameLevel() - 1))
	panel:SetPoint("TOPLEFT", header, "TOPLEFT", -PANEL, PANEL_TOP)
	panel.Fill = K.CreateGradientBackground(panel, db.BackgroundAlpha)
	K.CreateBorder(panel)

	glide = K.NewGlide(SetFade, 4, 1)
	frame:Hide()
	self.frame = frame
end

function Module:ApplyDisplay()
	revision = revision + 1
	CopyLayout()
	outside = OUTSIDE + (layout.Background and PANEL or 0)
	panel:SetShown(layout.Background)
	K.ApplyGradient(panel.Fill, "panel", layout.BackgroundAlpha)
	self.mover:SetSize(layout.Width, layout.MaxHeight)
	-- At an edge of the screen the scroll bar and the background still fit.
	if layout.Background then
		self.mover:SetClampRectInsets(-PANEL, THUMB_REACH + GAP, PANEL_TOP, -PANEL)
	else
		self.mover:SetClampRectInsets(0, THUMB_REACH, 0, 0)
	end
	ApplyFade()
end
