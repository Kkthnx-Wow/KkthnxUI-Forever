-- With our nameplates off, the game's own plate switches we turned off come back,
-- after a fight if need be. And a channel is told from a cast by its bar ID when
-- the spell name is secret.

local env = sandbox.env

local SECRET = {}
env.issecretvalue = function(value)
	return value == SECRET
end
local cvars = { nameplateShowEnemies = "0", nameplateShowFriendlyPlayers = "0" }
env.GetCVar = function(name)
	return cvars[name]
end
env.SetCVar = function(name, value)
	cvars[name] = tostring(value)
end
local channel, bar
env.UnitChannelInfo = function()
	return channel, nil, nil, nil, nil, nil, nil, nil, nil, nil, bar
end

local K, C = sandbox:loadCore()
sandbox:setupConfig({})

check(not K.IsChanneling("target"), "no channel")
channel = "Drain Life"
check(K.IsChanneling("player"), "a readable channel")
channel = SECRET
check(not K.IsChanneling("target"), "a secret name without a bar is no channel")
bar = 7
check(K.IsChanneling("target"), "a secret name with a bar is one")

K.oUF = { Tags = { Methods = {}, Events = {} }, colors = { class = {}, reaction = {} } }
sandbox:load("Modules/Nameplates/Core.lua")
local NP = sandbox:module("Nameplates")
C.Nameplate.Enable = false

NP:OnEnable()
check(cvars.nameplateShowEnemies == "0", "a switch the player turned off stays off")

env.KkthnxUIDB.enemyPlatesHeld, env.KkthnxUIDB.friendlyPlatesHeld = true, true
sandbox.inCombat = true
NP:OnEnable()
check(cvars.nameplateShowEnemies == "0", "in a fight it waits")
sandbox.inCombat = false
sandbox:fire("PLAYER_REGEN_ENABLED")
check(cvars.nameplateShowEnemies == "1" and cvars.nameplateShowFriendlyPlayers == "1", "then both come back")
check(not env.KkthnxUIDB.enemyPlatesHeld and not env.KkthnxUIDB.friendlyPlatesHeld, "and are no longer held")

check(#sandbox.errors == 0, "no errors: " .. tostring(sandbox.errors[1]))
