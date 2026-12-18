-- The raid frame layouts (UnitFrames/Core.lua SpawnRaid) and the test preview
-- (UnitFrames/Test.lua). Groups run as columns of five (pillars) or as rows of
-- five, in any of eight growth directions, and must never overlap or leave the
-- box the mover drags. Big raids can switch to a second, shorter set by a macro
-- condition. The preview shows the party or the raid, never both on top of each
-- other (they did, seen in game with /kk test on 1.1.15).

sandbox:loadCore()
sandbox:setupConfig()
local env = sandbox.env
local K, C = env.KkthnxUI[1], env.KkthnxUI[2]

-- A stand-in oUF whose headers keep the attributes they were spawned with.
local spawned = {}
K.oUF = {
	SetActiveStyle = function() end,
	SpawnHeader = function(_, name, _, ...)
		local header = sandbox.newFrame(sandbox, "Frame", name, env.UIParent)
		local attributes = {}
		for i = 1, select("#", ...), 2 do
			local key, value = select(i, ...)
			attributes[key] = value
		end
		rawset(header, "SetAttribute", function(_, k, v)
			attributes[k] = v
		end)
		rawset(header, "GetAttribute", function(_, k)
			return attributes[k]
		end)
		spawned[name] = header
		return header
	end,
}

local drivers = {}
env.RegisterStateDriver = function(frame, _, value)
	drivers[frame] = value
end
env.IsInRaid = function()
	return false
end
env.GetNumGroupMembers = function()
	return 0
end

sandbox:load("Modules/UnitFrames/Core.lua")
sandbox:load("Modules/UnitFrames/Test.lua")
local Module = sandbox:module("UnitFrames")
Module.PrecreateButtons = function() end
K.CreateMover = function(frame, _, _, _, width, height, attach)
	local mover = sandbox.newFrame(sandbox, "Frame", nil, env.UIParent)
	mover:SetSize(width, height)
	frame:ClearAllPoints()
	frame:SetPoint(attach or "TOPLEFT", mover, attach or "TOPLEFT", 0, 0)
	frame.KKUI_Mover = mover
end

-- Every growth direction: the header's own point and column anchor.
local EXPECT = {
	DOWN_RIGHT = { "TOP", "LEFT", "TOPLEFT" },
	DOWN_LEFT = { "TOP", "RIGHT", "TOPRIGHT" },
	UP_RIGHT = { "BOTTOM", "LEFT", "BOTTOMLEFT" },
	UP_LEFT = { "BOTTOM", "RIGHT", "BOTTOMRIGHT" },
	RIGHT_DOWN = { "LEFT", "TOP", "TOPLEFT" },
	RIGHT_UP = { "LEFT", "BOTTOM", "BOTTOMLEFT" },
	LEFT_DOWN = { "RIGHT", "TOP", "TOPRIGHT" },
	LEFT_UP = { "RIGHT", "BOTTOM", "BOTTOMRIGHT" },
}
local orientOk = true
for key, e in pairs(EXPECT) do
	local o = Module.RaidOrient(key)
	if o.point ~= e[1] or o.column ~= e[2] or Module.RaidAnchorCorner(o) ~= e[3] then
		orientOk = false
		print("  orientation " .. key .. ": " .. tostring(o.point) .. " " .. tostring(o.column) .. " " .. Module.RaidAnchorCorner(o))
	end
end
check(orientOk, "each growth direction gives the header point, column anchor and corner it needs")
check(Module.RaidOrient("NONSENSE") == Module.RaidOrient("DOWN_RIGHT"), "an unknown direction falls back to down, then right")

-- The pillar grid is unchanged from before rows were added: group 6 of a five
-- wide grid opens the second line, under the group numbers' room.
local W, H, SP, ROOM = 80, 42, 6, 16
local gx, gy = Module.RaidGroupSlot(6, 5, W, H * 5 + SP * 4, SP, ROOM, false)
check(gx == 0 and gy == ROOM + (H * 5 + SP * 4) + SP + ROOM, "pillars keep their old place for the second line")

-- No two groups overlap and none leaves the holder, for every layout.
local function Rects(cols, rows, room)
	local bw, bh, hw, hh = Module.RaidGroupGrid(cols, W, H, SP, room, rows)
	local rects = {}
	for g = 1, 8 do
		local x, y = Module.RaidGroupSlot(g, cols, bw, bh, SP, room, rows)
		rects[g] = { x, y, x + bw, y + bh }
	end
	return rects, hw, hh
