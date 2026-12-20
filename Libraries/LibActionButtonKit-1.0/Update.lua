--[[-----------------------------------------------------------------------------
	LibActionButtonKit-1.0
	File: Update.lua

	Everything the buttons draw. One function per concern, each taking a button
	and reading its slot from the library's own data. Refresh runs them all.

	Secret values (12.x): cooldown and usable results can be secret while the
	game restricts them. They are never compared or used in arithmetic here.
	Cooldowns go through duration objects when the client has them, and a secret
	usable flag is handed to SetVertexColorFromBoolean, which accepts secrets.
-----------------------------------------------------------------------------]]

local Kit = LibStub("LibActionButtonKit-1.0")
if Kit.Update then
	return
end

local pairs, type, next, setmetatable = pairs, type, next, setmetatable
local GetBindingKey, GetBindingText = GetBindingKey, GetBindingText
local GetCVarBool = GetCVarBool
local CreateColor = CreateColor
local C_Timer = C_Timer

local Update = {}
Kit.Update = Update

local api = Kit.api
local features = Kit.features
local data = Kit.data

local issecretvalue = _G.issecretvalue or function()
	return false
end

local RANGE_INDICATOR = _G.RANGE_INDICATOR or "●"
local FLASH_TIME = _G.ATTACK_BUTTON_FLASH_TIME or 0.4
local MAX_COUNT = 9999

local function SlotOf(button)
	local buttonData = data[button]
	return buttonData and buttonData.slot, buttonData
end

local function HasActionAt(slot)
	return slot and api.HasAction(slot)
end

-- Consumables and stackables show a count and never a macro name.
local function IsStackAction(slot)
	return (api.IsConsumableAction and api.IsConsumableAction(slot))
		or (api.IsStackableAction and api.IsStackableAction(slot))
end

-- ---------------------------------------------------------------------------
-- Icon and visibility
-- ---------------------------------------------------------------------------

-- Empty slots show while dragging, or always with showGrid.
local dragging = false

function Update.Visibility(button)
	local slot, buttonData = SlotOf(button)
	if not buttonData then
		return
	end
	local shown = HasActionAt(slot) or buttonData.options.showGrid or dragging
	button:SetAlpha(shown and 1 or 0)
end

function Update.SetDragging(state)
	dragging = state
	for button in pairs(data) do
		Update.Visibility(button)
	end
end

function Update.Icon(button)
	local slot = SlotOf(button)
	local texture = HasActionAt(slot) and api.GetActionTexture(slot)
	if texture then
		button.icon:SetTexture(texture)
		button.icon:Show()
	else
		button.icon:Hide()
	end
end

-- ---------------------------------------------------------------------------
-- Cooldowns
-- ---------------------------------------------------------------------------

-- Classic style values, from a function that returns either a table (12.x
-- C_ActionBar) or the four loose values (older globals).
local function CooldownValues(slot)
	local start, duration, enabled, modRate = api.GetActionCooldown(slot)
	if type(start) == "table" then
		local info = start
		return info.startTime, info.duration, info.isEnabled, info.modRate
	end
	return start, duration, enabled, modRate
end

local function ClearAll(button)
	button.cooldown:Clear()
	button.chargeCooldown:Clear()
	button.lossOfControlCooldown:Clear()
end

local function CooldownFromDurations(button, slot)
	local duration = api.GetActionCooldownDuration(slot)
	if duration then
		button.cooldown:SetCooldownFromDurationObject(duration)
	else
		button.cooldown:Clear()
	end
	local charge = api.GetActionChargeDuration and api.GetActionChargeDuration(slot)
	if charge then
		button.chargeCooldown:SetCooldownFromDurationObject(charge)
	else
		button.chargeCooldown:Clear()
	end
end

