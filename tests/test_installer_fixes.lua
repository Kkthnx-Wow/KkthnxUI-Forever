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
for step = 1, 5 do
	Installer:ShowStep(step)
end

-- Chat
local installs = 0
K:GetModule("Chat").InstallChat = function()
	installs = installs + 1
end
K:SetConfig({ "Chat", "Enable" }, false)
Click(2, L["Apply Chat Setup"])
check(#asked == 1 and installs == 0, "chat setup asks before it replaces the tabs")
accept()
check(installs == 1, "and runs once accepted")
check(C.Chat.Enable == false, "it leaves the chat switch alone")
K:SetConfig({ "Chat", "Enable" }, true)

-- Layout
check(Button(2, L["Apply UI Layout"]):IsEnabled() == false, "with nothing moved the layout button is off")
env.KkthnxUIDB.movers = { [K:GetActiveProfileName()] = { Player = { 1, 2 } } }
Installer.panels[2].Refresh()
check(Button(2, L["Apply UI Layout"]):IsEnabled(), "with a moved frame it is on")
Click(2, L["Apply UI Layout"])
check(asked[2]:find("every character", 1, true), "and its question says who it affects")
accept()
check(next(env.KkthnxUIDB.movers[K:GetActiveProfileName()] or {}) == nil, "accepting it clears the positions")
check(not Button(2, L["Apply UI Layout"]):IsEnabled(), "and turns the button off")

-- Theme
K.ClassColor.r, K.ClassColor.g, K.ClassColor.b = 0.78, 0.61, 0.43
local own = { unpack(C.General.BorderColor) }
Click(3, L["Class Color"])
check(C.General.ClassBorder == true, "Class Color is a switch")
check(C.General.BorderColor[1] == own[1], "and leaves the saved color alone")
check(K.GetBorderColor()[1] == 0.78, "borders take the class color")
K.ClassColor.r, K.ClassColor.g, K.ClassColor.b = 0.25, 0.78, 0.92
check(K.GetBorderColor()[1] == 0.25, "each character gets its own")
Click(3, L["Forever Gold"])
check(C.General.ClassBorder == false and C.General.ForeverGold == true, "Forever Gold replaces it")

-- Tweaks
env.SetCVar("cameraDistanceMaxZoomFactor", "2.6")
local camera
for _, box in ipairs(Installer.panels[4].checks) do
	check(box.tweak.cvar ~= "autoQuestProgress", "no tweak for a setting the game does not show")
	if box.tweak.key == "camera" then
		camera = box
	end
end
Installer.panels[4].Refresh()
check((camera.State:GetText() or "") ~= "", "a longer camera distance counts as on")
camera:SetChecked(true)
Click(4, L["Apply Selected Tweaks"])
check(tonumber(env.GetCVar("cameraDistanceMaxZoomFactor")) == 2.6, "and is not shortened")
env.SetCVar("cameraDistanceMaxZoomFactor", "1.9")
K:SetConfig({ "QoL", "MaxCameraDistance" }, false)
Installer.panels[4].Refresh()
camera:SetChecked(true)
Click(4, L["Apply Selected Tweaks"])
check(tonumber(env.GetCVar("cameraDistanceMaxZoomFactor")) == 2, "a shorter one is raised")
check(C.QoL.MaxCameraDistance == true, "and the options window shows it on")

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
local refresh = Installer.panels[3].Refresh
local _, label = G.debug.getupvalue(refresh, Upvalue(refresh, "done"))
local shown = label:GetText()
check(shown:find(L["Class Color"], 1, true), "and shows the theme in use now")

-- ---------------------------------------------------------------------------
-- Moving frames with setup open, and Escape after a fight
-- ---------------------------------------------------------------------------
Installer:ShowStep(2)
env.KkthnxUIDB.movers = {}
K.ToggleMovers(false)
check(not Button(2, L["Apply UI Layout"]):IsEnabled(), "nothing moved, the layout button is off")
env.KkthnxUIDB.movers = { [K:GetActiveProfileName()] = { Player = { 1, 2 } } }
K.ToggleMovers(false)
check(Button(2, L["Apply UI Layout"]):IsEnabled(), "it turns on once a frame was moved")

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
