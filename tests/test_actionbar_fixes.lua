-- Action bar fixes: stance keys, pet range and attack flash, keys and clicks on
-- the aspect bar, the possess cancel button, a Fade Out of Combat bar while a
-- spell is dragged, and how the game's own bar controller is quietened.

local env = sandbox.env

local keys = {}
env.GetBindingKey = function(command)
	return keys[command]
end
env.GetBindingText = function(key)
	return key or ""
end
env.RANGE_INDICATOR = "*"
env.ACTIONBAR_HOTKEY_FONT_COLOR = { GetRGB = function()
	return 0.6, 0.6, 0.6
end }
env.NUM_PET_ACTION_SLOTS, env.NUM_POSSESS_SLOTS, env.TOOLTIP_UPDATE_TIME = 10, 2, 0.2
local overrides = {}
env.SetOverrideBindingClick = function(owner, _, key, name, mouse)
	overrides[key] = { owner = owner, name = name, mouse = mouse }
end
env.ClearOverrideBindings = function(owner)
	for key, bound in pairs(overrides) do
		if bound.owner == owner then
			overrides[key] = nil
		end
	end
end
env.RegisterStateDriver = function() end
env.UnregisterStateDriver = function() end
env.GetNumShapeshiftForms = function()
	return 2
end
env.GetShapeshiftFormInfo = function()
	return 1, false, true
end
env.GetPossessInfo = function()
	return 1
end
env.PossessActionBar = false

-- slot -> what GetPetActionInfo says about range.
local pet = {}
env.GetPetActionInfo = function(slot)
	local info = pet[slot] or {}
	return "Bite", 1, false, false, false, false, 5, info.checks, info.inRange
end
local petUsable = true
env.GetPetActionSlotUsable = function()
	return petUsable
end

-- The game's buttons, with the parts these bars reach for.
local SECRET = {}
local function GameButton(name, id)
	local button = env.CreateFrame("CheckButton", name, env.UIParent)
	rawset(button, "GetID", function()
		return id
	end)
	for _, part in ipairs({ "icon", "HotKey", "Flash", "cooldown" }) do
		rawset(button, part, button:CreateTexture())
	end
	for _, part in ipairs({ "icon", "HotKey" }) do
		rawset(button[part], "SetVertexColor", function(self, r, g, b)
			rawset(self, "color", { r, g, b })
		end)
	end
	rawset(button.Flash, "SetTexture", function(self, texture)
		rawset(self, "art", texture)
	end)
	rawset(button.Flash, "SetColorTexture", function(self, ...)
		rawset(self, "art", { ... })
	end)
	local enabled = true
	rawset(button, "Enable", function()
		enabled = true
	end)
	rawset(button, "Disable", function()
		enabled = false
	end)
	rawset(button, "IsEnabled", function()
		return enabled
	end)
	for _, field in ipairs({ "AutoCastOverlay", "SlotArt", "SlotBackground", "cooldownless" }) do
		rawset(button, field, false)
	end
	rawset(button, "__auxStyled", false)
	return button
end

local K, C = sandbox:loadCore()
sandbox:setupConfig({})
sandbox.onCreateFrame = function(frame)
	frame.KKUI_Mover = false
end
K.CreateMover = function() end
K.CreateBorder = function() end
K.StyleButtonStates = function() end
K.StyleCooldownSwipe = function() end
local oldIsSecret = K.IsSecret
K.IsSecret = function(value)
	return value == SECRET or oldIsSecret(value)
end

for i = 1, 10 do
	GameButton("StanceButton" .. i, i)
	local button = GameButton("PetActionButton" .. i, i)
	-- The game repaints the icon on its own events.
	rawset(button, "UpdateButtonState", function(self)
		self.icon:SetVertexColor(1, 1, 1)
	end)
end
for i = 1, 2 do
	GameButton("PossessButton" .. i, i)
end

for _, file in ipairs({ "Core", "ButtonStyle", "Keybind", "Masque", "Bars", "StanceBar", "PetBar", "PossessBar", "DisableBlizzard" }) do
	sandbox:load("Modules/ActionBars/" .. file .. ".lua")
end
local AB = sandbox:module("ActionBars")
local clicks = {}
AB.Kit = {
	SetKeyDown = function() end,
	SetupClicks = function(_, button, header)
		clicks[button] = header
	end,
	GetFlyoutOpener = function() end,
}