local function CooldownFromValues(button, slot)
	local start, duration, enabled, modRate = CooldownValues(slot)
	if start and duration and enabled ~= false and enabled ~= 0 and duration > 0 then
		button.cooldown:SetCooldown(start, duration, modRate)
	else
		button.cooldown:Clear()
	end

	if api.GetActionCharges then
		local charges, maxCharges, chargeStart, chargeDuration, chargeRate = api.GetActionCharges(slot)
		if type(charges) == "table" then
			local info = charges
			charges, maxCharges = info.currentCharges, info.maxCharges
			chargeStart, chargeDuration, chargeRate = info.cooldownStartTime, info.cooldownDuration, info.chargeModRate
		end
		if charges and maxCharges and maxCharges > 1 and charges < maxCharges and chargeDuration and chargeDuration > 0 then
			button.chargeCooldown:SetCooldown(chargeStart, chargeDuration, chargeRate)
		else
			button.chargeCooldown:Clear()
		end
	end
end

-- 12.x: a duration object, which may hold secret values. Older clients: plain
-- start and duration. info is the 12.x table, whose isActive is never secret, so
-- without a stun or silence the duration is not asked for.
local function LossOfControl(button, slot, info, start, duration)
	local loc = button.lossOfControlCooldown
	if info and info.isActive == false then
		loc:Clear()
		return
	end
	if api.GetActionLossOfControlCooldownDuration and loc.SetCooldownFromDurationObject then
		local object = api.GetActionLossOfControlCooldownDuration(slot)
		if object then
			loc:SetCooldownFromDurationObject(object)
		else
			loc:Clear()
		end
		return
	end
	if not info and start and duration and duration > 0 then
		loc:SetCooldown(start, duration)
	else
		loc:Clear()
	end
end

function Update.Cooldown(button)
	local slot = SlotOf(button)
	if not HasActionAt(slot) then
		ClearAll(button)
		return
	end
	local info, start, duration
	if api.GetActionLossOfControlCooldownInfo then
		start, duration = api.GetActionLossOfControlCooldownInfo(slot)
		if type(start) == "table" then
			info = start
		end
	end
	-- While a stun or silence outlasts the action's own cooldown, the game shows
	-- only the loss of control swipe in its place. shouldReplaceNormalCooldown is
	-- never secret, so this test is safe in combat. Loose-value clients have no
	-- such flag.
	if info and info.shouldReplaceNormalCooldown == true then
		button.cooldown:Clear()
		button.chargeCooldown:Clear()
	elseif features.durationObjects and button.cooldown.SetCooldownFromDurationObject then
		CooldownFromDurations(button, slot)
	else
		CooldownFromValues(button, slot)
	end
	LossOfControl(button, slot, info, start, duration)
end

-- Countdown numbers on the main cooldown, set the way the game's
-- ActionButton_UpdateCooldownNumberHidden does. The game sets this on every
-- button itself, so the widget's own default is never relied on.
function Update.CountdownNumbers(button)
	local _, buttonData = SlotOf(button)
	local show = buttonData.options.countdownNumbers
	if show == nil then
		show = GetCVarBool("countdownForCooldowns")
	end
	button.cooldown:SetHideCountdownNumbers(not show)
end

-- ---------------------------------------------------------------------------
-- Text
-- ---------------------------------------------------------------------------

function Update.Count(button)
	local slot, buttonData = SlotOf(button)
	local count = button.Count
	if not buttonData.options.showCount or not HasActionAt(slot) then
		count:SetText("")
		return
	end
	if api.GetActionDisplayCount then
		-- Already formatted by the game, and may be secret. SetText takes both.
		count:SetText(api.GetActionDisplayCount(slot, MAX_COUNT))
		return
	end
	local reagentCount = api.IsItemAction and not api.IsItemAction(slot) and (api.GetActionCount(slot) or 0) > 0
	if IsStackAction(slot) or reagentCount then
		local value = api.GetActionCount(slot)
		count:SetText(value > MAX_COUNT and "*" or value)
		return
	end
	local charges, maxCharges = api.GetActionCharges and api.GetActionCharges(slot)
	if type(charges) == "table" then
		charges, maxCharges = charges.currentCharges, charges.maxCharges
	end
	count:SetText((maxCharges and maxCharges > 1) and charges or "")
end

-- The first count characters of text. Counted in UTF-8 characters, so a name in
-- another alphabet is never cut through the middle of a letter.
local function FirstChars(text, count)
	local stop = 0
	for _ = 1, count do
		local _, finish = text:find("[%z\1-\127\194-\244][\128-\191]*", stop + 1)
		if not finish then
			return text
		end
		stop = finish
	end
	return text:sub(1, stop)
