--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Core/API.lua
	Purpose:
		Engine level helpers used everywhere: player info, pixel perfect
		scaling, colors, fonts, printing and small frame helpers. Has no
		dependency but the engine, so it can load right after it.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

-- Local caching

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

-- Player info

local name, realm = UnitName("player"), GetRealmName()
local _, class = UnitClass("player")
local _, race = UnitRace("player")
local faction = UnitFactionGroup("player")

K.Name = name
K.Realm = realm
K.Class = class
K.Race = race
K.Faction = faction

-- K.ClassColor is set in Core/Palette.lua with the other class colors.

-- For parking Blizzard frames we replace: a frame parented here is never drawn,
-- however often Blizzard shows it.
K.HiddenParent = CreateFrame("Frame", "KKUI_HiddenParent", UIParent)
K.HiddenParent:SetAllPoints(UIParent)
K.HiddenParent:Hide()

K.MediaFolder = "Interface\\AddOns\\KkthnxUI\\Media\\"

-- Printing

-- Built on first use because Core/Palette.lua loads after this file.
local titleTag
local function TitleTag()
	if not titleTag then
		titleTag = K.BrandText() .. ": "
	end
	return titleTag
end

-- The global print is handled on the C side and taints the chat frame, so
-- output goes through DEFAULT_CHAT_FRAME. Adding a line taints as well in raid
-- combat and in battleground or arena combat, so output is dropped there.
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

-- C_UnitAuras.GetAuraDataByIndex throws for a secret aura while addon code is
-- on the stack (enemies, and some hidden player auras). A second return of true
-- marks that, so a loop does not take the nil for the end of the list.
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

-- The one way to put work off until combat ends. fn runs once, after the next
-- combat ends. Deferring a key again keeps its place in the line and swaps in
-- the new function.
-- A call out of combat still waits for the next combat to end, so callers check
-- InCombatLockdown() first. fn should read live state when it runs, and may
-- defer itself again.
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

-- Runs fn(addonName) once the named addon has loaded, right away if it already
-- has. An addon that never loads keeps the shared frame listening, which costs
-- one cheap event.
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

-- Math helpers

function K.Round(number, decimals)
	decimals = decimals or 0
	local mult = 10 ^ decimals
	return floor(number * mult + 0.5) / mult
end

function K.Clamp(value, low, high)
	return max(low, min(high, value))
end

-- False for NaN and infinity too. An edited import string or a damaged save can
-- hold either, and such an offset puts a frame nowhere on screen.
function K.IsFinite(value)
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

-- The point names SetPoint accepts. Import checking and mover loading both test
-- saved anchors against this list.
K.ValidAnchors = {
	CENTER = true,
	TOP = true,
	BOTTOM = true,
	LEFT = true,
	RIGHT = true,
	TOPLEFT = true,
	TOPRIGHT = true,
	BOTTOMLEFT = true,
	BOTTOMRIGHT = true,
}

-- Scales the text of a count down to its button's width: four digits are wider
-- than a bag slot. Never below 60%, so it stays readable.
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

-- 1234 reads 1.2K, 3000 reads 3K, whole thousands from 100K, the same for
-- millions and billions. AbbreviateNumbers accepts secret numbers such as
-- health. The plain call is used if the client rejects our breakpoints.
local abbreviateOptions
-- Korean and Chinese count in ten thousands (만, 万), and the game's own
-- shortening there follows that.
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

-- The same breakpoints for numbers we can read (XP, rates, counts). Like the
-- game's own, the fraction is cut and not rounded: 1999 reads 1.9k, so the XP
-- bar never claims more than you have.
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
	-- 999.7 does not read 1000 where 1000 itself reads 1k.
	local whole = floor(absValue + 0.5)
	return format("%s%d", sign, whole > 999 and 999 or whole)
end

-- Returns a function that takes the player's level, XP and XP to level on every
-- update and returns the XP gained since the last call.
-- At a level up the new level and the reset XP can arrive in separate updates,
-- in either order, and one big turn-in can leave more XP than before. So both
-- mark it, and the old level's cap is kept until it is counted.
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

-- Colors