end
local gridOk = true
for _, rows in ipairs({ false, true }) do
	for _, room in ipairs({ 0, ROOM }) do
		for cols = 1, 8 do
			local rects, hw, hh = Rects(cols, rows, room)
			for a = 1, 8 do
				local r = rects[a]
				if r[1] < 0 or r[2] < 0 or r[3] > hw + 0.01 or r[4] > hh + 0.01 then
					gridOk = false
					print(("  group %d leaves the holder (rows=%s cols=%d room=%d)"):format(a, tostring(rows), cols, room))
				end
				for b = a + 1, 8 do
					local s = rects[b]
					if r[1] < s[3] and s[1] < r[3] and r[2] < s[4] and s[2] < r[4] then
						gridOk = false
						print(("  groups %d and %d overlap (rows=%s cols=%d)"):format(a, b, tostring(rows), cols))
					end
				end
			end
		end
	end
end
check(gridOk, "groups never overlap or leave the holder, in pillars or rows, for 1 to 8 per line")

local _, _, rowsW, rowsH = Module.RaidGroupGrid(8, W, H, SP, ROOM, true)
check(rowsW == ROOM + W * 5 + SP * 4 and rowsH == H * 8 + SP * 7, "eight stacked rows make one block five frames wide")

-- Spawn a layout fresh with the given raid settings.
local function Spawn(settings)
	for k in pairs(spawned) do
		spawned[k] = nil
	end
	for k in pairs(drivers) do
		drivers[k] = nil
	end
	Module.RaidHeaders, Module.BigRaidHeaders, Module.raidGroupLabels = nil, nil, nil
	local cfg = C.Unitframe.Raid
	local saved = {}
	for k, v in pairs(settings) do
		saved[k] = cfg[k]
		cfg[k] = v
	end
	Module:SpawnRaid()
	for k in pairs(settings) do
		cfg[k] = saved[k]
	end
end

-- Rows by group: each group header steps sideways, not down.
Spawn({ Orientation = "RIGHT_DOWN" })
local g1 = spawned.KKUI_RaidGroup1
check(g1 and g1:GetAttribute("point") == "LEFT" and g1:GetAttribute("xOffset") == SP and g1:GetAttribute("yOffset") == 0, "a row layout steps each frame to the right")
check(g1 and g1:GetWidth() == W * 5 + SP * 4, "a row group is five frames wide")
check(drivers[g1] == "[@raid1,exists] show; hide", "with one raid set the groups show in any raid")

-- Raid-wide rows going left: one header, frames step left.
Spawn({ Orientation = "LEFT_UP", RaidWide = true, GroupsPerRow = 4 })
local wide = spawned.KKUI_Raid
check(wide and wide:GetAttribute("xOffset") == -SP and wide:GetAttribute("columnAnchorPoint") == "BOTTOM", "raid-wide rows going left step left and open new rows upward")
check(wide and wide:GetAttribute("maxColumns") == 4 and wide:GetAttribute("unitsPerColumn") == 10, "four rows of ten hold the raid")

-- Big raids: a second, shorter set, and the two hand over at 21 players.
Spawn({ BigRaid = true, BigRaidHeight = 20 })
local small, big = spawned.KKUI_RaidGroup1, spawned.KKUI_RaidBigGroup1
check(small and big, "the big raid set is built beside the normal one")
check(drivers[small] == "[@raid21,exists] hide; [@raid1,exists] show; hide", "the normal set stands down from 21 players")
check(drivers[big] == "[@raid21,exists] show; hide", "the big set takes over from 21 players")
check(big and big:GetHeight() < small:GetHeight(), "the big set's groups are shorter")
local holder, bigHolder = env.KKUI_RaidHolder, env.KKUI_RaidBigHolder
local _, rel = bigHolder:GetPoint(1)
check(rel == holder.KKUI_Mover, "one mover places both sets")

