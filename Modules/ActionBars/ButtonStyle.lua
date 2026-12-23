--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/ActionBars/ButtonStyle.lua
	Purpose:
		Button options for LibActionButtonKit and per button styling. The library
		draws state only (icon, tints, cooldowns, text) and never touches fonts,
		anchors or art, so everything visual is set here once per button.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:GetModule("ActionBars")

local _G = _G

-- The slot art behind each button's icon, for Masque.lua to put away. Kept here
-- because some of these are the game's own buttons.
Module.SlotArt = setmetatable({}, { __mode = "k" })

-- The border set's hover, pressed and checked looks, shared by the library
-- buttons and the stock buttons we reuse. Inset 1, like the icon.
function Module:StyleInteractionTextures(button)
	K.StyleButtonStates(button, 1)
end

-- Pet autocast. The game shows four corners on an ability that can autocast and
-- a spinning ring while its autocast is on. Its overlay is a fixed size and
-- pokes past our border, so the corners are fitted to the icon and the ring
-- around the button.
function Module:SkinAutoCast(button)
	local overlay = button.AutoCastOverlay
	if not overlay then
		return
	end
	overlay:SetAllPoints(button)
	if overlay.Corners then
		overlay.Corners:ClearAllPoints()
		overlay.Corners:SetPoint("TOPLEFT", button, "TOPLEFT", 1, -1)
		overlay.Corners:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -1, 1)
	end
	if overlay.Shine then
		overlay.Shine:ClearAllPoints()
		overlay.Shine:SetPoint("TOPLEFT", button, "TOPLEFT", -3, 3)
		overlay.Shine:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", 3, -3)
	end
end

-- Skins a stock Blizzard button we reuse with our slot and border. noSlot is for
-- a button laid over another that already draws them (a totem action button on
-- its element slot), so the art under it stays visible.
function Module:StyleAuxButton(button, noSlot)
	if not button or button.__auxStyled then
		return
	end
	button.__auxStyled = true

	local name = button:GetName()
	local icon = button.icon or (name and _G[name .. "Icon"])
	local normal = button.GetNormalTexture and button:GetNormalTexture()

	if normal then
		normal:SetAlpha(0)
	end
	if button.SetNormalTexture then
		button:SetNormalTexture(0)
	end
	local floating = name and _G[name .. "FloatingBG"]
	if floating then
		floating:Hide()
	end
	if button.Flash then
		button.Flash:SetTexture(nil)
	end

	-- Pet and stance buttons inherit the 12.0 ActionButtonTemplate, so they carry
	-- the same slot art the main buttons do.
	if button.SlotArt then
		button.SlotArt:SetAlpha(0)
	end
	if button.SlotBackground then
		button.SlotBackground:SetAlpha(0)
	end

	if icon then
		icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		icon:ClearAllPoints()
		icon:SetPoint("TOPLEFT", button, "TOPLEFT", 1, -1)
		icon:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -1, 1)
	end

	if not noSlot then
		local slot = button:CreateTexture(nil, "BACKGROUND", nil, -8)
		slot:SetPoint("TOPLEFT", button, "TOPLEFT", -2, 2)
		slot:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", 2, -2)
		slot:SetAtlas("UI-HUD-ActionBar-IconFrame-Slot")
		self.SlotArt[button] = slot
	end

	local cooldown = button.cooldown or button.Cooldown or (name and _G[name .. "Cooldown"])
	if cooldown then
		cooldown:ClearAllPoints()
		cooldown:SetPoint("TOPLEFT", button, "TOPLEFT", 1, -1)
		cooldown:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -1, 1)
		K.StyleCooldownSwipe(cooldown)
	end

	self:StyleInteractionTextures(button)
	self:SkinAutoCast(button)

	if not noSlot then
		K.CreateBorder(button)
	end

	local hotkey = button.HotKey or (name and _G[name .. "HotKey"])
	if hotkey then
		self:StyleHotKey({ HotKey = hotkey })
	end
end

-- The flash on the pet's attack button, the same wash the numbered bars use. The
-- game shows and hides it. StyleAuxButton clears the stock art of every button
-- it skins, so this puts a texture back.
function Module:StylePetFlash(button)
	local flash = button.Flash
	if not flash then
		return
	end
	flash:SetColorTexture(1, 0, 0, 0.35)
	flash:SetDrawLayer("ARTWORK", 1)
	flash:ClearAllPoints()
	flash:SetPoint("TOPLEFT", button, "TOPLEFT", 1, -1)
	flash:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -1, 1)
end

-- The options setting's out of range choice, in the library's terms.
local RANGE_TINT = { button = "icon", hotkey = "hotkey", none = false }