function K.RGBToHex(r, g, b)
	if type(r) == "table" then
		r, g, b = r.r or r[1], r.g or r[2], r.b or r[3]
	end
	-- Not through K.ColorHex, although both round the same way: it caches by
	-- table and would go stale on a color table the options can change.
	return format("|cff%02x%02x%02x", r * 255 + 0.5, g * 255 + 0.5, b * 255 + 0.5)
end

-- Pixel perfect scaling

-- 768 is WoW's reference height, so perfect is the size of one physical pixel
-- at scale 1.0, the same factor as in Blizzard's PixelUtil. mult is that size
-- at the current UIParent scale: at 1, every integer is already pixel aligned.

local Pixel = {}
K.Pixel = Pixel

-- A display change can briefly report no size, and a zero height would turn
-- every snap into inf or NaN, so the last good size is kept.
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

-- A whole number of physical pixels per UI unit: one up to a screen height of
-- 1920, then the fewest that keep the scale at 0.4 or more: 2 at 4K (0.711, the
-- same size on screen as 1080p) and 5K, 3 at 8K.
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

-- Snaps to the nearest whole number of physical pixels, at least one, as
-- PixelUtil.GetNearestPixelSize does. Nearest, not down: at scale 0.71 on 1080p
-- a 12 unit border is 11.98 pixels, which must draw as 12.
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

-- Puts one of our own windows on whole physical pixels, size and place. A drag
-- leaves it between them, and then every line in it is uneven. Not for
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

-- OnDragStop for a window that K.SnapFrame may move.
function K.StopDrag(frame)
	frame:StopMovingOrSizing()
	K.SnapFrame(frame)
end

-- SetScale is protected, so in combat the whole step waits, and mult keeps
-- matching the scale UIParent still has.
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

	-- Read first, so after a resolution change the auto scale comes from the
	-- new height.
	Pixel.ReadScreen()

	local general = C.General or {}
	if general.AutoScale then
		general.UIScale = Pixel.BestScale()
	end
	-- SetScale with 0 or a huge number breaks the whole interface. The clamped
	-- value goes back to the live table only, so the pixel math below reads the
	-- scale UIParent gets.
	local scale = general.UIScale
	if type(scale) ~= "number" or scale ~= scale then
		scale = Pixel.BestScale()
	end
	scale = K.Clamp(scale, 0.4, 1.15)
	general.UIScale = scale

	UIParent:SetScale(scale)
	Pixel.UpdateMult()
end

-- Secret values cannot be read by addon code.
K.IsSecret = _G.issecretvalue or function()
	return false
end

-- Lower case for accented and Cyrillic capitals too, which string.lower leaves
-- alone because they take two bytes.
function K.Lower(text)
	text = text:lower()
	if not text:find("[\195\197\208]") then
		return text
	end
	text = text:gsub("\197\146", "\197\147") -- the French OE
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

-- The reverse of K.Lower.
function K.Upper(text)
	text = text:upper()
	if not text:find("[\195\197\208\209]") then
		return text
	end
	text = text:gsub("\197\147", "\197\146")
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

-- False for nil and for secret values. The secret check comes first, so a
-- secret is never compared.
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

-- The rank the player knows of a spell, or nil. Forever can teach a spell's
-- ranks under new IDs, so an unknown ID is looked up again by its name, which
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

-- Attacks per class for the range fade of unit frames and nameplates, lowest
-- rank. Attacks on the next swing (Heroic Strike, Raptor Strike, Maul, Cleave)
-- are left out: the game calls them in range at any distance.
local HARM_PROBES = {
	DRUID = { 5176, 8921 }, -- Wrath, Moonfire
	HUNTER = { 75, 2974, 1495 }, -- Auto Shot, Wing Clip, Mongoose Bite
	MAGE = { 133, 116, 5143 }, -- Fireball, Frostbolt, Arcane Missiles
	PALADIN = { 20271, 853 }, -- Judgement, Hammer of Justice
	PRIEST = { 585, 589 }, -- Smite, Shadow Word: Pain
	ROGUE = { 1752, 2764, 2480, 7918, 7919 }, -- Sinister Strike, Throw, Shoot Bow, Gun and Crossbow
	SHAMAN = { 403, 8042 }, -- Lightning Bolt, Earth Shock
	WARLOCK = { 686, 172 }, -- Shadow Bolt, Corruption
	WARRIOR = { 772, 1715, 100, 2764, 2480, 7918, 7919 }, -- Rend, Hamstring, Charge, Throw, Shoot Bow, Gun and Crossbow
}

