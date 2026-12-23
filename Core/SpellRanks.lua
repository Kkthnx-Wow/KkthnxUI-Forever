--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Core/SpellRanks.lua
	Purpose:
		Finds every spell ID that goes by the same name. Each rank of a spell
		has an ID of its own, and the game's aura filters take IDs only, so a
		list that names one rank has to be widened to all of them.

		K.SpellRanks(id, onReady) returns a list of IDs. One not looked up
		before comes back as only itself, and onReady() runs once the rest are
		known. They are found by reading the names of the client's spells, a
		few milliseconds at a time over the next seconds. The answer is saved
		until the game is patched.
-----------------------------------------------------------------------------]]

local K = KkthnxUI[1]

local CreateFrame = CreateFrame
local GetBuildInfo = GetBuildInfo
local debugprofilestop = debugprofilestop
local ipairs, pairs, next = ipairs, pairs, next
local type = type
local IsSecret = K.IsSecret

-- Where Forever's spells are. The gaps between hold a handful of odd ones.
local RANGES = { { 1, 90000 }, { 320000, 480000 }, { 1200000, 1400000 } }
-- Milliseconds of reading in one frame, and names read between looks at the
-- clock.
local BUDGET = 2
local STEP = 200

local wanted = {} -- [name] = the IDs asked about, for the pass that comes next
local listeners = {}
local reader

local function Cache()
	local _, build = GetBuildInfo()
	local cache = KkthnxUIDB.spellRanks
	if type(cache) ~= "table" or cache.build ~= build or type(cache.lists) ~= "table" then
		cache = { build = build, lists = {} }
		KkthnxUIDB.spellRanks = cache
	end
	return cache.lists
end

-- An imported list can hold numbers the client cannot take as a spell ID.
function K.IsSpellID(id)
	return id ~= nil and id > 0 and id < 2 ^ 31
end

local function SpellName(id)
	if not K.IsSpellID(id) then
		return
	end
	local name = C_Spell.GetSpellName(id)
	if not IsSecret(name) and type(name) == "string" and name ~= "" then
		return name
	end
end

local StartReading

local function Finish()
	reader:Hide()
	local asked, found = reader.asked, reader.found
	reader.asked, reader.found = nil, nil
	local lists = Cache()
	for name, ids in pairs(asked) do
		for id in pairs(ids) do
			local list, hasOwn = found[name] or {}, false
			for _, rank in ipairs(list) do
				hasOwn = hasOwn or rank == id
			end
			if not hasOwn then
				list[#list + 1] = id
			end
			lists[id] = list
		end
	end
	local calls = listeners
	listeners = {}
	for fn in pairs(calls) do
		K.SafeCall(fn)
	end
	-- Asked for while this pass was under way.
	if next(wanted) then
		StartReading()
	end
end

local function Read(self)
	local stop = debugprofilestop() + BUDGET
	local asked, found = self.asked, self.found
	repeat
		local range = RANGES[self.range]
		if not range then
			Finish()
			return
		end
		local last = self.at + STEP
		if last > range[2] then
			last = range[2]
		end
		for id = self.at, last do
			local name = SpellName(id)
			if name and asked[name] then
				local list = found[name]
				if not list then
					list = {}
					found[name] = list
				end
				list[#list + 1] = id
			end
		end
		self.at = last + 1
		if self.at > range[2] then
			self.range = self.range + 1
			self.at = RANGES[self.range] and RANGES[self.range][1]
		end
	until debugprofilestop() >= stop
end

function StartReading()
	if not reader then
		reader = CreateFrame("Frame")
		reader:Hide()
		reader:SetScript("OnUpdate", Read)
	end
	if reader.asked then
		return
	end
	reader.asked, reader.found = wanted, {}
	wanted = {}
	reader.range, reader.at = 1, RANGES[1][1]
	reader:Show()
end

function K.SpellRanks(id, onReady)
	local known = Cache()[id]
	if known then
		return known
	end
	local name = SpellName(id)
	if name then
		-- A pass under way for this very ID answers it.
		local running = reader and reader.asked and reader.asked[name]
		if not (running and running[id]) then
			wanted[name] = wanted[name] or {}
			wanted[name][id] = true
		end
		if onReady then
			listeners[onReady] = true
		end
		StartReading()
	end
	return { id }
end

-- The IDs in a comma separated list setting with all their ranks, as the table
-- the game's filters take. Nil when the list is empty.
function K.SpellRankSet(text, onReady)
	local set
	for id in string.gmatch(type(text) == "string" and text or "", "%d+") do
		for _, rank in ipairs(K.SpellRanks(tonumber(id), onReady)) do
			set = set or {}
			set[rank] = true
		end
	end
	return set
end
