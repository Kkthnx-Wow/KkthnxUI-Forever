--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Misc/InfoPanel.lua
	Purpose:
		The panel that opens over the guild, social and character buttons. One
		frame serves all of them. It is ours and not a GameTooltip, so the mouse
		can move onto it to scroll the list, sort it, or click a row.

		A provider describes what to show:
			width, maxRows      size of the list
			columns             { key, x, width, justify, label }, label makes the
			                    heading, and SetSort(key) makes it clickable
			Build(provider, panel)
			                    fills the panel through SetTitle, SetNote, SetHint
			                    and the calls that add lines, every time it opens
			                    or refreshes

		Icons and money are pictures with a place of their own, never markup in the
		text. Text with a picture in it measures wrong, and columns made of it do
		not line up.

		K.InfoPanel.Attach(button, provider, ready) opens it while the mouse is
		on a Blizzard button. ready(button) returning false leaves the game's own
		tooltip alone. Nothing is written onto the button.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local CreateFrame = CreateFrame
local UIParent = UIParent
local floor, max, min = math.floor, math.max, math.min
local BreakUpLargeNumbers = BreakUpLargeNumbers
local C_Texture = C_Texture
local Enum = Enum
local ipairs = ipairs
local pairs = pairs
local wipe = wipe

local Panel = {}
K.InfoPanel = Panel

local ROW_HEIGHT = 18
local PAD = 12
local GAP = 6
local CHART_ROWS = 3
local CHART_BARS = 7
local FONT_SIZE = 12
local ICON_SIZE = 14
-- Where text starts after an icon.
local ICON_INDENT = 20
-- The faction crests of the unit frames.
local CRESTS = {
	Horde = "UI-HUD-UnitFrame-SmallCircle-Horde",
	Alliance = "UI-HUD-UnitFrame-SmallCircle-Alliance",
}
-- One coin with room for two digits before it. The art has a pixel of empty edge,
-- so it is drawn one wider and one further right to end flush with the text.
local COIN_SIZE = 13
local COIN_SLOT = 37
local COINS = { "Copper", "Silver", "Gold" }
-- How long the mouse may be off both the button and the panel, so crossing the
-- gap between them does not close it.
local LINGER = 0.25
local WHITE = "Interface\\BUTTONS\\WHITE8X8"

local Colors = K.Colors
local frame, owner, provider
local lines = {}
local rows = {}
local headings = {}
local offset = 0
local awayFor = 0

local function Text(parent, size, color, justify)
	local fs = parent:CreateFontString(nil, "OVERLAY")
	K.SetFont(fs, size, K.FontOutlineStyle())
	K.ShrinkToAskedSize(fs, size)
	fs:SetTextColor(color[1], color[2], color[3])
	fs:SetJustifyH(justify or "LEFT")
	fs:SetWordWrap(false)
	return fs
end

-- ---------------------------------------------------------------------------
-- Rows
-- ---------------------------------------------------------------------------

local function ShowDetail(text)
	frame.hint:SetText(text or frame.hintText or "")
	local color = text and Colors.secondary or Colors.muted
	frame.hint:SetTextColor(color[1], color[2], color[3])
	-- A detail gets the whole line, the hint shares it with the button's name.
	frame.name:SetShown(not text)
	if text then
		frame.hint:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -PAD, PAD - 3)
	else
		frame.hint:SetPoint("BOTTOMRIGHT", frame.name, "BOTTOMLEFT", -8, 0)
	end
end

local function RowEnter(self)
	local line = self.line
	if not line then
		return
	end
	self.hover:SetShown(line.onClick ~= nil)
	ShowDetail(line.detail)
end

local function RowLeave(self)
	self.hover:Hide()
	ShowDetail(nil)
end

local function RowClick(self, button)
	local line = self.line
	if line and line.onClick then
		line.onClick(button, line)
	end
end