local function Fire(event, ...)
	sandbox:fire(event, ...)
end

-- ---------------------------------------------------------------------------
-- Stance bar: the bound keys are written on the buttons
-- ---------------------------------------------------------------------------

keys.SHAPESHIFTBUTTON1 = "SHIFT-F"
AB:CreateStanceBar()
local stance1, stance2 = env.StanceButton1, env.StanceButton2
check(stance1.HotKey:GetText() == "sF", "a bound stance shows its key, shortened: " .. tostring(stance1.HotKey:GetText()))
check((stance2.HotKey:GetText() or "") == "", "a stance without a key shows none")
keys.SHAPESHIFTBUTTON1, keys.SHAPESHIFTBUTTON2 = nil, "G"
Fire("UPDATE_BINDINGS")
check(stance1.HotKey:GetText() == "" and stance2.HotKey:GetText() == "G", "a changed binding changes the text")

-- ---------------------------------------------------------------------------
-- Pet bar: range and the attack flash
-- ---------------------------------------------------------------------------

local RED = C.ActionBar.RangeColor
local function Is(region, color)
	local c = region.color
	return c ~= nil and c[1] == color[1] and c[2] == color[2] and c[3] == color[3]
end
local WHITE, GREY = { 1, 1, 1 }, { 0.6, 0.6, 0.6 }

keys.BONUSACTIONBUTTON1 = "1"
C.ActionBar.RangeColoring = "button"
local petBar = AB:CreatePetBar()
local bite, far = env.PetActionButton1, env.PetActionButton2
check(type(bite.Flash.art) == "table", "the pet's attack button can flash")
check(stance1.Flash.art == nil, "the stance buttons still have no flash")

check(type(AB.UpdatePetRange) == "function", "the pet bar checks range")
if type(AB.UpdatePetRange) == "function" then
	pet[1] = { checks = true, inRange = false }
	AB:UpdatePetRange()
	check(Is(bite.icon, RED), "a pet ability out of range is tinted")
	check(not Is(far.icon, RED), "one without a range is not")
	bite:UpdateButtonState()
	check(Is(bite.icon, RED), "the game's own repaint does not take the tint off")
	pet[1].inRange = true
	AB:UpdatePetRange()
	check(Is(bite.icon, WHITE), "back in range it is normal again")
	pet[1].inRange = false
	AB:UpdatePetRange()
	petUsable, pet[1].inRange = false, true
	AB:UpdatePetRange()
	check(Is(bite.icon, { 0.4, 0.4, 0.4 }), "an unusable ability goes back to grey, not white")
	petUsable = true

	pet[1].inRange = SECRET
	check(pcall(AB.UpdatePetRange, AB) and not Is(bite.icon, RED), "a secret answer counts as in range")

	C.ActionBar.RangeColoring = "hotkey"
	pet[1], pet[2] = { checks = true, inRange = false }, { checks = true, inRange = false }
	AB:LayoutPetBar()
	AB:UpdatePetRange()
	check(Is(bite.HotKey, RED) and not Is(bite.icon, RED), "Hotkey Only colours the key")
	check(far.HotKey:GetText() == "*" and far.HotKey:IsShown(), "without a key the range dot stands in")
	pet[1].inRange, pet[2].inRange = true, true
	AB:UpdatePetRange()
	check(Is(bite.HotKey, GREY) and not far.HotKey:IsShown(), "back in range the key has the game's grey and the dot is gone")

	C.ActionBar.PetBar.HotKey = false
	AB:LayoutPetBar()
	pet[1].inRange = false
	AB:UpdatePetRange()
	check(bite.HotKey:GetText() == "*" and bite.HotKey:GetAlpha() == 1, "with Show Hotkey off the dot still shows")
	pet[1].inRange = true
	AB:UpdatePetRange()
	check(bite.HotKey:GetAlpha() == 0 and bite.HotKey:GetText() == "1", "and the hidden key comes back")
	C.ActionBar.PetBar.HotKey = true

	pet[1].inRange, pet[2].inRange = false, true
	local watcher = petBar.rangeWatcher
	watcher.__scripts.OnShow(watcher)
	watcher.__scripts.OnUpdate(watcher, 0.01)
	check(Is(bite.HotKey, RED), "the watcher asks for the range by itself")

	pet[1].inRange, pet[2].inRange = false, false
	AB:UpdatePetRange()
	C.ActionBar.RangeColoring = "none"
	AB:LayoutPetBar()
	check(not watcher:IsShown(), "None stops the watcher")
	check(Is(bite.HotKey, GREY) and not far.HotKey:IsShown(), "turning the colouring off takes it away")
	AB:UpdatePetRange()
	check(not Is(bite.icon, RED) and Is(bite.HotKey, GREY), "and it stays away")
	pet = {}
