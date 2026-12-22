-- The setup window on the whole addon, logged in: what it asks before it changes
-- something, what closes it, and that it shows what is set now.
local G = getfenv(0)
local WoWAPI = G.require("wowapi")
local env = sandbox.env

local errors = {}
WoWAPI.install(sandbox, { class = "WARRIOR" })
env.geterrorhandler = function()
	return function(message)
		errors[#errors + 1] = tostring(message)
	end
end
for _, path in ipairs(sandbox.loadList) do
	local chunk = assert(G.loadfile(path))
	setfenv(chunk, env)
	chunk("KkthnxUI", sandbox.ns)
end

local function Drain()
	local left = 3000
	while sandbox.timers and #sandbox.timers > 0 and left > 0 do
		table.remove(sandbox.timers, 1)()
		left = left - 1
	end
end

local function Fire(event, ...)
	local frames = {}
	for i, frame in ipairs(sandbox.frames) do
		frames[i] = frame
	end
	for _, frame in ipairs(frames) do
		if frame.__events[event] and frame.__scripts.OnEvent then
			frame.__scripts.OnEvent(frame, event, ...)
		end
	end
	Drain()
end

-- The first login happens in a fight.
local fighting = true
env.InCombatLockdown = function()
	return fighting
end
Fire("ADDON_LOADED", "KkthnxUI", false)
WoWAPI.setLoggedIn(sandbox)

local K, C, L = sandbox.ns[1], sandbox.ns[2], sandbox.ns[3]
local Installer = K:GetModule("Installer")
local deferred = {}
local DeferCombat = K.DeferCombat
K.DeferCombat = function(key, fn, ...)
	if key == "InstallerOpen" then
		deferred[key] = fn
		return
	end
	return DeferCombat(key, fn, ...)
end

-- The combat flag is cached by the files, so the installer gets this one.
local function Upvalue(fn, name)
	for i = 1, 60 do
		local key = G.debug.getupvalue(fn, i)
		if key == name then
			return i
		end
	end
end
if Installer.OpenFirst then
	G.debug.setupvalue(Installer.OpenFirst, Upvalue(Installer.OpenFirst, "InCombatLockdown"), env.InCombatLockdown)
end

Fire("PLAYER_LOGIN")
Fire("PLAYER_ENTERING_WORLD", true, false)

check(not (Installer.frame and Installer.frame:IsShown()), "setup does not open in a fight")
check(deferred.InstallerOpen ~= nil, "it waits for the fight to end")
fighting = false
if deferred.InstallerOpen then
	deferred.InstallerOpen()
else
	Installer:Open()
end
local window = Installer.frame
check(window:IsShown(), "and opens after it")
check(window:IsClampedToScreen(), "it stays on the screen")

-- ---------------------------------------------------------------------------
-- What closes it
-- ---------------------------------------------------------------------------
local listed
for _, name in ipairs(env.UISpecialFrames) do
	listed = listed or name == "KKUI_Installer"
end
check(not listed, "a loading screen or a death does not close it")
check(not Installer:IsInstalled(), "and an open window does not count as done")

local printed, asked, accept = {}, {}, nil
K.Print = function(text)
	printed[#printed + 1] = text
end
K.Confirm = function(text, fn)
	asked[#asked + 1], accept = text, fn
end

window.__scripts.OnKeyDown(window, "ESCAPE")
check(not window:IsShown(), "Escape closes it")
check(Installer:IsInstalled(), "which counts as done")
check(#printed == 1 and printed[1]:find("/kk install", 1, true), "and one line says how to open it again")
check(#asked == 0, "with nothing changed no reload is offered")

-- ---------------------------------------------------------------------------
-- The steps
-- ---------------------------------------------------------------------------
local function Button(step, text)
	for _, frame in ipairs(sandbox.frames) do
		local label = G.rawget(frame, "Text")
		if type(label) == "table" and label.GetText and label:GetText() == text and frame.__scripts.OnClick and frame:GetParent() == Installer.panels[step] then
			return frame
		end
	end
end
local function Click(step, text)
	local button = assert(Button(step, text), "no button " .. text)
	button.__scripts.OnClick(button, "LeftButton")
end

Installer:Open()
for step = 1, 6 do
	Installer:ShowStep(step)
end

-- Chat
local installs = 0
K:GetModule("Chat").InstallChat = function()
	installs = installs + 1
end
K:SetConfig({ "Chat", "Enable" }, false)
Click(3, L["Apply Chat Setup"])
check(#asked == 1 and installs == 0, "chat setup asks before it replaces the tabs")
accept()
check(installs == 1, "and runs once accepted")
check(C.Chat.Enable == false, "it leaves the chat switch alone")
K:SetConfig({ "Chat", "Enable" }, true)

-- Layout
check(Button(3, L["Apply UI Layout"]):IsEnabled() == false, "with nothing moved the layout button is off")
env.KkthnxUIDB.movers = { [K:GetActiveProfileName()] = { Player = { 1, 2 } } }
Installer.panels[3].Refresh()
check(Button(3, L["Apply UI Layout"]):IsEnabled(), "with a moved frame it is on")
Click(3, L["Apply UI Layout"])
check(asked[2]:find("every character", 1, true), "and its question says who it affects")
accept()
check(next(env.KkthnxUIDB.movers[K:GetActiveProfileName()] or {}) == nil, "accepting it clears the positions")
check(not Button(3, L["Apply UI Layout"]):IsEnabled(), "and turns the button off")

-- Theme
K.ClassColor.r, K.ClassColor.g, K.ClassColor.b = 0.78, 0.61, 0.43
local own = { unpack(C.General.BorderColor) }
Click(4, L["Class Color"])
check(C.General.ClassBorder == true, "Class Color is a switch")
check(C.General.BorderColor[1] == own[1], "and leaves the saved color alone")
check(K.GetBorderColor()[1] == 0.78, "borders take the class color")
K.ClassColor.r, K.ClassColor.g, K.ClassColor.b = 0.25, 0.78, 0.92
check(K.GetBorderColor()[1] == 0.25, "each character gets its own")
Click(4, L["Forever Gold"])
check(C.General.ClassBorder == false and C.General.ForeverGold == true, "Forever Gold replaces it")

local function Chosen(step, text)
	return Button(step, text).KKUI_Active == true
end
check(Chosen(4, L["Forever Gold"]) and not Chosen(4, L["Class Color"]) and not Chosen(4, L["Default"]), "the theme in use is pushed in, and only that")

-- Tweaks
local page = Installer.panels[5]
local tweaks = {}
for _, box in ipairs(page.checks) do
	check(box.tweak.cvar ~= "autoQuestProgress", "no tweak for a setting the game does not show")
	tweaks[box.tweak.key] = box
end
local function Tick(box, on)
	box:SetChecked(on)
	box.__scripts.OnClick(box, "LeftButton")
end
local camera = tweaks.camera
env.SetCVar("cameraDistanceMaxZoomFactor", "2.6")
K:SetConfig({ "QoL", "MaxCameraDistance" }, false)
page.Refresh()
check(camera:GetChecked() and not camera:IsEnabled(), "a longer camera distance of the game's own counts as on and stays")
env.SetCVar("cameraDistanceMaxZoomFactor", "1.9")
page.Refresh()
check(not camera:GetChecked() and camera:IsEnabled(), "a shorter one reads as off")
Tick(camera, true)
check(tonumber(env.GetCVar("cameraDistanceMaxZoomFactor")) == 2, "and is raised at once")
check(C.QoL.MaxCameraDistance == true, "and the options window shows it on")
env.SetCVar("autoLootDefault", "0")
page.Refresh()
Tick(tweaks.autoloot, true)
check(tonumber(env.GetCVar("autoLootDefault")) == 1, "Auto Loot goes on")
Tick(tweaks.autoloot, false)
check(tonumber(env.GetCVar("autoLootDefault")) == 0 and not tweaks.autoloot:GetChecked(), "and off again")

-- Helpers and features
local repair = page.helpers[2]
local was = C.Automation.AutoRepair
Tick(repair, not was)
check(C.Automation.AutoRepair == not was, "a helper is the setting of the options window")
K:SetConfig({ "Automation", "Enable" }, false)
page.Refresh()
check(not repair:IsEnabled(), "and is grey while Automation is off")
K:SetConfig({ "Automation", "Enable" }, true)
local pending = K.GUI.pendingCount
local plates = Installer.panels[2].checks[3]
check(plates:GetChecked(), "a part in use is ticked")
Tick(plates, false)
check(C.Nameplate.Enable == false and K.GUI.pendingCount == pending + 1, "turning it off waits for a reload")
Tick(plates, true)
check(C.Nameplate.Enable == true and K.GUI.pendingCount == pending, "and turning it back on does not")

-- Health colour
Click(4, L["Class"])
check(C.Unitframe.HealthColor == "Class" and Chosen(4, L["Class"]), "the health color can be picked")
check(K.GUI.pendingCount == pending + 1, "and waits for the reload")

-- A fight
local back
local Defer = K.DeferCombat
K.DeferCombat = function(_, fn)
	back = fn
end
Installer:ShowStep(4)
Fire("PLAYER_REGEN_DISABLED")
check(not Installer.frame:IsShown() and back ~= nil, "a fight hides the window")
back()
check(Installer.frame:IsShown() and Installer.current == 4, "and it comes back on the same step")
K.DeferCombat = Defer

-- Quick Setup
env.SetCVar("autoLootDefault", "0")
Installer:ShowStep(1)
Click(1, L["Quick Setup"])
check(tonumber(env.GetCVar("autoLootDefault")) == 0 and Installer.current == 1, "Quick Setup asks before anything changes")
accept()
check(installs == 2 and tonumber(env.GetCVar("autoLootDefault")) == 1, "then sets up the chat and Auto Loot")
check(Installer.current == 6, "and ends on the last step")

-- ---------------------------------------------------------------------------
-- Closing with a change, and opening again
-- ---------------------------------------------------------------------------
local before = #asked
Installer:ShowStep(4)
Installer:Close()
check(#asked == before + 1, "closing after a border change offers the reload")
local hints = 0
for _, text in ipairs(printed) do
	hints = hints + (text:find("/kk install", 1, true) and 1 or 0)
end
check(hints == 1, "the line about /kk install comes once")

K:SetConfig({ "General", "ForeverGold" }, false)
K:SetConfig({ "General", "ClassBorder" }, true)
Installer:Open()
check(Installer.current == 1, "it opens at the first step again")
local refresh = Installer.panels[4].Refresh
local _, theme = G.debug.getupvalue(refresh, Upvalue(refresh, "RefreshTheme"))
local _, label = G.debug.getupvalue(theme, Upvalue(theme, "done"))
local shown = label:GetText()
check(shown:find(L["Class Color"], 1, true), "and shows the theme in use now")

-- ---------------------------------------------------------------------------
-- Moving frames with setup open, and Escape after a fight
-- ---------------------------------------------------------------------------
Installer:ShowStep(3)
env.KkthnxUIDB.movers = {}
K.ToggleMovers(false)
check(not Button(3, L["Apply UI Layout"]):IsEnabled(), "nothing moved, the layout button is off")
env.KkthnxUIDB.movers = { [K:GetActiveProfileName()] = { Player = { 1, 2 } } }
K.ToggleMovers(false)
check(Button(3, L["Apply UI Layout"]):IsEnabled(), "it turns on once a frame was moved")

local keyboard, after
local probe = env.CreateFrame("Frame")
probe.EnableKeyboard = function(_, on)
	keyboard = on
end
K.DeferCombat = function(_, fn)
	after = fn
end
G.debug.setupvalue(K.TakeEscape, Upvalue(K.TakeEscape, "InCombatLockdown"), env.InCombatLockdown)
K.TakeEscape(probe, function() end)
fighting = true
probe.__scripts.OnShow(probe)
check(keyboard == false, "a window opened in a fight leaves the keyboard alone")
fighting = false
after()
check(keyboard == true, "and takes Escape once the fight is over")

check(#errors == 0, "no errors: " .. tostring(errors[1]))
