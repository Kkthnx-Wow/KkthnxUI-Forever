--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Skins/GameMenu.lua
	Purpose:
		Skin the pause menu (GameMenuFrame) to match the rest of the UI and add a
		KkthnxUI button that opens our options. The retail menu builds its buttons
		from a pool and lays them out on every open, so we reskin the pool through
		its InitButtons hook and reposition our own button (and regrow the frame) in
		a Layout hook. Retail only for now: older
		flavours use the fixed, named-button menu, which is a separate job.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:NewModule("GameMenu")

local _G = _G
local ipairs = ipairs
local tsort = table.sort
local hooksecurefunc = hooksecurefunc
local InCombatLockdown = InCombatLockdown
local HideUIPanel = HideUIPanel
local C_Texture = C_Texture

-- Gap above our inserted button (kept to the base gap so it reads as part of the
-- Options group), a fallback gap, the minimum gap every button gets so the tight
-- Blizzard spacing opens up, and the padding under the last button.
local INSERT_GAP = 6
local FALLBACK_GAP = 6
local MIN_GAP = 6
local BOTTOM_PAD = 16
local floor = math.floor

-- Our button is inserted into the stack just under Options and the frame regrows.
local kkuiButton

-- Give a pool button our flat look, strip its art, add our background and border,
-- and tint the highlight to the accent colour.
local function StyleMenuButton(button)
	if button.__kkuiStyled then
		return
	end
	button.__kkuiStyled = true

	if button.DisableDrawLayer then
		button:DisableDrawLayer("BACKGROUND")
	end
	-- The button skin brings its own hover, so the highlight texture is left
	-- alone. Tinting it as well made these buttons light up twice.
	K.SkinButton(button)
end

local DIVIDER_ATLAS = "honorsystem-prestige-rewardline"

-- Strip the Blizzard window chrome and drop in ours plus a header divider.
local function SkinFrame(frame)
	if frame.__kkuiSkinned then
		return
	end
	frame.__kkuiSkinned = true

	if frame.Border then
		frame.Border:SetAlpha(0)
	end
	if frame.NineSlice then
		frame.NineSlice:SetAlpha(0)
	end
	K.StripTextures(frame)
	K.CreateGradientBackground(frame, 0.95)
	K.CreateBorder(frame)

	local header = frame.Header
	if header then
		K.StripTextures(header)
		if header.Text then
			header.Text:SetTextColor(K.Colors.accent[1], K.Colors.accent[2], K.Colors.accent[3])
		end
		-- The PvP reward divider under the header (Blizzard_PVPUI uses it at its
		-- own height), as wide as the header. A thin class-coloured line on a
		-- client without that atlas.
		local line = header:CreateTexture(nil, "ARTWORK")
		local info = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(DIVIDER_ATLAS)
		if info then
			line:SetAtlas(DIVIDER_ATLAS)
			line:SetHeight(info.height)
			line:SetPoint("LEFT", header, "BOTTOMLEFT", 0, 4)
			line:SetPoint("RIGHT", header, "BOTTOMRIGHT", 0, 4)
		else
			line:SetHeight(1)
			line:SetPoint("BOTTOMLEFT", header, "BOTTOMLEFT", 0, 4)
			line:SetPoint("BOTTOMRIGHT", header, "BOTTOMRIGHT", 0, 4)
			local a = K.ClassColor
			line:SetColorTexture(a.r, a.g, a.b, 0.5)
		end
	end
end

-- Our logo before the name, at 32 px so it stays clean drawn this small.
local ICON_FILE = "Interface\\AddOns\\KkthnxUI\\Media\\KkthnxUI_Forever_Logo32"
local ICON_SIZE = 18
local ICON_GAP = 5

-- The name in our two colours, KkthnxUI blue and Forever gold, with the logo
-- in front, the pair centred on the button. Markup fixes the text colour, so
-- the skin's hover tint cannot reach it: on hover the name goes to the plain
-- hover colour instead, and back to the two colours on leave.
local function Brand(button)
	local fs = button:GetFontString()
	if not fs then
		return
	end
	local icon = button:CreateTexture(nil, "ARTWORK")
	icon:SetSize(ICON_SIZE, ICON_SIZE)
	icon:SetTexture(ICON_FILE)

	local function Place()
		fs:ClearAllPoints()
		fs:SetPoint("CENTER", button, "CENTER", (ICON_SIZE + ICON_GAP) / 2, 0)
		icon:ClearAllPoints()
		-- Raised a pixel: the text box keeps room for descenders, so its middle
		-- sits under the middle of the capitals the logo lines up with.
		icon:SetPoint("RIGHT", fs, "LEFT", -ICON_GAP, 1)
	end
	button:SetText(K.BrandText())
	Place()

	local hover = K.Colors.info
	button:HookScript("OnEnter", function()
		button:SetText(K.BrandName)
		fs:SetTextColor(hover[1], hover[2], hover[3])
	end)
	button:HookScript("OnLeave", function()
		button:SetText(K.BrandText())
	end)
end

-- Our options button, created once and re-anchored on every layout.
local function EnsureButton(frame)
	if kkuiButton then
		return kkuiButton
	end
	local button = CreateFrame("Button", "KKUI_GameMenuButton", frame, "UIPanelButtonTemplate")
	button:SetText(K.BrandName)
	StyleMenuButton(button)
	button.__kkuiStyled = true
	Brand(button)
	button:SetScript("OnClick", function()
		if InCombatLockdown() then
			K.Print(L["The options cannot open during combat."])
			return
		end
		HideUIPanel(frame)
		if K.ToggleConfigGUI then
			K.ToggleConfigGUI()
		end
	end)
	kkuiButton = button
	return button
