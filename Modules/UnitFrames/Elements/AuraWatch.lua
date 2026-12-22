--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/UnitFrames/Elements/AuraWatch.lua
	Purpose:
		Corner Aura Watch for party and raid frames. Small dots (or icons) in the
		frame corners light up when one of the tracked auras from AuraWatchList is
		present, so a healer can read their heals over time without squinting at
		the debuff row. Registered as our own oUF element so it refreshes on
		UNIT_AURA like everything else.

		Each entry names the one filter it can be found under: buffs by default,
		debuffs with debuff = true, and only the player's own with mine = true.
		Only those filters are walked, so a frame with a few tracked heals never
		iterates the whole buff list, and "is it mine" is answered by the game's
		PLAYER filter instead of an aura field.

		Midnight notes: aura fields can be secret values, so the count and swipe
		are only driven when they read as plain numbers.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:GetModule("UnitFrames")
local Build = Module.Build
local oUF = K.oUF

local CreateFrame = CreateFrame
local UnitIsUnit = UnitIsUnit
local IsSecret = K.IsSecret
local GetAuraDataByIndex = C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
local GetSpellName = C_Spell and C_Spell.GetSpellName

-- Where each named corner sits on the health bar, with a small inset so the dot
-- clears the border.
local CORNERS = {
	TOPLEFT = { "TOPLEFT", 2, -2 },
	TOPRIGHT = { "TOPRIGHT", -2, -2 },
	BOTTOMLEFT = { "BOTTOMLEFT", 2, 2 },
	BOTTOMRIGHT = { "BOTTOMRIGHT", -2, 2 },
	CENTER = { "CENTER", 0, 0 },
}

-- ---------------------------------------------------------------------------
-- Corner widgets
-- ---------------------------------------------------------------------------

-- Build one corner widget on demand, a dot plus a hidden icon/swipe so a single
-- widget can render either style depending on the matched entry.
local function GetCorner(element, corner)
	if element.corners[corner] then
		return element.corners[corner]
	end

	local anchor = CORNERS[corner] or CORNERS.TOPLEFT
	local host = element.__owner.Health or element.__owner
	local size = element.size or 8

	local button = CreateFrame("Frame", nil, element)
	button:SetSize(size, size)
	button:SetPoint(anchor[1], host, anchor[1], anchor[2], anchor[3])
	button:SetFrameLevel(host:GetFrameLevel() + 5)
	button:Hide()

	local dot = button:CreateTexture(nil, "OVERLAY")
	dot:SetAllPoints()
	dot:SetTexture(C.Media.Textures.White8x8)
	button.Dot = dot

	local icon = button:CreateTexture(nil, "OVERLAY")
	icon:SetAllPoints()
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	icon:Hide()
	button.Icon = icon
	K.CreateBorder(button)
	if button.KKUI_Border then
		button.KKUI_Border:SetShown(false)
	end

	local cd = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
	cd:SetAllPoints()
	cd:SetReverse(true)
	cd:SetHideCountdownNumbers(true)
	K.StyleCooldownSwipe(cd)
	cd:Hide()
	button.Cooldown = cd

	local count = button:CreateFontString(nil, "OVERLAY")
	K.SetFont(count, 10, K.FontOutlineStyle())
	count:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", 2, -1)
	button.Count = count

	element.corners[corner] = button
	return button
end

-- Config mode borrows this to light each corner.
Module.GetWatchCorner = GetCorner

local NONE = {}
local OWN_UNITS = { "player", "pet", "vehicle" }

-- Show a matched entry in its corner, either as a plain coloured dot or as the
-- spell icon with its swipe.
local function ShowEntry(element, entry, data)
	local button = GetCorner(element, entry.corner or "TOPLEFT")

	if entry.style == "icon" then
		button.Dot:Hide()
		button.Icon:SetTexture(data.icon)
		button.Icon:Show()
		if button.KKUI_Border then
			button.KKUI_Border:SetShown(true)
		end

		local duration = data.duration
		local expiration = data.expirationTime
		if not IsSecret(duration) and not IsSecret(expiration) and duration and expiration and duration > 0 then
			button.Cooldown:SetCooldown(expiration - duration, duration)
			button.Cooldown:Show()
		else
			button.Cooldown:Hide()
		end
	else
		button.Icon:Hide()
		button.Cooldown:Hide()
		if button.KKUI_Border then
			button.KKUI_Border:SetShown(false)
		end
		local c = entry.color or { 1, 1, 1 }
		button.Dot:SetVertexColor(c[1], c[2], c[3])
		button.Dot:Show()
	end

	local apps = data.applications
	if not IsSecret(apps) and apps and apps > 1 then
		button.Count:SetText(apps)
	else
		button.Count:SetText("")
	end

	button:Show()
end

-- ---------------------------------------------------------------------------
-- oUF element
-- ---------------------------------------------------------------------------

-- The filter an entry is found under. Part of the lookup, so it is worked out once
-- per entry when the element is built.
local function FilterFor(entry)
	local base = entry.debuff and "HARMFUL" or "HELPFUL"
	return entry.mine and (base .. "|PLAYER") or base
end

-- The watch key an aura matches, or nil. The second return is true when the
-- aura could not be read well enough to tell.
local function WatchKey(element, data)
	-- Matched by name first. Forever gives every rank of a spell its own
	-- ID (Renew is 139, 6074, 6075 and on), and the list names one, so an
	-- ID match alone only ever lit up rank 1. The ID is the fallback for a
	-- name that reads as secret. With both secret the aura is skipped.
	local name, spellId = data.name, data.spellId
	local nameSecret, idSecret = IsSecret(name), IsSecret(spellId)
	if not nameSecret and name and element.byName[name] then
		return element.byName[name]
	end
	if not idSecret and spellId and element.watch[spellId] then
		return spellId
	end
	return nil, nameSecret or idSecret
