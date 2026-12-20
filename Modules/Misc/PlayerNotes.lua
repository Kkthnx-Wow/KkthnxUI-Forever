--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Misc/PlayerNotes.lua
	Purpose:
		A private note on any player, kept for every character on the account.

		Setting one. Right-click a player on a unit frame, a name in chat, or the
		friends or guild list, then Set Note. /kk note does the same for your
		target, /kk note Name Surname for anyone. Saving an empty note removes it.

		Seeing one. A Note line on the player's tooltip, and a Note tag on a
		group finder row whose leader has one.

		Names. Forever has no realms. A player is "Firstname Surname", and chat
		links hand the same name over as "Firstname-Surname". Both are stored
		under one key. Group finder results carry only a name, so names, not
		GUIDs, are the key everywhere.

		Saved in KkthnxUIDB.playerNotes as { [key] = { name, text, time } }.
		Notes are kept while the option is off, they just are not shown.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:NewModule("PlayerNotes")
K.PlayerNotes = Module

local _G = _G
local format = string.format
local gsub = string.gsub
local ipairs = ipairs
local lower = string.lower
local match = string.match
local sub = string.sub
local time = time
local type = type

local UnitExists = UnitExists
local UnitIsPlayer = UnitIsPlayer
local UnitName = UnitName

local IsSecret = K.IsSecret

-- Blizzard's own limit for a friend or recent ally note.
local MAX_LETTERS = 127
local LABEL_COLOR = "|cffffd100"

-- Every player menu that can carry a name. SELF is left out on purpose.
local MENU_TYPES = {
	"PLAYER",
	"PARTY",
	"RAID_PLAYER",
	"RAID",
	"TARGET",
	"FOCUS",
	"ENEMY_PLAYER",
	"FRIEND",
	"FRIEND_OFFLINE",
	"GUILD",
	"GUILD_OFFLINE",
	"CHAT_ROSTER",
	"COMMUNITIES_WOW_MEMBER",
	"COMMUNITIES_GUILD_MEMBER",
	"RECENT_ALLY",
	"RECENT_ALLY_OFFLINE",
}

-- ---------------------------------------------------------------------------
-- Names
-- ---------------------------------------------------------------------------

local function Readable(value)
	return type(value) == "string" and not IsSecret(value) and value ~= ""
end

-- True when the name already ends in the surname as its own word, "Ann Lee"
-- or "Ann-Lee" for "Lee". A plain substring test would take "Leeroy" as
-- carrying "Lee" and drop the surname.
local function EndsWithSurname(name, surname)
	name, surname = lower(name), lower(surname)
	local cut = #name - #surname
	if cut < 1 or sub(name, cut + 1) ~= surname then
		return false
	end
	local before = sub(name, cut, cut)
	return before == " " or before == "-"
end

-- One spelling for a player, "Firstname Surname". A surname passed apart is
-- added unless the name already carries it (some menus hand over both).
function Module.NameOf(name, surname)
	if not Readable(name) then
		return nil
	end
	if Readable(surname) and not EndsWithSurname(name, surname) then
		name = name .. " " .. surname
	end
	name = gsub(name, "%-", " ")
	name = gsub(name, "%s+", " ")
	name = match(name, "^ ?(.-) ?$")
	return name ~= "" and name or nil
end

local function KeyOf(name)
	return K.Lower(name)
end

-- A unit's name, only for a real player and never for you.
local function UnitPlayerName(unit)
	if not Readable(unit) or not UnitExists(unit) then
		return nil
	end
	local isPlayer = UnitIsPlayer(unit)
	if IsSecret(isPlayer) or not isPlayer then
		return nil
	end
	local name = Module.NameOf(UnitName(unit))
	if name and name == Module.NameOf(UnitName("player")) then
		return nil
	end
	return name
end

-- ---------------------------------------------------------------------------
-- Storage
-- ---------------------------------------------------------------------------

local function Store(create)
	local db = _G.KkthnxUIDB
	if not db then
		return nil
	end
	if create and type(db.playerNotes) ~= "table" then
		db.playerNotes = {}
	end
	return type(db.playerNotes) == "table" and db.playerNotes or nil
end

-- The note as it was typed, or nil. Ignores the option, for the edit box.
local function Saved(name)
	local notes = name and Store(false)
	-- Up to 1.1.20 the key kept capitals like Ä and И.
	local note = notes and (notes[KeyOf(name)] or notes[lower(name)])
	if type(note) == "table" and type(note.text) == "string" and note.text ~= "" then
		return note.text
	end
	return nil
