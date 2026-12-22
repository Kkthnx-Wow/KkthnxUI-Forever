--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Core/API.lua
	Purpose:
		Engine level helpers used everywhere: player info, pixel perfect
		scaling, colors, fonts, printing, and small utility creators.
		Kept dependency free so it can load right after the engine.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

-- ---------------------------------------------------------------------------
-- Local caching
-- ---------------------------------------------------------------------------

local _G = _G
local next = next
local select = select
local type = type
local tostring = tostring
local floor = math.floor
local ceil = math.ceil
local max = math.max
local min = math.min
local format = string.format
local strfind = string.find

local CreateFrame = CreateFrame
local UIParent = UIParent
local GetPhysicalScreenSize = GetPhysicalScreenSize
local InCombatLockdown = InCombatLockdown
local UnitCanAttack = UnitCanAttack
local UnitEffectiveLevel = UnitEffectiveLevel
local UnitLevel = UnitLevel

-- ---------------------------------------------------------------------------
-- Player info
-- ---------------------------------------------------------------------------

local name, realm = UnitName("player"), GetRealmName()
local _, class = UnitClass("player")
local _, race = UnitRace("player")
local faction = UnitFactionGroup("player")

K.Name = name
K.Realm = realm
K.Class = class
K.Race = race
K.Faction = faction

-- K.ClassColor, the player's class colour, is set in Core/Palette.lua with the
-- rest of the theme's class colours.

-- One hidden frame for parking Blizzard frames we replace. A frame parented here
-- is never drawn, however often Blizzard shows it.
K.HiddenParent = CreateFrame("Frame", "KKUI_HiddenParent", UIParent)
K.HiddenParent:SetAllPoints(UIParent)
K.HiddenParent:Hide()

K.MediaFolder = "Interface\\AddOns\\KkthnxUI\\Media\\"

-- ---------------------------------------------------------------------------
-- Printing
-- ---------------------------------------------------------------------------

-- The "KkthnxUI Forever:" chat prefix, built on first use because the palette
-- (Core/Palette.lua) loads after this file.
local titleTag
local function TitleTag()
	if not titleTag then
		titleTag = K.BrandText() .. ": "
	end
	return titleTag
end

-- Chat output goes through the default chat frame and not the global print. The
-- global one is handled on the C side and taints the chat frame, and a tainted
-- chat frame is how a whisper window ends up opening from tainted code. Output is
-- also dropped where addon chat is restricted, in raid combat and combat in a
-- battleground or arena, since adding a line there is itself the taint. Nothing
-- printed from this addon is worth that.
local function ChatAllowed()
	local _, instanceType = IsInInstance()
	if instanceType == "raid" and InCombatLockdown() then
		return false
	end
	if (instanceType == "pvp" or instanceType == "arena") and InCombatLockdown() then
		return false
	end
	return true
end

function K.PrintRaw(text)
	local frame = DEFAULT_CHAT_FRAME
	if frame and ChatAllowed() then
		frame:AddMessage(text)
	end
end

function K.Print(...)
	-- A single argument is a finished message, only several are a format string.
	if select("#", ...) > 1 then
		K.PrintRaw(TitleTag() .. format(...))
	else
		K.PrintRaw(TitleTag() .. tostring((...)))
	end
end

