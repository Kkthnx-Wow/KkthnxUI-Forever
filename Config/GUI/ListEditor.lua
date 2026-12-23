--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Config/GUI/ListEditor.lua
	Purpose:
		A list setting (spell IDs, NPC IDs or plain words) shown as one button on
		its page, with the entry count, that opens the side flyout to edit it. The
		setting itself is comma separated text.

		Control fields, besides the usual label, path, tooltip, dependsOn, apply:
		entry   "spell", "npc", "word", "item" or "itemid"
		name    flyout key, unique per list
		help    one line at the top of the flyout
		pick    for spells: a button that adds one of the buffs on you
		page    builds another page than the one here, see AuraWatchEditor.lua
		get/set optional, read and write the text somewhere other than a config
		        path (the restock list is kept per character, not per profile)

		An "item" entry carries an amount and is stored as "itemID:count". Adding
		it again changes the amount. An "itemid" entry has no amount.
-----------------------------------------------------------------------------]]

local K, L = KkthnxUI[1], KkthnxUI[3]

local GUI = K.GUI

local CreateFrame = CreateFrame
local C_Timer = C_Timer
local SetPortraitTextureFromCreatureDisplayID = _G.SetPortraitTextureFromCreatureDisplayID
local next = next
local UnitGUID = UnitGUID
local UnitName = UnitName
local C_Spell = C_Spell
local Spell = _G.Spell
local C_Item = C_Item
local Item = _G.Item
local GetCursorInfo = GetCursorInfo
local ClearCursor = ClearCursor
local IsSecret = K.IsSecret
local ipairs = ipairs
local tonumber = tonumber
local tostring = tostring
local tconcat = table.concat
local strmatch = string.match
local strlower = K.Lower
local format = string.format
local gmatch = string.gmatch

local WIDTH = 268
-- Tall enough that the remove buttons of two rows do not touch.
local ROW_HEIGHT = 26
local ICON_SIZE = 20
local GAP = 6
local QUESTION_ICON = 134400

-- Stored text

-- Entries keep their order, without repeats. IDs are numbers, items are "id:count"
-- strings and the ID alone decides a repeat. Words keep their case, but repeat
-- checks ignore it.
local MAX_ITEM_COUNT = 1000

local function ItemParts(value)
	local id, count = strmatch(tostring(value), "^(%d+):(%d+)$")
	return tonumber(id), tonumber(count)
end

