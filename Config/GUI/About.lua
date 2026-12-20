--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Config/GUI/About.lua
	Purpose:
		The About page. A header with the logo and version, where to find
		KkthnxUI (Discord, GitHub, CurseForge), how to support it, the people who helped build it and
		a letter of thanks.

		The game cannot open a web page, so each link sits in a box that selects
		itself on click, ready for Ctrl+C. Typing in a box puts the link back.

		Everything is placed by one pass that runs again whenever the page width
		changes, so the cards, columns and wrapped text stay lined up at any size.
-----------------------------------------------------------------------------]]

local K, L = KkthnxUI[1], KkthnxUI[3]

local GUI = K.GUI

local C_Timer = C_Timer
local CreateFrame = CreateFrame
local ipairs = ipairs
local math_floor = math.floor
local math_max = math.max
local string_find = string.find

local ACCENT = K.Colors.accent
local MUTED = K.Colors.muted
local POSITIVE = K.Colors.positive
local SECONDARY = K.Colors.secondary

-- The gold and blue K mark on a clear background, 256 pixels so it stays sharp.
local LOGO = "Interface\\AddOns\\KkthnxUI\\Media\\KkthnxUI_Forever_Logo"
-- Both from Tools/about-art.py. The sheet has four cells, the last one empty.
local DONATE_ICONS = "Interface\\AddOns\\KkthnxUI\\Media\\Textures\\DonateIcons"
local SANTA_HAT = "Interface\\AddOns\\KkthnxUI\\Media\\Holiday\\SantaHat"
local CLASS_SHEET = "Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES"

-- The card spacing every other page uses, and the 6 between bordered neighbours.
local TOP_PAD, CARD_GAP, PAD, GAP = 8, 14, 12, 6
-- Where a titled card's content starts, under its title and rule.
local BODY_TOP = 38

local LOGO_SIZE = 76
-- The santa hat: its band spans the flat top of the K's upright, and its underside
-- overlaps that edge by two pixels, so no gap shows wherever the page stops. The header is HAT_ROOM taller
-- with it, or the top of the page would cut it off.
local HAT_SIZE, HAT_X, HAT_Y, HAT_ROOM = 52, -4, 22, 8
local CHIP_SIZE = 28
local LINK_ROW = CHIP_SIZE + 10
local COPY_WIDTH = 64
local NAME_ICON = 14
local NAME_ROW = 20
local TILE_HEIGHT = 36

local LINKS = {
	{ label = "Discord", icon = "Achievement_GuildPerk_EverybodysFriend", url = "https://discord.gg/Rc9wcK9cAB", note = L["Chat, help and news"] },
	{ label = "GitHub", icon = "INV_Scroll_03", url = "https://github.com/Kkthnx-Wow/KkthnxUI-Forever", note = L["Source, bug reports and ideas"] },
	{ label = "CurseForge", icon = "INV_Crate_01", url = "https://www.curseforge.com/projects/1818563", note = L["Downloads and updates"] },
}

-- donate is the cell in the sheet above.
local SUPPORT = {
	{ label = "PayPal", donate = 1, url = "https://www.paypal.com/paypalme/kkthnxtv", note = L["A one-time donation"] },
	{ label = "Buy Me a Coffee", donate = 2, url = "https://buymeacoffee.com/kkthnx", note = L["Fuel for the late nights"] },
	{ label = "Ko-fi", donate = 3, url = "https://ko-fi.com/kkthnx", note = L["Leave a small tip"] },
}

