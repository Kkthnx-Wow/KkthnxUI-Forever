-- Buff and debuff timers by the minimap: sized from the icon, centered on the
-- bottom border, with the unit letter in the class color. Icons elsewhere keep
-- their centered timer.
local env = sandbox.env

local formatters = {}
env.Enum = env.Enum or {}
env.Enum.NumericRuleFormatRounding = { Nearest = 0, Up = 1, Down = 2 }
env.Enum.CustomAuraButtonDispelTypeTextureStyle = { PreserveAsset = 0, Icon = 1 }
env.C_StringUtil = {
	CreateNumericRuleFormatter = function()
		local f = {}
		function f:SetBreakpoints(points)
			self.points = points
		end
		formatters[#formatters + 1] = f
		return f
	end,
}
env.CustomAuraContainerAuraProcessingPolicy = { ProcessAura = 1 }
env.AuraContainerSortMethod = { Default = 0, ExpirationOnly = 1, NameOnly = 2 }
env.AuraContainerSortDirection = { Normal = 0, Reverse = 1 }
env.AnchorUtil = { FlowDirection = { Left = 1, Right = 2, Up = 3, Down = 4 } }
env.C_Item = {
	GetWeaponEnchantInfo = function()
		return {}
	end,
}
env.Minimap = sandbox.newFrame(sandbox, "Frame", "Minimap")

local groups = {}
local plainCreate = env.CreateFrame
env.CreateFrame = function(kind, ...)
	local frame = plainCreate(kind, ...)
	if kind == "AuraContainer" then
		frame.AddAuraGroup = function(_, key, _, opts)
			groups[key] = opts
		end
	elseif kind == "Cooldown" then
		local text = sandbox.newFrame(sandbox, "FontString")
		frame.GetCountdownFontString = function()
			return text
		end
		frame.SetCountdownFormatter = function(self, f)
			self.formatter = f
		end
		frame.countdown = text
	end
	return frame
end

local K, C = sandbox:loadCore()
sandbox:setupConfig({})
local sizes = {}
K.SetFont = function(text, size)
	sizes[text] = size
end
K.CreateMover = function() end
K.CreateBorder = function(frame)
	local border = rawget(frame, "KKUI_Border") or {}
	frame.KKUI_Border = border
	return border
end
K.SetBorderColor = function() end
K.ClassColor = { r = 1, g = 0.5, b = 0 }
if not K.CreateAuraContainer then
	sandbox:load("Core/AuraContainer.lua")
end
for _, file in ipairs({ "Core", "Preview", "WeaponEnchant" }) do
	sandbox:load("Modules/Auras/" .. file .. ".lua")
end
local Auras = sandbox:module("Auras")

-- Run the engine's side: make a button, note which regions it is handed.
local function Build(group)
	local button = sandbox.newFrame(sandbox, "Button")
	button.SetDurationText = function(_, text, opts)
		button.timer, button.formatter = text, opts.textFormatter
	end
	button.SetApplicationCount = function(_, text)
		button.count = text
	end
	button.AddDispelTypeTexture = function(_, texture, opts)
		if opts.style == env.Enum.CustomAuraButtonDispelTypeTextureStyle.Icon then
			button.badge = texture
		end
	end
	group.initializeFrame(button)
	return button
end
local function At(region)
	local point, _, relative = region:GetPoint(1)
	return point .. ">" .. tostring(relative)
end
local function Format(f, threshold)
	for _, p in ipairs(f.points) do
		if p.threshold == threshold then
			return p.format
		end
	end
end

C.Auras.BuffSize, C.Auras.DebuffSize, C.Auras.Spacing = 30, 38, 6
C.Auras.WeaponEnchant = true
Auras:OnEnable()

local buff, debuff = Build(groups.buffs), Build(groups.debuffs)
check(sizes[buff.timer] == 12, "a 30 pixel buff has a 12 timer (got " .. tostring(sizes[buff.timer]) .. ")")
check(sizes[debuff.timer] == 15, "a 38 pixel debuff has a 15 timer (got " .. tostring(sizes[debuff.timer]) .. ")")
check(At(buff.timer) == "CENTER>BOTTOM", "the timer is centred on the bottom border (got " .. At(buff.timer) .. ")")
check(At(buff.count) == "TOPRIGHT>TOPRIGHT", "the stack count moves to the top right")
check(debuff.badge and At(debuff.badge) == "TOPLEFT>TOPLEFT", "the debuff type badge moves to the top left")
check(groups.buffs.layout.elementSpacing == 6, "icons in a row keep their gap")
check(groups.buffs.layout.lineSpacing >= 6 + 6, "rows leave room for the hanging half of the timer")
check(groups.debuffs.layout.lineSpacing >= 6 + 7, "debuff rows leave room for their larger timer")

check(Format(buff.formatter, 0) == "%d", "seconds stay a bare number")
for threshold, letter in pairs({ [60] = "m", [61] = "m", [3600] = "h", [86400] = "d" }) do
	check(Format(buff.formatter, threshold) == "%d|cffff8000" .. letter .. "|r", letter .. " is in the class colour")
end

-- The weapon enchants in the same row match.
local enchant = Auras.EnchantButtons[1].Cooldown
check(sizes[enchant.countdown] == 12 and At(enchant.countdown) == "CENTER>BOTTOM", "a weapon enchant timer sits and scales the same way")
check(enchant.formatter == buff.formatter, "and is worded the same way")

-- Color off.
C.Auras.TimerClassColor = false
Auras:OnEnable()
check(Format(Build(groups.buffs).formatter, 60) == "%dm", "with the option off the letter is plain")

-- A container that did not ask, such as a unit frame's, is untouched.
K.CreateAuraContainer(env.UIParent, { size = 26, spacing = 6, dispelIcon = true, slots = { { key = "unit", filter = "HARMFUL" } } })
local unit = Build(groups.unit)
check(At(unit.timer) == "CENTER>CENTER" and sizes[unit.timer] == 12, "other icons keep their centred timer")
check(At(unit.count) == "BOTTOMRIGHT>BOTTOMRIGHT" and At(unit.badge) == "BOTTOMRIGHT>BOTTOMRIGHT", "and their corners")
check(groups.unit.layout.lineSpacing == 6 and Format(unit.formatter, 60) == "%dm", "and their rows and wording")
