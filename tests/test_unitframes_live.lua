-- Unit frame options that apply without a reload (UnitFrames/Live.lua). The whole
-- addon logs in three times: once with the defaults and the new settings changed
-- live, once with the new settings there from the start, and once more the other
-- way round. Sizes, anchors, texts and aura rows have to come out the same either
-- way. After that: combat, secret auras, settings that still wait for a reload,
-- saved mover spots, and the test frames.

local G = getfenv(0)
local WoWAPI = G.require("wowapi")
local Sandbox = G.require("sandbox")

-- Log in with the given settings. Group headers make their buttons the way the
-- client's do, and aura containers keep what they are asked for.
local function Login(settings, class, movers)
	local sb = Sandbox.new(sandbox.loadList)
	local env = sb.env
	WoWAPI.install(sb, { class = class or "WARRIOR" })
	-- The PvP countdown and the raid roster, read through sb so a test can change them.
	sb.pvp, sb.tickers = { left = 0 }, 0
	env.IsPVPTimerRunning = function()
		return sb.pvp.running or false
	end
	env.GetPVPTimer = function()
		return sb.pvp.left
	end
	env.UnitIsPVPFreeForAll = function()
		return sb.pvp.ffa or false
	end
	env.C_Timer.NewTicker = function(seconds, fn)
		local ticker = { seconds = seconds, fn = fn }
		sb.tickers = sb.tickers + 1
		sb.lastTicker = ticker
		ticker.Cancel = function()
			sb.tickers = sb.tickers - 1
		end
		return ticker
	end
	env.GetReadyCheckStatus = function(unit)
		if unit == "player" then
			sb.readyUnit = unit
			return sb.ready
		end
	end
	env.IsInRaid = function()
		return sb.raidIndex ~= nil
	end
	env.UnitInRaid = function()
		return sb.raidIndex
	end
	env.GetRaidRosterInfo = function()
		return "Me", 0, 6
	end
	env.GROUP_NUMBER = "Group %d"
	sb.levels, sb.classification = { player = 42, target = 42 }, {}
	env.UnitLevel = function(unit)
		return sb.levels[unit] or 60
	end
	env.UnitEffectiveLevel = env.UnitLevel
	env.GetMaxPlayerLevel = function()
		return 60
	end
	env.UnitIsCorpse = function()
		return sb.corpse or false
	end
	env.UnitIsBattlePetCompanion = function()
		return false
	end
	env.UnitClassification = function(unit)
		return sb.classification[unit] or "normal"
	end
	local containers = {}
	local create = env.CreateFrame
	env.CreateFrame = function(kind, name, parent, template)
		local frame = create(kind, name, parent, template)
		if kind == "AuraContainer" then
			containers[#containers + 1] = frame
			frame.groups = {}
			frame.AddAuraGroup = function(self, key, filter, opts)
				local group = { filter = filter, max = opts.maxFrameCount, layout = opts.layout, init = opts.initializeFrame, buttons = {} }
				self.groups[key] = group
				for i = 1, 2 do
					local button = create("Button", nil, self)
					group.init(button)
					group.buttons[i] = button
				end
			end
			frame.SetAuraGroupLayout = function(self, key, layout)
				self.groups[key].layout = layout
			end
			frame.SetAuraGroupMaxFrameCount = function(self, key, max)
				self.groups[key].max = max
			end
			frame.SetAuraGroupFilterString = function(self, key, filter)
				self.groups[key].filter = filter
			end
			frame.SetFlowLayoutMaximumLineSize = function(self, size)
				self.line = size
			end
		elseif type(template) == "string" and template:find("HeaderTemplate") then
			frame.layouts = 0
			local set = frame.SetAttribute
			rawset(frame, "SetAttribute", function(self, key, value)
				set(self, key, value)
				if key == "_ignore" or self:GetAttribute("_ignore") then
					return
				end
				self.layouts = self.layouts + 1
				if key == "startingIndex" and value < 1 then
					for i = 1, 1 - value do
						if not self:GetAttribute("child" .. i) then
							local childName = self:GetName() .. "UnitButton" .. i
							local child = env.CreateFrame("Button", childName, self)
							env[childName] = child
							local code = self:GetAttribute("oUF-initialConfigFunction")
							child:SetSize(tonumber(code:match("SetWidth%((%d+)%)")), tonumber(code:match("SetHeight%((%d+)%)")))
							self.styleFunction(self, childName)
							set(self, "child" .. i, child)
						end
					end
				end
			end)
		end
		return frame
	end
	sb.secret = false
	env.C_Secrets = env.C_Secrets or {}
	env.C_Secrets.ShouldAurasBeSecret = function()
		return sb.secret
	end

	for _, path in ipairs(sb.loadList) do
		sb:load(path)
	end
	local K, C = sb.ns[1], sb.ns[2]
	sb.K = K
	sb.Fire = function(event, ...)
		sb:fire(event, ...)
		sb:runTimers()
	end
	sb.Fire("ADDON_LOADED", "KkthnxUI", false)
	C.Unitframe.Enable = true
	C.Unitframe.Party.ShowPets, C.Unitframe.Party.ShowTargets = true, true
	C.Unitframe.Raid.BigRaid, C.Unitframe.Raid.BigRaidHeight = true, 24
	C.Unitframe.Raid.ShowGroupNumber = true
	C.Unitframe.Raid.ShowTanks, C.Unitframe.Raid.ShowPets = true, true
	C.Unitframe.Raid.BigDefensive, C.Unitframe.Party.BigDefensive = true, true
	C.Unitframe.Focus.Buffs, C.Unitframe.Focus.PvPIcon = true, true
	for path, value in pairs(settings or {}) do
		K:SetConfig({ env.strsplit(".", path) }, value)
	end
	if movers then
		env.KkthnxUIDB.movers = { [K:GetActiveProfileName()] = movers }
	end
	WoWAPI.setLoggedIn(sb)
	sb.Fire("PLAYER_LOGIN")
	sb.Fire("PLAYER_ENTERING_WORLD", true, false)
	check(#sb.errors == 0, "logs in clean: " .. tostring(sb.errors[1]))
	sb.M, sb.C, sb.containers = sb:module("UnitFrames"), C, containers
	return sb
end

local function Change(sb, settings)
	for path, value in pairs(settings) do
		sb.K:SetConfig({ sb.env.strsplit(".", path) }, value)
	end
	local before = #sb.errors
	sb.M:ApplySettings()
	sb:runTimers()
	check(#sb.errors == before, "applies clean: " .. tostring(sb.errors[#sb.errors]))
end

-- ---------------------------------------------------------------------------
-- What the frames look like, as a flat list of facts
-- ---------------------------------------------------------------------------

local PARTS = { "Health", "Power", "PortraitHolder", "Name", "LevelText", "Castbar", "KKUI_Buffs", "KKUI_Debuffs", "KKUI_BigDefensive" }
local CAST_PARTS = { "IconHolder", "Text", "Time", "Spark", "SafeZone", "Pushback", "Shield", "Holder" }

local function Describe(sb)
	local M, env = sb.M, sb.env
	local names, order = { [env.UIParent] = "UIParent" }, {}
	local function Add(name, object)
		if type(object) == "table" and not names[object] then
			names[object] = name
			order[#order + 1] = object
		end
	end
	local function AddFrame(name, frame)
		Add(name, frame)
		for _, part in ipairs(PARTS) do
			Add(name .. "." .. part, rawget(frame, part))
		end
		local health, power = rawget(frame, "Health"), rawget(frame, "Power")
		Add(name .. ".HealthText", rawget(health, "__kkuiText"))
		if power then
			Add(name .. ".PowerText", rawget(power, "__kkuiText"))
		end
		local cast = rawget(frame, "Castbar")
		if cast then
			for _, part in ipairs(CAST_PARTS) do
				Add(name .. ".Castbar." .. part, rawget(cast, part))
			end
		end
		local points = rawget(frame, "ClassPower")
		if points then
			Add(name .. ".ClassPower", points[1]:GetParent())
			for i = 1, 5 do
				Add(name .. ".ClassPower" .. i, points[i])
			end
		end
		local totems = rawget(frame, "Totems")
		if totems then
			Add(name .. ".Totems", totems.holder)
			for i, segment in ipairs(totems.holder.segments) do
				Add(name .. ".Totem" .. i, segment)
				Add(name .. ".TotemSpark" .. i, segment.Spark)
			end
		end
	end
	local function AddHeader(name, header)
		Add(name, header)
		local i = 1
		local child = header:GetAttribute("child1")
		while child do
			AddFrame(name .. i, child)
			i = i + 1
			child = header:GetAttribute("child" .. i)
		end
	end

	for key, frame in pairs(M.frames) do
		AddFrame(key, frame)
	end
	for _, key in ipairs({ "Boss", "Arena" }) do
		Add(key .. "Holder", M[key].holder)
		for i, frame in ipairs(M[key]) do
			AddFrame(key .. i, frame)
		end
	end
	for _, key in ipairs({ "Party", "PartyPets", "PartyTargets", "RaidTanks", "RaidTankTargets", "RaidPets" }) do
		if M[key] then
			AddHeader(key, M[key])
		end
	end
	for _, key in ipairs({ "Raid", "BigRaid" }) do
		Add(key .. "Box", M[key == "Raid" and "raidFrame" or "bigRaidFrame"])
		for g, header in ipairs(M[key .. "Headers"] or {}) do
			AddHeader(key .. g .. "_", header)
		end
	end
	for _, key in ipairs({ "PlayerFrame", "TargetFrame", "TargetOfTargetFrame", "PetFrame", "FocusFrame", "FocusTargetFrame", "BossFrames", "ArenaFrames", "PartyFrames", "PartyPetFrames", "PartyTargetFrames", "RaidFrames", "RaidTankFrames", "RaidTankTargetFrames", "RaidPetFrames", "PlayerCastbar", "TargetCastbar", "FocusCastbar", "SwingMainHand" }) do
		Add("Mover" .. key, env["KKUI_Mover_" .. key])
	end

	local facts = {}
	for _, object in ipairs(order) do
		local name = names[object]
		-- Two opposite anchors decide the size of these, so a number is no fact.
		facts[name .. " size"] = tostring(rawget(object, "__w")) .. "x" .. tostring(rawget(object, "__h"))
		facts[name .. " shown"] = tostring(object:IsShown())
		-- A point set twice moves, as in the game.
		local points = {}
		for _, p in ipairs(rawget(object, "__points") or {}) do
			local relative = p[2]
			if type(relative) == "table" then
				points[p[1]] = (names[relative] or "other") .. " " .. tostring(p[3]) .. " " .. tostring(p[4]) .. " " .. tostring(p[5])
			else
				points[p[1]] = tostring(relative) .. " " .. tostring(p[3])
			end
		end
		for point, text in pairs(points) do
			facts[name .. " " .. point] = text
		end
		if object.GetFont then
			local _, size = object:GetFont()
			facts[name .. " font"] = tostring(size) .. " scale " .. tostring(object:GetTextScale())
		end
		for _, key in ipairs({ "timeToHold", "__kkuiMode", "__kkuiPercentOnly", "smoothing" }) do
			local value = rawget(object, key)
			if value ~= nil then
				facts[name .. " " .. key] = tostring(value)
			end
		end
		for key, group in pairs(rawget(object, "groups") or {}) do
			local layout = group.layout
			facts[name .. " group " .. key] = table.concat({ group.filter, group.max, layout.elementWidth, layout.elementHeight, layout.elementSpacing, layout.lineSpacing, object.line }, " ")
			for i, button in ipairs(group.buttons) do
				facts[name .. " button " .. key .. i] = tostring(button:GetWidth()) .. "x" .. tostring(button:GetHeight())
			end
		end
	end
	return facts
end

-- Where two descriptions differ. A part that is hidden on one side and was never
-- made on the other counts as the same.
local function Same(got, want, label)
	local count = 0
	local function Note(key)
		count = count + 1
		if count <= 12 then
			G.print("    " .. key .. ": live " .. tostring(got[key]) .. ", login " .. tostring(want[key]))
		end
	end
	local function Hidden(facts, key)
		local object = key:match("^(%S+)")
		return facts[object .. " shown"] ~= "true"
	end
	for key, value in pairs(want) do
		if got[key] ~= value and not (Hidden(want, key) and Hidden(got, key)) then
			Note(key)
		end
	end
	for key in pairs(got) do
		if want[key] == nil and not Hidden(got, key) then
			Note(key)
		end
	end
	check(count == 0, label .. " (" .. count .. " differences)")
end

-- ---------------------------------------------------------------------------
-- Live and login agree
-- ---------------------------------------------------------------------------

local NEW = {
	["Unitframe.Player.Width"] = 260, ["Unitframe.Player.Height"] = 50, ["Unitframe.Player.PowerHeight"] = 8,
	["Unitframe.Target.Width"] = 240, ["Unitframe.Target.Height"] = 44, ["Unitframe.Target.PowerHeight"] = 22,
	["Unitframe.Focus.Width"] = 180, ["Unitframe.Focus.Height"] = 30,
	["Unitframe.Pet.Width"] = 130, ["Unitframe.Pet.Height"] = 26, ["Unitframe.TargetOfTarget.Width"] = 120,
	["Unitframe.Boss.Width"] = 200, ["Unitframe.Boss.Height"] = 36, ["Unitframe.Boss.Spacing"] = 14, ["Unitframe.Boss.PowerHeight"] = 12,
	["Unitframe.Arena.Width"] = 190, ["Unitframe.Arena.Height"] = 28, ["Unitframe.Arena.Spacing"] = 3,
	["Unitframe.Party.Width"] = 210, ["Unitframe.Party.Height"] = 40, ["Unitframe.Party.PowerHeight"] = 10,
	["Unitframe.Party.Spacing"] = 20, ["Unitframe.Party.HealthText"] = "Percent",
	["Unitframe.Raid.Width"] = 100, ["Unitframe.Raid.Height"] = 46, ["Unitframe.Raid.PowerHeight"] = 7, ["Unitframe.Raid.PowerGap"] = 3,
	["Unitframe.Raid.Spacing"] = 9, ["Unitframe.Raid.BigRaidHeight"] = 20, ["Unitframe.Raid.HealthText"] = "Deficit",
	["Unitframe.Raid.DebuffSize"] = 22, ["Unitframe.Raid.DebuffCount"] = 2,
	["Unitframe.Auras.BuffSize"] = 22, ["Unitframe.Auras.DebuffSize"] = 34, ["Unitframe.Auras.PerRow"] = 5, ["Unitframe.Auras.Spacing"] = 3,
	["Unitframe.Auras.NumBuffs"] = 9, ["Unitframe.Auras.NumDebuffs"] = 11, ["Unitframe.Auras.OnlyPlayerDebuffs"] = true,
	["Unitframe.Castbar.ShowIcon"] = false, ["Unitframe.Castbar.ShowTimer"] = false, ["Unitframe.Castbar.ShowSpark"] = false,
	["Unitframe.Castbar.ShowLatency"] = false, ["Unitframe.Castbar.ShowTicks"] = false, ["Unitframe.Castbar.ShowPushback"] = false,
	["Unitframe.Castbar.TimeToHold"] = 1.5, ["Unitframe.Castbar.PlayerWidth"] = 300, ["Unitframe.Castbar.PlayerHeight"] = 30,
	["Unitframe.Castbar.TargetWidth"] = 260, ["Unitframe.Castbar.TargetHeight"] = 18,
	["Unitframe.Castbar.FocusWidth"] = 200, ["Unitframe.Castbar.FocusHeight"] = 26,
	["Unitframe.ClassPower.Height"] = 20, ["Unitframe.ClassPower.Spacing"] = 2,
	["Unitframe.HealthFormat"] = "None", ["Unitframe.PowerFormat"] = "Percent",
	["Unitframe.Smooth"] = false,
}

local function ValueAt(config, path)
	for key in path:gmatch("[^.]+") do
		config = config[key]
	end
	return config
end

for _, class in ipairs({ "ROGUE", "SHAMAN" }) do
	local plain, fresh = Login(nil, class), Login(NEW, class)
	local old, changed = {}, 0
	for path, value in pairs(NEW) do
		old[path] = ValueAt(plain.C, path)
		check(old[path] ~= nil, path .. " is a setting")
		changed = changed + (old[path] ~= value and 1 or 0)
	end
	check(changed > 45, "the new settings really are new ones (" .. changed .. ")")
	local before, want = Describe(plain), Describe(fresh)
	local facts = 0
	for _ in pairs(want) do
		facts = facts + 1
	end
	check(facts > 1500, "there is enough to compare (" .. facts .. ")")

	Change(plain, NEW)
	Same(Describe(plain), want, class .. ": changed live looks like a login with the new settings")
	Change(fresh, old)
	Same(Describe(fresh), before, class .. ": and the other way, parts switched on live included")
	Change(plain, old)
	Same(Describe(plain), before, class .. ": and back again")
end

-- ---------------------------------------------------------------------------
-- Combat, secret auras, waiting settings
-- ---------------------------------------------------------------------------

local function Is(got, want, label)
	check(got == want, label .. " (wanted " .. tostring(want) .. ", got " .. tostring(got) .. ")")
end

local saved = { point = "BOTTOMLEFT", x = 111, y = 222 }
local sb = Login({ ["Unitframe.Boss.PowerHeight"] = 0 }, "ROGUE", { PlayerCastbar = saved, RaidFrames = { point = "TOP", x = 5, y = -6 } })
local K, C, M = sb.K, sb.C, sb.M
local player, target = M.frames.Player, M.frames.Target

sb.inCombat = true
Change(sb, { ["Unitframe.Player.Width"] = 300, ["Unitframe.Raid.Width"] = 120 })
check(player:GetWidth() ~= 300, "nothing is resized in combat")
sb.inCombat = false
sb.Fire("PLAYER_REGEN_ENABLED")
Is(player:GetWidth(), 300, "the width lands when combat ends")
Is(M.RaidHeaders[1]:GetAttribute("child1"):GetWidth(), 120, "and so does the raid's")

-- While auras are secret the client refuses addon code on the buttons.
local group = M.frames.Target.KKUI_Debuffs.groups.debuffs
local size = group.layout.elementWidth
sb.secret = true
Change(sb, { ["Unitframe.Auras.DebuffSize"] = 17, ["Unitframe.Auras.NumDebuffs"] = 6 })
Is(group.buttons[1]:GetWidth(), size, "icons keep their size while auras are secret")
Is(group.layout.elementWidth, size, "and their cells stay the same size as them")
Is(group.max, 6, "the count still changes")
sb.secret = false
sb.Fire("PLAYER_ENTERING_WORLD", false, false)
Is(group.buttons[1]:GetWidth(), 17, "the size lands after the next loading screen")
Is(group.layout.elementWidth, 17, "cells included")

-- The header lays out once for a whole change, not once per attribute.
local header = M.RaidHeaders[1]
header.layouts = 0
Change(sb, { ["Unitframe.Raid.Spacing"] = 4 })
Is(header.layouts, 1, "a raid group lays out once per change")
Is(header:GetAttribute("_ignore"), nil, "and listens again afterwards")

-- Movers: a saved spot is the player's, a default one follows its setting.
local env = sb.env
local store = env.KkthnxUIDB.movers[K:GetActiveProfileName()]
local before = { env.KKUI_Mover_TargetCastbar:GetPoint(1) }
Change(sb, { ["Unitframe.Target.PowerHeight"] = 25, ["Unitframe.Castbar.PlayerHeight"] = 40 })
local after = { env.KKUI_Mover_TargetCastbar:GetPoint(1) }
Is(after[5], 320 + 25 + 6, "the target castbar stays level with the target's health bar")
check(before[5] ~= after[5], "which is a new place")
Is(store.PlayerCastbar, saved, "the moved player castbar keeps its saved spot")
local point, _, _, x, y = env.KKUI_Mover_PlayerCastbar:GetPoint(1)
check(point == "BOTTOMLEFT" and x == 111 and y == 222, "and stands where it was put")

-- A setting that needs a reload does not leak into the live pass.
local height = player:GetHeight()
C.Unitframe.Player.ShowPower = false
C.Unitframe.Player.Portrait = false
Change(sb, { ["Unitframe.Player.Width"] = 280 })
Is(player:GetHeight(), height, "switching the power bar off makes no room before the reload")
Is(player.PortraitHolder:GetWidth(), height, "and the portrait stays square")

-- Power height zero means no bar, which only a reload can change.
local boss = M.Boss[1]
check(rawget(boss, "Power") == nil, "a boss frame without a power bar has none")
height = boss:GetHeight()
Change(sb, { ["Unitframe.Boss.PowerHeight"] = 14 })
Is(boss:GetHeight(), height, "no empty room for a bar that is not there")
check(M:NeedsReload("Boss", "PowerHeight"), "so that change asks for a reload")
Change(sb, { ["Unitframe.Boss.PowerHeight"] = 0 })
check(not M:NeedsReload("Boss", "PowerHeight"), "and going back takes it away")
local power = target.Power:GetHeight()
Change(sb, { ["Unitframe.Target.PowerHeight"] = 0 })
check(target.Power:GetHeight() > 0 and M:NeedsReload("Target", "PowerHeight"), "a bar taken to zero waits as well")
Change(sb, { ["Unitframe.Target.PowerHeight"] = power })

-- The big raid set exists only when it is the shorter one.
check(not M:NeedsReload("Raid", "Height"), "both raid sets are there")
Change(sb, { ["Unitframe.Raid.Height"] = 18 })
check(M:NeedsReload("Raid", "Height"), "below the big raid height the second set has no use")
local small, big = M.RaidHeaders[1]:GetAttribute("child1"), M.BigRaidHeaders[1]:GetAttribute("child1")
Is(big:GetHeight(), small:GetHeight(), "and is never taller than the normal one")

-- ---------------------------------------------------------------------------
-- The smaller options
-- ---------------------------------------------------------------------------

Change(sb, { ["Unitframe.RangeAlpha"] = 0.7 })
Is(target.Range.outsideAlpha, 0.7, "range fade opacity")
local threat = target.__events.UNIT_THREAT_LIST_UPDATE
local other = not C.Unitframe.ThreatHealthColor
Change(sb, { ["Unitframe.ThreatHealthColor"] = other })
Change(sb, { ["Unitframe.ThreatHealthColor"] = not other })
Is(target.__events.UNIT_THREAT_LIST_UPDATE, threat, "the threat event goes on and off again")

-- ---------------------------------------------------------------------------
-- The test frames
-- ---------------------------------------------------------------------------

M:ToggleTest("party")
sb:runTimers()
local member = M.Party:GetAttribute("child1")
local debuffs = target.KKUI_Debuffs
local first = debuffs.__kkuiFakes and debuffs.__kkuiFakes[1]
check(first, "the preview shows stand-in debuffs")
local name = member.Name:GetText()
Change(sb, { ["Unitframe.Auras.DebuffSize"] = 25, ["Unitframe.Auras.NumDebuffs"] = 3, ["Unitframe.Party.Height"] = 44, ["Unitframe.Party.HealthText"] = "Percent" })
Is(debuffs.__kkuiFakes[1], first, "they are used again")
Is(first:GetWidth(), 25, "at the new size")
local shown = 0
for _, fake in ipairs(debuffs.__kkuiFakes) do
	shown = shown + (fake:IsShown() and 1 or 0)
end
Is(shown, 3, "with the new count")
Is(member.Name:GetText(), name, "a made up member stays who they are")
local text = member.Health.__kkuiText:GetText()
check(text:find("%%") or text == env.DEAD or text == env.PLAYER_OFFLINE, "with the value in the new format: " .. tostring(text))
check(member.Castbar == nil or member.Castbar:IsShown(), "and the sample cast stays up")
-- Switched on while the samples are up, the power text is not left empty.
do
	local format, fill = C.Unitframe.PowerFormat, member.Power:GetValue()
	Change(sb, { ["Unitframe.PowerFormat"] = "None" })
	check(member.Power.PostUpdate == nil, "a sample has no power text with the format off")
	local filled = member.Power.__kkuiText
	filled:SetText("")
	Change(sb, { ["Unitframe.PowerFormat"] = "Percent" })
	check((filled:GetText() or "") ~= "", "and gets it back filled in")
	Is(member.Power:GetValue(), fill, "over the same made up bar")
	Change(sb, { ["Unitframe.PowerFormat"] = format })
end
M:ToggleTest()
sb:runTimers()
check(not first:IsShown(), "and all of it goes away")

-- ---------------------------------------------------------------------------
-- Found in review
-- ---------------------------------------------------------------------------

-- Missing Health is hidden at full health by its alpha. An unrelated change must
-- not bring it back.
Change(sb, { ["Unitframe.Raid.HealthText"] = "Deficit" })
local missing = M.RaidHeaders[1]:GetAttribute("child1").Health.__kkuiText
missing:SetAlpha(0)
Change(sb, { ["Unitframe.Player.Width"] = 270 })
Is(missing:GetAlpha(), 0, "a hidden missing health value stays hidden")

-- Name Length while the test frames are up keeps the made up names.
M:ToggleTest("raid")
sb:runTimers()
local controls = {}
for _, entry in ipairs(K.GUI.Index()) do
	if entry.control.path then
		controls[table.concat(entry.control.path, ".")] = entry.control
	end
end
member = M.RaidHeaders[1]:GetAttribute("child1")
member.__kkuiSampleName, member.__kkuiSampleColor = "Bartholomew", nil
K:SetConfig({ "Unitframe", "Raid", "NameLength" }, 4)
controls["Unitframe.Raid.NameLength"].apply(4)
Is(member.Name:GetText(), K.FormatRaidName("Bartholomew"), "a made up name takes the new length")
M:ToggleTest()
sb:runTimers()
check(rawget(member, "__kkuiSampleName") == nil, "and is dropped with the preview")

-- The same for the bosses.
M:ToggleTest("boss")
sb:runTimers()
local boss1 = M.Boss[1]
check(rawget(boss1, "__kkuiSampleName") ~= nil, "a sample boss remembers its name")
boss1.__kkuiSampleName = "High Astromancer Solarian"
boss1.Name:SetText("Player")
M.RefreshPreviewNames()
check(boss1.Name:GetText():find(K.FormatName("High Astromancer Solarian"), 1, true), "a name option gives it back")
M:ToggleTest()
sb:runTimers()

-- The castbar in the middle of a cast.
local cast = player.Castbar
Change(sb, { ["Unitframe.Castbar.ShowSpark"] = false })
cast.__failed = true
Change(sb, { ["Unitframe.Castbar.ShowSpark"] = true })
check(not cast.Spark:IsShown(), "a failed cast held in red gets no spark")
cast.__failed = nil
cast.SafeZone:SetWidth(20)
local ticks, updates = M.ChannelTicks.Update, 0
M.ChannelTicks.Update = function()
	updates = updates + 1
end
cast:Show()
Change(sb, { ["Unitframe.Castbar.PlayerWidth"] = cast:GetWidth() * 2 })
Is(cast.SafeZone:GetWidth(), 40, "the latency zone grows with the bar")
Is(updates, 1, "and the tick lines are placed again")
M.ChannelTicks.Update = ticks
cast:Hide()

-- The smart level: a number only when it tells you something.
do
	local tags = sb.K.oUF.Tags.Methods
	local smart = tags["kkui:smartlevel"]
	local label = target.LevelText
	local function Shown()
		label:SetText(smart("target"))
		return label.Shade.Left:IsShown()
	end
	Is(smart("target"), "", "a unit of your level shows none")
	check(not Shown(), "and no empty strip")
	sb.classification.target = "elite"
	check(smart("target"):find("42+", 1, true), "an elite of your level does")
	sb.classification.target = nil
	sb.levels.target = 43
	check(smart("target"):find("43", 1, true) and Shown(), "another level shows")
	sb.corpse = true
	Is(smart("target"), "", "a corpse has none")
	sb.corpse = false
	sb.levels.target = -1
	check(smart("target"):find("??", 1, true), "a skull stays a skull")

	-- Your own frame.
	local own = tags["kkui:playerlevel"]
	Is(own("player"), 42, "your frame shows your level")
	C.Unitframe.Player.HideMaxLevel = true
	Is(own("player"), 42, "also with Hide Level at Max below the cap")
	sb.levels.target = 60
	sb.Fire("PLAYER_LEVEL_UP", 60)
	Is(own("player"), "", "at the cap it goes, before UnitLevel knows the new level")
	Is(smart("target"), "", "and the others compare with the new level")
	C.Unitframe.Player.HideMaxLevel = false
	Is(own("player"), 60, "without the option it stays")
end

-- A caster who leaves the client's sight sends no stop.
do
	local G = getfenv(0)
	local tick = cast.LostCastWatch:GetScript("OnUpdate")
	local casting = true
	for index = 1, 60 do
		local name = G.debug.getupvalue(tick, index)
		if name == "UnitCastingInfo" then
			G.debug.setupvalue(tick, index, function()
				return casting and "Fireball" or nil
			end)
		elseif name == "UnitChannelInfo" then
			G.debug.setupvalue(tick, index, function() end)
		end
	end
	local held = cast.timeToHold
	cast.timeToHold = 0.4
	cast:Show()
	for _ = 1, 10 do
		tick(cast.LostCastWatch, 0.5)
	end
	check(cast:IsShown(), "a bar stays while its unit casts")
	casting = false
	tick(cast.LostCastWatch, 0.5)
	check(cast:IsShown(), "and through the hold after a stop")
	tick(cast.LostCastWatch, 0.5)
	check(not cast:IsShown(), "but not when the cast is long gone")
	cast.timeToHold = held
end

-- Health Height and Big Raid Health Height decide together whether one waits.
local pair = Login({ ["Unitframe.Raid.Height"] = 30 }, "ROGUE")
local GUI, byPath = pair.K.GUI, {}
for _, entry in ipairs(GUI.Index()) do
	if entry.control.path then
		byPath[table.concat(entry.control.path, ".")] = entry.control
	end
end
local heightRow = byPath["Unitframe.Raid.Height"]
GUI.ApplyChange(heightRow, 18)
Is(GUI.pendingCount, 1, "a height below the big raid height waits for a reload")
GUI.ApplyChange(byPath["Unitframe.Raid.BigRaidHeight"], 14)
check(GUI.pendingCount == 0 and not GUI.pendingReload[heightRow], "lowering the other one as well clears the mark")

-- Switched off, there is nothing to apply.
local off = Login({}, "ROGUE")
off.M.built = nil
off.M:ApplySettings()
check(not off.K.IsCoalescePending("UnitFrames.Settings"), "with unit frames off nothing runs")
for _, each in ipairs({ sb, off }) do
	check(#each.errors == 0, "no errors: " .. tostring(each.errors[1]))
end

-- ---------------------------------------------------------------------------
-- Main tanks, raid pets, group icons, the PvP timer
-- ---------------------------------------------------------------------------
do
	local raid = Login(nil, "ROGUE")
	local U = raid.M
	local function Children(header)
		local n = 0
		while header:GetAttribute("child" .. (n + 1)) do
			n = n + 1
		end
		return n
	end

	local tanks, targets, pets = U.RaidTanks, U.RaidTankTargets, U.RaidPets
	Is(tanks:GetAttribute("roleFilter"), "MAINTANK,MAINASSIST", "the tank list asks for the two raid roles")
	Is(targets:GetAttribute("roleFilter"), tanks:GetAttribute("roleFilter"), "and the targets follow the same list")
	check(targets:GetAttribute("oUF-initialConfigFunction"):find("unitsuffix", 1, true), "each target bar shows its tank's target")
	local tank, bar = tanks:GetAttribute("child1"), targets:GetAttribute("child1")
	Is(tank:GetHeight() - tanks:GetAttribute("yOffset"), bar:GetHeight() - targets:GetAttribute("yOffset"), "a target bar stays level with its tank")
	Is(Children(tanks), 8, "every tank button is made before a fight")
	Is(Children(pets), 40, "and every pet button")

	U:ToggleTest("raid")
	raid:runTimers()
	check(tanks:GetAttribute("child1").__kkuiForced and pets:GetAttribute("child1").__kkuiForced, "the raid preview shows tanks and pets")
	U:ToggleTest()
	raid:runTimers()
	check(not tanks:GetAttribute("child1").__kkuiForced and not pets:GetAttribute("child1").__kkuiForced, "and puts them back")

	Is(U.RaidHeaders[1]:GetAttribute("child1").KKUI_BigDefensive.groups.bigdefensive.filter, "HELPFUL|BIG_DEFENSIVE", "the defensive icon uses the game's own filter")

	local me, focus = U.frames.Player, U.frames.Focus
	check(me.LeaderIndicator and U.frames.Target.LeaderIndicator and focus.LeaderIndicator, "player, target and focus have a leader icon")
	local ready = me.ReadyCheckIndicator
	check(me:IsElementEnabled("ReadyCheckIndicator"), "oUF drives the ready check on your own frame")
	check(not rawget(focus, "ReadyCheckIndicator"), "and only there")
	raid.ready = "waiting"
	raid.Fire("READY_CHECK", "Bob", 30)
	check(ready:IsShown(), "a ready check shows on your frame")
	Is(raid.readyUnit, "player", "and asks about you")
	raid.ready = nil
	raid.Fire("READY_CHECK_CONFIRM", "player", true)
	check(not ready:IsShown(), "and goes when there is none")
	check(focus.PvPIndicator and focus.KKUI_Debuffs.groups.buffs, "focus can show the badge, and buffs above the frame")
	check(me.DispelHighlight and U.frames.Pet.DispelHighlight, "player and pet light up for a dispel")

	-- The timer runs only while the game counts down.
	local badge, idle = me.PvPIndicator, raid.tickers
	check(not badge.Timer:IsShown(), "no countdown, no text")
	raid.pvp.running, raid.pvp.left = true, 245900
	raid.Fire("PVP_TIMER_UPDATE", "player")
	check(badge.Timer:IsShown(), "the countdown shows under the badge")
	Is(badge.Timer:GetText(), "4:05", "in minutes and seconds")
	Is(raid.tickers, idle + 1, "one ticker runs")
	raid.pvp.left = 59000
	raid.lastTicker.fn()
	Is(badge.Timer:GetText(), "0:59", "and counts on")
	raid.Fire("PVP_TIMER_UPDATE", "player")
	Is(raid.tickers, idle + 1, "never a second one")
	raid.pvp.ffa = true
	raid.lastTicker.fn()
	check(not badge.Timer:IsShown() and raid.tickers == idle, "free for all has no countdown")
	raid.pvp.ffa = false
	raid.Fire("PVP_TIMER_UPDATE", "player")
	raid.pvp.running = false
	raid.Fire("PVP_TIMER_UPDATE", "player")
	check(not badge.Timer:IsShown() and raid.tickers == idle, "and the ticker ends with the flag")

	-- Your own group's number, in a raid only.
	local number = raid.K.oUF.Tags.Methods["kkui:raidgroup"]
	Is(number("player"), "", "no group number outside a raid")
	raid.raidIndex = 12
	Is(number("player"), "Group 6", "the number comes from the raid roster")
end
