--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Config/GUI/ListEditor.lua
	Purpose:
		A list setting (spell IDs, NPC IDs or plain words) shown as one button on
		its page, with the entry count, that opens the side flyout. The flyout
		has an entry box with a live preview, an Add button, and one row per entry
		with its icon, name, ID and a remove button.

		The setting itself stays the comma separated text it always was, so the
		modules that read it, profiles and import and export are unchanged.

		Control fields, besides the usual label, path, tooltip, dependsOn, apply:
		  entry   "spell", "npc", "word" or "item"
		  name    flyout key, unique per list
		  help    one line at the top of the flyout
		  get/set optional, read and write the text somewhere other than a config
		          path (the restock list is kept per character, not per profile)

		Item entries carry an amount and are stored as "itemID:count". Adding an
		item that is already listed changes its amount in place. An item can be
		dragged onto the entry box as well as typed by ID.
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
local strlower = string.lower
local format = string.format
local gmatch = string.gmatch

local WIDTH = 268
-- Tall enough that the remove buttons of two rows do not touch.
local ROW_HEIGHT = 26
local ICON_SIZE = 20
-- Space between bordered neighbours, the UI's gap rule.
local GAP = 6
local QUESTION_ICON = 134400 -- the game's question mark icon

-- ---------------------------------------------------------------------------
-- The stored text and the list it holds
-- ---------------------------------------------------------------------------

-- Entries in the order they were written, without repeats. IDs are numbers,
-- words keep their case but repeat checks ignore it.
-- Item entries are "id:count" strings. The ID is what makes two entries the
-- same item.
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

-- The stored text, from the control's own getter or its config path.
local function ReadText(control)
	if control.get then
		return control.get()
	end
	return GUI.GetValue(control.path)
end

local function Count(control)
	return #Parse(ReadText(control), control.entry)
end

-- ---------------------------------------------------------------------------
-- Names and icons
-- ---------------------------------------------------------------------------

-- Spells the client had not loaded yet are asked for once, and the list redraws
-- when they arrive.
local requested = {}

local function SpellLabel(id, onLoaded)
	if C_Spell.DoesSpellExist and not C_Spell.DoesSpellExist(id) then
		return nil, QUESTION_ICON
	end
	local info = C_Spell.GetSpellInfo(id)
	local name = info and info.name
	if name and not IsSecret(name) and name ~= "" then
		return name, info.iconID or QUESTION_ICON
	end
	if not requested[id] and Spell and onLoaded then
		requested[id] = true
		Spell:CreateFromSpellID(id):ContinueOnSpellLoad(onLoaded)
	end
	return nil, QUESTION_ICON
end

-- The game has no lookup from an NPC ID to its name, so names are kept from
-- when an NPC is added by targeting it or from /kk questblock.
local function NPCNames()
	KkthnxUIDB.npcNames = KkthnxUIDB.npcNames or {}
	return KkthnxUIDB.npcNames
end

function K.RememberNPCName(id, name)
	if id and type(name) == "string" and not IsSecret(name) and name ~= "" then
		NPCNames()[id] = name
	end
end

-- Portraits. The game draws a 2D portrait from a creature display ID, and
-- has no lookup from an NPC ID to that either, so it is read once from a hidden
-- model and kept with the name. A unit (your target, the NPC you talk to) gives
-- it at once. A typed ID is loaded into the model and read a moment later, one
-- at a time, and stays without a portrait if the client does not know it.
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

-- Tried once per NPC per session, so an ID the client cannot load is not asked
-- for on every redraw.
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
	if not guid or IsSecret(guid) then
		return nil
	end
	local unitType, id = strmatch(guid, "^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)")
	if unitType ~= "Creature" and unitType ~= "Vehicle" then
		return nil
	end
	return tonumber(id), UnitName("target")
end

-- An item's icon comes at once from the client's item list, its name only once
-- the item is cached, so a missing one is asked for and the list redraws.
local itemRequested = {}

local function ItemLabel(id, onLoaded)
	local itemID, _, _, _, icon = C_Item.GetItemInfoInstant(id or 0)
	if not itemID then
		return nil, nil
	end
	local name = C_Item.GetItemNameByID(itemID)
	if name and not IsSecret(name) and name ~= "" then
		return name, icon
	end
	if not itemRequested[itemID] and Item and onLoaded then
		itemRequested[itemID] = true
		Item:CreateFromItemID(itemID):ContinueOnItemLoad(onLoaded)
	end
	return nil, icon or QUESTION_ICON