-- Contributors and supporters, in the order they read. A class gives the name
-- its class icon, and its class colour unless the name brings colours of its own.
local CONTRIBUTORS = {
	{ name = "Aftermathh" },
	{ name = "Alteredcross", class = "ROGUE" },
	{ name = "Alza" },
	{ name = "Azilroka", class = "SHAMAN" },
	{ name = "|cff00c0faBenik|r" },
	{ name = "Blazeflack" },
	{ name = "Caellian" },
	{ name = "Caith" },
	{ name = "Cassamarra", class = "HUNTER" },
	{ name = "Darth Predator" },
	{ name = "Elv" },
	{ name = "|cffe31c73Faffi|r|cfffc4796GS|r", class = "PRIEST" },
	{ name = "Goldpaw", class = "DRUID" },
	{ name = "Haleth" },
	{ name = "Haste" },
	{ name = "Hungtar" },
	{ name = "Hydra" },
	{ name = "Ishtara" },
	{ name = "LightSpark" },
	{ name = "Magicnachos", class = "PRIEST" },
	{ name = "Merathilis", class = "DRUID" },
	{ name = "moerf", class = "WARLOCK" },
	{ name = "Nightcracker" },
	{ name = "P3lim" },
	{ name = "Palooza", class = "PRIEST" },
	{ name = "Rav99", class = "DEMONHUNTER" },
	{ name = "Roth" },
	{ name = "Shestak" },
	{ name = "|cff49caf5S|r|cff80c661i|r|cfffff461m|r|cfff6885fp|r|cffcd84b9y|r" },
	{ name = "siweia" },
}

local SPECIAL = {
	{ name = "All Beta Testers", color = "|cffccccff", icon = "INV_Misc_Wrench_01" },
	{ name = "Discord Community", color = "|cff6699ff", icon = "Achievement_GuildPerk_EverybodysFriend" },
	{ name = "GitHub Contributors", color = "|cff33cc33", icon = "INV_Scroll_03" },
}

-- Paragraphs of the closing letter. The first is the greeting.
local LETTER = {
	"To everyone who has supported KkthnxUI since the WOTLK days...",
	"None of this would be possible without the incredible people who have stood behind me, believed in this project, and stuck with me through every expansion, every challenge, and every moment of doubt.",
	"From those late nights in Northrend to the epic battles in the Shadowlands and beyond, you've been there. Through bug reports, feature requests, kind words, and unwavering loyalty, you made this journey possible.",
	"Your feedback shaped every feature. Your patience carried me through every setback. Your enthusiasm fueled every late-night coding session.",
	"KkthnxUI isn't just an addon, it's a community, a family built over years of shared adventures. Every line of code carries the spirit of everyone who believed this crazy dream could become reality.",
	"From the bottom of my heart, thank you. For your trust. For your friendship. For your support. For making this journey more than I ever imagined.",
	"Here's to many more years of adventure together!",
}

-- ---------------------------------------------------------------------------
-- Pieces
-- ---------------------------------------------------------------------------

-- The soft titled card the other pages use, so this page sits in the same frame.
local function Card(parent, title)
	local card = CreateFrame("Frame", nil, parent)
	K.GradientBG(card, 0.16, 0.17, 0.19, 0.55, 0.10, 0.10, 0.12, 0.55)
	if title then
		local text = card:CreateFontString(nil, "OVERLAY")
		K.SetFont(text, 13, "OUTLINE")
		text:SetTextColor(ACCENT[1], ACCENT[2], ACCENT[3])
		text:SetPoint("TOPLEFT", card, "TOPLEFT", PAD, -10)
		text:SetText(title)

		local rule = card:CreateTexture(nil, "ARTWORK")
		rule:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.25)
		rule:SetHeight(1)
		rule:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -28)
		rule:SetPoint("TOPRIGHT", card, "TOPRIGHT", -10, -28)
	end
	return card
end

-- A game icon in the framed chip the page list uses, or a cell of our own
-- donation sheet.
local function IconChip(parent, icon, size, donate)
	local chip = CreateFrame("Frame", nil, parent)
	chip:SetSize(size, size)
	K.GradientBG(chip, 0.16, 0.17, 0.19, 0.9, 0.10, 0.10, 0.12, 0.9)
	K.CreateBorder(chip)
	local texture = chip:CreateTexture(nil, "ARTWORK")
	texture:SetPoint("TOPLEFT", 1, -1)
	texture:SetPoint("BOTTOMRIGHT", -1, 1)
	if donate then
		texture:SetTexture(DONATE_ICONS)
		texture:SetTexCoord((donate - 1) / 4, donate / 4, 0, 1)
	else
		K.SetGUIIcon(texture, icon)
	end
	return chip
