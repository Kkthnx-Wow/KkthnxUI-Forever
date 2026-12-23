--[[-----------------------------------------------------------------------------
	Library: LibActionButtonKit-1.0
	File: Secure.lua
	Purpose:
		Everything that decides what a click or a drag does.

		Paging follows Blizzard's CalculateAction
		(Blizzard_FrameXML/SecureTemplates.lua): a button's slot is ID +
		(actionpage - 1) * 12, with actionpage read from its parent because of
		useparent-actionpage. The bar's state snippet sets actionpage in
		restricted code, which works in combat. Addon code never computes the
		slot a click uses.

		Drag snippets run in restricted code too (Wrapped_Drag in
		Blizzard_RestrictedAddOnEnvironment/SecureHandlers.lua). One that
		returns "action", slot makes the game call PickupAction on that slot,
		which also places what the cursor holds. Restricted code cannot read
		CVars, so the action bar lock is copied onto each button as
		"kit-locked", out of combat.

		The secure template's OnClick cannot tell keys from the mouse, so with
		"cast on key press" on, the press that starts a drag would cast. Hosts
		bind keys with the virtual mouse button "Keybind"
		(SetOverrideBindingClick(owner, false, key, buttonName, "Keybind")),
		and a snippet sets useOnKeyDown per press: the key down setting for
		"Keybind", always release for the mouse. A drag never sends the
		release to the button. Blizzard's own buttons behave the same
		(isSecureMousePress in SecureActionButton_OnClick).
-----------------------------------------------------------------------------]]

local Kit = LibStub("LibActionButtonKit-1.0")
if Kit.Secure then
	return
end

local format, pairs, tonumber = format, pairs, tonumber
local CreateFrame = CreateFrame
local RegisterStateDriver = RegisterStateDriver
local UnregisterStateDriver = UnregisterStateDriver
local SecureCmdOptionParse = SecureCmdOptionParse
local SecureHandlerWrapScript = SecureHandlerWrapScript
local SecureHandlerSetFrameRef = SecureHandlerSetFrameRef
-- The global of the same name is only a Lua wrapper around this one.
local GetCVarBool = C_CVar.GetCVarBool

local Secure = {}
Kit.Secure = Secure

-- Restricted code

-- On every page change. newstate is what the driver conditions picked, a page
-- number as text. The actions under the buttons change, so an open flyout
-- closes.
local PAGE_SNIPPET = [[
	local page = tonumber(newstate)
	if page and page > 0 then
		self:SetAttribute("actionpage", page)
		local flyout = self:GetFrameRef("kit-flyout")
		if flyout and flyout:IsShown() then
			flyout:Hide()
		end
	end
]]

-- The formula CalculateAction uses. %d is the number of slots on a page.
local SLOT_SNIPPET = [[
	local page = tonumber(self:GetParent():GetAttribute("actionpage"))
	local slot = page and (self:GetID() + (page - 1) * %d)
]]

-- Picking an action up. A locked bar only gives one up with the pickup modifier
-- held (shift by default), like the stock bars. Returning false does nothing.
local DRAG_START_SNIPPET = format(SLOT_SNIPPET, Kit.SLOTS_PER_PAGE) .. [[
	if not slot or not HasAction(slot) then
		return false
	end
	if self:GetAttribute("kit-locked") and not IsModifiedClick("PICKUPACTION") then
		return false
	end
	return "action", slot
]]

-- Dropping onto a button. kind is what the cursor holds. PickupAction on the
-- slot places it and picks up whatever was there, so slots swap.
local RECEIVE_DRAG_SNIPPET = format(SLOT_SNIPPET, Kit.SLOTS_PER_PAGE) .. [[
	if not slot or not kind then
		return false
	end
	return "action", slot
]]

-- Before every click. Decides, for this press only, whether the action fires on
-- the press or the release. "kit-keydown" is the host's choice (true, false, or
-- unset to follow the game setting copied into "kit-cvarkeydown").
local CLICK_SNIPPET = [[
	if button == "Keybind" then
		local keyDown = self:GetAttribute("kit-keydown")
		if keyDown == nil then
			keyDown = self:GetAttribute("kit-cvarkeydown")
		end
		self:SetAttribute("useOnKeyDown", keyDown and true or false)
		-- From here on it is a left click, or a macro with [btn:1] would do nothing
		-- on a key press.
		return "LeftButton"
	else
		self:SetAttribute("useOnKeyDown", false)
	end
]]