local function Parse(text, entry)
	local list, seen = {}, {}
	text = type(text) == "string" and text or ""
	if entry == "item" then
		for id, count in gmatch(text, "(%d+)%s*:%s*(%d+)") do
			id, count = tonumber(id), tonumber(count)
			if id and id > 0 and count and count > 0 then
				count = math.min(count, MAX_ITEM_COUNT)
				local value = id .. ":" .. count
				if seen[id] then
					list[seen[id]] = value
				else
					list[#list + 1] = value
					seen[id] = #list
				end
			end
		end
	elseif entry == "word" then
		for word in gmatch(text, "[^,]+") do
			word = strmatch(word, "^%s*(.-)%s*$")
			local key = strlower(word)
			if word ~= "" and not seen[key] then
				seen[key] = true
				list[#list + 1] = word
			end
		end
	else
		for id in gmatch(text, "%d+") do
			id = tonumber(id)
			if id and id > 0 and not seen[id] then
				seen[id] = true
				list[#list + 1] = id
			end
		end
	end
	return list
end

local function Join(list)
	local out = {}
	for i, value in ipairs(list) do
		out[i] = tostring(value)
	end
	return tconcat(out, ", ")
end

local function ReadText(control)
	if control.get then
		return control.get()
	end
	return GUI.GetValue(control.path)
end

function GUI.CountEntries(text, entry)
	if entry == "watch" then
		return #K.ReadAuraWatch(text)
	end
	return #Parse(text, entry)
end

local function Count(control)
	return GUI.CountEntries(ReadText(control), control.entry)
end

-- Names and icons

-- Spells the client has not loaded yet are asked for once, and the list redraws
-- when they arrive.
local requested = {}

function GUI.SpellLabel(id, onLoaded)
	if not K.IsSpellID(id) or (C_Spell.DoesSpellExist and not C_Spell.DoesSpellExist(id)) then
		return nil, QUESTION_ICON
	end
	local info = C_Spell.GetSpellInfo(id)
	local name = info and info.name
	if not IsSecret(name) and name and name ~= "" then
		return name, info.iconID or QUESTION_ICON
	end
	if not requested[id] and Spell and onLoaded then
		requested[id] = true
		Spell:CreateFromSpellID(id):ContinueOnSpellLoad(onLoaded)
	end
	return nil, QUESTION_ICON
end

local SpellLabel = GUI.SpellLabel

-- The game hides your buffs from addons during a fight.
local MENU_HEIGHT = 480

function GUI.OpenBuffMenu(owner, onPick)
	if not (MenuUtil and MenuUtil.CreateContextMenu) or K.MenuBlocked() then
		return
	end
	local buffs, seen = {}, {}
	for index = 1, 40 do
		local data = K.GetAuraData("player", index, "HELPFUL")
		if not data then
			break
		end
		local id, name = data.spellId, data.name
		if not (IsSecret(id) or IsSecret(name)) and id and name and not seen[name] then
			seen[name] = true
			buffs[#buffs + 1] = { id = id, name = name, icon = data.icon }
		end
	end
	table.sort(buffs, function(a, b)
		return a.name < b.name
	end)
	MenuUtil.CreateContextMenu(owner, function(_, root)
		root:SetScrollMode(MENU_HEIGHT)
		root:CreateTitle(L["Your Buffs"])
		if #buffs == 0 then
			root:CreateButton(K.AurasSecret() and L["The game hides your buffs from addons right now."] or L["You have no buffs."]):SetEnabled(false)
		end
		for _, buff in ipairs(buffs) do
			local icon = not IsSecret(buff.icon) and buff.icon or QUESTION_ICON
			root:CreateButton(format("|T%s:16:16:0:0:64:64:5:59:5:59|t %s", icon, buff.name), function()
				onPick(buff.id)
			end)
		end
	end)
end

-- The game has no lookup from an NPC ID to its name, so names are kept from when an
-- NPC is added by targeting it or from /kk questblock.
local function NPCNames()
	KkthnxUIDB.npcNames = KkthnxUIDB.npcNames or {}
	return KkthnxUIDB.npcNames
end

function K.RememberNPCName(id, name)
	if id and type(name) == "string" and not IsSecret(name) and name ~= "" then
		NPCNames()[id] = name
	end
end

function K.GetNPCName(id)
	return NPCNames()[id]
end

-- The game draws a 2D portrait from a creature display ID, and has no lookup from
-- an NPC ID to that. A unit (your target, the NPC you talk to) gives it at once. A
-- typed ID is loaded into a hidden model and read a moment later, one at a time. It
-- stays without a portrait if the client does not know it.
local function NPCDisplays()
	KkthnxUIDB.npcDisplay = KkthnxUIDB.npcDisplay or {}
	return KkthnxUIDB.npcDisplay
end

local probe
local function Probe()
	if not probe then
		probe = CreateFrame("PlayerModel", nil, UIParent)
		probe:SetSize(1, 1)
		probe:SetPoint("BOTTOMLEFT")
		probe:SetAlpha(0)
	end
	return probe
end

local function ReadDisplay()
	local display = Probe():GetDisplayInfo()
	if type(display) == "number" and not IsSecret(display) and display > 0 then
		return display
	end
end

function K.RememberNPCDisplay(id, unit)
	if not id then
		return
	end
	local model = Probe()
	model:ClearModel()
	model:SetUnit(unit)
	local display = ReadDisplay()
	if display then
		NPCDisplays()[id] = display
	end
end

local pendingDisplay, waiting = {}, false
local function LookUpDisplays(onFound)
	if waiting then
		return
	end
	local id = next(pendingDisplay)
	if not id then
		return
	end
	pendingDisplay[id] = nil
	waiting = true
	local model = Probe()
	model:ClearModel()
	model:SetCreature(id)
	C_Timer.After(0.5, function()
		waiting = false
		local display = ReadDisplay()
		if display then
			NPCDisplays()[id] = display
			onFound()
		end
		LookUpDisplays(onFound)
	end)
end

-- Tried once per NPC per session, not on every redraw.
local tried = {}
local function NPCPortrait(id, onFound)
	local display = NPCDisplays()[id]
	if display then
		return display
	end
	if not tried[id] then
		tried[id] = true
		pendingDisplay[id] = true
		LookUpDisplays(onFound)
	end
end

local function TargetNPC()
	local guid = UnitGUID("target")
	if IsSecret(guid) or not guid then
		return nil
	end
	local unitType, id = strmatch(guid, "^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)")
	if unitType ~= "Creature" and unitType ~= "Vehicle" then
		return nil
	end
	return tonumber(id), UnitName("target")
end

K.GetTargetNPC = TargetNPC

-- The client knows an item's icon at once, but its name only once the item is
-- cached. A missing one is asked for and the list redraws.
local itemRequested = {}

local function ItemLabel(id, onLoaded)
	local itemID, _, _, _, icon = C_Item.GetItemInfoInstant(id or 0)
	if not itemID then
		return nil, nil
	end
	local name = C_Item.GetItemNameByID(itemID)
	if not IsSecret(name) and name and name ~= "" then
		return name, icon
	end
	if not itemRequested[itemID] and Item and onLoaded then
		itemRequested[itemID] = true
		Item:CreateFromItemID(itemID):ContinueOnItemLoad(onLoaded)
	end
	return nil, icon or QUESTION_ICON
end

-- A missing name reads as the ID alone.
local function Describe(entry, value, onLoaded)
	if entry == "spell" then
		return SpellLabel(value, onLoaded)
	elseif entry == "item" then
		return ItemLabel((ItemParts(value)), onLoaded)
	elseif entry == "itemid" then
		return ItemLabel(value, onLoaded)
	elseif entry == "npc" then
		return NPCNames()[value], nil
	end
	return value, nil
end

-- Buttons and boxes

local MakeButton = K.CreateButton

local function MakeText(parent, size, color)
	local text = parent:CreateFontString(nil, "OVERLAY")
	K.SetFont(text, size)
	if color then
		text:SetTextColor(color[1], color[2], color[3])
	end
	text:SetJustifyH("LEFT")
	text:SetWordWrap(false)
	return text
end

local function BuildPage(parent, control, onChanged)
	local entry = control.entry
	local numeric = entry ~= "word"

	local help = parent:CreateFontString(nil, "OVERLAY")
	K.SetFont(help, 12)
	help:SetTextColor(K.Colors.muted[1], K.Colors.muted[2], K.Colors.muted[3])
	help:SetJustifyH("LEFT")
	help:SetWidth(WIDTH)
	help:SetPoint("TOPLEFT", 6, -8)
	help:SetText(control.help or "")

	local function MakeEdit(width)
		local box = CreateFrame("EditBox", nil, parent)
		box:SetSize(width, 22)
		box:SetAutoFocus(false)
		box:SetFontObject("ChatFontNormal")
		box:SetTextInsets(6, 6, 0, 0)
		K.SkinEditBox(box)
		return box
	end

	-- Two kinds of list have a second button behind Add.
	local second = entry == "npc" or control.pick
	local edit = MakeEdit(second and 102 or entry == "item" and 122 or 192)
	edit:SetPoint("TOPLEFT", help, "BOTTOMLEFT", 0, -12)
	edit:SetNumeric(numeric)
	-- Long numbers save as 1.2e+14 and split into bogus IDs when read back.
	if numeric then
		edit:SetMaxLetters(10)
	end

	local amount
	if entry == "item" then
		amount = MakeEdit(64)
		amount:SetPoint("LEFT", edit, "RIGHT", GAP, 0)
		amount:SetNumeric(true)
		amount:SetMaxLetters(4)
		amount:SetText(tostring(control.defaultCount or 20))
	end

	local add = MakeButton(parent, L["Add"], second and 62 or 70)
	add:SetPoint("LEFT", amount or edit, "RIGHT", GAP, 0)

	local target
	if second then
		target = MakeButton(parent, control.pick and L["Your Buffs"] or L["Add Target"], 92)
		target:SetPoint("LEFT", add, "RIGHT", GAP, 0)
	end
	-- Labels that widened the buttons take the room from the box.
	local grown = add:GetWidth() - (second and 62 or 70) + (target and target:GetWidth() - 92 or 0)
	if grown > 0 then
		edit:SetWidth(math.max(60, edit:GetWidth() - grown))
	end

	local previewIcon = parent:CreateTexture(nil, "ARTWORK")
	previewIcon:SetSize(16, 16)
	previewIcon:SetPoint("TOPLEFT", edit, "BOTTOMLEFT", 0, -6)
	previewIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	previewIcon:Hide()
	local preview = MakeText(parent, 11, K.Colors.muted)
	preview:SetPoint("LEFT", previewIcon, "RIGHT", 6, 0)
	preview:SetWidth(WIDTH - 22)

	local empty = MakeText(parent, 12, K.Colors.muted)
	empty:SetWordWrap(true)
	empty:SetWidth(WIDTH)
	empty:SetText(L["Nothing in the list yet."])

	local listTop = -(8 + (help:GetStringHeight() or 12) + 12 + 22 + 28)
	empty:SetPoint("TOPLEFT", 6, listTop)

	local rows = {}
	local Refresh

	local function Store(list)
		local text = Join(list)
		if control.set then
			control.set(text)
		else
			GUI.ApplyChange(control, text)
		end
		onChanged()
		Refresh()
	end

	-- The same ID, the same item whatever its amount, or the same word in any case.
	local function Same(a, b)
		if entry == "item" then
			return ItemParts(a) == ItemParts(b)
		elseif entry == "word" then
			return strlower(a) == strlower(b)
		end
		return a == b
	end

	local function Remove(value)
		local list = Parse(ReadText(control), entry)
		for i = #list, 1, -1 do
			local same = Same(list[i], value)
			if same then
				table.remove(list, i)
			end
		end
		Store(list)
	end

	-- Rows are reused, so redrawing does not leave frames behind.
	local function GetRow(i)
		local row = rows[i]
		if row then
			return row
		end
		row = CreateFrame("Frame", nil, parent)
		row:SetSize(WIDTH, ROW_HEIGHT)
		row:SetPoint("TOPLEFT", 6, listTop - (i - 1) * ROW_HEIGHT)

		local icon = row:CreateTexture(nil, "ARTWORK")
		icon:SetSize(ICON_SIZE, ICON_SIZE)
		icon:SetPoint("LEFT")
		icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		row.icon = icon

		-- NPCs have no icon, so the row shows the creature's portrait on a dark
		-- square, empty if the client cannot draw it.
		if entry == "npc" then
			local plate = CreateFrame("Frame", nil, row)
			plate:SetSize(ICON_SIZE, ICON_SIZE)
			plate:SetPoint("LEFT")
			K.CreateBackground(plate, K.Colors.bg[1], K.Colors.bg[2], K.Colors.bg[3], 0.9)
			K.CreateBorder(plate)
			local portrait = plate:CreateTexture(nil, "ARTWORK")
			portrait:SetPoint("TOPLEFT", 1, -1)
			portrait:SetPoint("BOTTOMRIGHT", -1, 1)
			row.plate, row.portrait = plate, portrait
		end

		local remove = CreateFrame("Button", nil, row, "UIPanelCloseButton")
		K.SkinCloseButton(remove)
		remove:SetSize(20, 20)
		remove:SetPoint("RIGHT")
		remove:SetScript("OnClick", function()
			Remove(row.value)
		end)
		row.remove = remove

		local id = MakeText(row, 11, K.Colors.muted)
		id:SetPoint("RIGHT", remove, "LEFT", -6, 0)
		id:SetJustifyH("RIGHT")
		row.id = id

		local name = MakeText(row, 12)
		name:SetPoint("LEFT", icon, "RIGHT", 6, 0)
		name:SetPoint("RIGHT", id, "LEFT", -6, 0)
		row.name = name

		rows[i] = row
		return row
	end

	Refresh = function()
		local list = Parse(ReadText(control), entry)
		for i, value in ipairs(list) do
			local row = GetRow(i)
			row.value = value
			local name, icon = Describe(entry, value, Refresh)
			row.icon:SetShown(icon ~= nil)
			if icon then
				row.icon:SetTexture(icon)
			end
			if row.portrait then
				local display = NPCPortrait(value, Refresh)
				if display then
					SetPortraitTextureFromCreatureDisplayID(row.portrait, display)
				end
				row.portrait:SetShown(display ~= nil)
			end
			local lead = row.plate or (icon and row.icon)
			row.name:ClearAllPoints()
			if lead then
				row.name:SetPoint("LEFT", lead, "RIGHT", GAP, 0)
			else
				row.name:SetPoint("LEFT", row, "LEFT", 2, 0)
			end
			row.name:SetPoint("RIGHT", row.id, "LEFT", -6, 0)
			if entry == "item" then
				local id, count = ItemParts(value)
				row.name:SetText(name or format("%s %d", L["Item"], id or 0))
				row.id:SetText("x" .. (count or 0))
			elseif entry == "itemid" then
				row.name:SetText(name or format("%s %d", L["Item"], value))
				row.id:SetText(value)
			elseif numeric then
				row.name:SetText(name or (entry == "npc" and L["Unknown NPC"] or L["Unknown spell"]))
				row.id:SetText(value)
			else
				row.name:SetText(value)
				row.id:SetText("")
			end
			row:Show()
		end
		for i = #list + 1, #rows do
			rows[i]:Hide()
		end
		empty:SetShown(#list == 0)
		parent:SetHeight(-listTop + math.max(#list, 1) * ROW_HEIGHT + 12)
	end

	local function ShowPreview(text, icon, warn)
		local color = warn and K.Colors.warning or K.Colors.muted
		preview:SetTextColor(color[1], color[2], color[3])
		preview:SetText(text or "")
		previewIcon:SetShown(icon ~= nil)
		if icon then
			previewIcon:SetTexture(icon)
		end
	end

	local function UpdatePreview()
		local text = edit:GetText() or ""
		if text == "" then
			ShowPreview("")
			return
		end
		if entry == "spell" then
			local id = tonumber(text)
			local name, icon = SpellLabel(id, UpdatePreview)
			if name then
				ShowPreview(name, icon)
			else
				ShowPreview(L["No spell with that ID."], nil, true)
			end
		elseif entry == "item" or entry == "itemid" then
			local id = tonumber(text)
			local name, icon = ItemLabel(id, UpdatePreview)
			if name or icon then
				ShowPreview(name or format("%s %d", L["Item"], id), icon)
			else
				ShowPreview(L["No item with that ID."], nil, true)
			end
		elseif entry == "npc" then
			local known = NPCNames()[tonumber(text)]
			ShowPreview(known or L["Any NPC ID works. Its name shows once you add it by targeting."])
		else
			ShowPreview("")
		end
	end

	local function Add(value, name)
		if value == nil or value == "" then
			return
		end
		-- A spell the client has not loaded yet still exists, it only lacks a name.
		if entry == "spell" and not (K.IsSpellID(value) and C_Spell.DoesSpellExist and C_Spell.DoesSpellExist(value) or SpellLabel(value)) then
			ShowPreview(L["No spell with that ID."], nil, true)
			return
		end
		local itemID = entry == "item" and (ItemParts(value) or 0) or entry == "itemid" and value
		if itemID and not (C_Item.GetItemInfoInstant(itemID)) then
			ShowPreview(L["No item with that ID."], nil, true)
			return
		end
		if entry == "npc" and name then
			K.RememberNPCName(value, name)
			K.RememberNPCDisplay(value, "target")
		end
		local list = Parse(ReadText(control), entry)
		for _, other in ipairs(entry ~= "item" and list or {}) do
			if Same(other, value) then
				ShowPreview(L["Already in the list."], nil, true)
				return
			end
		end
		list[#list + 1] = value
		-- Parsed again to drop a repeat. An item already listed keeps its place and
		-- takes the new amount.
		Store(Parse(Join(list), entry))
		edit:SetText("")
		ShowPreview("")
	end

	local function AddTyped()
		local text = strmatch(edit:GetText() or "", "^%s*(.-)%s*$")
		if entry == "item" then
			local id, count = tonumber(text), tonumber(amount:GetText())
			if not (count and count > 0) then
				ShowPreview(L["Enter how many to keep."], nil, true)
				return
			end
			Add(id and (id .. ":" .. math.min(count, MAX_ITEM_COUNT)))
		else
			Add(numeric and tonumber(text) or text)
		end
		edit:ClearFocus()
		if amount then
			amount:ClearFocus()
		end
	end

	add:SetScript("OnClick", AddTyped)
	edit:SetScript("OnEnterPressed", AddTyped)
	edit:SetScript("OnEscapePressed", edit.ClearFocus)
	if amount then
		amount:SetScript("OnEnterPressed", AddTyped)
		amount:SetScript("OnEscapePressed", amount.ClearFocus)
		edit:SetScript("OnTabPressed", function()
			amount:SetFocus()
		end)
		amount:SetScript("OnTabPressed", function()
			edit:SetFocus()
		end)
	end
	if entry == "item" or entry == "itemid" then
		local function TakeCursorItem()
			local kind, itemID = GetCursorInfo()
			if kind == "item" and itemID then
				ClearCursor()
				edit:SetText(tostring(itemID));
				(amount or edit):SetFocus()
			end
		end
		edit:SetScript("OnReceiveDrag", TakeCursorItem)
		edit:HookScript("OnMouseDown", TakeCursorItem)
	end
	edit:HookScript("OnTextChanged", UpdatePreview)
	if target then
		target:SetScript("OnClick", function(self)
			if control.pick then
				GUI.OpenBuffMenu(self, Add)
				return
			end
			local id, name = TargetNPC()
			if not id then
				ShowPreview(L["Target an NPC first."], nil, true)
				return
			end
			Add(id, name)
		end)
	end

	-- /kk questblock and a profile switch can change the list while it is closed.
	parent:GetParent():GetParent():HookScript("OnShow", Refresh)
	Refresh()
	return Refresh
end

-- Page row

local COG_SIZE = 16
local COG_Y = 0
local COG_COLORS = { hover = K.Colors.accent, pressed = K.Colors.accent, disabled = K.Colors.disabled }

-- The cog at rest, for the window's key to the row marks.
function GUI.SetCogIcon(tex)
	GUI.SetIcon(tex, "gear", COG_SIZE, K.Colors.muted)
end

local function CountText(control)
	local count = Count(control)
	if count == 0 then
		return L["Empty"]
	end
	return count == 1 and L["1 entry"] or format(L["%d entries"], count)
end

-- The whole row opens the list, so it is an easy target.
function GUI.CreateListButton(parent, control)
	local row = CreateFrame("Button", nil, parent)
	row:SetSize(control.width or 260, 26)

	local label = row:CreateFontString(nil, "OVERLAY")
	K.SetFont(label, 12)
	label:SetPoint("LEFT", row, "LEFT", 0, 0)
	label:SetText(control.label)

	local count = row:CreateFontString(nil, "OVERLAY")
	K.SetFont(count, 11)
	count:SetTextColor(K.Colors.muted[1], K.Colors.muted[2], K.Colors.muted[3])
	count:SetPoint("LEFT", label, "RIGHT", 6, 0)

	local hover = row:CreateTexture(nil, "BACKGROUND")
	hover:SetPoint("TOPLEFT", row, "TOPLEFT", -6, 0)
	hover:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 0)
	hover:SetColorTexture(K.Colors.raised[1], K.Colors.raised[2], K.Colors.raised[3], 0.6)
	hover:Hide()

	local cog = row:CreateTexture(nil, "ARTWORK")
	cog:SetPoint("LEFT", count, "RIGHT", 6, COG_Y)
	GUI.SetCogIcon(cog)

	local function CogState(state)
		local color = COG_COLORS[state] or K.Colors.muted
		cog:SetVertexColor(color[1], color[2], color[3])
		hover:SetShown(state == "hover" or state == "pressed")
	end
	CogState()

	local function UpdateText()
		count:SetText(CountText(control))
	end
	UpdateText()

	row:SetScript("OnEnter", function(self)
		if self:IsEnabled() then
			CogState("hover")
		end
	end)
	row:SetScript("OnLeave", function(self)
		CogState(not self:IsEnabled() and "disabled" or nil)
	end)
	row:SetScript("OnMouseDown", function(self)
		if self:IsEnabled() then
			CogState("pressed")
		end
	end)
	row:SetScript("OnMouseUp", function(self)
		if not self:IsEnabled() then
			CogState("disabled")
		else
			CogState(self:IsMouseOver() and "hover" or nil)
		end
	end)

	-- The flyout once it has been opened, and its redraw.
	local flyout, redraw
	row:SetScript("OnClick", function(_, button)
		-- Right click is the reset, hooked on by AttachTooltip below.
		if button ~= "LeftButton" then
			return
		end
		local extra = GUI.CreateExtraGUI(control.name, control.label, function(child)
			redraw = (control.page or BuildPage)(child, control, UpdateText)
		end)
		flyout = extra
		if extra:IsShown() then
			extra:Hide()
		else
			GUI.HideExtras(extra)
			extra:Show()
			-- The list opens where the row's tooltip stands.
			GameTooltip:Hide()
		end
	end)
	row:SetScript("OnShow", UpdateText)

	-- A reset or an undo redraws the open list too.
	GUI.AttachTooltip(row, control, function()
		UpdateText()
		if redraw and flyout and flyout:IsShown() then
			redraw()
		end
	end)
	-- The tooltip names the setting the row needs, so it has to work while
	-- disabled.
	row:SetMotionScriptsWhileDisabled(true)
	row.KKUI_LockAnchor = cog
	row.KKUI_SetEnabled = function(enabled)
		row:SetEnabled(enabled)
		local alpha = enabled and 1 or 0.4
		label:SetAlpha(alpha)
		count:SetAlpha(alpha)
		cog:SetAlpha(alpha)
		CogState(not enabled and "disabled" or nil)
		-- An open list would stay editable while its feature is off.
		if not enabled and flyout then
			flyout:Hide()
		end
	end
	GUI.RegisterDependent(row, control)
	row.height = 30
	return row
end

GUI.Builders.list = GUI.CreateListButton