local function GetRow(index)
	local row = rows[index]
	if row then
		return row
	end
	row = CreateFrame("Button", nil, frame)
	row:SetHeight(ROW_HEIGHT)
	row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	row:SetScript("OnEnter", RowEnter)
	row:SetScript("OnLeave", RowLeave)
	row:SetScript("OnClick", RowClick)

	local hover = row:CreateTexture(nil, "BACKGROUND")
	hover:SetPoint("TOPLEFT", -4, 0)
	hover:SetPoint("BOTTOMRIGHT", 4, 0)
	hover:SetColorTexture(Colors.accent[1], Colors.accent[2], Colors.accent[3], 0.22)
	hover:Hide()
	row.hover = hover

	row.left = Text(row, FONT_SIZE, Colors.muted)
	row.right = Text(row, FONT_SIZE, Colors.text, "RIGHT")
	row.right:SetPoint("RIGHT")

	local rule = row:CreateTexture(nil, "ARTWORK")
	rule:SetHeight(1)
	rule:SetPoint("BOTTOMLEFT")
	rule:SetPoint("BOTTOMRIGHT")
	rule:SetColorTexture(Colors.line[1], Colors.line[2], Colors.line[3], 1)
	row.rule = rule

	row.icon = row:CreateTexture(nil, "ARTWORK")
	row.icon:SetSize(ICON_SIZE, ICON_SIZE)
	row.icon:SetPoint("LEFT")

	row.crest = row:CreateTexture(nil, "ARTWORK")
	row.crest:SetSize(12, 14)

	-- Copper at the edge, silver and gold to its left.
	row.coins = {}
	for i = 1, #COINS do
		local coin = row:CreateTexture(nil, "ARTWORK")
		coin:SetSize(COIN_SIZE, COIN_SIZE)
		coin:SetPoint("RIGHT", 1 - (i - 1) * COIN_SLOT, 0)
		coin.amount = Text(row, FONT_SIZE, Colors.text, "RIGHT")
		coin.amount:SetPoint("RIGHT", coin, "LEFT", -1, 0)
		row.coins[i] = coin
	end

	row.cells = {}
	rows[index] = row
	return row
end

local function GetCell(row, index, column)
	local cell = row.cells[index]
	if not cell then
		cell = Text(row, FONT_SIZE, Colors.text)
		row.cells[index] = cell
	end
	cell:ClearAllPoints()
	cell:SetPoint("LEFT", row, "LEFT", column.x, 0)
	cell:SetWidth(column.width)
	cell:SetJustifyH(column.justify or "LEFT")
	return cell
end

local function GetBar(row)
	local bar = row.bar
	if bar then
		return bar
	end
	bar = CreateFrame("StatusBar", nil, row)
	bar:SetPoint("LEFT")
	bar:SetPoint("RIGHT")
	bar:SetHeight(6)
	bar:SetStatusBarTexture(WHITE)
	local back = bar:CreateTexture(nil, "BACKGROUND")
	back:SetAllPoints()
	back:SetColorTexture(Colors.raised[1], Colors.raised[2], Colors.raised[3], 1)
	-- The rested part, drawn behind the fill.
	local extra = CreateFrame("StatusBar", nil, row)
	extra:SetAllPoints(bar)
	extra:SetStatusBarTexture(WHITE)
	extra:SetFrameLevel(bar:GetFrameLevel())
	bar:SetFrameLevel(bar:GetFrameLevel() + 1)
	back:SetParent(extra)
	bar.extra = extra
	row.bar = bar
	return bar
end

-- ---------------------------------------------------------------------------
-- Chart: a week of gold, one bar a day, up for a gain and down for a loss
-- ---------------------------------------------------------------------------

local chart

local function ChartEnter(self)
	self.hover:Show()
	ShowDetail(self.detail)
end

local function ChartLeave(self)
	self.hover:Hide()
	ShowDetail(nil)
end

local function GetChart()
	if chart then
		return chart
	end
	chart = CreateFrame("Frame", nil, frame)
	chart:SetHeight(CHART_ROWS * ROW_HEIGHT)
	chart.bars = {}
	for i = 1, CHART_BARS do
		local slot = CreateFrame("Frame", nil, chart)
		slot:EnableMouse(true)
		slot:SetScript("OnEnter", ChartEnter)
		slot:SetScript("OnLeave", ChartLeave)
		slot.hover = slot:CreateTexture(nil, "BACKGROUND")
		slot.hover:SetAllPoints()
		slot.hover:SetColorTexture(Colors.accent[1], Colors.accent[2], Colors.accent[3], 0.18)
		slot.hover:Hide()
		slot.fill = slot:CreateTexture(nil, "ARTWORK")
		slot.label = Text(slot, 10, Colors.muted, "CENTER")
		slot.label:SetPoint("BOTTOM", 0, 0)
		chart.bars[i] = slot
	end
	chart.base = chart:CreateTexture(nil, "BORDER")
	chart.base:SetHeight(1)
	chart.base:SetColorTexture(Colors.line[1], Colors.line[2], Colors.line[3], 1)
	return chart
