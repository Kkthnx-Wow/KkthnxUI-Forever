--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Core/Media.lua
	Purpose:
		Central media registry. Stored on C.Media (never a saved profile) so it
		survives config rebuilds. Accessors fall back to LibSharedMedia when a
		requested name is not one of ours.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local ipairs = ipairs
local pairs = pairs
local floor = math.floor
local media = K.MediaFolder

-- Two copies of the library can be in play. Ours is embedded under a suffixed
-- name so it can never fight another addon's, but a private copy shares nothing:
-- every other addon publishes into and reads from the real LibSharedMedia-3.0. So
-- prefer the real one whenever some addon has brought it along, and fall back to
-- our own when we are running alone, which at least keeps Fetch working.
K.LibSharedMedia = LibStub and (LibStub("LibSharedMedia-3.0", true) or LibStub("LibSharedMedia-3.0-KkthnxUI", true))

C.Media = {
	Fonts = {
		Normal = STANDARD_TEXT_FONT,
		Combat = _G.DAMAGE_TEXT_FONT or STANDARD_TEXT_FONT,
	},
	-- Every bar texture we actually ship. Most of these sat in Media/Statusbars
	-- unlisted, so they were on disk but could never be picked.
	Statusbars = {
		["KkthnxUI Blizzard"] = media .. "Statusbars\\KkthnxUI_Blizzard.tga",
		-- The default. The name stays as it was when this was an atlas, since the
		-- defaults and saved profiles refer to it by that name.
		["KkthnxUI Forever"] = media .. "Statusbars\\KkthnxUI_Forever.tga",
		["KkthnxUI Metallic"] = media .. "Statusbars\\KkthnxUI_Metallic.tga",
		["KkthnxUI Minimal"] = media .. "Statusbars\\KkthnxUI_Minimal.tga",
		AltzUI = media .. "Statusbars\\AltzUI.tga",
		AsphyxiaUI = media .. "Statusbars\\AsphyxiaUI.tga",
		AzeriteUI = media .. "Statusbars\\AzeriteUI.tga",
		Blank = media .. "Statusbars\\Blank.tga",
		Clean = media .. "Statusbars\\Clean.tga",
		Flat = media .. "Statusbars\\Flat.tga",
		Glamour7 = media .. "Statusbars\\Glamour7.tga",
		GoldpawUI = media .. "Statusbars\\GoldpawUI.tga",
		Kui = media .. "Statusbars\\KuiStatusbar.tga",
		KuiBright = media .. "Statusbars\\KuiStatusbarBright.tga",
		Neal = media .. "Statusbars\\Neal.tga",
		Ohi_Dragon = media .. "Statusbars\\Ohi_Dragon.tga",
		Palooza = media .. "Statusbars\\Palooza.tga",
		PinkGradient = media .. "Statusbars\\PinkGradient.tga",
		Rain = media .. "Statusbars\\Rain.tga",
		SkullFlowerUI = media .. "Statusbars\\SkullFlowerUI.tga",
		Tukui = media .. "Statusbars\\ElvTukui.tga",
		Water = media .. "Statusbars\\Water.tga",
		Wglass = media .. "Statusbars\\Wglass.tga",
		ZorkUI = media .. "Statusbars\\ZorkUI.tga",
	},
	Textures = {
		White8x8 = "Interface\\BUTTONS\\WHITE8X8",
		-- The spark on the moving edge of a bar, gold, for thin, medium and tall
		-- bars. K.SetSpark picks one. Built by Tools/sparks.py.
		SparkSmall = media .. "Textures\\Spark_Small.tga",
		SparkMedium = media .. "Textures\\Spark_Medium.tga",
		SparkLarge = media .. "Textures\\Spark_Large.tga",
		-- The UI icon sheet: white, so each icon takes the palette colour it is
		-- drawn in. Set one by name with K.Icon.
		UIIcons = media .. "Textures\\UIIcons.tga",
	},
	Sounds = {},
}

