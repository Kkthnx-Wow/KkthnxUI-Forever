-- An aura button the engine makes in a fight has no size of its own, and the
-- client refuses ours then. Without one nothing on it is drawn, which left holes
-- in long aura rows. So the size comes from a template, and what is still left to
-- do waits until the client allows it.
local env = sandbox.env

env.CustomAuraContainerAuraProcessingPolicy = { ProcessAura = 1 }
env.AuraContainerSortMethod = { Default = 0 }
env.AuraContainerSortDirection = { Normal = 0, Reverse = 1 }
env.AnchorUtil = { FlowDirection = { Left = 1, Right = 2, Up = 3, Down = 4 } }

env.C_StringUtil = {
	CreateNumericRuleFormatter = function()
		return { SetBreakpoints = function() end }
	end,
}

local combat, secret = false, false
env.InCombatLockdown = function()
	return combat
end
env.C_Secrets = env.C_Secrets or {}
env.C_Secrets.ShouldAurasBeSecret = function()
	return secret
end

local groups = {}
local plainCreate = env.CreateFrame
env.CreateFrame = function(kind, ...)
	local frame = plainCreate(kind, ...)
	if kind == "AuraContainer" then
		frame.AddAuraGroup = function(_, key, _, opts)
			groups[key] = opts
		end
	end
	return frame
end

local K = sandbox:loadCore()
sandbox:setupConfig({})
if not K.CreateAuraContainer then
	sandbox:load("Core/AuraContainer.lua")
end

-- The size comes from a template of the game's. One of the addon's would taint
-- the rest of the button's creation, and the client then refuses to finish the
-- row while auras are secret.
local known = { GossipSpacerFrameTemplate = true }
env.C_XMLUtil = {
	GetTemplateInfo = function(name)
		return known[name] and { type = "Frame", width = 5, height = 15 } or nil
	end,
}
local function Build()
	K.CreateAuraContainer(env.UIParent, {
		size = 30,
		spacing = 6,
		slots = {
			{ key = "debuffs", filter = "HARMFUL", size = 22 },
			{ key = "buffs", filter = "HELPFUL", cancel = true },
		},
	})
end
Build()
for _, key in ipairs({ "debuffs", "buffs" }) do
	local names = groups[key].templateNames or {}
	check(#names == 1 and known[names[1]], key .. " are born with a size from the game's template")
	check(not tostring(names[1]):find("Kkthnx"), key .. " use no template of the addon")
end

-- A client without that template still gets its rows.
known.GossipSpacerFrameTemplate = nil
Build()
check(groups.buffs and groups.buffs.templateNames == nil, "a missing template is left out")

-- A button made in a fight in a raid, where auras stay secret afterwards.
local button = sandbox.newFrame(sandbox, "Button")
local resized, clicks = 0, 0
button.SetSize = function(_, size)
	assert(not combat and not secret, "denied")
	resized = size
end
button.SetMouseClickEnabled = function()
	assert(not combat and not secret, "denied")
	clicks = clicks + 1
end
combat, secret = true, true
groups.debuffs.initializeFrame(button)
check(resized == 0, "nothing is tried in the fight")
combat = false
sandbox:fire("PLAYER_REGEN_ENABLED")
sandbox:runTimers()
check(resized == 0 and clicks == 0, "nor while auras are still secret after it")
secret = false
sandbox:fire("PLAYER_ENTERING_WORLD")
sandbox:runTimers()
check(resized == 22 and clicks == 1, "once they are not, the button gets its size and clicks (got " .. tostring(resized) .. ", " .. clicks .. ")")
sandbox:fire("PLAYER_ENTERING_WORLD")
sandbox:runTimers()
check(clicks == 1, "and that happens once")

-- Made outside a fight, it is set up at once, secret or not.
local calm = sandbox.newFrame(sandbox, "Button")
local calmSize
calm.SetSize = function(_, size)
	calmSize = size
end
secret = true
groups.debuffs.initializeFrame(calm)
check(calmSize == 22, "a button made outside a fight is sized at once")

-- The dispel highlight: art over the bar instead of an icon, tinted by the
-- client, which is the only way to have it in a fight.
env.Enum = env.Enum or {}
env.Enum.CustomAuraButtonDispelTypeTextureStyle = { PreserveAsset = 7, Icon = 1 }
combat, secret = true, true
local bar = sandbox.newFrame(sandbox, "StatusBar", nil, env.UIParent)
bar.GetFrameLevel = function()
	return 5
end
-- The levels asked for, in the order the two layers are made.
local levels = {}
local makeFrame = env.CreateFrame
env.CreateFrame = function(...)
	local frame = makeFrame(...)
	rawset(frame, "SetFrameLevel", function(_, level)
		levels[#levels + 1] = level
	end)
	return frame
end
sandbox:load("Core/AuraContainer.lua")
check(K.CreateDispelOverlay(env.UIParent, bar) ~= nil, "a highlight is made")
local dispel = groups.dispel
check(dispel and dispel.maxFrameCount == 1, "it shows one debuff")
local light, art = sandbox.newFrame(sandbox, "Button"), {}
light.SetIcon = function()
	light.hasIcon = true
end
light.AddDispelTypeTexture = function(_, texture, opts)
	art[#art + 1] = { texture = texture, opts = opts }
end
dispel.initializeFrame(light)
check(#art == 9 and not light.hasIcon, "a wash and eight border pieces, no icon (got " .. #art .. ")")
check(levels[1] == 5, "the wash lies on the bar's level, under its texts")
check(levels[2] == 7, "the border over the bar's own")
for _, piece in ipairs(art) do
	check(piece.opts.style == 7 and piece.opts.showWhenHarmful and piece.opts.showWithoutDispelType, "the client tints it, also without a school")
end
env.Enum.CustomAuraButtonDispelTypeTextureStyle = false
check(K.CreateDispelOverlay(env.UIParent, bar) == nil, "a client without it is left to the old way")