end

-- days is oldest first: { value, label, detail, today }.
local function DrawChart(days, width)
	local box = GetChart()
	local top, bottom = 0, 0
	for _, day in ipairs(days) do
		top, bottom = max(top, day.value), min(bottom, day.value)
	end
	local labelRoom = 13
	local room = CHART_ROWS * ROW_HEIGHT - labelRoom - 4
	local unit = room / max(1, top - bottom)
	local baseY = labelRoom + -bottom * unit
	box.base:ClearAllPoints()
	box.base:SetPoint("BOTTOMLEFT", 0, baseY)
	box.base:SetPoint("BOTTOMRIGHT", 0, baseY)

	local slotWidth = width / CHART_BARS
	for i = 1, CHART_BARS do
		local slot, day = box.bars[i], days[i]
		slot:SetShown(day ~= nil)
		if day then
			slot:ClearAllPoints()
			slot:SetPoint("BOTTOMLEFT", box, "BOTTOMLEFT", (i - 1) * slotWidth, 0)
			slot:SetSize(slotWidth, CHART_ROWS * ROW_HEIGHT)
			slot.detail = day.detail
			slot.label:SetText(day.label)
			local ink = day.today and Colors.text or Colors.muted
			slot.label:SetTextColor(ink[1], ink[2], ink[3])
			local color = day.value < 0 and Colors.negative or Colors.positive
			slot.fill:SetColorTexture(color[1], color[2], color[3], day.today and 1 or 0.7)
			slot.fill:ClearAllPoints()
			slot.fill:SetSize(max(6, slotWidth - 16), max(1, (day.value < 0 and -day.value or day.value) * unit))
			slot.fill:SetPoint(day.value < 0 and "TOP" or "BOTTOM", slot, "BOTTOM", 0, baseY)
			slot.fill:SetShown(day.value ~= 0)
		end
	end
	return box
end

-- ---------------------------------------------------------------------------
-- Drawing
-- ---------------------------------------------------------------------------

-- The smallest coin always shows, and the ones below the largest too, so every
-- amount ends at the same edge. Returns the leftmost piece of text.
local function DrawMoney(row, line)
	local copper = line.money
	local sign = ""
	if copper and line.signed and copper ~= 0 then
		sign = copper > 0 and K.ColorText("positive", "+") or K.ColorText("negative", "-")
	end
	copper = copper and floor(copper < 0 and -copper or copper)
	local amounts = copper and { copper % 100, floor(copper / 100) % 100, floor(copper / 10000) }
	local largest = not copper and 0 or amounts[3] > 0 and 3 or amounts[2] > 0 and 2 or 1
	for i, coin in ipairs(row.coins) do
		local shown = i <= largest
		coin:SetShown(shown)
		coin.amount:SetShown(shown)
		if shown then
			if C.Chat.CoinIcons then
				coin:SetTexture(K.CoinTextures[COINS[i]])
				coin:SetTexCoord(0, 1, 0, 1)
			else
				coin:SetAtlas("coin-" .. COINS[i]:lower())
			end
			local amount = i == 3 and BreakUpLargeNumbers and BreakUpLargeNumbers(amounts[i]) or amounts[i]
			coin.amount:SetText((i == largest and sign or "") .. amount)
		end
	end
	return largest > 0 and row.coins[largest].amount or row.right
end

-- icon is { class = } or { client = }, the game a Battle.net friend is in.
local function DrawIcon(row, icon)
	local shown = false
	if icon and icon.class then
		shown = K.SetClassIcon(row.icon, icon.class)
	elseif icon and icon.client and C_Texture.SetTitleIconTexture then
		row.icon:SetTexCoord(0, 1, 0, 1)
		C_Texture.SetTitleIconTexture(row.icon, icon.client, Enum.TitleIconVersion.Small)
		shown = true
	end
	row.icon:SetShown(shown)
end

