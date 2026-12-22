--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Installer/Core.lua
	Purpose:
		A first-run setup wizard. Its steps walk a new user through the addon: which
		parts to use, the chat and frame layout, a theme and a few helpers. Quick
		Setup on the first page does the usual ones at once. Nothing is changed
		until the user clicks something, so the defaults stay non-destructive. The
		switches are the ones of the options window, so both always agree. Completion is stored per character in
		KkthnxUIDB, so it only pops up once. Re-run any time with /kk install.
		Built with our own border, gradient, and palette.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:NewModule("Installer")

local ipairs = ipairs
local next = next
local pairs = pairs
local pcall = pcall
local tonumber = tonumber
local tostring = tostring
local abs = math.abs
local GetRealmName = GetRealmName
local UnitGUID = UnitGUID
local UnitName = UnitName
local GetCVar = GetCVar
local GetChannelList = GetChannelList
local GetChatWindowInfo = GetChatWindowInfo
local GetChatWindowMessages = GetChatWindowMessages
local GetChatWindowChannels = GetChatWindowChannels
local InCinematic = InCinematic
local concat = table.concat
local ceil = math.ceil
local floor = math.floor
local max = math.max
local min = math.min
local format = string.format
local wipe = wipe
local C_Timer = C_Timer
local CreateFrame = CreateFrame
local GameTooltip = GameTooltip

-- Ready-check tick used for the "Applied" confirmations.
local CHECK = "|TInterface\\RaidFrame\\ReadyCheck-Ready:14:14|t"
local SetCVar = SetCVar
local InCombatLockdown = InCombatLockdown
local hooksecurefunc = hooksecurefunc
local ReloadUI = ReloadUI

-- The width inside a step.
local PANEL_W = 464
-- The UI's gap between bordered neighbours.
local GAP = 6

local accent = K.Colors.accent
local gold = K.Colors.gold
local silver = K.Colors.silver

-- Game settings offered on the Automation step, each with its own checkbox. The
-- quick ones are part of Quick Setup.
-- Nameplate class colours are not offered here, since our plates follow the
-- addon's own Class Colored Health option and ignore the game's setting.
local CVAR_TWEAKS = {
	{ key = "autoloot", cvar = "autoLootDefault", value = 1, quick = true, label = L["Auto Loot"] },
	-- 2.0 is the top of the game's own Max Camera Distance slider on this client.
	-- Applied through our own option, which never lowers a higher value, keeps the
	-- old one to put back, and then shows as on in the options window.
	{ key = "camera", cvar = "cameraDistanceMaxZoomFactor", value = 2.0, atLeast = true, option = { "QoL", "MaxCameraDistance" }, method = "UpdateCameraDistance", quick = true, label = L["Max Camera Distance"] },
	-- Forever only has the _v2 combat text settings, the old name does not exist.
	{ key = "combatText", cvar = "floatingCombatTextCombatDamage_v2", value = 1, label = L["Floating Combat Text"] },
}

-- Whether the game already has a tweak's value, or a better one.
local function TweakIsOn(tweak)
	local current = tonumber(GetCVar(tweak.cvar))
	if not current then
		return false
	end
	return current == tweak.value or (tweak.atLeast and current > tweak.value) or false
end

-- Turns a tweak on or off. Returns whether the game took it.
local function ApplyTweak(tweak, on)
	if tweak.option then
		K:SetConfig({ tweak.option[1], tweak.option[2] }, on)
		local owner = K:GetModule(tweak.option[1], true)
		if owner and owner[tweak.method] then
			owner[tweak.method](owner)
		end
		return TweakIsOn(tweak) == on
	end
	-- SetCVar reports whether the game took the value.
	local ok, success = pcall(SetCVar, tweak.cvar, on and tweak.value or 0)
	return ok and success and true or false
end

-- Whether the game has more than a tweak asks for by itself, so there is nothing
-- of ours to turn off.
local function TweakIsTheGames(tweak)
	local option = tweak.option
	return option and TweakIsOn(tweak) and not (C[option[1]] and C[option[1]][option[2]]) or false
end

-- The choices that are only drawn in full after a reload, as one text to compare
-- with what they were when this session loaded.
local function ReloadChoices()
	local general, chat = C.General or {}, C.Chat or {}
	local color = general.BorderColor or {}
	return concat({ tostring(chat.Style), tostring(general.ForeverGold), tostring(general.ClassBorder), tostring(color[1]), tostring(color[2]), tostring(color[3]) }, " ")
end
local loadedChoices, loadedStyle

-- Whether something chosen here or in the options window waits for a reload.
local function NeedsReload()
	return ReloadChoices() ~= loadedChoices or (K.GUI.pendingCount or 0) > 0
end

-- The options window's page and setting for a path, for its texts and its way of
-- applying a change.
local function FindOption(path)
	for _, page in ipairs(K.GUI.schema) do
		for _, control in ipairs(page.controls or {}) do
			if control.path and control.path[1] == path[1] and control.path[2] == path[2] and not control.path[3] then
				return control, page
			end
		end
	end
end

-- ---------------------------------------------------------------------------
-- Small skinned widgets
-- ---------------------------------------------------------------------------

local function Header(parent, size, text, color)
	local fs = parent:CreateFontString(nil, "OVERLAY")
	K.SetFont(fs, size, K.FontOutlineStyle())
	fs:SetText(text)
	if color then
		fs:SetTextColor(color[1], color[2], color[3])
	end
	return fs
end

local function Body(parent, text)
	local fs = parent:CreateFontString(nil, "OVERLAY")
	K.SetFont(fs, 12, K.FontOutlineStyle())
	fs:SetJustifyH("LEFT")
	fs:SetJustifyV("TOP")
	fs:SetTextColor(silver[1], silver[2], silver[3])
	fs:SetText(text)
	return fs