end

function Update.Text(button)
	local slot, buttonData = SlotOf(button)
	local options = buttonData.options
	local text = ""
	if options.showMacroName and HasActionAt(slot) then
		if not IsStackAction(slot) then
			text = api.GetActionText(slot) or ""
		end
	end
	-- A long name cut by the font string shows one letter and an ellipsis on a
	-- small button. Cut to a fixed length instead, and leave a secret value whole.
	local name = button.Name
	local length = options.macroNameLength
	-- The secret test comes first, since comparing a secret with "" throws.
	if not length or issecretvalue(text) or text == "" then
		name:SetText(text)
		return
	end
	text = FirstChars(text, length)
	name:SetText(text)

	-- The length is a most, not a promise. The text can render larger than the
	-- size the host set (the client scales some fonts with its text size
	-- setting), so letters are dropped until it fits rather than letting the
	-- font string end it in an ellipsis. Skipped until the button has a width.
	local width = name:GetWidth()
	local measure = name.GetUnboundedStringWidth
	if not measure or not width or width <= 0 then
		return
	end
	while length > 1 and measure(name) > width do
		length = length - 1
		text = FirstChars(text, length)
		name:SetText(text)
	end
end

function Update.HotKey(button)
	local _, buttonData = SlotOf(button)
	local options = buttonData.options
	local hotkey = button.HotKey
	local key = options.bindingName and GetBindingKey(options.bindingName)
	if key and options.showHotKey then
		hotkey:SetText(GetBindingText(key, true))
		hotkey:Show()
	elseif options.rangeTint == "hotkey" then
		-- No key, so the range dot stands in, shown only when out of range.
		hotkey:SetText(RANGE_INDICATOR)
		hotkey:SetShown(buttonData.inRange == false)
	else
		hotkey:SetText("")
		hotkey:Hide()
	end
end

-- ---------------------------------------------------------------------------
-- Tint: usable, power and range
-- ---------------------------------------------------------------------------

-- Color objects by the host's rgb table. Weak keys, because a host may build new
-- option tables on every settings change and the old ones must be free to go.
local colorCache = setmetatable({}, { __mode = "k" })
local function AsColor(rgb)
	local color = colorCache[rgb]
	if not color then
		color = CreateColor(rgb[1], rgb[2], rgb[3])
		colorCache[rgb] = color
	end
	return color
end
local WHITE = CreateColor(1, 1, 1)

-- One place decides the icon colour, so range and usable never fight. Out of
-- range wins over everything when rangeTint is "icon".
function Update.Tint(button)
	local slot, buttonData = SlotOf(button)
	local options = buttonData.options
	local colors = options.colors
	local icon = button.icon
	local hasAction = HasActionAt(slot)

	-- The key is settled before anything returns, so a slot that was emptied or an
	-- option that changed never leaves it red.
	local hotkey = button.HotKey
	if hasAction and options.rangeTint == "hotkey" and buttonData.inRange == false then
		local rgb = colors.range
		hotkey:SetVertexColor(rgb[1], rgb[2], rgb[3])
		buttonData.keyTinted = true
	elseif options.rangeTint == "hotkey" then
		hotkey:SetVertexColor(1, 1, 1)
		buttonData.keyTinted = true
	elseif buttonData.keyTinted then
		-- The grey the game gives a key.
		local color = ACTIONBAR_HOTKEY_FONT_COLOR
		if color then
			hotkey:SetVertexColor(color:GetRGB())
		else
			hotkey:SetVertexColor(1, 1, 1)
		end
		buttonData.keyTinted = nil
	end
	if not hasAction then
		return
	end

	if options.rangeTint == "icon" and buttonData.inRange == false then
		local rgb = colors.range
		icon:SetVertexColor(rgb[1], rgb[2], rgb[3])
		return
	end

	local usable, noMana = buttonData.usable, buttonData.noMana
	if usable == nil then
		usable, noMana = api.IsUsableAction(slot)
	end

	if issecretvalue(usable) or issecretvalue(noMana) then
		if icon.SetVertexColorFromBoolean then
			icon:SetVertexColorFromBoolean(usable, WHITE, AsColor(colors.unusable))
		end
		return
	end

	if usable then
		icon:SetVertexColor(1, 1, 1)
	elseif noMana then
		local rgb = colors.mana
		icon:SetVertexColor(rgb[1], rgb[2], rgb[3])
	else
		local rgb = colors.unusable
		icon:SetVertexColor(rgb[1], rgb[2], rgb[3])
	end