-- Cursor trail art, in the order the options list it. Every atlas here is on
-- the Forever client. White and soft art takes the trail colour cleanly, gold or
-- orange art blends with it. The first four keep their old keys, so a saved
-- shape still resolves.
C.Media.TrailGlows = {
	{ key = "Glow", text = "Soft Glow", file = [[Interface\GLUES\Models\UI_Draenei\GenericGlow64]] },
	{ key = "Spark", text = "Star", file = [[Interface\Cooldown\star4]] },
	{ key = "Ping", text = "Ping", file = [[Interface\Cooldown\ping4]] },
	{ key = "Streak", text = "Streak", file = [[Interface\CastingBar\UI-CastingBar-Spark]] },
	{ key = "IconGlow", text = "Halo", atlas = "AftLevelup-WhiteIconGlow" },
	{ key = "Orb", text = "Orb", atlas = "Artifacts-Anim-Orb" },
	{ key = "SpikeyGlow", text = "Spiky Glow", atlas = "ChallengeMode-WhiteSpikeyGlow" },
	{ key = "StarBurst", text = "Star Burst", atlas = "AftLevelup-WhiteStarBurst" },
	{ key = "NodeGlow", text = "Node Glow", atlas = "heartofazeroth-node-glow" },
	{ key = "Dot", text = "Dot", atlas = "common-radiobutton-dot" },
	{ key = "Ember", text = "Ember", atlas = "XPBarAnim-OrangeSpark" },
}
C.Media.TrailRibbons = {
	{ key = "GlowLine", text = "Glow Line", atlas = "Cast_Standard_LineGlow" },
	{ key = "LevelLine", text = "Level Up Line", atlas = "AftLevelup-GlowLine" },
	{ key = "XPTrail", text = "Comet Tail", atlas = "XPBarAnim-OrangeTrail" },
	{ key = "XPGlow", text = "Soft Band", atlas = "XPBarAnim-OrangeGlow" },
	{ key = "Channel", text = "Channel Spark", atlas = "Azerite-SmallChannel-Spark" },
	{ key = "Solid", text = "Solid", file = [[Interface\Buttons\WHITE8X8]] },
}

-- Look an entry up by key in one of the lists above.
function K.FindTrailArt(list, key)
	for _, entry in ipairs(list) do
		if entry.key == key then
			return entry
		end
	end
	return list[1]
end

-- Put a trail entry on a texture or line, atlas or file.
function K.SetTrailArt(region, entry)
	if entry.atlas then
		region:SetAtlas(entry.atlas, false)
	else
		region:SetTexture(entry.file)
		-- SetAtlas leaves its crop behind and SetTexture keeps it, so a region that
		-- showed an atlas before would draw only that corner of the new file.
		region:SetTexCoord(0, 1, 0, 1)
	end
end

-- Dress a texture as the spark of a bar this tall, and size it. Call it again when
-- the height changes. Placing it is up to the caller. Set inside on a bar with a
-- border: tips reaching past it would show as loose dots on the far side of the
-- border. Without it they reach a little past the bar.
function K.SetSpark(spark, barHeight, inside)
	local textures = C.Media.Textures
	local file, width = textures.SparkLarge, 28
	if barHeight <= 10 then
		file, width = textures.SparkSmall, 12
	elseif barHeight <= 20 then
		file, width = textures.SparkMedium, 20
	end
	spark:SetTexture(file)
	spark:SetBlendMode("ADD")
	if inside then
		-- The art tapers to a point at both ends. Only the middle is used, so the
		-- line is as bright and nearly as wide at the border as in the middle.
		spark:SetTexCoord(0, 1, 0.26, 0.74)
		spark:SetSize(width, barHeight)
	else
		spark:SetTexCoord(0, 1, 0, 1)
		spark:SetSize(width, barHeight + 2 * math.max(2, math.floor(barHeight * 0.15 + 0.5)))
	end
end

-- Give a spark a colour of its own. The gold goes first, or it muddies the tint.
function K.TintSpark(spark, r, g, b, a)
	spark:SetDesaturated(true)
	spark:SetVertexColor(r, g, b, a or 1)
end

local statusbars = C.Media.Statusbars
local fonts = C.Media.Fonts

-- Bar textures that are atlas names rather than files. A StatusBar takes either
-- through SetStatusBarTexture, but a plain Texture needs SetAtlas for these, and
-- they are never handed to other addons as a file path. Every bar we ship is a
-- file today, so this is empty. It stays because the unit frame bars and
-- K.SyncSharedMedia ask it, and an atlas bar added here needs nothing else.
K.StatusbarAtlases = {}

-- Put a bar texture from the list above on a plain Texture region.
function K.SetTextureAsset(texture, asset)
	if K.StatusbarAtlases[asset] then
		texture:SetAtlas(asset, false)
	else
		texture:SetTexture(asset)
	end
end

