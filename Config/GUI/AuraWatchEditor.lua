--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Config/GUI/AuraWatchEditor.lua
	Purpose:
		The page behind the Aura Watch Spells row: which buffs light a dot on the
		party and raid frames, where, in which color, and whether only your own
		count. ListEditor.lua opens it and gives it the reset and the undo.
		Modules/UnitFrames/AuraWatchList.lua describes the text it saves.
-----------------------------------------------------------------------------]]

local K, L = KkthnxUI[1], KkthnxUI[3]

local GUI = K.GUI

local CreateFrame = CreateFrame
local GameTooltip = GameTooltip
local ipairs = ipairs
local tonumber = tonumber
local tremove = table.remove
local format = string.format
local max = math.max

local WIDTH = 268
local ROW_HEIGHT = 26
local GAP = 6
local DOT = 6

local PLACE_NAMES = {
	TOPLEFT = L["Top Left"],
	TOPRIGHT = L["Top Right"],
	BOTTOMLEFT = L["Bottom Left"],
	BOTTOMRIGHT = L["Bottom Right"],
	CENTER = L["Center"],
}
-- A new entry gets the first color nobody has yet.
local COLORS = { { 0.3, 1, 0.3 }, { 1, 0.82, 0.2 }, { 0.3, 0.8, 1 }, { 1, 0.4, 0.8 }, { 1, 0.5, 0.2 }, { 1, 1, 1 } }

local function SameColor(a, b)
	return K.Round(a[1] * 255) == K.Round(b[1] * 255) and K.Round(a[2] * 255) == K.Round(b[2] * 255) and K.Round(a[3] * 255) == K.Round(b[3] * 255)
end

local function FreePlace(list)
	local used = {}
	for _, entry in ipairs(list) do
		used[entry.corner] = true
	end
	for _, place in ipairs(K.AURA_WATCH_PLACES) do
		if not used[place] then
			return place
		end
	end
	return "CENTER"
end

local function FreeColor(list)
	for _, color in ipairs(COLORS) do
		local taken = false
		for _, entry in ipairs(list) do
			taken = taken or SameColor(entry.color, color)
		end
		if not taken then
			return { color[1], color[2], color[3] }
		end
	end
	return { 1, 1, 1 }
end

local function NewText(parent, size, color)
	local text = parent:CreateFontString(nil, "OVERLAY")
	K.SetFont(text, size)
	if color then
		text:SetTextColor(color[1], color[2], color[3])
	end
	text:SetJustifyH("LEFT")
	return text
end