end

local function Text(parent, size, color, outline)
	local text = parent:CreateFontString(nil, "OVERLAY")
	K.SetFont(text, size, outline)
	text:SetJustifyH("LEFT")
	if color then
		text:SetTextColor(color[1], color[2], color[3])
	end
	return text
end

-- A small bordered tag for the header, sized to its text.
local function Tag(parent, label)
	local tag = CreateFrame("Frame", nil, parent)
	K.GradientBG(tag, 0.16, 0.17, 0.19, 0.9, 0.10, 0.10, 0.12, 0.9)
	K.CreateBorder(tag)
	local text = Text(tag, 11, SECONDARY)
	text:SetPoint("CENTER")
	text:SetText(label)
	tag:SetSize(math_floor(text:GetStringWidth() + 16 + 0.5), 20)
	return tag
end

-- The player portrait's class icon, else the creation sheet's; false if neither.
-- Atlas names are CamelCase, so DEATHKNIGHT is DeathKnight.
local PORTRAIT_CLASS = { DEATHKNIGHT = "DeathKnight", DEMONHUNTER = "DemonHunter" }

local function SetClassIcon(texture, class)
	local name = PORTRAIT_CLASS[class] or (class:sub(1, 1) .. class:sub(2):lower())
	local atlas = "UI-HUD-UnitFrame-Player-Portrait-ClassIcon-" .. name
	if GUI.HasAtlas(atlas) then
		texture:SetAtlas(atlas)
		return true
	end
	local coords = _G.CLASS_ICON_TCOORDS and _G.CLASS_ICON_TCOORDS[class]
	if coords then
		texture:SetTexture(CLASS_SHEET)
		texture:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
		return true
	end
	return false
end

-- A box holding one link. A click selects all of it, and any typing puts the
-- link back, so it can be copied but never edited by accident. The note under
-- the label says when the link is ready to copy.
local function LinkBox(parent, url, note, noteText)
	local edit = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
	edit:SetHeight(22)
	edit:SetAutoFocus(false)
	edit:SetText(url)
	edit:SetCursorPosition(0)
	K.SkinEditBox(edit)
	-- Keep the link off the box's border on both sides.
	edit:SetTextInsets(6, 6, 0, 0)

	edit:HookScript("OnEditFocusGained", function(self)
		self:HighlightText()
		note:SetText(L["Press Ctrl+C to copy"])
		note:SetTextColor(POSITIVE[1], POSITIVE[2], POSITIVE[3])
	end)
	edit:SetScript("OnMouseUp", function(self)
		self:SetFocus()
		self:HighlightText()
	end)
	edit:SetScript("OnTextChanged", function(self, userInput)
		if userInput then
			self:SetText(url)
			self:HighlightText()
		end
	end)
	edit:SetScript("OnEscapePressed", edit.ClearFocus)
	edit:SetScript("OnEnterPressed", edit.ClearFocus)
	edit:HookScript("OnEditFocusLost", function(self)
		self:HighlightText(0, 0)
		self:SetCursorPosition(0)
		note:SetText(noteText)
		note:SetTextColor(MUTED[1], MUTED[2], MUTED[3])
	end)
	return edit
end