end

-- Level link (party sync) locks actions above the synced level. The game greys
-- the icon and shows a padlock, and asks again on every usable update, since
-- the lock has no event of its own. The library owns the icon's desaturation.
-- A secret answer cannot be tested, so it counts as unlocked.
function Update.LevelLink(button)
	local slot = SlotOf(button)
	local locked = false
	if features.levelLink and HasActionAt(slot) then
		local answer = api.IsActionLocked(slot)
		if not issecretvalue(answer) then
			locked = answer and true or false
		end
	end
	button.icon:SetDesaturated(locked)
	button.LevelLinkLock:SetShown(locked)
end

-- From ACTION_USABLE_CHANGED (values given) or a full refresh (values nil, so
-- the game is asked).
function Update.Usable(button, usable, noMana)
	local _, buttonData = SlotOf(button)
	buttonData.usable, buttonData.noMana = usable, noMana
	Update.Tint(button)
	Update.LevelLink(button)
end

-- inRange: true, false, or nil for an action without a range.
function Update.Range(button, inRange)
	local _, buttonData = SlotOf(button)
	if buttonData.inRange == inRange then
		return
	end
	buttonData.inRange = inRange
	if buttonData.options.rangeTint == "hotkey" then
		-- The range dot shows or hides with the answer.
		Update.HotKey(button)
	end
	Update.Tint(button)
end

-- ---------------------------------------------------------------------------
-- State
-- ---------------------------------------------------------------------------

-- A pet ability that can autocast is never marked as in use, as on the game's own
-- buttons. A click flips
-- a check button by itself, so the mark is compared with what the button shows
-- and not with the last value set here.
function Update.Checked(button)
	local slot = SlotOf(button)
	local checked = false
	if HasActionAt(slot) and (api.IsCurrentAction(slot) or api.IsAutoRepeatAction(slot)) then
		checked = not (api.IsAutoCastPetAction and api.IsAutoCastPetAction(slot))
	end
	if button:GetChecked() ~= checked then
		button:SetChecked(checked)
	end
end

function Update.Equipped(button)
	local slot = SlotOf(button)
	button.Border:SetShown(HasActionAt(slot) and api.IsEquippedAction(slot) and true or false)
end

-- Attack and auto repeat flash. One shared ticker runs only while something is
-- flashing.
local flashing = {}
local flashTicker
local flashOn = false

local function FlashTick()
	flashOn = not flashOn
	for button in pairs(flashing) do
		button.Flash:SetShown(flashOn)
	end
end

-- Whether auto attack and auto repeat are running, as the last start or stop
-- event said. The action API can still report the old state while those events
-- are dispatched, which left the flash running after a stop. The game's own
-- buttons trust the events the same way. nil means no event yet, so the API is
-- asked instead.
Kit.attackOn = nil
Kit.repeatOn = nil

function Update.Flash(button)
	local slot = SlotOf(button)
	local should = false
	if HasActionAt(slot) then
		local attacking = Kit.attackOn
		if attacking == nil then
			attacking = api.IsCurrentAction(slot)
		end
		-- The stop event only turns the flash off. A start says nothing about
		-- which slot repeats, so the slot's own answer decides then.
		local repeating = api.IsAutoRepeatAction(slot)
		if Kit.repeatOn == false then
			repeating = false
		end
		should = (api.IsAttackAction(slot) and attacking) or repeating
	end
	if should then
		flashing[button] = true
		if not flashTicker then
			flashTicker = C_Timer.NewTicker(FLASH_TIME, FlashTick)
		end
	else
		flashing[button] = nil
		button.Flash:Hide()
		if flashTicker and not next(flashing) then
			flashTicker:Cancel()
			flashTicker = nil
		end
	end
end

-- ---------------------------------------------------------------------------
-- Proc glow
-- ---------------------------------------------------------------------------

local IsSpellOverlayed = C_SpellActivationOverlay.IsSpellOverlayed