function GUI.BuildAuraWatchPage(parent, control, onChanged)
	local help = NewText(parent, 12, K.Colors.muted)
	help:SetWidth(WIDTH)
	help:SetPoint("TOPLEFT", 6, -8)
	help:SetText(control.help)

	local add = K.CreateButton(parent, L["Add"], 62)
	local pick = K.CreateButton(parent, L["Your Buffs"], 92)
	local edit = CreateFrame("EditBox", nil, parent)
	edit:SetSize(max(60, WIDTH - add:GetWidth() - pick:GetWidth() - 2 * GAP), 22)
	edit:SetPoint("TOPLEFT", help, "BOTTOMLEFT", 0, -12)
	edit:SetAutoFocus(false)
	edit:SetFontObject("ChatFontNormal")
	edit:SetTextInsets(6, 6, 0, 0)
	edit:SetNumeric(true)
	edit:SetMaxLetters(10)
	K.SkinEditBox(edit)
	add:SetPoint("LEFT", edit, "RIGHT", GAP, 0)
	pick:SetPoint("LEFT", add, "RIGHT", GAP, 0)

	local status = NewText(parent, 11, K.Colors.muted)
	status:SetPoint("TOPLEFT", edit, "BOTTOMLEFT", 0, -GAP)
	status:SetWidth(WIDTH)
	status:SetWordWrap(false)

	local listTop = -(8 + (help:GetStringHeight() or 12) + 12 + 22 + 28)
	local empty = NewText(parent, 12, K.Colors.muted)
	empty:SetPoint("TOPLEFT", 6, listTop)
	empty:SetWidth(WIDTH)
	empty:SetText(L["Nothing in the list yet."])

	local function Say(text, warn)
		local color = warn and K.Colors.warning or K.Colors.muted
		status:SetTextColor(color[1], color[2], color[3])
		status:SetText(text or "")
	end

	local Refresh

	local function Read()
		return K.ReadAuraWatch(GUI.GetValue(control.path))
	end

	-- Read again for every change, because undo, a reset and another profile can
	-- replace the list while the page is open.
	local function Change(id, change, noUndo)
		local list = Read()
		for index, entry in ipairs(list) do
			if entry.id == id then
				change(entry, list, index)
				break
			end
		end
		GUI.ApplyChange(control, K.WriteAuraWatch(list), noUndo)
		onChanged()
		Refresh()
	end

	local function Add(id)
		if not K.IsSpellID(id) or not C_Spell.DoesSpellExist(id) then
			Say(L["No spell with that ID."], true)
			return
		end
		local list = Read()
		-- Your own spell counts from you, somebody else's from anyone.
		local key, known = K.KnownAuraWatch(id)
		local mine = C_SpellBook.IsSpellKnown(id)
		if known and (K.AuraWatchList[K.Class] or {})[key] then
			mine = known.mine
		end
		local entry = K.NewAuraWatch(id, FreePlace(list), FreeColor(list), mine and true or nil)
		for _, other in ipairs(list) do
			-- Another rank has the same name.
			if other.id == entry.id or C_Spell.GetSpellName(other.id) == C_Spell.GetSpellName(entry.id) then
				Say(L["Already in the list."], true)
				return
			end
		end
		if #list >= K.AURA_WATCH_MAX then
			Say(L["The list is full."], true)
			return
		end
		list[#list + 1] = entry
		GUI.ApplyChange(control, K.WriteAuraWatch(list))
		edit:SetText("")
		Say("")
		onChanged()
		Refresh()
	end

	local function AddTyped()
		if edit:GetText() ~= "" then
			Add(tonumber(edit:GetText()))
		end
		edit:ClearFocus()
	end
	add:SetScript("OnClick", AddTyped)
	edit:SetScript("OnEnterPressed", AddTyped)
	edit:SetScript("OnEscapePressed", edit.ClearFocus)
	local function ShowTyped()
		local id = tonumber(edit:GetText())
		local name = id and GUI.SpellLabel(id, ShowTyped)
		Say(id and (name or L["No spell with that ID."]) or "", id and not name)
	end
	edit:SetScript("OnTextChanged", function(_, byPlayer)
		if byPlayer then
			ShowTyped()
		end
	end)
	pick:SetScript("OnClick", function(self)
		GUI.OpenBuffMenu(self, Add)
	end)

	local function OpenPlaceMenu(owner, id)
		if not (MenuUtil and MenuUtil.CreateContextMenu) or K.MenuBlocked() then
			return
		end
		GameTooltip:Hide()
		local function Entry()
			for _, entry in ipairs(Read()) do
				if entry.id == id then
					return entry
				end
			end
		end
		MenuUtil.CreateContextMenu(owner, function(_, root)
			root:CreateTitle(L["Place"])
			local used = {}
			for _, entry in ipairs(Read()) do
				used[entry.corner] = used[entry.corner] or entry.id ~= id
			end
			for _, place in ipairs(K.AURA_WATCH_PLACES) do
				local name = PLACE_NAMES[place]
				root:CreateRadio(used[place] and format(L["%s (in use)"], name) or name, function()
					local entry = Entry()
					return entry and entry.corner == place
				end, function()
					Change(id, function(entry)
						entry.corner = place
					end)
				end)
			end
			root:CreateDivider()
			root:CreateCheckbox(L["Only Your Own"], function()
				local entry = Entry()
				return entry and entry.mine and true or false
			end, function()
				Change(id, function(entry)
					entry.mine = not entry.mine
				end)
			end)
		end)
	end

	local function PickColor(id, color)
		if not ColorPickerFrame.SetupColorPickerAndShow then
			return
		end
		local start, last = { color[1], color[2], color[3] }, color
		local opened = GUI.BeginEdit()
		local function Set(value, noUndo)
			Change(id, function(entry)
				entry.color = value
			end, noUndo)
		end
		ColorPickerFrame:SetupColorPickerAndShow({
			r = start[1],
			g = start[2],
			b = start[3],
			hasOpacity = false,
			-- Called on every move, and once with the color it started from.
			swatchFunc = function()
				local r, g, b = ColorPickerFrame:GetColorRGB()
				local value = { r, g, b }
				if not SameColor(value, last) then
					-- One drag is one step to undo.
					local isMoving = last ~= color
					last = value
					Set(value, isMoving)
				end
			end,
			cancelFunc = function()
				if last ~= color then
					GUI.CancelEdit(control, opened)
					Set(start, true)
				end
			end,
		})
	end

	local rows = {}
	local function GetRow(index)
		local row = rows[index]
		if row then
			return row
		end
		row = CreateFrame("Frame", nil, parent)
		row:SetSize(WIDTH, ROW_HEIGHT)
		row:SetPoint("TOPLEFT", 6, listTop - (index - 1) * ROW_HEIGHT)

		row.icon = row:CreateTexture(nil, "ARTWORK")
		row.icon:SetSize(20, 20)
		row.icon:SetPoint("LEFT")
		row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

		row.remove = CreateFrame("Button", nil, row, "UIPanelCloseButton")
		K.SkinCloseButton(row.remove)
		row.remove:SetSize(20, 20)
		row.remove:SetPoint("RIGHT")
		row.remove:SetScript("OnClick", function()
			Change(row.id, function(_, list, at)
				tremove(list, at)
			end)
		end)

		local place = CreateFrame("Button", nil, row)
		place:SetSize(30, 20)
		place:SetPoint("RIGHT", row.remove, "LEFT", -GAP, 0)
		K.CreateBackground(place, K.Colors.bg[1], K.Colors.bg[2], K.Colors.bg[3], 0.9)
		K.CreateBorder(place)
		K.AddBorderHover(place, K.Colors.accent[1], K.Colors.accent[2], K.Colors.accent[3], 0.6)
		row.dot = place:CreateTexture(nil, "ARTWORK")
		row.dot:SetSize(DOT, DOT)
		place:SetScript("OnClick", function(self)
			OpenPlaceMenu(self, row.id)
		end)
		place:HookScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(PLACE_NAMES[row.corner], 1, 1, 1)
			GameTooltip:AddLine(row.mine and L["Only Your Own"] or L["From anyone"])
			GameTooltip:AddLine(L["Click to change it."], K.Colors.muted[1], K.Colors.muted[2], K.Colors.muted[3])
			GameTooltip:Show()
		end)
		place:HookScript("OnLeave", function()
			GameTooltip:Hide()
		end)
		row.place = place

		local swatch = CreateFrame("Button", nil, row)
		swatch:SetSize(20, 20)
		swatch:SetPoint("RIGHT", place, "LEFT", -GAP, 0)
		K.CreateBorder(swatch)
		K.AddBorderHover(swatch, K.Colors.accent[1], K.Colors.accent[2], K.Colors.accent[3], 0.6)
		row.color = swatch:CreateTexture(nil, "ARTWORK")
		row.color:SetAllPoints()
		swatch:SetScript("OnClick", function()
			PickColor(row.id, row.value)
		end)
		swatch:HookScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(L["Color"], 1, 1, 1)
			GameTooltip:AddLine(L["Click to change it."], K.Colors.muted[1], K.Colors.muted[2], K.Colors.muted[3])
			GameTooltip:Show()
		end)
		swatch:HookScript("OnLeave", function()
			GameTooltip:Hide()
		end)
		row.swatch = swatch

		row.name = NewText(row, 12)
		row.name:SetWordWrap(false)
		row.name:SetPoint("LEFT", row.icon, "RIGHT", GAP, 0)
		row.name:SetPoint("RIGHT", swatch, "LEFT", -GAP, 0)

		-- The full name when it is too long for the row.
		row:EnableMouse(true)
		row:SetScript("OnEnter", function(self)
			if self.name:IsTruncated() then
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				GameTooltip:SetText(self.name:GetText(), 1, 1, 1)
				GameTooltip:Show()
			end
		end)
		row:SetScript("OnLeave", function()
			GameTooltip:Hide()
		end)

		rows[index] = row
		return row
	end

	function Refresh()
		local list = Read()
		for index, entry in ipairs(list) do
			local row = GetRow(index)
			row.id, row.corner, row.mine, row.value = entry.id, entry.corner, entry.mine, entry.color
			local name, icon = GUI.SpellLabel(entry.id, Refresh)
			row.name:SetText(name or L["Unknown spell"])
			row.icon:SetTexture(icon)
			row.color:SetColorTexture(entry.color[1], entry.color[2], entry.color[3])
			row.dot:SetColorTexture(entry.color[1], entry.color[2], entry.color[3])
			row.dot:ClearAllPoints()
			local left, top = entry.corner:find("LEFT") and 2 or entry.corner:find("RIGHT") and -2 or 0, entry.corner:find("TOP") and -2 or entry.corner:find("BOTTOM") and 2 or 0
			row.dot:SetPoint(entry.corner, row.place, entry.corner, left, top)
			row:Show()
		end
		for index = #list + 1, #rows do
			rows[index]:Hide()
		end
		empty:SetShown(#list == 0)
		parent:SetHeight(-listTop + max(#list, 1) * ROW_HEIGHT + 12)
	end

	parent:GetParent():GetParent():HookScript("OnShow", Refresh)
	Refresh()
	return Refresh
end