-- A druid in cat or bear form fights in melee, whatever caster spells it knows.
-- GetShapeshiftFormID: 1 cat, 5 bear, 8 dire bear.
local FORM_PROBES = {
	[1] = { 1082 }, -- Claw
	[5] = { 6795, 5211 }, -- Growl, Bash
	[8] = { 6795, 5211 },
}

local harmProbes = {}

-- The known probes for the class, or for the form a druid is in.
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

-- For SPELLS_CHANGED.
function K.ResetHarmProbes()
	for key in next, harmProbes do
		harmProbes[key] = nil
	end
end

-- A friend, a Battle.net friend or a guild member. Goes by GUID, so a
-- look-alike name cannot pass.
function K.IsKnownPlayer(guid)
	if K.IsSecret(guid) or not guid then
		return false
	end
	if _G.C_FriendList.IsFriend(guid) or _G.IsGuildMember(guid) then
		return true
	end
	local account = _G.C_BattleNet.GetAccountInfoByGUID(guid)
	return account and account.isFriend or false
end

-- True while the game holds addon chat back (encounters, challenge modes, PvP
-- matches and restricted maps). A send is then blocked with an error the caller
-- cannot see, so automatic messages check this first.
function K.ChatLocked()
	local locked = _G.C_ChatInfo and _G.C_ChatInfo.InChatMessagingLockdown
	return locked and locked() and true or false
end

-- The chat channel that reaches the whole group, or nil when solo. A group the
-- game made (dungeon finder, battleground) only hears INSTANCE_CHAT: RAID or
-- PARTY there reach a home group at most. The chat box uses the same test.
function K.GroupChannel()
	if _G.IsInGroup(_G.LE_PARTY_CATEGORY_INSTANCE) then
		return "INSTANCE_CHAT"
	elseif _G.IsInRaid() then
		return "RAID"
	elseif _G.IsInGroup() then
		return "PARTY"
	end
end

-- Difficulty color for a unit's level, or nil for units we cannot attack, as on
-- the Blizzard target frame. Asks the server, which accounts for scaled zones
-- and level sync, and falls back to the level gap.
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

-- UnitLevel can still give the old level while PLAYER_LEVEL_UP runs, so the
-- level from the event counts until it catches up.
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

-- Effective levels, as on the Blizzard target frame, so a synced or scaled
-- fight compares what counts.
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

-- Turns one of the game's format strings, such as LOOT_ITEM_SELF, into an
-- anchored pattern with a capture for each %s and %d. Numbered arguments (%1$s)
-- can change order between languages, so such a string gives nil.
function K.FormatToPattern(text)
	if type(text) ~= "string" or text:find("%$") then
		return nil
	end
	text = text:gsub("%%s", "\001"):gsub("%%d", "\002")
	text = text:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
	text = text:gsub("\001", "(.-)"):gsub("\002", "(%%d+)")
	return "^" .. text .. "$"
end

-- Equipment slots by equip location, for comparing gear against what is worn.
-- Trinkets are left out because their worth is in the effect and not the item
-- level, shirts and tabards because they are cosmetic.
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

-- Gear whose look is not in the transmog collection yet, which the junk logic
-- keeps. Anything the game cannot answer for (not gear, no appearance, a hidden
-- link) counts as collected.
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

-- The test Blizzard's secure helpers make before they accept a value from addon
-- code, with the plain combat check as a fallback.
function K.CombatRestricted()
	local restricted = _G.C_RestrictedActions and _G.C_RestrictedActions.IsAddOnRestrictionActive
	local combatType = _G.Enum and _G.Enum.AddOnRestrictionType and _G.Enum.AddOnRestrictionType.Combat
	if restricted and combatType then
		return restricted(combatType) and true or false
	end
	return InCombatLockdown() and true or false