end

local function MatchAura(element, filter, data)
	local key, unread = WatchKey(element, data)
	if unread then
		element.unread = true
	end
	local entry = key and element.watch[key]
	-- An aura can show up under a wider filter than its entry asked for, a
	-- shared buff walk finding someone else's copy of a "mine" entry.
	if entry and element.entryFilter[key] == filter then
		ShowEntry(element, entry, data)
		local id = data.auraInstanceID
		if IsSecret(id) or not id then
			element.unread = true
		else
			element.shown[id] = true
		end
	end
end

local function Readable(value)
	return not IsSecret(value) and not (type(value) == "table" and canaccesstable and not canaccesstable(value))
end

-- Whether someone else put this aura there, for certain. Yours counts as yours
-- from a pet or a vehicle too, as the PLAYER filter has it.
local function NotMine(data)
	local source = data.sourceUnit
	if IsSecret(source) or type(source) ~= "string" then
		return false
	end
	for _, own in ipairs(OWN_UNITS) do
		local same = UnitIsUnit(source, own)
		if IsSecret(same) or same then
			return false
		end
	end
	return true
end

-- Whether a UNIT_AURA payload can be ignored: nothing it adds is watched, and
-- nothing it updates or removes is on show. In a raid most aura changes are
-- neither, and each one used to read every aura on the unit again. Anything
-- unreadable, now or in the last pass, means a full pass.
local function CanSkip(element, info)
	if element.unread or type(info) ~= "table" or not Readable(info) then
		return false
	end
	local full, added = info.isFullUpdate, info.addedAuras
	local updated, removed = info.updatedAuraInstanceIDs, info.removedAuraInstanceIDs
	if not (Readable(full) and Readable(added) and Readable(updated) and Readable(removed)) or full then
		return false
	end
	for _, data in ipairs(added or NONE) do
		if not Readable(data) then
			return false
		end
		local key, unread = WatchKey(element, data)
		-- Another healer's copy of a spell watched only from you never lights up.
		if unread or (key and not (element.watch[key].mine and NotMine(data))) then
			return false
		end
	end
	for _, id in ipairs(updated or NONE) do
		if IsSecret(id) or element.shown[id] then
			return false
		end
	end
	for _, id in ipairs(removed or NONE) do
		if IsSecret(id) or element.shown[id] then
			return false
		end
	end
	return true
end

-- Unreadable auras in a row before the walk gives up on a filter.
local MAX_MISSES = 3

local function Update(self, event, unit, info)
	if unit and unit ~= self.unit then
		return
	end
	local element = self.AuraWatch
	unit = self.unit
	if not unit or not GetAuraDataByIndex or not element.watch then
		return
	end

	if event == "UNIT_AURA" and CanSkip(element, info) then
		return
	end
	element.shown = element.shown and wipe(element.shown) or {}
	element.unread = nil

	-- Hide last pass first, then relight only what is present now.
	for _, button in pairs(element.corners) do
		button:Hide()
	end

	for _, filter in ipairs(element.filters) do
		local misses = 0
		for i = 1, 40 do
			local data, failed = K.GetAuraData(unit, i, filter)
			-- A read that threw is one unreadable aura, not the end of the list,
			-- so the walk carries on past it. A first aura that throws, or a run
			-- of them, means the client refuses this unit's auras as a whole, and
			-- trying all forty on every UNIT_AURA would only pile up errors.
			if data then
				misses = 0
				MatchAura(element, filter, data)
			elseif not failed then
				break
			else
				element.unread = true
				misses = misses + 1
				if i == 1 or misses >= MAX_MISSES then
					break
				end
			end
		end
	end
end

local function Path(self, ...)
	return (self.AuraWatch.Override or Update)(self, ...)
end

local function ForceUpdate(element)
	return Path(element.__owner, "ForceUpdate", element.__owner.unit)
end

local function Enable(self)
	local element = self.AuraWatch
	if element then
		element.__owner = self
		element.ForceUpdate = ForceUpdate
		-- Nothing read yet, so the first event always gets a full pass.
		element.unread = true
		self:RegisterEvent("UNIT_AURA", Path)
		return true
	end
end

local function Disable(self)
	local element = self.AuraWatch
	if element then
		self:UnregisterEvent("UNIT_AURA", Path)
		for _, button in pairs(element.corners) do
			button:Hide()
		end
	end
end

oUF:AddElement("AuraWatch", Path, Enable, Disable)

-- ---------------------------------------------------------------------------
-- Builder
-- ---------------------------------------------------------------------------

-- Attaches the watch to a group frame. size is the dot/icon edge in pixels.
function Build.AuraWatch(self, size)
	if not C.Unitframe.AuraWatch then
		return
	end
	local watch = K.AuraWatch
	if not watch or not next(watch) then
		return
	end

	local element = CreateFrame("Frame", nil, self)
	element:SetAllPoints(self.Health or self)
	element.size = size or 8
	element.corners = {}
	element.watch = watch
	local filters, entryFilter, byName, seen = {}, {}, {}, {}
	for spellId, entry in pairs(watch) do
		local filter = FilterFor(entry)
		entryFilter[spellId] = filter
		if not seen[filter] then
			seen[filter] = true
			filters[#filters + 1] = filter
		end
		-- The name this client gives the listed ID, which every rank shares.
		local name = GetSpellName and GetSpellName(spellId)
		if name then
			byName[name] = spellId
		end
	end
	element.filters = filters
	element.entryFilter = entryFilter
	element.byName = byName

	self.AuraWatch = element
	return element
end
