--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/ActionBars/Bars.lua
	Purpose:
		Bar creation, grid layout, paging and mouseover fade. Each bar spawns its
		12 library buttons once, and UpdateBar shows the configured count, so
		count and size can change without recreating secure frames.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:GetModule("ActionBars")

local ceil = math.ceil
local floor = math.floor
local format = string.format
local select = select
local InCombatLockdown = InCombatLockdown
local ClearOverrideBindings = ClearOverrideBindings
local SetOverrideBindingClick = SetOverrideBindingClick
local GetBindingKey = GetBindingKey

-- Mirrors Blizzard's own paging. Its order is a vehicle or override bar, a
-- temporary shapeshift bar, the page chosen by hand, then the bonus bar of a
-- form or stance, which applies on page 1 alone.
-- Many forms and stances have no bonus bar, and paging to one would leave the
-- bar empty. This table holds the known ones, and LearnBonusBars keeps any other
-- the game reports.
local STARTING_BONUS_PAGES = {
	DRUID = { [1] = 7, [3] = 9, [4] = 10 },
	ROGUE = { [1] = 7 },
	-- Battle, Defensive, Berserker. Battle Stance read live as offset 1, page 7.
	-- Learning only runs out of combat, so without these a first stance change in
	-- a fight would stay on page 1.
	WARRIOR = { [1] = 7, [2] = 8, [3] = 9 },
}

local function BonusPages()
	local pages = {}
	for offset, page in pairs(STARTING_BONUS_PAGES[K.Class] or {}) do
		pages[offset] = page
	end
	-- What the game has reported for this class, on top of the starting table.
	local learned = K.DB and K.DB.bonusBarPages and K.DB.bonusBarPages[K.Class]
	if learned then
		for offset, page in pairs(learned) do
			pages[offset] = page
		end
	end
	return pages
end

