--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Skins/Professions.lua
	Purpose:
		Restyle the profession rank bars ("Skinning 94/150") with the UI's bar
		texture, a dark trough and our border, in a colour per profession. The
		bars live in the profession book page of the professions window, and one
		sits on the crafting page.

		Blizzard draws these bars as an animated art strip clipped by a mask, not
		as a StatusBar, and picks the strip from the profession. That art is
		hidden, and a StatusBar of ours sits over it. Blizzard's rank text stays
		in place on top, with its own colour, so the red trial cap note still
		shows. Only textures and the bar's own child frames are touched: the
		spell buttons and the Unlearn button are left alone.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:NewModule("ProfessionsSkin")

local _G = _G
local ipairs = ipairs
local type = type
local min = math.min
local max = math.max
local hooksecurefunc = hooksecurefunc
local CreateFrame = CreateFrame

local BAR_HEIGHT = 14
-- The trough takes a dark shade of the bar's colour, the same values as the
-- unit frame bars, so an almost empty bar still reads as its profession.
local BACKDROP_TINT = 0.22
local BACKDROP_ALPHA = 0.9

-- Enum.Profession values. The client's enum is used when it is there, the
-- numbers are its documented values for a client or a test without it.
local Profession = (_G.Enum and _G.Enum.Profession) or {}
local function P(name, fallback)
	local value = Profession[name]
	if type(value) ~= "number" then
		return fallback
	end
	return value
end

-- Blizzard has no colour per profession, only a fill art strip per profession
-- (Skillbar_Fill_Flipbook_<Profession>). Each colour here follows the hue of
-- that strip, measured from the profession's ProfessionsFX sheet, lifted to
-- the brightness and saturation of the rest of the palette so it reads on our
-- dark trough. Skinning is the exception: its sheet is leather brown, but the
-- game shows its bar teal, and brown would match Leatherworking.
local COLORS = {
	[P("FirstAid", 0)] = { 0.84, 0.30, 0.30 }, -- bandage red, no art sheet
	[P("Blacksmithing", 1)] = { 0.89, 0.45, 0.18 }, -- forge orange
	[P("Leatherworking", 2)] = { 0.70, 0.47, 0.30 }, -- tanned leather
	[P("Alchemy", 3)] = { 0.74, 0.36, 0.82 }, -- potion violet
	[P("Herbalism", 4)] = { 0.50, 0.74, 0.31 }, -- leaf green
	[P("Cooking", 5)] = { 0.92, 0.66, 0.33 }, -- warm amber
	[P("Mining", 6)] = { 0.66, 0.60, 0.52 }, -- stone and ore
	[P("Tailoring", 7)] = { 0.38, 0.44, 0.88 }, -- dyed indigo
	[P("Engineering", 8)] = { 0.78, 0.68, 0.40 }, -- brass
	[P("Enchanting", 9)] = { 0.66, 0.54, 0.95 }, -- arcane lavender
	[P("Fishing", 10)] = { 0.32, 0.62, 0.82 }, -- water blue
	[P("Skinning", 11)] = { 0.26, 0.66, 0.62 }, -- teal, as the game shows it
	[P("Jewelcrafting", 12)] = { 0.88, 0.40, 0.60 }, -- gem rose
	[P("Inscription", 13)] = { 0.58, 0.70, 0.54 }, -- sage ink
	[P("Archaeology", 14)] = { 0.78, 0.67, 0.48 }, -- sand
}

-- When the profession info has no profession enum, its skill line still says
-- which one it is. These are the base skill lines.
local SKILL_LINES = {
	[129] = P("FirstAid", 0),
	[164] = P("Blacksmithing", 1),
	[165] = P("Leatherworking", 2),
	[171] = P("Alchemy", 3),
	[182] = P("Herbalism", 4),
	[185] = P("Cooking", 5),
	[186] = P("Mining", 6),
	[197] = P("Tailoring", 7),
	[202] = P("Engineering", 8),
	[333] = P("Enchanting", 9),
	[356] = P("Fishing", 10),
	[393] = P("Skinning", 11),
	[755] = P("Jewelcrafting", 12),
	[773] = P("Inscription", 13),
	[794] = P("Archaeology", 14),
}

-- A profession we have no colour for takes the theme accent.
local FALLBACK = K.Colors.accent

Module.Colors = COLORS
Module.Fallback = FALLBACK

-- The colour for a ProfessionInfo table: by its profession enum, else by its
-- skill line or the parent's, else the fallback. Never by name, which is
-- localized.
function Module.ColorFor(info)
	if not info then
		return FALLBACK
	end
	local profession = info.profession
	if profession == nil then
		profession = SKILL_LINES[info.professionID] or SKILL_LINES[info.parentProfessionID]
	end
	return (profession ~= nil and COLORS[profession]) or FALLBACK