end

-- ---------------------------------------------------------------------------
-- Possess bar: the cancel button works again after an early landing
-- ---------------------------------------------------------------------------

AB:CreatePossessBar()
local cancel = env.PossessButton2
cancel:Disable()
AB:UpdatePossessState()
check(cancel:IsEnabled(), "the possess buttons are switched back on")
cancel:Disable()
sandbox.inCombat = true
AB:UpdatePossessState()
check(not cancel:IsEnabled(), "not in combat, where the game refuses it")
sandbox.inCombat = false
Fire("PLAYER_REGEN_ENABLED")
check(cancel:IsEnabled(), "but as soon as the fight ends")

-- ---------------------------------------------------------------------------
-- A bar that fades out of combat is there while something is dragged
-- ---------------------------------------------------------------------------

local fading = env.CreateFrame("Frame", "FadeTestBar", env.UIParent)
fading.buttons = {}
AB:SetupFade(fading, { Alpha = 1, FadeCombat = true })
local function Settle(bar)
	for _ = 1, 50 do
		local onUpdate = bar:GetScript("OnUpdate")
		if not onUpdate then
			break
		end
		onUpdate(bar, 0.1)
	end
	return bar:GetAlpha()
end
check(Settle(fading) == 0, "out of combat the bar is hidden")
Fire("ACTIONBAR_SHOWGRID")
check(Settle(fading) == 1, "a dragged spell brings it up")
Fire("ACTIONBAR_HIDEGRID")
check(Settle(fading) == 0, "and it hides again after the drop")

-- ---------------------------------------------------------------------------
-- Aspect bar: keys go in as key presses, the mouse casts on release
-- ---------------------------------------------------------------------------

K.Class = "HUNTER"
env.C_Spell = {
	GetSpellName = function(id)
		return "Spell" .. id
	end,
	GetSpellTexture = function()
		return 1
	end,
	GetSpellInfo = function() end,
	IsSpellUsable = function()
		return true, false
	end,
	GetSpellCooldownDuration = function() end,
}
env.C_SpellBook = {
	IsSpellKnown = function()
		return true
	end,
}
env.C_UnitAuras = { GetAuraDataBySpellName = function() end }
K.SetCheckedColor = function() end
sandbox:load("Modules/ActionBars/AspectBar.lua")
local styleAux = AB.StyleAuxButton
AB.StyleAuxButton = function() end
local aspects = AB:CreateAspectBar()
AB.StyleAuxButton = styleAux
check(aspects ~= nil, "the aspect bar builds")
local first = env.KKUI_AspectButton1
check(clicks[first] == aspects, "an aspect button gets the library's clicks")
local command = AB.AspectBindingCommand(1)
check(command == "CLICK KKUI_AspectButton1:LeftButton", "the saved binding names are unchanged")
keys[command] = "F5"
AB:ReassignBindings()
check(overrides.F5 and overrides.F5.name == "KKUI_AspectButton1" and overrides.F5.mouse == "Keybind", "an aspect's key is sent as a key press")
keys[command] = nil
AB:ReassignBindings()
check(overrides.F5 == nil, "an unbound key is let go")

-- ---------------------------------------------------------------------------
-- Quest item button: the same clicks and the same key routing
-- ---------------------------------------------------------------------------