-- Where each UI icon sits in UIIcons.tga, as column and row of its 32 px
-- cell in the 256 px sheet. Tools/ui-icons.py builds the sheet in this order.
local ICON_CELLS = {
	["arrow-up"] = { 0, 0 },
	["arrow-down"] = { 1, 0 },
	["arrow-left"] = { 2, 0 },
	["arrow-right"] = { 3, 0 },
	["triangle-up"] = { 4, 0 },
	["triangle-down"] = { 5, 0 },
	["triangle-left"] = { 6, 0 },
	["triangle-right"] = { 7, 0 },
	["chevron-up"] = { 0, 1 },
	["chevron-down"] = { 1, 1 },
	["chevron-left"] = { 2, 1 },
	["chevron-right"] = { 3, 1 },
	["double-up"] = { 4, 1 },
	["double-down"] = { 5, 1 },
	["double-left"] = { 6, 1 },
	["double-right"] = { 7, 1 },
	["grip-wide"] = { 0, 2 },
	["grip-tall"] = { 1, 2 },
	["grip-ribbed-wide"] = { 2, 2 },
	["grip-ribbed-tall"] = { 3, 2 },
	["grip-flat-wide"] = { 4, 2 },
	["grip-flat-tall"] = { 5, 2 },
	["lock"] = { 6, 2 },
	["reset"] = { 7, 2 },
	["gear"] = { 0, 3 },
	["warning"] = { 1, 3 },
}

-- Tex coords for each icon, left, right, top, bottom.
local ICON_STEP = 32 / 256
K.IconCoords = {}
for name, cell in pairs(ICON_CELLS) do
	local x, y = cell[1] * ICON_STEP, cell[2] * ICON_STEP
	K.IconCoords[name] = { x, x + ICON_STEP, y, y + ICON_STEP }
end

-- Put a UI icon on a texture. Returns false, and leaves the texture alone,
-- for a name the sheet does not have.
function K.Icon(texture, name)
	local coords = texture and K.IconCoords[name]
	if not coords then
		return false
	end
	texture:SetTexture(C.Media.Textures.UIIcons)
	texture:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
	return true
end

-- The player's own coin art, used for money everywhere the Coin Icons option
-- reaches: our text, chat lines and Blizzard's money buttons.
K.CoinTextures = {
	Gold = media .. "Textures\\Coin_Gold.tga",
	Silver = media .. "Textures\\Coin_Silver.tga",
	Copper = media .. "Textures\\Coin_Copper.tga",
}
local GOLD_ICON = "|T" .. K.CoinTextures.Gold .. ":0|t"
local SILVER_ICON = "|T" .. K.CoinTextures.Silver .. ":0|t"
local COPPER_ICON = "|T" .. K.CoinTextures.Copper .. ":0|t"

local function BlizzardCoins(copper)
	return C_CurrencyInfo.GetCoinTextureString(copper)
end

-- Money as text, laid out like C_CurrencyInfo.GetCoinTextureString: only the
-- coins that are not zero, "0" and a copper for nothing at all, and thousands
-- separators in the gold. The icons take the text height (:0) so they sit right
-- in any font size. Money is never a secret value in the API docs, but anything
-- that is not a plain number still goes to Blizzard, which can take a secret
-- where arithmetic here could not.
function K.CoinString(copper)
	if not (C.Chat and C.Chat.CoinIcons) or type(copper) ~= "number" or K.IsSecret(copper) then
		return BlizzardCoins(copper)
	end
	if copper < 0 then
		return "-" .. K.CoinString(-copper)
	end
	copper = floor(copper)
	local gold = floor(copper / 10000)
	local silver = floor(copper / 100) % 100
	copper = copper % 100

	local text = ""
	if gold > 0 then
		text = (BreakUpLargeNumbers and BreakUpLargeNumbers(gold) or gold) .. GOLD_ICON
	end
	if silver > 0 then
		text = (text ~= "" and text .. " " or "") .. silver .. SILVER_ICON
	end
	if copper > 0 or text == "" then
		text = (text ~= "" and text .. " " or "") .. copper .. COPPER_ICON
	end
	return text
end

-- Blizzard's coin pictures in text, as the game's money formatters and other
-- addons write them: |TInterface\MoneyFrame\UI-GoldIcon:14:14:2:0|t, and the
-- atlas form this client uses in tooltips, |A:coin-gold:14:14:2:0|a. Matched in
-- lower case with either slash, so any spelling, size or offset counts.
local BLIZZARD_COINS = {
	goldicon = GOLD_ICON,
	silvericon = SILVER_ICON,
	coppericon = COPPER_ICON,
	["coin-gold"] = GOLD_ICON,
	["coin-silver"] = SILVER_ICON,
	["coin-copper"] = COPPER_ICON,
}