local function GetPageDriver()
	local override = C_ActionBar.GetOverrideBarIndex()
	local vehicle = C_ActionBar.GetVehicleBarIndex()
	local shapeshift = C_ActionBar.GetTempShapeshiftBarIndex()

	local parts = {
		format("[overridebar] %d", override),
		format("[vehicleui][possessbar] %d", vehicle),
		format("[shapeshift] %d", shapeshift),
	}
	for page = 2, 6 do
		parts[#parts + 1] = format("[bar:%d] %d", page, page)
	end

	local pages = BonusPages()
	local offsets = {}
	for offset in pairs(pages) do
		offsets[#offsets + 1] = offset
	end
	table.sort(offsets)
	for _, offset in ipairs(offsets) do
		-- Prowl and plain cat form share a page, so one clause covers both.
		parts[#parts + 1] = format("[bonusbar:%d] %d", offset, pages[offset])
	end

	parts[#parts + 1] = "1"
	return table.concat(parts, "; ")
end

local MAX_BUTTONS = 12

function Module:CreateBar(def)
	local cfg = C.ActionBar[def.key]
	if not cfg or not cfg.Enable then
		return
	end

	local barName = "KKUI_ActionBar_" .. def.key
	local bar = CreateFrame("Frame", barName, UIParent, "SecureHandlerStateTemplate")
	bar.key = def.key
	bar.bindName = def.bindName
	bar.buttons = {}

	for i = 1, MAX_BUTTONS do
		local options = self:GetButtonOptions(def.key, def.bindName and (def.bindName .. i))
		local button = self.Kit:CreateButton(bar, i, format("%sButton%d", barName, i), options)
		self:StyleButton(button)
		bar.buttons[i] = button
	end

	self.bars[def.key] = bar
	return bar
end

-- Layout

-- The "cast on key press" choice for our buttons. nil ("Default") leaves it to
-- the game's own setting. An older boolean in a saved profile still counts.
function Module:GetKeyDownSetting()
	local value = C.ActionBar.KeyDown
	if value == "Press" or value == true then
		return true
	elseif value == "Release" or value == false then
		return false
	end
	return nil
end

-- The pet, stance, possess and totem bars reuse Blizzard's own buttons and the
-- aspect bar has its own spell buttons, so each has its own layout function.
local AUX_LAYOUT = { PetBar = "LayoutPetBar", StanceBar = "LayoutStanceBar", PossessBar = "LayoutPossessBar", AspectBar = "LayoutAspectBar", TotemBar = "LayoutTotemBar" }

-- Grid layout for every bar but the totem bar. `shown` is how many buttons are
-- in use, which decides the footprint, so a centered bar stays centered on what
-- is shown.
-- The bar hangs off its mover's top left corner, so the mover takes the new size
-- too, or a bar given a second row would grow off the bottom of the screen.
-- Moves protected buttons, so out of combat only.
function Module:LayoutAuxGrid(bar, cfg, shown)
	local size, space, perRow = cfg.Size, cfg.Space, cfg.PerRow
	shown = shown or #bar.buttons
	local rows = shown > 0 and ceil(shown / perRow) or 1
	local cols = shown > 0 and (shown < perRow and shown or perRow) or 1
	bar:SetSize(cols * size + (cols - 1) * space, rows * size + (rows - 1) * space)

	for i, button in ipairs(bar.buttons) do
		button:SetSize(size, size)
		local col = (i - 1) % perRow
		local row = floor((i - 1) / perRow)
		button:ClearAllPoints()
		button:SetPoint("TOPLEFT", bar, "TOPLEFT", col * (size + space), -row * (size + space))
	end
	self:SkinBar(bar, size)

	local mover = bar.KKUI_Mover
	if mover then
		mover:SetSize(bar:GetWidth(), bar:GetHeight())
	end
end

-- Hotkey text on the pet, stance, possess, aspect and totem bars. Alpha rather
-- than Hide, since the stock code shows and hides it itself.
function Module:ApplyAuxHotKeys(bar, cfg)
	local alpha = cfg.HotKey and 1 or 0
	for _, button in ipairs(bar.buttons) do
		local name = button:GetName()
		local hotkey = button.HotKey or (name and _G[name .. "HotKey"])
		if hotkey then
			hotkey:SetAlpha(alpha)
			self:ApplyHotKeyFont(hotkey)
		end
	end
end

-- Lays a bar out from its current options. In combat it waits for the fight to
-- end.
function Module:UpdateBar(key)
	local bar = self.bars[key]
	local cfg = C.ActionBar[key]
	if not bar or not cfg then
		return
	end
	if InCombatLockdown() then
		self:QueueCombatUpdate(key)
		return
	end

	local aux = AUX_LAYOUT[key]
	if aux then
		self[aux](self)
		self:ApplyAuxHotKeys(bar, cfg)
		self:SetupFade(bar, cfg)
		return
	end

	local count = cfg.Buttons
	self:LayoutAuxGrid(bar, cfg, count)

	local keyDown = self:GetKeyDownSetting()
	for i, button in ipairs(bar.buttons) do
		if i <= count then
			-- The matching Blizzard binding gives the hotkey text.
			self.Kit:SetOptions(button, self:GetButtonOptions(key, bar.bindName and (bar.bindName .. i)))
			self:ApplyButtonFonts(button)
			-- For key presses only. Mouse clicks always cast on release, so picking a
			-- spell up never casts it.
			self.Kit:SetKeyDown(button, keyDown)
			button:Show()
		else
			button:Hide()
		end
	end

	self.Kit:SetFlyoutDirection(bar, self:GetFlyoutDirection(bar, cfg))
	self:SetupFade(bar, cfg)
	if key == "Bar1" and self.SizeVehicleLeave then
		self:SizeVehicleLeave()
	end
	-- Only the button count changes which keys this bar holds. ReassignBindings
	-- records the count it bound, and one deferred by combat runs when the fight
	-- ends.
	if self.bindingsReady and bar.boundCount ~= count then
		self:ReassignBindings()
	end
end

-- Which way a flyout opens from this bar, chosen the way the stock bars do it: a
-- wide bar opens up or down toward the middle of the screen, a tall bar opens
-- sideways toward it. A bar with no position yet opens upward.
function Module:GetFlyoutDirection(bar, cfg)
	local x, y = bar:GetCenter()
	if not (x and y) then
		return "UP"
	end
	local rows = ceil(cfg.Buttons / cfg.PerRow)
	if cfg.PerRow >= rows then
		return y < GetScreenHeight() / 2 and "UP" or "DOWN"
	end
	return x > GetScreenWidth() / 2 and "LEFT" or "RIGHT"
end

-- For a change every bar takes, such as the font or the tints.
function Module:UpdateAllBars()
	for _, def in ipairs(self.BarDefs) do
		self:UpdateBar(def.key)
	end
	for key in pairs(AUX_LAYOUT) do
		if self.bars[key] then
			self:UpdateBar(key)
		end
	end
	local quest = K:GetModule("QuestItemButton", true)
	if quest and quest.ApplyFonts then
		quest:ApplyFonts()
		quest:ApplyKeyDown()
	end
end

-- Sends every key bound to a command to one of our buttons. "Keybind" tells the
-- library this click is a key press. Out of combat only, and the caller clears
-- the owner's old keys first.
function Module.RouteKeys(owner, command, button)
	for k = 1, select("#", GetBindingKey(command)) do
		local key = select(k, GetBindingKey(command))
		if key and key ~= "" then
			SetOverrideBindingClick(owner, false, key, button:GetName(), "Keybind")
		end
	end
end

-- Takes the keys of slots a bar does not show and of bars that are off, and owns
-- the ones of the bars that are off. It has no action and no scripts.
local hiddenSlot

-- Routes each Blizzard action binding to our button through an override binding,
-- or the key would click Blizzard's hidden one. Runs again whenever bindings
-- change.
function Module:ReassignBindings()
	if InCombatLockdown() then
		K.DeferCombat("ActionBarBindings", function()
			Module:ReassignBindings()
		end)
		return
	end
	-- The key of a hidden slot, or of a bar that is off, goes to a button without
	-- an action. Left alone it would cast from the game's own hidden button. A bar
	-- is turned on or off only with a reload, like its keys.
	hiddenSlot = hiddenSlot or CreateFrame("Button", "KKUI_HiddenSlot", UIParent)
	ClearOverrideBindings(hiddenSlot)
	for _, def in ipairs(self.BarDefs) do
		local bar = self.bars[def.key]
		if def.bindName and not bar then
			for i = 1, MAX_BUTTONS do
				Module.RouteKeys(hiddenSlot, def.bindName .. i, hiddenSlot)
			end
		elseif def.bindName then
			ClearOverrideBindings(bar)
			local cfg = C.ActionBar[def.key]
			local shown = cfg and cfg.Buttons or #bar.buttons
			bar.boundCount = shown
			for i, button in ipairs(bar.buttons) do
				Module.RouteKeys(bar, def.bindName .. i, i <= shown and button or hiddenSlot)
			end
		end
	end
	if self.RouteAspectKeys then
		self:RouteAspectKeys()
	end
end

function Module:QueueCombatUpdate(key)
	K.DeferCombat("ActionBar:" .. key, function()
		Module:UpdateBar(key)
	end)
end

-- Mouseover fade

-- How fast the bar glides between hidden and shown, in alpha per second.
local FADE_SPEED = 5

-- How often a hovered bar is checked again. Hiding the button under the cursor
-- (dragging a spell off its slot, say) never sends OnLeave.
local HOVER_RECHECK = 0.1

-- Per bar state in weak tables, so nothing is written onto the bars themselves.
local faders = setmetatable({}, { __mode = "k" })
local hooked = setmetatable({}, { __mode = "k" })
local fadeEvents

local FadeTick

-- True while the pointer is on the bar, or on the flyout one of its buttons
-- opened, which sits outside the bar's own rectangle.
local function IsOverBar(bar)
	if bar:IsMouseOver() then
		return true
	end
	-- Parts of the bar that reach outside it, such as the totem flyout and the
	-- arrow that opens it.
	local extras = bar.hoverExtra
	if extras then
		for i = 1, #extras do
			local extra = extras[i]
			if extra:IsShown() and extra:IsMouseOver() then
				return true
			end
		end
	end
	local kit = Module.Kit
	local opener = kit:GetFlyoutOpener()
	return opener ~= nil and opener:GetParent() == bar and kit:IsMouseOverFlyout()
end

-- Set while the cursor carries a spell or item, so a faded bar shows its empty
-- slots as drop targets.
local gridShown = false

-- PLAYER_REGEN_DISABLED fires before the lockdown starts, so InCombatLockdown()
-- still reads false inside it. The events set this flag instead.
local inCombat = InCombatLockdown()

-- Works out the alpha a bar should rest at and starts the glide if it is not
-- there. Runs on a hover, a drag, and combat starting or ending.
local function Retarget(bar)
	local state = faders[bar]
	if not state then
		return
	end

	-- Full while something is dragged, in combat if the options say so, and for a
	-- mouseover bar while hovered. Otherwise the bar rests at the faded alpha. A
	-- mouseover bar with Show in Combat off still answers a hover in a fight,
	-- since only the alpha changes.
	local reveal = gridShown or (state.mouseover and state.hovered)
	local want = ((inCombat and state.combat) or reveal) and state.target or state.faded
	state.want = want

	if state.current ~= want or state.hovered then
		bar:SetScript("OnUpdate", FadeTick)
	end
end

-- Runs only while the bar is gliding or hovered, and removes itself after.
FadeTick = function(bar, delta)
	local state = faders[bar]
	if not state then
		bar:SetScript("OnUpdate", nil)
		return
	end

	if state.hovered then
		state.recheck = (state.recheck or 0) + delta
		if state.recheck >= HOVER_RECHECK then
			state.recheck = 0
			if not IsOverBar(bar) then
				state.hovered = false
				Retarget(bar)
			end
		end
	end

	local current, want = state.current, state.want
	if current ~= want then
		local step = FADE_SPEED * delta
		if want > current then
			current = current + step
			if current > want then
				current = want
			end
		else
			current = current - step
			if current < want then
				current = want
			end
		end
		state.current = current
		bar:SetAlpha(current)
	end

	if state.current == state.want and not state.hovered then
		bar:SetScript("OnUpdate", nil)
	end
end

local function OnFadeEvent(_, event)
	if event == "PLAYER_REGEN_DISABLED" then
		inCombat = true
	elseif event == "PLAYER_REGEN_ENABLED" then
		inCombat = false
	elseif event == "ACTIONBAR_SHOWGRID" or event == "PET_BAR_SHOWGRID" then
		gridShown = true
	elseif event == "ACTIONBAR_HIDEGRID" or event == "PET_BAR_HIDEGRID" then
		gridShown = false
	end
	for bar in pairs(faders) do
		Retarget(bar)
	end
end

-- A frame of its own rather than the module's event registry, where a split
-- module can lose a handler when another file unregisters the same event by
-- name.
local function EnsureFadeEvents()
	if fadeEvents then
		return
	end
	-- Read again here. After a reload in a fight this runs once it is over, and
	-- the flag from load would hold the bars up until the next one.
	inCombat = InCombatLockdown()
	fadeEvents = CreateFrame("Frame")
	fadeEvents:RegisterEvent("PLAYER_REGEN_DISABLED")
	fadeEvents:RegisterEvent("PLAYER_REGEN_ENABLED")
	fadeEvents:RegisterEvent("ACTIONBAR_SHOWGRID")
	fadeEvents:RegisterEvent("ACTIONBAR_HIDEGRID")
	fadeEvents:RegisterEvent("PET_BAR_SHOWGRID")
	fadeEvents:RegisterEvent("PET_BAR_HIDEGRID")
	fadeEvents:SetScript("OnEvent", OnFadeEvent)
end

-- A static alpha, or a fader that shows the bar on hover and in combat.
function Module:SetupFade(bar, cfg)
	if not (cfg.Mouseover or cfg.FadeCombat) then
		faders[bar] = nil
		bar:SetScript("OnUpdate", nil)
		bar:SetAlpha(cfg.Alpha)
		return
	end

	local state = {
		target = cfg.Alpha,
		faded = 0,
		mouseover = cfg.Mouseover and true or false,
		-- Always for a combat fade bar, and for a mouseover bar unless its Show in
		-- Combat is turned off.
		combat = (cfg.FadeCombat or cfg.MouseoverCombat ~= false) and true or false,
		hovered = false,
	}
	-- A re-run (a new layout, a mover drop, a font change) carries on from the
	-- current alpha, so a faded bar does not flash to full.
	local prev = faders[bar]
	if prev then
		state.current = prev.current
		state.hovered = prev.hovered
	else
		state.current = state.target
	end
	faders[bar] = state
	bar:SetAlpha(state.current)

	-- The hooks read the live state through the weak table, so they are added
	-- once.
	if state.mouseover and not hooked[bar] then
		hooked[bar] = true

		local function Enter()
			local s = faders[bar]
			if s then
				s.hovered = true
				Retarget(bar)
			end
		end
		local function Leave()
			local s = faders[bar]
			if s then
				-- Moving between buttons fires a leave then an enter, and the pointer
				-- is still over the bar for the first of those.
				s.hovered = IsOverBar(bar)
				Retarget(bar)
			end
		end

		bar:HookScript("OnEnter", Enter)
		bar:HookScript("OnLeave", Leave)
		for _, button in ipairs(bar.buttons or {}) do
			button:HookScript("OnEnter", Enter)
			button:HookScript("OnLeave", Leave)
		end

		-- A bar that hides while hovered (a vehicle taking over) must not come back
		-- believing the pointer is still on it.
		bar:HookScript("OnHide", function()
			local s = faders[bar]
			if s then
				s.hovered = false
				Retarget(bar)
			end
		end)
	end

	EnsureFadeEvents()
	Retarget(bar)
end

-- Flyout buttons belong to no bar, so entering or leaving one rechecks the bar
-- whose button opened the flyout. Hooked once per flyout button.
local function RecheckFlyoutBar()
	local opener = Module.Kit:GetFlyoutOpener()
	local bar = opener and opener:GetParent()
	local s = bar and faders[bar]
	if s then
		s.hovered = IsOverBar(bar)
		Retarget(bar)
	end
end

function Module:HookFlyoutFade(button)
	button:HookScript("OnEnter", RecheckFlyoutBar)
	button:HookScript("OnLeave", RecheckFlyoutBar)
end

-- The same check for a bar's own parts that are not in its button list.
function Module:RecheckBarHover(bar)
	local s = bar and faders[bar]
	if s then
		s.hovered = IsOverBar(bar)
		Retarget(bar)
	end
end

-- Paging

-- Asks the game which page a form or stance pages to and remembers it. Only
-- learns out of combat, on the first page and with nothing else overriding the
-- bar, the conditions under which the game itself pages the bonus bar.
local function LearnBonusBars()
	if not K.DB then
		return
	end
	-- A form first used in a fight is learned once the fight ends.
	if InCombatLockdown() then
		K.DeferCombat("LearnBonusBars", LearnBonusBars)
		return
	end
	local api = C_ActionBar
	if api.HasOverrideActionBar() or api.HasVehicleActionBar() or api.HasTempShapeshiftActionBar() or api.IsPossessBarVisible() then
		return
	end
	if api.GetActionBarPage() ~= 1 then
		return
	end
	local offset = api.GetBonusBarOffset()
	if not offset or offset == 0 then
		return
	end

	-- Only a bar the game confirms is recorded. A reading of "no bar" during a
	-- form change is not trusted enough to take a page away.
	if not api.HasBonusActionBar() then
		return
	end
	local page = api.GetBonusBarIndex()
	if not page or page == 0 then
		return
	end
	local store = K.DB.bonusBarPages
	if not store then
		store = {}
		K.DB.bonusBarPages = store
	end
	local byClass = store[K.Class]
	if not byClass then
		byClass = {}
		store[K.Class] = byClass
	end

	local known = BonusPages()[offset]
	if known == page then
		return
	end
	byClass[offset] = page

	local stream = K.Debug and K.Debug.Register("actionbars", "Action bar paging decisions")
	if stream then
		stream:Log("bonus bar %d on %s: page %d (was %s)", offset, K.Class, page, tostring(known))
	end

	local main = Module.bars.Bar1
	if main then
		Module.Kit:SetPaging(main, GetPageDriver())
	end
end

-- The page driver picks a page and the library sets it on the bar, where the
-- buttons' secure clicks read it. Forever puts the vehicle, temp shapeshift and
-- override pages at 31, 32 and 33 (read live on 1.60.1).
function Module:SetupMainBar(bar)
	self.Kit:SetPaging(bar, GetPageDriver())

	self:RegisterEvent("UPDATE_BONUS_ACTIONBAR", LearnBonusBars)
	self:RegisterEvent("PLAYER_ENTERING_WORLD", function()
		C_Timer.After(1, LearnBonusBars)
	end)
end

function Module:AssignPage(bar, page)
	self.Kit:SetFixedPage(bar, page)
end
