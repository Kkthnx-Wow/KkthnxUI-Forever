--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Config/GUI/NameplateColors.lua
	Purpose:
		The custom nameplate colour editor. Add an npcID and a colour to paint that
		mob's health bar, for kill-first or focus targets. Drives K.NameplateColors
		through the config, with a swatch to pick the colour and a per-row remove.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local GUI = K.GUI

local max = math.max
local pairs = pairs
local tonumber = tonumber
local tsort = table.sort

local MakeButton = K.CreateButton

-- Rebuild the lookup and repaint the plates on screen.
local function ApplyColors()
	if K.BuildNameplateColors then
		K.BuildNameplateColors()
	end
	local plates = K:GetModule("Nameplates", true)
	if plates and plates.ApplySettings then
		plates:ApplySettings()
	end
end

GUI.CustomPanels = GUI.CustomPanels or {}

function GUI.CustomPanels.NameplateColors(parent)
	-- The flyout already titles the page, so the panel starts with its help line.
	local help = parent:CreateFontString(nil, "OVERLAY")
	K.SetFont(help, 12)
	help:SetTextColor(K.Colors.muted[1], K.Colors.muted[2], K.Colors.muted[3])
	help:SetPoint("TOPLEFT", 12, -8)
	-- The flyout is narrow, so long lines wrap inside it instead of running
	-- past its edge.
	local textWidth = parent:GetWidth() - 24
	help:SetWidth(textWidth)
	help:SetJustifyH("LEFT")
	help:SetText(L["Paint a mob's health bar by npcID, for kill-first or focus targets."])

	-- The colour being staged for the next Add.
	local pending = { 1, 0.2, 0.2 }

	local edit = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
	edit:SetSize(120, 22)
	edit:SetPoint("TOPLEFT", help, "BOTTOMLEFT", 6, -12)
	edit:SetAutoFocus(false)
	edit:SetNumeric(true)
	-- NPC IDs are short. A long number would save in exponent form.
	edit:SetMaxLetters(10)
	K.SkinEditBox(edit)

	-- Colour swatch that opens the picker and stores the chosen colour.
	local swatch = CreateFrame("Button", nil, parent)
	swatch:SetSize(22, 22)
	swatch:SetPoint("LEFT", edit, "RIGHT", 6, 0)
	K.CreateBorder(swatch)
	K.AddBorderHover(swatch, K.Colors.accent[1], K.Colors.accent[2], K.Colors.accent[3], 0.6)
	local swatchTex = swatch:CreateTexture(nil, "ARTWORK")
	swatchTex:SetAllPoints()
	swatchTex:SetColorTexture(pending[1], pending[2], pending[3])
	swatch:SetScript("OnClick", function()
		local function set(r, g, b)
			pending[1], pending[2], pending[3] = r, g, b
			swatchTex:SetColorTexture(r, g, b)
		end
		local function apply()
			set(ColorPickerFrame:GetColorRGB())
		end
		-- Cancel hands back the colour from before the picker opened. Reading the
		-- picker there kept the colour that was being tried.
		local function cancel(previous)
			if previous then
				set(previous.r, previous.g, previous.b)
			end
		end
		local info = {
			r = pending[1], g = pending[2], b = pending[3], hasOpacity = false,
			swatchFunc = apply,
			cancelFunc = cancel,
		}
		if ColorPickerFrame.SetupColorPickerAndShow then
			ColorPickerFrame:SetupColorPickerAndShow(info)
		end
	end)

	local add = MakeButton(parent, L["Add"], 90)
	add:SetPoint("LEFT", swatch, "RIGHT", 6, 0)

	-- Why an Add did nothing, shown under the box rather than in chat behind
	-- the window.
	local status = parent:CreateFontString(nil, "OVERLAY")
	K.SetFont(status, 11)
	status:SetTextColor(K.Colors.warning[1], K.Colors.warning[2], K.Colors.warning[3])
	status:SetPoint("TOPLEFT", edit, "BOTTOMLEFT", -6, -6)
	status:SetWidth(textWidth)
	status:SetJustifyH("LEFT")

	local empty = parent:CreateFontString(nil, "OVERLAY")
	K.SetFont(empty, 12)
	empty:SetTextColor(K.Colors.muted[1], K.Colors.muted[2], K.Colors.muted[3])
	empty:SetPoint("TOPLEFT", edit, "TOPLEFT", -6, -48)
	empty:SetWidth(textWidth)
	empty:SetJustifyH("LEFT")
	empty:SetText(L["No custom colors yet. Type an npcID above, pick a color and press Add."])

	-- Rows are made once and reused, so adding and removing colours does not
	-- leave hidden frames behind. Each row holds a 22 tall bordered button, so
	-- rows step 28 to keep those buttons 6 apart.
	local ROW_STEP = 28
	local rows = {}
	local function GetRow(i)
		local row = rows[i]
		if row then
			return row
		end
		row = CreateFrame("Frame", nil, parent)
		row:SetSize(textWidth, 22)
		row:SetPoint("TOPLEFT", edit, "TOPLEFT", -6, -48 - (i - 1) * ROW_STEP)

		row.box = row:CreateTexture(nil, "ARTWORK")
		row.box:SetSize(16, 16)
		row.box:SetPoint("LEFT")

		row.text = row:CreateFontString(nil, "OVERLAY")
		K.SetFont(row.text, 12)
		row.text:SetPoint("LEFT", row.box, "RIGHT", 8, 0)

		row.remove = MakeButton(row, L["Remove"], 70)
		row.remove:SetPoint("RIGHT")

		rows[i] = row
		return row
	end

	local Refresh

	Refresh = function()
		local list = C.Nameplate.CustomColors or {}
		local ids = {}
		-- Only NPC ID keys, a stray string key from a hand edited save would
		-- break the sort and with it the whole panel.
		for id in pairs(list) do
			if type(id) == "number" then
				ids[#ids + 1] = id
			end
		end
		tsort(ids)

		for i, id in ipairs(ids) do
			local color = list[id]
			local row = GetRow(i)
			row.box:SetColorTexture(color[1], color[2], color[3])
			row.text:SetText(L["npcID"] .. " " .. id)
			row.remove:SetScript("OnClick", function()
				K:SetConfig({ "Nameplate", "CustomColors", id }, nil)
				ApplyColors()
				Refresh()
			end)
			row:Show()
		end
		for i = #ids + 1, #rows do
			rows[i]:Hide()
		end
		empty:SetShown(#ids == 0)
		-- Grow with the list. A fixed height cut off rows past about twenty, and
		-- the scroll frame could not reach them.
		parent:SetHeight(max(520, 110 + #ids * ROW_STEP))
	end

	local function Add()
		local id = tonumber(edit:GetText())
		if not id or id <= 0 then
			status:SetText(L["Type an npcID first."])
			return
		end
		status:SetText("")
		K:SetConfig({ "Nameplate", "CustomColors", id }, { pending[1], pending[2], pending[3] })
		ApplyColors()
		edit:SetText("")
		edit:ClearFocus()
		Refresh()
	end
	add:SetScript("OnClick", Add)
	edit:SetScript("OnEnterPressed", Add)
	edit:HookScript("OnTextChanged", function()
		status:SetText("")
	end)

	Refresh()
end