end

-- After Blizzard lays the pool out, reproduce its exact spacing (so the visual
-- groups and the larger gaps between them are kept) and only slot our button in
-- just under Options, then regrow the frame to fit. Runs on every open and is
-- fully idempotent, so the height never creeps.
local function OnLayout(frame)
	if not frame.buttonPool then
		return
	end
	local button = EnsureButton(frame)

	if InCombatLockdown() then
		button:Hide()
		return
	end

	-- Gather the active pool buttons in their current top-to-bottom order, plus
	-- any shown child another addon slotted into the menu's own layout with a
	-- layoutIndex. Leaving those out moved the pool buttons on top of them.
	local order, seen = {}, {}
	for poolButton in frame.buttonPool:EnumerateActive() do
		order[#order + 1] = poolButton
		seen[poolButton] = true
	end
	for _, child in ipairs({ frame:GetChildren() }) do
		if not seen[child] and child ~= button and type(child.layoutIndex) == "number" and child:IsShown() then
			order[#order + 1] = child
		end
	end
	if #order == 0 then
		button:Hide()
		return
	end
	tsort(order, function(a, b)
		return (a:GetTop() or 0) > (b:GetTop() or 0)
	end)

	-- Measure the gap Blizzard left above each button so we can reproduce it,
	-- including the bigger breaks between groups.
	local gapAbove = {}
	for i = 2, #order do
		local above, below = order[i - 1], order[i]
		local gap = (above:GetBottom() or 0) - (below:GetTop() or 0)
		gapAbove[below] = floor(gap + 0.5)
		if gapAbove[below] < 0 then
			gapAbove[below] = FALLBACK_GAP
		end
	end

	local width, height = order[1]:GetWidth(), order[1]:GetHeight()
	button:SetSize(width or 200, height or 34)
	gapAbove[button] = INSERT_GAP

	-- Match the pool buttons' font so our label sits at the same size as the rest.
	-- A Button swaps to its highlight font on mouseover, so all three states have to
	-- be set or the label shrinks back to the template default when hovered.
	local ref = order[1]
	if ref.GetNormalFontObject then
		local normal = ref:GetNormalFontObject()
		local highlight = ref:GetHighlightFontObject()
		local disabled = ref:GetDisabledFontObject()
		if normal then
			button:SetNormalFontObject(normal)
			button:SetHighlightFontObject(highlight or normal)
			button:SetDisabledFontObject(disabled or normal)
		end
	end

	-- Rebuild the order with our button right after Options (fall back to the end).
	local optionsText = _G.GAMEMENU_OPTIONS or "Options"
	local flow, inserted = {}, false
	for _, poolButton in ipairs(order) do
		flow[#flow + 1] = poolButton
		if not inserted and poolButton.GetText and poolButton:GetText() == optionsText then
			flow[#flow + 1] = button
			inserted = true
		end
	end
	if not inserted then
		flow[#flow + 1] = button
	end
	button:Show()

	-- Keep the first button where Blizzard anchored it, then chain the rest below
	-- using each button's own measured gap, so the grouping is preserved.
	local topOffset = (frame:GetTop() or 0) - (flow[1]:GetTop() or 0)
	-- Sum real heights: a child from another addon may not match the buttons.
	local totalGap, totalHeight = 0, 0
	for i = 1, #flow do
		local h = flow[i] == button and height or flow[i]:GetHeight()
		totalHeight = totalHeight + (h or height or 34)
	end
	for i = 2, #flow do
		-- Open the tight rows up to at least MIN_GAP while keeping the larger breaks
		-- Blizzard leaves between the button groups.
		local gap = gapAbove[flow[i]] or FALLBACK_GAP
		if gap < MIN_GAP then
			gap = MIN_GAP
		end
		flow[i]:ClearAllPoints()
		flow[i]:SetPoint("TOP", flow[i - 1], "BOTTOM", 0, -gap)
		totalGap = totalGap + gap
	end

	frame:SetHeight(topOffset + totalHeight + totalGap + BOTTOM_PAD)
end

function Module:OnEnable()
	if C.Skins and C.Skins.GameMenu == false then
		return
	end
	local frame = _G.GameMenuFrame
	if not frame then
		return
	end

	SkinFrame(frame)
	-- December's snow scene on top of the menu (Config/GUI/Holiday.lua).
	if K.GUI and K.GUI.AddGameMenuDecor then
		K.GUI.AddGameMenuDecor(frame)
	end

	if frame.InitButtons then
		hooksecurefunc(frame, "InitButtons", function(self)
			if not self.buttonPool then
				return
			end
			for poolButton in self.buttonPool:EnumerateActive() do
				local reused = poolButton.__kkuiStyled
				StyleMenuButton(poolButton)
				-- AddButton just cleared OnEnter and OnLeave, which took our hover
				-- hooks with them, so put them back on a reused button. A new one
				-- was only just hooked by the styling above.
				if reused and poolButton.KKUI_HookHover then
					poolButton.KKUI_HookHover()
				end
			end
		end)
	end

	if frame.Layout then
		hooksecurefunc(frame, "Layout", OnLayout)
	end
end
