--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Config/GUI/WhatsNew.lua
	Purpose:
		The What's New page. Lists the settings tagged with the newest release
		(`since`), with the unseen ones marked NEW. Each row says which page and
		section the setting lives on and has a Go button that opens that page,
		scrolls to the setting and lights it up.

		A setting stops being new once its own page has been opened, or all at once
		with Mark All as Seen.
-----------------------------------------------------------------------------]]

local K, L = KkthnxUI[1], KkthnxUI[3]

local GUI = K.GUI

local CreateFrame = CreateFrame
local ipairs = ipairs
local math_huge = math.huge

local ACCENT = K.Colors.accent
local ROW_HEIGHT = 50

GUI.CustomPanels = GUI.CustomPanels or {}

function GUI.CustomPanels.WhatsNew(parent)
	local intro = parent:CreateFontString(nil, "OVERLAY")
	K.SetFont(intro, 12)
	intro:SetTextColor(K.Colors.muted[1], K.Colors.muted[2], K.Colors.muted[3])
	intro:SetPoint("TOPLEFT", 12, -10)
	intro:SetPoint("RIGHT", parent, "RIGHT", -150, 0)
	intro:SetJustifyH("LEFT")
	intro:SetText(L["Settings added in this version. New ones are marked until you open their page."])

	local markAll = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	markAll:SetSize(130, 22)
	markAll:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -6, -8)
	markAll:SetText(L["Mark All as Seen"])
	K.SkinButton(markAll)

	local empty = parent:CreateFontString(nil, "OVERLAY")
	K.SetFont(empty, 12)
	empty:SetTextColor(K.Colors.muted[1], K.Colors.muted[2], K.Colors.muted[3])
	empty:SetPoint("TOPLEFT", 12, -64)
	empty:SetText(L["Nothing new to show yet."])
	empty:Hide()

	local rows = {}

	local function Row(i)
		local row = rows[i]
		if row then
			return row
		end
		row = CreateFrame("Frame", nil, parent)
		row:SetHeight(ROW_HEIGHT - 4)
		K.GradientBG(row, 0.16, 0.17, 0.19, 0.55, 0.10, 0.10, 0.12, 0.55)

		-- The page's icon in the same framed chip the page list uses, so a row
		-- reads as belonging to that page at a glance.
		local chip = CreateFrame("Frame", nil, row)
		chip:SetSize(30, 30)
		chip:SetPoint("LEFT", 10, 0)
		K.GradientBG(chip, 0.16, 0.17, 0.19, 0.9, 0.10, 0.10, 0.12, 0.9)
		K.CreateBorder(chip)
		row.icon = chip:CreateTexture(nil, "ARTWORK")
		row.icon:SetPoint("TOPLEFT", 1, -1)
		row.icon:SetPoint("BOTTOMRIGHT", -1, 1)
		row.chip = chip

		row.go = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
		row.go:SetSize(50, 20)
		row.go:SetPoint("RIGHT", -8, 0)
		row.go:SetText(L["Go"])
		K.SkinButton(row.go)
		row.go:SetScript("OnClick", function()
			if row.entry then
				GUI.JumpTo(row.entry)
			end
		end)

		row.new = row:CreateFontString(nil, "OVERLAY")
		K.SetFont(row.new, 11, "OUTLINE")
		row.new:SetTextColor(K.Colors.highlight[1], K.Colors.highlight[2], K.Colors.highlight[3])
		row.new:SetPoint("RIGHT", row.go, "LEFT", -10, 0)
		row.new:SetJustifyH("RIGHT")

		row.label = row:CreateFontString(nil, "OVERLAY")
		K.SetFont(row.label, 12)
		row.label:SetPoint("TOPLEFT", 50, -9)
		row.label:SetPoint("RIGHT", row.new, "LEFT", -8, 0)
		row.label:SetJustifyH("LEFT")
		row.label:SetWordWrap(false)

		row.where = row:CreateFontString(nil, "OVERLAY")
		K.SetFont(row.where, 11)
		row.where:SetTextColor(K.Colors.muted[1], K.Colors.muted[2], K.Colors.muted[3])
		row.where:SetPoint("BOTTOMLEFT", 50, 8)
		row.where:SetPoint("RIGHT", row.new, "LEFT", -8, 0)
		row.where:SetJustifyH("LEFT")
		row.where:SetWordWrap(false)

		rows[i] = row
		return row
	end

	local headers = {}
	local function Header(i)
		local fs = headers[i]
		if not fs then
			fs = parent:CreateFontString(nil, "OVERLAY")
			K.SetFont(fs, 13, "OUTLINE")
			fs:SetTextColor(ACCENT[1], ACCENT[2], ACCENT[3])
			headers[i] = fs
		end
		return fs
	end

	-- Only rows inside the scroll view are shown. Showing the page with every row
	-- out cost about 28 ms at 150 rows, nearly all of it rows nobody could see.
	local scroll = parent:GetParent()
	local rowCount = 0
	local function Cull()
		-- A window drag resizes every page. A hidden one is culled on its next refresh.
		if not scroll:IsShown() then
			return
		end
		local top = scroll:GetVerticalScroll()
		local height = scroll:GetHeight()
		local bottom = height > 0 and top + height or math_huge
		for i = 1, rowCount do
			local row = rows[i]
			local rowTop = -row.y
			row:SetShown(rowTop + ROW_HEIGHT > top and rowTop < bottom)
		end
	end
	scroll:HookScript("OnVerticalScroll", Cull)
	scroll:HookScript("OnSizeChanged", Cull)

	-- The page refreshes on every visit and has a row per tagged setting, so a
	-- row only re-sets what changed since it was last drawn. Index entries are
	-- cached tables, so the same setting keeps the same entry.
	function parent.KKUI_Refresh()
		local entries = GUI.ReleaseEntries()
		empty:SetShown(#entries == 0)
		local y = -60
		local lastSince
		local headerCount = 0
		for i, entry in ipairs(entries) do
			if entry.control.since ~= lastSince then
				lastSince = entry.control.since
				headerCount = headerCount + 1
				local header = Header(headerCount)
				header:ClearAllPoints()
				header:SetPoint("TOPLEFT", parent, "TOPLEFT", 12, y)
				header:SetText(lastSince)
				header:Show()
				y = y - 24
			end
			local row = Row(i)
			if row.y ~= y then
				row.y = y
				row:ClearAllPoints()
				row:SetPoint("TOPLEFT", parent, "TOPLEFT", 8, y)
				row:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -8, y)
			end
			if row.entry ~= entry then
				row.entry = entry
				row.unseen = nil
				row.label:SetText(entry.label)
				local iconName = GUI.CATEGORY_ICON and GUI.CATEGORY_ICON[entry.category.name]
				if iconName and K.SetGUIIcon then
					K.SetGUIIcon(row.icon, iconName)
					row.chip:Show()
				elseif entry.category.icon then
					row.icon:SetTexture(entry.category.icon)
					row.icon:SetTexCoord(0.1, 0.9, 0.1, 0.9)
					row.chip:Show()
				else
					row.chip:Hide()
				end
				-- Name the section only when it says something the page title does not.
				local showSection = entry.section and entry.section ~= entry.category.title
				row.where:SetText(showSection and (entry.category.title .. "  >  " .. entry.section) or entry.category.title)
			end
			local unseen = GUI.IsNew(entry.control) and true or false
			if row.unseen ~= unseen then
				row.unseen = unseen
				row.new:SetText(unseen and L["NEW"] or "")
				row.label:SetAlpha(unseen and 1 or 0.6)
			end
			y = y - ROW_HEIGHT
		end
		rowCount = #entries
		for i = rowCount + 1, #rows do
			rows[i]:Hide()
		end
		for i = headerCount + 1, #headers do
			headers[i]:Hide()
		end
		parent:SetHeight(-y + 10)
		Cull()
	end

	markAll:SetScript("OnClick", function()
		GUI.MarkAllSeen()
		parent.KKUI_Refresh()
		if GUI.UpdateNav then
			GUI.UpdateNav()
		end
		if GUI.HideBadges then
			GUI.HideBadges()
		end
	end)

	parent.KKUI_Refresh()
end