end

-- Aura reads go secret under the combat, encounter, challenge mode and PvP
-- match restrictions.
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

-- Whether a missing aura may be withheld and not down. ShouldSpellAuraBeSecret
-- is asked only while auras are restricted. A caller with several spells can
-- pass the K.AurasRestricted answer it has, which saves four checks per spell.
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

-- Menus built or extended from addon code stay closed in combat. A title,
-- divider or spacer row marks itself through the gamepad secure helper, which
-- refuses addon code in combat ("Interface action failed"), and such a menu can
-- leave secure menu actions like Set Focus failing until a reload.
function K.MenuBlocked(quiet)
	if not K.CombatRestricted() then
		return false
	end
	if not quiet and _G.UIErrorsFrame and _G.ERR_NOT_IN_COMBAT then
		_G.UIErrorsFrame:AddMessage(_G.ERR_NOT_IN_COMBAT, 1, 0.1, 0.1)
	end
	return true
end

-- Keeps one of our frames, with its children, out of the Gamepad UI cursor. The
-- game drives every button it finds in a focused Blizzard panel from secure
-- code, and one of ours there taints the chat focus path (SELECTED_CHAT_FRAME
-- and the active edit box globals).
-- This is the game's own opt out. It writes the flag through a secure handler,
-- which is safe from addon code but refused in combat. The flag does nothing
-- while the Gamepad UI is off, so it is always set.
function K.IgnoreGamepadNav(frame)
	local mark = _G.SmartNavigation_MarkFrameIgnored
	if not (mark and frame) then
		return
	end
	if K.CombatRestricted() then
		-- Runs the test again, since a restriction can outlast combat.
		K.DeferCombat(frame, function()
			K.IgnoreGamepadNav(frame)
		end)
		return
	end
	mark(frame)
end

-- Modules that hand a job back to the game's own gamepad frames check this once
-- when they enable, so switching it needs a reload.
function K.IsGamepadUI()
	local inputUtil = _G.InputUtil
	return (inputUtil and inputUtil.IsGamepadUIEnabled and inputUtil.IsGamepadUIEnabled()) and true or false
end

-- Lets the Gamepad UI cursor reach one of our windows. The game's frame manager
-- only drives Blizzard panels and frames that report themselves shown, and it
-- refuses addon calls in combat. B clicks the frame's CloseButton.
-- K.IgnoreGamepadNav queues under the frame itself, so this job has its own key
-- per frame and the two never replace each other.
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
	-- SyncGamepadFrame reads IsShown when it runs, so the last state counts.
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

-- Returns mapID, x, y (0 to 1) and the position vector, or nil. Instanced
-- content can give a secret position, which cannot be compared or scaled, and
-- 0, 0 is what the game gives when it has no position.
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

-- Any other mode than "Tenths" or "Whole" follows the game's own setting, a
-- CVar from 12.1.5 that its map panel and minimap readout use as well.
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

-- oUF keeps its channel state private, so ask the client. The spell name of
-- anyone but you and your pet is secret, but the cast bar ID at the end never
-- is.
do
	local UnitChannelInfo = UnitChannelInfo
	function K.IsChanneling(unit)
		if not unit then
			return false
		end
		local spell, _, _, _, _, _, _, _, _, _, castBarID = UnitChannelInfo(unit)
		if K.IsSecret(spell) then
			return K.IsSecret(castBarID) or castBarID ~= nil
		end
		return spell ~= nil and spell ~= ""
	end
end

-- Gold for a cast, green for a channel, gray for one you cannot interrupt.
-- notInterruptible can be a secret boolean (enemy casts), which only
-- SetVertexColorFromBoolean may look at. That setter refuses a plain value.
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