local function SwapFileCoin(inner)
	local kind = inner:match("^[^:]*"):lower():match("moneyframe[\\/]ui%-(%a+)")
	return kind and BLIZZARD_COINS[kind]
end

local function SwapAtlasCoin(atlas)
	return BLIZZARD_COINS[atlas:lower()]
end

-- The text with our coins in place of Blizzard's. Not for secret text.
function K.CoinMarkup(text)
	if text:find("|T", 1, true) then
		text = text:gsub("|T([^|]-)|t", SwapFileCoin)
	end
	if text:find("|A", 1, true) then
		text = text:gsub("|A:([^:|]+)[^|]*|a", SwapAtlasCoin)
	end
	return text
end

-- Resolve a statusbar texture by name, falling back to LSM then our default.
function K.GetTexture(name)
	if statusbars[name] then
		return statusbars[name]
	end
	if K.LibSharedMedia then
		local hit = K.LibSharedMedia:Fetch("statusbar", name, true)
		if hit then
			return hit
		end
	end
	-- A name we no longer ship (the old "KkthnxUI" bar) or a removed shared
	-- texture lands here, so this must be a texture that exists.
	return statusbars["KkthnxUI Forever"]
end

-- Resolve a font by name, falling back to LSM then the game font.
function K.GetFont(name)
	if not name then
		return fonts.Normal
	end
	if fonts[name] then
		return fonts[name]
	end
	if K.LibSharedMedia then
		local hit = K.LibSharedMedia:Fetch("font", name, true)
		if hit then
			return hit
		end
	end
	return fonts.Normal
end

-- Borders are deliberately absent from both directions below. Ours are a single
-- strip holding all eight edge pieces, cropped by K.CreateBorder, not the edgeFile
-- a shared border is. Publishing ours would hand other addons a texture they would
-- draw wrong, and pulling theirs in would fill our border dropdown with entries
-- that cannot render in our frames.
local SHARED_TYPES = {
	{ "statusbar", statusbars },
	{ "font", fonts },
	{ "sound", C.Media.Sounds },
}

-- Publish our media so other addons can pick it, then pull in everything they have
-- registered so it shows up in our own dropdowns. Ours win a name clash, since a
-- name in C.Media is what our defaults refer to.
function K.SyncSharedMedia()
	local LSM = K.LibSharedMedia
	if not LSM then
		return
	end

	for _, entry in pairs(SHARED_TYPES) do
		local mediatype, tbl = entry[1], entry[2]
		for name, path in pairs(tbl) do
			-- An atlas name is not a file, and another addon would draw it blank.
			if not (mediatype == "statusbar" and K.StatusbarAtlases[path]) then
				LSM:Register(mediatype, name, path)
			end
		end
	end

	for _, entry in pairs(SHARED_TYPES) do
		local mediatype, tbl = entry[1], entry[2]
		local shared = LSM:HashTable(mediatype)
		if shared then
			for name, path in pairs(shared) do
				if tbl[name] == nil then
					tbl[name] = path
				end
			end
		end
	end
end

K.SyncSharedMedia()

-- Addons that load after us register their media later, so pick those up as they
-- arrive rather than only taking a snapshot at login. The callback names the one
-- entry just added, so only that is copied. A full sync per entry made a media
-- pack of a few hundred files rescan every table a few hundred times at load.
local SHARED_BY_TYPE = {}
for _, entry in pairs(SHARED_TYPES) do
	SHARED_BY_TYPE[entry[1]] = entry[2]
end

local function WatchSharedMedia()
	if K.LibSharedMedia and K.LibSharedMedia.RegisterCallback then
		K.LibSharedMedia.RegisterCallback(K, "LibSharedMedia_Registered", function(_, mediatype, key)
			local tbl = SHARED_BY_TYPE[mediatype]
			if tbl and key and tbl[key] == nil then
				tbl[key] = K.LibSharedMedia:Fetch(mediatype, key, true)
			end
		end)
	end
end

WatchSharedMedia()

-- The addon that brings the real library can load after us. Move over to it as
-- soon as it is there, or neither side would ever see the other's media.
if LibStub and not LibStub("LibSharedMedia-3.0", true) then
	local finder = CreateFrame("Frame")
	finder:RegisterEvent("ADDON_LOADED")
	finder:SetScript("OnEvent", function(self)
		local real = LibStub("LibSharedMedia-3.0", true)
		if not real then
			return
		end
		self:UnregisterAllEvents()
		K.LibSharedMedia = real
		K.SyncSharedMedia()
		WatchSharedMedia()
	end)
end
