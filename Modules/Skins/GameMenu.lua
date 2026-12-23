--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Skins/GameMenu.lua
	Purpose:
		Skin the pause menu (GameMenuFrame) to match the rest of the UI and add a
		KkthnxUI button that opens our options. The menu builds its buttons from a
		pool and lays them out on every open, so the pool is skinned through the
		InitButtons hook, and a Layout hook places our button and regrows the frame.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:NewModule("GameMenu")

local _G = _G
local ipairs = ipairs
local tsort = table.sort
local hooksecurefunc = hooksecurefunc
local InCombatLockdown = InCombatLockdown
local HideUIPanel = HideUIPanel

-- The gap above our button, the gap for one without a measured gap, the least
-- gap any button gets, and the padding under the last button.
local INSERT_GAP = 6
local FALLBACK_GAP = 6
local MIN_GAP = 6
local BOTTOM_PAD = 16
local floor = math.floor

local kkuiButton

local function StyleMenuButton(button)
	if button.__kkuiStyled then
		return
	end
	button.__kkuiStyled = true

	if button.DisableDrawLayer then
		button:DisableDrawLayer("BACKGROUND")
	end
	-- The button skin brings its own hover, so the highlight texture is left alone.
	K.SkinButton(button)
end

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
		local line = header:CreateTexture(nil, "ARTWORK")
		K.StyleLine(line, K.Colors.accent[1], K.Colors.accent[2], K.Colors.accent[3], 0.75)
		line:SetPoint("BOTTOMLEFT", header, "BOTTOMLEFT", 0, -2)
		line:SetPoint("BOTTOMRIGHT", header, "BOTTOMRIGHT", 0, -2)
	end
end

-- Our logo before the name. The 32 px file stays clean drawn this small.
local ICON_FILE = "Interface\\AddOns\\KkthnxUI\\Media\\KkthnxUI_Forever_Logo32"
local ICON_SIZE = 18
local ICON_GAP = 5

-- The name in our two colors with the logo in front, the pair centered on the
-- button. Markup fixes the text color, so the skin's hover tint cannot reach
-- it. On hover the name goes to the plain hover color instead.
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
		-- Raised a pixel. The text box keeps room for descenders, so its middle
		-- sits under the middle of the capitals.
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

-- Created once and re-anchored on every layout.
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

-- Reproduces Blizzard's spacing and slots our button in under Options. Runs on
-- every open and gives the same result each time, so the height never creeps.
local function OnLayout(frame)
	if not frame.buttonPool then
		return
	end
	local button = EnsureButton(frame)

	if InCombatLockdown() then
		button:Hide()
		return
	end

	-- The active pool buttons from top to bottom, plus any shown child another
	-- addon slotted into the menu with a layoutIndex. Without those, the pool
	-- buttons would land on top of them.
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

	-- The gap Blizzard left above each button, with the bigger breaks between groups.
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

	-- A button swaps to its highlight font on mouseover, so all three states
	-- are set or the label changes size when hovered.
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

	-- Right after Options, or at the end without it.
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

	-- The first button stays where Blizzard anchored it, the rest are chained below.
	local topOffset = (frame:GetTop() or 0) - (flow[1]:GetTop() or 0)
	-- Real heights, since a child from another addon may not match the buttons.
	local totalGap, totalHeight = 0, 0
	for i = 1, #flow do
		local h = flow[i] == button and height or flow[i]:GetHeight()
		totalHeight = totalHeight + (h or height or 34)
	end
	for i = 2, #flow do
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
				-- AddButton cleared OnEnter and OnLeave, which took our hover
				-- hooks with them. A new button was hooked by the styling above.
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