-- Bars

-- The hook only reads: restricted code has already set the attribute. Called
-- once per bar from CreateButton, out of combat.
function Secure.WatchBar(bar)
	SecureHandlerSetFrameRef(bar, "kit-flyout", Kit.Flyout.frame)
	bar:HookScript("OnAttributeChanged", function(self, name)
		if name == "actionpage" then
			Kit.Events.ResolveBar(self)
		end
	end)
end

-- Pages a bar from macro conditions, for example "[bonusbar:1] 7; [bar:2] 2;
-- 1". Every result must be a page number. Queued while in combat.
function Kit:SetPaging(bar, conditions)
	Kit:RunOutOfCombat(bar, function()
		bar:SetAttribute("_onstate-page", PAGE_SNIPPET)
		RegisterStateDriver(bar, "page", conditions)
		-- The driver only writes on a change, so set the page it would pick
		-- now.
		local page = tonumber((SecureCmdOptionParse(conditions)))
		bar:SetAttribute("actionpage", page or 1)
	end)
end

function Kit:SetFixedPage(bar, page)
	Kit:RunOutOfCombat(bar, function()
		UnregisterStateDriver(bar, "page")
		bar:SetAttribute("actionpage", page)
	end)
end

-- Buttons

-- By the attribute each setting is copied into.
local SETTINGS = {
	["kit-locked"] = "lockActionBars",
	["kit-cvarkeydown"] = "ActionButtonUseKeyDown",
}

local function CopySettings(button)
	for attribute, cvar in pairs(SETTINGS) do
		button:SetAttribute(attribute, GetCVarBool(cvar) and true or false)
	end
end

-- A host's own secure buttons that take their clicks the same way.
local hostButtons = {}

-- Gives a secure button of the host the same clicks: a key bound with the
-- "Keybind" mouse button follows the key down setting, a mouse click acts on
-- the release. header must be a protected frame. Out of combat only.
function Kit:SetupClicks(button, header)
	if hostButtons[button] then
		return
	end
	hostButtons[button] = true
	button:RegisterForClicks("AnyUp", "AnyDown")
	SecureHandlerWrapScript(button, "OnClick", header, CLICK_SNIPPET)
	CopySettings(button)
end

-- Called once per button from CreateButton, out of combat.
function Secure.SetupButton(button)
	local bar = Kit.data[button].bar
	SecureHandlerWrapScript(button, "OnClick", bar, CLICK_SNIPPET)
	SecureHandlerWrapScript(button, "OnDragStart", bar, DRAG_START_SNIPPET)
	SecureHandlerWrapScript(button, "OnReceiveDrag", bar, RECEIVE_DRAG_SNIPPET)
	CopySettings(button)
end

-- Whether a key press fires the action on the press (true), the release
-- (false), or as the game setting says (nil). Mouse clicks always fire on the
-- release. Queued while in combat.
function Kit:SetKeyDown(button, value)
	Kit:RunOutOfCombat(button, function()
		button:SetAttribute("kit-keydown", value)
	end)
end

-- The setting's name in CVAR_UPDATE: the CVar on newer clients, an old text key
-- on some older ones. A change made in combat lands once combat ends.
local WATCHED = {
	lockActionBars = true,
	LOCK_ACTIONBAR_TEXT = true,
	ActionButtonUseKeyDown = true,
	ACTION_BUTTON_USE_KEY_DOWN = true,
}

local settingsWatcher = CreateFrame("Frame")
settingsWatcher:RegisterEvent("CVAR_UPDATE")
settingsWatcher:SetScript("OnEvent", function(_, _, name)
	if not WATCHED[name] then
		return
	end
	Kit:RunOutOfCombat("kit-settings", function()
		for button in pairs(Kit.data) do
			CopySettings(button)
		end
		for button in pairs(hostButtons) do
			CopySettings(button)
		end
	end)
end)