end

local function Button(parent, width, text, onClick)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(width, 24)
	b.Text = b:CreateFontString(nil, "OVERLAY")
	K.SetFont(b.Text, 13, K.FontOutlineStyle())
	b.Text:SetPoint("CENTER")
	b.Text:SetText(text)
	-- Longer in other languages.
	b:SetWidth(math.max(width, math.ceil(b.Text:GetStringWidth() or 0) + 20))
	-- Handed to the button so the skin finds it and colours it for rest, hover
	-- and disabled like every other skinned button.
	b:SetFontString(b.Text)
	b:SetScript("OnClick", onClick)
	K.SkinButton(b)
	return b
end

-- One of a few choices, drawn like the step list: the one in use is pushed in.
-- The swatch shows a colour on its left.
local function Choice(parent, width, text, onClick, swatch)
	local b = CreateFrame("Button", nil, parent)
	b.Text = b:CreateFontString(nil, "OVERLAY")
	K.SetFont(b.Text, 13, K.FontOutlineStyle())
	b.Text:SetPoint("CENTER", swatch and 8 or 0, 0)
	b.Text:SetText(text)
	b:SetSize(max(width, ceil(b.Text:GetStringWidth() or 0) + (swatch and 52 or 20)), 24)
	if swatch then
		local tex = b:CreateTexture(nil, "ARTWORK")
		tex:SetSize(12, 12)
		tex:SetPoint("LEFT", 6, 0)
		tex:SetColorTexture(swatch[1], swatch[2], swatch[3])
	end
	K.GUI.SetupStateButton(b)
	K.GUI.HookStateButton(b, K.GUI.PaintStateButton)
	b:SetScript("OnClick", onClick)
	return b
end

local function SetChosen(button, chosen)
	button.KKUI_Active = chosen or nil
	K.GUI.PaintStateButton(button)
end

-- A note level with the button it follows, in the room left of the panel's edge.
local function PlaceNote(note, button, used)
	note:SetPoint("LEFT", button, "RIGHT", 10, 0)
	note:SetWidth(PANEL_W - used - 10)
	note:SetJustifyH("LEFT")
end

local function Check(parent, text, checked)
	local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
	cb:SetChecked(checked)
	K.SkinCheckBox(cb)
	local label = cb:CreateFontString(nil, "OVERLAY")
	K.SetFont(label, 12, K.FontOutlineStyle())
	label:SetPoint("LEFT", cb, "RIGHT", 4, 0)
	label:SetTextColor(silver[1], silver[2], silver[3])
	label:SetText(text)
	cb.label = label
	K.ClickableLabel(cb, label, 4)
	return cb
end

-- A game icon in a small framed square, the same chip the options window puts
-- beside each page. A full path is drawn whole, a bare icon name is trimmed.
local function IconChip(parent, icon)
	local chip = K.CreateIconChip(parent, 24)
	local tex = chip.Icon
	if icon:find("\\") then
		tex:SetTexture(icon)
	else
		K.SetGUIIcon(tex, icon)
	end
	return chip
end

-- A checkbox for a setting of the options window, with that window's tooltip.
local function OptionCheck(parent, path, text, icon)
	local control = FindOption(path)
	local cb = Check(parent, text, false)
	cb.control = control
	if icon then
		local chip = IconChip(cb, icon)
		chip:SetPoint("LEFT", cb, "RIGHT", 6, 0)
		cb.label:ClearAllPoints()
		cb.label:SetPoint("LEFT", chip, "RIGHT", 6, 0)
		K.ClickableLabel(cb, cb.label, 36)
	end
	cb:HookScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(control.label, 1, 1, 1)
		if control.tooltip then
			GameTooltip:AddLine(control.tooltip, silver[1], silver[2], silver[3], true)
		end
		GameTooltip:Show()
	end)
	cb:HookScript("OnLeave", GameTooltip_Hide)
	cb:SetScript("OnClick", function(self)
		local on = self:GetChecked() and true or false
		K.GUI.ApplyChange(control, on)
		-- The same box in an open options window.
		local refresh = K.GUI.refreshers[control]
		if refresh then
			refresh(on)
		end
		if parent.Refresh then
			parent.Refresh()
		end
	end)
	-- Shows what is set now, greyed while the switch above it is off.
	function cb:Read()
		self:SetChecked(K.GUI.GetValue(control.path) and true or false)
		local usable = not control.dependsOn or K.GUI.GetValue(control.dependsOn) and true or false
		self:SetEnabled(usable)
		self:SetAlpha(usable and 1 or 0.4)
	end
	return cb
end

-- The parts of the interface, each a page of the options with a switch.
local PARTS = { "Unitframe", "ActionBar", "Nameplate", "Auras", "Minimap", "WorldMap", "Bags", "Chat", "Tooltip", "CombatText" }

-- What the addon can do by itself, and what each is called.
local HELPERS = {
	{ path = { "AutoQuest", "Enable" }, label = L["Auto Quest"] },
	{ path = { "Automation", "AutoRepair" }, label = L["Auto Repair"] },
	{ path = { "Automation", "SellJunk" }, label = L["Auto Sell Junk"] },
	{ path = { "Automation", "DeclineDuels" }, label = L["Decline Duels"] },
}

-- The commands worth knowing, on the last step.
local COMMANDS = {
	{ "/kk", L["Open the options"] },
	{ "/kk move", L["Move frames"] },
	{ "/kk bind", L["Set key bindings on the action bars"] },
	{ "/kk bank", L["See your bank and other characters' items"] },
	{ "/kk install", L["Open this setup again"] },
}

-- ---------------------------------------------------------------------------
-- Steps
-- ---------------------------------------------------------------------------

