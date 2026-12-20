-- The game's gamepad pet button breaks when the pet attacks before its flyout was
-- opened. Our version has to be in place before the first event after login: after
-- a reload in combat the pet is already attacking then.
local env = sandbox.env

local broken, timers = 0, {}
env.UnitClassBase = function()
	return "HUNTER"
end
env.C_AddOns = {
	IsAddOnLoaded = function()
		return true
	end,
}
local cancelled = 0
env.C_Timer = {
	After = function(_, fn)
		timers[#timers + 1] = fn
	end,
	NewTicker = function()
		return {
			Cancel = function()
				cancelled = cancelled + 1
			end,
		}
	end,
}

local function Button()
	return {
		Flash = {
			shown = false,
			IsShown = function(self)
				return self.shown
			end,
			SetShown = function(self, shown)
				self.shown = shown
			end,
		},
	}
end

-- What the game mixes in from its own login callback.
local function GameLogin(button)
	button.IsPetAttacking = function()
		return true
	end
	button.SetFlashing = function(self)
		broken = broken + 1
		self.flashTicker = env.C_Timer.NewTicker()
	end
	button.UpdateFlash = function(self)
		self:SetFlashing(self:IsPetAttacking())
	end
end

local function Load()
	local first = #sandbox.frames
	sandbox:load("Core/BlizzardFixes.lua")
	local frame = sandbox.frames[first + 1]
	return function()
		frame.__scripts.OnEvent(frame, "PLAYER_LOGIN")
	end
end

-- The usual order: the game's callback runs first.
local button = Button()
env.GamepadMainActionBarFrame = { PageUnit = { LeftClassAction = button } }
local Login = Load()
GameLogin(button)
Login()
button:UpdateFlash() -- an event in the same frame
check(broken == 0, "the game's version never runs when the pet is attacking at login")
check(button.Flash.shown == true, "and the button flashes")
for _, fn in ipairs(timers) do
	fn()
end
check(button.Flash.shown == true and cancelled == 0, "the later look does not start over")

-- The other order: ours comes first and the mixin after it.
timers = {}
button = Button()
env.GamepadMainActionBarFrame = { PageUnit = { LeftClassAction = button } }
Login = Load()
Login()
GameLogin(button)
button:UpdateFlash()
check(broken == 1, "the game's version can still be first if its callback runs last")
for _, fn in ipairs(timers) do
	fn()
end
button:UpdateFlash()
check(broken == 1 and cancelled == 1, "then it is replaced a frame later and its ticker stopped")
