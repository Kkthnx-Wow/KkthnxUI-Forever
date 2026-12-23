-- The spellbook icon skin (Skins/SpellBook.lua). Blizzard decides each icon's
-- state, the skin follows through hooks on the item mixins.

local G = getfenv(0)
local env = sandbox.env
sandbox:loadCore()
sandbox:setupConfig()
local K, C = env.KkthnxUI[1], env.KkthnxUI[2]
check(C.Skins.SpellBook == true, "the skin is on by default")

local function Glow()
	local glow = sandbox.newFrame(sandbox, "Frame", nil, env.UIParent)
	glow.Glow = {}
	glow:Hide()
	local playing = false
	glow.CreateAnimationGroup = function()
		local fade = setmetatable({}, {
			__index = function()
				return function() end
			end,
		})
		return {
			SetLooping = function() end,
			CreateAnimation = function()
				return fade
			end,
			Play = function()
				playing = true
			end,
			Stop = function()
				playing = false
			end,
			IsPlaying = function()
				return playing
			end,
		}
	end
	return glow
end

local border, glows = {}, {}
local borderOn, borderLayer, borderSub, borderOff
K.CreateBorder = function(frame, layer, sub, off)
	borderOn, borderLayer, borderSub, borderOff = frame, layer, sub, off
	return border
