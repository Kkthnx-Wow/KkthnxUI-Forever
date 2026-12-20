--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/ActionBars/TotemBar.lua
	Purpose:
		The shaman totem bar. Forever has the game's own totem bar
		(MultiCastActionBarFrame): a Call of the Elements button, one slot per
		element holding the totem picked for it, a recall button, and a flyout
		to pick totems and pages. Like the stance and pet bars, its buttons move
		onto our own bar and take our skin, while the game keeps deciding what a
		click does and which buttons show.

		The stock frame itself goes to the hidden parent and keeps running its
		updates there. Each update re-anchors the first slot and the recall
		button, so our layout runs again after it, out of combat. Its buttons
		also need the stock action button broadcasters, which DisableBlizzard.lua
		keeps alive for a shaman (see CanUseTotemBar).
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("ActionBars")

local _G = _G
local ceil = math.ceil
local floor = math.floor
local pi = math.pi
local ipairs = ipairs
local wipe = wipe
local hooksecurefunc = hooksecurefunc
local InCombatLockdown = InCombatLockdown
local GetTotemInfo = GetTotemInfo
local setmetatable = setmetatable
local CreateFrame = CreateFrame
local UIParent = UIParent
local RegisterStateDriver = RegisterStateDriver
local UnregisterStateDriver = UnregisterStateDriver

local NUM_SLOTS = 4
local NUM_ACTION_BUTTONS = 12
local NUM_PAGES = 3
local GAP = 6

-- The buttons that take a place on the bar, rebuilt on each layout.
local shown = {}

-- Right click dismisses a slot's totem through the secure destroytotem action
-- (a script call to DestroyTotem is blocked), on a secure overlay of ours:
-- touching the stock button taints its action for the session. The overlay
-- takes only the right button; left clicks and the pointer pass through, so
-- the tooltip and flyout still work. Made and set out of combat only.
local destroyOf = setmetatable({}, { __mode = "k" })

local function DestroyButton(button)
	local overlay = destroyOf[button]
	if overlay then
		return overlay
	end
	overlay = CreateFrame("Button", nil, button, "SecureActionButtonTemplate")
	overlay:SetAllPoints(button)
	overlay:RegisterForClicks("RightButtonUp")
	overlay:SetPassThroughButtons("LeftButton")
	overlay:SetPropagateMouseMotion(true)
	overlay:SetAttribute("type", "destroytotem")
	-- Registered for the release, so it must act on the release whatever the
	-- game's "cast on key down" setting says.
	overlay:SetAttribute("useOnKeyDown", false)
	destroyOf[button] = overlay
	return overlay
end

-- Whether this character gets the game's totem bar at all. DisableBlizzard asks
-- before our bar exists, because the stock broadcasters have to stay registered
-- for the totem buttons from the start: nothing of ours can register them again
-- without tainting every update they carry.
function Module:CanUseTotemBar()
	return K.Class == "SHAMAN" and _G.MultiCastActionBarFrame ~= nil
end

local function SlotButton(index)
	return _G["MultiCastSlotButton" .. index]
end

local function ActionButton(index)
	return _G["MultiCastActionButton" .. index]
end

-- The game's totem slots by element (FIRE_TOTEM_SLOT and the rest).
local SLOT_ELEMENT = { "fire", "earth", "water", "air" }

-- Whether a totem is down, or nil when unreadable. GetTotemInfo's first value
-- only says the element is usable, so the duration decides.
local function TotemDown(slot)
	local _, _, _, duration = GetTotemInfo(slot)
	if K.IsSecret(duration) then
		return nil
	end
	return duration ~= nil and duration > 0
end

-- The glow frame on each slot, kept here rather than as a key on the game's
-- secure button.
local totemGlow = setmetatable({}, { __mode = "k" })

-- A slot glows in its element's colour while its totem is down, and only then.
-- Its ID is the totem slot it shows, which can change, so colour is set each time.
function Module:UpdateTotemLights()
	for i = 1, NUM_SLOTS do
		local button = SlotButton(i)
		local border = button and K.GetBorder(button)
		if border then
			local slot = button:GetID()
			local down = slot and slot > 0 and TotemDown(slot)
			local color = down and K.TotemColors[SLOT_ELEMENT[slot]]
			local glow = totemGlow[button]
			if color and not glow then
				-- Above the action button that sits on the slot.
				glow = K.CreateHighlightBorder(button)
				glow:SetFrameLevel(button:GetFrameLevel() + 10)
				totemGlow[button] = glow
			end
			-- A secret duration in combat reads as nil: keep the slot as it was.
			local unreadable = down == nil and slot and slot > 0
			if color then
				K.SetBorderColor(border, color[1], color[2], color[3], 1)
				K.SetBorderColor(glow.Glow, color[1], color[2], color[3], 0.9)
				glow:Show()
			elseif not unreadable then
				K.ResetBorderColor(border)
				if glow then
					glow:Hide()
				end
			end
		end
	end