do
	local QUEST = "CLICK KKUI_QuestItemButton:LeftButton"
	local kitLib, setDown = { SetupClicks = AB.Kit.SetupClicks }, {}
	function kitLib:SetKeyDown(button, value)
		setDown[button] = { value }
	end
	local oldLibStub = env.LibStub
	env.LibStub = function()
		return kitLib
	end
	env.GetQuestLogSpecialItemInfo = function() end
	env.C_QuestLog = { GetDistanceSqToQuest = function() end }
	K.NewTicker = function() end
	AB.StyleAuxButton = function() end
	sandbox:load("Modules/ActionBars/QuestButton.lua")
	env.LibStub = oldLibStub
	local quest = sandbox:module("QuestItemButton")
	keys[QUEST] = "F9"
	C.ActionBar.KeyDown = "Press"
	quest:OnEnable()
	AB.StyleAuxButton = styleAux
	local button = env.KKUI_QuestItemButton
	check(clicks[button] == button:GetParent(), "the quest button gets the library's clicks")
	check(overrides.F9 and overrides.F9.mouse == "Keybind", "its key is sent as a key press")
	check(setDown[button] and setDown[button][1] == true, "and follows the Cast Actions On choice")
	sandbox.inCombat = true
	keys[QUEST] = "F10"
	quest:UPDATE_BINDINGS()
	check(overrides.F10 == nil, "no binding is written in combat")
	sandbox.inCombat = false
	Fire("PLAYER_REGEN_ENABLED")
	check(overrides.F10 and not overrides.F9, "it follows once the fight is over")
end

-- ---------------------------------------------------------------------------
-- The game's bar controller
-- ---------------------------------------------------------------------------

local function Recorder(name, events)
	local frame = env.CreateFrame("Frame", name, env.UIParent)
	for _, event in ipairs(events) do
		frame.__events[event] = true
	end
	local added, all = {}, false
	rawset(frame, "RegisterEvent", function(self, event)
		added[#added + 1] = event
		self.__events[event] = true
	end)
	rawset(frame, "UnregisterAllEvents", function(self)
		all = true
		self.__events = {}
	end)
	return frame, function()
		return #added, all
	end
end
local controller, ControllerCalls = Recorder("ActionBarController", {
	"PLAYER_ENTERING_WORLD", "ACTIONBAR_PAGE_CHANGED", "UPDATE_BONUS_ACTIONBAR", "UNIT_DISPLAYPOWER",
	"UPDATE_VEHICLE_ACTIONBAR", "UPDATE_OVERRIDE_ACTIONBAR", "UPDATE_SHAPESHIFT_FORM", "UPDATE_SHAPESHIFT_FORMS",
	"UPDATE_SHAPESHIFT_USABLE", "UPDATE_INVENTORY_ALERTS", "UPDATE_POSSESS_BAR", "UPDATE_EXTRA_ACTIONBAR",
	"ACTIONBAR_SHOW_BOTTOMLEFT", "PET_BATTLE_CLOSE", "PET_BATTLE_OPENING_START", "SETTINGS_LOADED",
})
local broadcaster, BroadcasterCalls = Recorder("ActionBarButtonEventsFrame", {
	"PLAYER_ENTERING_WORLD", "ACTIONBAR_SLOT_CHANGED", "UPDATE_BINDINGS", "GAME_PAD_ACTIVE_CHANGED", "UPDATE_SHAPESHIFT_FORM",
	"ACTIONBAR_UPDATE_COOLDOWN", "PET_BAR_UPDATE", "UNIT_FLAGS", "UNIT_AURA", "PLAYER_MOUNT_DISPLAY_CHANGED",
})
rawset(broadcaster, "frames", {})
env.ActionBarActionEventsFrame = false
AB.CanUseTotemBar = function()
	return false
end
K.HiddenParent = K.HiddenParent or env.CreateFrame("Frame")
AB:DisableBlizzardBars()

local function Left(frame)
	local left = {}
	for event in pairs(frame.__events) do
		left[#left + 1] = event
	end
	table.sort(left)
	return table.concat(left, " ")
end
check(Left(controller) == "SETTINGS_LOADED UPDATE_EXTRA_ACTIONBAR UPDATE_SHAPESHIFT_FORMS", "the controller keeps its three events: " .. Left(controller))
local added, all = ControllerCalls()
check(added == 0 and not all, "and the game's own registrations are the ones it keeps")
check(Left(broadcaster) == "ACTIONBAR_SLOT_CHANGED ACTIONBAR_UPDATE_COOLDOWN", "the button broadcaster keeps its two: " .. Left(broadcaster))
added, all = BroadcasterCalls()
check(added == 0 and not all, "and those are the game's own as well")
check(petBar ~= nil, "the pet bar was built")