end

-- Name and icon for one entry. A missing name reads as the ID alone.
local function Describe(entry, value, onLoaded)
	if entry == "spell" then
		return SpellLabel(value, onLoaded)
	elseif entry == "item" then
		return ItemLabel((ItemParts(value)), onLoaded)
	elseif entry == "npc" then
		return NPCNames()[value], nil
	end
	return value, nil
end

-- ---------------------------------------------------------------------------
-- Small pieces
-- ---------------------------------------------------------------------------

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

-- ---------------------------------------------------------------------------
-- The flyout page
-- ---------------------------------------------------------------------------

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

	-- The entry row fills the page width with an even gap between its parts.
	local edit = MakeEdit((entry == "npc" or entry == "item") and (entry == "npc" and 102 or 122) or 192)
	edit:SetPoint("TOPLEFT", help, "BOTTOMLEFT", 0, -12)
	edit:SetNumeric(numeric)
	-- Long numbers save as 1.2e+14 and split into bogus IDs when read back.
	if numeric then
		edit:SetMaxLetters(10)
	end

	-- Items take an amount beside the ID.
	local amount
	if entry == "item" then
		amount = MakeEdit(64)
		amount:SetPoint("LEFT", edit, "RIGHT", GAP, 0)
		amount:SetNumeric(true)
		amount:SetMaxLetters(4)
		amount:SetText(tostring(control.defaultCount or 20))
	end

	local add = MakeButton(parent, L["Add"], entry == "npc" and 62 or 70)
	add:SetPoint("LEFT", amount or edit, "RIGHT", GAP, 0)

	local target
	if entry == "npc" then
		target = MakeButton(parent, L["Add Target"], 92)
		target:SetPoint("LEFT", add, "RIGHT", GAP, 0)
	end

	-- What the typed entry is, or why it cannot be added.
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

	-- Two entries name the same thing: the same ID, the same word in any case,
	-- or the same item whatever its amount.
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

	-- Rows are made once and reused, so redrawing does not leave frames behind.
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

		-- NPCs have no icon, so their row shows the creature's portrait on a
		-- dark square, which stays empty if the client cannot draw it.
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
		remove:SetSize(18, 18)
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
		elseif entry == "item" then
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
		if entry == "spell" and not (C_Spell.DoesSpellExist and C_Spell.DoesSpellExist(value) or SpellLabel(value)) then
			ShowPreview(L["No spell with that ID."], nil, true)
			return
		end
		if entry == "item" and not (C_Item.GetItemInfoInstant(ItemParts(value) or 0)) then
			ShowPreview(L["No item with that ID."], nil, true)
			return
		end
		if entry == "npc" and name then
			K.RememberNPCName(value, name)
			K.RememberNPCDisplay(value, "target")
		end
		local list = Parse(ReadText(control), entry)
		list[#list + 1] = value
		-- Parse again to drop a repeat the same way a typed list would. An item
		-- already listed keeps its place and takes the new amount.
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
		-- An item dropped on the entry box fills in its ID.
		local function TakeCursorItem()
			local kind, itemID = GetCursorInfo()
			if kind == "item" and itemID then
				ClearCursor()
				edit:SetText(tostring(itemID))
				amount:SetFocus()
			end
		end
		edit:SetScript("OnReceiveDrag", TakeCursorItem)
		edit:HookScript("OnMouseDown", TakeCursorItem)
	end
	edit:HookScript("OnTextChanged", UpdatePreview)
	if target then
		target:SetScript("OnClick", function()
			local id, name = TargetNPC()
			if not id then
				ShowPreview(L["Target an NPC first."], nil, true)
				return
			end
			Add(id, name)
		end)
	end

	-- /kk questblock and a profile switch change the list while the page is
	-- built, so it redraws whenever it opens.
	parent:GetParent():GetParent():HookScript("OnShow", Refresh)
	Refresh()
end

-- ---------------------------------------------------------------------------
-- The row on the page
-- ---------------------------------------------------------------------------

-- A white settings cog, 20 by 20, tinted for each state and drawn a little
-- above the label's height. A client without it gets the gamepad menu cog,
-- which brings its own pressed and disabled art.
local COG_WHITE = "uitools-icon-settings"
local COG = "gamepad-radial-icon-gamemenu2"
local COG_DOWN = "gamepad-radial-icon-gamemenu2-down"
local COG_DISABLED = "gamepad-radial-icon-gamemenu2-disabled"
local USE_WHITE = GUI.HasAtlas(COG_WHITE)
local COG_SIZE = USE_WHITE and 16 or 22
local COG_Y = 0

-- The cog at rest, for the window's key to the row marks.
function GUI.SetCogIcon(tex)
	tex:SetSize(COG_SIZE, COG_SIZE)
	tex:SetAtlas(USE_WHITE and COG_WHITE or COG)
	local c = K.Colors.muted
	tex:SetVertexColor(c[1], c[2], c[3])
end

local function CountText(control)
	local count = Count(control)
	if count == 0 then
		return L["Empty"]
	end
	return count == 1 and L["1 entry"] or format(L["%d entries"], count)
end

-- One row with the setting's name, how many entries it holds, and a cog. The
-- whole row opens the list, so it is an easy target, and the cog lights while
-- the pointer is on it.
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
	count:SetPoint("LEFT", label, "RIGHT", 8, 0)

	-- A faint plate behind the whole row while the pointer is on it, so it reads
	-- as one clickable thing.
	local hover = row:CreateTexture(nil, "BACKGROUND")
	hover:SetPoint("TOPLEFT", row, "TOPLEFT", -4, 0)
	hover:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 0)
	hover:SetColorTexture(K.Colors.raised[1], K.Colors.raised[2], K.Colors.raised[3], 0.6)
	hover:Hide()

	-- Quiet grey at rest, the accent on hover, the game's pressed art while held,
	-- and its disabled art when the setting it needs is off.
	local cog = row:CreateTexture(nil, "ARTWORK")
	-- Right after the count, where the eye already is, rather than out at the
	-- far edge of the row.
	cog:SetPoint("LEFT", count, "RIGHT", 4, COG_Y)
	cog:SetSize(COG_SIZE, COG_SIZE)

	local function CogState(state)
		local atlas, color = COG, K.Colors.muted
		if state == "hover" then
			color = K.Colors.accent
		elseif state == "pressed" then
			atlas, color = COG_DOWN, K.Colors.accent
		elseif state == "disabled" then
			atlas, color = COG_DISABLED, nil
		end
		if USE_WHITE then
			-- One white cog for every state. Disabled stays the quiet grey, and the
			-- row's own alpha does the fading.
			atlas = COG_WHITE
			color = color or K.Colors.muted
		end
		cog:SetAtlas(atlas)
		if color then
			cog:SetVertexColor(color[1], color[2], color[3])
		else
			cog:SetVertexColor(1, 1, 1)
		end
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

	row:SetScript("OnClick", function(_, button)
		-- Right click is the reset, hooked on by AttachTooltip below.
		if button ~= "LeftButton" then
			return
		end
		local extra = GUI.CreateExtraGUI(control.name, control.label, function(child)
			BuildPage(child, control, UpdateText)
		end)
		if extra:IsShown() then
			extra:Hide()
		else
			GUI.HideExtras(extra)
			extra:Show()
		end
	end)
	row:SetScript("OnShow", UpdateText)

	GUI.AttachTooltip(row, control, UpdateText)
	-- Greys out with the setting it needs, and still shows its tooltip while
	-- disabled so the player can read which setting that is.
	row:SetMotionScriptsWhileDisabled(true)
	row.KKUI_LockAnchor = cog
	row.KKUI_SetEnabled = function(enabled)
		row:SetEnabled(enabled)
		local alpha = enabled and 1 or 0.4
		label:SetAlpha(alpha)
		count:SetAlpha(alpha)
		cog:SetAlpha(alpha)
		CogState(not enabled and "disabled" or nil)
	end
	GUI.RegisterDependent(row, control)
	row.height = 30
	return row
end

GUI.Builders.list = GUI.CreateListButton

-- Exposed for the offline test only.
GUI.ListParse, GUI.ListJoin = Parse, Join