-- Library options for one button. Text visibility is per bar, the tints and the
-- grid are global. Rebuilt each call so live edits take effect.
function Module:GetButtonOptions(key, bindName)
	local db = C.ActionBar
	local bar = db[key] or db.Bar1
	local tint = RANGE_TINT[db.RangeColoring or "button"]
	return {
		showGrid = db.ShowGrid,
		rangeTint = tint == nil and "icon" or tint,
		colors = {
			range = db.RangeColor or { 0.8, 0.1, 0.1 },
			mana = db.ManaColor or { 0.5, 0.5, 1.0 },
		},
		showMacroName = bar.MacroName and true or false,
		-- Four letters fit inside a button at the default sizes. The font string
		-- cuts a longer name to one letter and an ellipsis.
		macroNameLength = 4,
		showHotKey = bar.HotKey and true or false,
		showCount = bar.Count ~= false,
		bindingName = bindName,
	}
end

-- The action bar font settings on one font string. Every bar's key, count and
-- macro text goes through here. sizeOffset is added to the set size.
function Module:ApplyHotKeyFont(fontString, sizeOffset)
	local db = C.ActionBar
	local flag = db.FontFlag ~= "NONE" and db.FontFlag or ""
	fontString:SetFont(K.GetFont(db.Font), db.FontSize + (sizeOffset or 0), flag)
end

function Module:ApplyButtonFonts(button)
	self:ApplyHotKeyFont(button.HotKey)
	self:ApplyHotKeyFont(button.Count)
	self:ApplyHotKeyFont(button.Name, -2)
end

function Module:StyleButton(button)
	if button.__styled then
		return
	end
	button.__styled = true

	local icon = button.icon
	local count = button.Count
	local hotkey = button.HotKey
	local macro = button.Name

	-- The slot atlas has transparent padding, so it is stretched 2 past every edge
	-- to make the opaque art reach the button edges. Any overshoot tucks under the
	-- border.
	local slot = button:CreateTexture(nil, "BACKGROUND", nil, -8)
	slot:SetPoint("TOPLEFT", button, "TOPLEFT", -2, 2)
	slot:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", 2, -2)
	slot:SetAtlas("UI-HUD-ActionBar-IconFrame-Slot")
	self.SlotArt[button] = slot

	-- Crop the icon inside our border and keep it above the slot art.
	if icon then
		icon:SetDrawLayer("ARTWORK")
		icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		icon:ClearAllPoints()
		icon:SetPoint("TOPLEFT", button, "TOPLEFT", 1, -1)
		icon:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -1, 1)
	end

	-- The swipe gets a real texture, since SetCooldownFromDurationObject never
	-- sets one. Charges keep their edge only. Loss of control swipes in a dark
	-- red.
	for _, cooldown in ipairs({ button.cooldown, button.chargeCooldown, button.lossOfControlCooldown }) do
		cooldown:ClearAllPoints()
		cooldown:SetPoint("TOPLEFT", button, "TOPLEFT", 1, -1)
		cooldown:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -1, 1)
	end
	K.StyleCooldownSwipe(button.cooldown)
	K.StyleCooldownSwipe(button.lossOfControlCooldown, 0.35, 0, 0)

	-- The equipped-item wash, in the border green at a softer strength.
	button.Border:ClearAllPoints()
	button.Border:SetPoint("TOPLEFT", button, "TOPLEFT", 1, -1)
	button.Border:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -1, 1)
	button.Border:SetColorTexture(0, 1, 0, 0.2)

	-- The attack and auto repeat flash, inside the border and above the icon.
	button.Flash:SetDrawLayer("ARTWORK", 1)
	button.Flash:ClearAllPoints()
	button.Flash:SetPoint("TOPLEFT", button, "TOPLEFT", 1, -1)
	button.Flash:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -1, 1)

	self:StyleInteractionTextures(button)
	self:ApplyButtonFonts(button)

	K.CreateBorder(button)

	Module:StyleHotKey(button)

	if count then
		count:ClearAllPoints()
		count:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -2, 2)
	end
	if hotkey then
		hotkey:ClearAllPoints()
		hotkey:SetPoint("TOPRIGHT", button, "TOPRIGHT", -2, -2)
	end
	if macro then
		-- Both edges pinned inside the icon, so a long macro name is cut short with
		-- an ellipsis instead of running past the button.
		macro:ClearAllPoints()
		macro:SetPoint("BOTTOMLEFT", button, "BOTTOMLEFT", 2, 2)
		macro:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -2, 2)
		macro:SetJustifyH("CENTER")
		macro:SetWordWrap(false)
	end
end