-- The same height or a taller one turns the split off, nothing to switch to.
Spawn({ BigRaid = true, BigRaidHeight = C.Unitframe.Raid.Height })
check(spawned.KKUI_RaidBigGroup1 == nil, "a big raid height equal to the normal one builds no second set")
Spawn({ BigRaid = true, BigRaidHeight = C.Unitframe.Raid.Height + 10 })
check(spawned.KKUI_RaidBigGroup1 == nil, "a taller big raid height builds no second set")

-- With no big set, /kk test bigraid previews the normal raid, numbers and all.
Spawn({ ShowGroupNumber = true })
env.InCombatLockdown = function()
	return false
end
Module:ToggleTest("bigraid")
check(Module.testGroup == "raid" and drivers[spawned.KKUI_RaidGroup1] == "show", "/kk test bigraid without a big set shows the raid")
check(Module.raidGroupLabels[1][1]:IsShown(), "and numbers its groups")
Module:ToggleTest()
check(not Module.testMode, "and turns off again")

-- Group numbers follow the set on screen.
Spawn({ BigRaid = true, BigRaidHeight = 20, ShowGroupNumber = true })
small, big = spawned.KKUI_RaidGroup1, spawned.KKUI_RaidBigGroup1
local members = 25
env.IsInRaid = function()
	return true
end
env.GetNumGroupMembers = function()
	return members
end
env.GetRaidRosterInfo = function(i)
	return "P" .. i, 0, math.ceil(i / 5)
end
Module:UpdateRaidGroupLabels()
local sets = Module.raidGroupLabels
check(sets and #sets == 2, "each set has its own group numbers")
check(not sets[1][1]:IsShown() and sets[2][1]:IsShown(), "at 25 players the big set's numbers show and the normal set's do not")
members = 10
Module:UpdateRaidGroupLabels()
check(sets[1][1]:IsShown() and not sets[2][1]:IsShown() and not sets[1][3]:IsShown(), "at 10 players the normal set numbers its two groups")
members = 0
env.IsInRaid = function()
	return false
end

-- Test mode shows one group kind at a time.
Module.Party = sandbox.newFrame(sandbox, "Frame", "KKUI_Party", env.UIParent)
local partyAttr = {}
rawset(Module.Party, "SetAttribute", function(_, k, v)
	partyAttr[k] = v
end)
rawset(Module.Party, "GetAttribute", function(_, k)
	return partyAttr[k]
end)
env.InCombatLockdown = function()
	return false
end

Module:ToggleTest()
check(Module.testMode and Module.testGroup == "party", "/kk test previews the party")
check(drivers[Module.Party] == "show" and drivers[small] ~= "show", "the party preview leaves the raid hidden")

Module:ToggleTest("raid")
check(Module.testMode and Module.testGroup == "raid", "/kk test raid switches to the raid")
check(drivers[small] == "show" and drivers[Module.Party] ~= "show", "the raid preview hides the party")
check(sets[1][1]:IsShown() and not sets[2][1]:IsShown(), "the raid preview numbers every group of the normal set")

Module:ToggleTest("bigraid")
check(drivers[big] == "show" and drivers[small] == "[@raid21,exists] hide; [@raid1,exists] show; hide", "/kk test bigraid shows the big set alone")

Module:ToggleTest()
check(not Module.testMode, "/kk test turns the preview off")
check(drivers[big] == "[@raid21,exists] show; hide", "the big set gets its own show rule back")
check(not sets[2][1]:IsShown(), "the numbers go away with the preview")

check(#sandbox.errors == 0, "no errors")

-- The party stands down in a raid. Its rule asks for units, since a [group]
-- condition is reported not to answer in combat.
drivers = {}
Module.TopReach = function()
	return 0
end
Module.TotalHeight = function()
	return 40
end
Module.UnitPortraitStyle = function() end
Module.PortraitOverlay = function() end
C.Unitframe.Party.Enable = true
C.Unitframe.Party.ShowSolo = false
C.Unitframe.Party.ShowPets = false
C.Unitframe.Party.ShowTargets = false
Module:SpawnParty()
check(drivers[spawned.KKUI_Party] == "[@raid1,exists] hide; [@party1,exists] show; hide", "the party shows in a party and hides in a raid")
C.Unitframe.Party.ShowSolo = true
Module:SpawnParty()
check(drivers[spawned.KKUI_Party] == "[@raid1,exists] hide; show", "with Show Solo the party hides in a raid alone")