end

-- The stock art drawn around each button is a ring sized for 30px buttons, so it
-- goes, along with the textures the game sized at load and never again.
local function StripTotemArt(button)
	if button.overlayTex then
		button.overlayTex:SetAlpha(0)
	end
	local name = button:GetName()
	local ring = name and _G[name .. "Highlight"]
	if ring then
		ring:SetAlpha(0)
	end
	for _, key in ipairs({ "NewActionTexture", "SpellHighlightTexture", "Border" }) do
		local texture = button[key]
		if texture then
			texture:ClearAllPoints()
			texture:SetAllPoints(button)
		end
	end
end

-- Lay the shown buttons in a grid. The first slot is anchored BOTTOMLEFT and the
-- recall button LEFT, the same points the stock update uses for them. If that
-- update runs in combat, when ours has to wait, its SetPoint replaces our anchor
-- instead of adding a second one that would stretch the button. The action
-- buttons cover their slot button, which draws the slot, border and element art
-- underneath. Moves protected buttons, so out of combat only.
-- The stock update still places the first slot and recall its own way, a few
-- pixels off our grid and recall straight after the last slot. Picking a page
-- in combat runs it, so those two sit off the grid until the fight ends.
function Module:LayoutTotemBar()
	local bar = self.bars and self.bars.TotemBar
	if not bar or InCombatLockdown() then
		return
	end
	local cfg = C.ActionBar.TotemBar
	local size, space, perRow = cfg.Size, cfg.Space, cfg.PerRow

	wipe(shown)
	local summon = _G.MultiCastSummonSpellButton
	if summon:IsShown() then
		shown[#shown + 1] = summon
	end
	for i = 1, NUM_SLOTS do
		local slot = SlotButton(i)
		if slot:IsShown() then
			shown[#shown + 1] = slot
		end
	end
	local recall = _G.MultiCastRecallSpellButton
	if recall:IsShown() then
		shown[#shown + 1] = recall
	end

	local count = #shown
	local rows = count > 0 and ceil(count / perRow) or 1
	local cols = count > 0 and (count < perRow and count or perRow) or 1
	local width = cols * size + (cols - 1) * space
	local height = rows * size + (rows - 1) * space
	bar:SetSize(width, height)

	for i, button in ipairs(shown) do
		local col = (i - 1) % perRow
		local row = floor((i - 1) / perRow)
		local x = col * (size + space)
		button:SetSize(size, size)
		button:ClearAllPoints()
		if button == recall then
			button:SetPoint("LEFT", bar, "LEFT", x, height / 2 - row * (size + space) - size / 2)
		else
			button:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", x, (rows - 1 - row) * (size + space))
		end
	end

	-- Slots the game has hidden keep their size, so they match when they come back.
	for i = 1, NUM_SLOTS do
		SlotButton(i):SetSize(size, size)
	end

	-- Action button N belongs to slot position N on its page, as the stock update
	-- pairs them. The game sets each button's ID to its page offset plus the
	-- element slot, so the slot for its right click comes from the ID, and an ID
	-- of 0 (element not learned) gets no overlay to click.
	for i = 1, NUM_ACTION_BUTTONS do
		local button = ActionButton(i)
		button:SetSize(size, size)
		button:ClearAllPoints()
		button:SetAllPoints(SlotButton((i - 1) % NUM_SLOTS + 1))

		local id = button:GetID()
		local slot = (id and id > 0) and ((id - 1) % NUM_SLOTS + 1) or nil
		local overlay = DestroyButton(button)
		if overlay:GetAttribute("totem-slot") ~= slot then
			overlay:SetAttribute("totem-slot", slot)
		end
		overlay:SetShown(slot ~= nil)
	end

	local mover = bar.KKUI_Mover
	if mover then
		mover:SetSize(width, height)
	end
end

-- Show the bar while the game says there is a totem bar, never over a pet
-- battle, vehicle or override bar. A change in combat waits for the fight to end.
function Module:UpdateTotemVisibility()
	local bar = self.bars and self.bars.TotemBar
	if not bar then
		return
	end
	if InCombatLockdown() then
		K.DeferCombat("TotemBar", function()
			Module:UpdateTotemVisibility()
		end)
		return
	end
	self:LayoutTotemBar()
	local hasBar = _G.HasMultiCastActionBar
	if hasBar and hasBar() then
		RegisterStateDriver(bar, "visibility", "[petbattle][vehicleui][overridebar][possessbar] hide; show")
	else
		UnregisterStateDriver(bar, "visibility")
		bar:Hide()
	end
end

-- The flyout lists totems for a slot, or the pages for Call of the Elements. Its
-- buttons are plain buttons the game makes as it needs them, so each is skinned
-- the first time it shows. The stock spacing is 2px, which puts bordered buttons
-- on top of each other, so they are stacked again with our gap. None of this is
-- protected, so it also runs in combat.
local flyoutStyled = setmetatable({}, { __mode = "k" })

local function LayoutFlyout(flyout)
	local bar = Module.bars.TotemBar
	if not bar or not flyout:IsShown() or not flyout.parent then
		return
	end
	local size = C.ActionBar.TotemBar.Size
	local close = _G.MultiCastFlyoutFrameCloseButton

	local count, previous = 0, nil
	for _, button in ipairs(flyout.buttons or {}) do
		if button:IsShown() then
			if not flyoutStyled[button] then
				flyoutStyled[button] = true
				-- The skin crops the icon, which would cut the wrong piece out of
				-- the sheet the "no totem" button shows, so its crop is put back.
				local ulx, uly, llx, lly, urx, ury, lrx, lry = button.icon:GetTexCoord()
				Module:StyleAuxButton(button)
				if button.spellId == 0 then
					button.icon:SetTexCoord(ulx, uly, llx, lly, urx, ury, lrx, lry)
				end
				button:HookScript("OnEnter", function()
					Module:RecheckBarHover(bar)
				end)
				button:HookScript("OnLeave", function()
					Module:RecheckBarHover(bar)
				end)
			end
			-- The game sets the full icon each time. The "no totem" button shows
			-- part of the totem bar sheet instead and keeps its own crop.
			if button.spellId and button.spellId ~= 0 then
				button.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
			end
			button:SetSize(size, size)
			button:ClearAllPoints()
			if previous then
				button:SetPoint("BOTTOM", previous, "TOP", 0, GAP)
			else
				button:SetPoint("BOTTOM", flyout, "BOTTOM", 0, 0)
			end
			previous = button
			count = count + 1
		end
	end

	close:ClearAllPoints()
	close:SetPoint("TOP", flyout, "TOP", 0, 0)
	close:SetWidth(size)
	flyout:SetWidth(size)
	flyout:SetHeight(count * size + (count - 1) * GAP + 2 + close:GetHeight())
	flyout:ClearAllPoints()
	flyout:SetPoint("BOTTOM", flyout.parent, "TOP", 0, GAP)
end

-- The open and close buttons draw the stock bar art, coloured per element. They
-- take the same arrow as our own flyout buttons instead. The stock art is faded
-- rather than replaced, because the game sets its crop each time it shows.
local arrowOf = setmetatable({}, { __mode = "k" })

local function SkinArrowButton(button, turn, lift)
	local Kit = Module.Kit
	if not button or arrowOf[button] or not (Kit and Kit.SetFlyoutArrowArt) then
		return
	end
	if button.normalTexture then
		button.normalTexture:SetAlpha(0)
	end
	local highlight = button:GetHighlightTexture()
	if highlight then
		highlight:SetAlpha(0)
	end
	local arrow = button:CreateTexture(nil, "OVERLAY")
	Kit.SetFlyoutArrowArt(arrow)
	arrow:SetPoint("CENTER", 0, lift or 0)
	arrow:SetRotation(turn + (arrow.baseTurn or 0))
	arrow:SetVertexColor(0.8, 0.8, 0.8)
	button:HookScript("OnEnter", function()
		arrow:SetVertexColor(1, 1, 1)
	end)
	button:HookScript("OnLeave", function()
		arrow:SetVertexColor(0.8, 0.8, 0.8)
	end)
	arrowOf[button] = arrow
end

-- The arrow that opens the flyout sits on the hovered button's top edge. The
-- game hides it when the pointer leaves the slot unless the pointer is already
-- on it, so it has to touch the slot with no gap or it vanishes on the way up.
-- Only the drawn arrow is lifted clear of our border (see SetupFlyout).
local function PlaceOpenButton(button, _, parent)
	if not parent or not Module.bars.TotemBar then
		return
	end
	button:SetPoint("BOTTOM", parent, "TOP", 0, 0)
	button:SetWidth(C.ActionBar.TotemBar.Size)
end

local function SetupFlyout(bar)
	local flyout = _G.MultiCastFlyoutFrame
	if not flyout then
		return
	end
	-- Its stock parent is on the hidden parent now, which would hide it too.
	flyout:SetParent(bar)
	flyout:SetFrameStrata("DIALOG")
	if flyout.top then
		flyout.top:SetAlpha(0)
	end
	if flyout.middle then
		flyout.middle:SetAlpha(0)
	end
	SkinArrowButton(_G.MultiCastFlyoutFrameOpenButton, 0, 2)
	-- The open button is a thin strip, and the game hides it the moment the
	-- pointer leaves, so going a little past its top made it vanish before the
	-- click. Its pointer area reaches higher than it draws. The game's own check
	-- on leaving the slot reads the drawn edges, which still touch the slot.
	if _G.MultiCastFlyoutFrameOpenButton then
		_G.MultiCastFlyoutFrameOpenButton:SetHitRectInsets(0, 0, -12, 0)
	end
	SkinArrowButton(_G.MultiCastFlyoutFrameCloseButton, pi)

	-- The flyout and its open arrow both sit above the bar, so a mouseover bar
	-- stays up while the pointer is on either.
	local opener = _G.MultiCastFlyoutFrameOpenButton
	bar.hoverExtra = { flyout, opener }
	local function Recheck()
		Module:RecheckBarHover(bar)
	end
	for _, frame in ipairs(bar.hoverExtra) do
		if frame then
			frame:HookScript("OnEnter", Recheck)
			frame:HookScript("OnLeave", Recheck)
		end
	end

	hooksecurefunc("MultiCastFlyoutFrame_ToggleFlyout", LayoutFlyout)
	if _G.MultiCastFlyoutFrameOpenButton_Show then
		hooksecurefunc("MultiCastFlyoutFrameOpenButton_Show", PlaceOpenButton)
	end
end

function Module:CreateTotemBar()
	local cfg = C.ActionBar.TotemBar
	if not (cfg and cfg.Enable) or not self:CanUseTotemBar() then
		return
	end

	local bar = CreateFrame("Frame", "KKUI_TotemBar", UIParent, "SecureHandlerStateTemplate")
	bar.key = "TotemBar"
	bar.buttons = {}

	local function Take(button)
		if not button then
			return
		end
		button:SetParent(bar)
		self:StyleAuxButton(button)
		StripTotemArt(button)
		bar.buttons[#bar.buttons + 1] = button
	end

	Take(_G.MultiCastSummonSpellButton)
	for i = 1, NUM_SLOTS do
		local slot = SlotButton(i)
		Take(slot)
		-- The empty element art the game picks for each slot, inside our border.
		if slot.background then
			slot.background:ClearAllPoints()
			slot.background:SetPoint("TOPLEFT", slot, "TOPLEFT", 1, -1)
			slot.background:SetPoint("BOTTOMRIGHT", slot, "BOTTOMRIGHT", -1, 1)
		end
	end
	-- The action buttons stay on their page frames, which the game shows one at a
	-- time. Only the pages move. The buttons sit on their slot, so they skip the
	-- slot art and border that would hide the element art under them.
	for page = 1, NUM_PAGES do
		local frame = _G["MultiCastActionPage" .. page]
		if frame then
			frame:SetParent(bar)
		end
	end
	for i = 1, NUM_ACTION_BUTTONS do
		local button = ActionButton(i)
		if button then
			self:StyleAuxButton(button, true)
			StripTotemArt(button)
			bar.buttons[#bar.buttons + 1] = button
		end
	end
	Take(_G.MultiCastRecallSpellButton)

	-- The stock frame is mouse enabled and would sit empty where Edit Mode put it.
	_G.MultiCastActionBarFrame:SetParent(K.HiddenParent)

	self.bars.TotemBar = bar
	SetupFlyout(bar)

	self:LayoutTotemBar()
	self:ApplyAuxHotKeys(bar, cfg)
	self:SetupFade(bar, cfg)

	local w, h = bar:GetWidth(), bar:GetHeight()
	if not w or w <= 0 then
		w, h = cfg.Size, cfg.Size
	end
	-- On top of bar 3, where the stance bar would sit. A shaman has no stances
	-- on Forever (Ghost Wolf is a plain spell), so that spot is free.
	K.CreateMover(bar, "TotemBar", L["Totem Bar"], self:AuxBarDefaultPoint(), w, h)

	-- Learning a totem, a page or an element runs the stock update, as does
	-- picking a page from the flyout.
	hooksecurefunc("MultiCastActionBarFrame_Update", function()
		Module:UpdateTotemVisibility()
		Module:UpdateTotemLights()
	end)
	-- A totem going down, running out or being recalled.
	self:RegisterEvent("PLAYER_TOTEM_UPDATE", function()
		Module:UpdateTotemLights()
	end)

	self:UpdateTotemVisibility()
	self:UpdateTotemLights()
	return bar
end