-- A card with a line of text and a row for each link: icon, name, note, the box
-- and its Copy button.
local function LinkList(parent, title, hintText, links)
	local card = Card(parent, title)
	local hint = Text(card, 11, MUTED)
	hint:SetPoint("TOPLEFT", card, "TOPLEFT", PAD, -BODY_TOP)
	hint:SetText(hintText)

	local list = { card = card, hint = hint, rows = {}, boxes = {} }
	-- The note turns into this while its link is selected, so it needs room too.
	local measure = Text(card, 11)
	measure:SetText(L["Press Ctrl+C to copy"])
	local textWidth = measure:GetStringWidth()
	measure:Hide()
	for i, link in ipairs(links) do
		local chip = IconChip(card, link.icon, CHIP_SIZE, link.donate)

		local label = Text(card, 13)
		label:SetPoint("TOPLEFT", chip, "TOPRIGHT", 10, 1)
		label:SetText(link.label)

		local note = Text(card, 11, MUTED)
		note:SetPoint("BOTTOMLEFT", chip, "BOTTOMRIGHT", 10, -1)
		note:SetText(link.note)
		textWidth = math_max(textWidth, label:GetStringWidth(), note:GetStringWidth())

		local box = LinkBox(card, link.url, note, link.note)

		local copy = CreateFrame("Button", nil, card, "UIPanelButtonTemplate")
		copy:SetSize(COPY_WIDTH, 22)
		copy:SetText(L["Copy"])
		K.SkinButton(copy)
		copy:SetScript("OnClick", function()
			box:SetFocus()
			box:HighlightText()
		end)

		copy:SetPoint("RIGHT", card, "RIGHT", -PAD, 0)
		copy:SetPoint("TOP", chip, "TOP", 0, -3)
		box:SetPoint("RIGHT", copy, "LEFT", -GAP - 4, 0)
		list.rows[i], list.boxes[i] = chip, box
	end
	list.textWidth = textWidth
	return list
end

-- ---------------------------------------------------------------------------
-- Page
-- ---------------------------------------------------------------------------

GUI.CustomPanels = GUI.CustomPanels or {}

