-- Options that apply without a reload: Minimap, player auras, GCD bar, micro
-- menu, bag bar, loot window, loot rolls and chat. The whole addon is booted with
-- those features on, then each option is changed and the module's ApplySettings
-- is checked: sizes follow, movers keep their saved spot, frames are reused, a
-- burst of changes runs once, and nothing secure is touched in combat.

local G = getfenv(0)
local WoWAPI = G.require("wowapi")

local env = sandbox.env
WoWAPI.install(sandbox, { class = "WARRIOR" })

-- Containers note what the module asks of them.
local containers = {}
local realCreate = env.CreateFrame
env.CreateFrame = function(kind, ...)
	local frame = realCreate(kind, ...)
	if kind == "AuraContainer" then
		containers[#containers + 1] = frame
		frame.layouts, frame.sorts = 0, 0
		frame.AddAuraGroup = function(self, key, _, opts)
			self.key, self.layout = key, opts.layout
		end
		frame.SetAuraGroupLayout = function(self, key, layout)
			self.layoutKey, self.layout, self.layouts = key, layout, self.layouts + 1
		end
		frame.SetAuraGroupSortMethod = function(self, _, method, direction)
			self.sortMethod, self.sortDirection, self.sorts = method, direction, self.sorts + 1
		end
		frame.SetFlowLayoutMaximumLineSize = function(self, size)
			self.lineSize = size
		end
	end
	return frame
end

-- Two items in the pile and an open roll. Set before loading, since the modules
-- take these as locals.
env.GetNumLootItems = function()
	return 2
end
env.GetLootSlotInfo = function(i)
	return 134400, "Item " .. i, 1, nil, 2
end
env.IsFishingLoot = function()
	return false
end
env.GetLootRollItemInfo = function()
	return 134400, "Roll", 1, 3, false, true, true, false
end
env.GetLootRollItemLink = function()
	return nil
end
env.GetLootRollTimeLeft = function()
	return 30000
end

for _, path in ipairs(sandbox.loadList) do
	sandbox:load(path)
end
local K, C = sandbox.ns[1], sandbox.ns[2]
sandbox.K = K

local function Fire(event, ...)
	sandbox:fire(event, ...)
	sandbox:runTimers()
end
Fire("ADDON_LOADED", "KkthnxUI", false)

C.Minimap.Enable, C.Minimap.Size = true, 200
C.Minimap.ShowLocation, C.Minimap.ShowClock, C.Minimap.ShowCoords, C.Minimap.ShowPerformance = true, false, true, true
C.Minimap.MouseoverFade, C.Minimap.FadeAlpha, C.Minimap.CollectButtons = true, 0.2, true
C.Auras.Enable, C.Auras.WeaponEnchant = true, true
C.Auras.BuffSize, C.Auras.DebuffSize, C.Auras.PerRow, C.Auras.Spacing = 30, 38, 10, 6
C.Misc.GCDBar, C.Misc.GCDBarIcon = true, true
C.MicroMenu.Enable, C.BagBar.Enable, C.BagBar.ShowFreeSlots = true, true, false
C.Loot.Enable, C.Loot.RollFrames = true, true
C.Chat.Enable, C.Chat.IdleFade, C.Chat.GradientBackdrop, C.Chat.Style = true, false, true, "Gradient"
C.Chat.CharacterCount = true

-- Spots the player picked. A size change must leave these entries alone.
local profile = K:GetActiveProfileName()
env.KkthnxUIDB.movers = env.KkthnxUIDB.movers or {}
local store = env.KkthnxUIDB.movers[profile] or {}
env.KkthnxUIDB.movers[profile] = store
local SAVED = { "Minimap", "PlayerBuffs", "GCDBar", "MicroMenu", "BagBar", "LootFrame", "LootRolls", "Chat" }
for i, key in ipairs(SAVED) do
	store[key] = { point = "BOTTOMLEFT", x = 100 + i, y = 50 + i }
end

-- The chat windows by name, as the client lists them.
env.CHAT_FRAMES = {}
for i = 1, 10 do
	env.CHAT_FRAMES[i] = "ChatFrame" .. i
end

WoWAPI.setLoggedIn(sandbox)
Fire("PLAYER_LOGIN")
Fire("PLAYER_ENTERING_WORLD", true, false)
check(#sandbox.errors == 0, "boot is clean: " .. tostring(sandbox.errors[1]))

local function Mover(key)
	return env["KKUI_Mover_" .. key]
end
local function Size(frame)
	return math.floor(frame:GetWidth() + 0.5) .. "x" .. math.floor(frame:GetHeight() + 0.5)
end
local function Is(got, want, label)
	check(got == want, label .. " (wanted " .. tostring(want) .. ", got " .. tostring(got) .. ")")
end
local function Apply(name)
	local before = #sandbox.errors
	sandbox:module(name):ApplySettings()
	sandbox:runTimers()
	check(#sandbox.errors == before, name .. ":ApplySettings runs clean: " .. tostring(sandbox.errors[#sandbox.errors]))
end
local function InCombat(fn)
	sandbox.inCombat = true
	fn()
	sandbox.inCombat = false
	Fire("PLAYER_REGEN_ENABLED")
end
-- Every font a string was given, newest last.
local fonts = setmetatable({}, { __mode = "k" })
local realSetFont = K.SetFont
K.SetFont = function(text, size, style)
	fonts[text] = size
	return realSetFont(text, size, style)
end

-- ---------------------------------------------------------------------------
-- Minimap
-- ---------------------------------------------------------------------------

local Map = sandbox:module("Minimap")
local map = env.Minimap
check(Map.clock == nil and Map.location and Map.coords and Map.performance, "minimap texts follow their options at login")
local location, perf = Map.location, Map.performance

C.Minimap.Size, C.Minimap.LocationFontSize, C.Minimap.PerformanceFontSize = 240, 15, 17
C.Minimap.FadeAlpha = 0.6
Apply("Minimap")
Is(Size(map), "240x240", "the map takes the new size")
Is(Size(Mover("Minimap")), "240x240", "and its mover")
Is(location:GetWidth(), 232, "the zone name is cut to the new width")
Is(fonts[location], 15, "zone text size")
Is(fonts[perf.Text], 17, "performance text size")
Is(perf:GetWidth(), 240, "the performance strip is as wide as the map")
Is(Mover("Performance"):GetWidth(), 240, "and so is its mover")
Is(map:GetAlpha(), 0.6, "a faded map takes the new opacity")

C.Minimap.ShowClock, C.Minimap.ClockFontSize = true, 16
C.Minimap.ShowLocation, C.Minimap.ShowCoords, C.Minimap.ShowPerformance = false, false, false
Apply("Minimap")
check(Map.clock and Map.clock:IsShown(), "the clock is built when first switched on")
check(not location:IsShown() and not perf:IsShown() and not Map.coords:IsShown(), "switched off texts hide")
check(not Map.coords.Driver:IsShown(), "and the coordinates stop ticking")
Map:UpdateLocation()
check(not Map.locationShade.Left:IsShown(), "a zone change leaves the strip of a hidden zone name down")
local clock = Map.clock
C.Minimap.ShowClock, C.Minimap.ShowLocation, C.Minimap.ShowCoords, C.Minimap.ShowPerformance = false, true, true, true
Apply("Minimap")
check(not clock:IsShown() and not clock.Shade.Left:IsShown(), "the clock hides with its strip")
C.Minimap.ShowClock = true
Apply("Minimap")
check(Map.clock == clock and Map.location == location and Map.performance == perf, "switching back on reuses the same frames")
check(clock:IsShown() and location:IsShown() and perf:IsShown() and Map.coords:IsShown(), "and shows them")

InCombat(function()
	C.Minimap.Size = 180
	Apply("Minimap")
	Is(Size(map), "240x240", "the map keeps its size in combat")
end)
Is(Size(map), "180x180", "and takes it when combat ends")

-- ---------------------------------------------------------------------------
-- Player auras
-- ---------------------------------------------------------------------------

local Auras = sandbox:module("Auras")
local buffs, debuffs = Auras.Buffs, Auras.Debuffs
check(buffs and debuffs, "both aura blocks are built")
if buffs and debuffs then
	local count = #containers
	C.Auras.PerRow, C.Auras.Spacing, C.Auras.SortMethod, C.Auras.SortReverse = 8, 10, "Time", true
	-- Not live: a size change on its own must not disturb the layout.
	C.Auras.BuffSize = 44
	Apply("Auras")
	Is(#containers, count, "no new container is made")
	Is(buffs.layoutKey, "buffs", "the buff group is laid out again")
	Is(buffs.layout.elementSpacing, 10, "buff spacing")
	Is(buffs.layout.elementWidth, 30, "the cell keeps the size the icons were built at")
	Is(buffs.lineSize, 8 * (30 + 10), "buffs wrap at the new count")
	Is(debuffs.lineSize, 8 * (38 + 10), "debuffs wrap at the new count")
	Is(buffs.sortMethod, env.AuraContainerSortMethod.ExpirationOnly, "sort order")
	Is(buffs.sortDirection, env.AuraContainerSortDirection.Reverse, "sort direction")
	Is(Mover("PlayerBuffs"):GetWidth(), 320, "the buff mover fits the new row")
	local point, relative, _, _, y = Mover("PlayerDebuffs"):GetPoint(1)
	check(point == "TOPRIGHT" and relative == env.KKUI_PlayerBuffsAnchor and y == -(10 + 42), "debuffs nobody moved keep their gap under the buffs")
	local _, _, _, x = Auras.EnchantButtons[2]:GetPoint(1)
	Is(x, -10, "weapon enchants take the spacing")

	InCombat(function()
		local layouts = buffs.layouts
		C.Auras.Spacing = 2
		Apply("Auras")
		Is(buffs.layouts, layouts, "the containers are left alone in combat")
	end)
	Is(buffs.layout.elementSpacing, 2, "and laid out when combat ends")

	-- The fake client has no number formatter, and the wording is not under test.
	K.GetAuraDurationFormatter = function() end
	-- The stand-ins follow while the preview is up, and extra ones go away.
	Auras:ToggleTest()
	C.Auras.PerRow = 4
	Apply("Auras")
	local shown = 0
	for _, icon in ipairs(Auras.PreviewBuffs) do
		shown = shown + (icon:IsShown() and 1 or 0)
	end
	Is(shown, 8, "the preview shows the new row length")
	Auras:ToggleTest()
end

-- ---------------------------------------------------------------------------
-- GCD bar
-- ---------------------------------------------------------------------------

local gcd = env.KKUI_GCDBar
C.Misc.GCDBarWidth, C.Misc.GCDBarHeight, C.Misc.GCDBarIconSize = 300, 12, 40
C.Misc.GCDBarRestAlpha, C.Misc.GCDBarDrain = 0.3, false
Apply("GCDBar")
Is(Size(gcd), "300x12", "GCD bar size")
Is(Size(gcd.Holder), "40x40", "GCD icon size")
Is(Size(Mover("GCDBar")), "346x40", "the GCD mover covers bar and icon")
Is(gcd:GetAlpha(), 0.3, "resting opacity")
Is(gcd.direction, env.Enum.StatusBarTimerDirection.ElapsedTime, "fill direction")

-- ---------------------------------------------------------------------------
-- Micro menu and bag bar
-- ---------------------------------------------------------------------------

local micro, bags = env.KKUI_MicroMenu, env.KKUI_BagBar
C.MicroMenu.ButtonSize, C.MicroMenu.Orientation = 40, "VERTICAL"
Apply("MicroMenu")
Is(micro:GetWidth(), 33, "a vertical micro menu is one button wide")
Is(Size(Mover("MicroMenu")), Size(micro), "its mover fits")

C.BagBar.ButtonSize, C.BagBar.Spacing, C.BagBar.ShowFreeSlots = 38, 4, true
Apply("BagBar")
local pack = env.MainMenuBarBackpackButton
Is(bags:GetHeight(), 38, "bag bar height")
Is(Size(pack), "38x38", "bag button size")
Is(Size(Mover("BagBar")), Size(bags), "the bag mover fits")
local free = pack.__kkuiFree
check(free and free:IsShown(), "the free slot count is made when switched on")
C.BagBar.ShowFreeSlots = false
Apply("BagBar")
check(free and not free:IsShown(), "and hides when switched off")
C.BagBar.ShowFreeSlots = true
Apply("BagBar")
check(pack.__kkuiFree == free and free:IsShown(), "and comes back as the same text")

InCombat(function()
	C.MicroMenu.ButtonSize, C.BagBar.ButtonSize = 20, 20
	Apply("MicroMenu")
	Apply("BagBar")
	check(micro:GetWidth() == 33 and bags:GetHeight() == 38, "neither bar moves in combat")
end)
check(micro:GetWidth() == 16 and bags:GetHeight() == 20, "both follow when combat ends")

-- ---------------------------------------------------------------------------
-- Loot window and rolls
-- ---------------------------------------------------------------------------

Fire("LOOT_OPENED", false)
local loot = env.KKUI_LootFrame
check(loot:IsShown() and #loot.slots == 2, "the loot window opens with two rows")
local slot = loot.slots[1]
C.Loot.IconSize, C.Loot.Width = 44, 340
Apply("Loot")
check(loot.slots[1] == slot, "rows are reused")
Is(slot:GetHeight(), 44, "row height")
Is(Size(slot.iconFrame), "44x44", "row icon")
Is(loot:GetHeight(), 2 * 48 + 8, "an open window fits the new rows")
Is(loot:GetWidth(), 340, "and takes the new width")
Is(Size(Mover("LootFrame")), "340x52", "the loot mover follows")
Fire("LOOT_CLOSED")

local Rolls = sandbox:module("LootRoll")
local function RollRows()
	local list = {}
	for _, frame in ipairs(sandbox.frames) do
		if rawget(frame, "spark") and rawget(frame, "buttons") and rawget(frame, "timer") then
			list[#list + 1] = frame
		end
	end
	return list
end
Rolls:START_LOOT_ROLL(nil, 1, 60000)
Rolls:START_LOOT_ROLL(nil, 2, 60000)
Rolls:CANCEL_ALL_LOOT_ROLLS()
Rolls:START_LOOT_ROLL(nil, 3, 60000)
local rollRows = RollRows()
Is(#rollRows, 2, "one roll on screen and one waiting in the pool")
C.Loot.RollWidth, C.Loot.RollHeight = 400, 36
Apply("LootRoll")
for _, row in ipairs(rollRows) do
	Is(Size(row) .. " " .. Size(row.icon) .. " " .. Size(row.buttons[0]), "400x36 36x36 32x32", "a roll bar, its icon and its buttons")
end
Is(Size(Mover("LootRolls")), "400x36", "the roll mover follows")

-- ---------------------------------------------------------------------------
-- Chat
-- ---------------------------------------------------------------------------

local Chat = sandbox:module("Chat")
local chat1 = env.ChatFrame1
local chatFont, fading, visible, shade
chat1.SetFont = function(_, _, size, flag)
	chatFont = size .. flag
end
chat1.SetFading = function(_, on)
	fading = on
end
chat1.SetTimeVisible = function(_, seconds)
	visible = seconds
end
local realShade = K.ShadeGradient
K.ShadeGradient = function(texture, alpha)
	if chat1.KKUI_Gradient and texture == chat1.KKUI_Gradient.Shade then
		shade = alpha
	end
	return realShade(texture, alpha)
end
C.Chat.Width, C.Chat.Height = 520, 260
C.Chat.FontSize, C.Chat.FontOutline, C.Chat.BackdropAlpha = 17, true, 0.35
C.Chat.Fade, C.Chat.FadeTime = true, 45
Apply("Chat")
Is(Size(env.KKUI_ChatHolder), "520x260", "chat size")
Is(Size(Mover("Chat")), "520x260", "chat mover")
Is(chatFont, "17OUTLINE", "chat font size and outline")
Is(shade, 0.35, "backdrop opacity")
check(fading == true and visible == 45, "line fading and its time")
-- Idle fade needs a reload, so switching it must not stop the fade in use.
C.Chat.IdleFade = true
Apply("Chat")
check(fading == true, "idle fade picked but not loaded leaves line fading on")
C.Chat.Fade = false
Apply("Chat")
check(fading == false, "line fading off")

local cvars = { showTimestamps = "none" }
local setTo
local function Upvalue(fn, name)
	local index = 1
	while true do
		local key = G.debug.getupvalue(fn, index)
		if not key then
			return
		elseif key == name then
			return index
		end
		index = index + 1
	end
end
G.debug.setupvalue(Chat.UpdateTimestamps, Upvalue(Chat.UpdateTimestamps, "SetCVar"), function(name, value)
	cvars[name], setTo = value, value
end)
G.debug.setupvalue(Chat.UpdateTimestamps, Upvalue(Chat.UpdateTimestamps, "GetCVar"), function(name)
	return cvars[name]
end)
C.Chat.Timestamps = true
Chat:UpdateTimestamps()
Is(setTo, "%H:%M ", "timestamps on")
C.Chat.Timestamps = false
Chat:UpdateTimestamps()
Is(setTo, "none", "timestamps off")
setTo, cvars.showTimestamps = nil, "%I:%M "
Chat:UpdateTimestamps()
Is(setTo, nil, "a format picked in the game's settings is left alone")

-- ---------------------------------------------------------------------------
-- Every module
-- ---------------------------------------------------------------------------

for i, key in ipairs(SAVED) do
	local entry = store[key]
	check(entry.point == "BOTTOMLEFT" and entry.x == 100 + i and entry.y == 50 + i, key .. " keeps its saved spot")
end

-- A drag fires ApplySettings on every step: one run a frame, however many steps.
for _, name in ipairs({ "Minimap", "Auras", "GCDBar", "MicroMenu", "BagBar", "Loot", "LootRoll", "Chat" }) do
	sandbox:runTimers()
	local module = sandbox:module(name)
	for _ = 1, 20 do
		module:ApplySettings()
	end
	Is(#sandbox.timers, 1, name .. " folds a burst into one run")
end
sandbox:runTimers()
check(#sandbox.errors == 0, "no error was raised: " .. tostring(sandbox.errors[1]))