-- Threat colors for nameplates and unit frames. A tank wants aggro (green while
-- holding it), everyone else wants none (red once they pull it). Nil means the
-- safe case, and the caller keeps the normal reaction color.
do
	-- Blizzard's threat hues in the softened tones of the reaction palette.
	-- Aggro uses the rage red, a shade deeper than hostile.
	local THREAT_HOLD = { 0.25, 0.72, 0.30 }
	local THREAT_WARN = { 0.93, 0.76, 0.15 }
	local THREAT_AGGRO = { 0.89, 0.18, 0.18 }
	-- Defensive Stance, Bear Form, Dire Bear Form, Righteous Fury.
	local TANK_AURAS = { 71, 5487, 9634, 25780 }

	-- Assigned group role first, then the stance, form or aura, so it is right
	-- while solo too. Nil means a read came back secret and nothing else
	-- settled it, and the caller keeps its last answer.
	local function ReadIsTank()
		local role = _G.UnitGroupRolesAssigned and _G.UnitGroupRolesAssigned("player")
		if K.IsSecret(role) then
			return nil
		end
		if role == "TANK" then
			return true
		end
		-- Forever has no specializations, so a tank is read from what is
		-- active: Defensive Stance, a bear form or Righteous Fury.
		local getAura = C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID
		local unreadable = false
		local restricted
		if getAura then
			for _, spellID in ipairs(TANK_AURAS) do
				-- While auras are restricted, nil can also mean an aura that
				-- would be secret, so it only means "not up" for one the game
				-- does not withhold. A secret result cannot be tested for
				-- truth.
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

	-- Every nameplate asks on each color update, so the answer is kept until
	-- the player's auras or group role change.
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

-- Our own snap has to win over the game's.
function K.DisablePixelSnap(object)
	if object.SetSnapToPixelGrid then
		object:SetSnapToPixelGrid(false)
		object:SetTexelSnappingBias(0)
	end
end

-- Fonts

-- A drop shadow on an outlined glyph looks muddy.
local function ShadowOffset(style)
	if style and strfind(style, "OUTLINE") then
		return 0, 0
	end
	return 1, -1
end

function K.FontOutlineStyle()
	return (C.General and C.General.FontOutline) and "OUTLINE" or ""
end

function K.SetFont(fontString, size, style)
	fontString:SetFont(K.GetFont(C.General and C.General.Font), size or 12, style or "")
	fontString:SetShadowColor(0, 0, 0, 1)
	fontString:SetShadowOffset(ShadowOffset(style))
	return fontString
end

-- At a low UI scale the game raises small fonts to a floor (sizes 8 to 13 all
-- drew at 14 at scale 0.533), so anything sized around text measures it.
function K.DrawnFontSize(fontString)
	local _, size = fontString:GetFont()
	local scale = fontString.GetTextScale and fontString:GetTextScale() or 1
	return floor((size or 12) * scale + 0.5)
end

-- For text the client drew larger than asked (the small font floor above). Text
-- scale applies after that floor.
function K.ShrinkToAskedSize(fontString, size)
	local _, drawn = fontString:GetFont()
	if drawn and drawn > size + 0.5 then
		fontString:SetTextScale(size / drawn)
	end
end

-- The largest size up to the asked one that fits a bar of this height.
function K.FitFontSize(size, height, ratio)
	local fit = floor((height or 0) * (ratio or 0.7))
	if fit < 7 then
		fit = 7
	end
	return (size and size < fit) and size or fit
end

-- The border comes separately.
function K.CreateBackground(frame, r, g, b, a)
	local bg = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
	bg:SetAllPoints()
	bg:SetColorTexture(r or 0.06, g or 0.06, b or 0.06, a or 0.9)
	K.DisablePixelSnap(bg)
	frame.KKUI_Background = bg
	return bg
end

-- Durability and bag space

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

-- Returns a palette key.
function K.DurabilityColor(share)
	return share <= 0.2 and "negative" or share <= 0.5 and "warning" or "text"
end

-- Counts only normal bags: a quiver or soul bag is no room for loot.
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

-- Config and bag toolbar icons come from the game's icon library. The crop
-- trims the baked border, as on an item button.

local GUI_ICON_PATH = "Interface\\ICONS\\"

function K.SetGUIIcon(texture, icon)
	if not texture or type(icon) ~= "string" then
		return
	end
	if not icon:find("\\") then
		icon = GUI_ICON_PATH .. icon
	end
	texture:SetTexture(icon)
	texture:SetTexCoord(0.08, 0.92, 0.08, 0.92)
end