local FlyoutHasSpell = (C_Flyout and C_Flyout.FlyoutHasSpell) or _G.FlyoutHasSpell

-- The spell an action casts, for matching proc events. For a macro that casts a
-- spell, GetActionInfo already returns that spell's id with subType "spell", the
-- same value the game's own buttons compare against.
local function SpellOf(slot)
	local actionType, id, subType = api.GetActionInfo(slot)
	if actionType == "spell" then
		return id
	elseif actionType == "macro" and subType == "spell" then
		return id
	end
end

-- A flyout glows when any spell inside it procs, as the game's own buttons do.
local function FlyoutProcs(slot, spellID)
	local actionType, id = api.GetActionInfo(slot)
	return actionType == "flyout" and FlyoutHasSpell and FlyoutHasSpell(id, spellID) and true or false
end

-- The library does not draw a glow. It tracks the state and fires GlowShown and
-- GlowHidden so the host draws it in its own style. Called with spellID and
-- shown from the proc events, or with nothing on refresh to sync the state.
function Update.Glow(button, spellID, shown)
	local slot, buttonData = SlotOf(button)
	local actionSpell = HasActionAt(slot) and SpellOf(slot)
	local glowing
	if spellID then
		if actionSpell ~= spellID and not (HasActionAt(slot) and FlyoutProcs(slot, spellID)) then
			return
		end
		glowing = shown
	else
		glowing = actionSpell and IsSpellOverlayed and IsSpellOverlayed(actionSpell) or false
	end
	glowing = glowing and true or false
	if buttonData.glowing ~= glowing then
		buttonData.glowing = glowing
		Kit:Fire(glowing and "GlowShown" or "GlowHidden", button)
	end
end

-- ---------------------------------------------------------------------------
-- Flyout arrow
-- ---------------------------------------------------------------------------

-- Edge, offset and turn for each direction the bar's flyouts open. The turn is
-- from pointing up, and the art's own baseTurn (set in Button.lua) is added on.
-- The arrow is centred on the edge so it sits half over the border.
local ARROW = {
	UP = { "TOP", 0, 0, 0 },
	DOWN = { "BOTTOM", 0, 0, math.pi },
	LEFT = { "LEFT", 0, 0, math.pi / 2 },
	RIGHT = { "RIGHT", 0, 0, -math.pi / 2 },
}

function Update.FlyoutArrow(button)
	local slot, buttonData = SlotOf(button)
	local arrow = button.FlyoutArrow
	local isFlyout = HasActionAt(slot) and api.GetActionInfo(slot) == "flyout"
	if not isFlyout then
		arrow:Hide()
		return
	end
	local place = ARROW[buttonData.bar:GetAttribute("kit-flyoutdir") or "UP"] or ARROW.UP
	arrow:ClearAllPoints()
	arrow:SetPoint("CENTER", button, place[1], place[2], place[3])
	arrow:SetRotation(place[4] + (arrow.baseTurn or 0))
	arrow:Show()
end

-- ---------------------------------------------------------------------------
-- Cast visuals
-- ---------------------------------------------------------------------------

-- The library draws no cast visuals either. It works out which buttons hold the
-- spell the player is casting and fires:
--   CastStarted(button, kind, duration)  kind is "cast" or "channel". duration
--       is the client's duration object for it, nil on clients without one.
--   CastStopped(button, finished)  finished is true when it completed.
--   CastInterrupted(button)
--   ReticleShown(button), ReticleHidden(button)  a ground targeted spell from
--       this button is waiting for its target.
-- The duration object goes straight into StatusBar:SetTimerDuration, so a host
-- draws the fill without ever reading a time, which also keeps it safe should
-- cast times turn secret.

local select = select
local UnitCastingInfo, UnitChannelInfo = UnitCastingInfo, UnitChannelInfo
local UnitCastingDuration, UnitChannelDuration = UnitCastingDuration, UnitChannelDuration

-- The spell a button casts: its spell, its macro's spell, or its item's spell,
-- the same match the game's own buttons make.
local function CastSpellOf(slot)
	if not HasActionAt(slot) then
		return nil
	end
	local actionType, id, subType = api.GetActionInfo(slot)
	if actionType == "spell" or (actionType == "macro" and subType == "spell") then
		return id
	elseif actionType == "item" and api.GetSpell then
		return api.GetSpell(slot)
	end
