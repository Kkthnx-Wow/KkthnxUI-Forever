--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Config/GUI/Schema.lua
	Purpose:
		The options tree the window turns into pages. Each category holds a flat list
		of controls (headers, checks, sliders, dropdowns, colors, buttons), so a new
		setting is one table entry here.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local GUI = K.GUI

-- `since = "<version>"` marks a setting as new with the release that adds it, for
-- example "1.0.0-beta5". Until its page is opened it carries Blizzard's NEW label
-- and shows on the What's New page. A tag can stay after the release, because a
-- fresh install marks nothing up to its own version.

-- The GUI loads before the modules, so they are looked up when a control fires.
local function ActionBarModule()
	return K:GetModule("ActionBars", true)
end

local function ApplyBar(key)
	return function()
		local AB = ActionBarModule()
		if AB and AB.UpdateBar then
			AB:UpdateBar(key)
		end
	end
end

local function ApplyAllBars()
	local AB = ActionBarModule()
	if AB and AB.UpdateAllBars then
		AB:UpdateAllBars()
	end
end

local function ApplyCooldownText()
	local cd = K:GetModule("Cooldown", true)
	if cd and cd.Apply then
		cd:Apply()
	end
end

local function ApplyBags()
	local B = K:GetModule("Bags", true)
	if B and B.UpdateAll then
		B:UpdateAll()
	end
end

-- Does nothing while the module is missing. Each method gives up by itself when its
-- feature is off.
local function Applies(name, method)
	return function()
		local module = K:GetModule(name, true)
		if module and module[method] then
			module[method](module)
		end
	end
end
-- The name settings also shape the names on nameplates.
local function NamesUsed()
	return C.Unitframe.Enable or C.Nameplate.Enable
end

local ApplyNameplates = Applies("Nameplates", "ApplySettings")
local ApplyUnitFrames = Applies("UnitFrames", "ApplySettings")
local ApplyMinimap = Applies("Minimap", "ApplySettings")
local ApplyAuras = Applies("Auras", "ApplySettings")
local ApplyGCDBar = Applies("GCDBar", "ApplySettings")
local ApplyMicroMenu = Applies("MicroMenu", "ApplySettings")
local ApplyBagBar = Applies("BagBar", "ApplySettings")
local ApplyLoot = Applies("Loot", "ApplySettings")
local ApplyLootRoll = Applies("LootRoll", "ApplySettings")
local ApplyChat = Applies("Chat", "ApplySettings")
local ApplyTimestamps = Applies("Chat", "UpdateTimestamps")
local ApplyChatClassColors = Applies("Chat", "UpdateClassColors")
local ApplyChatExtras = Applies("Chat", "UpdateExtras")
local ApplyScrollReminder = Applies("Chat", "UpdateScrollReminder")
local ApplyKeywordCount = Applies("Chat", "UpdateKeywordCount")
local ApplyAutomation = Applies("Automation", "ApplyAutomation")
local ApplyAutoQuest = Applies("Automation", "SetupQuests")
local ApplyPullTime = Applies("GroupTools", "RefreshPullTime")
local ApplyRollResults = Applies("LootRoll", "ApplyRollResults")

local function ApplyQuestPlates()
	local np = K:GetModule("Nameplates", true)
	if np and np.RefreshQuestOptions then
		np:RefreshQuestOptions()
	end
end

local function UnitFrameModule()
	return K:GetModule("UnitFrames", true)
end

local function RefreshHealthBorders()
	local UF = UnitFrameModule()
	if not UF or not UF.RefreshHealthBorder then
		return
	end
	for _, frame in ipairs(UF.all) do
		-- The color is only worked out while the option is on, so a health update
		-- fetches it. Test frames already carry one.
		if C.Unitframe.ClassColorBorder and not frame.__unitColor and frame.Health and frame:IsVisible() then
			frame.Health:ForceUpdate()
		end
		UF.RefreshHealthBorder(frame)
	end
end

local function RefreshTags(method)
	return function()
		local oUF = K.oUF
		if oUF and oUF.Tags then
			oUF.Tags:RefreshMethods(method)
		end
		local module = K:GetModule("UnitFrames", true)
		if module and module.RefreshPreviewNames then
			module.RefreshPreviewNames()
		end
	end
end

local function RefreshTargetArrows()
	local np = K:GetModule("Nameplates", true)
	if np and np.RefreshTargetArrows then
		np:RefreshTargetArrows()
	end
end

local function RefreshRangeFade()
	local np = K:GetModule("Nameplates", true)
	if np and np.RefreshRangeFade then
		np:RefreshRangeFade()
	end
end

local function RefreshKeywords()
	local m = K:GetModule("Chat", true)
	if m and m.RefreshKeywords then
		m:RefreshKeywords()
	end
end

-- Auto UI Scale writes its scale to the live settings only. Turned off, the scale
-- on screen becomes the player's own, unless they set one before, which the slider
-- then shows because the reload brings it back. Turned on again, a kept scale equal
-- to the automatic one is dropped, or it would come back on another screen as if
-- the player had picked it.
local function KeepUIScale(auto)
	local general = K.ActiveProfile.General
	if auto then
		if general and general.UIScale == K.Pixel.BestScale() then
			general.UIScale = nil
		end
		return
	end
	K:SetConfig({ "General", "UIScale" }, general and general.UIScale or C.General.UIScale)
	GUI.RefreshControls()
end

-- Turns a feature on or off without a reload.
local function ToggleQoL(key)
	return function()
		local m = K:GetModule("QoL", true)
		if m and m.ApplyFeature then
			m:ApplyFeature(key)
		end
	end
end

local function ApplyExpRep()
	local m = K:GetModule("ExpRep", true)
	if m and m.Refresh then
		m:Refresh()
	end
end

local function RefreshMicroInfo()
	for _, name in ipairs({ "MicroInfo", "GoldLedger" }) do
		local m = K:GetModule(name, true)
		if m and m.Refresh then
			m:Refresh()
		end
	end
end

local function RefreshReminders()
	local m = K:GetModule("QoL", true)
	if m and m.RefreshReminders then
		m:RefreshReminders()
	end
end

local function RefreshDurabilityTab()
	local m = K:GetModule("DurabilityTab", true)
	if m and m.Refresh then
		m:Refresh()
	end
end

-- Checks the gear again with the new threshold.
local function RefreshDurability()
	local m = K:GetModule("QoL", true)
	if m and m.RefreshDurability then
		m:RefreshDurability()
	end
end

local function ApplyQoL()
	local m = K:GetModule("QoL", true)
	if m and m.Refresh then
		m:Refresh()
	end
	if m and m.RestyleStats then
		m:RestyleStats()
	end
end

local function ApplyCombatText()
	local m = K:GetModule("CombatText", true)
	if m and m.Apply then
		m:Apply()
	end
end

local STYLES = {
	{ text = L["Arc"], value = "ARC" },
	{ text = L["Straight"], value = "STRAIGHT" },
	{ text = L["Static"], value = "STATIC" },
}

local function ApplyAlertFrames()
	local m = K:GetModule("AlertFrames", true)
	if m and m.Refresh then
		m:Refresh()
	end
end

local TEXT_FORMATS = {
	{ text = L["None"], value = "None" },
	{ text = L["Current"], value = "Current" },
	{ text = L["Percent"], value = "Percent" },
	{ text = L["Both"], value = "Both" },
}

local CASTBAR_DEP = { "Unitframe", "Castbar", "Enable" }

local BORDER_STYLES = {
	{ text = "KkthnxUI", value = "KkthnxUI" },
	{ text = L["Pixel"], value = "KkthnxUI_Pixel" },
	{ text = L["Blank"], value = "KkthnxUI_Blank" },
	{ text = L["Rounded"], value = "KkthnxUI_Rounded" },
	{ text = L["Beveled"], value = "AzeriteUI" },
	{ text = L["Filigree"], value = "KkthnxUI_Filigree" },
	{ text = L["Steel"], value = "KkthnxUI_Steel" },
	{ text = "ShestakUI", value = "ShestakUI" },
	{ text = L["ShestakUI with Shadow"], value = "ShestakUI_Shadow" },
	{ text = "Blizzard", value = "Blizzard" },
}