local STEPS = {
	{
		name = L["Welcome"],
		icon = K.MediaFolder .. "KkthnxUI_Forever_Icon.tga",
		build = function(module, panel)
			local logo = panel:CreateTexture(nil, "ARTWORK")
			logo:SetSize(48, 48)
			logo:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, 0)
			-- The Forever icon keeps its gold frame, so it is shown whole.
			logo:SetTexture(K.MediaFolder .. "KkthnxUI_Forever_Icon.tga")

			local title = Header(panel, 18, K.BrandText())
			title:SetPoint("LEFT", logo, "RIGHT", 10, 8)
			local ver = Header(panel, 11, K.Version .. " (" .. K.Build .. ")", silver)
			ver:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -2)

			local body = Body(panel, L["Go through the steps to choose what you want, or let Quick Setup do the usual ones. A step you skip changes nothing."])
			body:SetPoint("TOPLEFT", logo, "BOTTOMLEFT", 0, -14)
			body:SetPoint("RIGHT", panel, "RIGHT", 0, 0)

			-- What the addon replaces, two by two. Each card is a chip, a title and
			-- a short description, so the page can be read at a glance.
			local FEATURES = {
				{ icon = "Achievement_Character_Human_Male", title = L["Frames & Nameplates"], text = L["Player, target, party and raid frames with threat, auras and class resources."] },
				{ icon = "INV_Misc_EngGizmos_30", title = L["Action Bars"], text = L["Eight paged bars plus pet, stance and possess bars, all movable."] },
				{ icon = "INV_Misc_Bag_08", title = L["Bags"], text = L["One bag and one bank window that sort items into categories."] },
				{ icon = "Trade_Engineering", title = L["Automation & Tools"], text = L["Quest and vendor automation, rare alerts and a movable minimap."] },
			}
			local grid = CreateFrame("Frame", nil, panel)
			grid:SetPoint("TOPLEFT", body, "BOTTOMLEFT", 0, -14)
			grid:SetPoint("RIGHT", panel, "RIGHT", 0, 0)
			grid:SetHeight(78 * 2 + GAP)
			local cards = {}
			for i, feature in ipairs(FEATURES) do
				local card = CreateFrame("Frame", nil, grid)
				K.CreateBackground(card, K.Colors.raised[1], K.Colors.raised[2], K.Colors.raised[3], 0.6)
				K.CreateBorder(card)

				local chip = IconChip(card, feature.icon)
				chip:SetPoint("TOPLEFT", card, "TOPLEFT", 8, -8)

				local name = Header(card, 12, feature.title, accent)
				name:SetPoint("LEFT", chip, "RIGHT", 8, 0)
				name:SetJustifyH("LEFT")
				name:SetWordWrap(false)
				K.ShrinkToAskedSize(name, 12)

				local line = Body(card, feature.text)
				K.SetFont(line, 11, K.FontOutlineStyle())
				line:SetPoint("TOPLEFT", chip, "BOTTOMLEFT", 0, -6)
				card.Name, card.Line = name, line
				cards[i] = card
			end
			-- Two columns sharing the width with the UI's 6px gap. Widths follow the
			-- grid, which only knows its size once the window has laid out. The height
			-- follows the longest text: 38 above it for the chip, 8 below.
			local laidOut
			grid:SetScript("OnSizeChanged", function(self, width)
				if width == laidOut then
					return
				end
				laidOut = width
				local w = (width - GAP) / 2
				local height = 78
				for _, card in ipairs(cards) do
					card.Name:SetWidth(w - 48)
					card.Line:SetWidth(w - 16)
					height = max(height, ceil(card.Line:GetStringHeight() or 0) + 46)
				end
				for i, card in ipairs(cards) do
					local col, row = (i - 1) % 2, floor((i - 1) / 2)
					card:ClearAllPoints()
					card:SetSize(w, height)
					card:SetPoint("TOPLEFT", self, "TOPLEFT", col * (w + GAP), -row * (height + GAP))
				end
				self:SetHeight(height * 2 + GAP)
			end)

			local note = Body(panel, "")
			K.SetFont(note, 11, K.FontOutlineStyle())
			local quick = Button(panel, 150, L["Quick Setup"], function()
				module:QuickSetup()
			end)
			quick:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 0, 0)
			PlaceNote(note, quick, quick:GetWidth())
			note:SetJustifyV("MIDDLE")
			note:SetText(L["Sets up the chat windows and turns on Auto Loot and Max Camera Distance. The rest stays as it is."])
		end,
	},
	{
		name = L["Features"],
		icon = "INV_Misc_EngGizmos_30",
		build = function(_, panel)
			local title = Header(panel, 15, L["Features"], accent)
			title:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, 0)

			local body = Body(panel, L["Choose which parts KkthnxUI replaces. A part you turn off keeps the game's own look. This counts for every character that uses this profile."])
			body:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -10)
			body:SetPoint("RIGHT", panel, "RIGHT", 0, 0)

			panel.checks = {}
			local half = ceil(#PARTS / 2)
			for i, name in ipairs(PARTS) do
				local path = { name, "Enable" }
				local _, page = FindOption(path)
				local cb = OptionCheck(panel, path, page.title, page.icon:match("[^/\\]+$"))
				local col, row = floor((i - 1) / half), (i - 1) % half
				cb:SetPoint("TOPLEFT", body, "BOTTOMLEFT", col * (PANEL_W / 2), -18 - row * 32)
				panel.checks[i] = cb
			end

			local note = Header(panel, 12, "")
			note:SetPoint("TOPLEFT", panel.checks[half], "BOTTOMLEFT", 0, -20)
			panel.Refresh = function()
				for _, cb in ipairs(panel.checks) do
					cb:Read()
				end
				note:SetText(NeedsReload() and K.ColorText("warning", L["Takes effect after the reload at the end."]) or "")
			end
			panel:SetScript("OnShow", panel.Refresh)
		end,
	},
	{
		name = L["Chat & Layout"],
		icon = "INV_Letter_15",
		build = function(module, panel)
			local title = Header(panel, 15, L["Chat & Layout"], accent)
			title:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, 0)

			local body = Body(panel, L["Set up the chat windows, and put frames you moved back in their default place. Both ask first."])
			body:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -10)
			body:SetPoint("RIGHT", panel, "RIGHT", 0, 0)

			local chatDone = Header(panel, 12, "", gold)
			local chat = Button(panel, 150, L["Apply Chat Setup"], function()
				-- Asks first, and reports back once the tabs are in place.
				K.InstallChat(function()
					chatDone:SetText(CHECK .. " " .. K.ColorText("positive", L["Applied"]))
				end)
			end)
			chat:SetPoint("TOPLEFT", body, "BOTTOMLEFT", 0, -20)
			chatDone:SetPoint("LEFT", chat, "RIGHT", 10, 0)

			local layoutDone = Header(panel, 12, "", gold)
			local layout
			layout = Button(panel, 150, L["Apply UI Layout"], function()
				-- Clears every saved position, so it asks first. Combat refuses
				-- the reset, and the label says so instead of claiming success.
				K.Confirm(L["Put every frame back in its default place? This affects every character that uses this profile."], function()
					if K.ResetMovers() then
						layout:SetEnabled(false)
						layoutDone:SetText(CHECK .. " " .. K.ColorText("positive", L["Applied"]))
					else
						layoutDone:SetText(K.ColorText("warning", L["Not applied in combat"]))
					end
				end)
			end)
			layout:SetPoint("TOPLEFT", chat, "BOTTOMLEFT", 0, -12)
			PlaceNote(layoutDone, layout, layout:GetWidth())

			-- The chat look, the same choice as Chat Style in the options. It is
			-- built when the chat loads, so it lands with the reload at the end.
			local styleTitle = Header(panel, 13, L["Chat Style"], accent)
			styleTitle:SetPoint("TOPLEFT", layout, "BOTTOMLEFT", 0, -22)

			local styleBody = Body(panel, L["Gradient is a soft fade with class-colored lines. Panel gives the chat window, edit box, side buttons and channel bar the same background and border as the rest of the UI."])
			styleBody:SetPoint("TOPLEFT", styleTitle, "BOTTOMLEFT", 0, -8)
			styleBody:SetPoint("RIGHT", panel, "RIGHT", 0, 0)

			local styles = {
				{ value = "Gradient", label = L["Gradient"] },
				{ value = "Panel", label = L["Panel"] },
			}
			local styleDone = Header(panel, 12, "")
			local styleButtons = {}
			-- The look is built when the chat loads, so another one waits.
			local function ShowStyle(value)
				local text = ""
				-- Nothing draws the look while the chat page is turned off.
				local chatOn = C.Chat.Enable
				for i, style in ipairs(styles) do
					local chosen = style.value == value
					styleButtons[i]:SetEnabled(chatOn)
					styleButtons[i]:SetAlpha(chatOn and 1 or 0.4)
					SetChosen(styleButtons[i], chosen)
					if chosen and chatOn and value ~= loadedStyle then
						text = K.ColorText("warning", format(L["Switches to %s after a reload"], style.label))
					end
				end
				styleDone:SetText(text)
			end
			local last
			local used = 0
			for i, style in ipairs(styles) do
				local b = Choice(panel, 120, style.label, function()
					K:SetConfig({ "Chat", "Style" }, style.value)
					ShowStyle(style.value)
				end)
				styleButtons[i] = b
				if i == 1 then
					b:SetPoint("TOPLEFT", styleBody, "BOTTOMLEFT", 0, -14)
				else
					b:SetPoint("LEFT", last, "RIGHT", GAP, 0)
				end
				used = used + b:GetWidth() + (i > 1 and GAP or 0)
				last = b
			end
			PlaceNote(styleDone, last, used)
			local function ShowCurrent()
				-- With nothing moved there is nothing to put back.
				local moved = K.HasSavedPositions()
				layout:SetEnabled(moved)
				layoutDone:SetText(moved and "" or K.ColorText("muted", L["Every frame is already in its default place."]))
				-- Show what is set now, so skipping the choice is a clear default.
				ShowStyle(C.Chat and C.Chat.Style or "Gradient")
			end
			panel.Refresh = function()
				chatDone:SetText("")
				ShowCurrent()
			end
			-- Frames can be moved and options changed with this window open.
			panel:SetScript("OnShow", ShowCurrent)
			hooksecurefunc(K, "ToggleMovers", ShowCurrent)
		end,
	},
	{
		name = L["Theme"],
		icon = "Trade_Engraving",
		build = function(_, panel)
			local title = Header(panel, 15, L["Theme"], accent)
			title:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, 0)

			local body = Body(panel, L["Pick a color for every border. It changes straight away, and the options window can fine tune it later under General."])
			body:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -10)
			body:SetPoint("RIGHT", panel, "RIGHT", 0, 0)

			-- Each theme writes both switches, so picking one always replaces the last
			-- instead of mixing with it. Forever Gold comes before the class colour,
			-- which is each character's own and not a fixed colour.
			local cc = K.ClassColor
			local themes = {
				{ label = L["Default"], gold = false, class = false, color = { 1, 1, 1, 1 }, swatch = { 1, 1, 1 } },
				{ label = L["Forever Gold"], gold = true, class = false, swatch = gold },
				{ label = L["Class Color"], gold = false, class = true, same = { cc.r, cc.g, cc.b }, swatch = { cc.r, cc.g, cc.b } },
			}

			local done = Header(panel, 12, "", gold)
			local buttons = {}

			-- Mark the theme in use when the step opens, as the chat style step
			-- does, so a player who already picked one sees it. A border color
			-- set in the options that matches none of these reads as Custom.
			local function SameColor(a, b)
				return type(a) == "table" and abs((a[1] or 0) - b[1]) < 0.01 and abs((a[2] or 0) - b[2]) < 0.01 and abs((a[3] or 0) - b[3]) < 0.01
			end
			panel.Refresh = function()
				local general = C.General or {}
				local isGold, isClass = general.ForeverGold == true, general.ClassBorder == true
				local current, chosen = L["Custom"], nil
				for i, theme in ipairs(themes) do
					local match
					if isGold or theme.gold then
						match = isGold and theme.gold
					elseif isClass then
						match = theme.class
					else
						match = SameColor(general.BorderColor, theme.color or theme.same)
					end
					if match then
						current, chosen = theme.label, i
						break
					end
				end
				for i, button in ipairs(buttons) do
					SetChosen(button, i == chosen)
				end
				done:SetText(K.ColorText("muted", L["In use:"]) .. " " .. current)
			end

			local last
			for i, theme in ipairs(themes) do
				local b = Choice(panel, 170, theme.label, function()
					K:SetConfig({ "General", "ForeverGold" }, theme.gold)
					K:SetConfig({ "General", "ClassBorder" }, theme.class)
					if theme.color then
						local c = theme.color
						K:SetConfig({ "General", "BorderColor" }, { c[1], c[2], c[3], c[4] })
					end
					K.RefreshBorderColors()
					panel.Refresh()
				end, theme.swatch)
				buttons[i] = b
				if i == 1 then
					b:SetPoint("TOPLEFT", body, "BOTTOMLEFT", 0, -20)
				else
					b:SetPoint("TOPLEFT", last, "BOTTOMLEFT", 0, -12)
				end
				last = b
			end
			done:SetPoint("TOPLEFT", last, "BOTTOMLEFT", 0, -14)

			-- The health bars, the other colour everyone looks at. The same choice
			-- as Health Color in the options, which has two more looks.
			local control = FindOption({ "Unitframe", "HealthColor" })
			local healthTitle = Header(panel, 13, L["Health Color"], accent)
			healthTitle:SetPoint("TOPLEFT", done, "BOTTOMLEFT", 0, -24)
			local healthNote = Header(panel, 12, "")
			local health = {}
			local lastHealth
			for i, option in ipairs({ { value = "Default", label = L["Default"] }, { value = "Class", label = L["Class"] } }) do
				local b = Choice(panel, 120, option.label, function()
					K.GUI.ApplyChange(control, option.value)
					local refresh = K.GUI.refreshers[control]
					if refresh then
						refresh(option.value)
					end
					panel.Refresh()
				end)
				b.value = option.value
				if lastHealth then
					b:SetPoint("LEFT", lastHealth, "RIGHT", GAP, 0)
				else
					b:SetPoint("TOPLEFT", healthTitle, "BOTTOMLEFT", 0, -10)
				end
				lastHealth = b
				health[i] = b
			end
			PlaceNote(healthNote, lastHealth, health[1]:GetWidth() + health[2]:GetWidth() + GAP)
			local RefreshTheme = panel.Refresh
			panel.Refresh = function()
				RefreshTheme()
				for _, b in ipairs(health) do
					SetChosen(b, C.Unitframe.HealthColor == b.value)
				end
				healthNote:SetText(K.GUI.pendingReload[control] and K.ColorText("warning", L["Takes effect after the reload at the end."]) or "")
			end
			panel:SetScript("OnShow", panel.Refresh)
		end,
	},
	{
		name = L["Automation"],
		icon = "INV_Misc_Gear_01",
		build = function(_, panel)
			local title = Header(panel, 15, L["Automation"], accent)
			title:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, 0)

			local body = Body(panel, L["What the UI does for you. A box shows what is set now and works as soon as you click it."])
			body:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -10)
			body:SetPoint("RIGHT", panel, "RIGHT", 0, 0)

			-- Rows are one checkbox tall with room for the next one's label.
			local ROW = 26
			panel.helpers = {}
			for i, helper in ipairs(HELPERS) do
				local cb = OptionCheck(panel, helper.path, helper.label)
				cb:SetPoint("TOPLEFT", body, "BOTTOMLEFT", 0, -16 - (i - 1) * ROW)
				panel.helpers[i] = cb
			end

			local tweakTitle = Header(panel, 13, L["System Tweaks"], accent)
			tweakTitle:SetPoint("TOPLEFT", panel.helpers[#HELPERS], "BOTTOMLEFT", 0, -20)
			local done = Header(panel, 12, "", gold)

			panel.checks = {}
			for i, tweak in ipairs(CVAR_TWEAKS) do
				local cb = Check(panel, tweak.label, false)
				cb.tweak = tweak
				panel.checks[i] = cb
				cb.State = Header(cb, 11, "")
				cb.State:SetPoint("LEFT", cb.label, "RIGHT", 8, 0)
				cb:SetScript("OnClick", function(self)
					local text = ""
					if InCombatLockdown() then
						text = K.ColorText("warning", L["Not applied in combat"])
					elseif not ApplyTweak(tweak, self:GetChecked() and true or false) then
						-- A setting the game refused is not shown as applied.
						text = K.ColorText("warning", format(L["%d not applied"], 1))
					end
					panel.Refresh()
					done:SetText(text)
				end)
			end

			panel.Refresh = function()
				done:SetText("")
				for _, cb in ipairs(panel.helpers) do
					cb:Read()
				end
				-- Combat Text turns the game's floating numbers off while it is on,
				-- so the tweak that turns them on is not offered then.
				local shown = 0
				for _, cb in ipairs(panel.checks) do
					local offered = not (cb.tweak.key == "combatText" and C.CombatText and C.CombatText.Enable)
					local theGames = TweakIsTheGames(cb.tweak)
					cb:SetChecked(TweakIsOn(cb.tweak))
					cb:SetEnabled(not theGames)
					cb.State:SetText(theGames and K.ColorText("muted", L["Already on"]) or "")
					cb:SetShown(offered)
					if offered then
						cb:SetPoint("TOPLEFT", tweakTitle, "BOTTOMLEFT", 0, -12 - shown * ROW)
						shown = shown + 1
					end
				end
				done:SetPoint("TOPLEFT", tweakTitle, "BOTTOMLEFT", 0, -16 - shown * ROW)
			end
			panel:SetScript("OnShow", panel.Refresh)
		end,
	},
	{
		name = L["Finish"],
		icon = "INV_Misc_ScrollUnrolled01",
		build = function(module, panel)
			local title = Header(panel, 15, L["Finish"], accent)
			title:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, 0)

			local body = Body(panel, "")
			body:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -10)
			body:SetPoint("RIGHT", panel, "RIGHT", 0, 0)

			local tips = Header(panel, 13, L["Good to know"], accent)
			tips:SetPoint("TOPLEFT", body, "BOTTOMLEFT", 0, -22)
			for i, command in ipairs(COMMANDS) do
				local name = Header(panel, 12, command[1], gold)
				name:SetPoint("TOPLEFT", tips, "BOTTOMLEFT", 0, -12 - (i - 1) * 22)
				local text = Header(panel, 12, command[2], silver)
				text:SetPoint("LEFT", name, "LEFT", 100, 0)
				text:SetWidth(PANEL_W - 100)
				text:SetJustifyH("LEFT")
			end

			panel.Refresh = function()
				local text = NeedsReload() and L["You are ready to go. Some of your choices need a reload, which the button below does."] or L["You are ready to go. Everything you chose is in place."]
				if module.quickDone then
					text = CHECK .. " " .. K.ColorText("positive", L["Quick Setup is done."]) .. "\n" .. text
				end
				body:SetText(text)
			end
			panel:SetScript("OnShow", panel.Refresh)
		end,
	},
}