end

-- A secret value cannot be compared, so a secret on either side is no match.
local function Same(a, b)
	return a ~= nil and b ~= nil and not issecretvalue(a) and not issecretvalue(b) and a == b
end

local function SetReticle(button, buttonData, spellID)
	local shown = spellID ~= nil
	if (buttonData.reticleSpell ~= nil) ~= shown then
		Kit:Fire(shown and "ReticleShown" or "ReticleHidden", button)
	end
	buttonData.reticleSpell = spellID
end

local function BeginCast(button, buttonData, kind, spellID)
	SetReticle(button, buttonData, nil)
	local duration
	if kind == "channel" then
		duration = UnitChannelDuration and UnitChannelDuration("player")
	else
		duration = UnitCastingDuration and UnitCastingDuration("player")
	end
	buttonData.castKind, buttonData.castSpell = kind, spellID
	Kit:Fire("CastStarted", button, kind, duration)
end

local function EndCast(button, buttonData, finished)
	if buttonData.castKind then
		buttonData.castKind, buttonData.castSpell = nil, nil
		Kit:Fire("CastStopped", button, finished)
	end
end

-- From the cast events. what is one of start, channel, succeeded,
-- channelstop, stop, interrupted, reticle, reticleclear.
function Update.CastEvent(button, what, spellID)
	local slot, buttonData = SlotOf(button)
	if not buttonData then
		return
	end
	if what == "start" or what == "channel" or what == "reticle" then
		if not Same(CastSpellOf(slot), spellID) then
			return
		end
		if what == "reticle" then
			SetReticle(button, buttonData, spellID)
		else
			BeginCast(button, buttonData, what == "channel" and "channel" or "cast", spellID)
		end
		return
	end

	-- Every ending clears a waiting reticle for that spell.
	if Same(buttonData.reticleSpell, spellID) then
		SetReticle(button, buttonData, nil)
	end
	-- Endings match the spell the button started with, so a button whose action
	-- changed mid cast still closes its own visual.
	local own = Same(buttonData.castSpell, spellID)
	if what == "succeeded" then
		if own and buttonData.castKind == "cast" then
			EndCast(button, buttonData, true)
		end
	elseif what == "channelstop" then
		if own and buttonData.castKind == "channel" then
			EndCast(button, buttonData, true)
		end
	elseif what == "stop" then
		if own then
			EndCast(button, buttonData, false)
		end
	elseif what == "interrupted" then
		if own then
			EndCast(button, buttonData, false)
		end
		if own or Same(CastSpellOf(slot), spellID) then
			Kit:Fire("CastInterrupted", button)
		end
	end
end

-- On refresh, so a button that pages to a spell mid cast picks the visual up
-- and one that pages away drops it, as the game's own buttons do.
function Update.Cast(button)
	local slot, buttonData = SlotOf(button)
	local spell = CastSpellOf(slot)
	local kind
	if spell then
		if Same(spell, select(8, UnitChannelInfo("player"))) then
			kind = "channel"
		elseif Same(spell, select(9, UnitCastingInfo("player"))) then
			kind = "cast"
		end
	end
	if kind then
		if buttonData.castKind ~= kind or not Same(buttonData.castSpell, spell) then
			BeginCast(button, buttonData, kind, spell)
		end
	else
		EndCast(button, buttonData, false)
	end
end

-- ---------------------------------------------------------------------------
-- Everything
-- ---------------------------------------------------------------------------

function Update.Refresh(button)
	if not data[button] then
		return
	end
	Update.Icon(button)
	Update.Visibility(button)
	Update.Cooldown(button)
	Update.CountdownNumbers(button)
	Update.Count(button)
	Update.Text(button)
	Update.HotKey(button)
	Update.Usable(button)
	Update.Checked(button)
	Update.Flash(button)
	Update.Equipped(button)
	Update.Glow(button)
	Update.Cast(button)
	Update.FlyoutArrow(button)
	Kit:Fire("ButtonUpdated", button)
end

-- Redraw every button, for hosts after a settings change.
function Kit:RefreshAll()
	for button in pairs(data) do
		Update.Refresh(button)
	end
end
