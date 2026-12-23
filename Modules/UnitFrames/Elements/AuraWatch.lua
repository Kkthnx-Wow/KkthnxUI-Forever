--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/UnitFrames/Elements/AuraWatch.lua
	Purpose:
		Corner Aura Watch for party and raid frames, an oUF element: small dots or
		icons light up while an aura of the player's list is present.

		In combat addons cannot read auras, so the game draws the buff dots: each gets
		a slot in an aura container that lights up for the spell IDs it is given. The
		game takes no IDs for debuffs on friendly units, so those (Weakened Soul) are
		read here and can go out during a fight, as does everything on a client
		without slots.

		Each entry is found under one filter: buffs by default, debuffs with debuff =
		true, only the player's own with mine = true. Only those are walked, and the
		game's PLAYER filter answers whose aura it is.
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

-- On the health bar, with a small inset so the dot clears the border.
local CORNERS = {
	TOPLEFT = { "TOPLEFT", 2, -2 },
	TOPRIGHT = { "TOPRIGHT", -2, -2 },
	BOTTOMLEFT = { "BOTTOMLEFT", 2, 2 },
	BOTTOMRIGHT = { "BOTTOMRIGHT", -2, 2 },
	CENTER = { "CENTER", 0, 0 },
}

-- Corner widgets

-- Holds a dot and a hidden icon with its swipe, so one widget can draw either
-- style.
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

-- Config mode lights each corner with this.
Module.GetWatchCorner = GetCorner

local NONE = {}
local OWN_UNITS = { "player", "pet", "vehicle" }

-- Aura fields can be secret values, so the swipe and the count are only drawn
-- when they read as plain numbers.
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

-- oUF element

-- Worked out once per entry when the element is configured.
local function FilterFor(entry)
	local base = entry.debuff and "HARMFUL" or "HELPFUL"
	return entry.mine and (base .. "|PLAYER") or base
end

-- The watch key an aura matches, or nil. The second return is true when the
-- aura could not be read well enough to tell.
local function WatchKey(element, data)
	-- By name first: every rank has its own ID (Renew is 139, 6074, 6075 and on)
	-- and the list names one. The ID is the fallback for a secret name.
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
	-- An aura can show up under a wider filter than its entry asked for, a shared
	-- buff walk finding someone else's copy of a "mine" entry.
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
-- nothing it updates or removes is on show. That is most of them in a raid.
-- Anything unreadable, now or in the last pass, means a full pass.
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

	for _, button in pairs(element.corners) do
		button:Hide()
	end

	for _, filter in ipairs(element.filters) do
		local misses = 0
		for i = 1, 40 do
			local data, failed = K.GetAuraData(unit, i, filter)
			-- A read that threw is one unreadable aura, not the end of the list. If the
			-- first throws, or several in a row do, the client refuses this unit's auras
			-- as a whole, and trying all forty on every UNIT_AURA would pile up errors.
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

-- With every dot drawn by the game there is nothing to read.
local function WatchEvent(self)
	self:UnregisterEvent("UNIT_AURA", Path)
	if next(self.AuraWatch.filters) then
		self:RegisterEvent("UNIT_AURA", Path)
	end
end

local function Enable(self)
	local element = self.AuraWatch
	if element then
		element.__owner = self
		element.ForceUpdate = ForceUpdate
		-- Nothing read yet, so the first event always gets a full pass.
		element.unread = true
		WatchEvent(self)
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

-- Builder

-- Hangs from the health bar and not from the button, which cannot be placed
-- during a fight.
local function StyleDot(dot, host)
	local entry = dot.entry
	local anchor = CORNERS[entry.corner] or CORNERS.TOPLEFT
	dot.skin:ClearAllPoints()
	dot.skin:SetPoint(anchor[1], host, anchor[1], anchor[2], anchor[3])
	dot.texture:SetVertexColor(entry.color[1], entry.color[2], entry.color[3])
end

local function BuildDot(button, dot, host, size)
	local skin = CreateFrame("Frame", nil, button)
	skin:SetSize(size, size)
	skin:SetFrameLevel(host:GetFrameLevel() + 5)

	local texture = skin:CreateTexture(nil, "OVERLAY")
	texture:SetAllPoints()
	texture:SetTexture(C.Media.Textures.White8x8)

	local count = skin:CreateFontString(nil, "OVERLAY")
	K.SetFont(count, 10, K.FontOutlineStyle())
	count:SetPoint("BOTTOMRIGHT", skin, "BOTTOMRIGHT", 2, -1)

	dot.skin, dot.texture = skin, texture
	StyleDot(dot, host)
	K.SafeCall(button.SetApplicationCount, button, count, {})