function GUI.CustomPanels.About(parent)
	-- Header: the logo on a faint accent wash, the name, the tagline and tags.
	local hero = CreateFrame("Frame", nil, parent)
	K.GradientBG(hero, ACCENT[1] * 0.45, ACCENT[2] * 0.45, ACCENT[3] * 0.45, 0.55, 0.10, 0.10, 0.12, 0.55)

	local room = GUI.IsHolidaySeason() and HAT_ROOM or 0
	local logo = hero:CreateTexture(nil, "ARTWORK")
	logo:SetSize(LOGO_SIZE, LOGO_SIZE)
	logo:SetPoint("LEFT", hero, "LEFT", PAD + 4, -room / 2)
	logo:SetTexture(LOGO)

	-- In December, like the rest of the decorations, the K wears a santa hat.
	if room > 0 then
		local hat = hero:CreateTexture(nil, "ARTWORK", nil, 1)
		hat:SetSize(HAT_SIZE, HAT_SIZE)
		hat:SetPoint("TOPLEFT", logo, "TOPLEFT", HAT_X, HAT_Y)
		hat:SetTexture(SANTA_HAT)
		-- Snapped, the two round to whole pixels on their own and can part.
		K.DisablePixelSnap(logo)
		K.DisablePixelSnap(hat)
	end

	local title = Text(hero, 22, nil, "OUTLINE")
	title:SetPoint("TOPLEFT", logo, "TOPRIGHT", 16, -2)
	title:SetText(K.BrandText())

	local tagline = Text(hero, 12, MUTED)
	tagline:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
	tagline:SetPoint("RIGHT", hero, "RIGHT", -PAD, 0)
	tagline:SetWordWrap(false)
	tagline:SetText(L["A clean, minimalist interface, rebuilt from the ground up for WoW Forever."])

	local tags = {
		Tag(hero, L["Version"] .. " " .. K.Version),
		Tag(hero, L["Build"] .. " " .. (K.Build or "?")),
		Tag(hero, L["By"] .. " Josh \"Kkthnx\" Russell"),
	}
	for i, tag in ipairs(tags) do
		if i == 1 then
			tag:SetPoint("BOTTOMLEFT", logo, "BOTTOMRIGHT", 16, 2)
		else
			tag:SetPoint("LEFT", tags[i - 1], "RIGHT", GAP, 0)
		end
	end

	-- Links, and under them the ways to support the work. Both cards are the same
	-- list, so their boxes share one column.
	local lists = {
		LinkList(parent, L["Links"], L["The game cannot open a browser. Click a link or Copy, press Ctrl+C, then paste it into your browser."], LINKS),
		LinkList(parent, L["Support KkthnxUI"], L["KkthnxUI is free. If you enjoy it and want to give something back, these are the ways to do it."], SUPPORT),
	}
	local textWidth = math_max(lists[1].textWidth, lists[2].textWidth)
	-- Every box starts past the longest label or note, so they line up as one
	-- column and never cover the text beside them.
	local boxOffset = math_floor(10 + textWidth + 14 + 0.5)
	for _, list in ipairs(lists) do
		for i, box in ipairs(list.boxes) do
			box:SetPoint("LEFT", list.rows[i], "RIGHT", boxOffset, 0)
		end
	end

	-- Contributors: a class icon slot on every name, empty for the ones without a
	-- class, so all the names start on the same line.
	local contributors = Card(parent, L["Thank You"])
	local tribute = Text(contributors, 12, SECONDARY)
	tribute:SetPoint("TOPLEFT", contributors, "TOPLEFT", PAD, -BODY_TOP)
	tribute:SetText(L["The people who built alongside me, shaped this UI and inspired it from the very start. KkthnxUI would not be here without them."])
	local cells = {}
	local widest = 0
	for i, entry in ipairs(CONTRIBUTORS) do
		local icon = contributors:CreateTexture(nil, "ARTWORK")
		icon:SetSize(NAME_ICON, NAME_ICON)
		icon:SetShown(entry.class ~= nil and SetClassIcon(icon, entry.class))

		local text = Text(contributors, 12)
		text:SetWordWrap(false)
		local name = entry.name
		if entry.class and not string_find(name, "|c", 1, true) then
			name = K.ClassColorHex(entry.class) .. name .. "|r"
		end
		text:SetText(name)
		text:SetPoint("LEFT", icon, "RIGHT", 6, 0)
		widest = math_max(widest, text:GetStringWidth())
		cells[i] = icon
	end
	local nameColumn = math_floor(NAME_ICON + 6 + widest + 24)

	-- Special thanks: one bordered tile each, sharing the width.
	local special = Card(parent, L["Special Thanks"])
	local tiles = {}
	for i, entry in ipairs(SPECIAL) do
		local tile = CreateFrame("Frame", nil, special)
		tile:SetHeight(TILE_HEIGHT)
		K.GradientBG(tile, 0.16, 0.17, 0.19, 0.9, 0.10, 0.10, 0.12, 0.9)
		K.CreateBorder(tile)

		local chip = IconChip(tile, entry.icon, TILE_HEIGHT - 12)
		chip:SetPoint("LEFT", tile, "LEFT", 6, 0)

		local text = Text(tile, 12)
		text:SetPoint("LEFT", chip, "RIGHT", 8, 0)
		text:SetPoint("RIGHT", tile, "RIGHT", -6, 0)
		text:SetWordWrap(false)
		text:SetText(entry.color .. entry.name .. "|r")
		tiles[i] = tile
	end

	-- The letter, signed at the bottom right.
	local letter = Card(parent, L["Forever Grateful"])
	local paragraphs = {}
	for i, body in ipairs(LETTER) do
		local paragraph = Text(letter, i == 1 and 13 or 12, i == 1 and SECONDARY or nil)
		paragraph:SetJustifyV("TOP")
		paragraph:SetSpacing(2)
		paragraph:SetText(body)
		paragraphs[i] = paragraph
	end

	local signoff = Text(letter, 12, MUTED)
	signoff:SetJustifyH("RIGHT")
	signoff:SetText(L["With endless gratitude and love,"])

	local signature = Text(letter, 18, ACCENT, "OUTLINE")
	signature:SetJustifyH("RIGHT")
	signature:SetText("Kkthnx")

	local heartAtlas = "GarrisonTroops-Health"
	if GUI.HasAtlas(heartAtlas) then
		local heart = letter:CreateTexture(nil, "ARTWORK")
		heart:SetSize(16, 16)
		heart:SetAtlas(heartAtlas)
		heart:SetPoint("RIGHT", signature, "LEFT", -6, 0)
	end

	-- One pass places everything for the page width.
	local function Place()
		local width = math_floor(parent:GetWidth())
		if width < 100 then
			return
		end
		local inner = width - PAD * 2
		local y = TOP_PAD

		-- Header.
		hero:ClearAllPoints()
		hero:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -y)
		hero:SetSize(width, LOGO_SIZE + PAD * 2 + room)
		y = y + hero:GetHeight() + CARD_GAP

		-- Links and support.
		for _, list in ipairs(lists) do
			list.hint:SetWidth(inner)
			local rowTop = BODY_TOP + math_floor(list.hint:GetStringHeight() + 0.5) + 10
			for i, chip in ipairs(list.rows) do
				chip:ClearAllPoints()
				chip:SetPoint("TOPLEFT", list.card, "TOPLEFT", PAD, -(rowTop + (i - 1) * LINK_ROW))
			end
			list.card:ClearAllPoints()
			list.card:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -y)
			list.card:SetSize(width, rowTop + #list.rows * LINK_ROW - 10 + PAD)
			y = y + list.card:GetHeight() + CARD_GAP
		end

		-- Contributors, as many columns as fit, spread across the full width.
		tribute:SetWidth(inner)
		local namesTop = BODY_TOP + math_floor(tribute:GetStringHeight() + 0.5) + 12
		local columns = math_max(1, math_floor(inner / nameColumn))
		local columnWidth = inner / columns
		for i, icon in ipairs(cells) do
			local column = (i - 1) % columns
			local row = math_floor((i - 1) / columns)
			icon:ClearAllPoints()
			icon:SetPoint("TOPLEFT", contributors, "TOPLEFT", PAD + math_floor(column * columnWidth), -(namesTop + row * NAME_ROW))
		end
		local rows = math_floor((#cells - 1) / columns) + 1
		contributors:ClearAllPoints()
		contributors:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -y)
		contributors:SetSize(width, namesTop + rows * NAME_ROW + PAD - 4)
		y = y + contributors:GetHeight() + CARD_GAP

		-- Special thanks, the tiles sharing the width with a 6 gap.
		local tileWidth = (inner - GAP * (#tiles - 1)) / #tiles
		for i, tile in ipairs(tiles) do
			tile:ClearAllPoints()
			tile:SetPoint("TOPLEFT", special, "TOPLEFT", PAD + math_floor((i - 1) * (tileWidth + GAP)), -BODY_TOP)
			tile:SetWidth(math_floor(tileWidth))
		end
		special:ClearAllPoints()
		special:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -y)
		special:SetSize(width, BODY_TOP + TILE_HEIGHT + PAD)
		y = y + special:GetHeight() + CARD_GAP

		-- Letter.
		local textY = BODY_TOP
		for _, paragraph in ipairs(paragraphs) do
			paragraph:ClearAllPoints()
			paragraph:SetPoint("TOPLEFT", letter, "TOPLEFT", PAD, -textY)
			paragraph:SetWidth(inner)
			textY = textY + math_floor(paragraph:GetStringHeight() + 0.5) + 10
		end
		textY = textY + 4
		signoff:ClearAllPoints()
		signoff:SetPoint("TOPRIGHT", letter, "TOPRIGHT", -PAD, -textY)
		textY = textY + math_floor(signoff:GetStringHeight() + 0.5) + 6
		signature:ClearAllPoints()
		signature:SetPoint("TOPRIGHT", letter, "TOPRIGHT", -PAD, -textY)
		textY = textY + math_floor(signature:GetStringHeight() + 0.5)
		letter:ClearAllPoints()
		letter:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -y)
		letter:SetSize(width, textY + PAD + 2)
		y = y + letter:GetHeight()

		parent:SetHeight(y + 10)
		parent.KKUI_placedWidth = parent:GetWidth()
	end
	parent.KKUI_Place = Place
	Place()
	-- Fonts can report sizes a frame late on first show, so place once more.
	C_Timer.After(0, Place)
end
