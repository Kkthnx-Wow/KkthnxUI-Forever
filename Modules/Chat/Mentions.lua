--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Chat/Mentions.lua
	Purpose:
		Colour the names of your group's members by class where someone writes them
		in a message, so "heal Anna" shows at a glance who is meant. A message
		filter like the keyword highlighter, so links are never reached into.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:GetModule("Chat")

local ipairs = ipairs
local next = next
local type = type
local find = string.find
local gsub = string.gsub
local lower = string.lower
local wipe = wipe
local IsInRaid = IsInRaid
local GetNumGroupMembers = GetNumGroupMembers
local UnitClass = UnitClass
local UnitIsUnit = UnitIsUnit
local UnitName = UnitName
local IsSecret = K.IsSecret

-- Shorter names are too often plain words or initials.
local MIN_LENGTH = 3
-- What the game calls a member whose name has not arrived.
local UNKNOWN = _G.UNKNOWNOBJECT

-- Lowercased first name -> class file, or false for one that two members of
-- different classes share.
local classByName = {}

local function ReadNames()
	wipe(classByName)
	local prefix = IsInRaid() and "raid" or "party"
	for i = 1, GetNumGroupMembers() do
		local unit = prefix .. i
		local name = UnitName(unit)
		local _, class = UnitClass(unit)
		-- Your own name belongs to the keyword highlighter.
		local own = UnitIsUnit(unit, "player")
		if not IsSecret(name) and not IsSecret(class) and not IsSecret(own) and name and class and not own and name ~= UNKNOWN and #name >= MIN_LENGTH then
			local key = lower(name)
			local known = classByName[key]
			if known == nil then
				classByName[key] = class
			elseif known ~= class then
				classByName[key] = false
			end
		end
	end
end

local function ColorWord(word)
	local class = classByName[lower(word)]
	if class then
		return K.ClassColorText(class, word)
	end
end

-- A run of letters. Bytes past ASCII count, for names with accents.
local function ColorRun(text)
	return (gsub(text, "[%a\128-\255]+", ColorWord))
end

local function ColorNames(text)
	return Module.OutsideCodes(text, ColorRun)
end

local function Filter(_, _, message, ...)
	if not C.Chat.ColorMentions or not next(classByName) or type(message) ~= "string" or IsSecret(message) then
		return false
	end
	-- An icon's code holds a file path, and a name must not be coloured in there.
	if find(message, "|[TA]") then
		return false
	end
	local colored = Module.OutsideLinks(message, ColorNames)
	if colored == message then
		return false
	end
	return false, colored, ...
end

function Module:SetupMentions()
	for _, event in ipairs(self.URL_EVENTS) do
		ChatFrameUtil.AddMessageEventFilter(event, Filter)
	end
	local function Queue()
		K.Coalesce("Chat.Mentions", 1, ReadNames)
	end
	self:RegisterEvent("GROUP_ROSTER_UPDATE", Queue)
	self:RegisterEvent("PLAYER_ENTERING_WORLD", Queue)
	-- A name that comes in after its member joined.
	self:RegisterEvent("UNIT_NAME_UPDATE", function(_, _, unit)
		if not IsSecret(unit) and type(unit) == "string" and (find(unit, "^party%d") or find(unit, "^raid%d")) then
			Queue()
		end
	end)
	Queue()
end