-- The faction of a row's player, in the place the provider keeps for it.
local function DrawCrest(row, line)
	local atlas = line.kind == "row" and provider.crestX and CRESTS[line.faction]
	if atlas then
		row.crest:SetAtlas(atlas)
		row.crest:SetPoint("LEFT", provider.crestX, 0)
	end
	row.crest:SetShown(atlas ~= nil and atlas ~= false)
end

local function DrawRow(row, line, width)
	row.line = line
	local kind = line.kind
	local plain = kind == "pair" or kind == "section"
	row:SetWidth(width)
	row:EnableMouse(line.onClick ~= nil or line.detail ~= nil)
	row.left:SetShown(plain)
	row.right:SetShown(plain)
	row.rule:SetShown(kind == "section")
	for _, cell in pairs(row.cells) do
		cell:Hide()
	end
	DrawIcon(row, line.icon)
	DrawCrest(row, line)
	local edge = DrawMoney(row, line)
	if row.bar then
		row.bar:SetShown(kind == "bar")
		row.bar.extra:SetShown(kind == "bar")
	end

	if plain then
		local color = kind == "section" and Colors.accent or Colors.muted
		row.left:SetTextColor(color[1], color[2], color[3])
		row.left:SetText(line.left or "")
		row.right:SetText(line.right or "")
		row.left:ClearAllPoints()
		row.left:SetPoint("LEFT", line.indent or line.icon and ICON_INDENT or 0, 0)
		row.left:SetPoint("RIGHT", edge, "LEFT", -8, 0)
	elseif kind == "row" then
		for i, column in ipairs(line.columns or provider.columns) do
			local cell = GetCell(row, i, column)
			cell:SetText(line.cells[i] or "")
			cell:Show()
		end
	elseif kind == "bar" then
		local bar = GetBar(row)
		bar:Show()
		bar.extra:Show()
		bar:SetMinMaxValues(0, line.maximum)
		bar:SetValue(line.value)
		bar:SetStatusBarColor(line.color[1], line.color[2], line.color[3])
		bar.extra:SetMinMaxValues(0, line.maximum)
		bar.extra:SetValue(min(line.maximum, line.value + (line.extra or 0)))
		bar.extra:SetStatusBarColor(line.color[1], line.color[2], line.color[3], 0.35)
	end
	row:SetAlpha(line.dim and 0.75 or 1)
	row:Show()
end

local function DrawHeadings(top, width)
	local shown = provider.SetSort and provider.columns and #lines > 0
	for i, heading in ipairs(headings) do
		heading:SetShown(shown and provider.columns[i] ~= nil)
	end
	if not shown then
		return top
	end
	for i, column in ipairs(provider.columns) do
		local heading = headings[i]
		if not heading then
			heading = CreateFrame("Button", nil, frame)
			heading:SetHeight(ROW_HEIGHT)
			heading.text = Text(heading, 11, Colors.muted)
			heading.text:SetAllPoints()
			heading:SetScript("OnClick", function(self)
				if provider and self.key then
					provider:SetSort(self.key)
					Panel.Refresh(provider)
				end
			end)
			heading:SetScript("OnEnter", function(self)
				self.text:SetTextColor(Colors.text[1], Colors.text[2], Colors.text[3])
			end)
			heading:SetScript("OnLeave", function(self)
				self.text:SetTextColor(self.ink[1], self.ink[2], self.ink[3])
			end)
			headings[i] = heading
		end
		heading.key = column.key
		heading.ink = provider.sort == column.key and Colors.accent or Colors.muted
		heading.text:SetTextColor(heading.ink[1], heading.ink[2], heading.ink[3])
		heading.text:SetJustifyH(column.justify or "LEFT")
		heading.text:SetText(column.label or "")
		heading:ClearAllPoints()
		heading:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD + column.x, -top)
		heading:SetWidth(column.width)
		heading:SetShown(column.label ~= nil)
	end
	return top + ROW_HEIGHT + 2
end

