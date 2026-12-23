-- Our fixes in the bundled oUF, against its real files: the PvP class color
-- setting of the game, party portraits, the latency zone after an interrupted
-- channel, pets of party members, and the main tank icon.
local env = sandbox.env

local FRAME = { __index = {} }
local methods = FRAME.__index
local heard
function methods:RegisterEvent(event)
	heard[event] = "all"
end
function methods:RegisterUnitEvent(event, unit1, unit2)
	heard[event] = unit1 .. "," .. tostring(unit2)
end
function methods:UnregisterEvent(event)
	heard[event] = nil
end
-- Like the game: whether it is registered, then the units, if for units.
function methods:IsEventRegistered(event)
	local units = heard[event]
	if not units or units == "all" then
		return units ~= nil
	end
	return true, units:match("^([^,]*),(.*)$")
end
for _, name in ipairs({ "GetScript", "SetScript", "Show", "Hide", "SetAttribute", "HookScript", "IsEventless" }) do
	methods[name] = methods[name] or function() end
end

local elements = {}
local yes = function()
	return true
end
local oUF = {
	Private = {
		argcheck = function() end,
		validateEvent = yes,
		validateEventUnit = yes,
		isUnitEvent = yes,
		unitExists = yes,
		frame_metatable = FRAME,
		GameVersion = { Forever = true },
	},
	AddElement = function(_, name, _, enable, disable)
		elements[name] = { enable = enable, disable = disable }
	end,
	RegisterMetaFunction = function() end,
}
-- The files get this stand-in as the addon's oUF.
sandbox.ns = { oUF = oUF }
local function load(path)
	sandbox:load(path)
end
local function NewFrame(unit, parts)
	heard = {}
	parts = parts or {}
	parts.__unit = unit
	parts.__unitIndex = tonumber(unit:match("%d+$"))
	return setmetatable(parts, FRAME)
end

load("Libraries/oUF/events.lua")

-- Pets of party members: the event names the owner.
local function petEvent(unit)
	NewFrame(unit):RegisterEvent("UNIT_PET", function() end)
	return heard.UNIT_PET
end
check(petEvent("pet") == "pet,player", "your own pet hears you")
for i = 1, 4 do
	check(petEvent("partypet" .. i) == "partypet" .. i .. ",party" .. i, "party pet " .. i .. " hears its owner")
end
check(petEvent("party1") == "party1,", "a party member hears itself alone")

-- A pet frame that gets another unit from its header.
local pet = NewFrame("partypet1")
pet:RegisterEvent("UNIT_PET", function() end)
check(type(oUF.Private.UpdateUnits) == "function" and oUF.Private.UpdateUnits(pet, "partypet2"), "the header moves the frame")
check(heard.UNIT_PET == "partypet2,party2", "and it hears the new owner")

-- Portraits: the party header makes its frames with the guess "raid".
load("Libraries/oUF/Elements/portrait.lua")
for _, guess in ipairs({ "party", "raid", "target" }) do
	local frame = NewFrame("party1", { Portrait = setmetatable({}, FRAME) })
	elements.Portrait.enable(frame, guess)
	check(heard.PARTY_MEMBER_ENABLE and heard.PARTY_MEMBER_DISABLE, "a " .. guess .. " portrait hears members come and go")
end
elements.Portrait.enable(NewFrame("boss1", { Portrait = setmetatable({}, FRAME) }), "boss")
check(heard.PARTY_MEMBER_ENABLE == nil, "a boss portrait does not")

-- The main tank icon.
load("Libraries/oUF/Elements/raidroleindicator.lua")
local tank = NewFrame("raid1", { RaidRoleIndicator = setmetatable({}, FRAME) })
elements.RaidRoleIndicator.enable(tank)
check(heard.PLAYER_ROLES_ASSIGNED and heard.GROUP_ROSTER_UPDATE, "the main tank icon hears roles and the roster")
elements.RaidRoleIndicator.disable(tank)
check(next(heard) == nil, "and nothing once it is off")

-- The game's own setting for class colors in PvP.
local cvar, opponents, unitThere = "0", 0, false
env.C_CVar = {
	GetCVarBool = function()
		return cvar == "1"
	end,
	SetCVar = function(_, value)
		cvar = tostring(value)
	end,
}
env.GetNumArenaOpponentSpecs = function()
	return opponents
end
env.GetArenaOpponentSpec = function()
	return 0
end
env.UnitExists = function()
	return unitThere
end
env.InCombatLockdown = function()
	return false