-- Midnight-safe aura read. C_UnitAuras.GetAuraDataByIndex throws ("Auras cannot
-- be accessed when secret while tainted") for a secret aura while our code is on
-- the stack (enemies, and some hidden player auras). Wrap it so callers get nil
-- instead of an error. The full display for secret-aura units needs the
-- CustomAuraContainer intrinsic system, which is a larger rework.
-- The second return is true when the read threw, so a loop can skip that one
-- aura instead of taking the nil as the end of the list.
local GetAuraDataByIndex = C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
function K.GetAuraData(unit, index, filter)
	if not GetAuraDataByIndex then
		return nil
	end
	local ok, data = pcall(GetAuraDataByIndex, unit, index, filter)
	if ok then
		return data
	end
	return nil, true
end

-- ---------------------------------------------------------------------------
-- Combat queue
-- ---------------------------------------------------------------------------
-- The one way to put work off until combat ends. Anything a lockdown blocks
-- (secure frames, bindings, reparenting, attributes) goes through here rather
-- than through its own PLAYER_REGEN_ENABLED registration.
--
--   K.DeferCombat(key, fn)   run fn once, after the next combat ends
--
-- A key is one pending job. Deferring it again keeps its place in the line and
-- swaps in the new function, so a burst of requests runs once. The line drains
-- in the order keys first arrived, each function isolated so one error cannot
-- stop the rest. The event is only registered while something is waiting.
--
-- A call made out of combat still waits for the next combat to end, so a caller
-- checks InCombatLockdown() itself and runs the work directly when it can. A
-- function should read live state when it runs, not what was true when it was
-- queued, and may defer itself again for the drain after that.
local combatFrame = CreateFrame("Frame")
local combatKeys, combatJobs = {}, {}

local function DrainCombatQueue()
	combatFrame:UnregisterEvent("PLAYER_REGEN_ENABLED")
	-- Swap the line out first, so a job that defers again lands in a fresh one.
	local keys, jobs = combatKeys, combatJobs
	combatKeys, combatJobs = {}, {}
	for index = 1, #keys do
		K.SafeCall(jobs[keys[index]])
	end
end

combatFrame:SetScript("OnEvent", DrainCombatQueue)

function K.DeferCombat(key, fn)
	if key == nil or type(fn) ~= "function" then
		return
	end
	if combatJobs[key] == nil then
		local count = #combatKeys
		combatKeys[count + 1] = key
		if count == 0 then
			combatFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
		end
	end
	combatJobs[key] = fn
end

-- ---------------------------------------------------------------------------
-- Addons that load later
-- ---------------------------------------------------------------------------
-- Run fn(addonName) once the named addon has loaded: right away when it already
-- has, otherwise on its ADDON_LOADED. One shared frame listens for every waiter
-- and stops once none is left. A waiter for an addon that never loads (not
-- installed, or load on demand and never opened) keeps it listening, which costs
-- one cheap event. Each callback runs once, through the error handler, so one
-- failing callback does not stop the others.
local addonFrame = CreateFrame("Frame")
local addonWaiters = {}

addonFrame:SetScript("OnEvent", function(_, _, addon)
	local list = addonWaiters[addon]
	if not list then
		return
	end
	addonWaiters[addon] = nil
	if not next(addonWaiters) then
		addonFrame:UnregisterEvent("ADDON_LOADED")
	end
	for index = 1, #list do
		K.SafeCall(list[index], addon)
	end
end)

function K.OnAddOnLoaded(addon, fn)
	if type(addon) ~= "string" or type(fn) ~= "function" then
		return
	end
	-- The first return is also true while the addon's files are still running,
	-- before its frames exist. The second is true only once it has finished, and
	-- an addon still loading gets its ADDON_LOADED after this.
	local _, loaded = C_AddOns.IsAddOnLoaded(addon)
	if loaded then
		K.SafeCall(fn, addon)
		return
	end
	local list = addonWaiters[addon]
	if not list then
		list = {}
		addonWaiters[addon] = list
		addonFrame:RegisterEvent("ADDON_LOADED")
	end
	list[#list + 1] = fn
end

-- ---------------------------------------------------------------------------
-- Math helpers
-- ---------------------------------------------------------------------------

function K.Round(number, decimals)
	decimals = decimals or 0
	local mult = 10 ^ decimals
	return floor(number * mult + 0.5) / mult
end

function K.Clamp(value, low, high)
	return max(low, min(high, value))
end

-- A real number, not NaN or infinity. An edited import string or a damaged save
-- can hold either, and an offset like that puts a frame nowhere on screen.
function K.IsFinite(value)
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

-- The point names SetPoint accepts. Import checking and mover loading both test
-- saved anchors against this one list.
K.ValidAnchors = {
	CENTER = true, TOP = true, BOTTOM = true, LEFT = true, RIGHT = true,
	TOPLEFT = true, TOPRIGHT = true, BOTTOMLEFT = true, BOTTOMRIGHT = true,
}

-- Shrink a count to fit inside its button. A stack of 1000 ammo is four digits,
-- wider than a bag slot, and ran out past the border. The full number stays,
-- only the text scale drops, and never below 60% so it stays readable.
function K.FitCountText(fontString, width)
	if not (fontString and fontString.SetTextScale) then
		return
	end
	fontString:SetTextScale(1)
	local textWidth = fontString:GetUnboundedStringWidth()
	if textWidth and width and width > 0 and textWidth > width then
		fontString:SetTextScale(max(0.6, width / textWidth))
	end
end

-- Numbers shorten from 1,000: 1234 reads 1.2K, 3000 reads 3K, whole thousands
-- from 100K, the same for millions and billions. Health is a secret number, so
-- this uses the game's AbbreviateNumbers (it accepts secrets) with our own
-- breakpoints, or the plain call if the client rejects them.
local abbreviateOptions
-- Korean and Chinese count in ten thousands (만, 万), and the game's labels
-- there follow that, so those clients keep the game's own shortening.
local TEN_THOUSAND_LOCALES = { koKR = true, zhCN = true, zhTW = true }

local function BuildAbbreviateOptions()
	if TEN_THOUSAND_LOCALES[_G.GetLocale and _G.GetLocale() or ""] then
		return false
	end
	local thousand = _G.FIRST_NUMBER_CAP_NO_SPACE or "K"
	local million = _G.SECOND_NUMBER_CAP_NO_SPACE or "M"
	local billion = _G.THIRD_NUMBER_CAP_NO_SPACE or "B"
	-- Largest first, as the API asks.
	local data = {
		{ breakpoint = 1e10, abbreviation = billion, significandDivisor = 1e9, fractionDivisor = 1, abbreviationIsGlobal = false },
		{ breakpoint = 1e9, abbreviation = billion, significandDivisor = 1e8, fractionDivisor = 10, abbreviationIsGlobal = false },
		{ breakpoint = 1e7, abbreviation = million, significandDivisor = 1e6, fractionDivisor = 1, abbreviationIsGlobal = false },
		{ breakpoint = 1e6, abbreviation = million, significandDivisor = 1e5, fractionDivisor = 10, abbreviationIsGlobal = false },
		{ breakpoint = 1e5, abbreviation = thousand, significandDivisor = 1e3, fractionDivisor = 1, abbreviationIsGlobal = false },
		{ breakpoint = 1e3, abbreviation = thousand, significandDivisor = 1e2, fractionDivisor = 10, abbreviationIsGlobal = false },
	}
	local options = { breakpointData = data }
	local create = _G.CreateAbbreviateConfig
	if create then
		local ok, config = pcall(create, data)
		if ok and config then
			options = { config = config }
		end
	end
	-- Used only if it really leaves 999 whole and shortens 123456 to whole thousands.
	local okSmall, small = pcall(AbbreviateNumbers, 999, options)
	local okLarge, large = pcall(AbbreviateNumbers, 123456, options)
	if okSmall and okLarge and small == "999" and large == "123" .. thousand then
		return options
	end
	return false
end

function K.AbbreviateNumbers(value)
	if abbreviateOptions == nil then
		abbreviateOptions = BuildAbbreviateOptions()
	end
	if abbreviateOptions then
		return AbbreviateNumbers(value, abbreviateOptions)
	end
	return AbbreviateNumbers(value)
end

-- The same shortening for numbers we can read (XP, rates, counts), on the same
-- breakpoints as K.AbbreviateNumbers: 1.2k, 3k, 12.3k, 123k, 1.2m, 12m. Like the
-- game's own, the fraction is cut rather than rounded, so 1999 reads 1.9k and the
-- XP bar never claims more than you have.
local SHORT_STEPS = {
	{ 1e10, 1e9, false, "b" },
	{ 1e9, 1e9, true, "b" },
	{ 1e7, 1e6, false, "m" },
	{ 1e6, 1e6, true, "m" },
	{ 1e5, 1e3, false, "k" },
	{ 1e3, 1e3, true, "k" },
}

function K.ShortValue(value)
	local absValue = value < 0 and -value or value
	local sign = value < 0 and "-" or ""
	for i = 1, #SHORT_STEPS do
		local step = SHORT_STEPS[i]
		if absValue >= step[1] then
			local unit = step[2]
			if step[3] then
				local tenths = floor(absValue * 10 / unit)
				if tenths % 10 == 0 then
					return format("%s%d%s", sign, tenths / 10, step[4])
				end
				return format("%s%.1f%s", sign, tenths / 10, step[4])
			end
			return format("%s%d%s", sign, floor(absValue / unit), step[4])
		end
	end
	-- Rates such as XP per hour arrive as fractions. Rounding stops at 999, so
	-- 999.7 never reads 1000 where 1000 itself reads 1k.
	local whole = floor(absValue + 0.5)
	return format("%s%d", sign, whole > 999 and 999 or whole)
end

-- A counter of the XP gained between updates, kept right across a level up.
-- Call it with the player's level, XP and XP to level on every update and it
-- returns what was gained since the last call (the first call only starts it).
-- A level going by counts what was left of the old level plus the new XP,
-- once. The new level and the reset XP can arrive in separate updates in
-- either order, and one big turn-in can cross a level and still leave more XP
-- than before, so a new level and a drop in XP both mark it. The old level's
-- cap is kept until it has been counted.
function K.NewXPCounter()
	local lastXP, lastMax, lastLevel, rolledTo
	return function(level, cur, maxV)
		if K.IsSecret(level) or K.IsSecret(cur) or K.IsSecret(maxV) then
			return 0
		end
		local gained = 0
		if not lastXP then
			lastMax = maxV
		elseif level > lastLevel and cur == lastXP and rolledTo ~= level then
			-- The level came first. Wait for the XP.
			return 0
		elseif level > lastLevel and rolledTo ~= level then
			gained = (lastMax - lastXP) + cur
		elseif level == lastLevel and cur < lastXP and not rolledTo then
			-- The XP came first, so the new level is still to arrive.
			gained = (lastMax - lastXP) + cur
			rolledTo = level + 1
		elseif cur > lastXP then
			gained = cur - lastXP
		end
		if rolledTo and level >= rolledTo then
			rolledTo = nil
		end
		if not rolledTo then
			lastMax = maxV
		end
		lastXP, lastLevel = cur, level
		return gained
	end
end

-- ---------------------------------------------------------------------------
-- Colors
-- ---------------------------------------------------------------------------

function K.RGBToHex(r, g, b)
	if type(r) == "table" then
		r, g, b = r.r or r[1], r.g or r[2], r.b or r[3]
	end
	-- K.ColorHex builds its codes through this, so both round the same way. It
	-- caches by table, which suits the fixed palette tokens but would go stale
	-- on a colour table the options can change, so tables passed here are not
	-- sent there.
	return format("|cff%02x%02x%02x", r * 255 + 0.5, g * 255 + 0.5, b * 255 + 0.5)
end

-- ---------------------------------------------------------------------------
-- Pixel perfect scaling (K.Pixel)
-- ---------------------------------------------------------------------------
-- 768 is WoW's reference height, so perfect = 768 / physicalHeight is the size
-- of one physical pixel at scale 1.0 (Blizzard's PixelUtil uses the same
-- factor). mult is that pixel size at the current UIParent scale. When the
-- UIParent scale equals perfect, mult == 1 and every integer is already pixel
-- aligned. Pixel.Scale snaps any value onto that grid.

local Pixel = {}
K.Pixel = Pixel

-- Read the physical screen size. A display change can briefly report no size,
-- and a zero height would turn every snap below into inf or NaN, so the last
-- good size is kept (768 lines before the first good read).
Pixel.physicalWidth, Pixel.physicalHeight = 1024, 768
function Pixel.ReadScreen()
	local width, height = GetPhysicalScreenSize()
	if width and height and width > 0 and height > 0 then
		Pixel.physicalWidth, Pixel.physicalHeight = width, height
	end
	Pixel.perfect = 768 / Pixel.physicalHeight
end

Pixel.ReadScreen()
Pixel.mult = Pixel.perfect / (UIParent and UIParent:GetScale() or 1)
K.Mult = Pixel.mult

-- Pixel perfect scale: a whole number of physical pixels per UI unit. One per
-- unit up to a screen height of 1920. Taller screens would need a scale under
-- the 0.4 floor, so they use the fewest whole pixels per unit that keep it at
-- 0.4 or more: 2 at 4K (0.711, the same size on screen as 1080p) and 5K, 3 at 8K.
function Pixel.BestScale()
	local perfect = Pixel.perfect
	if perfect < 0.4 then
		-- The nudge keeps a height of exactly 1920 (perfect 0.4) at one pixel.
		return perfect * ceil(0.4 / perfect - 1e-9)
	end
	return min(perfect, 1.15)
end

function Pixel.UpdateMult()
	local uiScale = (C.General and C.General.UIScale) or Pixel.BestScale()
	Pixel.mult = Pixel.perfect / (uiScale ~= 0 and uiScale or 1)
	K.Mult = Pixel.mult
end

-- Snap a value to the nearest whole number of physical pixels, at least one,
-- the way Blizzard's PixelUtil.GetNearestPixelSize rounds. The sign is put back
-- afterwards so opposite edges stay symmetric. Nearest, not down: at scale 0.71
-- on 1080p a 12 unit border is 11.98 pixels, which must draw as 12.
function Pixel.Scale(value)
	if value == 0 then
		return 0
	end
	local m = Pixel.mult
	if m == 1 then
		return value
	end
	local pixels = floor((value > 0 and value or -value) / m + 0.5)
	if pixels < 1 then
		pixels = 1
	end
	return value > 0 and pixels * m or -pixels * m
end
K.Scale = Pixel.Scale

-- Put one of our own windows on whole physical pixels, size and place. A drag
-- leaves it between them, and then every line and border in it is uneven. Not for
-- protected frames, which may not move in combat.
function K.SnapFrame(frame)
	local scale = frame:GetEffectiveScale()
	if not scale or scale <= 0 then
		return
	end
	local px = Pixel.perfect / scale
	local function Round(value)
		return floor(value / px + 0.5) * px
	end
	local width, height = frame:GetSize()
	frame:SetSize(Round(width), Round(height))
	local left, bottom = frame:GetLeft(), frame:GetBottom()
	if left and bottom then
		frame:AdjustPointsOffset(Round(left) - left, Round(bottom) - bottom)
	end
end

-- OnDragStop for such a window.
function K.StopDrag(frame)
	frame:StopMovingOrSizing()
	K.SnapFrame(frame)
end

-- Apply the configured (or auto) UIParent scale. SetScale is protected, so in
-- combat the whole step waits, and mult keeps matching the scale UIParent
-- still has meanwhile.
function K:SetupUIScale()
	if InCombatLockdown() then
		K.DeferCombat("UIScale", function()
			K:SetupUIScale()
			-- Boxes placed meanwhile were kept on a screen of the old size.
			if K.ReplaceMovers then
				K.ReplaceMovers()
			end
		end)
		return
	end

	-- The screen is read first, so after a resolution change the auto scale
	-- comes from the new height and not the one before it.
	Pixel.ReadScreen()

	local general = C.General or {}
	if general.AutoScale then
		general.UIScale = Pixel.BestScale()
	end
	-- An imported or damaged value can be anything, and SetScale with 0 or a
	-- huge number breaks the whole interface. Keep it in the slider's range. The
	-- clamped value is written back to the live table only, so the pixel math
	-- below reads the same scale UIParent gets.
	local scale = general.UIScale
	if type(scale) ~= "number" or scale ~= scale then
		scale = Pixel.BestScale()
	end
	scale = K.Clamp(scale, 0.4, 1.15)
	general.UIScale = scale

	UIParent:SetScale(scale)
	Pixel.UpdateMult()
end

-- Some retail values are "secret" (protected) and cannot be read in combat.
K.IsSecret = _G.issecretvalue or function()
	return false
end

-- Lower case for accented and Cyrillic capitals too, which string.lower leaves
-- alone because they take two bytes.
function K.Lower(text)
	text = text:lower()
	if not text:find("[\195\208]") then
		return text
	end
	text = text:gsub("\195([\128-\150\152-\158])", function(c)
		return "\195" .. string.char(c:byte() + 32)
	end)
	text = text:gsub("\208([\129\144-\175])", function(c)
		local byte = c:byte()
		if byte == 129 then
			return "\209\145"
		elseif byte < 160 then
			return "\208" .. string.char(byte + 32)
		end
		return "\209" .. string.char(byte - 32)
	end)
	return text
end

-- And the other way round.
function K.Upper(text)
	text = text:upper()
	if not text:find("[\195\208\209]") then
		return text
	end
	text = text:gsub("\195([\160-\182\184-\190])", function(c)
		return "\195" .. string.char(c:byte() - 32)
	end)
	text = text:gsub("\208([\176-\191])", function(c)
		return "\208" .. string.char(c:byte() - 32)
	end)
	text = text:gsub("\209([\128-\143\145])", function(c)
		local byte = c:byte()
		return "\208" .. string.char(byte == 145 and 129 or byte + 32)
	end)
	return text
end

-- True for a value that is there and can be read. Nil and secret both fail.
-- The secret check comes first, so a secret is never compared.
local IsSecret = K.IsSecret
function K.IsReadable(value)
	return not IsSecret(value) and value ~= nil
end

-- First name and surname, the way the game shows a Forever name.
function K.PlayerFullName()
	local first, surname = UnitName("player")
	if surname and surname ~= "" then
		return first .. " " .. surname
	end
	return first
end

-- The rank the player knows of a spell, or nil. Forever can teach a spell's ranks
-- under new IDs, so an ID that is not known is looked up again by its name, which
-- finds the rank in the spellbook.
function K.KnownSpell(id)
	local isKnown = _G.C_SpellBook and _G.C_SpellBook.IsSpellKnown
	if not isKnown then
		return
	end
	if isKnown(id) then
		return id
	end
	local spells = _G.C_Spell
	local spellName = spells.GetSpellName and spells.GetSpellName(id)
	local info = spellName and spells.GetSpellInfo and spells.GetSpellInfo(spellName)
	local known = info and info.spellID
	if known and known ~= id and isKnown(known) then
		return known
	end
end

function K.KnownSpells(list)
	local known = {}
	for _, id in ipairs(list or {}) do
		local rank = K.KnownSpell(id)
		if rank then
			known[#known + 1] = rank
		end
	end
	return known
end

-- Attacks asked per class for the range fade of unit frames and nameplates, lowest
-- rank. An enemy is in range when any known one reaches it. Attacks that go off on
-- the next swing (Heroic Strike, Raptor Strike, Maul, Cleave) are left out: the
-- game calls them in range at any distance.
local HARM_PROBES = {
	DRUID = { 5176, 8921 }, -- Wrath, Moonfire
	HUNTER = { 75, 2974, 1495 }, -- Auto Shot, Wing Clip, Mongoose Bite
	MAGE = { 133, 116, 5143 }, -- Fireball, Frostbolt, Arcane Missiles
	PALADIN = { 20271, 853 }, -- Judgement, Hammer of Justice
	PRIEST = { 585, 589 }, -- Smite, Shadow Word: Pain
	ROGUE = { 1752, 2764, 3018 }, -- Sinister Strike, Throw, Shoot
	SHAMAN = { 403, 8042 }, -- Lightning Bolt, Earth Shock
	WARLOCK = { 686, 172 }, -- Shadow Bolt, Corruption
	WARRIOR = { 772, 1715, 100, 2764, 3018 }, -- Rend, Hamstring, Charge, Throw, Shoot
}

-- A druid in cat or bear form fights in melee, whatever caster spells it knows.
-- GetShapeshiftFormID: 1 cat, 5 bear, 8 dire bear.
local FORM_PROBES = {
	[1] = { 1082 }, -- Claw
	[5] = { 6795, 5211 }, -- Growl, Bash
	[8] = { 6795, 5211 },
}

local harmProbes = {}

-- The known ones for the class, or for the form a druid is in.
function K.HarmProbes()
	local form = K.Class == "DRUID" and _G.GetShapeshiftFormID and _G.GetShapeshiftFormID()
	local key = (not K.IsSecret(form) and form and FORM_PROBES[form]) and form or "class"
	local list = harmProbes[key]
	if not list then
		list = K.KnownSpells(key == "class" and HARM_PROBES[K.Class] or FORM_PROBES[key])
		harmProbes[key] = list
	end
	return list
end

-- For SPELLS_CHANGED. The lists are read again when next asked for.
function K.ResetHarmProbes()
	for key in next, harmProbes do
		harmProbes[key] = nil
	end
end

-- A friend, a Battle.net friend or a guild member, going by GUID so a look-alike
-- name cannot pass. False for a missing or secret GUID.
function K.IsKnownPlayer(guid)
	if K.IsSecret(guid) or not guid then
		return false
	end
	return _G.C_FriendList.IsFriend(guid) or _G.C_BattleNet.GetAccountInfoByGUID(guid) ~= nil or _G.IsGuildMember(guid) or false
end

-- True while the game holds addon chat back (encounters, challenge modes, PvP
-- matches and restricted maps). A send then is blocked with an error the caller
-- cannot see, so automatic messages check this first.
function K.ChatLocked()
	local locked = _G.C_ChatInfo and _G.C_ChatInfo.InChatMessagingLockdown
	return locked and locked() and true or false
end

-- The chat channel that reaches the whole group, or nil when solo. A group the
-- game made (dungeon finder, battleground) only hears INSTANCE_CHAT. RAID or PARTY
-- there reach a home group at most. The test is the one the chat box itself uses
-- to decide whether INSTANCE_CHAT is open.
function K.GroupChannel()
	if _G.IsInGroup(_G.LE_PARTY_CATEGORY_INSTANCE) then
		return "INSTANCE_CHAT"
	elseif _G.IsInRaid() then
		return "RAID"
	elseif _G.IsInGroup() then
		return "PARTY"
	end
end

-- Difficulty colour for a unit's level, shared by the unit frames, nameplates and
-- tooltip so they always agree. Only units we can attack get one, as on the
-- Blizzard target frame, since the colour says how hard a fight would be. It asks
-- the server, which accounts for scaled zones and level sync, and falls back to
-- the level gap. Returns nil for everyone else, who keep the plain text colour.
function K.UnitDifficultyColor(unit)
	local canAttack = UnitCanAttack("player", unit)
	if IsSecret(canAttack) or not canAttack then
		return nil
	end
	local PlayerInfo = _G.C_PlayerInfo
	if PlayerInfo and PlayerInfo.GetContentDifficultyCreatureForPlayer and _G.GetDifficultyColor then
		local difficulty = PlayerInfo.GetContentDifficultyCreatureForPlayer(unit)
		if not K.IsSecret(difficulty) and difficulty ~= nil then
			return _G.GetDifficultyColor(difficulty)
		end
	end
	if not _G.GetCreatureDifficultyColor then
		return nil
	end
	local level = UnitEffectiveLevel(unit)
	if K.IsSecret(level) or level == nil then
		return nil
	end
	-- Skull level reads as far above you.
	return _G.GetCreatureDifficultyColor(level > 0 and level or 999)
end

-- Your level. UnitLevel can still give the old one while PLAYER_LEVEL_UP runs, so
-- the level from the event counts until it catches up.
local newLevel = 0
local levelWatch = CreateFrame("Frame")
levelWatch:RegisterEvent("PLAYER_LEVEL_UP")
levelWatch:SetScript("OnEvent", function(_, _, level)
	newLevel = level or 0
end)

function K.PlayerLevel()
	return max(UnitLevel("player") or 0, newLevel)
end

function K.IsAtLevelCap()
	local rules = _G.GameRulesUtil
	local cap = rules and rules.GetEffectiveMaxLevelForPlayer and rules.GetEffectiveMaxLevelForPlayer() or _G.GetMaxPlayerLevel()
	return K.PlayerLevel() >= cap
end

-- Whether a unit's level is known and the same as yours. Effective levels, as on
-- the Blizzard target frame, so a synced or scaled fight compares what counts.
function K.IsSameLevel(unit)
	local level, mine = UnitEffectiveLevel(unit), UnitEffectiveLevel("player")
	if IsSecret(level) or IsSecret(mine) or not level or not mine then
		return false
	end
	if newLevel > UnitLevel("player") then
		mine = newLevel
	end
	return level > 0 and level == mine
end

-- One of the game's format strings, such as LOOT_ITEM_SELF, turned into an
-- anchored pattern with a capture for each %s and %d, so a chat line built from
-- it can be read back in any client language. A string with numbered arguments
-- (%1$s) can put them in another order in some languages, so it gives nil and
-- the caller leaves that line alone.
function K.FormatToPattern(text)
	if type(text) ~= "string" or text:find("%$") then
		return nil
	end
	text = text:gsub("%%s", "\001"):gsub("%%d", "\002")
	text = text:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
	text = text:gsub("\001", "(.-)"):gsub("\002", "(%%d+)")
	return "^" .. text .. "$"
end

-- Equipment slots a piece of gear goes in, by its equip location. Trinkets are
-- left out on purpose, their worth is in the effect and not the item level, and
-- so are shirts and tabards, which are cosmetic. Used by the junk seller and
-- the quest reward picker to compare gear against what is worn.
K.GearSlotsFor = {
	INVTYPE_HEAD = { 1 },
	INVTYPE_NECK = { 2 },
	INVTYPE_SHOULDER = { 3 },
	INVTYPE_CHEST = { 5 },
	INVTYPE_ROBE = { 5 },
	INVTYPE_WAIST = { 6 },
	INVTYPE_LEGS = { 7 },
	INVTYPE_FEET = { 8 },
	INVTYPE_WRIST = { 9 },
	INVTYPE_HAND = { 10 },
	INVTYPE_FINGER = { 11, 12 },
	INVTYPE_CLOAK = { 15 },
	INVTYPE_WEAPON = { 16, 17 },
	INVTYPE_2HWEAPON = { 16 },
	INVTYPE_WEAPONMAINHAND = { 16 },
	INVTYPE_WEAPONOFFHAND = { 17 },
	INVTYPE_SHIELD = { 17 },
	INVTYPE_HOLDABLE = { 17 },
	INVTYPE_RANGED = { 18 },
	INVTYPE_RANGEDRIGHT = { 18 },
	INVTYPE_THROWN = { 18 },
	INVTYPE_RELIC = { 18 },
}

-- Gear whose look is not in the transmog collection yet. A grey piece like that is
-- still worth keeping, so the junk logic leaves it alone. Asks the game for the
-- appearance of this exact item, and anything it cannot answer for (not gear, no
-- appearance, API missing, a hidden link) counts as not protected.
function K.IsUncollectedAppearance(itemInfo)
	local T = C_TransmogCollection
	if K.IsSecret(itemInfo) or not itemInfo or not (T and T.GetItemInfo and T.GetAppearanceInfoBySource) then
		return false
	end
	local _, sourceID = T.GetItemInfo(itemInfo)
	if not sourceID then
		return false
	end
	local info = T.GetAppearanceInfoBySource(sourceID)
	return info ~= nil and info.appearanceIsCollected == false
end

-- Whether the game's combat restriction on addon code is active. This is the
-- test Blizzard's secure helpers make before they accept a value from addon
-- code, with the plain combat check as a fallback.
function K.CombatRestricted()
	local restricted = _G.C_RestrictedActions and _G.C_RestrictedActions.IsAddOnRestrictionActive
	local combatType = _G.Enum and _G.Enum.AddOnRestrictionType and _G.Enum.AddOnRestrictionType.Combat
	if restricted and combatType then
		return restricted(combatType) and true or false
	end
	return InCombatLockdown() and true or false
end

-- Whether aura reads can come back withheld right now. The aura APIs go secret
-- under the combat, encounter, challenge mode and PvP match restrictions.
local AURA_RESTRICTIONS = { "Combat", "Encounter", "ChallengeMode", "PvPMatch" }
function K.AurasRestricted()
	local restricted = _G.C_RestrictedActions and _G.C_RestrictedActions.IsAddOnRestrictionActive
	local types = _G.Enum and _G.Enum.AddOnRestrictionType
	if not (restricted and types) then
		return InCombatLockdown() and true or false
	end
	for _, kind in ipairs(AURA_RESTRICTIONS) do
		local value = types[kind]
		if value and restricted(value) then
			return true
		end
	end
	return false
end

-- Whether a missing aura may only be withheld rather than down. Asked only while
-- auras are restricted, so a spell the game would hide then does not read as
-- unknown the rest of the time. A caller asking about several spells in a row
-- can pass the K.AurasRestricted answer it already has, which saves four
-- restriction checks per spell.
function K.AuraMayBeWithheld(spell, restricted)
	local check = _G.C_Secrets and _G.C_Secrets.ShouldSpellAuraBeSecret
	if not check then
		return false
	end
	if restricted == nil then
		restricted = K.AurasRestricted()
	end
	return restricted and check(spell) and true or false
end

-- Menus built or extended from addon code are kept out of combat. A title,
-- divider or spacer row marks itself through the gamepad secure helper, which
-- refuses addon code in combat and shows "Interface action failed", and an
-- addon menu opened in combat can leave later secure menu actions such as Set
-- Focus failing until a reload. Opening one of ours says why it did nothing.
function K.MenuBlocked(quiet)
	if not K.CombatRestricted() then
		return false
	end
	if not quiet and _G.UIErrorsFrame and _G.ERR_NOT_IN_COMBAT then
		_G.UIErrorsFrame:AddMessage(_G.ERR_NOT_IN_COMBAT, 1, 0.1, 0.1)
	end
	return true
end

-- Keep one of our frames out of the Gamepad UI cursor. With the Gamepad UI on,
-- the game scans a focused Blizzard panel for every button inside it, ours
-- included, and then drives what it found from secure code. A button of ours in
-- that list tainted the chat focus path (SELECTED_CHAT_FRAME and the active edit
-- box globals in the taint log). This is the game's own opt out, and it is safe
-- to call from addon code because it writes the flag through a secure handler.
-- Children of the frame are ignored with it. The flag is harmless while the
-- Gamepad UI is off, so it is set either way and is right if it is switched on.
-- The secure handler refuses addon writes in combat and shows the "Interface
-- action failed" message, so a frame made in combat (a whisper tab, a reload)
-- is marked once combat ends.
function K.IgnoreGamepadNav(frame)
	local mark = _G.SmartNavigation_MarkFrameIgnored
	if not (mark and frame) then
		return
	end
	if K.CombatRestricted() then
		-- Goes through the test again, so a restriction that outlasts combat
		-- queues it once more instead of being refused.
		K.DeferCombat(frame, function()
			K.IgnoreGamepadNav(frame)
		end)
		return
	end
	mark(frame)
end

-- Whether the game's Gamepad UI is on. Modules that hand a job back to the
-- game's own gamepad frames check this once when they enable, the same as the
-- action bars, so switching it needs a reload.
function K.IsGamepadUI()
	local inputUtil = _G.InputUtil
	return (inputUtil and inputUtil.IsGamepadUIEnabled and inputUtil.IsGamepadUIEnabled()) and true or false
end

-- Let the Gamepad UI cursor reach one of our windows. The game's frame manager
-- only drives Blizzard panels and frames that tell it they are shown, so the
-- window is handed to it on show and taken back on hide. B clicks the frame's
-- CloseButton, so one is set when given. The manager refuses addon calls in
-- combat, so a show or hide that lands in combat is passed on once it ends.
-- Does nothing while the Gamepad UI is off.
--
-- The wait goes through K.DeferCombat like everything else. K.IgnoreGamepadNav
-- already queues under the frame itself, so this job gets its own key per frame
-- and the two never replace each other.
local gamepadKeys = setmetatable({}, { __mode = "k" })

local function GamepadManager()
	local mode = _G.GamepadMode
	return mode and mode.FrameControlsManager
end

local function SyncGamepadFrame(frame)
	local manager = GamepadManager()
	if not manager then
		return
	end
	if frame:IsShown() then
		manager:FrameShown(frame, frame.KKUI_GamepadPopup)
	else
		manager:FrameHidden(frame)
	end
end

local function QueueGamepadFrame(frame)
	if not K.IsGamepadUI() then
		return
	end
	if not InCombatLockdown() then
		SyncGamepadFrame(frame)
		return
	end
	local key = gamepadKeys[frame]
	if not key then
		key = {}
		gamepadKeys[frame] = key
	end
	-- SyncGamepadFrame reads IsShown when it runs, so a show then a hide in the
	-- same fight settles on the last state.
	K.DeferCombat(key, function()
		SyncGamepadFrame(frame)
	end)
end

function K.RegisterGamepadFrame(frame, closeButton, isPopup)
	if not frame or frame.KKUI_GamepadFrame then
		return
	end
	frame.KKUI_GamepadFrame = true
	frame.KKUI_GamepadPopup = isPopup and true or nil
	if closeButton then
		frame.CloseButton = closeButton
	end
	frame:HookScript("OnShow", QueueGamepadFrame)
	frame:HookScript("OnHide", QueueGamepadFrame)
	if frame:IsShown() then
		QueueGamepadFrame(frame)
	end
end

-- The player's spot on their current map: mapID, x, y (0 to 1) and the position
-- vector itself, or nil when it can't be used. Instanced content can hand back a
-- secret position, which can't be compared or scaled, and 0, 0 is what the game
-- gives when it has no position at all.
function K.PlayerMapXY()
	local mapAPI = _G.C_Map
	if not (mapAPI and mapAPI.GetBestMapForUnit and mapAPI.GetPlayerMapPosition) then
		return nil
	end
	local mapID = mapAPI.GetBestMapForUnit("player")
	if IsSecret(mapID) or not mapID then
		return nil
	end
	local pos = mapAPI.GetPlayerMapPosition(mapID, "player")
	if not pos then
		return nil
	end
	local x, y = pos:GetXY()
	if IsSecret(x) or IsSecret(y) or not x or not y or (x == 0 and y == 0) then
		return nil
	end
	return mapID, x, y, pos
end

-- Coordinates as text, in the precision the player asked for. "Game" follows the
-- game's own coordinates setting (the same one its map panel and minimap readout
-- use, a CVar from 12.1.5), so every readout on screen agrees. Tenths or whole
-- numbers can also be forced from the options.
function K.FormatCoords(x, y)
	local general = C.General
	local mode = general and general.CoordPrecision
	local tenths
	if mode == "Tenths" then
		tenths = true
	elseif mode == "Whole" then
		tenths = false
	else
		tenths = GetCVarBool("coordsByTenths")
	end
	if tenths then
		return format("%.1f, %.1f", x, y)
	end
	return format("%d, %d", floor(x + 0.5), floor(y + 0.5))
end

-- True while the unit is channelling, so castbars can paint it green as Blizzard
-- does. oUF keeps that state private, so ask the client. A secret spell name
-- cannot be tested, so it counts as a normal cast.
do
	local UnitChannelInfo = UnitChannelInfo
	function K.IsChanneling(unit)
		if not unit then
			return false
		end
		local spell = UnitChannelInfo(unit)
		if K.IsSecret(spell) then
			return false
		end
		return spell ~= nil and spell ~= ""
	end
end

-- Colours a castbar by interruptibility: gold for a cast, green for a channel,
-- grey for one you cannot interrupt. notInterruptible can be a secret boolean
-- (enemy casts), which only SetVertexColorFromBoolean may look at. That setter
-- refuses a plain value, so those take a normal branch.
do
	local clr
	local function Colors()
		clr = {}
		for key, c in pairs({ cast = K.CastColors.cast, channel = K.CastColors.channel, grey = K.CastColors.noInterrupt }) do
			clr[key] = CreateColor(c[1], c[2], c[3])
		end
		return clr
	end
	function K.ColorCastBar(bar, notInterruptible)
		local colors = clr or Colors()
		local base = bar.__channel and colors.channel or colors.cast
		if K.IsSecret(notInterruptible) then
			local tex = bar:GetStatusBarTexture()
			if tex and tex.SetVertexColorFromBoolean then
				tex:SetVertexColorFromBoolean(notInterruptible, colors.grey, base)
			end
		elseif notInterruptible then
			bar:SetStatusBarColor(colors.grey:GetRGB())
		else
			bar:SetStatusBarColor(base:GetRGB())
		end
	end
end

-- Threat colouring shared by nameplates and unit frames, so both read the same
-- way. The colour flips by role, a tank wants aggro (green while holding it), while
-- everyone else wants none (red the moment they pull it). A nil result means the
-- safe case, so the caller keeps the normal reaction colour.
do
	-- Blizzard's threat hues (green, yellow, red) in the same softened tones as the
	-- reaction palette. Aggro uses the rage red, a shade deeper than hostile.
	local THREAT_HOLD = { 0.25, 0.72, 0.30 }
	local THREAT_WARN = { 0.93, 0.76, 0.15 }
	local THREAT_AGGRO = { 0.89, 0.18, 0.18 }
	-- Defensive Stance, Bear Form, Dire Bear Form, Righteous Fury.
	local TANK_AURAS = { 71, 5487, 9634, 25780 }

	-- Are we tanking right now? Assigned group role first, then the stance, form
	-- or aura, so it still reads correctly while solo. Nil means a read came back
	-- secret and nothing else settled it, so the caller keeps its last answer.
	local function ReadIsTank()
		local role = _G.UnitGroupRolesAssigned and _G.UnitGroupRolesAssigned("player")
		if K.IsSecret(role) then
			return nil
		end
		if role == "TANK" then
			return true
		end
		-- Forever has no specializations, so a tank is read from what the player is
		-- doing, such as a warrior in Defensive Stance, a druid in a bear form, or a paladin
		-- with Righteous Fury up.
		local getAura = C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID
		local unreadable = false
		local restricted
		if getAura then
			for _, spellID in ipairs(TANK_AURAS) do
				-- While auras are restricted the lookup returns nothing for an aura
				-- that would be secret, so no answer only means "not up" when the
				-- aura is not one the game withholds. A secret result cannot be
				-- tested for truth either.
				local aura = getAura(spellID)
				if K.IsSecret(aura) then
					unreadable = true
				elseif aura ~= nil then
					return true
				else
					if restricted == nil then
						restricted = K.AurasRestricted()
					end
					if K.AuraMayBeWithheld(spellID, restricted) then
						unreadable = true
					end
				end
			end
		end
		if unreadable then
			return nil
		end
		return false
	end

	-- Every nameplate asks on each colour update, so the answer is kept until the
	-- player's auras or group role change.
	local tankCached
	local lastTank = false
	local tankWatch = CreateFrame("Frame")
	tankWatch:RegisterUnitEvent("UNIT_AURA", "player")
	tankWatch:RegisterEvent("PLAYER_ROLES_ASSIGNED")
	tankWatch:RegisterEvent("GROUP_ROSTER_UPDATE")
	tankWatch:RegisterEvent("PLAYER_ENTERING_WORLD")
	-- An answer kept while auras were withheld is read again once they are not.
	tankWatch:RegisterEvent("ADDON_RESTRICTION_STATE_CHANGED")
	tankWatch:RegisterEvent("PLAYER_REGEN_ENABLED")
	tankWatch:SetScript("OnEvent", function()
		tankCached = nil
	end)

	function K.PlayerIsTank()
		if tankCached == nil then
			local isTank = ReadIsTank()
			if isTank == nil then
				isTank = lastTank
			else
				lastTank = isTank
			end
			tankCached = isTank
		end
		return tankCached
	end

	function K.ThreatFillColor(status, isTank)
		if isTank then
			if status == 3 then
				return THREAT_HOLD
			elseif status == 2 or status == 1 then
				return THREAT_WARN
			end
			return THREAT_AGGRO -- someone else is tanking
		else
			if status == 3 then
				return THREAT_AGGRO -- you pulled aggro
			elseif status == 2 or status == 1 then
				return THREAT_WARN
			end
		end
	end
end

-- Disable pixel snapping on a texture or line so our own snap wins.
function K.DisablePixelSnap(object)
	if object.SetSnapToPixelGrid then
		object:SetSnapToPixelGrid(false)
		object:SetTexelSnappingBias(0)
	end
end

-- ---------------------------------------------------------------------------
-- Fonts
-- ---------------------------------------------------------------------------

-- An outlined glyph already has a hard edge, so a drop shadow on top of it just
-- reads as mud. Only offset the shadow when the font is not outlined.
local function ShadowOffset(style)
	if style and strfind(style, "OUTLINE") then
		return 0, 0
	end
	return 1, -1
end

-- Return the outline flag string based on the user preference.
function K.FontOutlineStyle()
	return (C.General and C.General.FontOutline) and "OUTLINE" or ""
end

-- Convenience. Apply the addon font at a size to an existing FontString.
function K.SetFont(fontString, size, style)
	fontString:SetFont(K.GetFont(C.General and C.General.Font), size or 12, style or "")
	fontString:SetShadowColor(0, 0, 0, 1)
	fontString:SetShadowOffset(ShadowOffset(style))
	return fontString
end

-- The height a font string really draws at. At a low UI scale the game raises
-- small fonts to a floor (every size from 8 to 13 drew at 14 at scale 0.533), so
-- anything sized around text measures it rather than trusting the asked size.
function K.DrawnFontSize(fontString)
	local _, size = fontString:GetFont()
	local scale = fontString.GetTextScale and fontString:GetTextScale() or 1
	return floor((size or 12) * scale + 0.5)
end

-- Bring a font string back down to the size it asked for when the client drew it
-- larger (the small font floor above). Text scale applies after that floor.
function K.ShrinkToAskedSize(fontString, size)
	local _, drawn = fontString:GetFont()
	if drawn and drawn > size + 0.5 then
		fontString:SetTextScale(size / drawn)
	end
end

-- A font size that fits inside a bar of the given height. Text on a thin bar
-- otherwise spills over its top and bottom edges. The chosen size still wins
-- whenever it is the smaller one, so a tall bar keeps the size the user picked.
function K.FitFontSize(size, height, ratio)
	local fit = floor((height or 0) * (ratio or 0.7))
	if fit < 7 then
		fit = 7
	end
	return (size and size < fit) and size or fit
end

-- ---------------------------------------------------------------------------
-- Small creators
-- ---------------------------------------------------------------------------

-- Create a plain textured backdrop layer on a frame. Border comes separately.
function K.CreateBackground(frame, r, g, b, a)
	local bg = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
	bg:SetAllPoints()
	bg:SetColorTexture(r or 0.06, g or 0.06, b or 0.06, a or 0.9)
	K.DisablePixelSnap(bg)
	frame.KKUI_Background = bg
	return bg
end

-- ---------------------------------------------------------------------------
-- Character upkeep
-- ---------------------------------------------------------------------------

-- The most worn equipped piece, as a share of 1, or nil when nothing worn can
-- break.
function K.LowestDurability()
	local lowest
	for slot = _G.INVSLOT_FIRST_EQUIPPED or 1, _G.INVSLOT_LAST_EQUIPPED or 19 do
		local current, maximum = GetInventoryItemDurability(slot)
		if K.IsReadable(current) and K.IsReadable(maximum) and maximum > 0 then
			lowest = math.min(lowest or 1, current / maximum)
		end
	end
	return lowest
end

-- The palette colour for a durability share.
function K.DurabilityColor(share)
	return share <= 0.2 and "negative" or share <= 0.5 and "warning" or "text"
end

-- Free and total slots in the bags that hold anything. A quiver or soul bag is
-- no room for loot.
function K.BagSpace()
	local free, total = 0, 0
	for bag = _G.BACKPACK_CONTAINER or 0, _G.NUM_BAG_SLOTS or 4 do
		local slots = C_Container.GetContainerNumSlots(bag) or 0
		local open, family = C_Container.GetContainerNumFreeSlots(bag)
		if slots > 0 and family == 0 then
			free, total = free + (open or 0), total + slots
		end
	end
	return free, total
end

-- ---------------------------------------------------------------------------
-- GUI icons
-- ---------------------------------------------------------------------------
-- Config and bag toolbar icons come straight from the game's own icon library, so
-- there is no art of ours to keep in step with the client. SetGUIIcon points a
-- texture at an icon path and trims the baked border the same way an item button
-- does, which is what makes the art sit flush inside our frames.

local GUI_ICON_PATH = "Interface\\ICONS\\"

function K.SetGUIIcon(texture, icon)
	if not texture or type(icon) ~= "string" then
		return
	end
	-- Accept a bare icon name or a full path, so a caller can pass either.
	if not icon:find("\\") then
		icon = GUI_ICON_PATH .. icon
	end
	texture:SetTexture(icon)
	texture:SetTexCoord(0.08, 0.92, 0.08, 0.92)
end