local function Draw()
	local width = provider.width
	local shown = min(#lines, provider.maxRows)
	offset = max(0, min(offset, #lines - shown))

	frame:SetWidth(width + PAD * 2)
	local top = PAD + 22
	if frame.noteText then
		frame.note:SetWidth(width)
		frame.note:SetText(frame.noteText)
		frame.note:ClearAllPoints()
		frame.note:SetPoint("TOPLEFT", PAD, -top)
		frame.note:Show()
		top = top + K.Round(frame.note:GetStringHeight()) + 8
	else
		frame.note:Hide()
	end
	top = DrawHeadings(top, width)

	local charted = false
	for i = 1, shown do
		local line = lines[i + offset]
		local row = GetRow(i)
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -(top + (i - 1) * ROW_HEIGHT))
		DrawRow(row, line, width)
		if line.kind == "chart" then
			charted = true
			local box = DrawChart(line.days, width)
			box:ClearAllPoints()
			box:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
			box:SetWidth(width)
			box:Show()
		end
	end
	for i = shown + 1, #rows do
		rows[i].line = nil
		rows[i]:Hide()
	end
	if chart and not charted then
		chart:Hide()
	end

	-- How far down the list is, only when some of it is out of sight.
	local thumb = frame.thumb
	if #lines > shown then
		local track = shown * ROW_HEIGHT
		local size = max(14, track * shown / #lines)
		thumb:SetHeight(size)
		thumb:ClearAllPoints()
		thumb:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -4, -(top + (track - size) * offset / (#lines - shown)))
		thumb:Show()
	else
		thumb:Hide()
	end
	frame:SetHeight(top + shown * ROW_HEIGHT + 8 + 16 + PAD - 4)
end

-- Scrolling and refreshing put other lines under a mouse that did not move, so
-- no OnEnter fires. Work out afresh what it points at.
local function Rehover()
	ShowDetail(nil)
	for _, row in ipairs(rows) do
		row.hover:Hide()
		if row.line and row:IsMouseOver() and row:IsMouseEnabled() then
			RowEnter(row)
		end
	end
	if chart then
		for _, slot in ipairs(chart.bars) do
			slot.hover:Hide()
			if slot:IsVisible() and slot:IsMouseOver() then
				ChartEnter(slot)
			end
		end
	end
end

-- ---------------------------------------------------------------------------
-- Opening and closing
-- ---------------------------------------------------------------------------

-- Open away from the nearest screen edge, so the panel never covers its button.
local function Place()
	local scale = owner:GetEffectiveScale() / UIParent:GetEffectiveScale()
	local x, y = owner:GetCenter()
	if not (x and y) then
		frame:ClearAllPoints()
		frame:SetPoint("CENTER")
		return
	end
	x, y = x * scale, y * scale
	local screenWidth, screenHeight = UIParent:GetSize()
	local side = x < screenWidth / 3 and "LEFT" or x > screenWidth * 2 / 3 and "RIGHT" or ""
	local above = y < screenHeight / 2
	frame:ClearAllPoints()
	frame:SetPoint((above and "BOTTOM" or "TOP") .. side, owner, (above and "TOP" or "BOTTOM") .. side, 0, above and GAP or -GAP)
end

local function Watch(_, elapsed)
	if not owner:IsVisible() then
		frame:Hide()
		return
	end
	if owner:IsMouseOver() or frame:IsMouseOver(GAP, -GAP, -GAP, GAP) then
		awayFor = 0
		return
	end
	awayFor = awayFor + elapsed
	if awayFor > LINGER then
		frame:Hide()
	end
end

local function Create()
	frame = CreateFrame("Frame", "KKUI_InfoPanel", UIParent)
	frame:SetFrameStrata("TOOLTIP")
	frame:SetClampedToScreen(true)
	frame:EnableMouse(true)
	frame:EnableMouseWheel(true)
	frame:Hide()
	K.CreateGradientBackground(frame, 1)
	K.CreateBorder(frame)

	frame.title = Text(frame, 14, Colors.text)
	frame.status = Text(frame, FONT_SIZE, Colors.secondary, "RIGHT")
	frame.status:SetPoint("TOPRIGHT", -PAD, -PAD)
	frame.title:SetPoint("TOPLEFT", PAD, -(PAD - 1))
	frame.title:SetPoint("RIGHT", frame.status, "LEFT", -8, 0)

	frame.note = Text(frame, FONT_SIZE, Colors.secondary)
	frame.note:SetWordWrap(true)
	frame.note:SetMaxLines(3)

	frame.name = Text(frame, 11, Colors.muted, "RIGHT")
	frame.name:SetPoint("BOTTOMRIGHT", -PAD, PAD - 3)
	frame.hint = Text(frame, 11, Colors.muted)
	frame.hint:SetPoint("BOTTOMLEFT", PAD, PAD - 3)

	frame.thumb = frame:CreateTexture(nil, "OVERLAY")
	frame.thumb:SetWidth(2)
	frame.thumb:SetColorTexture(Colors.accent[1], Colors.accent[2], Colors.accent[3], 0.8)

	frame:SetScript("OnUpdate", Watch)
	frame:SetScript("OnMouseWheel", function(_, delta)
		local before = offset
		offset = offset - delta * 3
		Draw()
		if offset ~= before then
			Rehover()
		end
	end)
	frame:SetScript("OnHide", function()
		frame:Hide()
		local closed = provider
		owner, provider = nil, nil
		wipe(lines)
		for _, row in ipairs(rows) do
			row.line = nil
			row.hover:Hide()
		end
		if closed and closed.OnClose then
			closed:OnClose()
		end
	end)
end

local function Build()
	wipe(lines)
	frame.noteText, frame.hintText = nil, nil
	frame.title:SetText("")
	frame.status:SetText("")
	provider:Build(Panel)
	-- The button's own name and key, which its tooltip would have shown.
	local name = provider.name or owner.tooltipText
	frame.name:SetText(K.IsReadable(name) and name or "")
	Draw()
	Rehover()
end

-- ---------------------------------------------------------------------------
-- For the providers
-- ---------------------------------------------------------------------------

function Panel:SetTitle(title, status)
	frame.title:SetText(title or "")
	frame.status:SetText(status or "")
end

-- A longer text under the title, such as a message of the day.
function Panel:SetNote(text)
	frame.noteText = text
end

-- What a click on a row does. A row's own detail text replaces it on hover.
function Panel:SetHint(text)
	frame.hintText = text
end

function Panel:Section(left, right)
	if #lines > 0 then
		lines[#lines + 1] = { kind = "space" }
	end
	lines[#lines + 1] = { kind = "section", left = left, right = right }
end

-- Takes the place of a right hand text. signed writes + or - in front.
function Panel:Money(copper, signed)
	local line = lines[#lines]
	line.money, line.signed = copper, signed
end

function Panel:Pair(left, right, onClick, lineDetail)
	lines[#lines + 1] = { kind = "pair", left = left, right = right, onClick = onClick, detail = lineDetail }
end

-- Keeps a value on the line just added: icon, indent, or one for its onClick.
function Panel:Tag(key, value)
	lines[#lines][key] = value
end

function Panel:Row(line)
	line.kind = "row"
	lines[#lines + 1] = line
end

function Panel:Bar(value, maximum, extra, color)
	lines[#lines + 1] = { kind = "bar", value = value, maximum = max(1, maximum), extra = extra, color = color }
end

function Panel:Chart(days)
	lines[#lines + 1] = { kind = "chart", days = days }
	for _ = 2, CHART_ROWS do
		lines[#lines + 1] = { kind = "space" }
	end
end

-- Redraw if this provider is the one on screen.
function Panel.Refresh(which)
	if frame and frame:IsShown() and provider == which then
		Build()
	end
end

function Panel.IsOpen(which)
	return frame ~= nil and frame:IsShown() and provider == which
end

function Panel.Close()
	if frame then
		frame:Hide()
	end
end

function Panel.Open(button, which)
	if not frame then
		Create()
	end
	if frame:IsShown() and owner ~= button then
		frame:Hide()
	end
	owner, provider = button, which
	offset, awayFor = 0, 0
	Build()
	Place()
	frame:Show()
	if which.OnOpen then
		which:OnOpen()
	end
end

function Panel.Attach(button, which, ready)
	button:HookScript("OnEnter", function(self)
		local binding = _G.KeybindFrames_InQuickKeybindMode
		if (binding and binding()) or not ready(self) then
			return
		end
		_G.GameTooltip:Hide()
		Panel.Open(self, which)
	end)
	-- A micro button puts its tooltip back up when the game switches it on or off
	-- with the mouse on it.
	if button.EvaluateTooltipVisibility then
		hooksecurefunc(button, "EvaluateTooltipVisibility", function(self)
			if frame and frame:IsShown() and owner == self then
				_G.GameTooltip:Hide()
			end
		end)
	end
end