end
load("Libraries/oUF/units.lua")
local function ArenaFrame(i)
	local enabled, hook = true, nil
	local frame = NewFrame("arena" .. i, { Health = { colorClass = true } })
	frame.HookScript = function(_, _, fn)
		hook = fn
	end
	frame.GetAttribute = yes
	frame.IsEnabled = function()
		return enabled
	end
	frame.Enable = function()
		enabled = true
	end
	frame.Disable = function()
		enabled = false
	end
	for _, name in ipairs({ "PauseAllElements", "ResumeAllElements", "UpdateAllElements", "IsElementEnabled", "UpdateTags" }) do
		frame[name] = function() end
	end
	oUF:HandleUnit(frame)
	return function(event)
		hook(frame, event)
	end
end
local first, fourth = ArenaFrame(1), ArenaFrame(4)
first("PLAYER_ENTERING_WORLD")
check(cvar == "0", "logging in leaves the PvP class colour setting alone")
opponents = 3
fourth("ARENA_PREP_OPPONENT_SPECIALIZATIONS")
check(cvar == "0", "so does a frame with no opponent")
first("ARENA_PREP_OPPONENT_SPECIALIZATIONS")
check(cvar == "1", "an arena turns it on while it prepares")
first("ARENA_OPPONENT_UPDATE")
check(cvar == "0", "and off when the opponents are there")
opponents = 3
first("ARENA_PREP_OPPONENT_SPECIALIZATIONS")
opponents = 0
first("PLAYER_ENTERING_WORLD")
check(cvar == "0", "leaving during the preparation puts it back")
cvar, opponents = "1", 3
first("ARENA_PREP_OPPONENT_SPECIALIZATIONS")
first("ARENA_OPPONENT_UPDATE")
opponents = 0
first("PLAYER_ENTERING_WORLD")
check(cvar == "1", "a player who has it on keeps it on")

-- The latency zone: at the end of a cast, at the start of a channel.
env.Enum = {
	SecondsFormatterAbbreviation = { OneLetter = 1 },
	SecondsFormatterInterval = { Seconds = 1 },
	StatusBarTimerDirection = { ElapsedTime = 0, RemainingTime = 1 },
	StatusBarInterpolation = { Immediate = 0 },
}
local quietObject = setmetatable({}, {
	__index = function()
		return function() end
	end,
})
env.C_StringUtil = {
	CreateSecondsFormatter = function()
		return quietObject
	end,
}
env.PlayerCastingBarFrame, env.PetCastingBarFrame = quietObject, quietObject
local casting, channel
env.UnitCastingInfo = function()
	if casting then
		return "Cast", "Cast", 1, 1000, 3000, false, nil, false, 1, casting
	end
end
env.UnitChannelInfo = function()
	if channel then
		return "Channel", "Channel", 1, 1000, 3000, false, false, 2, false, 0, channel
	end
end
env.UnitCastingDuration, env.UnitChannelDuration = function() end, function() end
env.GetNetStats = function()
	return 0, 0, 0, 100
end
env.table = setmetatable({
	wipe = function(t)
		for k in pairs(t) do
			t[k] = nil
		end
	end,
}, { __index = table })
load("Libraries/oUF/Elements/castbar.lua")

local side
local zone = setmetatable({
	SetPoint = function(_, point)
		if point == "LEFT" or point == "RIGHT" then
			side = point
		end
	end,
}, getmetatable(quietObject))
local shown = false
local bar = setmetatable({
	SafeZone = zone,
	timeToHold = 0.4,
	GetOrientation = function()
		return "HORIZONTAL"
	end,
	GetReverseFill = function()
		return false
	end,
	GetWidth = function()
		return 200
	end,
	IsShown = function()
		return shown
	end,
	Show = function()
		shown = true
	end,
	Hide = function()
		shown = false
	end,
	ShouldShow = yes,
}, {
	__index = function(_, k)
		-- Optional parts and callbacks are absent, methods do nothing.
		if type(k) == "string" and (k:find("^Set") or k:find("^Is") or k == "GetStatusBarTexture") then
			return function() end
		end
	end,
})
local player = NewFrame("player", { Castbar = bar })
elements.Castbar.enable(player, "player")
channel = "channel-1"
player.UNIT_SPELLCAST_CHANNEL_START(player, "UNIT_SPELLCAST_CHANNEL_START", "player")
check(side == "LEFT", "a channel has its zone at the start")
channel = nil
player.UNIT_SPELLCAST_CHANNEL_STOP(player, "UNIT_SPELLCAST_CHANNEL_STOP", "player", nil, 2, "Player-2", "channel-1")
check(shown, "an interrupted channel stays up for the hold")
casting = "cast-1"
player.UNIT_SPELLCAST_START(player, "UNIT_SPELLCAST_START", "player")
check(side == "RIGHT", "a cast started during the hold has its zone at the end")