end

-- The note to show for a name in any spelling, or nil while the option is off.
function Module.Get(name, surname)
	if not C.GroupTools.PlayerNotes then
		return nil
	end
	return Saved(Module.NameOf(name, surname))
end

-- Saves the note, or removes it when the text is blank.
function Module.Set(name, text)
	name = Module.NameOf(name)
	if not name or type(text) ~= "string" then
		return false
	end
	text = match(text, "^%s*(.-)%s*$")
	local key = KeyOf(name)
	local notes = Store(false)
	if notes then
		notes[key], notes[lower(name)] = nil, nil
	end
	if text ~= "" then
		Store(true)[key] = { name = name, text = text, time = time() }
	end
	return true
end

-- ---------------------------------------------------------------------------
-- Showing
-- ---------------------------------------------------------------------------

-- An edit box hands a typed | back as ||. Fold those first, then double every
-- bar, so the note shows as typed and never reads as a colour or link code.
function Module.Safe(text)
	text = gsub(text, "||", "|")
	return (gsub(text, "|", "||"))
end

-- "Note: text" with a gold label, or nil.
function Module.Line(name, surname)
	local text = Module.Get(name, surname)
	if not text then
		return nil
	end
	return LABEL_COLOR .. (_G.NOTE_COLON or "Note:") .. "|r " .. Module.Safe(text)
end

-- A short gold tag for lists, or "".
function Module.Tag(name, surname)
	return Module.Get(name, surname) and (LABEL_COLOR .. L["Note"] .. "|r") or ""
end

local function OnUnitTooltip(tt)
	if tt ~= _G.GameTooltip then
		return
	end
	local _, unit = tt:GetUnit()
	local name = UnitPlayerName(unit)
	local line = name and Module.Line(name)
	if line then
		tt:AddLine(line, 1, 1, 1, true)
	end
end

-- ---------------------------------------------------------------------------
-- Editing
-- ---------------------------------------------------------------------------

function Module.Edit(name, surname)
	name = Module.NameOf(name, surname)
	if not name then
		return
	end
	K.Prompt(format(L["Note for %s"], name), Saved(name) or "", function(text)
		Module.Set(name, text)
	end, MAX_LETTERS)
end

local function MenuName(contextData)
	if type(contextData) ~= "table" then
		return nil
	end
	if contextData.unit then
		return UnitPlayerName(contextData.unit)
	end
	local name = Module.NameOf(contextData.name, contextData.surname)
	if name and name == Module.NameOf(UnitName("player")) then
		return nil
	end
	return name
end

local function OnUnitMenu(_, root, contextData)
	-- The unit menu is Blizzard's and still opens in combat, just without the
	-- note entry, see K.MenuBlocked.
	if not C.GroupTools.PlayerNotes or K.MenuBlocked(true) then
		return
	end
	local name = MenuName(contextData)
	if not name then
		return
	end
	root:CreateDivider()
	root:CreateButton(Saved(name) and L["Edit Note"] or L["Set Note"], function()
		Module.Edit(name)
	end)
end

-- /kk note [name]. No name means your target.
function Module:Command(rest)
	if not C.GroupTools.PlayerNotes then
		K.Print(L["Player notes are turned off in Group Tools."])
		return
	end
	local name = Readable(rest) and Module.NameOf(rest) or UnitPlayerName("target")
	if not name then
		K.Print(L["Usage: /kk note Name Surname, or target a player and type /kk note"])
		return
	end
	Module.Edit(name)
end

-- ---------------------------------------------------------------------------
-- Setup
-- ---------------------------------------------------------------------------

function Module:OnEnable()
	if self.installed or not C.GroupTools.PlayerNotes then
		return
	end
	self.installed = true

	local menu = _G.Menu
	if menu and menu.ModifyMenu then
		for _, which in ipairs(MENU_TYPES) do
			menu.ModifyMenu("MENU_UNIT_" .. which, OnUnitMenu)
		end
	end

	local processor = _G.TooltipDataProcessor
	if processor and processor.AddTooltipPostCall and _G.Enum and _G.Enum.TooltipDataType then
		processor.AddTooltipPostCall(_G.Enum.TooltipDataType.Unit, OnUnitTooltip)
	end
end