end

-- The ranks of an entry, as the game's filter takes them and as text.
local function RankSet(entry)
	local ranks = entry.ids or K.SpellRanks(entry.id, Module.RefreshAuraWatch)
	local set = {}
	for _, id in ipairs(ranks) do
		set[id] = true
	end
	return set, table.concat(ranks, ",")
end

-- Hands the plain buff dots of a frame to the game. Returns the entries it
-- took, none when this client cannot draw them. A slot cannot be taken off
-- again, so one no longer needed is switched off and used for the next entry.
local function FillSlots(self, element, list)
	local container = self.KKUI_AuraWatch
	local taken = {}
	if not container then
		return taken
	end
	local host = self.Health or self
	local dots = element.dots
	local used = 0
	for _, entry in ipairs(list) do
		if not entry.debuff and entry.style ~= "icon" then
			local index = used + 1
			local key = "watch" .. index
			local filter = FilterFor(entry)
			local set, ranks = RankSet(entry)
			local candidates, sent = { includeSpellIDs = set }, filter .. ranks
			local dot = dots[index]
			if dot then
				dot.entry = entry
				StyleDot(dot, host)
				-- A new filter makes the game read every aura again, and a color does not
				-- need one.
				if dot.sent ~= sent then
					K.SetAuraSlot(container, key, filter, candidates)
				end
			else
				dot = { entry = entry }
				local added = K.AddAuraSlot(container, {
					key = key,
					filter = filter,
					candidateFilters = candidates,
					look = { size = element.size, point = { "TOPLEFT", host, "TOPLEFT", 2, -2 } },
					build = function(button)
						BuildDot(button, dot, host, element.size)
					end,
				})
				-- What the client refuses is read by us, like the rest.
				if not (added and dot.skin) then
					break
				end
				dots[index] = dot
			end
			dot.sent = sent
			used = index
			taken[entry.id] = true
		end
	end
	for index = used + 1, #dots do
		if dots[index].sent then
			dots[index].sent = nil
			K.SetAuraSlot(container, "watch" .. index)
		end
	end
	return taken
end

-- Run when the element is built and after the list changed.
local function Configure(self)
	local element = self.AuraWatch
	local list = K.GetAuraWatch()
	local taken = FillSlots(self, element, list)
	-- What is left for us to read.
	local filters, entryFilter, byName, seen = {}, {}, {}, {}
	element.watch = {}
	for _, entry in ipairs(list) do
		if not taken[entry.id] then
			local filter = FilterFor(entry)
			element.watch[entry.id] = entry
			entryFilter[entry.id] = filter
			if not seen[filter] then
				seen[filter] = true
				filters[#filters + 1] = filter
			end
			-- Every rank shares this name.
			local name = GetSpellName and GetSpellName(entry.id)
			if name then
				byName[name] = entry.id
			end
		end
	end
	element.filters = filters
	element.entryFilter = entryFilter
	element.byName = byName
end

local watched = {} -- every group frame with the watch

-- The list was changed in the options, or the ranks of a spell came in.
function Module.RefreshAuraWatch()
	if #watched == 0 or K.PutOffAuraWork("AuraWatch", Module.RefreshAuraWatch) then
		return
	end
	for _, frame in ipairs(watched) do
		local element = frame.AuraWatch
		Configure(frame)
		if frame:IsElementEnabled("AuraWatch") then
			WatchEvent(frame)
			element:ForceUpdate()
		end
		if element.isPreview then
			Module.PreviewWatch(frame, true)
		end
	end
end

-- size is the edge of a dot or icon in pixels.
function Build.AuraWatch(self, size)
	if not C.Unitframe.AuraWatch then
		return
	end
	local element = CreateFrame("Frame", nil, self)
	element:SetAllPoints(self.Health or self)
	element.size = size or 8
	element.corners = {}
	element.dots = {}
	self.AuraWatch = element

	-- Made with nothing in it as well, so a list filled later has its place.
	local container = K.CreateAuraSlots(self, {})
	if container then
		self.KKUI_AuraWatch = container
		K.TrackAuraContainer(self, container)
	end
	Configure(self)
	watched[#watched + 1] = self
	return element
end