end

local fills = {}

-- Our bar over Blizzard's, below the rank text.
local function Style(bar)
	if fills[bar] then
		return fills[bar]
	end

	local fill = CreateFrame("StatusBar", nil, bar)
	local anchor = bar.Rank or bar
	fill:SetPoint("LEFT", anchor, "LEFT", 2, 0)
	fill:SetPoint("RIGHT", anchor, "RIGHT", -2, 0)
	fill:SetHeight(BAR_HEIGHT)
	fill:SetFrameLevel(bar:GetFrameLevel() + 1)
	fill:SetMinMaxValues(0, 1)
	fill:SetValue(0)

	local texture = K.GetTexture(C.Unitframe.Texture)
	fill:SetStatusBarTexture(texture)

	local trough = fill:CreateTexture(nil, "BACKGROUND", nil, -7)
	trough:SetAllPoints(fill)
	K.SetTextureAsset(trough, texture)
	K.DisablePixelSnap(trough)
	fill.trough = trough
	K.CreateBorder(fill, nil, nil, true)

	-- The rank text and the expansion menu must stay above our bar.
	for _, child in ipairs({ bar.Rank, bar.ExpansionDropdownButton }) do
		if type(child) == "table" and child.SetFrameLevel then
			child:SetFrameLevel(max(child:GetFrameLevel(), fill:GetFrameLevel() + 1))
		end
	end

	-- Blizzard's plate, frame and art fill. None of them is given an alpha by
	-- Blizzard's code, so this holds.
	for _, key in ipairs({ "Background", "Border", "Fill" }) do
		local region = bar[key]
		if region and region.SetAlpha then
			region:SetAlpha(0)
		end
	end

	fills[bar] = fill
	return fill
end

local function Paint(fill, color)
	fill:SetStatusBarColor(color[1], color[2], color[3])
	local trough = fill.trough
	if C.Unitframe.BarBackdrop then
		trough:SetVertexColor(color[1] * BACKDROP_TINT, color[2] * BACKDROP_TINT, color[3] * BACKDROP_TINT, BACKDROP_ALPHA)
	else
		local bg = K.Colors.bg
		trough:SetVertexColor(bg[1], bg[2], bg[3], BACKDROP_ALPHA)
	end
end

-- Runs after every Blizzard Update. The flare is shown again by Blizzard each
-- time the profession changes, so it is hidden here every time.
local function AfterUpdate(bar, info)
	local fill = Style(bar)
	if bar.Flare then
		bar.Flare:Hide()
	end
	if not info then
		return
	end

	local ratio = 0
	local level, cap = info.skillLevel, info.maxSkillLevel
	if level and cap and cap > 0 then
		ratio = min(level / cap, 1)
	end
	fill:SetValue(ratio)
	Paint(fill, Module.ColorFor(info))
end
Module.AfterUpdate = AfterUpdate

local hooked = {}
local function HookBar(bar)
	if not bar or hooked[bar] or not bar.Update then
		return
	end
	hooked[bar] = true
	Style(bar)
	hooksecurefunc(bar, "Update", AfterUpdate)
end
Module.HookBar = HookBar

local BOOK_SLOTS = { "PrimaryProfession1", "PrimaryProfession2", "SecondaryProfession1", "SecondaryProfession2", "SecondaryProfession3" }

local function HookBook(book)
	local content = book and book.ProfessionsContentFrame
	if not content then
		return
	end
	for _, key in ipairs(BOOK_SLOTS) do
		local slot = content[key]
		HookBar(slot and slot.StatusBar)
	end
end

-- The professions window: its book page (the one Forever shows) and the rank
-- bar on the crafting and order pages.
local function SetupProfessions()
	local frame = _G.ProfessionsFrame
	if not frame then
		return
	end
	HookBook(frame.BookPage)
	HookBar(frame.CraftingPage and frame.CraftingPage.RankBar)
	local orders = frame.OrdersPage
	HookBar(orders and orders.OrderView and orders.OrderView.RankBar)
end

-- The stand-alone book window, which clients other than Forever build.
local function SetupBook()
	HookBook(_G.ProfessionsBookFrame)
end

function Module:OnEnable()
	if not (C.Skins and C.Skins.Professions) then
		return
	end
	local EventUtil = _G.EventUtil
	if not (EventUtil and EventUtil.ContinueOnAddOnLoaded) then
		return
	end
	EventUtil.ContinueOnAddOnLoaded("Blizzard_Professions", SetupProfessions)
	EventUtil.ContinueOnAddOnLoaded("Blizzard_ProfessionsBook", SetupBook)
end