-- Fills a dropdown list from a media table's keys. The control names its table in
-- C.Media as `media`. Addons that load after this one add to it, so the list is
-- filled again when its page is built, and an import keeps a name that is not in
-- it.
local function MediaOptions(tbl, list)
	list = wipe(list or {})
	for name in pairs(tbl) do
		list[#list + 1] = { text = name, value = name }
	end
	table.sort(list, function(a, b)
		return a.text < b.text
	end)
	return list
end

-- Each texture is carried along so the dropdown can draw it.
local function BarOptions(tbl, list)
	list = MediaOptions(tbl, list)
	for _, opt in ipairs(list) do
		opt.bar = tbl[opt.value]
	end
	return list
end

-- The same table is filled again, since the search and the tooltips hold it too.
function GUI.RefillMedia(control)
	local fill = control.barPreview and BarOptions or MediaOptions
	fill(C.Media[control.media], control.options)
end

-- The controls of one bar, shown in its flyout. All rows below the enable toggle
-- gray out while the bar is off.
local function BarControls(key)
	local apply = ApplyBar(key)
	local dep = { "ActionBar", key, "Enable" }
	return {
		{ kind = "check", label = L["Enable Bar"], path = { "ActionBar", key, "Enable" }, reload = true },
		{ kind = "slider", label = L["Max Buttons"], path = { "ActionBar", key, "Buttons" }, min = 1, max = 12, step = 1, apply = apply, dependsOn = dep },
		{ kind = "slider", label = L["Buttons per Row"], path = { "ActionBar", key, "PerRow" }, min = 1, max = 12, step = 1, apply = apply, dependsOn = dep },
		{ kind = "slider", label = L["Button Size"], path = { "ActionBar", key, "Size" }, min = 20, max = 50, step = 1, apply = apply, dependsOn = dep },
		{ kind = "slider", label = L["Button Spacing"], path = { "ActionBar", key, "Space" }, min = 0, max = 12, step = 1, apply = apply, dependsOn = dep },
		{ kind = "slider", label = L["Bar Opacity"], path = { "ActionBar", key, "Alpha" }, min = 0, max = 1, step = 0.05, apply = apply, dependsOn = dep },
		{ kind = "check", label = L["Mouseover Only"], path = { "ActionBar", key, "Mouseover" }, apply = apply, dependsOn = dep },
		{ kind = "check", label = L["Show in Combat"], path = { "ActionBar", key, "MouseoverCombat" }, since = "1.1.9", apply = apply, dependsOn = { "ActionBar", key, "Mouseover" }, tooltip = L["Bring the mouseover bar up while you are in combat. Turn it off to keep the bar hidden in a fight until you point at it. Fade Out of Combat still brings the bar up."] },
		{ kind = "check", label = L["Fade Out of Combat"], path = { "ActionBar", key, "FadeCombat" }, apply = apply, dependsOn = dep, tooltip = L["Fade the bar while out of combat and show it the moment a fight starts."] },
		{ kind = "check", label = L["Show Hotkey"], path = { "ActionBar", key, "HotKey" }, apply = apply, dependsOn = dep },
		{ kind = "check", label = L["Show Macro Name"], path = { "ActionBar", key, "MacroName" }, apply = apply, dependsOn = dep },
		{ kind = "check", label = L["Show Count"], path = { "ActionBar", key, "Count" }, apply = apply, dependsOn = dep },
	}
end

-- The game decides how many buttons these bars have, so there is no count.
local function AuxBarControls(key, enableTooltip)
	local apply = ApplyBar(key)
	local dep = { "ActionBar", key, "Enable" }
	local controls = {
		{ kind = "check", label = L["Enable Bar"], path = { "ActionBar", key, "Enable" }, reload = true, tooltip = enableTooltip },
		{ kind = "slider", label = L["Buttons per Row"], path = { "ActionBar", key, "PerRow" }, min = 1, max = 10, step = 1, apply = apply, dependsOn = dep },
		{ kind = "slider", label = L["Button Size"], path = { "ActionBar", key, "Size" }, min = 20, max = 50, step = 1, apply = apply, dependsOn = dep },
		{ kind = "slider", label = L["Button Spacing"], path = { "ActionBar", key, "Space" }, min = 0, max = 12, step = 1, apply = apply, dependsOn = dep },
		{ kind = "slider", label = L["Bar Opacity"], path = { "ActionBar", key, "Alpha" }, min = 0, max = 1, step = 0.05, apply = apply, dependsOn = dep },
		{ kind = "check", label = L["Mouseover Only"], path = { "ActionBar", key, "Mouseover" }, apply = apply, dependsOn = dep },
		{ kind = "check", label = L["Show in Combat"], path = { "ActionBar", key, "MouseoverCombat" }, since = "1.1.9", apply = apply, dependsOn = { "ActionBar", key, "Mouseover" }, tooltip = L["Bring the mouseover bar up while you are in combat. Turn it off to keep the bar hidden in a fight until you point at it. Fade Out of Combat still brings the bar up."] },
		{ kind = "check", label = L["Fade Out of Combat"], path = { "ActionBar", key, "FadeCombat" }, apply = apply, dependsOn = dep, tooltip = L["Fade the bar while out of combat and show it the moment a fight starts."] },
	}
	-- The game has no bindings for its possess buttons, so there is no key to show.
	if key ~= "PossessBar" then
		controls[#controls + 1] = { kind = "check", label = L["Show Hotkey"], path = { "ActionBar", key, "HotKey" }, apply = apply, dependsOn = dep }
	end
	return controls
end

local function Join(...)
	local out = {}
	for i = 1, select("#", ...) do
		for _, control in ipairs((select(i, ...))) do
			out[#out + 1] = control
		end
	end
	return out
end

-- The panel is built on first open.
local function BarButton(title, key, tooltip)
	local controls = BarControls(key)
	return {
		kind = "extra",
		label = title,
		name = "ActionBar_" .. key,
		title = title,
		tooltip = tooltip,
		-- Lets the search see the settings inside the flyout. The same table is
		-- used for both, because search, jump-to and Reset Section look widgets up
		-- by control table.
		searchControls = controls,
		build = function(child)
			K.GUI.LayoutControls(child, controls)
		end,
	}
end

local function ExtraButton(title, name, controls, tooltip, since)
	return {
		kind = "extra",
		label = title,
		name = name,
		title = title,
		tooltip = tooltip,
		since = since,
		-- Lets the search see the settings inside the flyout.
		searchControls = controls,
		build = function(child)
			K.GUI.LayoutControls(child, controls)
		end,
	}
end

-- Everything but the enable switch and the pool size applies live.
local TRAIL_DEP = { "Misc", "CursorTrail" }

local TRAIL_STYLES = {
	{ text = L["Comet"], value = "Comet" },
	{ text = L["Ribbon"], value = "Ribbon" },
	{ text = L["Particles"], value = "Particles" },
}

-- Several trail settings only matter for some styles and gray out for the others.
local function TrailStyle()
	return C.Misc.CursorTrailStyle
end
local function TrailUsesRibbon()
	return TrailStyle() ~= "Particles"
end
local function TrailUsesParticles()
	return TrailStyle() ~= "Ribbon"
end
local function TrailIsParticles()
	return TrailStyle() == "Particles"
end
local function TrailHeadOptional()
	return TrailStyle() ~= "Comet"
end
local function TrailHasHead()
	return C.Misc.CursorTrailHead or TrailStyle() == "Comet"
end

local function ApplyTrail()
	local trail = K:GetModule("CursorTrail", true)
	if trail and trail.ApplySettings then
		trail:ApplySettings()
	end
end

-- Each row shows its art.
local function TrailArtOptions(list)
	local options = {}
	for _, entry in ipairs(list) do
		options[#options + 1] = { text = L[entry.text], value = entry.key, glyph = entry }
	end
	return options
end

local function ApplyAlreadyKnown()
	local m = K:GetModule("AlreadyKnown", true)
	if m and m.ApplyEnable then
		m:ApplyEnable()
	end
end

-- Turns a part of the map on or off without a reload.
local function ToggleWorldMap(method)
	return function()
		local m = K:GetModule("WorldMap", true)
		if m and m[method] then
			m[method](m)
		end
	end
end

-- The travel pin layers are read when the pins are drawn, so a toggle redraws them.
local function ApplyTravelPins()
	local m = K:GetModule("WorldMap", true)
	if m and m.RefreshTravelPins then
		m.RefreshTravelPins()
	end
end

local function ApplySwing()
	local swing = K:GetModule("SwingTimer", true)
	if swing and swing.ApplySettings then
		swing:ApplySettings()
	end
end

local SWING_DEP = { "Unitframe", "Swing", "Enable" }

local SWING_VISIBILITY = {
	{ text = L["Always"], value = "always" },
	{ text = L["In Combat"], value = "combat" },
	{ text = L["While Swinging"], value = "swinging" },
	{ text = L["Hidden"], value = "hidden" },
}

local function SwingControls()
	local list = {
		{ kind = "check", label = L["Enable Swing Bars"], path = { "Unitframe", "Swing", "Enable" }, reload = true, tooltip = L["Main hand, off hand and ranged swing bars. Each can be moved on its own in Move UI, and a bar only shows while its weapon is equipped."] },
		{ kind = "check", label = L["Show Spark"], path = { "Unitframe", "Swing", "Spark" }, apply = ApplySwing, dependsOn = SWING_DEP },
		{ kind = "check", label = L["Show Weapon Icon"], path = { "Unitframe", "Swing", "Icon" }, since = "1.1.2", apply = ApplySwing, dependsOn = SWING_DEP, tooltip = L["Show the icon of the weapon in that slot to the left of each bar."] },
		{ kind = "check", label = L["Drain the Bar"], path = { "Unitframe", "Swing", "Drain" }, apply = ApplySwing, dependsOn = SWING_DEP, tooltip = L["Empty the bar as the swing runs. Turn off to fill it instead."] },
		{ kind = "check", label = L["Adjust for Haste"], path = { "Unitframe", "Swing", "HasteAdjust" }, apply = ApplySwing, dependsOn = SWING_DEP, tooltip = L["When your attack speed changes partway through a swing, the rest of that swing is stretched or shrunk to match."] },
		{ kind = "check", label = L["Out of Range Dim"], path = { "Unitframe", "Swing", "RangeCheck" }, apply = ApplySwing, dependsOn = SWING_DEP, tooltip = L["Dim a bar and turn its text red while your target is out of reach. A swing already running finishes first."] },
		{ kind = "slider", label = L["Out of Range Opacity"], path = { "Unitframe", "Swing", "RangeAlpha" }, min = 0.1, max = 0.9, step = 0.05, apply = ApplySwing, dependsOn = { "Unitframe", "Swing", "RangeCheck" } },
	}
	for _, hand in ipairs({ { "MainHand", L["Main Hand"] }, { "OffHand", L["Off Hand"] }, { "Ranged", L["Ranged"] } }) do
		local key = hand[1]
		list[#list + 1] = { kind = "header", label = hand[2] }
		list[#list + 1] = { kind = "dropdown", label = L["Visibility"], path = { "Unitframe", "Swing", key, "Visibility" }, options = SWING_VISIBILITY, apply = ApplySwing, dependsOn = SWING_DEP, tooltip = L["In Combat also keeps a swing that is still running when the fight ends. While Swinging shows the bar only during a swing."] }
		list[#list + 1] = { kind = "slider", label = L["Width"], path = { "Unitframe", "Swing", key, "Width" }, min = 60, max = 600, step = 2, apply = ApplySwing, dependsOn = SWING_DEP }
		list[#list + 1] = { kind = "slider", label = L["Height"], path = { "Unitframe", "Swing", key, "Height" }, min = 4, max = 40, step = 1, apply = ApplySwing, dependsOn = SWING_DEP }
		list[#list + 1] = { kind = "slider", label = L["Scale"], path = { "Unitframe", "Swing", key, "Scale" }, min = 0.5, max = 2, step = 0.05, apply = ApplySwing, dependsOn = SWING_DEP }
		list[#list + 1] = { kind = "slider", label = L["Opacity"], path = { "Unitframe", "Swing", key, "Alpha" }, min = 0.1, max = 1, step = 0.05, apply = ApplySwing, dependsOn = SWING_DEP }
		list[#list + 1] = { kind = "check", label = L["Show Bar Title"], path = { "Unitframe", "Swing", key, "ShowTitle" }, apply = ApplySwing, dependsOn = SWING_DEP }
		list[#list + 1] = { kind = "check", label = L["Show Time"], path = { "Unitframe", "Swing", key, "ShowTime" }, apply = ApplySwing, dependsOn = SWING_DEP }
		list[#list + 1] = { kind = "color", label = L["Bar Color"], path = { "Unitframe", "Swing", key, "Color" }, apply = ApplySwing, dependsOn = SWING_DEP }
	end
	return list
end

-- Everything but the master switch applies live.
local function ApplyRange()
	local range = K:GetModule("RangeDisplay", true)
	if range and range.ApplySettings then
		range:ApplySettings()
	end
end

local RANGE_DEP = { "Unitframe", "RangeDisplay", "Enable" }

-- Everything but the master switch applies live.
local function ApplyTracker()
	local tracker = K:GetModule("QuestTracker", true)
	if tracker and tracker.ApplySettings then
		tracker:ApplySettings()
	end
end

local TRACKER_DEP = { "QuestTracker", "Enable" }
local TRACKER_PLACES = {
	{ text = L["Show"], value = "SHOW" },
	{ text = L["Fold"], value = "FOLD" },
	{ text = L["Hide"], value = "HIDE" },
}

local function RangeControls()
	return {
		{ kind = "check", label = L["Enable Range Display"], path = { "Unitframe", "RangeDisplay", "Enable" }, since = "1.1.3", reload = true, tooltip = L["A bar with the distance to your target in yards. Green when your main attack reaches, yellow when something else of yours does or you are too close for your ranged attack, red when nothing does, grey when the game cannot tell. Move it in Move UI."] },
		{ kind = "dropdown", label = L["Main Attack"], path = { "Unitframe", "RangeDisplay", "Mode" }, since = "1.1.3", apply = ApplyRange, dependsOn = RANGE_DEP, options = {
			{ text = L["Auto"], value = "auto" },
			{ text = L["Melee"], value = "melee" },
			{ text = L["Ranged"], value = "ranged" },
		}, tooltip = L["Which attack turns the bar green. Auto picks melee for warriors, rogues, paladins and druids in cat or bear form, and your ranged attack for everyone else."] },
		{ kind = "check", label = L["Friendly Targets"], path = { "Unitframe", "RangeDisplay", "Friendly" }, since = "1.1.3", apply = ApplyRange, dependsOn = RANGE_DEP, tooltip = L["Also show the bar for friendly targets, measured with your helpful spells. In combat the game only answers for spells, so the bands are wider."] },
		{ kind = "check", label = L["Only in Combat"], path = { "Unitframe", "RangeDisplay", "CombatOnly" }, since = "1.1.3", apply = ApplyRange, dependsOn = RANGE_DEP },
		{ kind = "slider", label = L["Width"], path = { "Unitframe", "RangeDisplay", "Width" }, min = 60, max = 400, step = 2, since = "1.1.3", apply = ApplyRange, dependsOn = RANGE_DEP },
		{ kind = "slider", label = L["Height"], path = { "Unitframe", "RangeDisplay", "Height" }, min = 12, max = 40, step = 1, since = "1.1.3", apply = ApplyRange, dependsOn = RANGE_DEP },
		{ kind = "slider", label = L["Font Size"], path = { "Unitframe", "RangeDisplay", "FontSize" }, min = 8, max = 24, step = 1, since = "1.1.3", apply = ApplyRange, dependsOn = RANGE_DEP },
	}
end

local function ApplyTotemRow()
	local frame = _G.KKUI_Player
	local totems = frame and frame.Totems
	if totems and totems.ForceUpdate then
		totems:ForceUpdate()
	end
end

-- Recolors every live frame, so a picker change shows without a reload.
local function ApplyUnitColors()
	if K.ApplyUnitColors then
		K.ApplyUnitColors()
	end
	local uf = K:GetModule("UnitFrames", true)
	if uf and uf.all then
		for _, frame in ipairs(uf.all) do
			if frame.UpdateAllElements then
				frame:UpdateAllElements("KKUI_ColorUpdate")
			end
		end
	end
	-- The nameplates are not in that list.
	local plates = K:GetModule("Nameplates", true)
	if plates and plates.ApplySettings then
		plates:ApplySettings()
	end
end

local function ColorControls()
	local list = { { kind = "header", label = L["Power Colors"] } }
	local powers = {
		{ "MANA", L["Mana"] },
		{ "RAGE", L["Rage"] },
		{ "ENERGY", L["Energy"] },
		{ "FOCUS", L["Focus"] },
	}
	for _, p in ipairs(powers) do
		list[#list + 1] = { kind = "color", label = p[2], path = { "Unitframe", "PowerColors", p[1] }, apply = ApplyUnitColors }
	end

	list[#list + 1] = { kind = "header", label = L["Reaction Colors"] }
	local reactions = {
		{ 2, L["Hostile"] },
		{ 3, L["Unfriendly"] },
		{ 4, L["Neutral"] },
		{ 5, L["Friendly"] },
		{ 8, L["Exalted"] },
	}
	for _, r in ipairs(reactions) do
		list[#list + 1] = { kind = "color", label = r[2], path = { "Unitframe", "ReactionColors", r[1] }, apply = ApplyUnitColors }
	end
	return list
end

local function SharedPortraitOn()
	return C.Unitframe.Portrait and true or false
end

-- opts flags which optional rows the unit has. Everything below the enable toggle
-- grays out while the unit is off.
local function UnitControls(key, opts)
	opts = opts or {}
	local dep = { "Unitframe", key, "Enable" }
	-- These apply live, except where the new value asks for a part that was not
	-- built at login: a power bar going to or from height zero, the big raid set.
	local function Waits(name)
		return function()
			local module = K:GetModule("UnitFrames", true)
			return module and module:NeedsReload(key, name) or false
		end
	end
	local controls = {
		{ kind = "check", label = L["Enable Frame"], path = { "Unitframe", key, "Enable" }, reload = true },
		{ kind = "slider", label = L["Width"], path = { "Unitframe", key, "Width" }, min = 60, max = 340, step = 2, apply = ApplyUnitFrames, dependsOn = dep },
		{ kind = "slider", label = L["Health Height"], path = { "Unitframe", key, "Height" }, min = 12, max = 80, step = 1, apply = ApplyUnitFrames, reload = key == "Raid" and Waits("Height") or nil, dependsOn = dep },
	}

	local function Add(control)
		controls[#controls + 1] = control
	end

	if opts.power then
		Add({ kind = "check", label = L["Show Power Bar"], path = { "Unitframe", key, "ShowPower" }, reload = true, dependsOn = dep, tooltip = L["Hide the power bar for this frame and let the health bar fill the space."] })
		Add({ kind = "slider", label = L["Power Height"], path = { "Unitframe", key, "PowerHeight" }, min = 0, max = 30, step = 1, apply = ApplyUnitFrames, reload = Waits("PowerHeight"), dependsOn = dep })
	end
	if opts.powerHeight then
		Add({ kind = "slider", label = L["Power Height"], path = { "Unitframe", key, "PowerHeight" }, min = 0, max = 30, step = 1, apply = ApplyUnitFrames, reload = Waits("PowerHeight"), dependsOn = dep })
	end
	if opts.powerMode then
		Add({ kind = "dropdown", label = L["Power Bar"], path = { "Unitframe", key, "PowerMode" }, options = {
			{ text = L["All Powers"], value = "All" },
			{ text = L["Mana Only"], value = "Mana" },
			{ text = L["Healers Only"], value = "Healer" },
			{ text = L["None"], value = "None" },
		}, reload = true, dependsOn = dep, tooltip = L["Which members show a power bar. Mana Only shows it for anyone using mana. Healers Only shows it for members with the healer role. Everyone else gets the full height for health."] })
		Add({ kind = "slider", label = L["Power Spacing"], path = { "Unitframe", key, "PowerGap" }, min = 0, max = 12, step = 1, apply = ApplyUnitFrames, dependsOn = dep, tooltip = L["Gap between the health and power bars."] })
	end
	if opts.buffs then
		Add({ kind = "check", label = L["Show Buffs"], path = { "Unitframe", key, "Buffs" }, reload = true, dependsOn = dep })
		Add({ kind = "check", label = L["Buffs Above the Frame"], path = { "Unitframe", key, "BuffsAbove" }, since = "1.1.9", reload = true, dependsOn = { "Unitframe", key, "Buffs" }, tooltip = L["Put the buffs in the row above the frame, after the debuffs, so nothing hangs below it. Handy when the frame sits right above the action bars."] })
	end
	-- Party in the raid look takes what this grays out from the raid settings.
	local raidLook = opts.raidStyle and { "Unitframe", key, "RaidStyle" } or nil
	if opts.debuffs then
		Add({ kind = "check", label = L["Show Debuffs"], path = { "Unitframe", key, "Debuffs" }, reload = true, dependsOn = dep, disabledWhen = raidLook })
	end
	-- Which auras a row shows. The game does the sorting, see Elements/Auras.lua.
	local function AddFilter(name, label, row, options, tooltip, reload)
		Add({ kind = "dropdown", label = label, path = { "Unitframe", key, name }, options = options, since = "1.1.25", apply = not reload and ApplyUnitFrames or nil, reload = reload, dependsOn = { "Unitframe", key, row }, disabledWhen = raidLook, tooltip = tooltip })
	end
	local all, mine = { text = L["All"], value = "All" }, { text = L["Only Your Own"], value = "Mine" }
	local dispel = { text = L["What Your Group Can Dispel"], value = "Dispel" }
	local follow = { text = L["Follow General"], value = "Default" }
	if opts.buffs and opts.reaction then
		AddFilter("BuffFilter", L["Buffs on Friends"], "Buffs", { all, mine, { text = L["What You Can Cast"], value = "Castable" } }, L["Which buffs show while the unit is friendly."])
		AddFilter("EnemyBuffFilter", L["Buffs on Enemies"], "Buffs", { all, dispel }, L["Which buffs show while the unit is an enemy."])
	elseif opts.buffs then
		AddFilter("BuffFilter", L["Buffs Shown"], "Buffs", { all, mine }, L["Which of your buffs show at this frame. The display by the minimap has its own list, Hidden Buffs."])
	end
	if opts.debuffs and opts.reaction then
		AddFilter("DebuffFilter", L["Debuffs on Friends"], "Debuffs", { all, dispel }, L["Which debuffs show while the unit is friendly."])
		AddFilter("EnemyDebuffFilter", L["Debuffs on Enemies"], "Debuffs", { follow, all, mine }, L["Which debuffs show on an enemy. Follow General uses Only My Debuffs under Elements, Auras."])
	elseif opts.debuffs and (key == "Boss" or key == "Arena") then
		AddFilter("EnemyDebuffFilter", L["Debuffs Shown"], "Debuffs", { follow, all, mine }, L["Which debuffs show on an enemy. Follow General uses Only My Debuffs under Elements, Auras."])
	elseif opts.debuffs and key == "Player" then
		AddFilter("DebuffFilter", L["Debuffs Shown"], "Debuffs", { all, dispel }, L["Which of your debuffs show at this frame."])
	elseif opts.debuffs then
		AddFilter("GroupDebuffFilter", L["Debuffs Shown"], "Debuffs", { follow, all, dispel }, L["Which debuffs show on these frames. Follow General uses Group Dispel Debuffs Only. What Your Group Can Dispel shows boss mechanics too."], true)
	end
	if opts.raidText then
		Add({ kind = "dropdown", label = L["Health Text"], path = { "Unitframe", key, "HealthText" }, options = {
			{ text = L["None"], value = "None" },
			{ text = L["Missing Health"], value = "Deficit" },
			{ text = L["Percent"], value = "Percent" },
			{ text = L["Current"], value = "Current" },
		}, apply = ApplyUnitFrames, dependsOn = dep, tooltip = L["A health value under the name. Missing Health shows what is lost and disappears at full health."] })
		Add({ kind = "slider", label = L["Name Length"], path = { "Unitframe", key, "NameLength" }, min = 3, max = 12, step = 1, apply = RefreshTags("kkui:nameshort"), dependsOn = dep, tooltip = L["How many letters of a name show."] })
	end
	if opts.partyText then
		Add({ kind = "dropdown", label = L["Health Text"], path = { "Unitframe", key, "HealthText" }, options = {
			{ text = L["Follow General"], value = "Default" },
			{ text = L["None"], value = "None" },
			{ text = L["Missing Health"], value = "Deficit" },
			{ text = L["Percent"], value = "Percent" },
			{ text = L["Current"], value = "Current" },
		}, apply = ApplyUnitFrames, dependsOn = dep, since = "1.0.0-beta7", tooltip = L["The health value on each party frame. Follow General uses the Health Text from the general unit frame settings."] })
		Add({ kind = "slider", label = L["Name Length"], path = { "Unitframe", key, "NameLength" }, min = 0, max = 30, step = 1, apply = RefreshTags("kkui:nameparty"), dependsOn = dep, since = "1.0.0-beta7", tooltip = L["Zero follows the shared Name Length."] })
	end
	if opts.debuffSize then
		Add({ kind = "slider", label = L["Debuff Size"], path = { "Unitframe", key, "DebuffSize" }, min = 10, max = 26, step = 1, apply = ApplyUnitFrames, dependsOn = dep })
		Add({ kind = "slider", label = L["Debuff Count"], path = { "Unitframe", key, "DebuffCount" }, min = 1, max = 6, step = 1, apply = ApplyUnitFrames, dependsOn = dep, since = "1.1.12", tooltip = L["How many debuffs each frame shows in its one row. A count wider than the frame shows as many as fit across it."] })
	end
	if opts.portrait then
		-- Only matters while the general Show Portrait is on.
		Add({ kind = "check", label = L["Show Portrait"], path = { "Unitframe", key, "Portrait" }, reload = true, dependsOn = dep, enabledWhen = SharedPortraitOn, whenReason = L["Turn on Show Portrait in the general unit frame settings."] })
	end
	if opts.portraitStyle then
		Add({
			kind = "dropdown",
			label = L["Portrait Style"],
			path = { "Unitframe", key, "PortraitStyle" },
			options = {
				{ text = L["Follow General"], value = "Default" },
				{ text = L["3D Model"], value = "3D" },
				{ text = L["2D Portrait"], value = "2D" },
				{ text = L["Class Icon"], value = "Class" },
				{ text = L["Class Icon v2"], value = "ClassArt" },
				{ text = L["Class Icon Crayon"], value = "ClassCrayon" },
			},
			reload = true,
			dependsOn = dep,
			enabledWhen = function()
				return SharedPortraitOn() and C.Unitframe[key].Portrait and true or false
			end,
			whenReason = L["Turn on Show Portrait here and in the general unit frame settings."],
			since = "1.1.4",
			tooltip = L["The portrait look for these frames alone. Follow General uses the Portrait Style from the general unit frame settings."],
		})
	end
	if opts.raidStyle then
		Add({ kind = "check", label = L["Raid-Style Frames"], path = { "Unitframe", key, "RaidStyle" }, reload = true, dependsOn = dep, tooltip = L["Use compact raid frames for the party, five healing frames that match the raid look and use the raid settings."] })
	end
	if opts.pvp then
		Add({ kind = "check", label = L["Show PvP Icon"], path = { "Unitframe", key, "PvPIcon" }, reload = true, dependsOn = dep, since = key == "Focus" and "1.1.22" or nil, tooltip = key == "Player" and L["The faction or free for all badge beside the portrait while you are flagged for PvP, with the time until the flag drops."] or L["The faction or free for all badge beside the portrait while the unit is flagged for PvP."] })
	end
	if opts.groupStatus then
		Add({ kind = "check", label = L["Show Group Icons"], path = { "Unitframe", key, "GroupStatus" }, since = "1.1.22", reload = true, dependsOn = dep, tooltip = key == "Player" and L["The crown while you lead the group, your answer to a ready check, and your group's number in a raid."] or L["The crown while this player leads a group."] })
	end
	if opts.threat then
		Add({ kind = "check", label = L["Show Threat"], path = { "Unitframe", key, "Threat" }, since = "1.1.0", reload = true, dependsOn = dep, tooltip = L["Your share of the target's threat at the left end of its health bar, colored by threat state. 100 means you have or are about to pull it. Shown in a group or with a pet. When the game hides the value, for example on a boss, nothing shows."] })
	end
	if opts.powerTick then
		Add({ kind = "check", label = L["Regen Tick Spark"], path = { "Unitframe", key, "PowerTick" }, reload = true, dependsOn = dep, tooltip = L["A spark that sweeps across your power bar and reaches the end when your next mana or energy tick lands. It stays hidden while your power refills smoothly, as it does on Forever, since there is no tick to show."] })
		Add({ kind = "check", label = L["Five Second Rule"], path = { "Unitframe", key, "FiveSecondRule" }, since = "1.0.0-beta7", reload = true, dependsOn = dep, tooltip = L["After you cast a spell that costs mana, a gold spark sweeps the mana bar for five seconds with the time left on its left edge. Spirit regen is paused until it finishes."] })
		Add({ kind = "check", label = L["Cast Cost Preview"], path = { "Unitframe", key, "CostPrediction" }, since = "1.1.2", reload = true, dependsOn = dep, tooltip = L["While you cast, the part of your power bar the spell will use is marked at the end of the bar."] })
	end
	if opts.totems then
		Add({ kind = "check", label = L["Show Totems"], path = { "Unitframe", key, "Totems" }, reload = true, dependsOn = dep, tooltip = L["Shamans only. A row of four bars above the frame, one per element, each draining as its totem runs out. The row fades out while no totem is down."] })
		Add({ kind = "check", label = L["Totem Icons"], path = { "Unitframe", key, "TotemIcons" }, since = "1.1.15", dependsOn = { "Unitframe", key, "Totems" }, tooltip = L["Show each totem's icon faintly across its bar. Turn it off for plain bars in the element's color."], apply = ApplyTotemRow })
	end
	if opts.happiness then
		Add({ kind = "check", label = L["Show Pet Happiness"], path = { "Unitframe", key, "Happiness" }, reload = true, dependsOn = dep, tooltip = L["Hunters only. The mood of your pet on its frame."] })
		Add({ kind = "check", label = L["Pet Food Menu"], path = { "Unitframe", key, "FeedMenu" }, since = "1.1.2", reload = true, dependsOn = { "Unitframe", key, "Happiness" }, tooltip = L["Hover the happiness icon for your pet's mood, damage and diet. Click it for a row of the foods in your bags that your pet will eat, then click one to feed it. Out of combat only."] })
	end
	if opts.name then
		Add({ kind = "check", label = L["Show Name"], path = { "Unitframe", key, "ShowName" }, reload = true, dependsOn = dep })
		Add({ kind = "check", label = L["Show Level"], path = { "Unitframe", key, "ShowLevel" }, since = "1.1.7", reload = true, dependsOn = dep, tooltip = L["Your level above the portrait, or before your name when the portrait is over the health bar."] })
		Add({ kind = "check", label = L["Hide Level at Max"], path = { "Unitframe", key, "HideMaxLevel" }, since = "1.1.24", dependsOn = { "Unitframe", key, "ShowLevel" }, apply = RefreshTags("kkui:playerlevel"), tooltip = L["Hide your level on the player frame once you reach the highest level."] })
	end
	if opts.classPower then
		Add({ kind = "check", label = L["Show Class Resource"], path = { "Unitframe", key, "ClassPower" }, reload = true, dependsOn = dep, tooltip = L["Combo points, for rogues and druids in cat form."] })
		Add({ kind = "check", label = L["Show Additional Power"], path = { "Unitframe", key, "AdditionalPower" }, reload = true, dependsOn = dep, tooltip = L["The mana strip druids keep while shapeshifted."] })
	end
	if opts.showSolo then
		Add({ kind = "check", label = L["Show While Solo"], path = { "Unitframe", key, "ShowSolo" }, reload = true, dependsOn = dep })
	end
	if opts.showPlayer then
		Add({ kind = "check", label = L["Show Player"], path = { "Unitframe", key, "ShowPlayer" }, reload = true, dependsOn = dep, tooltip = L["Include your own frame in the party. Turn off if your player frame is enough."] })
	end
	if opts.roleSort then
		Add({ kind = "check", label = L["Sort by Role"], path = { "Unitframe", key, "SortByRole" }, reload = true, dependsOn = dep, tooltip = L["Order the party tanks, then healers, then damage. Members without an assigned role go last."] })
	end
	if opts.dispelHighlight then
		Add({ kind = "check", label = L["Dispel Highlight"], path = { "Unitframe", key, "DispelHighlight" }, reload = true, dependsOn = dep, since = opts.ownDispel and "1.1.22" or nil, tooltip = opts.ownDispel and L["Color the border of this frame while it has a debuff you can dispel, and wash its health bar in the same color."] or L["Color the border of any member with a debuff you can dispel, and wash their health bar in the same color."] })
	end
	if opts.bigDefensive then
		Add({ kind = "check", label = L["Show Big Defensives"], path = { "Unitframe", key, "BigDefensive" }, reload = true, dependsOn = dep, since = "1.1.22", tooltip = L["An icon in the middle of a member's frame while a strong defensive cooldown is on them. The game decides which spells count."] })
	end
	if opts.raidExtras then
		Add({ kind = "check", label = L["Show Main Tanks"], path = { "Unitframe", key, "ShowTanks" }, reload = true, dependsOn = dep, since = "1.1.22", tooltip = L["A separate list of the raid's main tanks and main assists, with what each has targeted beside them. Each can be moved on its own in Move UI."] })
		Add({ kind = "check", label = L["Show Pets"], path = { "Unitframe", key, "ShowPets" }, reload = true, dependsOn = dep, since = "1.1.22", tooltip = L["Small frames for the raid's pets, including your own. Move them in Move UI."] })
	end
	if opts.groupsPerRow then
		Add({ kind = "slider", label = L["Groups per Row"], path = { "Unitframe", key, "GroupsPerRow" }, min = 1, max = 8, step = 1, reload = true, dependsOn = dep, tooltip = L["How many raid groups sit side by side before the next row starts. Each group keeps its own column of five, so a group with open slots leaves them open. When groups grow right or left as rows, it is how many rows stack before the next column starts. With raid-wide sorting it is the number of columns, or rows, the whole list spreads across."] })
	end
	if opts.groupBy then
		Add({ kind = "dropdown", label = L["Group By"], path = { "Unitframe", key, "GroupBy" }, options = {
			{ text = L["Group"], value = "GROUP" },
			{ text = L["Class"], value = "CLASS" },
			{ text = L["Role"], value = "ROLE" },
		}, reload = true, dependsOn = dep })
	end
	if opts.groupNumber then
		Add({ kind = "check", label = L["Show Group Numbers"], path = { "Unitframe", key, "ShowGroupNumber" }, reload = true, dependsOn = dep, tooltip = L["A number above each raid group that has members in it. Only used when the raid is laid out by group."] })
	end
	if opts.raidLayout then
		Add({ kind = "check", label = L["Raid-Wide Sorting"], path = { "Unitframe", key, "RaidWide" }, reload = true, dependsOn = dep, tooltip = L["Sort the whole raid as one list spread across the columns, instead of one column per group."] })
		Add({ kind = "dropdown", label = L["Order Within Group"], path = { "Unitframe", key, "SortBy" }, options = {
			{ text = L["Group Order"], value = "INDEX" },
			{ text = L["Name"], value = "NAME" },
		}, reload = true, dependsOn = dep })
		Add({ kind = "dropdown", label = L["Sort Direction"], path = { "Unitframe", key, "SortDirection" }, options = {
			{ text = L["Ascending"], value = "ASC" },
			{ text = L["Descending"], value = "DESC" },
		}, reload = true, dependsOn = dep })
		Add({ kind = "dropdown", label = L["Growth Direction"], path = { "Unitframe", key, "Orientation" }, options = {
			{ text = L["Down, then Right"], value = "DOWN_RIGHT" },
			{ text = L["Down, then Left"], value = "DOWN_LEFT" },
			{ text = L["Up, then Right"], value = "UP_RIGHT" },
			{ text = L["Up, then Left"], value = "UP_LEFT" },
			{ text = L["Right, then Down"], value = "RIGHT_DOWN" },
			{ text = L["Right, then Up"], value = "RIGHT_UP" },
			{ text = L["Left, then Down"], value = "LEFT_DOWN" },
			{ text = L["Left, then Up"], value = "LEFT_UP" },
		}, reload = true, dependsOn = dep, tooltip = L["Down and Up keep each group a column of five. Right and Left make each group a row of five. The second word is where the next column or row goes."] })
		Add({ kind = "check", label = L["Shorter Frames in Big Raids"], path = { "Unitframe", key, "BigRaid" }, reload = true, dependsOn = dep, since = "1.1.16", tooltip = L["From 21 players up, the raid frames switch to their own health height so a 40 person raid takes less room. Width and everything else stay the same. /kk test bigraid shows them."] })
		Add({ kind = "slider", label = L["Big Raid Health Height"], path = { "Unitframe", key, "BigRaidHeight" }, min = 12, max = 80, step = 1, apply = ApplyUnitFrames, reload = Waits("BigRaidHeight"), dependsOn = { "Unitframe", key, "BigRaid" }, since = "1.1.16", tooltip = L["The health bar height used from 21 players up. It only applies when it is below Health Height."] })
	end
	if opts.spacing then
		Add({ kind = "slider", label = L["Frame Spacing"], path = { "Unitframe", key, "Spacing" }, min = 0, max = 40, step = 1, apply = ApplyUnitFrames, dependsOn = dep, tooltip = L["The gap between frames, above the name and castbar of the frame below."] })
	end
	if opts.groupSpacing then
		Add({ kind = "slider", label = L["Frame Spacing"], path = { "Unitframe", key, "Spacing" }, min = 0, max = 40, step = 1, apply = ApplyUnitFrames, dependsOn = dep, disabledWhen = raidLook, since = "1.0.0-beta7", tooltip = L["The gap between frames. Party in the standard look keeps it above the name and castbar of the frame below."] })
	end
	if opts.roleIcon then
		Add({ kind = "check", label = L["Show Role Icons"], path = { "Unitframe", key, "RoleIcon" }, reload = true, dependsOn = dep, disabledWhen = raidLook, since = "1.0.0-beta7", tooltip = L["The tank and healer icon in the corner of each frame."] })
	end
	if opts.partyPets then
		Add({ kind = "check", label = L["Show Pets"], path = { "Unitframe", key, "ShowPets" }, reload = true, dependsOn = dep, since = "1.1.6", tooltip = L["Small frames for party pets, including your own. Move them in Move UI."] })
		Add({ kind = "check", label = L["Show Targets"], path = { "Unitframe", key, "ShowTargets" }, reload = true, dependsOn = dep, since = "1.1.12", tooltip = L["A small frame beside each party member for what they have targeted, level with their row. Click one to target it too. Move them in Move UI."] })
	end
	if opts.castbar then
		Add({
			kind = "check",
			label = L["Show Castbar"],
			path = { "Unitframe", key, "Castbar" },
			reload = true,
			dependsOn = dep,
			enabledWhen = function()
				return C.Unitframe.Castbar.Enable
			end,
			whenReason = L["Turn on Enable Castbar under Elements, Castbar."],
			tooltip = L["Needs Enable Castbar under Elements, Castbar."],
		})
	end

	return controls
end

-- `enable` is the switch that turns a whole page off. The page list marks such a
-- page Off.
GUI.schema = {
	{
		name = "General",
		icon = "Interface/ICONS/Achievement_General",
		title = L["General"],
		columns = 2,
		controls = {
			{ kind = "header", label = L["Interface"] },
			{ kind = "check", label = L["Auto UI Scale"], path = { "General", "AutoScale" }, reload = true, apply = KeepUIScale, tooltip = L["Pick the UI scale from your screen height so text and borders stay sharp: one screen pixel per point, or two on 4K and taller screens. Turn off to set the scale yourself."] },
			{ kind = "slider", label = L["UI Scale"], path = { "General", "UIScale" }, min = 0.4, max = 1.15, step = 0.01, reload = true, disabledWhen = { "General", "AutoScale" }, tooltip = L["The UI scale used when Auto UI Scale is off. Turn off Auto UI Scale to use it. Values other than the auto one can make thin lines and edges look slightly soft."] },
			{ kind = "dropdown", label = L["Font"], path = { "General", "Font" }, media = "Fonts", options = MediaOptions(C.Media.Fonts), reload = true },
			{ kind = "check", label = L["Use Font in Blizzard Windows"], path = { "General", "BlizzardFonts" }, since = "1.1.13", reload = true, tooltip = L["Blizzard's own windows, like the quest log, mail and tooltips, use the font above too. Only the typeface changes: sizes and outlines stay as Blizzard made them, and number and chat text keep their fonts. Does nothing while the font above is the game's own."] },
			{ kind = "check", label = L["Font Outline"], path = { "General", "FontOutline" }, reload = true, tooltip = L["Draw a thin outline around the addon text so it stays readable on bright backgrounds."] },
			-- Stored under Unitframe from when only the unit frames used it.
			{ kind = "dropdown", label = L["Status Bar Texture"], path = { "Unitframe", "Texture" }, media = "Statusbars", options = BarOptions(C.Media.Statusbars), barPreview = true, since = "1.0.0-beta6", reload = true, tooltip = L["The texture on every bar the UI draws."] },
			-- Stored under Chat because it began as a chat option, and moving the
			-- path would drop the choice players already made. The money frame hook
			-- is only installed at login, so a change needs a reload.
			{ kind = "check", label = L["Coin Icons"], path = { "Chat", "CoinIcons" }, since = "1.1.18", reload = true, tooltip = L["Show gold, silver and copper with the KkthnxUI coin icons in chat, bags, tooltips and merchant money."] },
			{
				kind = "check",
				label = L["Falling Snow"],
				path = { "General", "HolidaySnow" },
				since = "1.1.19",
				apply = function()
					if K.GUI.UpdateHolidaySnow then
						K.GUI.UpdateHolidaySnow()
					end
				end,
				tooltip = L["Let it snow in this window during December."],
			},

			{ kind = "header", label = L["Messages and Support"] },
			{ kind = "check", label = L["Welcome Message"], path = { "General", "WelcomeMessage" }, tooltip = L["Print the version and a short tip in chat when you log in."] },
			{ kind = "check", label = L["New Version Notice"], path = { "General", "VersionCheck" }, reload = true, since = "1.1.3", tooltip = L["Print one line in chat when someone in your guild or group runs a newer KkthnxUI. Your version is shared with them the same way, outside combat."] },
			{
				kind = "button",
				label = L["Run Setup"],
				since = "1.1.3",
				tooltip = L["Open the setup wizard for this character. Each character gets it once on its first login. Also /kk install."],
				onClick = function()
					if K.GUI and K.GUI.Hide then
						K.GUI.Hide()
					end
					if K.OpenInstaller then
						K.OpenInstaller()
					end
				end,
			},
			{
				kind = "button",
				label = L["Report a Bug"],
				tooltip = L["Open a short form that adds your version and client details, ready to copy into a bug report."],
				onClick = function()
					if K.GUI and K.GUI.Hide then
						K.GUI.Hide()
					end
					if K.ToggleBugReport then
						K.ToggleBugReport()
					end
				end,
			},
			{ kind = "header", label = L["Placement"] },
			{ kind = "description", label = L["Unlock the UI to drag frames around. Hover a frame and use the arrow keys to nudge it one pixel at a time."] },
			{
				kind = "button",
				label = L["Move UI"],
				onClick = function()
					-- In combat the movers refuse and say so, and the window stays open.
					if not InCombatLockdown() then
						K.GUI.Hide()
					end
					K.ToggleMovers(true)
				end,
			},
			{
				kind = "button",
				label = L["Reset Positions"],
				onClick = function()
					-- Clears every saved position and the undo list, so it asks first.
					K.Confirm(L["Put every frame back in its default place? This affects every character that uses this profile."], K.ResetMovers)
				end,
			},
			{ kind = "header", label = L["Border"] },
			{ kind = "dropdown", label = L["Border Style"], path = { "General", "BorderStyle" }, options = BORDER_STYLES, reload = true, tooltip = L["The border texture used around frames and panels."] },
			-- The border color options recolor live, but a debuff button with no
			-- dispel school keeps the color it was built with
			-- (Core/AuraContainer.lua), so they also ask for a reload.
			{
				kind = "check",
				label = L["Use Forever Gold"],
				path = { "General", "ForeverGold" },
				since = "1.0.0-beta6",
				reload = true,
				tooltip = L["Use the gold trim Forever puts on its own windows for every border. Your own border color comes back when this is off."],
				apply = function()
					K.RefreshBorderColors()
				end,
			},
			{
				kind = "check",
				label = L["Class Colored Border"],
				path = { "General", "ClassBorder" },
				disabledWhen = { "General", "ForeverGold" },
				since = "1.1.21",
				reload = true,
				tooltip = L["Every border takes the class color of the character you are playing."],
				apply = function()
					K.RefreshBorderColors()
				end,
			},
			{
				kind = "color",
				label = L["Border Color"],
				path = { "General", "BorderColor" },
				disabledWhen = { "General", "ForeverGold" },
				enabledWhen = function()
					return not C.General.ClassBorder
				end,
				whenReason = L["Used when class color is off."],
				reload = true,
				tooltip = L["The color of every border."],
				apply = function()
					-- The color wheel calls this on every move, and there are many borders.
					K.Coalesce("Config.BorderColor", 0.05, K.RefreshBorderColors)
				end,
			},
			{
				kind = "color",
				label = L["Backdrop Color"],
				path = { "General", "BackdropColor" },
				since = "1.1.13",
				tooltip = L["The color of the gradient behind windows, bars and panels. It keeps its fade from top to bottom and each window keeps its own opacity."],
				apply = function()
					K.RefreshBackdropColor()
				end,
			},
		},
	},

	{
		name = "ActionBar",
		icon = "Interface/ICONS/INV_Misc_Book_09",
		title = L["Action Bars"],
		tags = L["actionbar ab buttons hotkeys keybinds"],
		enable = { "ActionBar", "Enable" },
		controls = Join({
			{ kind = "header", label = L["Global"] },
			{ kind = "check", label = L["Enable Action Bars"], path = { "ActionBar", "Enable" }, tooltip = L["Replace the game's action bars with ours. Turn off to keep Blizzard's."], reload = true },
			{ kind = "check", label = L["Show Empty Button Grid"], path = { "ActionBar", "ShowGrid" }, reload = true, tooltip = L["Draw the empty slots on your bars so you can drop abilities on them."] },
			{ kind = "check", label = L["Upgrade Spell Ranks"], path = { "ActionBar", "AutoUpgradeRanks" }, reload = true, tooltip = L["When you learn a higher rank of a spell, put it on the action bar slots that hold a lower rank."] },
			{ kind = "check", label = L["Next Swing Sweep"], path = { "ActionBar", "SwingSweep" }, since = "1.1.4", reload = true, dependsOn = { "ActionBar", "Enable" }, tooltip = L["Heroic Strike, Cleave, Maul and Raptor Strike buttons show your main hand swing as a sweep, so you can see when the queued attack lands."] },
			{
				kind = "button",
				label = L["Keybind Mode"],
				tooltip = L["Marks every button that can take a key. Hover one and press a key to bind it, Escape clears it. Nothing is kept until you press Save. Also /kk bind."],
				onClick = function()
					local m = K:GetModule("ActionBars", true)
					if m and m.ToggleBindMode then
						-- In combat bind mode refuses and says so, and the window stays open.
						if not InCombatLockdown() then
							K.GUI.Hide()
						end
						m:ToggleBindMode()
					end
				end,
			},
			{ kind = "dropdown", label = L["Cast Actions On"], path = { "ActionBar", "KeyDown" }, apply = ApplyAllBars, options = {
				{ text = L["Game Setting"], value = "Default" },
				{ text = L["Key Press"], value = "Press" },
				{ text = L["Key Release"], value = "Release" },
			}, tooltip = L["When an action fires. Game Setting follows the option in the game's own Combat settings, the others override it for these bars only."] },
			{ kind = "dropdown", label = L["Out of Range"], path = { "ActionBar", "RangeColoring" }, options = {
				{ text = L["Whole Button"], value = "button" },
				{ text = L["Hotkey Only"], value = "hotkey" },
				{ text = L["None"], value = "none" },
			}, apply = ApplyAllBars, tooltip = L["How a button shows an ability that is out of range."] },
			{
				kind = "color",
				label = L["Out of Range Color"],
				path = { "ActionBar", "RangeColor" },
				apply = ApplyAllBars,
				enabledWhen = function()
					return C.ActionBar.RangeColoring ~= "none"
				end,
				whenReason = L["Pick Whole Button or Hotkey Only under Out of Range first."],
			},
			{ kind = "color", label = L["Out of Mana Color"], path = { "ActionBar", "ManaColor" }, apply = ApplyAllBars, tooltip = L["Tint used when you cannot afford an ability."] },
			{ kind = "dropdown", label = L["Proc Glow"], path = { "ActionBar", "ProcGlow" }, reload = true, options = {
				{ text = L["Match Border"], value = "Auto" },
				{ text = L["Pixel"], value = "Pixel" },
				{ text = L["Autocast Shine"], value = "Autocast" },
				{ text = L["Blizzard Default"], value = "Default" },
			}, tooltip = L["The glow shown when an ability procs. Match Border uses Pixel with the Pixel and Blank borders and Blizzard Default with the others."] },
			{ kind = "check", label = L["Cast Visuals"], path = { "ActionBar", "CastVisuals" }, since = "1.1.4", reload = true, tooltip = L["The button you cast from fills while the spell casts, flashes when it lands or is interrupted, and pulses while a spell waits for you to pick its target."] },
			{ kind = "header", label = L["Button Text"] },
			{ kind = "dropdown", label = L["Font"], path = { "ActionBar", "Font" }, media = "Fonts", options = MediaOptions(C.Media.Fonts), apply = ApplyAllBars },
			{ kind = "slider", label = L["Font Size"], path = { "ActionBar", "FontSize" }, min = 8, max = 24, step = 1, apply = ApplyAllBars },
			{ kind = "dropdown", label = L["Font Outline"], path = { "ActionBar", "FontFlag" }, options = {
				{ text = L["None"], value = "NONE" },
				{ text = L["Outline"], value = "OUTLINE" },
				{ text = L["Thick Outline"], value = "THICKOUTLINE" },
			}, apply = ApplyAllBars },
			{ kind = "header", label = L["Configure Each Bar"] },
			BarButton(L["Bar 1 (Main, bottom row)"], "Bar1", L["Your main action bar, the bottom row above the others. Bound to the Action Button keys."]),
			BarButton(L["Bar 2 (Bottom stack, middle)"], "Bar2", L["Sits directly above Bar 1. Bound to the Multi Action Bar 1 keys."]),
			BarButton(L["Bar 3 (Bottom stack, top)"], "Bar3", L["The top row of the bottom stack, above Bar 2. Bound to the Multi Action Bar 2 keys."]),
			BarButton(L["Bar 4 (Right, outer)"], "Bar4", L["The vertical bar down the right edge of the screen. Bound to the Multi Action Bar 3 keys."]),
			BarButton(L["Bar 5 (Right, inner)"], "Bar5", L["The second vertical bar, just left of Bar 4. Bound to the Multi Action Bar 4 keys."]),
			BarButton(L["Bar 6 (Extra)"], "Bar6", L["An extra bar, parked in the middle of the screen and off by default."]),
			BarButton(L["Bar 7 (Extra)"], "Bar7", L["An extra bar, parked in the middle of the screen and off by default."]),
			BarButton(L["Bar 8 (Extra)"], "Bar8", L["An extra bar, parked in the middle of the screen and off by default."]),
			{ kind = "header", label = L["Pet, Stance and Other Bars"] },
			ExtraButton(L["Pet Bar"], "ActionBar_PetBar", AuxBarControls("PetBar"), L["The bar for your pet's abilities, shown while you have a controllable pet."]),
			ExtraButton(L["Stance Bar"], "ActionBar_StanceBar", AuxBarControls("StanceBar"), L["The bar for your stances and forms, shown for classes that have them."]),
			ExtraButton(L["Aspect Bar"], "ActionBar_AspectBar", AuxBarControls("AspectBar", L["Each aspect has its own key binding, set with /kk bind or the game's key bindings."]), L["Your hunter aspects on a bar of their own, with the one on you marked. Only the aspects you know are shown."], "1.1.6"),
			ExtraButton(L["Totem Bar"], "ActionBar_TotemBar", AuxBarControls("TotemBar", L["Turn it off to use the game's own totem bar instead."]), L["Shamans only. The game's totem bar in the KkthnxUI style, with a slot for each element and the call and recall buttons once you know them. Point at a slot and click the arrow above it to pick its totem. Right click a slot to dismiss its totem."], "1.1.11"),
			ExtraButton(L["Possess Bar"], "ActionBar_PossessBar", AuxBarControls("PossessBar"), L["The small bar that appears while you are controlling another unit, such as a mind control or a vehicle eject."]),
			{ kind = "check", label = L["Extra Buttons"], path = { "ActionBar", "ExtraBar", "Enable" }, reload = true, tooltip = L["Restyle the extra action and zone ability buttons where the game has them. Move them from Move UI."] },
			{ kind = "check", label = L["Quest Item Button"], path = { "ActionBar", "QuestButton", "Enable" }, since = "1.1.2", reload = true, tooltip = L["A button that holds the usable item of the nearest quest in your zone. Set its key under Key Bindings, AddOns, KkthnxUI. Move it in Move UI, and type /kk questtest to preview it."] },
		}),
	},

	{
		name = "Unitframe",
		icon = "Interface/ICONS/Achievement_Character_Human_Male",
		title = L["Unit Frames"],
		tags = L["uf player target focus pet party raid boss arena"],
		enable = { "Unitframe", "Enable" },
		controls = {
			{ kind = "header", label = L["Global"], tab = L["General"] },
			{ kind = "check", label = L["Enable Unit Frames"], path = { "Unitframe", "Enable" }, tooltip = L["Replace the game's player, target, party and raid frames with ours. Turn off to keep Blizzard's."], reload = true },
			{ kind = "check", label = L["Smooth Bar Animation"], path = { "Unitframe", "Smooth" }, dependsOn = { "Unitframe", "Enable" }, apply = ApplyUnitFrames },

			{ kind = "header", label = L["Colors and Threat"] },
			{ kind = "dropdown", label = L["Health Color"], path = { "Unitframe", "HealthColor" }, dependsOn = { "Unitframe", "Enable" }, since = "1.1.8", options = {
				{ text = L["Default"], value = "Default" },
				{ text = L["Class"], value = "Class" },
				{ text = L["Gradient"], value = "Gradient" },
				{ text = L["Dark"], value = "Dark" },
			}, reload = true, tooltip = L["Default is a plain green bar. Class colors players by class and NPCs by reaction. Gradient runs from green at full health to red when low. Dark draws a charcoal bar over light gray and moves the class or reaction color to the power bar."] },
			{ kind = "check", label = L["Class Colored Health Border"], path = { "Unitframe", "ClassColorBorder" }, dependsOn = { "Unitframe", "Enable" }, apply = RefreshHealthBorders, tooltip = L["The border of a health bar takes the class color of the unit it shows. Threat still takes it over while you have aggro."] },
			{ kind = "check", label = L["Threat Health Color"], path = { "Unitframe", "ThreatHealthColor" }, dependsOn = { "Unitframe", "Enable" }, apply = ApplyUnitFrames, tooltip = L["Color enemy health bars on unit frames by your threat, aware of your role, instead of by reaction."] },
			{ kind = "check", label = L["Colored Bar Backdrop"], path = { "Unitframe", "BarBackdrop" }, reload = true, tooltip = L["Tints the empty part of a bar with a dark version of its color, so a nearly dead unit still reads at a glance."] },

			{ kind = "header", label = L["Display"] },
			{ kind = "check", label = L["Heal Prediction"], path = { "Unitframe", "HealthPrediction" }, dependsOn = { "Unitframe", "Enable" }, reload = true, tooltip = L["Shows incoming heals and absorb shields on the health bar."] },
			{ kind = "check", label = L["Range Fade"], path = { "Unitframe", "RangeFade" }, dependsOn = { "Unitframe", "Enable" }, reload = true, tooltip = L["Dim units that are out of range."] },
			{ kind = "slider", label = L["Range Fade Opacity"], path = { "Unitframe", "RangeAlpha" }, tooltip = L["How faint a frame gets when its player is out of your range. Lower is fainter."], min = 0.1, max = 0.9, step = 0.05, apply = ApplyUnitFrames, dependsOn = { "Unitframe", "RangeFade" } },
			{ kind = "check", label = L["Group Dispel Debuffs Only"], path = { "Unitframe", "GroupDispelOnly" }, dependsOn = { "Unitframe", "Enable" }, reload = true, tooltip = L["On pet, party and raid frames show only debuffs your group can dispel, plus boss mechanics."] },
			{ kind = "check", label = L["Aura Watch"], path = { "Unitframe", "AuraWatch" }, dependsOn = { "Unitframe", "Enable" }, reload = true, tooltip = L["Corner dots on party and raid frames that light up for your class heals over time."] },
			{
				kind = "list",
				entry = "watch",
				name = "List_AuraWatch",
				label = L["Aura Watch Spells"],
				path = { "Unitframe", "AuraWatchDots", K.Class },
				since = "1.1.25",
				dependsOn = { "Unitframe", "AuraWatch" },
				page = function(...)
					return K.GUI.BuildAuraWatchPage(...)
				end,
				tooltip = L["The buffs that light a dot, with its place and color. Every rank of a spell counts. Each class keeps its own list."],
				help = L["Pick one of your buffs or type a spell ID. Click the small frame in a row to set the dot's place and whose buffs count. Click the color beside it to change the color."],
				apply = function()
					local frames = K:GetModule("UnitFrames", true)
					if frames and frames.RefreshAuraWatch then
						frames:RefreshAuraWatch()
					end
				end,
			},

			{ kind = "header", label = L["Quests"] },
			{ kind = "check", label = L["Questie Target Icon"], path = { "Unitframe", "QuestieTargetIcon" }, dependsOn = { "Unitframe", "Enable" }, since = "1.0.0", reload = true, tooltip = L["With Questie loaded, show its objective icon beside the target frame when your target is part of one of your quests."] },

			{ kind = "header", label = L["Text"] },
			{ kind = "dropdown", label = L["Health Text"], path = { "Unitframe", "HealthFormat" }, dependsOn = { "Unitframe", "Enable" }, options = TEXT_FORMATS, apply = ApplyUnitFrames, tooltip = L["How the health value shows on unit frames. Party and raid frames have their own setting."] },
			{ kind = "dropdown", label = L["Power Text"], path = { "Unitframe", "PowerFormat" }, dependsOn = { "Unitframe", "Enable" }, options = TEXT_FORMATS, apply = ApplyUnitFrames, tooltip = L["How the power value shows on unit frames."] },
			{ kind = "check", label = L["Colored Names"], path = { "Unitframe", "NameColor" }, dependsOn = { "Unitframe", "Enable" }, apply = RefreshTags("kkui:namecolor"), tooltip = L["Class color for players, reaction color for everything else."] },
			{
				kind = "slider",
				label = L["Name Length"],
				path = { "Unitframe", "NameLength" },
				enabledWhen = NamesUsed,
				whenReason = L["Turn on unit frames or nameplates first."],
				min = 0,
				max = 30,
				step = 1,
				apply = function()
					RefreshTags("kkui:name")()
					-- Party names fall back to this length when their own is zero.
					RefreshTags("kkui:nameparty")()
					RefreshTags("kkui:firstname")()
				end,
				tooltip = L["Zero shows the full name."],
			},
			{
				kind = "check",
				label = L["First Name Only"],
				path = { "Unitframe", "FirstNameOnly" },
				enabledWhen = NamesUsed,
				whenReason = L["Turn on unit frames or nameplates first."],
				since = "1.1.1",
				apply = function()
					RefreshTags("kkui:name")()
					RefreshTags("kkui:nameparty")()
				end,
				tooltip = L["Show players by their first name and leave the surname off, on unit frames, party frames and nameplates. Raid frames always show the first name."],
			},

			{ kind = "header", label = L["Portrait"] },
			{ kind = "check", label = L["Show Portrait"], path = { "Unitframe", "Portrait" }, dependsOn = { "Unitframe", "Enable" }, reload = true },
			{ kind = "dropdown", label = L["Portrait Style"], path = { "Unitframe", "PortraitStyle" }, options = {
				{ text = L["3D Model"], value = "3D" },
				{ text = L["2D Portrait"], value = "2D" },
				{ text = L["Class Icon"], value = "Class" },
				{ text = L["Class Icon v2"], value = "ClassArt" },
				{ text = L["Class Icon Crayon"], value = "ClassCrayon" },
			}, reload = true, dependsOn = { "Unitframe", "Portrait" } },
			{ kind = "dropdown", label = L["Portrait Position"], path = { "Unitframe", "PortraitPosition" }, since = "1.1.7", options = {
				{ text = L["Beside the Frame"], value = "Beside" },
				{ text = L["Over the Health Bar"], value = "Overlay" },
			}, reload = true, dependsOn = { "Unitframe", "Portrait" }, tooltip = L["Over the Health Bar fades the 3D model into the bar instead of a box beside it, so frames take less room. The level then shows before the name. A 2D portrait or class icon always keeps its box."] },
			{
				kind = "slider",
				label = L["Overlay Opacity"],
				path = { "Unitframe", "PortraitOverlayAlpha" },
				min = 0.1,
				max = 1,
				step = 0.05,
				since = "1.1.7",
				apply = ApplyUnitFrames,
				dependsOn = { "Unitframe", "Portrait" },
				enabledWhen = function()
					return C.Unitframe.PortraitPosition == "Overlay"
				end,
				whenReason = L["Set Portrait Position to Over the Health Bar."],
				tooltip = L["How strongly the portrait shows on the health bar. Only used when the portrait is over the health bar."],
			},
			{ kind = "check", label = L["Class Icons for Players Only"], path = { "Unitframe", "ClassIconPlayersOnly" }, since = "1.1.18", apply = ApplyUnitFrames, dependsOn = { "Unitframe", "Portrait" }, tooltip = L["With a class icon portrait style, players show their class and NPCs and mobs show their 2D portrait. Turn it off to show a class icon on every unit that has a class."] },

			-- The frames you always have up, then the ones tied to a target, then
			-- the group frames. Shared settings sit in their own block at the end.
			{ kind = "header", label = L["Your Frames"], tab = L["Frames"] },
			ExtraButton(L["Player"], "UF_Player", UnitControls("Player", { groupStatus = true, dispelHighlight = true, ownDispel = true, power = true, buffs = true, debuffs = true, classPower = true, name = true, pvp = true, powerTick = true, totems = true }), L["Your own frame, including combo points for rogues and druids."]),
			ExtraButton(L["Pet"], "UF_Pet", UnitControls("Pet", { dispelHighlight = true, ownDispel = true, power = true, debuffs = true, happiness = true }), L["Your pet's frame, shown only while you have one out."]),

			{ kind = "header", label = L["Target Frames"] },
			ExtraButton(L["Target"], "UF_Target", UnitControls("Target", { reaction = true, groupStatus = true, power = true, buffs = true, debuffs = true, pvp = true, threat = true }), L["Whatever you currently have targeted."]),
			ExtraButton(L["Target of Target"], "UF_ToT", UnitControls("TargetOfTarget", { power = true }), L["Who your target is targeting, which is how you spot what a boss is attacking."]),
			ExtraButton(L["Focus Frame"], "UF_Focus", UnitControls("Focus", { reaction = true, groupStatus = true, buffs = true, pvp = true, power = true, debuffs = true }), L["Your focus target, set with the focus keybind or the unit menu."]),
			ExtraButton(L["Focus Target"], "UF_FocusTarget", UnitControls("FocusTarget", { power = true }), L["Who your focus is targeting."]),

			{ kind = "header", label = L["Group Frames"] },
			ExtraButton(L["Party"], "UF_Party", UnitControls("Party", { bigDefensive = true, power = true, debuffs = true, portrait = true, portraitStyle = true, showSolo = true, showPlayer = true, roleSort = true, dispelHighlight = true, castbar = true, raidStyle = true, partyText = true, groupSpacing = true, roleIcon = true, partyPets = true }), L["Frames for a five person party."]),
			ExtraButton(L["Raid"], "UF_Raid", UnitControls("Raid", { bigDefensive = true, raidExtras = true, powerHeight = true, powerMode = true, debuffs = true, debuffSize = true, raidText = true, groupsPerRow = true, groupBy = true, groupNumber = true, raidLayout = true, dispelHighlight = true, groupSpacing = true, roleIcon = true }), L["Frames for a raid group, with their own layout and grouping options."]),
			ExtraButton(L["Boss"], "UF_Boss", UnitControls("Boss", { power = true, debuffs = true, spacing = true, castbar = true, portrait = true }), L["The boss frames that appear during an encounter."]),
			ExtraButton(L["Arena"], "UF_Arena", UnitControls("Arena", { power = true, debuffs = true, spacing = true, castbar = true, portrait = true, pvp = true }), L["Enemy frames for battleground flag carriers and arena opponents. They replace the game's own."], "1.1.7"),

			{ kind = "header", label = L["Shared"] },
			ExtraButton(L["Frame Colors"], "UF_Colors", ColorControls(), L["Health, power and reaction colors used across every unit frame."]),
			{
				kind = "button",
				label = L["Toggle Test Frames"],
				tooltip = L["Show every unit frame filled with placeholder data so you can position and style them without a target or a group."],
				onClick = function()
					local uf = K:GetModule("UnitFrames", true)
					if uf and uf.ToggleTest then
						uf:ToggleTest()
					end
				end,
			},
			{
				kind = "button",
				label = L["Toggle Raid Test Frames"],
				since = "1.1.16",
				tooltip = L["Show the raid frames alone, filled with placeholder data, so you can judge their size and layout without a raid. The same as /kk test raid."],
				onClick = function()
					local uf = K:GetModule("UnitFrames", true)
					if uf and uf.ToggleTest then
						uf:ToggleTest("raid")
					end
				end,
			},

			{ kind = "header", label = L["Elements"], tab = L["Elements"] },
			ExtraButton(L["Auras"], "UF_Auras", {
				{ kind = "slider", label = L["Buff Size"], path = { "Unitframe", "Auras", "BuffSize" }, min = 16, max = 40, step = 1, apply = ApplyUnitFrames },
				{ kind = "slider", label = L["Debuff Size"], path = { "Unitframe", "Auras", "DebuffSize" }, min = 16, max = 40, step = 1, apply = ApplyUnitFrames },
				{ kind = "slider", label = L["Auras per Row"], path = { "Unitframe", "Auras", "PerRow" }, min = 3, max = 12, step = 1, apply = ApplyUnitFrames },
				{ kind = "slider", label = L["Aura Spacing"], path = { "Unitframe", "Auras", "Spacing" }, min = 0, max = 12, step = 1, apply = ApplyUnitFrames },
				{ kind = "slider", label = L["Max Buffs"], path = { "Unitframe", "Auras", "NumBuffs" }, min = 1, max = 40, step = 1, apply = ApplyUnitFrames },
				{ kind = "slider", label = L["Max Debuffs"], path = { "Unitframe", "Auras", "NumDebuffs" }, min = 1, max = 40, step = 1, apply = ApplyUnitFrames },
				{ kind = "check", label = L["Only My Debuffs"], path = { "Unitframe", "Auras", "OnlyPlayerDebuffs" }, tooltip = L["On enemies, show only the debuffs you cast. You and friendly units still show all of theirs."], apply = ApplyUnitFrames },
			}),
			ExtraButton(L["Class Resource"], "UF_ClassPower", {
				{ kind = "slider", label = L["Height"], path = { "Unitframe", "ClassPower", "Height" }, min = 6, max = 30, step = 1, apply = ApplyUnitFrames },
				{ kind = "slider", label = L["Segment Spacing"], path = { "Unitframe", "ClassPower", "Spacing" }, min = 0, max = 12, step = 1, apply = ApplyUnitFrames },
			}),
			ExtraButton(L["Castbar"], "UF_Castbar", {
				{ kind = "check", label = L["Enable Castbar"], path = { "Unitframe", "Castbar", "Enable" }, reload = true },
				{ kind = "check", label = L["Show Cast Icon"], path = { "Unitframe", "Castbar", "ShowIcon" }, apply = ApplyUnitFrames, dependsOn = CASTBAR_DEP },
				{ kind = "check", label = L["Show Cast Timer"], path = { "Unitframe", "Castbar", "ShowTimer" }, apply = ApplyUnitFrames, dependsOn = CASTBAR_DEP },
				{ kind = "check", label = L["Show Spark"], path = { "Unitframe", "Castbar", "ShowSpark" }, apply = ApplyUnitFrames, dependsOn = CASTBAR_DEP },
				{ kind = "check", label = L["Show Latency"], path = { "Unitframe", "Castbar", "ShowLatency" }, apply = ApplyUnitFrames, dependsOn = CASTBAR_DEP, tooltip = L["Marks the window at the end of a cast where your spell is already on its way."] },
				{ kind = "check", label = L["Show Channel Ticks"], path = { "Unitframe", "Castbar", "ShowTicks" }, since = "1.1.3", apply = ApplyUnitFrames, dependsOn = CASTBAR_DEP, tooltip = L["Lines on your castbar while you channel, one where each tick of damage or healing lands."] },
				{ kind = "check", label = L["Show Pushback"], path = { "Unitframe", "Castbar", "ShowPushback" }, since = "1.1.3", apply = ApplyUnitFrames, dependsOn = CASTBAR_DEP, tooltip = L["Red seconds beside the timer when a hit slows your cast or cuts your channel short."] },
				{ kind = "slider", label = L["Hold on Finish"], path = { "Unitframe", "Castbar", "TimeToHold" }, min = 0, max = 2, step = 0.1, apply = ApplyUnitFrames, dependsOn = CASTBAR_DEP, tooltip = L["Seconds an interrupted or failed cast stays on screen."] },
				{ kind = "header", label = L["Player"] },
				{ kind = "slider", label = L["Width"], path = { "Unitframe", "Castbar", "PlayerWidth" }, min = 120, max = 500, step = 2, apply = ApplyUnitFrames, dependsOn = CASTBAR_DEP },
				{ kind = "slider", label = L["Height"], path = { "Unitframe", "Castbar", "PlayerHeight" }, min = 12, max = 50, step = 1, apply = ApplyUnitFrames, dependsOn = CASTBAR_DEP },
				{ kind = "header", label = L["Target"] },
				{ kind = "slider", label = L["Width"], path = { "Unitframe", "Castbar", "TargetWidth" }, min = 120, max = 500, step = 2, apply = ApplyUnitFrames, dependsOn = CASTBAR_DEP },
				{ kind = "slider", label = L["Height"], path = { "Unitframe", "Castbar", "TargetHeight" }, min = 12, max = 50, step = 1, apply = ApplyUnitFrames, dependsOn = CASTBAR_DEP },
				{ kind = "header", label = L["Focus Frame"] },
				{ kind = "slider", label = L["Width"], path = { "Unitframe", "Castbar", "FocusWidth" }, min = 120, max = 500, step = 2, apply = ApplyUnitFrames, dependsOn = CASTBAR_DEP },
				{ kind = "slider", label = L["Height"], path = { "Unitframe", "Castbar", "FocusHeight" }, min = 12, max = 50, step = 1, apply = ApplyUnitFrames, dependsOn = CASTBAR_DEP },
			}),
			ExtraButton(L["Swing Timer"], "UF_Swing", SwingControls(), L["Main hand, off hand and ranged swing bars, each moved on its own."]),
			ExtraButton(L["Range Display"], "UF_Range", RangeControls(), L["How far your target is, tinted by what of yours reaches it."]),

			{ kind = "header", label = L["Click to Focus"], tab = L["General"] },
			{ kind = "dropdown", label = L["Focus Click Modifier"], path = { "Misc", "FocusModifier" }, reload = true, options = {
				{ text = L["Off"], value = "None" },
				{ text = L["Shift Click"], value = "Shift" },
				{ text = L["Ctrl Click"], value = "Ctrl" },
				{ text = L["Alt Click"], value = "Alt" },
			}, tooltip = L["Hold this and click a unit to set it as your focus. Works on unit frames and nameplates."] },
			{
				kind = "dropdown",
				label = L["Focus Click Button"],
				path = { "Misc", "FocusButton" },
				reload = true,
				enabledWhen = function()
					return C.Misc.FocusModifier ~= "None"
				end,
				whenReason = L["Pick a key under Focus Click Modifier first."],
				options = {
					{ text = L["Left"], value = "Left" },
					{ text = L["Right"], value = "Right" },
					{ text = L["Middle"], value = "Middle" },
				},
			},
		},
	},

	{
		name = "Minimap",
		icon = "Interface/ICONS/INV_Misc_Map_01",
		title = L["Minimap"],
		enable = { "Minimap", "Enable" },
		controls = {
			{ kind = "header", label = L["Minimap"] },
			{ kind = "check", label = L["Enable Minimap"], path = { "Minimap", "Enable" }, tooltip = L["Restyle the minimap and add the options on this page. Turn off to keep Blizzard's."], reload = true },
			{ kind = "slider", label = L["Size"], path = { "Minimap", "Size" }, apply = ApplyMinimap, min = 120, max = 300, step = 2, dependsOn = { "Minimap", "Enable" } },
			{ kind = "check", label = L["Square Shape"], path = { "Minimap", "Square" }, reload = true, dependsOn = { "Minimap", "Enable" } },
			{ kind = "check", label = L["Show Border"], path = { "Minimap", "ShowBorder" }, reload = true, dependsOn = { "Minimap", "Enable" }, tooltip = L["Draw a border around the minimap."] },
			{ kind = "slider", label = L["Zoom Back Out After"], path = { "Minimap", "ZoomResetDelay" }, min = 0, max = 30, step = 1, dependsOn = { "Minimap", "Enable" }, tooltip = L["Seconds of no scrolling before the minimap zooms back out. 0 turns it off."] },
			{ kind = "check", label = L["Volume on Ctrl + Wheel"], path = { "Minimap", "VolumeWheel" }, since = "1.1.2", dependsOn = { "Minimap", "Enable" }, tooltip = L["Hold Ctrl and scroll over the minimap to change the master volume. Hold Shift too for finer steps."] },
			{ kind = "header", label = L["Fading"] },
			{ kind = "check", label = L["Fade Until Hover"], path = { "Minimap", "MouseoverFade" }, reload = true, dependsOn = { "Minimap", "Enable" }, tooltip = L["Fade the minimap out while you are not hovering it."] },
			{ kind = "slider", label = L["Faded Opacity"], path = { "Minimap", "FadeAlpha" }, apply = ApplyMinimap, min = 0, max = 0.9, step = 0.05, dependsOn = { "Minimap", "MouseoverFade" } },
			{ kind = "header", label = L["Zone, Clock and Coordinates"] },
			{ kind = "check", label = L["Show Zone Text"], path = { "Minimap", "ShowLocation" }, apply = ApplyMinimap, dependsOn = { "Minimap", "Enable" } },
			{ kind = "slider", label = L["Zone Text Size"], path = { "Minimap", "LocationFontSize" }, apply = ApplyMinimap, min = 8, max = 20, step = 1, dependsOn = { "Minimap", "ShowLocation" } },
			{ kind = "check", label = L["Show Clock"], path = { "Minimap", "ShowClock" }, apply = ApplyMinimap, dependsOn = { "Minimap", "Enable" } },
			{ kind = "slider", label = L["Clock Text Size"], path = { "Minimap", "ClockFontSize" }, apply = ApplyMinimap, min = 8, max = 20, step = 1, dependsOn = { "Minimap", "ShowClock" } },
			{ kind = "check", label = L["Show Coordinates"], path = { "Minimap", "ShowCoords" }, apply = ApplyMinimap, dependsOn = { "Minimap", "Enable" }, tooltip = L["Show your position just below the minimap, hidden where the map has no player position."] },
			{ kind = "dropdown", label = L["Coordinate Precision"], path = { "General", "CoordPrecision" }, options = {
				{ text = L["Game Setting"], value = "Game" },
				{ text = L["Tenths"], value = "Tenths" },
				{ text = L["Whole Numbers"], value = "Whole" },
			}, tooltip = L["How exact the coordinates on the minimap and world map are. Game Setting follows the coordinates option in the game's own interface settings."] },
			{ kind = "header", label = L["Performance Readout"] },
			{ kind = "check", label = L["Show Performance"], path = { "Minimap", "ShowPerformance" }, tags = L["fps ms latency framerate"], apply = ApplyMinimap, dependsOn = { "Minimap", "Enable" }, tooltip = L["Framerate and latency, graded by color. Movable, and hovering shows home and world latency plus the addons costing the most time."] },
			{ kind = "slider", label = L["Performance Text Size"], path = { "Minimap", "PerformanceFontSize" }, apply = ApplyMinimap, min = 8, max = 20, step = 1, dependsOn = { "Minimap", "ShowPerformance" } },
			{ kind = "dropdown", label = L["Performance Separator"], path = { "Minimap", "PerformanceSeparator" }, options = {
				{ text = "-", value = "-" },
				{ text = "/", value = "/" },
				{ text = "|", value = "|" },
			}, dependsOn = { "Minimap", "ShowPerformance" } },
			{ kind = "dropdown", label = L["Performance Label Color"], path = { "Minimap", "PerformanceLabelColor" }, options = {
				{ text = L["White"], value = "White" },
				{ text = L["Class Color"], value = "Class" },
				{ text = L["Custom"], value = "Custom" },
			}, dependsOn = { "Minimap", "ShowPerformance" }, tooltip = L["Color of the fps and ms labels. The numbers themselves are always graded green through red."] },
			{
				kind = "color",
				label = L["Performance Custom Color"],
				path = { "Minimap", "PerformanceCustomColor" },
				dependsOn = { "Minimap", "ShowPerformance" },
				enabledWhen = function()
					return C.Minimap.PerformanceLabelColor == "Custom"
				end,
				whenReason = L["Pick Custom under Performance Label Color first."],
			},
			{ kind = "header", label = L["Button Collector"] },
			{ kind = "check", label = L["Collect Minimap Buttons"], path = { "Minimap", "CollectButtons" }, reload = true, dependsOn = { "Minimap", "Enable" }, tooltip = L["Gather addon minimap buttons into one flyout."] },
			{ kind = "dropdown", label = L["Button Collector Corner"], path = { "Minimap", "ButtonCorner" }, options = {
				{ text = L["Bottom Left"], value = "BOTTOMLEFT" },
				{ text = L["Bottom Right"], value = "BOTTOMRIGHT" },
				{ text = L["Top Left"], value = "TOPLEFT" },
				{ text = L["Top Right"], value = "TOPRIGHT" },
			}, reload = true, dependsOn = { "Minimap", "CollectButtons" }, tooltip = L["Which corner of the minimap the button-collector dot sits in."] },
			{ kind = "slider", label = L["Collected Button Size"], path = { "Minimap", "CollectedButtonSize" }, apply = ApplyMinimap, min = 16, max = 32, step = 1, dependsOn = { "Minimap", "CollectButtons" }, tooltip = L["How big each addon button is inside the collector flyout."] },
		},
	},

	{
		name = "WorldMap",
		icon = "Interface/ICONS/INV_Misc_Map02",
		title = L["World Map"],
		enable = { "WorldMap", "Enable" },
		controls = {
			{ kind = "header", label = L["World Map"] },
			{ kind = "check", label = L["Enable World Map Tweaks"], path = { "WorldMap", "Enable" }, reload = true, tooltip = L["Turn off to leave the world map as the game draws it. Reveal, travel pins, zone levels, coordinates and map fading need it."] },
			{ kind = "check", label = L["Smaller World Map"], path = { "WorldMap", "SmallerMap" }, reload = true, dependsOn = { "WorldMap", "Enable" }, tooltip = L["Scale the maximized map down so it no longer covers the whole screen. Experimental, since it can stop map pins from taking clicks."] },
			{ kind = "slider", label = L["Map Scale"], path = { "WorldMap", "Scale" }, min = 0.6, max = 1, step = 0.05, reload = true, dependsOn = { "WorldMap", "SmallerMap" } },
			{ kind = "check", label = L["Map Coordinates"], path = { "WorldMap", "Coordinates" }, reload = true, dependsOn = { "WorldMap", "Enable" }, tooltip = L["Show player and cursor coordinates in a corner of the map."] },
			{ kind = "dropdown", label = L["Coordinate Position"], path = { "WorldMap", "CoordPosition" }, options = {
				{ text = L["Bottom Left"], value = "BOTTOMLEFT" },
				{ text = L["Bottom Right"], value = "BOTTOMRIGHT" },
				{ text = L["Top Left"], value = "TOPLEFT" },
				{ text = L["Top Right"], value = "TOPRIGHT" },
			}, reload = true, dependsOn = { "WorldMap", "Coordinates" } },
			{ kind = "check", label = L["Map Reveal"], path = { "WorldMap", "Reveal" }, apply = ToggleWorldMap("ApplyReveal"), dependsOn = { "WorldMap", "Enable" }, tooltip = L["Draw the parts of a zone you have not explored yet. Also toggleable from a checkbox on the map itself."] },
			{ kind = "check", label = L["Dim Revealed Areas"], path = { "WorldMap", "RevealDim" }, apply = ToggleWorldMap("ApplyReveal"), dependsOn = { "WorldMap", "Reveal" }, tooltip = L["Shade the revealed areas so the ground you have actually explored still stands out."] },
			{ kind = "check", label = L["Travel Pins"], path = { "WorldMap", "TravelPins" }, since = "1.1.4", apply = ToggleWorldMap("ApplyTravelPins"), dependsOn = { "WorldMap", "Enable" }, tooltip = L["Flight masters of your faction, dungeon and raid entrances, and boats and zeppelins on the world map. Click a pin to set a waypoint. Each kind also has a switch in the map's filter menu."] },
			{ kind = "check", label = L["Available Quests"], path = { "WorldMap", "TravelQuests" }, since = "1.1.25", dependsOn = { "WorldMap", "TravelPins" }, tooltip = L["Quests you can pick up, where players have found them. New quests glow gold. Shows more of them with QuestieDB installed, and steps aside while Questie shows its own. Data from Efficient Games, CC BY 4.0."], apply = ApplyTravelPins },
			{ kind = "check", label = L["New Quests Only"], path = { "WorldMap", "TravelQuestsNew" }, since = "1.1.25", dependsOn = { "WorldMap", "TravelQuests" }, tooltip = L["Leave out the quests original Classic already had."], apply = ApplyTravelPins },
			{ kind = "check", label = L["Low-Level Quests"], path = { "WorldMap", "TravelQuestsLow" }, since = "1.1.25", dependsOn = { "WorldMap", "TravelQuests" }, tooltip = L["Also show quests too far below your level to be worth much experience."], apply = ApplyTravelPins },
			{ kind = "check", label = L["Flight Masters"], path = { "WorldMap", "TravelFlight" }, since = "1.1.4", dependsOn = { "WorldMap", "TravelPins" }, apply = ApplyTravelPins },
			{ kind = "check", label = L["Dungeon Entrances"], path = { "WorldMap", "TravelDungeon" }, since = "1.1.4", dependsOn = { "WorldMap", "TravelPins" }, apply = ApplyTravelPins },
			{ kind = "check", label = L["Raid Entrances"], path = { "WorldMap", "TravelRaid" }, since = "1.1.4", dependsOn = { "WorldMap", "TravelPins" }, apply = ApplyTravelPins },
			{ kind = "check", label = L["Boats and Zeppelins"], path = { "WorldMap", "TravelTransport" }, since = "1.1.4", dependsOn = { "WorldMap", "TravelPins" }, apply = ApplyTravelPins },
			{ kind = "check", label = L["Spirit Healers"], path = { "WorldMap", "TravelSpirit" }, since = "1.1.13", dependsOn = { "WorldMap", "TravelPins" }, tooltip = L["Where players have seen each spirit healer. One the map lacks is added when it brings you back to life."], apply = ApplyTravelPins },
			{ kind = "check", label = L["Innkeepers"], path = { "WorldMap", "TravelInn" }, since = "1.1.13", dependsOn = { "WorldMap", "TravelPins" }, tooltip = L["Innkeepers of your faction, where players have seen them. One the map lacks is added when you talk to them."], apply = ApplyTravelPins },
			{ kind = "check", label = L["Trainers"], path = { "WorldMap", "TravelTrainer" }, since = "1.1.21", dependsOn = { "WorldMap", "TravelPins" }, tooltip = L["Trainers of your faction for your class and the professions you know, with the ranks they teach. Trainers standing together share one pin. One the map lacks is added when you talk to them."], apply = ApplyTravelPins },
			{ kind = "check", label = L["Campfires"], path = { "WorldMap", "TravelCamp" }, since = "1.1.20", dependsOn = { "WorldMap", "TravelPins" }, tooltip = L["The campfire in each starting zone of your faction, where the camping quests begin."], apply = ApplyTravelPins },
			{ kind = "check", label = L["Cozy Sleeping Bag"], path = { "WorldMap", "TravelTrail" }, since = "1.1.15", dependsOn = { "WorldMap", "TravelPins" }, tooltip = L["The next hiding place on the quest chain that rewards the Cozy Sleeping Bag, with what to do there. It moves on as you take and hand in each quest, and goes away once you have the bag."], apply = ApplyTravelPins },
			{ kind = "check", label = L["Rares Seen"], path = { "WorldMap", "TravelRares" }, since = "1.1.4", dependsOn = { "WorldMap", "TravelPins" }, tooltip = L["Pin every rare the rare alert has spotted where you last saw it, with when and how often. Needs Rare Alert under Alerts and Reminders."], apply = ApplyTravelPins },
			{ kind = "description", label = L["To add a pin, stand at a dock or a new dungeon and type /kk mappin boat Menethil Harbor. /kk mappins copies them all."] },
			{ kind = "check", label = L["Zone Levels"], path = { "WorldMap", "ZoneLevels" }, since = "1.1.4", apply = ToggleWorldMap("ApplyZoneLevels"), dependsOn = { "WorldMap", "Enable" }, tooltip = L["On a continent map, show the level range of the zone under the cursor, colored by how it compares to your level."] },

			{ kind = "header", label = L["Waypoints"] },
			{ kind = "check", label = L["Waypoints"], path = { "WorldMap", "Waypoints" }, since = "1.1.0", reload = true, tooltip = L["Type /way 45 60 for a waypoint in your zone, /way Westfall 45 60 for another zone, or /way clear to remove it. Alt+click the world map to set one there. The game's own pin and arrow guide you to it."] },
			{ kind = "check", label = L["On-Screen Waypoint Marker"], path = { "WorldMap", "NavMarker" }, since = "1.1.4", reload = true, tooltip = L["Show a marker in the world for your waypoint or tracked quest, with its distance, and an arrow at the screen edge while it is out of view. Forever places the game's own marker but never draws it."] },
			{ kind = "check", label = L["Arrival Time"], path = { "WorldMap", "ArrivalTime" }, since = "1.1.2", reload = true, tooltip = L["Show how long until you get there under the distance on the navigation marker, for waypoints and tracked quests. Worked out from how fast you are closing in, so it hides while you stand still."] },

			{ kind = "header", label = L["Fading"] },
			{ kind = "check", label = L["Fade Maps While Moving"], path = { "WorldMap", "FadeWhileMoving" }, since = "1.1.2", reload = true, dependsOn = { "WorldMap", "Enable" }, tooltip = L["Fade the world map and the zone map while you move, and bring them back when you stop or point at them. Replaces the game's own map fade, which is fixed at half opacity, and gives it back when turned off."] },
			{ kind = "slider", label = L["Faded Opacity"], path = { "WorldMap", "FadeAlpha" }, since = "1.1.2", min = 0.1, max = 0.9, step = 0.05, dependsOn = { "WorldMap", "FadeWhileMoving" } },

			{ kind = "header", label = L["Zone Map"] },
			{ kind = "check", label = L["Skin Zone Map"], path = { "WorldMap", "ZoneMapSkin" }, since = "1.1.2", reload = true, dependsOn = { "WorldMap", "Enable" }, tooltip = L["Our border and close button on the small zone map you open with Shift+M. Its opacity still comes from right-clicking its tab."] },
			{ kind = "slider", label = L["Zone Map Scale"], path = { "WorldMap", "ZoneMapScale" }, since = "1.1.2", min = 0.6, max = 2, step = 0.05, reload = true, dependsOn = { "WorldMap", "Enable" } },
		},
	},

	{
		name = "Auras",
		icon = "Interface/ICONS/Spell_Nature_MoonGlow",
		title = L["Buffs and Debuffs"],
		tags = L["auras buff debuff"],
		navTitle = L["Auras"],
		enable = { "Auras", "Enable" },
		controls = {
			{ kind = "header", label = L["Player Auras"] },
			{ kind = "check", label = L["Enable Buffs and Debuffs"], path = { "Auras", "Enable" }, reload = true, tooltip = L["Replace the stock buff and debuff frames with our own. Turn off to keep Blizzard's."] },
			{ kind = "slider", label = L["Buff Size"], path = { "Auras", "BuffSize" }, min = 20, max = 44, step = 1, reload = true, dependsOn = { "Auras", "Enable" } },
			{ kind = "slider", label = L["Debuff Size"], path = { "Auras", "DebuffSize" }, min = 20, max = 44, step = 1, reload = true, dependsOn = { "Auras", "Enable" } },
			{ kind = "slider", label = L["Per Row"], path = { "Auras", "PerRow" }, apply = ApplyAuras, min = 4, max = 16, step = 1, dependsOn = { "Auras", "Enable" }, tooltip = L["How many auras sit in one row before it wraps to the next."] },
			{ kind = "slider", label = L["Spacing"], path = { "Auras", "Spacing" }, apply = ApplyAuras, min = 0, max = 12, step = 1, dependsOn = { "Auras", "Enable" } },
			{ kind = "check", label = L["Show Weapon Enchants"], path = { "Auras", "WeaponEnchant" }, reload = true, dependsOn = { "Auras", "Enable" }, tooltip = L["Show temporary weapon enchants, such as poisons and sharpening stones, as aura icons."] },
			{ kind = "check", label = L["Class Colored Timer Letters"], path = { "Auras", "TimerClassColor" }, reload = true, since = "1.1.19", dependsOn = { "Auras", "Enable" }, tooltip = L["Color the m, h and d after each timer in your class color. The number stays white."] },
			{ kind = "dropdown", label = L["Sort Order"], path = { "Auras", "SortMethod" }, apply = ApplyAuras, options = {
				{ text = L["Yours First"], value = "Default" },
				{ text = L["Time Left"], value = "Time" },
				{ text = L["Name"], value = "Name" },
			}, since = "1.1.6", dependsOn = { "Auras", "Enable" }, tooltip = L["Yours First puts auras you cast first, then keeps the order they were gained. Time Left puts the ones running out soonest first, with untimed auras last. Name sorts them alphabetically."] },
			{ kind = "check", label = L["Reverse Order"], path = { "Auras", "SortReverse" }, apply = ApplyAuras, since = "1.1.6", dependsOn = { "Auras", "Enable" }, tooltip = L["Flip the sort order, so Time Left puts untimed auras first and the ones about to run out last."] },

			{ kind = "header", label = L["Buff Cleanup"] },
			{ kind = "list", entry = "spell", pick = true, name = "List_HiddenBuffs", label = L["Hidden Buffs"], path = { "Auras", "HiddenBuffs" }, since = "1.1.25", dependsOn = { "Auras", "Enable" }, tooltip = L["Buffs kept off the display by the minimap. You still have them, and every rank of a spell is hidden."], help = L["Pick one of your buffs or type a spell ID."], apply = ApplyAuras },
			{ kind = "check", label = L["Cancel Unwanted Buffs"], path = { "QoL", "CancelBuffs" }, since = "1.1.2", apply = ToggleQoL("CancelBuffs"), tooltip = L["Take off the buffs in the list below as soon as they land, such as costumes or the shrink from Noggenfogger Elixir. In combat they come off when the fight ends."] },
			{
				kind = "list",
				entry = "spell",
				pick = true,
				name = "List_CancelBuffs",
				label = L["Buffs to Cancel"],
				path = { "QoL", "CancelBuffList" },
				since = "1.1.2",
				dependsOn = { "QoL", "CancelBuffs" },
				tooltip = L["Buffs taken off as soon as they land."],
				help = L["Type a spell ID. /kk buffs lists the buffs you have now with their IDs."],
				apply = function()
					local m = K:GetModule("QoL", true)
					if m and m.RefreshCancelBuffs then
						m:RefreshCancelBuffs()
					end
				end,
			},
		},
	},

	{
		name = "Cooldown",
		icon = "Interface/ICONS/Spell_Holy_BorrowedTime",
		title = L["Cooldowns"],
		tags = L["cd timer countdown numbers"],
		controls = {
			{ kind = "header", label = L["Cooldown Numbers"], fullWidth = true },
			{ kind = "check", label = L["Enable Cooldown Text"], path = { "Cooldown", "Enable" }, apply = ApplyCooldownText, tooltip = L["Show the game's own countdown numbers on cooldowns, the only ones that can show now that the game hides cooldown times from addons. Turning this off puts back the game's Show Numbers for Cooldowns setting. If numbers stay, turn that off in the game's Action Bars options."] },

			{ kind = "header", label = L["GCD Bar"], fullWidth = true },
			{ kind = "check", label = L["Enable GCD Bar"], path = { "Misc", "GCDBar" }, reload = true, tooltip = L["A bar tracking the global cooldown, with the icon of the spell that started it."] },
			{ kind = "slider", label = L["Width"], path = { "Misc", "GCDBarWidth" }, apply = ApplyGCDBar, min = 80, max = 500, step = 10, dependsOn = { "Misc", "GCDBar" } },
			{ kind = "slider", label = L["Height"], path = { "Misc", "GCDBarHeight" }, apply = ApplyGCDBar, min = 4, max = 40, step = 1, dependsOn = { "Misc", "GCDBar" } },
			{ kind = "check", label = L["Show Spell Icon"], path = { "Misc", "GCDBarIcon" }, reload = true, dependsOn = { "Misc", "GCDBar" }, tooltip = L["Show the icon of the spell that started the cooldown beside the bar."] },
			{ kind = "slider", label = L["Spell Icon Size"], path = { "Misc", "GCDBarIconSize" }, apply = ApplyGCDBar, min = 12, max = 48, step = 1, dependsOn = { "Misc", "GCDBarIcon" } },
			{ kind = "check", label = L["Drain the Bar"], path = { "Misc", "GCDBarDrain" }, apply = ApplyGCDBar, dependsOn = { "Misc", "GCDBar" }, tooltip = L["Empty the bar as the cooldown runs down. Turn off to fill it instead."] },
			{ kind = "slider", label = L["Combat Opacity"], path = { "Misc", "GCDBarAlpha" }, apply = ApplyGCDBar, min = 0.1, max = 1, step = 0.05, dependsOn = { "Misc", "GCDBar" }, tooltip = L["Opacity while you are in combat."] },
			{ kind = "slider", label = L["Resting Opacity"], path = { "Misc", "GCDBarRestAlpha" }, apply = ApplyGCDBar, min = 0, max = 1, step = 0.05, dependsOn = { "Misc", "GCDBar" }, tooltip = L["Opacity out of combat. Set to zero to hide it until you are fighting."] },
			{ kind = "check", label = L["Use Class Color"], path = { "Misc", "GCDBarClassColor" }, apply = ApplyGCDBar, dependsOn = { "Misc", "GCDBar" } },
			{ kind = "color", label = L["Bar Color"], path = { "Misc", "GCDBarColor" }, apply = ApplyGCDBar, dependsOn = { "Misc", "GCDBar" }, disabledWhen = { "Misc", "GCDBarClassColor" }, tooltip = L["Used when class color is off."] },
		},
	},

	{
		name = "Chat",
		icon = "Interface/ICONS/UI_Chat",
		title = L["Chat"],
		enable = { "Chat", "Enable" },
		controls = {
			{ kind = "header", label = L["Chat Window"], tab = L["Window"] },
			{ kind = "check", label = L["Enable Chat Skin"], path = { "Chat", "Enable" }, tooltip = L["Restyle the chat windows and turn on the options on this page. Turn off to keep Blizzard's."], reload = true },
			{ kind = "slider", label = L["Chat Width"], path = { "Chat", "Width" }, apply = ApplyChat, min = 250, max = 900, step = 10, dependsOn = { "Chat", "Enable" } },
			{ kind = "slider", label = L["Chat Height"], path = { "Chat", "Height" }, apply = ApplyChat, min = 100, max = 600, step = 10, dependsOn = { "Chat", "Enable" } },
			{ kind = "dropdown", label = L["Chat Style"], path = { "Chat", "Style" }, options = {
				{ text = L["Gradient"], value = "Gradient" },
				{ text = L["Panel"], value = "Panel" },
			}, since = "1.1.4", reload = true, dependsOn = { "Chat", "Enable" }, tooltip = L["Gradient is a soft fade with class-colored lines. Panel gives the chat window, edit box, side buttons and channel bar the same background and border as the rest of the UI."] },
			{ kind = "check", label = L["Window Backdrop"], path = { "Chat", "GradientBackdrop" }, reload = true, dependsOn = { "Chat", "Enable" }, tooltip = L["A backdrop behind the chat messages, drawn in the chosen Chat Style."] },
			{ kind = "slider", label = L["Backdrop Opacity"], path = { "Chat", "BackdropAlpha" }, apply = ApplyChat, min = 0.1, max = 1, step = 0.05, since = "1.1.4", dependsOn = { "Chat", "GradientBackdrop" }, tooltip = L["How dark the chat window backdrop is. Higher is darker."] },
			{ kind = "header", label = L["Text"] },
			{ kind = "dropdown", label = L["Font"], path = { "Chat", "Font" }, apply = ApplyChat, media = "Fonts", options = MediaOptions(C.Media.Fonts), dependsOn = { "Chat", "Enable" }, tooltip = L["Font used for chat text, separate from the interface font."] },
			{ kind = "slider", label = L["Font Size"], path = { "Chat", "FontSize" }, apply = ApplyChat, min = 10, max = 20, step = 1, dependsOn = { "Chat", "Enable" } },
			{ kind = "check", label = L["Font Outline"], path = { "Chat", "FontOutline" }, apply = ApplyChat, dependsOn = { "Chat", "Enable" } },
			{ kind = "check", label = L["Timestamps"], path = { "Chat", "Timestamps" }, apply = ApplyTimestamps, tooltip = L["Put the time in front of every chat line."], dependsOn = { "Chat", "Enable" } },
			{
				kind = "dropdown",
				label = L["Selected Tab Marker"],
				path = { "Chat", "TabSelector" },
				options = {
					{ text = L["Arrows"] .. "  > General <", value = "Arrows" },
					{ text = L["Brackets"] .. "  [ General ]", value = "Brackets" },
					{ text = L["Underline"], value = "Underline" },
					{ text = L["None"], value = "None" },
				},
				since = "1.1.10",
				apply = function()
					local chat = K:GetModule("Chat")
					if chat and chat.RefreshTabMarkers then
						chat:RefreshTabMarkers()
					end
				end,
				dependsOn = { "Chat", "Enable" },
				tooltip = L["Marks the chat tab you are on, in your class color, so it stands out from the others."],
			},
			{ kind = "check", label = L["Chat Emojis"], path = { "Chat", "Emojis" }, since = "1.1.0", dependsOn = { "Chat", "Enable" }, tooltip = L["Show emoticons like :) and <3 and shortcodes like :heart: or :mage: as small icons in player chat."] },
			{ kind = "header", label = L["Buttons"] },
			{ kind = "check", label = L["Channel Quick Bar"], path = { "Chat", "ChatBar" }, tooltip = L["A row of small colored buttons by the chat window. Click one to type in that channel."], reload = true, dependsOn = { "Chat", "Enable" } },
			{ kind = "check", label = L["Side Button Strip"], path = { "Chat", "SideButtons" }, reload = true, dependsOn = { "Chat", "Enable" }, tooltip = L["A fading column of icon buttons on the left of the chat for channels, copy, scroll, and config."] },
			{ kind = "check", label = L["Copy Button"], path = { "Chat", "CopyButton" }, reload = true, dependsOn = { "Chat", "Enable" }, disabledWhen = { "Chat", "SideButtons" }, tooltip = L["A copy button on each chat window. The side button strip has its own, so this one is only used while the strip is off."] },
			{ kind = "header", label = L["Chat Bubbles"] },
			{ kind = "check", label = L["Skin Chat Bubbles"], path = { "Chat", "SkinBubbles" }, reload = true, dependsOn = { "Chat", "Enable" }, tooltip = L["Replace the in-world chat bubbles with compact ones in the chat font, with our gradient and shadow. Bubbles in instances stay as the game draws them."] },
			{ kind = "check", label = L["Bubble Speaker Name"], path = { "Chat", "BubbleName" }, dependsOn = { "Chat", "SkinBubbles" }, tooltip = L["Start each bubble with who is speaking: players in their class color, NPCs in their reaction color when the game can tell, and their level when it is under the cap."] },
			{ kind = "check", label = L["Bubble Chat Color"], path = { "Chat", "BubbleChatColor" }, since = "1.1.0", dependsOn = { "Chat", "SkinBubbles" }, tooltip = L["Tint the bubble's shadow with its chat color, so party, raid and yell bubbles stand apart from say."] },
			{ kind = "header", label = L["Fading"] },
			{
				kind = "check",
				label = L["Fade Inactive Chat"],
				path = { "Chat", "Fade" },
				apply = ApplyChat,
				dependsOn = { "Chat", "Enable" },
				enabledWhen = function()
					return not C.Chat.IdleFade
				end,
				whenReason = L["Turn off Idle Fade to use this."],
				tooltip = L["Old lines fade out after the Fade Time below."],
			},
			{ kind = "check", label = L["Idle Fade"], path = { "Chat", "IdleFade" }, reload = true, dependsOn = { "Chat", "Enable" }, tooltip = L["Dim the whole chat to the opacity below while idle and bring it back when the pointer is over it, instead of fading old lines."] },
			{ kind = "slider", label = L["Idle Fade Opacity"], path = { "Chat", "IdleFadeAlpha" }, apply = ApplyChat, min = 0, max = 0.9, step = 0.05, dependsOn = { "Chat", "IdleFade" } },
			{
				kind = "slider",
				label = L["Fade Time"],
				path = { "Chat", "FadeTime" },
				apply = ApplyChat,
				tooltip = L["Seconds a line stays before it fades."],
				min = 5,
				max = 60,
				step = 5,
				dependsOn = { "Chat", "Fade" },
				enabledWhen = function()
					return not C.Chat.IdleFade
				end,
				whenReason = L["Turn off Idle Fade to use this."],
			},
			{ kind = "header", label = L["Behavior"], tab = L["Messages"] },
			{ kind = "check", label = L["Mouse Wheel Scroll"], path = { "Chat", "MouseWheelScroll" }, reload = true, dependsOn = { "Chat", "Enable" }, tooltip = L["Scroll the chat with the mouse wheel. Hold Ctrl to move a page at a time, or Shift to jump to the top or bottom."] },
			{ kind = "check", label = L["New Message Button"], path = { "Chat", "ScrollReminder" }, since = "1.1.24", apply = ApplyScrollReminder, dependsOn = { "Chat", "Enable" }, tooltip = L["While the chat is scrolled up, a button at its bottom counts the new messages. Click it to go down to them."] },
			{ kind = "check", label = L["Whisper Sound"], path = { "Chat", "WhisperSound" }, dependsOn = { "Chat", "Enable" }, tooltip = L["Play a sound when you receive a whisper."] },
			{ kind = "check", label = L["Remember Chat History"], path = { "Chat", "HistoryPersist" }, reload = true, dependsOn = { "Chat", "Enable" }, tooltip = L["Replay your recent player chat after a reload or relog."] },
			{ kind = "check", label = L["Remember Sent Lines"], path = { "Chat", "RememberSent" }, since = "1.1.2", reload = true, dependsOn = { "Chat", "Enable" }, tooltip = L["The up and down arrows in the chat box also bring back lines you sent in earlier sessions. Secure commands are never saved."] },
			{ kind = "check", label = L["Remember Channel Colors"], path = { "Chat", "ChannelColorMemory" }, since = "1.1.2", apply = ApplyChatExtras, dependsOn = { "Chat", "Enable" }, tooltip = L["Keep the color you gave a channel when the game gives it a different number in a later session."] },
			{ kind = "check", label = L["Leave from Channel Menu"], path = { "Chat", "LeaveChannelMenu" }, since = "1.1.2", reload = true, dependsOn = { "Chat", "Enable" }, tooltip = L["Leave a channel such as Trade or LookingForGroup without typing. Right-click a channel name in a chat line for Leave, or right-click a chat tab for a Leave Channel list."] },
			{ kind = "header", label = L["Names and Links"] },
			{ kind = "check", label = L["Shorten Channel Names"], path = { "Chat", "ShortenChannels" }, dependsOn = { "Chat", "Enable" } },
			{ kind = "check", label = L["Class Colored Names"], path = { "Chat", "ClassColorNames" }, apply = ApplyChatClassColors, tooltip = L["Color player names in chat by class."], dependsOn = { "Chat", "Enable" } },
			{ kind = "check", label = L["Color Names in Messages"], path = { "Chat", "ColorMentions" }, since = "1.1.24", dependsOn = { "Chat", "Enable" }, tooltip = L["Color the names of your group's members by class where someone writes them in a message."] },
			{ kind = "check", label = L["Levels on Names"], path = { "Chat", "NameLevels" }, since = "1.1.2", apply = ApplyChatExtras, dependsOn = { "Chat", "Enable" }, tooltip = L["Show a player's level in front of their name, colored by how it compares to yours. Shown whenever the game knows it, which always covers your group, guild and friends, and anyone you target or point at."] },
			{ kind = "check", label = L["Class Icons on Names"], path = { "Chat", "NameClassIcon" }, since = "1.1.3", dependsOn = { "Chat", "Enable" }, tooltip = L["Show a small class icon in front of each player's name in chat."] },
			{ kind = "check", label = L["Race Icons on Names"], path = { "Chat", "NameRaceIcon" }, since = "1.1.3", dependsOn = { "Chat", "Enable" }, tooltip = L["Show a small race icon in front of each player's name in chat, before the class icon when both are on."] },
			{ kind = "check", label = L["Clickable URLs"], path = { "Chat", "URLLinks" }, dependsOn = { "Chat", "Enable" } },
			{ kind = "check", label = L["Characters Left Count"], path = { "Chat", "CharacterCount" }, reload = true, dependsOn = { "Chat", "Enable" }, tooltip = L["While you type, the right of the chat box shows how many characters you have left. It turns from gold to red as you near the limit."] },
			{ kind = "check", label = L["Hyperlink Hover Tooltips"], path = { "Chat", "HyperlinkTooltip" }, dependsOn = { "Chat", "Enable" } },
			{ kind = "check", label = L["Loot Icons"], path = { "Chat", "LootIcons" }, since = "1.0.0-beta5", dependsOn = { "Chat", "Enable" }, tooltip = L["Show the item icon in front of items in loot messages."] },
			{ kind = "check", label = L["Short System Lines"], path = { "Chat", "ShortLines" }, since = "1.1.2", dependsOn = { "Chat", "Enable" }, tooltip = L["Shorten loot, money, currency, experience, reputation, skill, quest, AFK, friend and exploration messages, for example Loot: [Linen Cloth] x2, +25 Stormwind or Quest: The Fargodeep Mine."] },
			{ kind = "check", label = L["Group Learned Spells"], path = { "Chat", "GroupLearned" }, since = "1.1.18", dependsOn = { "Chat", "Enable" }, tooltip = L["When a trainer teaches you several spells at once, show one Learned: line listing them all instead of a line for each."] },
			{ kind = "check", label = L["Item Level in Links"], path = { "Chat", "LinkItemLevel" }, since = "1.0.0-beta5", dependsOn = { "Chat", "Enable" }, tooltip = L["Show the item level inside the brackets of weapon and armor links in chat."] },
			{ kind = "header", label = L["Filters"] },
			{ kind = "check", label = L["Repeat Spam Filter"], path = { "Chat", "SpamFilter" }, dependsOn = { "Chat", "Enable" }, tooltip = L["Drop identical messages repeated in public channels within 30 seconds."] },
			{ kind = "check", label = L["Hide Flee Emotes"], path = { "Chat", "HideFleeEmotes" }, since = "1.1.1", dependsOn = { "Chat", "Enable" }, tooltip = L["Hide the line a creature sends when it attempts to run away in fear."] },
			{ kind = "check", label = L["Hide Repeated Away Replies"], path = { "Chat", "HideRepeatedAway" }, since = "1.1.24", dependsOn = { "Chat", "Enable" }, tooltip = L["Show the same AFK or Do Not Disturb reply from a player once every five minutes instead of after each whisper."] },
			{ kind = "check", label = L["Hide Gold Seller Ads"], path = { "Chat", "GoldSpamFilter" }, since = "1.1.13", dependsOn = { "Chat", "Enable" }, tooltip = L["Hide web shop and real-money gold ads from strangers in public channels, say, yell and whispers. Friends, guild and group are never filtered."] },
			{ kind = "list", entry = "word", name = "List_ChatBlockedWords", label = L["Blocked Words"], path = { "Chat", "BlockedWords" }, since = "1.1.13", dependsOn = { "Chat", "Enable" }, tooltip = L["Hide lines from strangers in public channels, say, yell and whispers that contain any of these words. The list starts with common seller phrases, and you can remove any of them."], help = L["Each entry hides a line that contains it as a whole word, ignoring case. Friends, guild and group are never filtered."] },
			{ kind = "header", label = L["Keywords"] },
			{ kind = "check", label = L["Highlight Keywords"], path = { "Chat", "KeywordHighlight" }, dependsOn = { "Chat", "Enable" }, tooltip = L["Color your name and any keywords you set wherever they appear in chat."] },
			{ kind = "check", label = L["Watch Your Name"], path = { "Chat", "KeywordOwnName" }, since = "1.1.19", dependsOn = { "Chat", "KeywordHighlight" }, tooltip = L["Count your own first name as a keyword. Turn it off if your name is a common word."], apply = RefreshKeywords },
			{ kind = "list", entry = "word", name = "List_ChatKeywords", label = L["Extra Keywords"], path = { "Chat", "KeywordList" }, dependsOn = { "Chat", "KeywordHighlight" }, tooltip = L["Words and phrases to watch for."], help = L["Each entry is matched anywhere in a chat line, ignoring case."], apply = RefreshKeywords },
			{ kind = "color", label = L["Keyword Color"], path = { "Chat", "KeywordColor" }, dependsOn = { "Chat", "KeywordHighlight" } },
			{ kind = "check", label = L["Keyword Sound"], path = { "Chat", "KeywordSound" }, dependsOn = { "Chat", "KeywordHighlight" }, tooltip = L["Play a short sound when a keyword is mentioned."] },
			{ kind = "check", label = L["Keyword Count Badge"], path = { "Chat", "KeywordCount" }, apply = ApplyKeywordCount, dependsOn = { "Chat", "KeywordHighlight" }, tooltip = L["Show a badge counting unread keyword mentions in the corner of the chat."] },
		},
	},

	{
		name = "Nameplate",
		icon = "Interface/ICONS/Ability_Hunter_SniperShot",
		title = L["Nameplates"],
		tags = L["plates np enemy friendly"],
		enable = { "Nameplate", "Enable" },
		controls = {
			{ kind = "header", label = L["Nameplates"], tab = L["General"] },
			{ kind = "check", label = L["Enable Nameplates"], path = { "Nameplate", "Enable" }, tooltip = L["Replace the game's nameplates with ours. Turn off to keep Blizzard's."], reload = true },
			{
				kind = "button",
				label = L["Toggle Test Plates"],
				dependsOn = { "Nameplate", "Enable" },
				since = "1.0.0-beta7",
				tooltip = L["Show an enemy, a targeted enemy and a friendly plate beside this window, filled with placeholder buffs, debuffs, a cast and a quest marker. Settings marked reload apply after a reload."],
				onClick = function()
					local np = K:GetModule("Nameplates", true)
					if np and np.TogglePreview then
						np:TogglePreview()
					end
				end,
			},
			{ kind = "slider", label = L["Width"], path = { "Nameplate", "Width" }, apply = ApplyNameplates, min = 80, max = 240, step = 2, dependsOn = { "Nameplate", "Enable" } },
			{ kind = "slider", label = L["Height"], path = { "Nameplate", "Height" }, apply = ApplyNameplates, min = 6, max = 30, step = 1, dependsOn = { "Nameplate", "Enable" } },
			{ kind = "slider", label = L["Name Size"], path = { "Nameplate", "NameSize" }, apply = ApplyNameplates, min = 8, max = 20, step = 1, dependsOn = { "Nameplate", "Enable" } },
			{ kind = "slider", label = L["View Distance"], path = { "Nameplate", "MaxDistance" }, apply = ApplyNameplates, min = 20, max = 100, step = 5, dependsOn = { "Nameplate", "Enable" }, tooltip = L["How far away plates show, in yards."] },
			{ kind = "check", label = L["Enemy Plates in Combat Only"], path = { "Nameplate", "EnemyCombatOnly" }, since = "1.1.2", reload = true, dependsOn = { "Nameplate", "Enable" }, tooltip = L["Hide enemy nameplates out of combat and show them as soon as a fight starts."] },
			{ kind = "header", label = L["Health and Names"] },
			{ kind = "check", label = L["Class Colored Players"], path = { "Nameplate", "ClassColor" }, apply = ApplyNameplates, dependsOn = { "Nameplate", "Enable" }, tooltip = L["Color player health bars by class. NPCs keep their reaction color."] },
			{ kind = "check", label = L["Health Text"], path = { "Nameplate", "ShowHealthText" }, apply = ApplyNameplates, tooltip = L["Show the unit's health on the bar."], dependsOn = { "Nameplate", "Enable" } },
			{ kind = "dropdown", label = L["Health Text Format"], path = { "Nameplate", "HealthFormat" }, since = "1.1.25", apply = ApplyNameplates, dependsOn = { "Nameplate", "ShowHealthText" }, options = {
				{ text = L["Percent"], value = "Percent" },
				{ text = L["Current"], value = "Current" },
				{ text = L["Both"], value = "Both" },
			}, tooltip = L["Percent, the health left as a number, or both."] },
			{ kind = "check", label = L["Health Text at Full Health"], path = { "Nameplate", "HealthTextFull" }, since = "1.1.25", apply = ApplyNameplates, dependsOn = { "Nameplate", "ShowHealthText" }, tooltip = L["Show the health text on unhurt units too. Off, it appears once they lose health."] },
			{ kind = "check", label = L["Elite, Rare and Boss Icon"], path = { "Nameplate", "ShowClassification" }, apply = ApplyNameplates, tooltip = L["Mark elites, rares and bosses with an icon beside the bar."], dependsOn = { "Nameplate", "Enable" } },
			{ kind = "check", label = L["Power Bar"], path = { "Nameplate", "ShowPower" }, apply = ApplyNameplates, since = "1.1.13", dependsOn = { "Nameplate", "Enable" }, tooltip = L["A thin mana, rage or energy bar along the bottom of the health bar. Units without power show none."] },

			{ kind = "header", label = L["Quests"], tab = L["Quests and Debuffs"] },
			{ kind = "check", label = L["Quest Icon"], path = { "Nameplate", "ShowQuestIcon" }, tooltip = L["Mark units that count for one of your quests, with the progress beside the icon."], reload = true, dependsOn = { "Nameplate", "Enable" } },
			{ kind = "check", label = L["Objective Type Icons"], path = { "Nameplate", "QuestTypeIcons" }, apply = ApplyQuestPlates, since = "1.1.3", dependsOn = { "Nameplate", "ShowQuestIcon" }, tooltip = L["Show what the quest wants from a unit: a sword to kill it, a bag to loot it, a hand to use it. Other objectives keep the plain quest marker. Read from your own quest log, so a party member's quest you do not have shows the plain marker."] },
			{ kind = "check", label = L["Show Party Quests"], path = { "Nameplate", "QuestShowParty" }, apply = ApplyQuestPlates, dependsOn = { "Nameplate", "ShowQuestIcon" }, tooltip = L["Also mark NPCs on a party member's quest, with a greyed icon."] },
			{ kind = "check", label = L["Progress on Target Only"], path = { "Nameplate", "QuestProgressOnTarget" }, apply = ApplyQuestPlates, dependsOn = { "Nameplate", "ShowQuestIcon" }, tooltip = L["Only show the objective progress text on your current target."] },
			{ kind = "dropdown", label = L["Progress Format"], path = { "Nameplate", "QuestProgressFormat" }, apply = ApplyQuestPlates, dependsOn = { "Nameplate", "ShowQuestIcon" }, options = {
				{ text = L["Completed (3/7)"], value = "Completed" },
				{ text = L["Remaining (4)"], value = "Remaining" },
			} },
			{ kind = "check", label = L["Questie Icons"], path = { "Nameplate", "QuestieIcons" }, since = "1.0.0", reload = true, dependsOn = { "Nameplate", "ShowQuestIcon" }, tooltip = L["With Questie loaded, the marker shows Questie's objective icon (loot, slay, talk) and also marks units Questie knows about. Questie's own nameplate icons are turned off so they do not double up, and turned back on if you switch this off."] },

			{ kind = "header", label = L["Friendly Plates"], tab = L["General"] },
			{ kind = "check", label = L["Friendly Name Only"], path = { "Nameplate", "FriendlyNameOnly" }, reload = true, dependsOn = { "Nameplate", "Enable" }, tooltip = L["Hide the health bar on friendly units, showing just the name. The game's own Show Only Name option for friendly players follows this."] },
			{
				kind = "check",
				label = L["Friendly NPC Names"],
				path = { "Nameplate", "ShowFriendlyNPCs" },
				since = "1.0.0-beta7",
				dependsOn = { "Nameplate", "Enable" },
				apply = function()
					local m = K:GetModule("Nameplates", true)
					if m and m.ApplyFriendlyNPCs then
						m:ApplyFriendlyNPCs()
					end
				end,
				tooltip = L["Show a plate over friendly NPCs such as quest givers, vendors and guards. With Friendly Name Only it is just their name. Neutral NPCs you cannot attack get the same look."],
			},
			{ kind = "check", label = L["Hide Friendly Plates in Combat"], path = { "Nameplate", "FriendlyCombatHide" }, since = "1.1.7", dependsOn = { "Nameplate", "Enable" }, tooltip = L["Hide friendly player and NPC plates while you are in combat, and bring them back when it ends. Friendly player plates you switched off yourself, in the game's options or with Shift-V, stay off."] },
			{ kind = "check", label = L["Level on Name-Only Plates"], path = { "Nameplate", "FriendlyLevel" }, apply = ApplyNameplates, since = "1.0.0-beta7", dependsOn = { "Nameplate", "FriendlyNameOnly" }, tooltip = L["Show the level in front of the name on name-only plates. Enemy plates always show it."] },
			{ kind = "check", label = L["Guild or Title on Name-Only Plates"], path = { "Nameplate", "ShowGuildName" }, reload = true, dependsOn = { "Nameplate", "FriendlyNameOnly" }, tooltip = L["Show a player's guild, or an NPC's title such as Butcher or Flight Master, under the name in name-only mode."] },
			{ kind = "check", label = L["Class Icon on Name-Only Plates"], path = { "Nameplate", "FriendlyClassIcon" }, since = "1.1.2", reload = true, dependsOn = { "Nameplate", "FriendlyNameOnly" }, tooltip = L["A small class icon beside friendly player names. Group members with the tank or healer role show that role's icon instead."] },

			{ kind = "header", label = L["Totems and Pets"] },
			{ kind = "check", label = L["Totem Badges"], path = { "Nameplate", "TotemBadges" }, apply = ApplyNameplates, since = "1.1.13", dependsOn = { "Nameplate", "Enable" }, tooltip = L["Show totems as a small round icon instead of a full plate, ringed in their element's color: red for fire, brown for earth, blue for water, pale blue for air."] },
			{ kind = "check", label = L["Enemy Pet Badges"], path = { "Nameplate", "MinionBadges" }, apply = ApplyNameplates, since = "1.1.13", dependsOn = { "Nameplate", "Enable" }, tooltip = L["Show enemy pets, guardians and other minions as a small round portrait instead of a full plate. Friendly pets keep their plate."] },
			{ kind = "slider", label = L["Badge Size"], path = { "Nameplate", "BadgeSize" }, apply = ApplyNameplates, since = "1.1.13", min = 14, max = 40, step = 1, dependsOn = { "Nameplate", "Enable" } },

			{ kind = "header", label = L["Threat and Colors"], tab = L["Colors"] },
			{ kind = "check", label = L["Threat Glow"], path = { "Nameplate", "ThreatColor" }, apply = ApplyNameplates, dependsOn = { "Nameplate", "Enable" }, tooltip = L["Tint the plate shadow by your threat when you hold, lose or pull aggro."] },
			{ kind = "check", label = L["Threat Health Color"], path = { "Nameplate", "ThreatHealthColor" }, apply = ApplyNameplates, dependsOn = { "Nameplate", "Enable" }, tooltip = L["Color enemy health bars on nameplates by your threat, aware of your role, instead of by reaction. As a tank, mobs held by the other tank in your group show blue instead of red."] },
			{ kind = "check", label = L["Caster and Melee Colors"], path = { "Nameplate", "RoleColors" }, apply = ApplyNameplates, dependsOn = { "Nameplate", "Enable" }, tooltip = L["Color hostile plates by whether the unit casts or fights up close, so casters stand out. A unit that uses mana counts as a caster."] },
			{ kind = "color", label = L["Caster Color"], path = { "Nameplate", "CasterColor" }, apply = ApplyNameplates, dependsOn = { "Nameplate", "RoleColors" } },
			{ kind = "color", label = L["Melee Color"], path = { "Nameplate", "MeleeColor" }, apply = ApplyNameplates, dependsOn = { "Nameplate", "RoleColors" } },
			{
				kind = "extra",
				label = L["Custom Unit Colors"],
				name = "NP_CustomColors",
				title = L["Custom Unit Colors"],
				build = function(child)
					K.GUI.CustomPanels.NameplateColors(child)
				end,
			},
			{ kind = "header", label = L["Execute Phase"] },
			{ kind = "slider", label = L["Execute Health Percent"], path = { "Nameplate", "ExecuteRange" }, apply = ApplyNameplates, min = 0, max = 50, step = 5, dependsOn = { "Nameplate", "Enable" }, tooltip = L["Tint an enemy's health bar once it drops below this percent. Zero turns it off."] },
			{
				kind = "color",
				label = L["Execute Color"],
				path = { "Nameplate", "ExecuteColor" },
				apply = ApplyNameplates,
				dependsOn = { "Nameplate", "Enable" },
				enabledWhen = function()
					return (C.Nameplate.ExecuteRange or 0) > 0
				end,
				whenReason = L["Set Execute Health Percent above zero first."],
			},
			{ kind = "header", label = L["Target and Focus"], tab = L["General"] },
			{ kind = "check", label = L["Target Highlight"], path = { "Nameplate", "TargetHighlight" }, apply = ApplyNameplates, tooltip = L["Light a glow around your target's nameplate."], dependsOn = { "Nameplate", "Enable" } },
			{ kind = "dropdown", label = L["Target Arrows"], path = { "Nameplate", "TargetArrows" }, since = "1.1.19", dependsOn = { "Nameplate", "Enable" }, options = { { text = L["Chevrons"], value = "Chevrons" }, { text = L["Barbed"], value = "Barbed" }, { text = L["Arrowheads"], value = "Solid" }, { text = L["Spearheads"], value = "Spearheads" }, { text = L["Winged"], value = "Winged" }, { text = L["Daggers"], value = "Daggers" }, { text = L["Framed"], value = "Framed" }, { text = L["Off"], value = "Off" } }, apply = RefreshTargetArrows, tooltip = L["A pair of arrows pointing at the health bar of your target. They move out of the way of the elite icon and the quest marker."] },
			{
				kind = "slider",
				label = L["Target Arrow Size"],
				path = { "Nameplate", "TargetArrowSize" },
				since = "1.1.19",
				min = 14,
				max = 28,
				step = 1,
				dependsOn = { "Nameplate", "Enable" },
				enabledWhen = function()
					return C.Nameplate.TargetArrows ~= "Off"
				end,
				whenReason = L["Pick a Target Arrows style first."],
				apply = RefreshTargetArrows,
			},
			{
				kind = "dropdown",
				label = L["Target Arrow Color"],
				path = { "Nameplate", "TargetArrowColor" },
				since = "1.1.20",
				dependsOn = { "Nameplate", "Enable" },
				options = { { text = L["Gold Glow"], value = "Gold" }, { text = L["White"], value = "White" }, { text = L["Class Color"], value = "Class" }, { text = L["Reaction"], value = "Reaction" } },
				enabledWhen = function()
					return C.Nameplate.TargetArrows ~= "Off"
				end,
				whenReason = L["Pick a Target Arrows style first."],
				apply = RefreshTargetArrows,
				tooltip = L["Gold matches the glow around your target. Reaction uses your health bar colors for hostile, neutral and friendly targets."],
			},
			{ kind = "check", label = L["Target Class Resource"], path = { "Nameplate", "TargetPower" }, reload = true, dependsOn = { "Nameplate", "Enable" }, tooltip = L["Show your combo points over the target's nameplate while it holds at least one."] },
			{ kind = "check", label = L["Focus Color"], path = { "Nameplate", "FocusHighlight" }, apply = ApplyNameplates, since = "1.0.0-beta6", dependsOn = { "Nameplate", "Enable" }, tooltip = L["Color your focus's health bar so a crowd control or interrupt target is easy to find. Your custom unit colors still come first."] },
			{ kind = "color", label = L["Focus Bar Color"], path = { "Nameplate", "FocusColor" }, apply = ApplyNameplates, since = "1.0.0-beta6", dependsOn = { "Nameplate", "FocusHighlight" } },
			{ kind = "slider", label = L["Non-Target Opacity"], path = { "Nameplate", "NonTargetAlpha" }, apply = ApplyNameplates, since = "1.0.0-beta6", min = 0.3, max = 1, step = 0.05, dependsOn = { "Nameplate", "Enable" }, tooltip = L["Fade every other plate while you have a target, so the target stands out. At 1 nothing fades."] },
			{ kind = "check", label = L["Fade Out of Range"], path = { "Nameplate", "RangeFade" }, since = "1.1.13", dependsOn = { "Nameplate", "Enable" }, apply = RefreshRangeFade, tooltip = L["Fade enemy plates you cannot reach with your attacks or spells. Your target never fades, and a plate the game gives no answer for stays as it is."] },
			{ kind = "slider", label = L["Out of Range Opacity"], path = { "Nameplate", "RangeFadeAlpha" }, since = "1.1.13", min = 0.1, max = 0.9, step = 0.05, dependsOn = { "Nameplate", "RangeFade" }, apply = RefreshRangeFade },
			{ kind = "header", label = L["Castbar"] },
			{ kind = "check", label = L["Show Castbar"], path = { "Nameplate", "ShowCastbar" }, reload = true, dependsOn = { "Nameplate", "Enable" } },
			{ kind = "slider", label = L["Castbar Height"], path = { "Nameplate", "CastbarHeight" }, apply = ApplyNameplates, min = 8, max = 30, step = 1, dependsOn = { "Nameplate", "ShowCastbar" } },
			{ kind = "check", label = L["Show Interrupter"], path = { "Nameplate", "InterruptName" }, apply = ApplyNameplates, since = "1.1.4", dependsOn = { "Nameplate", "ShowCastbar" }, tooltip = L["When a cast is interrupted, its bar shows who did it in their class color and stays up for a moment so you can read it. Shows plain Interrupted when the game does not give the name. A failed cast stays up the same way, as on the game's own castbar."] },
			{ kind = "check", label = L["Show Cast Target"], path = { "Nameplate", "CastTarget" }, since = "1.1.7", reload = true, dependsOn = { "Nameplate", "ShowCastbar" }, tooltip = L["Show who a cast is aimed at under the castbar, in their class color. Reads You in red when it is aimed at you."] },
			{ kind = "check", label = L["Highlight Casts at You"], path = { "Nameplate", "CastOnYou" }, since = "1.1.22", apply = ApplyNameplates, dependsOn = { "Nameplate", "ShowCastbar" }, tooltip = L["A red glow around the castbar when the cast is aimed at you. It works even when the game hides the target's name."] },
			{ kind = "check", label = L["Highlight Important Casts"], path = { "Nameplate", "CastImportant" }, since = "1.1.22", apply = ApplyNameplates, dependsOn = { "Nameplate", "ShowCastbar" }, tooltip = L["A purple glow around the castbar when the game marks the spell as important, such as one that kills if nobody interrupts it. If the cast is aimed at you, the red glow shows instead."] },
			{ kind = "header", label = L["Debuffs"], tab = L["Quests and Debuffs"] },
			{ kind = "check", label = L["Show Debuffs"], path = { "Nameplate", "ShowDebuffs" }, reload = true, dependsOn = { "Nameplate", "Enable" } },
			{ kind = "check", label = L["Only My Debuffs"], path = { "Nameplate", "OnlyMyDebuffs" }, reload = true, dependsOn = { "Nameplate", "ShowDebuffs" }, tooltip = L["Show only the debuffs you applied yourself, plus other players' crowd control and the shared debuffs below."] },
			{ kind = "slider", label = L["Debuff Size"], path = { "Nameplate", "AuraSize" }, min = 16, max = 40, step = 1, reload = true, dependsOn = { "Nameplate", "ShowDebuffs" } },
			{ kind = "slider", label = L["Debuff Spacing"], path = { "Nameplate", "AuraSpacing" }, apply = ApplyNameplates, min = 0, max = 12, step = 1, dependsOn = { "Nameplate", "ShowDebuffs" } },
			{ kind = "slider", label = L["Max Debuffs"], path = { "Nameplate", "MaxAuras" }, apply = ApplyNameplates, min = 1, max = 10, step = 1, dependsOn = { "Nameplate", "ShowDebuffs" } },
			{ kind = "dropdown", label = L["Debuff Alignment"], path = { "Nameplate", "DebuffAlign" }, apply = ApplyNameplates, since = "1.1.7", dependsOn = { "Nameplate", "ShowDebuffs" }, options = { { text = L["Left"], value = "Left" }, { text = L["Centered"], value = "Centre" } }, tooltip = L["Where the debuff and buff rows start. Centered grows them out from the middle of the plate."] },
			{ kind = "dropdown", label = L["Crowd Control Icon"], path = { "Nameplate", "CrowdControlIcon" }, since = "1.1.7", reload = true, dependsOn = { "Nameplate", "ShowDebuffs" }, options = { { text = L["Beside the Plate"], value = "Beside" }, { text = L["Above the Name"], value = "Above" }, { text = L["Off"], value = "Off" } }, tooltip = L["Stuns, fears, sheeps and roots on the unit, from anyone, as one large icon with its timer, so you see at a glance what is holding it. Above the Name keeps room for it over the name, so the debuffs sit higher. Off keeps them in the debuff row."] },
			{ kind = "slider", label = L["Crowd Control Size"], path = { "Nameplate", "CrowdControlSize" }, min = 20, max = 44, step = 1, since = "1.1.7", reload = true, dependsOn = { "Nameplate", "ShowDebuffs" } },
			{
				kind = "list",
				entry = "spell",
				name = "List_NPHiddenDebuffs",
				label = L["Hidden Debuffs"],
				path = { "Nameplate", "HiddenDebuffs", K.Class },
				since = "1.1.4",
				dependsOn = { "Nameplate", "ShowDebuffs" },
				tooltip = L["Debuffs kept off enemy nameplates, for the ones you never need to watch. Each class keeps its own list."],
				help = L["Type a spell ID. Works on enemy plates only, the game does not allow it on friendly ones."],
				apply = function()
					local np = K:GetModule("Nameplates", true)
					if np and np.RefreshHiddenDebuffs then
						np:RefreshHiddenDebuffs()
					end
				end,
			},
			{ kind = "check", label = L["Others' Crowd Control"], path = { "Nameplate", "CrowdControl" }, since = "1.1.4", reload = true, dependsOn = { "Nameplate", "OnlyMyDebuffs" }, tooltip = L["Stuns, fears, sheeps and roots other players put on the unit, shown first in the debuff row. Your own already show. Only used when Crowd Control Icon is Off."] },
			{
				kind = "list",
				entry = "spell",
				name = "List_NPSharedDebuffs",
				label = L["Shared Debuffs"],
				path = { "Nameplate", "SharedDebuffs", K.Class },
				since = "1.1.4",
				dependsOn = { "Nameplate", "OnlyMyDebuffs" },
				tooltip = L["Debuffs your group shares, shown from any caster, such as Sunder Armor, curses or Faerie Fire. Each class keeps its own list, starting with its class debuffs."],
				help = L["Type a spell ID. Works on enemy plates only."],
				apply = function()
					local np = K:GetModule("Nameplates", true)
					if np and np.RefreshSharedDebuffs then
						np:RefreshSharedDebuffs()
					end
				end,
			},
			{ kind = "check", label = L["Removable Enemy Buffs"], path = { "Nameplate", "EnemyBuffs" }, since = "1.1.4", reload = true, dependsOn = { "Nameplate", "Enable" }, tooltip = L["A row above the debuffs with the enemy buffs you can take off. Priests, shamans and warlocks see the dispellable buffs for Dispel Magic, Purge or a Felhunter's Devour Magic, and hunters see the frenzies for Tranquilizing Shot. Other classes never get the row."] },
			{ kind = "check", label = L["Show Private Auras"], path = { "Nameplate", "PrivateAuras" }, reload = true, dependsOn = { "Nameplate", "Enable" }, tooltip = L["Show Blizzard's private auras, the boss mechanics only you can see, on the plate."] },
			{ kind = "slider", label = L["Private Aura Size"], path = { "Nameplate", "PrivateAuraSize" }, apply = ApplyNameplates, tooltip = L["Size of the boss debuff icons the game draws on nameplates itself."], min = 16, max = 44, step = 1, dependsOn = { "Nameplate", "PrivateAuras" } },
		},
	},

	{
		name = "Tooltip",
		icon = "Interface/ICONS/INV_Misc_Note_02",
		title = L["Tooltip"],
		enable = { "Tooltip", "Enable" },
		controls = {
			{ kind = "header", label = L["Tooltip"] },
			{ kind = "check", label = L["Enable Tooltip Skin"], path = { "Tooltip", "Enable" }, tooltip = L["Restyle tooltips and turn on the options on this page. Turn off to keep Blizzard's."], reload = true },
			{ kind = "check", label = L["Anchor to Cursor"], path = { "Tooltip", "CursorAnchor" }, dependsOn = { "Tooltip", "Enable" }, tooltip = L["Follow the cursor instead of sitting in the default corner."] },
			{ kind = "check", label = L["Corner in Dungeons and PvP"], path = { "Tooltip", "CursorOutsideInstances" }, since = "1.1.2", dependsOn = { "Tooltip", "CursorAnchor" }, tooltip = L["In dungeons, raids, battlegrounds and arenas the tooltip goes back to its corner, so it does not sit over the fight."] },
			{ kind = "check", label = L["Hide in Combat"], path = { "Tooltip", "HideInCombat" }, tooltip = L["Hide tooltips in the default spot during combat, such as units and action buttons."], dependsOn = { "Tooltip", "Enable" } },

			{ kind = "header", label = L["Health Bar"] },
			{ kind = "dropdown", label = L["Health Bar Position"], path = { "Tooltip", "HealthBarPosition" }, options = {
				{ text = L["Top"], value = "TOP" },
				{ text = L["Bottom"], value = "BOTTOM" },
			}, reload = true, dependsOn = { "Tooltip", "Enable" } },
			{ kind = "check", label = L["Health Bar Value"], path = { "Tooltip", "HealthValue" }, dependsOn = { "Tooltip", "Enable" }, tooltip = L["Show current and maximum health on the tooltip's health bar."] },

			{ kind = "header", label = L["Players"] },
			{ kind = "check", label = L["Class Colored Name"], path = { "Tooltip", "ClassColorName" }, dependsOn = { "Tooltip", "Enable" } },
			{ kind = "check", label = L["Show Title"], path = { "Tooltip", "ShowTitle" }, dependsOn = { "Tooltip", "Enable" }, tooltip = L["Show the player's title in place of the plain name."] },
			{ kind = "check", label = L["Show Guild"], path = { "Tooltip", "ShowGuild" }, dependsOn = { "Tooltip", "Enable" }, tooltip = L["Show the guild name under a player's name."] },
			{ kind = "check", label = L["Show Faction Icon"], path = { "Tooltip", "ShowFactionIcon" }, dependsOn = { "Tooltip", "Enable" }, tooltip = L["Show a Horde or Alliance crest on the name and hide the faction text line."] },
			{ kind = "check", label = L["Show Role Icon"], path = { "Tooltip", "ShowRole" }, dependsOn = { "Tooltip", "Enable" }, tooltip = L["Show a tank, healer or damage icon for group members."] },
			{ kind = "check", label = L["Show Mount"], path = { "Tooltip", "ShowMount" }, dependsOn = { "Tooltip", "Enable" }, tooltip = L["Show the mount a player is riding. Off by default because it adds a line to every player tooltip."] },
			{ kind = "check", label = L["Show Item Level"], path = { "Tooltip", "ShowItemLevel" }, dependsOn = { "Tooltip", "Enable" }, tooltip = L["Inspect players to show their item level on the tooltip."] },
			{ kind = "check", label = L["Item Level on Shift"], path = { "Tooltip", "ItemLevelOnShift" }, dependsOn = { "Tooltip", "ShowItemLevel" }, tooltip = L["Only inspect for item level while you hold Shift. Hold it before you hover, since the lookup happens as the tooltip is built."] },

			{ kind = "header", label = L["Units"] },
			{ kind = "check", label = L["Show Raid Target Icon"], path = { "Tooltip", "ShowRaidIcon" }, dependsOn = { "Tooltip", "Enable" }, tooltip = L["Show the raid marker, such as the skull or star, in front of a marked unit's name."] },
			{ kind = "check", label = L["Show Target"], path = { "Tooltip", "ShowTarget" }, tooltip = L["Add a line with who the unit is targeting."], dependsOn = { "Tooltip", "Enable" } },
			{ kind = "check", label = L["Show Targeted By"], path = { "Tooltip", "ShowTargetedBy" }, dependsOn = { "Tooltip", "Enable" }, tooltip = L["List which group members are targeting the unit."] },
			{ kind = "check", label = L["Unit Frame Click Hint"], path = { "Tooltip", "UnitFrameHint" }, since = "1.0.0-beta6", dependsOn = { "Tooltip", "Enable" }, tooltip = L["Show the line telling you to right click a unit frame for its menu."] },
			{ kind = "check", label = L["Hide PvP Line"], path = { "Tooltip", "HidePvP" }, dependsOn = { "Tooltip", "Enable" }, tooltip = L["Hide the large red PvP line."] },

			{ kind = "header", label = L["Items and Objects"] },
			{ kind = "check", label = L["Item Quality Border"], path = { "Tooltip", "BorderColor" }, dependsOn = { "Tooltip", "Enable" }, tooltip = L["Tint the tooltip border in the item's quality color. Unit tooltips keep the normal border color."] },
			{ kind = "check", label = L["Show Icons"], path = { "Tooltip", "ShowIcons" }, dependsOn = { "Tooltip", "Enable" }, tooltip = L["Show the item, spell, or mount icon beside the tooltip title."] },
			{ kind = "check", label = L["Short Equip Stats"], path = { "Tooltip", "ShortStats" }, since = "1.1.13", dependsOn = { "Tooltip", "Enable" }, tooltip = L["Shorten the green Equip lines on items into stat text, such as Equip: +1% Crit instead of Equip: Improves your chance to get a critical strike by 1%. Lines it does not recognize stay as they are. English game clients only."] },
			{ kind = "check", label = L["Show Mount Source"], path = { "Tooltip", "ShowMountSource" }, dependsOn = { "Tooltip", "Enable" }, tooltip = L["Hold Shift over a player's mount buff to see its collection status and source."] },
			{ kind = "check", label = L["Show IDs"], path = { "Tooltip", "ShowIDs" }, dependsOn = { "Tooltip", "Enable" }, tooltip = L["Add spell, item, currency and mount IDs to tooltips."] },
			{ kind = "check", label = L["Show Item Count"], path = { "Tooltip", "ShowItemCount" }, dependsOn = { "Tooltip", "Enable" }, tooltip = L["Show how many of an item you hold in the bags and the bank."] },
			{
				kind = "check",
				label = L["Count on Other Characters"],
				path = { "Tooltip", "ShowAltItemCount" },
				dependsOn = { "Tooltip", "ShowItemCount" },
				enabledWhen = function()
					return C.Bags.Enable
				end,
				whenReason = L["Turn on Enable Bags first."],
				since = "1.1.24",
				tooltip = L["Also list your other characters on this realm that hold the item, in the bags, the bank, worn or in the mail. A character counts once you logged in with it, and its bank and mail once you opened them. Needs our bags."],
			},
			{ kind = "check", label = L["Quest Starting Items"], path = { "Tooltip", "QuestItemInfo" }, since = "1.1.2", dependsOn = { "Tooltip", "Enable" }, tooltip = L["On a bag item that starts a quest, name the quest and say whether you have not started it, have it in your log or already finished it."] },
			{ kind = "check", label = L["Gathering Skill on Nodes"], path = { "Tooltip", "GatherSkill" }, since = "1.1.4", dependsOn = { "Tooltip", "Enable" }, tooltip = L["On a herb or ore node, show the skill it needs, such as Requires Mining (175), colored by your chance to skill up there: orange, yellow, green or grey. English node names only."] },
		},
	},

	{
		name = "ExperienceBar",
		icon = "Interface/ICONS/XP_Icon",
		title = L["Experience Bar"],
		tags = L["xp exp leveling reputation rep honor"],
		enable = { "ExpRep", "Enable" },
		controls = {
			{ kind = "header", label = L["Experience Bar"] },
			{ kind = "check", label = L["Enable Experience Bar"], path = { "ExpRep", "Enable" }, reload = true, tooltip = L["Replace the game's experience and reputation bar with a movable one. Turn off and reload to bring the game's bar back."] },
			{ kind = "check", label = L["Show Bar Text"], path = { "ExpRep", "ShowText" }, apply = ApplyExpRep, dependsOn = { "ExpRep", "Enable" } },
			{ kind = "check", label = L["Text on Mouseover"], path = { "ExpRep", "TextOnHover" }, since = "1.1.2", apply = ApplyExpRep, dependsOn = { "ExpRep", "ShowText" }, tooltip = L["Hide the bar text until the pointer is over the bar."] },
			{ kind = "check", label = L["Show Quest XP"], path = { "ExpRep", "QuestXP" }, since = "1.1.2", reload = true, dependsOn = { "ExpRep", "Enable" }, tooltip = L["A gold layer on the bar shows how far handing in your finished quests would take you, with the total in the tooltip."] },
			{ kind = "check", label = L["Leveling Stats in Tooltip"], path = { "ExpRep", "LevelingStats" }, since = "1.1.2", reload = true, dependsOn = { "ExpRep", "Enable" }, tooltip = L["Add this session's XP per hour, the time and kills left to level, and how much came from quests to the bar's tooltip. Shown after five minutes of play."] },
			{ kind = "check", label = L["Show Rested"], path = { "ExpRep", "ShowRested" }, tooltip = L["Show your rested experience as a lighter stretch on the bar."], apply = ApplyExpRep, dependsOn = { "ExpRep", "Enable" } },
			{ kind = "check", label = L["Follow Reputation Gains"], path = { "ExpRep", "FollowReputation" }, since = "1.1.25", dependsOn = { "ExpRep", "Enable" }, tooltip = L["Watch the faction you just gained reputation with. At the highest level the bar shows it, before that the bar's tooltip does."] },
			{ kind = "check", label = L["Class Colored Experience"], path = { "ExpRep", "ClassColor" }, since = "1.1.8", apply = ApplyExpRep, dependsOn = { "ExpRep", "Enable" }, tooltip = L["Fill the experience bar in your class color instead of blue. Reputation and honor keep their own colors."] },
			{ kind = "slider", label = L["Bar Width"], path = { "ExpRep", "Width" }, min = 120, max = 600, step = 1, apply = ApplyExpRep, dependsOn = { "ExpRep", "Enable" } },
			{ kind = "slider", label = L["Bar Height"], path = { "ExpRep", "Height" }, min = 6, max = 40, step = 1, apply = ApplyExpRep, dependsOn = { "ExpRep", "Enable" } },
			{ kind = "slider", label = L["Font Size"], path = { "ExpRep", "FontSize" }, min = 8, max = 24, step = 1, apply = ApplyExpRep, dependsOn = { "ExpRep", "Enable" }, tooltip = L["The text shrinks on its own when the bar is too thin for this size."] },
			{ kind = "header", label = L["Fading"] },
			{ kind = "check", label = L["Fade Bar"], path = { "ExpRep", "Fade" }, apply = ApplyExpRep, dependsOn = { "ExpRep", "Enable" }, tooltip = L["Fade the bar out and reveal it on mouseover."] },
			{ kind = "slider", label = L["Faded Opacity"], path = { "ExpRep", "FadeOpacity" }, min = 0, max = 100, step = 5, apply = ApplyExpRep, dependsOn = { "ExpRep", "Fade" } },
			{ kind = "check", label = L["Show in Combat"], path = { "ExpRep", "FadeCombat" }, apply = ApplyExpRep, dependsOn = { "ExpRep", "Fade" }, tooltip = L["Bring the faded bar back while you are in combat."] },
			{ kind = "check", label = L["Show with Target"], path = { "ExpRep", "FadeTarget" }, apply = ApplyExpRep, dependsOn = { "ExpRep", "Fade" }, tooltip = L["Bring the faded bar back while you have a target."] },
		},
	},

	{
		name = "GroupTools",
		icon = "Interface/ICONS/Ability_Warrior_BattleShout",
		title = L["Group and Social"],
		controls = {
			{ kind = "header", label = L["Group Tools"] },
			{ kind = "check", label = L["Enable Group Tools"], path = { "GroupTools", "Enable" }, reload = true, tooltip = L["A movable panel shown only in a group, with ready check, role check, pull timer, world markers, target icons and a role count."] },

			{ kind = "header", label = L["Pull Timer"] },
			{ kind = "slider", label = L["Pull Button Seconds"], path = { "GroupTools", "PullTime" }, min = 3, max = 30, step = 1, apply = ApplyPullTime, dependsOn = { "GroupTools", "Enable" }, tooltip = L["Seconds counted down by the pull timer button."] },
			{ kind = "check", label = L["/pull Command"], path = { "PullCountdown", "Enable" }, reload = true, tooltip = L["Count down a pull in party or raid chat with /pull and a number of seconds, or /pc. A second /pull cancels. Turn off to leave /pull to the game or another addon."] },
			{ kind = "slider", label = L["Seconds for /pull"], path = { "PullCountdown", "Seconds" }, min = 3, max = 30, step = 1, dependsOn = { "PullCountdown", "Enable" }, tooltip = L["Seconds used when you type /pull with no number."] },

			{ kind = "header", label = L["Group Finder"] },
			{ kind = "check", label = L["Group Finder Details"], path = { "GroupTools", "FinderRows" }, since = "1.1.6", tooltip = L["Show the leader's level and how long ago each group was listed, with levels colored by how they compare to yours. Groups with your friends or guild members, and five player groups with room for your role, are marked."] },
			{ kind = "check", label = L["Whisper Request"], path = { "GroupTools", "FinderWhisper" }, since = "1.1.6", tooltip = L["When you press Send Message on a group, fill in the text below. It is only typed into the chat box, you still press Enter to send it."] },
			{ kind = "editbox", label = L["Request Text"], path = { "GroupTools", "FinderWhisperText" }, since = "1.1.6", dependsOn = { "GroupTools", "FinderWhisper" }, tooltip = L["{level}, {class}, {role} and {activity} are filled in for you. Your role comes from the roles picked in the group finder."] },

			{ kind = "header", label = L["Players"] },
			{ kind = "check", label = L["Player Notes"], path = { "GroupTools", "PlayerNotes" }, since = "1.1.6", reload = true, tooltip = L["Keep a private note on any player. Right-click them on a unit frame, in chat, or in the friends or guild list and pick Set Note, or type /kk note. The note shows on their tooltip and on group finder rows they lead."] },
			{ kind = "check", label = L["Trade Partner Info"], path = { "QoL", "TradeInfo" }, since = "1.0.0-beta6", apply = ToggleQoL("TradeInfo"), tooltip = L["Show under the trade partner's name whether they are a friend, a Battle.net friend, a guild member or a stranger."] },

			{ kind = "header", label = L["Strangers"] },
			{ kind = "check", label = L["Block Stranger Invites"], path = { "QoL", "BlockInvites" }, apply = ToggleQoL("BlockInvites"), tooltip = L["Turn away group invites from anyone who is not a friend, Battle.net friend or guild member. Not used while you have a group finder application or listing."] },
			{ kind = "check", label = L["Block Join Requests"], path = { "QoL", "BlockRequests" }, dependsOn = { "QoL", "BlockInvites" }, tooltip = L["Also turn away requests from strangers to join your group."] },
			{ kind = "check", label = L["Block Shared Quests"], path = { "QoL", "BlockSharedQuests" }, since = "1.1.2", dependsOn = { "QoL", "BlockInvites" }, tooltip = L["Also turn away quests that a stranger in your group shares with you. Auto quest leaves them alone too."] },
			{ kind = "check", label = L["Block Stranger Guild Invites"], path = { "QoL", "BlockGuildInvites" }, since = "1.1.6", apply = ToggleQoL("BlockGuildInvites"), tooltip = L["Turn away guild invites unless the inviter is a friend, a Battle.net friend playing WoW or someone you whispered this session. The invite only names the inviter, so a stranger who shares a friend's first name still gets through."] },
			{ kind = "check", label = L["Hide Stranger Whispers"], path = { "QoL", "BlockWhispers" }, since = "1.1.6", apply = ToggleQoL("BlockWhispers"), tooltip = L["Hide whispers from anyone who is not a friend, guild member, group member or someone you whispered first. GMs always get through, and so does everyone while you have a group finder application or listing. A line in chat says when one was hidden, and /kk whispers shows them."] },
		},
	},

	{
		name = "Loot",
		icon = "Interface/ICONS/INV_Misc_Bag_10",
		title = L["Loot and Alerts"],
		tags = L["roll need greed toast"],
		controls = {
			{ kind = "header", label = L["Loot Frame"] },
			{ kind = "check", label = L["Enable Loot Window"], path = { "Loot", "Enable" }, reload = true, tooltip = L["Replace the stock pick-up list with our own compact loot window."] },
			{ kind = "slider", label = L["Row Height"], path = { "Loot", "IconSize" }, apply = ApplyLoot, min = 24, max = 44, step = 2, dependsOn = { "Loot", "Enable" } },
			{ kind = "slider", label = L["Minimum Width"], path = { "Loot", "Width" }, apply = ApplyLoot, min = 180, max = 360, step = 4, dependsOn = { "Loot", "Enable" } },
			{ kind = "check", label = L["Open at Cursor"], path = { "Loot", "UnderMouse" }, dependsOn = { "Loot", "Enable" }, tooltip = L["Open the loot window at the mouse instead of the saved spot."] },

			{ kind = "header", label = L["Looting"] },
			{ kind = "check", label = L["Faster Auto Loot"], path = { "QoL", "FastLoot" }, since = "1.0.0-beta7", apply = ToggleQoL("FastLoot"), tooltip = L["Take everything at once when you auto loot, instead of one item at a time. Follows the game's Auto Loot setting and its modifier key. Locked items, group rolls, items for the loot master and items that will not fit in your bags are left in the loot window."] },
			{ kind = "check", label = L["Auto Confirm Bind on Pickup Solo"], path = { "QoL", "ConfirmBoPSolo" }, since = "1.1.2", apply = ToggleQoL("ConfirmBoPSolo"), tooltip = L["Skip the bind on pickup question when you loot while not in a group. In a group the game always asks."] },

			{ kind = "header", label = L["Loot Rolls"] },
			{ kind = "check", label = L["Compact Loot Rolls"], path = { "Loot", "RollFrames" }, since = "1.0.0", reload = true, tooltip = L["Show group loot rolls as slim bars with Need, Greed and Pass on the right and the time left as the fill. Move them from Move UI."] },
			{ kind = "slider", label = L["Roll Bar Width"], path = { "Loot", "RollWidth" }, apply = ApplyLootRoll, min = 240, max = 420, step = 4, since = "1.0.0", dependsOn = { "Loot", "RollFrames" } },
			{ kind = "slider", label = L["Roll Bar Height"], path = { "Loot", "RollHeight" }, apply = ApplyLootRoll, min = 20, max = 36, step = 2, since = "1.0.0", dependsOn = { "Loot", "RollFrames" } },
			{ kind = "check", label = L["Roll Results"], path = { "Loot", "RollResults" }, since = "1.1.13", apply = ApplyRollResults, dependsOn = { "Loot", "RollFrames" }, tooltip = L["Show what the group picks on each roll: a count on each button, the names and roll numbers when you hover a button, and the winner on the bar. After you pick, the bar stays until the winner is known."] },

			{ kind = "header", label = L["Alert Popups"] },
			{ kind = "check", label = L["Enable Alert Frames"], path = { "AlertFrames", "Enable" }, reload = true, tooltip = L["Move achievement, loot and reward popups to one movable anchor at the top of the screen. Turn off and reload to bring the game's back."] },
			{ kind = "slider", label = L["Stack Spacing"], path = { "AlertFrames", "StackSpacing" }, min = -15, max = 10, step = 1, apply = ApplyAlertFrames, dependsOn = { "AlertFrames", "Enable" }, tooltip = L["Gap between stacked alerts. Below zero they overlap a little."] },
		},
	},

	{
		name = "MicroMenu",
		icon = "Interface/ICONS/INV_Misc_Book_09",
		title = L["Micro Menu and Bag Bar"],
		navTitle = L["Micro Menu"],
		controls = {
			{ kind = "header", label = L["Micro Menu"] },
			{ kind = "check", label = L["Enable Micro Menu"], path = { "MicroMenu", "Enable" }, reload = true, tooltip = L["A movable, restyled row of the character, spellbook and other panel buttons."] },
			{ kind = "check", label = L["Hide Blizzard Micro Menu"], path = { "MicroMenu", "HideStock" }, reload = true, disabledWhen = { "MicroMenu", "Enable" }, tooltip = L["Hide the game's own micro menu while ours is off. Panels still open from their keybinds."] },
			{ kind = "dropdown", label = L["Orientation"], path = { "MicroMenu", "Orientation" }, apply = ApplyMicroMenu, options = {
				{ text = L["Horizontal"], value = "HORIZONTAL" },
				{ text = L["Vertical"], value = "VERTICAL" },
			}, dependsOn = { "MicroMenu", "Enable" } },
			{ kind = "dropdown", label = L["Order"], path = { "MicroMenu", "Order" }, apply = ApplyMicroMenu, options = {
				{ text = L["Default"], value = "DEFAULT" },
				{ text = L["Reverse"], value = "REVERSE" },
			}, dependsOn = { "MicroMenu", "Enable" } },
			{ kind = "slider", label = L["Button Size"], path = { "MicroMenu", "ButtonSize" }, apply = ApplyMicroMenu, min = 20, max = 40, step = 1, dependsOn = { "MicroMenu", "Enable" } },
			{ kind = "slider", label = L["Button Spacing"], path = { "MicroMenu", "Spacing" }, apply = ApplyMicroMenu, min = 0, max = 12, step = 1, dependsOn = { "MicroMenu", "Enable" } },

			{ kind = "header", label = L["Button Panels"] },
			{ kind = "check", label = L["Guild Panel"], path = { "MicroInfo", "Guild" }, since = "1.1.19", apply = RefreshMicroInfo, tooltip = L["Show how many guild members are online on the guild button. Hover it for the list with class, level, zone and rank. Click a heading to sort, click a name to whisper, right-click to invite."] },
			{ kind = "check", label = L["Friends Panel"], path = { "MicroInfo", "Friends" }, since = "1.1.19", apply = RefreshMicroInfo, tooltip = L["Hover the social button by the chat window to see which friends are online, what they play and where they are. Click a name to whisper, right-click to invite."] },
			{ kind = "check", label = L["Character Panel"], path = { "MicroInfo", "Character" }, since = "1.1.19", apply = RefreshMicroInfo, tooltip = L["Hover the character button for item level, durability, bag space and experience, the gold you earned and spent and where, the last week by day, and the gold of all your characters. Gold is only counted while this is on."] },

			{ kind = "header", label = L["Bag Bar"] },
			{ kind = "check", label = L["Enable Bag Bar"], path = { "BagBar", "Enable" }, reload = true, tooltip = L["A movable, restyled bag bar with the free slot count on the backpack."] },
			{ kind = "check", label = L["Hide Blizzard Bag Bar"], path = { "BagBar", "HideStock" }, reload = true, disabledWhen = { "BagBar", "Enable" }, tooltip = L["Hide the game's own bag bar while ours is off. The bags still open from their keybinds."] },
			{ kind = "dropdown", label = L["Bag Bar Orientation"], path = { "BagBar", "Orientation" }, apply = ApplyBagBar, options = {
				{ text = L["Horizontal"], value = "HORIZONTAL" },
				{ text = L["Vertical"], value = "VERTICAL" },
			}, dependsOn = { "BagBar", "Enable" } },
			{ kind = "dropdown", label = L["Bag Order"], path = { "BagBar", "Order" }, apply = ApplyBagBar, options = {
				{ text = L["Backpack First"], value = "DEFAULT" },
				{ text = L["Backpack Last"], value = "REVERSE" },
			}, dependsOn = { "BagBar", "Enable" } },
			{ kind = "check", label = L["Show Free Slots"], path = { "BagBar", "ShowFreeSlots" }, apply = ApplyBagBar, dependsOn = { "BagBar", "Enable" }, since = "1.0.0-beta7", tooltip = L["The number of free bag slots on the backpack button."] },
			{ kind = "check", label = L["Total Ammo on Quiver"], path = { "BagBar", "AmmoTotal" }, reload = true, dependsOn = { "BagBar", "Enable" }, since = "1.1.2", tooltip = L["A quiver or ammo pouch shows all of the ammo you have equipped across your bags, not only what it holds."] },
			{ kind = "check", label = L["Show Keyring"], path = { "BagBar", "ShowKeyring" }, reload = true, dependsOn = { "BagBar", "Enable" }, tooltip = L["Show the keyring button on the bag bar, when the game has one."] },
			{ kind = "slider", label = L["Bag Button Size"], path = { "BagBar", "ButtonSize" }, apply = ApplyBagBar, min = 20, max = 40, step = 1, dependsOn = { "BagBar", "Enable" } },
			{ kind = "slider", label = L["Bag Button Spacing"], path = { "BagBar", "Spacing" }, apply = ApplyBagBar, min = 0, max = 12, step = 1, dependsOn = { "BagBar", "Enable" } },
		},
	},

	{
		name = "Bags",
		icon = "Interface/ICONS/INV_Misc_Bag_08",
		title = L["Bags"],
		enable = { "Bags", "Enable" },
		controls = {
			{ kind = "header", label = L["Bags"] },
			{ kind = "check", label = L["Enable Bags"], path = { "Bags", "Enable" }, reload = true, tooltip = L["An all-in-one, auto categorized bag and bank window that replaces the default bags."] },
			{ kind = "check", label = L["Categorize Items"], path = { "Bags", "Categories" }, apply = ApplyBags, dependsOn = { "Bags", "Enable" }, tooltip = L["Group items into New, Equipment, Consumables, and the like."] },
			{ kind = "check", label = L["Merge Duplicate Stacks"], path = { "Bags", "MergeStacks" }, apply = ApplyBags, dependsOn = { "Bags", "Enable" }, tooltip = L["Show one button per stackable item with the combined count."] },
			{ kind = "check", label = L["Show Every Empty Slot"], path = { "Bags", "ShowAllEmpty" }, apply = ApplyBags, dependsOn = { "Bags", "Enable" }, since = "1.1.4", tooltip = L["Draw each empty slot as its own square, in the bags and the bank. Off folds them into one button that counts them and takes a dropped item."] },
			{ kind = "check", label = L["Group Gear by Slot"], path = { "Bags", "GroupGearBySlot" }, apply = ApplyBags, dependsOn = { "Bags", "Enable" }, tooltip = L["Split equippable gear into its own shelf for each equipment slot."] },
			{ kind = "slider", label = L["Button Size"], path = { "Bags", "ButtonSize" }, min = 24, max = 48, step = 1, apply = ApplyBags, dependsOn = { "Bags", "Enable" } },
			{ kind = "slider", label = L["Button Spacing"], path = { "Bags", "Spacing" }, min = 0, max = 10, step = 1, apply = ApplyBags, dependsOn = { "Bags", "Enable" } },
			{ kind = "slider", label = L["Bags per Row"], path = { "Bags", "BagsPerRow" }, min = 6, max = 20, step = 1, apply = ApplyBags, dependsOn = { "Bags", "Enable" } },

			{ kind = "header", label = L["Item Markers"] },
			{ kind = "check", label = L["Show Item Level"], path = { "Bags", "ShowItemLevel" }, apply = ApplyBags, dependsOn = { "Bags", "Enable" }, tooltip = L["Item level on equippable gear."] },
			{ kind = "check", label = L["Pawn Upgrade Arrows"], path = { "Bags", "PawnArrows" }, apply = ApplyBags, dependsOn = { "Bags", "Enable" }, tooltip = L["Show a green arrow on gear Pawn rates as an upgrade. Needs the Pawn addon installed."] },
			{ kind = "check", label = L["Show Bind Type"], path = { "Bags", "ShowItemBind" }, apply = ApplyBags, dependsOn = { "Bags", "Enable" }, tooltip = L["Mark bind-on-equip and bind-on-use gear that has not bound yet."] },
			{ kind = "check", label = L["Glow New Items"], path = { "Bags", "ShowNewItems" }, apply = ApplyBags, dependsOn = { "Bags", "Enable" }, tooltip = L["A glow on items you picked up recently."] },
			{ kind = "check", label = L["Junk Coin Icon"], path = { "Bags", "JunkIcon" }, apply = ApplyBags, dependsOn = { "Bags", "Enable" }, tooltip = L["A coin icon on grey items you can sell."] },
			{ kind = "check", label = L["Equipment Set Marker"], path = { "Bags", "ShowEquipmentSet" }, apply = ApplyBags, dependsOn = { "Bags", "Enable" }, tooltip = L["Put a small square on items that belong to a saved equipment set."] },
			{ kind = "check", label = L["Fade Junk Items"], path = { "Bags", "DesaturateJunk" }, apply = ApplyBags, dependsOn = { "Bags", "Enable" }, tooltip = L["Grey out the icon of vendor trash so it fades behind the rest."] },
			{ kind = "check", label = L["Tint Unusable Gear"], path = { "Bags", "TintUnusable" }, since = "1.0.0-beta5", apply = ApplyBags, dependsOn = { "Bags", "Enable" }, tooltip = L["Tint the icon red on weapons and armor your character cannot use, going by the red lines the game puts in the item tooltip."] },
			{ kind = "check", label = L["Quest Item Color"], path = { "Bags", "QuestColor" }, apply = ApplyBags, dependsOn = { "Bags", "Enable" }, tooltip = L["Give quest items a quest-yellow border and a bang on items that start a quest."] },
			{ kind = "check", label = L["Fade Finished Quest Items"], path = { "Bags", "FadeQuestDone" }, apply = ApplyBags, dependsOn = { "Bags", "Enable" }, since = "1.1.13", tooltip = L["Fade quest items no quest in your log still needs, and quest starters for quests you already turned in. Search done to find them. Nothing is ever sold or deleted."] },

			{ kind = "header", label = L["Behavior"] },
			{ kind = "check", label = L["Reverse Sort"], path = { "Bags", "ReverseSort" }, dependsOn = { "Bags", "Enable" }, tooltip = L["Start the item list from the opposite corner."] },
			{ kind = "check", label = L["Combine Stacks on Open"], path = { "Bags", "StackOnOpen" }, dependsOn = { "Bags", "Enable" }, since = "1.1.13", tooltip = L["Each time the bags open, top up split stacks of the same item so they stop taking extra slots. Never in combat or during a trade, the mail or the auction house. The button beside Sort does the same on demand."] },
			{ kind = "check", label = L["Auto Deposit Reagents"], path = { "Bags", "AutoDepositReagents" }, dependsOn = { "Bags", "Enable" }, tooltip = L["Push reagents into the bank when you open it."] },
			{ kind = "check", label = L["Delete Junk Button"], path = { "Bags", "DeleteButton" }, reload = true, dependsOn = { "Bags", "Enable" }, tooltip = L["Show a button that deletes your lowest value junk item to free a slot."] },
			{ kind = "check", label = L["Reagent Bag Section"], path = { "Bags", "ReagentBagSection" }, apply = ApplyBags, dependsOn = { "Bags", "Enable" }, tooltip = L["Group everything in the reagent pouch into its own section."] },
			{ kind = "check", label = L["Detach Reagent Bag"], path = { "Bags", "DetachReagentBag" }, reload = true, dependsOn = { "Bags", "Enable" }, tooltip = L["Give the reagent pouch its own window instead of a section in the bags."] },
			{ kind = "check", label = L["Track Currencies"], path = { "Bags", "ShowCurrencies" }, apply = ApplyBags, dependsOn = { "Bags", "Enable" }, tooltip = L["Show your pinned currencies along the bottom of the window."] },

			{ kind = "header", label = L["Known Items"] },
			{ kind = "check", label = L["Tint Known Collectibles"], path = { "AlreadyKnown", "Enable" }, apply = ApplyAlreadyKnown, tooltip = L["Tint already-known recipes, pets, toys, mounts, cosmetics, and housing decor green at vendors, the Auction House, and the Guild Bank."] },
		},
	},

	{
		name = "CursorTrail",
		icon = "Interface/ICONS/Spell_Arcane_Arcane01",
		title = L["Cursor Trail"],
		tags = L["mouse pointer"],
		enable = { "Misc", "CursorTrail" },
		controls = {
			{ kind = "header", label = L["Cursor Trail"] },
			{ kind = "check", label = L["Enable Cursor Trail"], path = { "Misc", "CursorTrail" }, reload = true, tooltip = L["A trail behind the mouse pointer so it stays easy to find. Everything below applies straight away except the trail length."] },
			{ kind = "dropdown", label = L["Trail Style"], path = { "Misc", "CursorTrailStyle" }, apply = ApplyTrail, dependsOn = TRAIL_DEP, options = TRAIL_STYLES, tooltip = L["Comet is a ribbon with a glow on the pointer and sparks shed along it. Ribbon is one continuous tapered stroke. Particles are glows that drift and twinkle."] },
			{ kind = "dropdown", label = L["Ribbon Texture"], path = { "Misc", "CursorTrailRibbon" }, apply = ApplyTrail, dependsOn = TRAIL_DEP, enabledWhen = TrailUsesRibbon, whenReason = L["Only the Comet and Ribbon styles use this."], options = TrailArtOptions(C.Media.TrailRibbons), glyphPreview = true, tooltip = L["The art the ribbon is drawn with, for the Comet and Ribbon styles."] },
			{ kind = "dropdown", label = L["Particle Texture"], path = { "Misc", "CursorTrailShape" }, apply = ApplyTrail, dependsOn = TRAIL_DEP, enabledWhen = TrailUsesParticles, whenReason = L["Only the Particles and Comet styles use this."], options = TrailArtOptions(C.Media.TrailGlows), glyphPreview = true, tooltip = L["The art for particles and comet sparks."] },
			{ kind = "check", label = L["Pointer Glow"], path = { "Misc", "CursorTrailHead" }, apply = ApplyTrail, dependsOn = TRAIL_DEP, enabledWhen = TrailHeadOptional, whenReason = L["The Comet style always shows the pointer glow."], tooltip = L["A glow on the pointer itself while it moves. Always on for Comet."] },
			{ kind = "dropdown", label = L["Pointer Glow Texture"], path = { "Misc", "CursorTrailHeadShape" }, apply = ApplyTrail, dependsOn = TRAIL_DEP, enabledWhen = TrailHasHead, whenReason = L["Turn on Pointer Glow, or use the Comet style."], options = TrailArtOptions(C.Media.TrailGlows), glyphPreview = true },
			{ kind = "slider", label = L["Pointer Glow Size"], path = { "Misc", "CursorTrailHeadSize" }, min = 12, max = 80, step = 1, apply = ApplyTrail, dependsOn = TRAIL_DEP, enabledWhen = TrailHasHead, whenReason = L["Turn on Pointer Glow, or use the Comet style."] },

			{ kind = "header", label = L["Size and Motion"] },
			{ kind = "slider", label = L["Trail Size"], path = { "Misc", "CursorTrailSize" }, min = 4, max = 48, step = 1, apply = ApplyTrail, dependsOn = TRAIL_DEP, tooltip = L["Particle size and ribbon width."] },
			{ kind = "slider", label = L["Trail Opacity"], path = { "Misc", "CursorTrailAlpha" }, min = 0.1, max = 1, step = 0.05, apply = ApplyTrail, dependsOn = TRAIL_DEP },
			{ kind = "slider", label = L["Trail Lifetime"], path = { "Misc", "CursorTrailLifetime" }, min = 0.15, max = 1.2, step = 0.05, apply = ApplyTrail, dependsOn = TRAIL_DEP, tooltip = L["Seconds a part of the trail takes to fade out. This is what sets how long the tail looks."] },
			{ kind = "slider", label = L["Trail Spacing"], path = { "Misc", "CursorTrailSpacing" }, min = 3, max = 30, step = 1, apply = ApplyTrail, dependsOn = TRAIL_DEP, tooltip = L["Pixels the pointer travels between trail points. Lower is smoother."] },
			{ kind = "slider", label = L["Trail Length"], path = { "Misc", "CursorTrailLength" }, min = 16, max = 120, step = 4, reload = true, dependsOn = TRAIL_DEP, tooltip = L["Most trail points on screen at once. Higher allows a longer tail on fast moves."] },
			{ kind = "check", label = L["Taper as It Fades"], path = { "Misc", "CursorTrailShrink" }, apply = ApplyTrail, dependsOn = TRAIL_DEP, tooltip = L["The ribbon narrows and particles shrink toward the end of the tail."] },
			{ kind = "check", label = L["Particles Drift"], path = { "Misc", "CursorTrailDrift" }, apply = ApplyTrail, dependsOn = TRAIL_DEP, enabledWhen = TrailIsParticles, whenReason = L["Only the Particles style uses this."], tooltip = L["Particles drift apart slowly as they fade."] },
			{ kind = "check", label = L["Particles Twinkle"], path = { "Misc", "CursorTrailTwinkle" }, apply = ApplyTrail, dependsOn = TRAIL_DEP, enabledWhen = TrailIsParticles, whenReason = L["Only the Particles style uses this."], tooltip = L["Particles flicker as they fade."] },

			{ kind = "header", label = L["Trail Color"] },
			{ kind = "check", label = L["Trail Uses Class Color"], path = { "Misc", "CursorTrailClassColor" }, apply = ApplyTrail, dependsOn = TRAIL_DEP },
			{ kind = "color", label = L["Trail Color"], path = { "Misc", "CursorTrailColor" }, apply = ApplyTrail, dependsOn = TRAIL_DEP, disabledWhen = { "Misc", "CursorTrailClassColor" }, tooltip = L["Used when class color is off."] },
			{ kind = "check", label = L["Fade to Tail Color"], path = { "Misc", "CursorTrailFade" }, apply = ApplyTrail, dependsOn = TRAIL_DEP, tooltip = L["The trail shifts from its color to the tail color as it fades."] },
			{ kind = "color", label = L["Tail Color"], path = { "Misc", "CursorTrailTailColor" }, apply = ApplyTrail, dependsOn = { "Misc", "CursorTrailFade" } },

			{ kind = "header", label = L["When to Show"] },
			{ kind = "check", label = L["Trail in Combat Only"], path = { "Misc", "CursorTrailCombat" }, apply = ApplyTrail, dependsOn = TRAIL_DEP, tooltip = L["Show the trail only while you are in combat."] },
			{ kind = "check", label = L["Hide While Turning"], path = { "Misc", "CursorTrailHideTurning" }, apply = ApplyTrail, dependsOn = TRAIL_DEP, tooltip = L["Hide the trail while you turn or look with the mouse, where the pointer is parked and would smear."] },
		},
	},

	{
		name = "Questing",
		icon = "Interface/ICONS/INV_Misc_Book_08",
		title = L["Questing"],
		tags = L["quest quests"],
		controls = {
			{ kind = "header", label = L["Auto Quest"] },
			{ kind = "check", label = L["Enable Auto Quest"], path = { "AutoQuest", "Enable" }, apply = ApplyAutoQuest, tooltip = L["Accept and turn in quests automatically. Hold the pause key to do it by hand."] },
			{ kind = "check", label = L["Accept Quests"], path = { "AutoQuest", "Accept" }, dependsOn = { "AutoQuest", "Enable" }, tooltip = L["Pick up quests an NPC offers, one at a time. Stops when your quest log is full."] },
			{ kind = "check", label = L["Turn In Quests"], path = { "AutoQuest", "TurnIn" }, dependsOn = { "AutoQuest", "Enable" }, tooltip = L["Hand in finished quests, grey ones included."] },
			{ kind = "dropdown", label = L["Reward Choice"], path = { "AutoQuest", "RewardMode" }, since = "1.0.0-beta6", dependsOn = { "AutoQuest", "Enable" }, options = {
				{ text = L["Take Best Seller"], value = "TAKE" },
				{ text = L["Mark Best Seller"], value = "HIGHLIGHT" },
				{ text = L["Choose Myself"], value = "OFF" },
			}, tooltip = L["When a quest offers a choice of rewards, take the one that sells for the most, mark it with a coin and let you pick, or leave the choice to you. Rewards with no sell value are always left to you."] },
			{ kind = "check", label = L["Prefer Upgrades"], path = { "AutoQuest", "PreferUpgrades" }, since = "1.1.2", dependsOn = { "AutoQuest", "Enable" }, tooltip = L["Pick a reward that is an upgrade over what you wear, marked with a green arrow, before the best seller. Uses Pawn when it is loaded. Without Pawn a piece only counts when it is the same armor or weapon kind you wear in that slot and has a higher item level, or fills an empty slot."] },
			{ kind = "check", label = L["Skip Gossip"], path = { "AutoQuest", "SkipGossip" }, dependsOn = { "AutoQuest", "Enable" }, tooltip = L["Click through an NPC with only a single gossip option. Never for flight masters, quest givers, locked options or in dungeons and raids."] },
			{ kind = "check", label = L["Ignore Trivial Quests"], path = { "AutoQuest", "IgnoreTrivial" }, dependsOn = { "AutoQuest", "Enable" }, tooltip = L["Do not pick up low-level grey quests. Grey quests you already have are still handed in."] },
			{ kind = "check", label = L["Repeatable Quests"], path = { "AutoQuest", "Repeatable" }, since = "1.0.0-beta6", dependsOn = { "AutoQuest", "Enable" }, tooltip = L["Also accept and hand in daily and repeatable quests. Off by default, since these usually take your materials each time."] },
			{ kind = "check", label = L["Skip Quests That Cost Gold"], path = { "AutoQuest", "SkipGoldCost" }, since = "1.0.0-beta6", dependsOn = { "AutoQuest", "Enable" }, tooltip = L["Leave a quest for you to hand in when it asks for gold."] },
			{ kind = "check", label = L["Leave Risky Quests to Me"], path = { "AutoQuest", "SkipRisky" }, since = "1.1.24", dependsOn = { "AutoQuest", "Enable" }, tooltip = L["Do not accept quests that start an escort, a fight or a timed event. Quests that rule out another profession or reputation path, cost reputation with another faction or let you pick a mount wait for you too. Gossip that starts a fight or teleports you is not skipped."] },
			{ kind = "check", label = L["Accept Quests from Party"], path = { "AutoQuest", "SharedQuests" }, since = "1.0.0-beta6", dependsOn = { "AutoQuest", "Enable" }, tooltip = L["Accept quests a party member shares with you, and confirm escort quests they start."] },
			{ kind = "check", label = L["Share Quests with Party"], path = { "AutoQuest", "Share" }, dependsOn = { "AutoQuest", "Enable" }, tooltip = L["Push accepted quests to your party."] },
			{ kind = "list", entry = "npc", name = "List_QuestBlockedNPCs", label = L["Ignored NPCs"], path = { "AutoQuest", "BlockedNPCs" }, since = "1.0.0-beta6", dependsOn = { "AutoQuest", "Enable" }, tooltip = L["NPCs that auto quest leaves alone. While talking to an NPC, type /kk questblock to add or remove it."], help = L["Target an NPC and press Add Target, or type its NPC ID."] },
			{ kind = "dropdown", label = L["Pause Key"], path = { "AutoQuest", "PauseKey" }, dependsOn = { "AutoQuest", "Enable" }, options = {
				{ text = SHIFT_KEY_TEXT or "Shift", value = "SHIFT" },
				{ text = CTRL_KEY_TEXT or "Ctrl", value = "CTRL" },
				{ text = ALT_KEY_TEXT or "Alt", value = "ALT" },
				{ text = NONE or "None", value = "NONE" },
			}, tooltip = L["Hold this key to pause automation while the NPC window is open."] },

			{ kind = "header", label = L["Quest Extras"] },
			{
				kind = "check",
				label = L["Quest Loot Sparkles"],
				path = { "QoL", "LootSparkle" },
				since = "1.0.0-beta7",
				apply = function()
					local m = K:GetModule("QoL", true)
					if m and m.UpdateLootSparkle then
						m:UpdateLootSparkle()
					end
				end,
				tooltip = L["Keep the game's sparkle on quest items you can loot, even after a graphics preset turns it off. Quest givers sparkle too, the game uses one setting for both. Turning this off puts your old setting back, and the sparkles go after a game restart."],
			},
			{ kind = "check", label = L["Quest Levels at NPCs"], path = { "QoL", "QuestLevels" }, since = "1.0.0-beta7", apply = ToggleQoL("QuestLevels"), tooltip = L["Show the quest level in an NPC's quest list and at the top of the quest text, in the same [12] style the quest log uses, with a + for elite."] },
			{
				kind = "check",
				label = L["Star New Quests"],
				path = { "QoL", "ForeverStar" },
				since = "1.1.25",
				apply = function()
					ToggleQoL("ForeverStar")()
					ApplyTracker()
				end,
				tooltip = L["A gold star in front of quests that original Classic did not have, in our quest tracker, an NPC's quest list and the quest text."],
			},
			{ kind = "check", label = L["Announce Quests to Group"], path = { "QoL", "QuestAnnounce" }, apply = ToggleQoL("QuestAnnounce"), tooltip = L["Tell your party or raid when you accept or finish a quest. World quests are left out."] },
			{ kind = "dropdown", label = L["Objective Progress"], path = { "QoL", "QuestProgress" }, since = "1.1.17", dependsOn = { "QoL", "QuestAnnounce" }, options = {
				{ text = L["Milestones"], value = "MILESTONE" },
				{ text = L["Finished Objectives"], value = "DONE" },
				{ text = L["Every Step"], value = "EVERY" },
				{ text = L["None"], value = "OFF" },
			}, tooltip = L["Also tell the group how your quest objectives are going. Milestones checks in a few times along the way, at 2 and 4 of 4 or at 3, 6 and 9 of 9. Finished Objectives says when one is done, Every Step says each kill or item. Messages are spaced out and a burst is cut short, so chat is never flooded."] },
		},
	},

	{
		name = "QuestTracker",
		icon = "Interface/ICONS/INV_Misc_Note_02",
		title = L["Quest Tracker"],
		tags = L["quest quests"],
		enable = { "QuestTracker", "Enable" },
		controls = {
			{ kind = "header", label = L["General"] },
			{ kind = "check", label = L["Enable Quest Tracker"], path = { "QuestTracker", "Enable" }, since = "1.1.25", reload = true, tooltip = L["Show the quests you track in a list that matches the UI, in place of the quest part of Blizzard's tracker. Scenarios and tracked recipes stay with Blizzard's. Click a quest to open it, Shift-click to stop tracking it, right-click for its menu. Not shown while Questie's own tracker or the Gamepad UI is on. Move it in Move UI."] },
			{ kind = "slider", label = L["Width"], path = { "QuestTracker", "Width" }, min = 200, max = 400, step = 5, since = "1.1.25", apply = ApplyTracker, dependsOn = TRACKER_DEP },
			{ kind = "slider", label = L["Maximum Height"], path = { "QuestTracker", "MaxHeight" }, min = 150, max = 800, step = 10, since = "1.1.25", apply = ApplyTracker, dependsOn = TRACKER_DEP, tooltip = L["A longer list scrolls with the mouse wheel."] },
			{ kind = "slider", label = L["Font Size"], path = { "QuestTracker", "FontSize" }, min = 11, max = 20, step = 1, since = "1.1.25", apply = ApplyTracker, dependsOn = TRACKER_DEP },
			{ kind = "check", label = L["Background and Border"], path = { "QuestTracker", "Background" }, since = "1.1.25", apply = ApplyTracker, dependsOn = TRACKER_DEP, tooltip = L["The gradient and border of the UI's windows around the tracker. Its color is Backdrop Color on the General page."] },
			{ kind = "slider", label = L["Backdrop Opacity"], path = { "QuestTracker", "BackgroundAlpha" }, min = 0.1, max = 1, step = 0.05, since = "1.1.25", apply = ApplyTracker, dependsOn = { "QuestTracker", "Background" } },

			{ kind = "header", label = L["Quests"] },
			{ kind = "check", label = L["Group by Zone"], path = { "QuestTracker", "GroupByZone" }, since = "1.1.25", apply = ApplyTracker, dependsOn = TRACKER_DEP, tooltip = L["Put quests under their zone, with the zone you are in first. Click a zone to fold it."] },
			{ kind = "check", label = L["Current Zone Only"], path = { "QuestTracker", "ZoneOnly" }, since = "1.1.25", apply = ApplyTracker, dependsOn = TRACKER_DEP, tooltip = L["Show only the quests of the zone you are in. Class and profession quests have no zone and are left out too. The header still counts every quest you track."] },
			{ kind = "check", label = L["Fold Other Zones"], path = { "QuestTracker", "FoldOthers" }, since = "1.1.25", apply = ApplyTracker, dependsOn = { "QuestTracker", "GroupByZone" }, tooltip = L["When you enter another zone, open its quests and fold every other zone."] },
			{ kind = "dropdown", label = L["Sort Order"], path = { "QuestTracker", "SortBy" }, since = "1.1.25", apply = ApplyTracker, dependsOn = TRACKER_DEP, options = {
				{ text = L["Quest Level"], value = "LEVEL" },
				{ text = L["Distance"], value = "DISTANCE" },
				{ text = L["Quest Title"], value = "TITLE" },
			}, tooltip = L["The order inside a zone. Distance is measured again every two seconds and puts the nearest quest first."] },
			{ kind = "check", label = L["Ready Quests First"], path = { "QuestTracker", "ReadyFirst" }, since = "1.1.25", apply = ApplyTracker, dependsOn = TRACKER_DEP, tooltip = L["Put quests that are ready to turn in at the top of their zone."] },
			{ kind = "check", label = L["Quest Icons"], path = { "QuestTracker", "ShowIcons" }, since = "1.1.25", apply = ApplyTracker, dependsOn = TRACKER_DEP, tooltip = L["An icon in front of each quest: ready to turn in, failed or timed, then dungeon, raid, group, PvP, class, profession or repeatable, then what to do next."] },
			{ kind = "check", label = L["Show Level"], path = { "QuestTracker", "ShowLevel" }, since = "1.1.25", apply = ApplyTracker, dependsOn = TRACKER_DEP, tooltip = L["The quest's level in front of its title, with a + for elite quests."] },
			{ kind = "check", label = L["Show Distance"], path = { "QuestTracker", "ShowDistance" }, since = "1.1.25", apply = ApplyTracker, dependsOn = TRACKER_DEP, tooltip = L["How far away each quest is, at the right end of its title. A timed quest shows the time left there."] },
			{ kind = "check", label = L["Show Quest Items"], path = { "QuestTracker", "ItemButtons" }, since = "1.1.25", apply = ApplyTracker, dependsOn = TRACKER_DEP, tooltip = L["A button beside a quest for the item it lets you use. The game does not let these buttons move in combat, so while one is shown, new quests, scrolling and folding wait for the end of the fight."] },

			{ kind = "header", label = L["In Instances"] },
			{ kind = "dropdown", label = L["In Dungeons and Raids"], path = { "QuestTracker", "InDungeons" }, since = "1.1.25", apply = ApplyTracker, dependsOn = TRACKER_DEP, options = TRACKER_PLACES, tooltip = L["What the tracker does while you are inside. A click on its header still opens a folded one, until you leave."] },
			{ kind = "dropdown", label = L["In Battlegrounds"], path = { "QuestTracker", "InBattlegrounds" }, since = "1.1.25", apply = ApplyTracker, dependsOn = TRACKER_DEP, options = TRACKER_PLACES, tooltip = L["What the tracker does while you are inside. A click on its header still opens a folded one, until you leave."] },

			{ kind = "header", label = L["Fading"] },
			{ kind = "check", label = L["Fade Until Hover"], path = { "QuestTracker", "Fade" }, since = "1.1.25", apply = ApplyTracker, dependsOn = TRACKER_DEP, tooltip = L["Dim the tracker while the mouse is not over it."] },
			{ kind = "slider", label = L["Faded Opacity"], path = { "QuestTracker", "FadeAlpha" }, min = 0, max = 0.9, step = 0.05, since = "1.1.25", apply = ApplyTracker, dependsOn = { "QuestTracker", "Fade" } },
		},
	},

	{
		name = "Alerts",
		icon = "Interface/ICONS/INV_Misc_Bell_01",
		title = L["Alerts and Reminders"],
		navTitle = L["Alerts"],
		tags = L["warning missing buff"],
		controls = {
			{ kind = "header", label = L["Alerts"], tab = L["Alerts"] },
			{ kind = "check", label = L["Combat Alert"], path = { "QoL", "CombatAlert" }, apply = ToggleQoL("CombatAlert"), tooltip = L["Show +Combat and -Combat in the middle of the screen when combat starts and ends."] },
			{ kind = "check", label = L["Low Durability Warning"], path = { "QoL", "LowDurability" }, apply = ToggleQoL("LowDurability"), tooltip = L["Pulse a warning while your most worn piece of gear is below the chosen percentage."] },
			{ kind = "slider", label = L["Warn Below"], path = { "QoL", "DurabilityThreshold" }, min = 5, max = 75, step = 5, apply = RefreshDurability, dependsOn = { "QoL", "LowDurability" }, tooltip = L["Durability percentage that starts the warning."] },
			{ kind = "check", label = L["Breath Warning"], path = { "QoL", "BreathWarning" }, apply = ToggleQoL("BreathWarning"), since = "1.1.6", tooltip = L["Count down in the middle of the screen, with a warning sound, when you are about to drown or your fatigue in deep water is about to run out."] },
			{ kind = "slider", label = L["Warn with Seconds Left"], path = { "QoL", "BreathWarningSeconds" }, min = 5, max = 60, step = 5, since = "1.1.6", dependsOn = { "QoL", "BreathWarning" }, tooltip = L["How many seconds of breath or fatigue are left when the warning starts."] },
			{ kind = "check", label = L["Server Restart Warning"], path = { "QoL", "ShutdownWarning" }, apply = ToggleQoL("ShutdownWarning"), since = "1.1.11", tooltip = L["Show the time left in the middle of the screen when the server announces a restart or shutdown. The last minute counts down with a warning sound. Reads the server's own [SERVER] chat lines, so it only works on realms that send them."] },
			{ kind = "check", label = L["Pet Mood Alert"], path = { "QoL", "PetMoodAlert" }, apply = ToggleQoL("PetMoodAlert"), since = "1.1.16", tooltip = L["Hunters: show one line in the middle of the screen when your pet drops to Unhappy, with the damage it now does. Quiet at login and when you call a pet, waits for combat to end, and repeats a mood at most every ten minutes."] },
			{ kind = "check", label = L["Warn at Content Too"], path = { "QoL", "PetMoodContent" }, since = "1.1.16", dependsOn = { "QoL", "PetMoodAlert" }, tooltip = L["Also warn when your pet drops from Happy to Content, before it gets to Unhappy."] },
			{ kind = "check", label = L["Group Death Alert"], path = { "QoL", "GroupDeath" }, apply = ToggleQoL("GroupDeath"), tooltip = L["Show the name of a party or raid member in the middle of the screen when they die."] },
			{ kind = "slider", label = L["Screen Alert Text Size"], path = { "QoL", "AlertSize" }, min = 14, max = 48, step = 1, apply = ApplyQoL, tooltip = L["Size of the center screen alert text. Drag the alerts from Move UI."] },

			{ kind = "header", label = L["Rare Alert"] },
			{ kind = "check", label = L["Rare Alert"], path = { "QoL", "RareAlert" }, apply = ToggleQoL("RareAlert"), tooltip = L["Spot rares from the minimap, nameplates, your target and your mouseover, and show a card with where it is, how far, Target and Set Waypoint. An alert in combat waits until the fight ends. Every rare you meet is remembered, see /kk rares and the Rares Seen map pins. Not used inside instances."] },
			{ kind = "check", label = L["Treasures Too"], path = { "QoL", "RareTreasures" }, since = "1.1.4", dependsOn = { "QoL", "RareAlert" }, tooltip = L["Also alert treasures and other unique objects that show on the minimap."] },
			{ kind = "check", label = L["Skip Grey Rares"], path = { "QoL", "RareSkipGrey" }, since = "1.1.7", dependsOn = { "QoL", "RareAlert" }, tooltip = L["No alert for a rare that is grey to you, the way a quest of its level would be. It is still remembered and pinned on the map. Right-click any alert card to stop alerts for that rare, /kk rares ignored lists them."] },
			{ kind = "slider", label = L["Card Duration"], path = { "QoL", "RareCardSeconds" }, since = "1.1.4", min = 5, max = 60, step = 5, dependsOn = { "QoL", "RareAlert" }, tooltip = L["Seconds the rare alert card stays up. It holds while the cursor is on it."] },
			{ kind = "check", label = L["Rare Alert Sound"], path = { "QoL", "RareAlertSound" }, dependsOn = { "QoL", "RareAlert" } },
			{ kind = "check", label = L["Rare Alert Chat Link"], path = { "QoL", "RareAlertChat" }, dependsOn = { "QoL", "RareAlert" }, tooltip = L["Print a clickable map link to the creature in chat."] },

			{ kind = "header", label = L["Reminders"], tab = L["Reminders"] },
			{ kind = "check", label = L["Enable Reminders"], path = { "QoL", "Reminders" }, since = "1.0.0-beta7", apply = ToggleQoL("Reminders"), tooltip = L["A row of icons for what your character is missing, shown out of combat. Click an icon to fix it. Move the row from Move UI."] },
			{ kind = "slider", label = L["Reminder Icon Size"], path = { "QoL", "ReminderSize" }, min = 24, max = 56, step = 2, apply = RefreshReminders, dependsOn = { "QoL", "Reminders" } },
			{ kind = "check", label = L["Class Buffs"], path = { "QoL", "ReminderBuffs" }, dependsOn = { "QoL", "Reminders" }, apply = RefreshReminders, tooltip = L["Your own class buffs, such as armors, Arcane Intellect, Fortitude, Mark of the Wild, auras, blessings, aspects and shields. A buff someone else cast on you counts."] },
			{ kind = "check", label = L["Weapon Enchants"], path = { "QoL", "ReminderWeapons" }, dependsOn = { "QoL", "Reminders" }, apply = RefreshReminders, tooltip = L["Rogue poisons, shaman imbues, and oils or stones when you carry one."] },
			{ kind = "check", label = L["Pet or Demon"], path = { "QoL", "ReminderPet" }, dependsOn = { "QoL", "Reminders" }, apply = RefreshReminders, tooltip = L["A missing, dead or unhappy hunter pet, or a missing warlock demon."] },
			{ kind = "check", label = L["Talents and Training"], path = { "QoL", "ReminderTalents" }, dependsOn = { "QoL", "Reminders" }, apply = RefreshReminders, tooltip = L["Unspent talent points, and spells you are high enough to learn from a trainer."] },
			{ kind = "check", label = L["Group Buffs"], path = { "QoL", "ReminderGroupBuffs" }, since = "1.1.13", dependsOn = { "QoL", "Reminders" }, apply = RefreshReminders, tooltip = L["In a party or raid, the group buffs you can give, such as Arcane Intellect, Fortitude, Divine Spirit or Mark of the Wild, with how many members in range lack them. Clicking casts the group version when you can. Paladins see the members without a blessing of their own."] },
			{ kind = "check", label = L["Well Fed"], path = { "QoL", "ReminderFood" }, since = "1.1.13", dependsOn = { "QoL", "Reminders" }, apply = RefreshReminders, tooltip = L["In dungeons and raids, an icon while you are not Well Fed."] },
			{ kind = "check", label = L["Flask or Elixir"], path = { "QoL", "ReminderFlask" }, since = "1.1.13", dependsOn = { "QoL", "Reminders" }, apply = RefreshReminders, tooltip = L["In dungeons and raids, an icon while no flask or elixir is up."] },
			{ kind = "check", label = L["Gathering Tracking"], path = { "QoL", "ReminderTracking" }, since = "1.1.19", dependsOn = { "QoL", "Reminders" }, apply = RefreshReminders, tooltip = L["With Herbalism or Mining, an icon while nothing is tracked on the minimap. Click it to cast Find Herbs or Find Minerals. Not shown in cities, inns or instances."] },
			{ kind = "check", label = L["Low Ammo"], path = { "QoL", "ReminderAmmo" }, since = "1.1.19", dependsOn = { "QoL", "Reminders" }, apply = RefreshReminders, tooltip = L["For hunters, an icon while you have less than one stack (200) of your equipped ammo."] },
			{ kind = "check", label = L["Show in the Open World"], path = { "QoL", "ReminderWorld" }, since = "1.1.13", dependsOn = { "QoL", "Reminders" }, apply = RefreshReminders, tooltip = L["Battlegrounds and arenas count as the open world."] },
			{ kind = "check", label = L["Show in Dungeons"], path = { "QoL", "ReminderDungeon" }, since = "1.1.13", dependsOn = { "QoL", "Reminders" }, apply = RefreshReminders },
			{ kind = "check", label = L["Show in Raids"], path = { "QoL", "ReminderRaid" }, since = "1.1.13", dependsOn = { "QoL", "Reminders" }, apply = RefreshReminders },
			{ kind = "check", label = L["Keep in Combat"], path = { "QoL", "ReminderCombat" }, since = "1.1.13", dependsOn = { "QoL", "Reminders" }, tooltip = L["Keep the row up during a fight instead of hiding it. It stays as it was when the fight began, its icons still work, and it updates once the fight ends."] },
		},
	},

	{
		name = "Automation",
		icon = "Interface/ICONS/Ability_Rogue_MasterOfSubtlety",
		title = L["Automation"],
		tags = L["auto automatic"],
		enable = { "Automation", "Enable" },
		controls = {
			{ kind = "header", label = L["Automation"] },
			{ kind = "check", label = L["Enable Automation"], path = { "Automation", "Enable" }, apply = ApplyAutomation, tooltip = L["Turn off to stop everything on this page at once. Auto Quest on the Questing page has its own switch."] },
			{ kind = "check", label = L["Skip Cinematics"], path = { "Automation", "SkipCinematics" }, dependsOn = { "Automation", "Enable" }, tooltip = L["Skip cinematics and movies. Leave off on a first playthrough."] },
			{ kind = "check", label = L["Release in Battlegrounds"], path = { "Automation", "BattlegroundRelease" }, since = "1.0.0-beta6", dependsOn = { "Automation", "Enable" }, tooltip = L["Release your spirit as soon as you die in a battleground. Never in arenas, and never when you have a soulstone or similar way back. Hold Shift as you die to stay where you fell."] },

			{ kind = "header", label = L["Vendors"] },
			{ kind = "check", label = L["Auto Repair"], path = { "Automation", "AutoRepair" }, dependsOn = { "Automation", "Enable" }, tooltip = L["Repair all gear when a repair-capable merchant opens."] },
			{
				kind = "check",
				label = L["Repair with Guild Funds"],
				path = { "Automation", "RepairGuildFunds" },
				dependsOn = { "Automation", "AutoRepair" },
				enabledWhen = function()
					return C.Automation.Enable
				end,
				whenReason = L["Turn on Enable Automation first."],
				tooltip = L["Spend guild bank money first when you have repair permission, then fall back to your own."],
			},
			{ kind = "check", label = L["Auto Sell Junk"], path = { "Automation", "SellJunk" }, dependsOn = { "Automation", "Enable" }, tooltip = L["Sell all grey items automatically when you open a merchant. Works even with the KkthnxUI bags disabled."] },
			{ kind = "check", label = L["Sell Flagged Junk"], path = { "Automation", "SellFlagged" }, since = "1.1.2", dependsOn = { "Automation", "SellJunk" }, tooltip = L["The auto sell also sells items you flagged as junk in the bags, whatever their quality."] },
			{
				kind = "list",
				entry = "itemid",
				name = "List_JunkItems",
				label = L["Items Marked as Junk"],
				since = "1.1.25",
				get = function()
					return K.GetJunkText and K.GetJunkText() or ""
				end,
				set = function(text)
					if K.SetJunkText then
						K.SetJunkText(text)
					end
				end,
				help = L["Type an item ID or drop an item on the box."],
				tooltip = L["Items you marked as junk in the bags. Junk marks count for every character on this profile."],
			},
			{ kind = "check", label = L["Safe Selling"], path = { "Automation", "SellSafe" }, since = "1.1.2", tooltip = L["Sell no more than the merchant's buyback list holds on each visit, so you can always buy a sale back. Open the merchant again to sell the rest."] },
			{ kind = "check", label = L["Sell Outgrown Gear"], path = { "Automation", "SellOldGear" }, since = "1.1.2", tooltip = L["Also sell soulbound weapons and armor, up to rare, whose item level is far below the item you wear in that slot. Never sells trinkets, gear with a use effect, equipment set items or looks you have not collected, and keeps a piece when its slot is empty."] },
			{ kind = "slider", label = L["Outgrown Below"], path = { "Automation", "SellOldGearPercent" }, since = "1.1.2", min = 10, max = 90, step = 5, dependsOn = { "Automation", "SellOldGear" }, tooltip = L["A piece counts as outgrown when its item level is under this percent of the item you wear in that slot."] },
			{ kind = "check", label = L["Shift Skips Selling and Repair"], path = { "Automation", "ShiftSkipsMerchant" }, since = "1.1.6", dependsOn = { "Automation", "Enable" }, tooltip = L["Hold Shift while you open a merchant to skip the auto sell and auto repair for that visit."] },
			{ kind = "check", label = L["Restock Button"], path = { "Automation", "Restock" }, since = "1.1.6", apply = ApplyAutomation, dependsOn = { "Automation", "Enable" }, tooltip = L["Put a Restock button at the top of the merchant window. Pressing it tops your bags up to the amounts in the list below, from whatever this merchant sells for gold. Nothing is bought until you press it, and its tooltip shows what it would buy and the cost."] },
			{
				kind = "list",
				entry = "item",
				name = "RestockList",
				label = L["Restock List"],
				since = "1.1.6",
				dependsOn = { "Automation", "Restock" },
				get = function()
					return K.GetRestockText and K.GetRestockText() or ""
				end,
				set = function(text)
					if K.SetRestockText then
						K.SetRestockText(text)
					end
				end,
				help = L["Items to keep in your bags on this character, with how many. Type an item ID or drop an item on the box. Adding an item again changes its amount."],
				tooltip = L["What the Restock button keeps in stock. Kept per character, so each one has its own list."],
			},

			{ kind = "header", label = L["Social"] },
			{ kind = "check", label = L["Decline Duels"], path = { "Automation", "DeclineDuels" }, dependsOn = { "Automation", "Enable" }, tooltip = L["Turn away player duel requests."] },
			{ kind = "check", label = L["Auto Accept Summons"], path = { "Automation", "AutoSummon" }, since = "1.0.0-beta5", dependsOn = { "Automation", "Enable" }, tooltip = L["Accept a summon after 10 seconds, out of combat, so you can still cancel it."] },
			{ kind = "check", label = L["Auto Accept Resurrection"], path = { "Automation", "AutoResurrect" }, since = "1.0.0-beta5", dependsOn = { "Automation", "Enable" }, tooltip = L["Accept a resurrection request when you are out of combat."] },
			{ kind = "check", label = L["Auto Accept Invites"], path = { "Automation", "AutoInvite" }, since = "1.0.0-beta5", dependsOn = { "Automation", "Enable" }, tooltip = L["Accept group invites from friends, Battle.net friends and guild members."] },
			{ kind = "check", label = L["Invite by Whisper"], path = { "Automation", "WhisperInvite" }, since = "1.1.2", dependsOn = { "Automation", "Enable" }, tooltip = L["Invite anyone who whispers you the keyword below, as long as you can invite. The whole whisper has to be the keyword."] },
			{ kind = "editbox", label = L["Invite Keyword"], path = { "Automation", "WhisperInviteWord" }, since = "1.1.2", dependsOn = { "Automation", "WhisperInvite" }, tooltip = L["The word someone whispers you to get an invite. Case does not matter."] },
		},
	},

	{
		name = "CombatText",
		icon = "Interface/ICONS/Ability_Warrior_Rampage",
		title = L["Combat Text"],
		enable = { "CombatText", "Enable" },
		controls = {
			{ kind = "header", label = L["General"] },
			{ kind = "check", label = L["Enable Combat Text"], path = { "CombatText", "Enable" }, since = "1.1.18", apply = ApplyCombatText, tooltip = L["Show damage and heals as scrolling text. This replaces the game's own floating combat text, and turning it off puts your old setting back. Turn it off before you remove KkthnxUI to get the game's text back."] },
			{ kind = "slider", label = L["Font Size"], path = { "CombatText", "FontSize" }, min = 12, max = 32, step = 1, since = "1.1.18", apply = ApplyCombatText, dependsOn = { "CombatText", "Enable" } },
			{ kind = "slider", label = L["Crit Size"], path = { "CombatText", "CritScale" }, min = 1.0, max = 2.5, step = 0.1, since = "1.1.18", apply = ApplyCombatText, dependsOn = { "CombatText", "Enable" }, tooltip = L["How much larger a critical hit is drawn."] },
			{ kind = "check", label = L["Show Spell Icons"], path = { "CombatText", "Icons" }, since = "1.1.18", apply = ApplyCombatText, dependsOn = { "CombatText", "Enable" }, tooltip = L["Show spell icons beside your outgoing hits and Ready alerts. A hit shows the icon of the last spell you cast, so a tick within a second of the cast can carry it too. Melee swings show none."] },
			{ kind = "check", label = L["Color by School"], path = { "CombatText", "SchoolColors" }, since = "1.1.18", apply = ApplyCombatText, dependsOn = { "CombatText", "Enable" }, tooltip = L["Color your outgoing hits by spell school. Some schools may show the wrong color on this client."] },
			{ kind = "check", label = L["Short Numbers"], path = { "CombatText", "ShortNumbers" }, since = "1.1.18", apply = ApplyCombatText, dependsOn = { "CombatText", "Enable" }, tooltip = L["Show big numbers shortened, 12.3K in place of 12,345."] },
			{ kind = "check", label = L["Gold Crits"], path = { "CombatText", "CritHighlight" }, since = "1.1.18", apply = ApplyCombatText, dependsOn = { "CombatText", "Enable" }, tooltip = L["Draw critical hits in gold."] },
			{
				kind = "button",
				label = L["Test Combat Text"],
				since = "1.1.18",
				dependsOn = { "CombatText", "Enable" },
				tooltip = L["Show a few sample lines in each area."],
				onClick = function()
					local m = K:GetModule("CombatText", true)
					if m and m.Test then
						m:Test()
					end
				end,
			},

			{ kind = "header", label = L["Areas"] },
			{ kind = "dropdown", label = L["Incoming Style"], path = { "CombatText", "IncomingStyle" }, since = "1.1.18", apply = ApplyCombatText, dependsOn = { "CombatText", "Enable" }, options = STYLES, tooltip = L["Arc curves the text up and out, Straight rises in a line, Static stacks the lines in place."] },
			{ kind = "dropdown", label = L["Outgoing Style"], path = { "CombatText", "OutgoingStyle" }, since = "1.1.18", apply = ApplyCombatText, dependsOn = { "CombatText", "Enable" }, options = STYLES, tooltip = L["Arc curves the text up and out, Straight rises in a line, Static stacks the lines in place."] },
			{ kind = "dropdown", label = L["Alert Style"], path = { "CombatText", "AlertStyle" }, since = "1.1.18", apply = ApplyCombatText, dependsOn = { "CombatText", "Enable" }, options = STYLES, tooltip = L["Arc curves the text up and out, Straight rises in a line, Static stacks the lines in place."] },
			{ kind = "description", label = L["Move each area from Move UI."] },

			{ kind = "header", label = L["Incoming"] },
			{ kind = "check", label = L["Incoming Damage"], path = { "CombatText", "IncomingDamage" }, since = "1.1.18", apply = ApplyCombatText, dependsOn = { "CombatText", "Enable" }, tooltip = L["Show the damage you take."] },
			{ kind = "check", label = L["Incoming Heals"], path = { "CombatText", "IncomingHeals" }, since = "1.1.18", apply = ApplyCombatText, dependsOn = { "CombatText", "Enable" }, tooltip = L["Show the healing you receive."] },
			{ kind = "check", label = L["Misses and Dodges"], path = { "CombatText", "IncomingAvoids" }, since = "1.1.18", apply = ApplyCombatText, dependsOn = { "CombatText", "Enable" }, tooltip = L["Show a word when an attack on you misses or is dodged, parried, blocked, resisted, absorbed, evaded, deflected or reflected, and when you are immune to it."] },

			{ kind = "header", label = L["Outgoing"] },
			{ kind = "check", label = L["Show Outgoing"], path = { "CombatText", "Outgoing" }, since = "1.1.18", apply = ApplyCombatText, dependsOn = { "CombatText", "Enable" }, tooltip = L["Show the damage and healing on your target. The game does not say whose it was, so your pet's and other players' hits show too."] },
			{ kind = "check", label = L["Show in Groups"], path = { "CombatText", "OutgoingInGroup" }, since = "1.1.18", apply = ApplyCombatText, dependsOn = { "CombatText", "Enable" }, tooltip = L["The game does not say whose hit it was, so your pet's hits on your target show as yours. In a group, your groupmates' hits on your target show too. Turned off, no hits on your target show while you are in a group, and the game's own numbers stay off as well."] },

			{ kind = "header", label = L["Alerts"] },
			{ kind = "check", label = L["Combat Start and End"], path = { "CombatText", "CombatState" }, since = "1.1.18", apply = ApplyCombatText, dependsOn = { "CombatText", "Enable" }, tooltip = L["Show +Combat and -Combat when a fight starts and ends. The Combat Alert under Alerts and Reminders takes precedence when it is on."] },
			{ kind = "check", label = L["Low Health"], path = { "CombatText", "LowHealth" }, since = "1.1.18", apply = ApplyCombatText, dependsOn = { "CombatText", "Enable" }, tooltip = L["Show a warning for as long as your health is below the chosen percentage."] },
			{ kind = "slider", label = L["Warn Below"], path = { "CombatText", "LowHealthPercent" }, min = 10, max = 60, step = 5, since = "1.1.18", apply = ApplyCombatText, dependsOn = { "CombatText", "LowHealth" }, tooltip = L["Health percentage that starts the warning."] },
			{ kind = "check", label = L["Cooldown Ready"], path = { "CombatText", "CooldownAlerts" }, since = "1.1.18", apply = ApplyCombatText, dependsOn = { "CombatText", "Enable" }, tooltip = L["Show a line when a spell on the list below is ready to use again."] },
			{
				kind = "list",
				entry = "spell",
				name = "List_CombatTextCooldowns",
				label = L["Spells to Watch"],
				path = { "CombatText", "CooldownList" },
				since = "1.1.18",
				dependsOn = { "CombatText", "CooldownAlerts" },
				tooltip = L["Spells that show a line when their cooldown ends."],
				help = L["Type a spell ID."],
				apply = function()
					local m = K:GetModule("CombatText", true)
					if m and m.RefreshCooldownList then
						m:RefreshCooldownList()
					end
				end,
			},
		},
	},

	{
		name = "QoL",
		icon = "Interface/ICONS/INV_Misc_Gear_01",
		title = L["Quality of Life"],
		tags = L["misc miscellaneous"],
		controls = {
			{ kind = "header", label = L["Mail and Windows"], tab = L["Interface"] },
			{ kind = "check", label = L["Enhanced Mail"], path = { "Misc", "EnhancedMail" }, reload = true, tooltip = L["Adds a collect gold button that leaves the items, a take all button on an open mail, and lists what is attached when you hover a mail."] },
			{ kind = "check", label = L["Move Blizzard Windows"], path = { "Misc", "MoveFrames" }, reload = true, tooltip = L["Drag Blizzard windows by their title or edges to move them out of the way. Shift and right click a window to put it back. Nothing is saved, so every window is back in its usual place and size after a reload. Windows Blizzard lines up side by side go back sooner, as soon as one of them opens or closes."] },
			{ kind = "check", label = L["Ctrl + Mouse Wheel Sizing"], path = { "Misc", "MoveFramesScale" }, since = "1.1.13", reload = true, dependsOn = { "Misc", "MoveFrames" }, tooltip = L["Hold Ctrl and turn the mouse wheel over a Blizzard window to make it bigger or smaller, until you reload."] },
			{ kind = "check", label = L["Move the World Map"], path = { "Misc", "MoveFramesWorldMap" }, since = "1.1.13", reload = true, dependsOn = { "Misc", "MoveFrames" }, tooltip = L["Drag the small world map by its title bar. The full screen map stays where the game puts it."] },

			{ kind = "header", label = L["Shortcuts"] },
			{ kind = "check", label = L["Quick Item Delete"], path = { "QoL", "QuickDelete" }, since = "1.0.0-beta6", apply = ToggleQoL("QuickDelete"), tooltip = L["Fill in DELETE for you when destroying a good or quest item, so it only takes a click on Yes. The dialog still asks first."] },
			{ kind = "check", label = L["Train All Button"], path = { "QoL", "TrainAll" }, since = "1.0.0-beta7", apply = ToggleQoL("TrainAll"), tooltip = L["Add a Train All button beside Train. It learns everything available that you can afford. New professions and pet training are left to you."] },
			{
				kind = "check",
				label = L["Max Camera Distance"],
				path = { "QoL", "MaxCameraDistance" },
				since = "1.1.0",
				apply = function()
					local m = K:GetModule("QoL", true)
					if m and m.UpdateCameraDistance then
						m:UpdateCameraDistance()
					end
				end,
				tooltip = L["Let the camera zoom out as far as the game's own Max Camera Distance slider allows. Turning this off puts your old setting back."],
			},
			{ kind = "check", label = L["Fishing Bar"], path = { "QoL", "FishingBar" }, since = "1.1.7", apply = ToggleQoL("FishingBar"), tooltip = L["Fish and Lure buttons that show while a fishing pole is in your main hand. Lure puts the best lure in your bags on the pole and shows the minutes left on it. Fish has a key binding under Key Bindings, AddOns. Move it in Move UI."] },
			{ kind = "check", label = L["Fishing Sounds"], path = { "QoL", "FishingSounds" }, since = "1.1.7", apply = ToggleQoL("FishingSounds"), tooltip = L["While you fish, turn sound effects to full and music and ambience off so the bite splash is easy to hear. Your settings come back shortly after your last cast or when a fight starts."] },

			{ kind = "header", label = L["World"] },
			{
				kind = "check",
				label = L["Interact Key Icons"],
				path = { "QoL", "InteractIcons" },
				since = "1.1.2",
				apply = function()
					local m = K:GetModule("QoL", true)
					if m and m.UpdateInteractIcons then
						m:UpdateInteractIcons()
					end
				end,
				tooltip = L["Show the game's own interact icon over the herb, ore node, chest or NPC you are facing. Sets the game's Interact Key Icons option to Show All and puts your old choice back when turned off. Needs Enable Interact Key on in the game's Controls settings, which this leaves to you."],
			},
			{ kind = "check", label = L["Open Flight Map"], path = { "QoL", "FlightMap" }, since = "1.1.21", apply = ToggleQoL("FlightMap"), tooltip = L["Talking to a flight master opens the flight map right away. Hold Shift to keep the conversation open. Flight masters with a quest for you are left alone."] },
			{ kind = "check", label = L["Flight Times"], path = { "QoL", "FlightTimes" }, since = "1.1.2", apply = ToggleQoL("FlightTimes"), tooltip = L["Time every flight you take and remember it on this account. The flight map then shows how long each flight takes, and a bar counts down while you fly. A route you have not flown yet is timed the first time you take it. Move the bar from Move UI, and type /kk flighttest to preview it."] },

			{ kind = "header", label = L["On-Screen Stats"] },
			{ kind = "check", label = L["On-Screen Stats"], path = { "QoL", "SecondaryStats" }, apply = ToggleQoL("SecondaryStats"), tooltip = L["Show the combat stats that matter for your class on screen, such as attack power, spell power, crit and hit. A value the game hides keeps its last reading."] },
			{ kind = "slider", label = L["Stats Text Size"], path = { "QoL", "StatsSize" }, min = 9, max = 28, step = 1, apply = ApplyQoL, dependsOn = { "QoL", "SecondaryStats" } },

			{ kind = "header", label = L["Quiet the Interface"] },
			{ kind = "check", label = L["Hide Error Messages"], path = { "QoL", "HideErrors" }, apply = ToggleQoL("HideErrors"), tooltip = L["Hide the red error text such as not enough rage. Full bags, a full quest log and group kick messages stay."] },
			{ kind = "check", label = L["Hide Tutorials"], path = { "QoL", "HideTips" }, apply = ToggleQoL("HideTips"), tooltip = L["Turn off tutorial pop ups and help tips."] },

			{ kind = "header", label = L["AFK Screen"], tab = L["AFK and Milestones"] },
			{ kind = "check", label = L["Enable AFK Screen"], path = { "Misc", "AFKScreen" }, since = "1.1.2", tooltip = L["When you go AFK, hide the interface and show your character with the time, this session's numbers and the whispers and guild chat you missed. Any key brings the interface back. Type /kk afktest to see it."] },
			{ kind = "check", label = L["Spin the Camera"], path = { "Misc", "AFKSpin" }, since = "1.1.2", dependsOn = { "Misc", "AFKScreen" }, tooltip = L["Turn the camera slowly around your character while the AFK screen is up. The camera stays where the turn left it."] },
			{ kind = "check", label = L["Facts and Tips"], path = { "Misc", "AFKFacts" }, since = "1.1.13", dependsOn = { "Misc", "AFKScreen" }, tooltip = L["Show a short fact or tip at the top of the AFK screen, about the world, your class, professions or your own character, with a new one every 18 seconds. Click the card for the next one. The Right arrow or D-pad right does the same when nothing is bound to it; a bound key still closes the screen."] },
			{ kind = "check", label = L["Rested Gained While Away"], path = { "Misc", "AFKRested" }, since = "1.1.13", dependsOn = { "Misc", "AFKScreen" }, tooltip = L["On the session card, show how much rested bonus built up while you were away. Only below the level cap."] },
			{ kind = "check", label = L["Note New Mail"], path = { "Misc", "AFKMail" }, since = "1.1.13", dependsOn = { "Misc", "AFKScreen" }, tooltip = L["Add a line to the AFK screen's messages when new mail arrives while you are away."] },

			{ kind = "header", label = L["Milestones"] },
			{ kind = "check", label = L["Level Announcer"], path = { "QoL", "LevelAnnouncer" }, since = "1.0.0-beta5", apply = ToggleQoL("LevelAnnouncer"), tooltip = L["Say how long each level took when you ding. The clock is saved per character and keeps running while you are logged out."] },
			{ kind = "dropdown", label = L["Announce Channel"], path = { "QoL", "LevelChannel" }, since = "1.0.0-beta5", options = {
				{ text = L["Local Only"], value = "LOCAL" },
				{ text = L["Party or Raid"], value = "PARTY" },
				{ text = L["Guild"], value = "GUILD" },
			}, dependsOn = { "QoL", "LevelAnnouncer" }, tooltip = L["Where the message goes. Falls back to a local line when that channel is not available."] },
			{ kind = "check", label = L["Max Level Message"], path = { "QoL", "LevelMaxMessage" }, since = "1.0.0-beta5", dependsOn = { "QoL", "LevelAnnouncer" }, tooltip = L["Use a special line when you reach the maximum level."] },

			{ kind = "header", label = L["Death Log"] },
			{
				kind = "check",
				label = L["Enable Death Log"],
				path = { "Misc", "DeathLog" },
				since = "1.1.13",
				apply = function()
					local m = K:GetModule("DeathLog", true)
					if m and m.ApplySettings then
						m:ApplySettings()
					end
				end,
				tooltip = L["After you die, keep what hit you: each hit with its source, school, overkill and your health along the way, for your last five deaths this session. Type /kkdeath, or click the Death Log button shown while you are dead."],
			},

			{ kind = "header", label = L["Logging and Screenshots"] },
			{ kind = "check", label = L["Achievement Screenshot"], path = { "QoL", "AchievementShot" }, apply = ToggleQoL("AchievementShot"), tooltip = L["Take a screenshot a moment after you earn an achievement."] },
			{ kind = "check", label = L["Automatic Combat Logging"], path = { "QoL", "AutoLog" }, apply = ToggleQoL("AutoLog"), tooltip = L["Turn combat logging on when you enter a raid and off half a minute after you leave. A log you start yourself is never stopped."] },
		},
	},

	{
		name = "Skins",
		icon = "Interface/ICONS/INV_Chest_Cloth_17",
		title = L["Skins"],
		controls = {
			{ kind = "header", label = L["Character and Inspect"] },
			{ kind = "check", label = L["Character and Inspect Frames"], path = { "Skins", "CharacterFrames" }, reload = true, tooltip = L["Put a class background behind the model on the Character and Inspect windows. The windows themselves keep their stock look."] },
			{ kind = "check", label = L["Wider Character and Inspect"], path = { "Skins", "CharacterFramesWide" }, reload = true, dependsOn = { "Skins", "CharacterFrames" }, tooltip = L["Make the paper doll tab and the inspect window wider so the model has room. Another open window may overlap the extra width."] },
			{ kind = "check", label = L["Inspect Item Level"], path = { "Skins", "InspectItemLevel" }, since = "1.1.0", dependsOn = { "Skins", "CharacterFrames" }, tooltip = L["Show the inspected player's average item level on the inspect window, between the model and the weapon slots."] },
			{ kind = "check", label = L["Character and Inspect Slots"], path = { "Skins", "CharacterSlots" }, reload = true, tooltip = L["Restyle the equipment slots on the Character and Inspect frames. Square icons, a border tinted by item quality, and the item level on each slot."] },
			{ kind = "check", label = L["Gems and Enchant Markers"], path = { "Skins", "GearInfo" }, reload = true, dependsOn = { "Skins", "CharacterSlots" }, tooltip = L["Show a red marker beside a slot that is missing an enchant, and the gems socketed in each item."] },
			{ kind = "check", label = L["Durability Tab"], path = { "Skins", "DurabilityTab" }, since = "1.1.20", apply = RefreshDurabilityTab, tooltip = L["Show the durability of your most worn piece on a tab under the character window. Point at it to see what is damaged or broken and what the repair costs."] },

			{ kind = "header", label = L["Windows"] },
			{ kind = "check", label = L["Loss of Control Alert"], path = { "Skins", "LossOfControl" }, since = "1.1.19", reload = true, tooltip = L["Restyle the alert in the middle of the screen that shows when you are stunned, silenced or feared. Move it with the game's Edit Mode."] },
			{
				kind = "button",
				label = L["Test Loss of Control"],
				since = "1.1.19",
				dependsOn = { "Skins", "LossOfControl" },
				tooltip = L["Show the alert for a few seconds where the real one appears."],
				onClick = function()
					local module = K:GetModule("LossOfControl", true)
					if module then
						module:Test()
					end
				end,
			},
			{ kind = "check", label = L["Timer Bars"], path = { "Skins", "MirrorTimers" }, since = "1.0.0-beta7", reload = true, tooltip = L["Restyle the breath, fatigue and feign death bars to match the UI, with a color for each and the seconds left. Move them with the game's Edit Mode. The battleground and arena start countdown bar gets the same look."] },
			{ kind = "check", label = L["Social Class Colors"], path = { "Skins", "SocialColors" }, reload = true, tooltip = L["Class colored names, and levels colored by difficulty, in the Friends and Who panels."] },
			{ kind = "check", label = L["Skin Game Menu"], path = { "Skins", "GameMenu" }, reload = true, tooltip = L["Restyle the pause menu and add a KkthnxUI button that opens these options."] },
			{ kind = "check", label = L["Popups"], path = { "Skins", "Popups" }, since = "1.1.22", reload = true, tooltip = L["Restyle the game's popups to match the game menu: confirmations, ready and role checks, group invites and quest timers."] },
			{ kind = "check", label = L["Skin Damage Meter"], path = { "Skins", "DamageMeter" }, since = "1.1.2", reload = true, tooltip = L["Restyle the game's own damage meter to match the UI. Size, bar style and opacity still come from Edit Mode."] },
			{ kind = "check", label = L["Skin Profession Bars"], path = { "Skins", "Professions" }, since = "1.1.18", reload = true, tooltip = L["Draw the skill bars in the professions window with the UI's bar texture, in a color for each profession."] },
			{ kind = "check", label = L["Skin Spellbook Icons"], path = { "Skins", "SpellBook" }, since = "1.1.20", reload = true, tooltip = L["Put the UI's border on the icons in the spellbook and in spell flyouts, with matching hover and press effects. Spells that are not on your action bars pulse gold, and spells you can train pulse green."] },
			{ kind = "check", label = L["Skin Objective Tracker"], path = { "Skins", "ObjectiveTracker" }, reload = true, tooltip = L["Strip the quest tracker to text with our font and collapse arrows, border its quest item buttons, and recolor its bars."] },
			{ kind = "check", label = L["Class Colored Bars"], path = { "Skins", "ObjectiveTrackerClassColor" }, reload = true, tooltip = L["Tint quest progress and timer bars with your class color instead of the accent color."], dependsOn = { "Skins", "ObjectiveTracker" } },

			{ kind = "header", label = L["Details"] },
			{ kind = "check", label = L["KkthnxUI Skin in Details"], path = { "Skins", "Details" }, reload = true, tooltip = L["Adds a KkthnxUI skin to the Details! skin list. Nothing changes until you pick it in a window's options or use the button below."] },
			{
				kind = "button",
				label = L["Apply to Details Windows"],
				tooltip = L["Switch every open Details window to the KkthnxUI skin."],
				dependsOn = { "Skins", "Details" },
				onClick = function()
					local module = K:GetModule("DetailsSkin", true)
					local count = module and module:ApplyToAll() or 0
					if count > 0 then
						K.Print(L["Applied the KkthnxUI skin to %d Details windows."], count)
					else
						K.Print(L["No open Details windows to apply it to. Is Details loaded?"])
					end
				end,
			},
		},
	},

	{
		name = "Movers",
		icon = "Interface/ICONS/Ability_Hunter_MasterMarksman",
		title = L["Move UI"],
		custom = "Movers",
	},

	-- Built in Profiles.lua.
	{
		name = "Profiles",
		icon = "Interface/ICONS/INV_Misc_Note_01",
		title = L["Profiles"],
		custom = "Profiles",
	},
	-- Built by WhatsNew.lua from the controls tagged with the newest release.
	{
		name = "WhatsNew",
		title = L["What's New"],
		custom = "WhatsNew",
	},
	-- Built in About.lua.
	{
		name = "About",
		title = L["About"],
		custom = "About",
	},
}