end
K.CreateHighlightBorder = function()
	glows[#glows + 1] = Glow()
	return glows[#glows]
end
K.SetBorderColor = function(target, r, g, b)
	target.color = { r, g, b }
end
K.ResetBorderColor = function(target)
	target.color = nil
end
local function Is(target, color)
	return target.color and target.color[1] == color[1] and target.color[3] == color[3]
end

local loaded = {}
env.EventUtil = {
	ContinueOnAddOnLoaded = function(name, fn)
		loaded[name] = fn
	end,
}
local calls = 0
env.SpellBookItemMixin = {
	ApplyBorderArt = function()
		calls = calls + 1
	end,
	OnIconEnter = function(self)
		self.Button.IconHighlight:Show()
	end,
	OnIconLeave = function(self)
		self.Button.IconHighlight:Hide()
	end,
	UpdateActionBarAnim = function() end,
	UpdateTrainableFX = function() end,
}
-- The game copies the spell mixin into this one as the file loads, before our hooks.
env.SpellBookOutfitItemMixin = {}
for name, fn in pairs(env.SpellBookItemMixin) do
	env.SpellBookOutfitItemMixin[name] = fn
end

local inCombat = true
env.InCombatLockdown = function()
	return inCombat
end

-- The flyout and the action bar module the skin borrows from.
local auxStyled = 0
local bars = K:NewModule("ActionBars")
bars.Kit = {
	SetFlyoutArrowArt = function(arrow)
		arrow.baseTurn = -math.pi / 2
	end,
}
bars.StyleAuxButton = function()
	auxStyled = auxStyled + 1
end
local popupUnmasked = 0
local popupButton = { IconMask = {}, icon = {
	RemoveMaskTexture = function()
		popupUnmasked = popupUnmasked + 1
	end,
} }
local flyout = sandbox.newFrame(sandbox, "Frame", "SpellFlyout", env.UIParent)
flyout.Background = sandbox.newFrame(sandbox, "Frame", nil, flyout)
flyout.buttons = { popupButton }
flyout.UpdateLayout = function() end
local deferred
K.DeferCombat = function(_, fn)
	deferred = fn
end

sandbox:load("Modules/Skins/SpellBook.lua")
local Module = sandbox:module("SpellBookSkin")
C.Skins.SpellBook = false
Module:OnEnable()
check(loaded.Blizzard_PlayerSpells == nil, "switched off, it hooks nothing")
C.Skins.SpellBook = true
Module:OnEnable()
loaded.Blizzard_PlayerSpells()

local item = sandbox.newFrame(sandbox, "Frame", nil, env.UIParent)
for name, fn in pairs(env.SpellBookItemMixin) do
	item[name] = fn
end
local button = sandbox.newFrame(sandbox, "Button", nil, item)
item.Button = button
local art = { "Border", "BorderShadow", "BorderSheen", "TrainableShadow", "TrainableBackplate", "FxModelScene" }
for _, key in ipairs(art) do
	button[key] = button:CreateTexture()
end
for _, key in ipairs({ "ActionBarHighlight", "Icon", "IconHighlight", "LevelLinkIconCover", "ClickBindingIconCover", "IconMask" }) do
	button[key] = button:CreateTexture()
end
local unmasked = 0
for _, key in ipairs({ "Icon", "LevelLinkIconCover", "ClickBindingIconCover" }) do
	rawset(button[key], "RemoveMaskTexture", function(_, mask)
		unmasked = unmasked + (mask == button.IconMask and 1 or 0)
	end)
end
button.IconHighlight:Hide()
button.Arrow = button:CreateTexture()
local popup, degrees, turn = false, 90, nil
button.HasPopup = function()
	return popup
end
local open, over, arrowX, arrowShade = false, false, nil, nil
button.IsPopupOpen = function()
	return open
end
button.IsOver = function()
	return over
end
local direction = "RIGHT"
button.GetPopupDirection = function()
	return direction
end
button.GetArrowRotation = function()
	return degrees
end
for _, method in ipairs({ "UpdateArrowShown", "UpdateArrowPosition", "UpdateArrowRotation", "UpdateArrowTexture" }) do
	button[method] = function() end
end
local ourArrow, arrowPoint, arrowY, arrowGrey
local makeTexture = button.CreateTexture
rawset(button, "CreateTexture", function(self, ...)
	ourArrow = makeTexture(self, ...)
	rawset(ourArrow, "SetRotation", function(_, value)
		turn = value
	end)
	rawset(ourArrow, "SetPoint", function(_, _, _, point, x, y)
		arrowPoint, arrowX, arrowY = point, x, y
	end)
	rawset(ourArrow, "SetDesaturated", function(_, grey)
		arrowGrey = grey
	end)
	rawset(ourArrow, "SetVertexColor", function(_, r)
		arrowShade = r
	end)
	return ourArrow
end)
local cooldown = sandbox.newFrame(sandbox, "Cooldown", nil, button)
button.Cooldown = cooldown
local fits = 0
rawset(cooldown, "IsProtected", function()
	return true
end)
rawset(cooldown, "SetAllPoints", function()
	fits = fits + 1
end)
local glowTexture = "stock"
rawset(button.ActionBarHighlight, "SetTexture", function(_, texture)
	glowTexture = texture
end)
local missing = false
button.ActionBarHighlight.Anim = {
	IsPlaying = function()
		return missing
	end,
}
item.spellBookItemInfo = {}
item.isTrainable = false
item.isUnlearned = false

local iconOn
rawset(button.Icon, "SetAllPoints", function(_, target)
	iconOn = target
end)
local highlightArt = "stock"
rawset(button.IconHighlight, "SetColorTexture", function()
	highlightArt = "ours"
end)

item:ApplyBorderArt()
check(iconOn == button, "the icon fills its button, so the border fits it")
check(highlightArt == "ours", "the hover art is replaced")
check(calls == 1, "Blizzard's own function still runs")
local hidden = 0
for _, key in ipairs(art) do
	hidden = hidden + (button[key]:GetAlpha() == 0 and 1 or 0)
end
check(hidden == #art, "all of the ornate art is hidden")
check(glowTexture == nil, "the stock bar glow has no texture left")
check(borderOn == button and borderLayer == "OVERLAY" and borderSub == 1 and borderOff == true, "the border is on the button, under the flyout arrow")
check(fits == 0, "a protected cooldown is left alone in combat")
check(unmasked == 3, "the icon and its covers lose the mask")
check(#glows == 2, "one hover glow and one pulse")
local hover, pulse = glows[1], glows[2]
check(border.color == nil, "a learned spell has the configured border")
check(not hover:IsShown() and not pulse:IsShown(), "nothing is lit at rest")

item:OnIconEnter()
check(hover:IsShown(), "hover lights the border")
item:OnIconLeave()
check(not hover:IsShown(), "leaving puts it out")

missing = true
item:UpdateActionBarAnim()
check(pulse:IsShown() and Is(pulse.Glow, K.Colors.gold), "a spell missing from the bars pulses gold")
missing = false
item:UpdateActionBarAnim()
check(not pulse:IsShown(), "the pulse stops once it is on a bar")

item.isTrainable, item.isUnlearned = true, true
item:ApplyBorderArt()
check(pulse:IsShown() and Is(pulse.Glow, K.Colors.positive) and Is(border, K.Colors.positive), "a trainable spell is green and pulses")
item.isTrainable = false
item:ApplyBorderArt()
check(not pulse:IsShown() and Is(border, K.Colors.disabled), "a spell not learned yet is grey and still")
check(arrowGrey == true, "and so is its arrow")
item.isUnlearned = false
highlightArt = "stock"
item:ApplyBorderArt()
check(arrowGrey == false, "a learned one has its arrow colour back")
check(highlightArt == "ours", "Blizzard sets its hover art again on reuse, and ours goes back")

item.isTrainable = true
item:Hide()
item:UpdateTrainableFX()
check(not pulse:IsShown(), "a hidden icon does not pulse")
item:Show()
item:UpdateTrainableFX()
check(pulse:IsShown(), "it does once it is shown")
item.isTrainable = false
item:ApplyBorderArt()
check(border.color == nil, "a reused icon goes back to the configured border")
check(#glows == 2, "a reused icon is not styled twice")
inCombat = false
item:ApplyBorderArt()
item:ApplyBorderArt()
check(fits == 1, "the cooldown is fitted once after combat")

-- The flyout arrow. The art points left, so right is half a turn.
check(button.Arrow:GetAlpha() == 0 and ourArrow and not ourArrow:IsShown(), "no arrow on a spell without a flyout")
popup = true
button:UpdateArrowShown()
check(ourArrow:IsShown() and math.abs(math.abs(turn) - math.pi) < 1e-6, "the arrow points right, where the flyout opens")
check(arrowX == 0 and arrowShade == 0.8, "closed, it sits on the edge and is a little dim")
over = true
button:UpdateArrowTexture()
check(arrowShade == 1, "it brightens under the pointer")
degrees, open = 270, true
button:UpdateArrowRotation()
check(arrowX == -4, "open, it moves in from under the flyout")
check(math.abs(math.abs(turn) % (math.pi * 2)) < 1e-6, "it points back while the flyout is open")

-- Every direction, closed and open. The art points left, so the way the arrow
-- points is half a turn past its rotation.
local STOCK_TURN = { UP = 0, RIGHT = 90, DOWN = 180, LEFT = 270 }
local AIM = { UP = { "TOP", 0, 1 }, DOWN = { "BOTTOM", 0, -1 }, LEFT = { "LEFT", -1, 0 }, RIGHT = { "RIGHT", 1, 0 } }
for way, aim in pairs(AIM) do
	for _, isOpen in ipairs({ false, true }) do
		direction, open = way, isOpen
		degrees = STOCK_TURN[way] + (isOpen and 180 or 0)
		button:UpdateArrowPosition()
		local sign, inset = isOpen and -1 or 1, isOpen and 4 or 0
		local x, y = math.cos(math.pi + turn), math.sin(math.pi + turn)
		local name = way .. (isOpen and " open" or " closed")
		check(arrowPoint == aim[1] and arrowX == -aim[2] * inset and arrowY == -aim[3] * inset, name .. ": the arrow is on the right edge")
		check(math.abs(x - aim[2] * sign) < 1e-6 and math.abs(y - aim[3] * sign) < 1e-6, name .. ": it points the right way")
	end
end
for _, method in ipairs({ "UpdateArrowShown", "UpdateArrowPosition", "UpdateArrowRotation", "UpdateArrowTexture" }) do
	arrowPoint = nil
	button[method](button)
	check(arrowPoint ~= nil, method .. " moves our arrow")
end

-- An outfit icon, which has no spell data.
local outfit = sandbox.newFrame(sandbox, "Frame", nil, env.UIParent)
for name, fn in pairs(env.SpellBookOutfitItemMixin) do
	outfit[name] = fn
end
outfit.Button = sandbox.newFrame(sandbox, "Button", nil, outfit)
for _, key in ipairs({ "ActionBarHighlight", "Icon", "IconHighlight" }) do
	outfit.Button[key] = outfit.Button:CreateTexture()
end
for _, key in ipairs({ "Border", "BorderShadow", "BorderSheen", "TrainableShadow", "TrainableBackplate", "FxModelScene", "IconMask", "LevelLinkIconCover", "ClickBindingIconCover", "Cooldown", "Arrow" }) do
	outfit.Button[key] = false
end
outfit.Button.ActionBarHighlight.Anim = button.ActionBarHighlight.Anim
borderOn = nil
outfit:ApplyBorderArt()
check(borderOn == outfit.Button and #glows == 4, "an outfit icon gets the border and glows too")
check(not glows[4]:IsShown(), "and does not pulse")

-- Our fakes would hide a name Blizzard changed, and hooking a missing function
-- is an error in game. Checked where Blizzard's code is at hand.
local root = G.os.getenv("KKUI_BLIZZARD_CODE") or "../../../BlizzardInterfaceCode/Interface/AddOns"
local function Defines(path, names)
	local file = G.io.open(root .. path, "rb")
	if not file then
		return
	end
	local text = file:read("*a")
	file:close()
	for _, name in ipairs(names) do
		check(text:find("function " .. name .. "(", 1, true) ~= nil, "Blizzard still has " .. name)
	end
end
local ours = {}
local code = assert(G.io.open("Modules/Skins/SpellBook.lua", "rb"))
local hooks = code:read("*a"):match("local HOOKS = (%b{})")
code:close()
for name in hooks:gmatch("(%w+) =") do
	ours[#ours + 1] = "SpellBookItemMixin:" .. name
	check(env.SpellBookItemMixin[name] ~= nil, "the fake covers " .. name)
end
check(#ours == 5, "every hooked method is checked")
Defines("/Blizzard_PlayerSpells/SpellBook/Blizzard_SpellBookItem.lua", ours)
Defines("/Blizzard_Flyout/Flyout.lua", {
	"FlyoutButtonMixin:UpdateArrowShown",
	"FlyoutButtonMixin:UpdateArrowPosition",
	"FlyoutButtonMixin:UpdateArrowRotation",
	"FlyoutButtonMixin:UpdateArrowTexture",
	"FlyoutButtonMixin:GetArrowRotation",
	"FlyoutButtonMixin:GetPopupDirection",
	"FlyoutButtonMixin:IsPopupOpen",
	"FlyoutButtonMixin:HasPopup",
})

-- The flyout's own buttons.
check(flyout.Background:GetAlpha() == 0, "the stock backing strip is hidden")
inCombat = true
flyout:UpdateLayout()
check(auxStyled == 0 and deferred ~= nil, "a flyout first opened in combat waits")
inCombat = false
deferred()
flyout:UpdateLayout()
check(auxStyled == 1 and popupUnmasked == 1, "its buttons are styled once")
check(#sandbox.errors == 0, "no errors")