-- ---------------------------------------------------------------------------
-- Frame + navigation
-- ---------------------------------------------------------------------------

local MARGIN = 16
local SIDEBAR_W = 190
local NAV_H = 60

function Module:GetPanel(index)
	if self.panels[index] then
		return self.panels[index]
	end
	local panel = CreateFrame("Frame", nil, self.content)
	panel:SetPoint("TOPLEFT", self.content, "TOPLEFT", MARGIN, -MARGIN)
	panel:SetPoint("BOTTOMRIGHT", self.content, "BOTTOMRIGHT", -MARGIN, MARGIN)
	STEPS[index].build(self, panel)
	if panel.Refresh then
		panel.Refresh()
	end
	self.panels[index] = panel
	return panel
end

function Module:ShowStep(index)
	index = max(1, min(#STEPS, index))
	self.current = index

	for i in pairs(self.panels) do
		self.panels[i]:Hide()
	end
	self:GetPanel(index):Show()

	for i, tab in ipairs(self.frame.tabs) do
		tab.KKUI_Active = i == index
		K.GUI.PaintStateButton(tab)
	end

	-- Dots: the open step in the accent, steps already seen in a dim accent,
	-- the rest in the disabled grey.
	self.visited[index] = true
	local dim = K.Colors.disabled
	for i, dot in ipairs(self.frame.dots) do
		if i == index then
			dot:SetColorTexture(accent[1], accent[2], accent[3], 1)
		elseif self.visited[i] then
			dot:SetColorTexture(accent[1], accent[2], accent[3], 0.45)
		else
			dot:SetColorTexture(dim[1], dim[2], dim[3], 0.6)
		end
	end
	self.frame.stepText:SetFormattedText(L["Step %d of %d"], index, #STEPS)

	self.frame.back:SetEnabled(index > 1)
	self.frame.back:SetAlpha(index > 1 and 1 or 0.4)
	self.frame.next.Text:SetText(index < #STEPS and L["Next"] or NeedsReload() and L["Finish & Reload"] or L["Finish"])
end

function Module:Open()
	if not self.frame then
		self:BuildFrame()
	end
	if self.frame:IsShown() then
		return
	end
	-- Opened again later, it starts over and reads what is set by then.
	wipe(self.visited)
	self.quickDone = nil
	for _, panel in pairs(self.panels) do
		if panel.Refresh then
			panel.Refresh()
		end
	end
	self.frame:Show()
	self:ShowStep(1)
end

-- The X and Escape, the only ways to close the window early. That counts as done,
-- so a player who skips setup is not shown it again at every login.
function Module:Close()
	if not self.frame or not self.frame:IsShown() then
		return
	end
	local skipped = not self:IsInstalled()
	self.frame:Hide()
	self:MarkInstalled()
	if skipped then
		K.Print(L["Setup closed. Type /kk install to open it again."])
	end
	if NeedsReload() then
		K.Confirm(L["Reload the UI now to apply this?"], ReloadUI)
	end
end

-- The first showing on a character. It waits for a fight to end.
function Module:OpenFirst()
	if self:IsInstalled() then
		return
	end
	if InCombatLockdown() then
		K.DeferCombat("InstallerOpen", function()
			Module:OpenFirst()
		end)
		return
	end
	self:Open()
end

function Module:Finish()
	self:MarkInstalled()
	if NeedsReload() then
		ReloadUI()
	else
		self.frame:Hide()
	end
end

-- The usual choices at once: the chat windows, which asks first, and the game
-- settings most players want. It ends on the last step.
function Module:QuickSetup()
	local function Rest()
		if InCombatLockdown() then
			K.DeferCombat("InstallerQuick", Rest)
			return
		end
		for _, tweak in ipairs(CVAR_TWEAKS) do
			if tweak.quick and not TweakIsOn(tweak) then
				ApplyTweak(tweak, true)
			end
		end
		Module.quickDone = true
		if Module.frame:IsShown() then
			Module:ShowStep(#STEPS)
		end
	end
	K.InstallChat(Rest)
end

-- A fight hides the window, which would cover it, and brings it back on the same
-- step. That does not count as closing it.
local function HideForFight()
	local f = Module.frame
	if f and f:IsShown() then
		f:Hide()
		K.DeferCombat("InstallerBack", function()
			f:Show()
		end)
	end
end

function Module:BuildFrame()
	self:RegisterEvent("PLAYER_REGEN_DISABLED", HideForFight)
	local f = CreateFrame("Frame", "KKUI_Installer", UIParent)
	f:SetSize(720, 500)
	f:SetPoint("CENTER")
	f:SetFrameStrata("HIGH")
	f:EnableMouse(true)
	f:SetMovable(true)
	f:SetClampedToScreen(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", f.StartMoving)
	f:SetScript("OnDragStop", K.StopDrag)
	K.CreateGradientBackground(f)
	K.CreateBorder(f)
	f:Hide()
	-- Not in UISpecialFrames. The game hides everything in that list on a loading
	-- screen, on death, on losing control and when a cinematic starts, and setup
	-- would be gone before the player had finished it.
	K.TakeEscape(f, function()
		Module:Close()
	end)
	self.frame = f
	self.panels = {}
	self.visited = {}

	local title = Header(f, 15, K.BrandText() .. "  " .. L["Setup"], nil)
	title:SetPoint("TOP", f, "TOP", 0, -14)

	local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -6)
	close:SetScript("OnClick", function()
		Module:Close()
	end)
	K.SkinCloseButton(close)
	K.RegisterGamepadFrame(f, close)

	-- Sidebar with the steps.
	local nav = CreateFrame("Frame", nil, f)
	nav:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -44)
	nav:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 12, NAV_H)
	nav:SetWidth(SIDEBAR_W)
	K.CreateBackground(nav, K.Colors.panel[1], K.Colors.panel[2], K.Colors.panel[3], 0.85)
	K.CreateBorder(nav)

	-- Step buttons drawn the way the options window draws its page list: the
	-- same skinned button, icon chip, hover glow and pushed-in open step.
	local GUI = K.GUI
	f.tabs = {}
	local TAB_H = 30
	for i, step in ipairs(STEPS) do
		local tab = CreateFrame("Button", nil, nav)
		tab:SetSize(SIDEBAR_W - 16, TAB_H)
		tab:SetPoint("TOPLEFT", nav, "TOPLEFT", 8, -8 - (i - 1) * (TAB_H + GAP))
		GUI.SetupStateButton(tab)

		local chip = IconChip(tab, step.icon)
		chip:SetPoint("LEFT", tab, "LEFT", 4, 0)

		tab.Text = tab:CreateFontString(nil, "OVERLAY")
		K.SetFont(tab.Text, 12)
		tab.Text:SetPoint("LEFT", chip, "RIGHT", 8, 0)
		tab.Text:SetPoint("RIGHT", tab, "RIGHT", -6, 0)
		tab.Text:SetJustifyH("LEFT")
		tab.Text:SetWordWrap(false)
		tab.Text:SetText(step.name)
		K.ShrinkToAskedSize(tab.Text, 12)
		GUI.HookStateButton(tab, GUI.PaintStateButton)
		tab:SetScript("OnClick", function()
			Module:ShowStep(i)
		end)
		f.tabs[i] = tab
	end

	-- Content area to the right of the sidebar.
	local content = CreateFrame("Frame", nil, f)
	content:SetPoint("TOPLEFT", nav, "TOPRIGHT", 10, 0)
	content:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -12, NAV_H)
	K.CreateBackground(content, K.Colors.panel[1], K.Colors.panel[2], K.Colors.panel[3], 0.85)
	K.CreateBorder(content)
	self.content = content

	-- Back / Next along the bottom right.
	f.next = Button(f, 150, L["Next"], function()
		if Module.current >= #STEPS then
			Module:Finish()
		else
			Module:ShowStep(Module.current + 1)
		end
	end)
	-- Wide enough for both of its texts.
	f.next.Text:SetText(L["Finish & Reload"])
	f.next:SetWidth(max(f.next:GetWidth(), ceil(f.next.Text:GetStringWidth() or 0) + 20))
	f.next.Text:SetText(L["Next"])
	f.next:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -16, 16)

	f.back = Button(f, 90, L["Back"], function()
		Module:ShowStep(Module.current - 1)
	end)
	f.back:SetPoint("RIGHT", f.next, "LEFT", -6, 0)

	-- A dot per step along the bottom left, lined up with the buttons, and the
	-- step count beside them. The step list already names every step, so a
	-- full progress bar said the same thing twice.
	local DOT = 10
	f.dots = {}
	for i = 1, #STEPS do
		local dot = f:CreateTexture(nil, "ARTWORK")
		dot:SetSize(DOT, DOT)
		dot:SetPoint("LEFT", f, "BOTTOMLEFT", 16 + (i - 1) * (DOT + GAP), 28)
		f.dots[i] = dot
	end
	f.stepText = f:CreateFontString(nil, "OVERLAY")
	K.SetFont(f.stepText, 11, K.FontOutlineStyle())
	f.stepText:SetTextColor(silver[1], silver[2], silver[3])
	f.stepText:SetPoint("LEFT", f.dots[#STEPS], "RIGHT", 10, 0)
end

-- ---------------------------------------------------------------------------
-- Completion state + lifecycle
-- ---------------------------------------------------------------------------

-- Setup runs once per character, since the chat windows and several game
-- settings it applies are saved per character. Any recorded version counts as
-- done, so an update does not put the window back on screen. /kk install
-- reopens it. installedVersion stays account wide for the What's New baseline.
-- The key is the one the profiles use, and Core/Config.lua moves old records.
local function CharKey()
	return K.GetCharKey()
end

function Module:IsInstalled()
	local done = KkthnxUIDB and KkthnxUIDB.installedChars
	return done ~= nil and done[CharKey()] ~= nil
end

function Module:MarkInstalled()
	KkthnxUIDB = KkthnxUIDB or {}
	KkthnxUIDB.installedVersion = K.Version
	KkthnxUIDB.installedChars = KkthnxUIDB.installedChars or {}
	KkthnxUIDB.installedChars[CharKey()] = K.Version
end

-- /kk installinfo prints what the first-run check sees, so a report of the
-- wizard not showing on a character can be read from chat. /kk installreset
-- also forgets this character, so the wizard shows again on the next login.
-- Developer output, so it stays in English.
function Module:Debug(reset)
	local key = CharKey()
	if reset and KkthnxUIDB and KkthnxUIDB.installedChars then
		KkthnxUIDB.installedChars[key] = nil
		K.Print("Setup record cleared for '" .. key .. "'. Reload or log in again to see the wizard.")
	end
	local first, surname = UnitName("player")
	K.Print(format("Setup key '%s'  installed: %s", key, tostring(self:IsInstalled())))
	K.Print(format("Old style key '%s'  GUID now '%s'", K.LegacyCharKey(), tostring(UnitGUID("player"))))
	K.Print(format("Name at load '%s'  now '%s'  surname '%s'", tostring(K.Name), tostring(first), tostring(surname)))
	K.Print(format("Realm at load '%s'  now '%s'", tostring(K.Realm), tostring(GetRealmName())))
	K.Print(format("Last setup version (account) %s  this build %s", tostring(KkthnxUIDB and KkthnxUIDB.installedVersion), K.Version))
	local done = KkthnxUIDB and KkthnxUIDB.installedChars
	if not done or not next(done) then
		K.Print("No characters recorded.")
	else
		for charKey, version in pairs(done) do
			local mark = charKey == key and " <- this character" or ""
			K.Print(format("  '%s' = %s%s", charKey, tostring(version), mark))
		end
	end
	self:PrintApplied()
end

-- What the setup steps leave behind, read back from the game, so a report can
-- show which parts took and which did not.
local CHAT_CVARS = { "chatMouseScroll", "chatStyle", "whisperMode" }

function Module:PrintApplied()
	local general = C.General or {}
	local bc = general.BorderColor or {}
	K.Print(format("Theme  Forever Gold %s  border colour %.2f %.2f %.2f", tostring(general.ForeverGold), bc[1] or 0, bc[2] or 0, bc[3] or 0))

	local tweaks = {}
	for _, tweak in ipairs(CVAR_TWEAKS) do
		tweaks[#tweaks + 1] = tweak.cvar .. "=" .. tostring(GetCVar(tweak.cvar)) .. " (setup " .. tostring(tweak.value) .. ")"
	end
	K.Print("Game settings  " .. concat(tweaks, ", "))
	local chatCVars = {}
	for _, cvar in ipairs(CHAT_CVARS) do
		chatCVars[#chatCVars + 1] = cvar .. "=" .. tostring(GetCVar(cvar))
	end
	K.Print("Chat settings  Chat enabled " .. tostring(C.Chat and C.Chat.Enable) .. "  " .. concat(chatCVars, ", "))

	-- Joined channels, as number. name pairs.
	local joined = {}
	local list = { GetChannelList() }
	for i = 1, #list, 3 do
		joined[#joined + 1] = tostring(list[i]) .. ". " .. tostring(list[i + 1])
	end
	K.Print("Joined channels  " .. (#joined > 0 and concat(joined, ", ") or "none"))

	-- Every chat window that is shown or docked, with what it receives.
	for i = 1, Constants.ChatFrameConstants.MaxChatWindows do
		local name, _, _, _, _, _, shown, _, docked = GetChatWindowInfo(i)
		if name and name ~= "" and (shown or docked) then
			local channels = {}
			local raw = { GetChatWindowChannels(i) }
			for j = 1, #raw, 2 do
				channels[#channels + 1] = tostring(raw[j])
			end
			local messages = { GetChatWindowMessages(i) }
			K.Print(format("Window %d '%s'  docked %s  channels: %s", i, name, tostring(docked), #channels > 0 and concat(channels, ", ") or "none"))
			K.Print("    groups: " .. (#messages > 0 and concat(messages, ", ") or "none"))
		end
	end
end

function Module:OnEnable()
	-- Expose for the slash command.
	K.OpenInstaller = function()
		Module:Open()
	end
	loadedChoices, loadedStyle = ReloadChoices(), C.Chat and C.Chat.Style or "Gradient"

	if self:IsInstalled() then
		return
	end

	-- A new character's intro cinematic starts a few seconds into the first
	-- login. The window waits for it to end. Both callbacks fire from the game's
	-- cinematic frame.
	if EventRegistry then
		EventRegistry:RegisterCallback("CinematicFrame.CinematicStarting", function()
			Module.cinematicPlaying = true
		end, Module)
		EventRegistry:RegisterCallback("CinematicFrame.CinematicStopped", function()
			Module.cinematicPlaying = false
			if Module.reopenAfterCinematic and not Module:IsInstalled() then
				Module.reopenAfterCinematic = nil
				C_Timer.After(1, function()
					Module:OpenFirst()
				end)
			end
		end, Module)
	end

	-- Let the login settle, then greet a first-time user.
	C_Timer.After(3, function()
		if Module:IsInstalled() then
			return
		end
		if Module.cinematicPlaying or (InCinematic and InCinematic()) then
			Module.reopenAfterCinematic = true
			return
		end
		Module:OpenFirst()
	end)
end
