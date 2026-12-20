-- Action bar and nameplate fixes from the code review: bindings are only redone
-- when a bar's button count changes, the global font reaches the reused stock
-- buttons and the quest button, keybind mode opens without bar 1, the aspect bar
-- skips aura events that cannot change an aspect, nameplate show switches are
-- only written at login, and a focus change repaints only the plates it moves.

local env = sandbox.env

-- Captured as locals when Bars.lua loads, so they are counted from the start.
local clears, binds = 0, 0
env.ClearOverrideBindings = function()
	clears = clears + 1
end
env.SetOverrideBindingClick = function()
	binds = binds + 1
end
env.GetBindingKey = function()
	return "1"
end

local cvarWrites = {}
env.SetCVar = function(name, value)
	cvarWrites[#cvarWrites + 1] = { name, value }
end
env.GetCVar = function()
	return "1"
end

local auraLookups = 0
env.C_UnitAuras = {
	GetAuraDataBySpellName = function()
		auraLookups = auraLookups + 1
		return nil
	end,
}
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

local plates = {}
env.C_NamePlate = {
	GetNamePlateForUnit = function(unit)
		return plates[unit]
	end,
}

local K, C = sandbox:loadCore()
sandbox:setupConfig({})

-- Fake frames answer any capitalised key with a method, so a bar would look like
-- it had a mover. These have none.
sandbox.onCreateFrame = function(frame)
	frame.KKUI_Mover = false
end

sandbox:load("Modules/ActionBars/Core.lua")
sandbox:load("Modules/ActionBars/ButtonStyle.lua")
sandbox:load("Modules/ActionBars/Masque.lua")
sandbox:load("Modules/ActionBars/Bars.lua")
sandbox:load("Modules/ActionBars/BindMode.lua")
local AB = sandbox:module("ActionBars")

-- A font string that remembers the font it was given.
local function FontString(parent)
	local fs = parent:CreateFontString()
	fs.SetFont = function(self, font, size, flag)
		self.font, self.size, self.flag = font, size, flag
	end
	return fs
end

AB.Kit = {
	SetOptions = function() end,
	SetKeyDown = function() end,
	SetupClicks = function() end,
	SetFlyoutDirection = function() end,
	GetFlyoutOpener = function() end,
}

-- A numbered bar with 12 library-style buttons.
local function MakeBar(key, bindName)
	local bar = env.CreateFrame("Frame", "Test" .. key, env.UIParent)
	bar.key, bar.bindName, bar.buttons = key, bindName, {}
	bar.KKUI_Mover = false
	for i = 1, 12 do
		local button = env.CreateFrame("CheckButton", "Test" .. key .. "Button" .. i, bar)
		button.HotKey, button.Count, button.Name = FontString(button), FontString(button), FontString(button)
		bar.buttons[i] = button
	end
	AB.bars[key] = bar
	return bar
end

local bar1 = MakeBar("Bar1", "ACTIONBUTTON")
MakeBar("Bar2", "MULTIACTIONBAR1BUTTON")

-- ---------------------------------------------------------------------------
-- Bindings follow the button count only
-- ---------------------------------------------------------------------------

AB:ReassignBindings()
AB.bindingsReady = true
check(clears == 2, "the first pass binds both bars")

clears, binds = 0, 0
AB:UpdateAllBars()
check(clears == 0 and binds == 0, "a global re-layout with no count change does no binding work")

AB:UpdateBar("Bar1")
check(clears == 0, "a per bar re-layout with no count change does no binding work")

C.ActionBar.Bar1.Buttons = 6
AB:UpdateBar("Bar1")
check(clears > 0, "a changed button count redoes the bindings")
check(binds == 6 + 12, "bar 1 binds only its 6 shown buttons, bar 2 all 12")
check(bar1.buttons[7]:IsShown() == false and bar1.buttons[6]:IsShown() == true, "buttons past the count are hidden")
check(bar1:GetWidth() == 6 * 38 + 5 * 6, "a short bar is only as wide as its buttons")

clears = 0
sandbox.inCombat = true
C.ActionBar.Bar1.Buttons = 8
AB:ReassignBindings()
check(clears == 0, "bindings wait in combat")
sandbox.inCombat = false
sandbox:fire("PLAYER_REGEN_ENABLED")
check(clears > 0, "deferred bindings run once combat ends")
C.ActionBar.Bar1.Buttons = 12
AB:UpdateBar("Bar1")

-- ---------------------------------------------------------------------------
-- The global font reaches the stock buttons and the aspect bar
-- ---------------------------------------------------------------------------

local laidOut = 0
AB.LayoutPetBar = function()
	laidOut = laidOut + 1
end
local pet = env.CreateFrame("Frame", "TestPetBar", env.UIParent)
pet.buttons = {}
pet.KKUI_Mover = false
local petButton = env.CreateFrame("CheckButton", "TestPetButton1", pet)
petButton.HotKey = FontString(petButton)
pet.buttons[1] = petButton
AB.bars.PetBar = pet

C.ActionBar.FontSize = 15
AB:UpdateAllBars()
check(laidOut == 1, "a global change also lays out the pet bar")
check(petButton.HotKey.size == 15, "the pet button hotkey takes the action bar font size")
check(bar1.buttons[1].HotKey.size == 15 and bar1.buttons[1].Name.size == 13, "library buttons take the size, macro names two smaller")

-- ---------------------------------------------------------------------------
-- Keybind mode does not need bar 1
-- ---------------------------------------------------------------------------

local printed = {}
local oldPrint = K.Print
K.Print = function(msg)
	printed[#printed + 1] = msg
end
AB.bars.Bar1 = nil
pcall(AB.ToggleBindMode, AB)
local refused = false
for _, msg in ipairs(printed) do
	if msg == "The action bars are not enabled." then
		refused = true
	end
end
check(not refused, "keybind mode opens with bar 1 off while other bars exist")
K.Print = oldPrint
AB.bars.Bar1 = bar1

-- ---------------------------------------------------------------------------
-- Aspect bar: only aura events that can change an aspect rescan
-- ---------------------------------------------------------------------------

K.Class = "HUNTER"
env.canaccesstable = function()
	return true
end
-- In combat the aura payload table is readable but its fields can be secret,
-- and testing a secret boolean errors. A stand-in marks one value secret and
-- records whether the handler asked before testing it.
local SECRET = newproxy and newproxy() or {}
local askedSecret = false
local oldIsSecret = K.IsSecret
K.IsSecret = function(value)
	if value == SECRET then
		askedSecret = true
		return true
	end
	return oldIsSecret(value)
end
sandbox:load("Modules/ActionBars/AspectBar.lua")
K.IsSecret = oldIsSecret
env.RegisterStateDriver = function() end
env.UnregisterStateDriver = function() end
local oldMover, oldStyle = K.CreateMover, AB.StyleAuxButton
K.CreateMover = function() end
-- The skin itself is covered elsewhere and wants the full button template.
AB.StyleAuxButton = function() end
-- The pet bar sits right below with the shared gold mark, so the active aspect
-- is marked in the class colour instead.
local oldCheckedColor, marked = K.SetCheckedColor, {}
K.SetCheckedColor = function(button, r, g, b)
	marked[button] = { r, g, b }
end
local aspect = AB:CreateAspectBar()
K.CreateMover, AB.StyleAuxButton, K.SetCheckedColor = oldMover, oldStyle, oldCheckedColor
check(aspect ~= nil, "the aspect bar builds for a hunter")
local classMarked = #aspect.buttons > 0
for _, button in ipairs(aspect.buttons) do
	local m = marked[button]
	classMarked = classMarked and m and m[1] == K.ClassColor.r and m[2] == K.ClassColor.g and m[3] == K.ClassColor.b
end
check(classMarked, "every aspect button is marked in the class colour")

-- The colour reaches both parts of the mark, and only on that button.
do
	local washes, tints = {}, {}
	-- Every unknown field of a sandbox frame reads as a function, which
	-- CreateBorder takes for a border it already made.
	local oldBorder = K.CreateBorder
	K.CreateBorder = function(frame)
		return frame:CreateTexture()
	end
	local function NewButton()
		local button = env.CreateFrame("CheckButton", nil, env.UIParent)
		local create = button.CreateTexture
		rawset(button, "CreateTexture", function(...)
			local texture = create(...)
			rawset(texture, "SetColorTexture", function(_, r, g, b)
				washes[button] = { r, g, b }
			end)
			return texture
		end)
		K.StyleButtonStates(button, 1)
		return button
	end
	local plain, own = NewButton(), NewButton()
	K.CreateBorder = oldBorder
	local gold = washes[plain] and washes[plain][1]
	local oldTint = K.SetBorderColor
	K.SetBorderColor = function(_, r, g, b)
		tints[#tints + 1] = { r, g, b }
	end
	if K.SetCheckedColor then
		K.SetCheckedColor(own, 0.1, 0.2, 0.3)
	end
	K.SetBorderColor = oldTint
	check(washes[own] and washes[own][1] == 0.1 and washes[own][3] == 0.3, "a checked colour reaches the wash")
	check(#tints == 1 and tints[1][1] == 0.1 and tints[1][3] == 0.3, "a checked colour reaches the lit border")
	check(gold and gold ~= 0.1 and washes[plain][1] == gold, "other buttons keep the shared gold")
end

local auraFrame
for _, frame in ipairs(sandbox.frames) do
	if frame.__events.UNIT_AURA and frame.module == AB then
		auraFrame = frame
	end
end
check(auraFrame ~= nil, "the aspect bar listens to the player's auras")
if auraFrame then
	local OnEvent = auraFrame.__scripts.OnEvent
	auraLookups = 0
	OnEvent(auraFrame, "UNIT_AURA", "player", { isFullUpdate = false, updatedAuraInstanceIDs = { 5 } })
	check(auraLookups == 0, "an aura that only ticked or stacked does not rescan aspects")
	OnEvent(auraFrame, "UNIT_AURA", "player", { isFullUpdate = false, addedAuras = { {} } })
	check(auraLookups > 0, "a new aura rescans")
	auraLookups = 0
	OnEvent(auraFrame, "UNIT_AURA", "player", { isFullUpdate = false, removedAuraInstanceIDs = { 7 } })
	check(auraLookups > 0, "a removed aura rescans")
	auraLookups = 0
	OnEvent(auraFrame, "UNIT_AURA", "player", { isFullUpdate = true })
	check(auraLookups > 0, "a full update rescans")

	-- A key press flips the button's own mark while the auras are withheld.
	local withheld = K.AuraMayBeWithheld
	local one, two = aspect.buttons[1], aspect.buttons[2]
	aspect.active = one
	K.AuraMayBeWithheld = function()
		return true
	end
	local marks = { [two] = true }
	for _, button in ipairs({ one, two }) do
		rawset(button, "SetChecked", function(self, on)
			marks[self] = on
		end)
	end
	two:GetScript("PostClick")(two)
	check(marks[one] == true and marks[two] == false, "the last known aspect keeps the mark while auras cannot be read")
	K.AuraMayBeWithheld = withheld
	auraLookups = 0
	OnEvent(auraFrame, "UNIT_AURA", "player")
	check(auraLookups > 0, "no payload at all rescans")
	auraLookups = 0
	OnEvent(auraFrame, "UNIT_AURA", "player", { isFullUpdate = SECRET })
	check(askedSecret, "a secret isFullUpdate is checked before it is tested")
	check(auraLookups > 0, "a secret isFullUpdate rescans")
	auraLookups, askedSecret = 0, false
	OnEvent(auraFrame, "UNIT_AURA", "player", { isFullUpdate = false, addedAuras = SECRET })
	check(askedSecret and auraLookups > 0, "a secret added list rescans")
end

-- ---------------------------------------------------------------------------
-- Pet autocast corners: shown on abilities that can autocast, on the icon
-- ---------------------------------------------------------------------------

do
	sandbox:load("Modules/ActionBars/ButtonStyle.lua")
	local button = env.CreateFrame("CheckButton", nil, env.UIParent)
	local overlay = env.CreateFrame("Frame", nil, button)
	local corners, alpha, points = overlay:CreateTexture(), 1, {}
	rawset(corners, "SetAlpha", function(_, a)
		alpha = a
	end)
	rawset(corners, "ClearAllPoints", function()
		points = {}
	end)
	rawset(corners, "SetPoint", function(_, point, to, _, x, y)
		points[point] = { to, x, y }
	end)
	rawset(overlay, "Corners", corners)
	rawset(overlay, "Shine", overlay:CreateTexture())
	rawset(button, "AutoCastOverlay", overlay)
	AB:SkinAutoCast(button)
	check(alpha == 1, "the autocast corners stay visible")
	local tl, br = points.TOPLEFT, points.BOTTOMRIGHT
	check(tl and tl[1] == button and tl[2] == 1 and tl[3] == -1, "the corners start at the icon's edge")
	check(br and br[1] == button and br[2] == -1 and br[3] == 1, "the corners end at the icon's edge")
end

-- ---------------------------------------------------------------------------
-- Nameplate console variables
-- ---------------------------------------------------------------------------

sandbox:load("Modules/Nameplates/Core.lua")
local NP = sandbox:module("Nameplates")

local function Wrote(name)
	for _, w in ipairs(cvarWrites) do
		if w[1] == name then
			return true
		end
	end
	return false
end

C.Nameplate.EnemyCombatOnly = false
cvarWrites = {}
NP:SetupCVars()
check(Wrote("nameplateShowEnemies") and Wrote("nameplateMaxDistance"), "the first setup writes the show switches and the layout")

cvarWrites = {}
NP:SetupCVars("PLAYER_ENTERING_WORLD", true, false)
check(Wrote("nameplateShowEnemies"), "a fresh login writes the enemy switch")

cvarWrites = {}
NP:SetupCVars("PLAYER_ENTERING_WORLD", false, false)
check(not Wrote("nameplateShowEnemies"), "a loading screen leaves the enemy switch to the player")
check(not Wrote("nameplateShowFriendlyNpcs"), "a loading screen leaves the friendly NPC switch alone")
check(Wrote("nameplateMaxDistance"), "a loading screen still sets the layout")

C.Nameplate.EnemyCombatOnly = true
cvarWrites = {}
NP:SetupCVars("PLAYER_ENTERING_WORLD", false, false)
check(not Wrote("nameplateShowEnemies"), "Enemy Combat Only hides nothing before the reload it asks for")
NP.enemyCombatOnly = true
cvarWrites = {}
NP:SetupCVars("PLAYER_ENTERING_WORLD", false, false)
check(Wrote("nameplateShowEnemies"), "Enemy Combat Only still hides enemy plates after a loading screen")

-- ---------------------------------------------------------------------------
-- Focus change repaints only the old and new focus plates
-- ---------------------------------------------------------------------------

-- Only the load-time tag setup touches oUF.
K.oUF = K.oUF or sandbox.holeOf("oUF")
for _, file in ipairs({ "Quest.lua", "Castbar.lua", "Auras.lua", "Style.lua" }) do
	local ok, err = pcall(sandbox.load, sandbox, "Modules/Nameplates/" .. file)
	check(ok, file .. " loads: " .. tostring(err))
end
check(type(NP.OnFocusChanged) == "function", "the module has one focus handler")
if type(NP.OnFocusChanged) == "function" then
	local repainted = {}
	local function Plate(name)
		local plate = { unitFrame = { unit = name, Health = { ForceUpdate = function()
			repainted[name] = (repainted[name] or 0) + 1
		end } } }
		return plate
	end
	local a, b = Plate("a"), Plate("b")
	plates.focus = a
	NP:OnFocusChanged()
	check(repainted.a == 1 and not repainted.b, "a new focus repaints its plate only")
	repainted = {}
	plates.focus = b
	NP:OnFocusChanged()
	check(repainted.a == 1 and repainted.b == 1, "moving focus repaints the old and the new plate")
	repainted = {}
	plates.focus = nil
	NP:OnFocusChanged()
	check(repainted.b == 1 and not repainted.a, "clearing focus repaints the plate that lost it")
	repainted = {}
	a.unitFrame.unit = nil
	plates.focus = a
	NP:OnFocusChanged()
	check(not repainted.a, "a plate with no unit is not repainted")
end
