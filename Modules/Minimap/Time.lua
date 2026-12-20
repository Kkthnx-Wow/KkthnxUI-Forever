--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Minimap/Time.lua
	Purpose:
		The time datatext across the bottom of the minimap. Honours the game's
		clock CVars, flags pending calendar invites in red, and shows a lockout
		summary on hover. Left-click opens the calendar, right-click the clock
		window with the alarm and the stopwatch switch.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("Minimap")

local _G = _G
local format = string.format
local date = _G.date
local tonumber = tonumber

local GetGameTime = _G.GetGameTime
local GetCVarBool = _G.GetCVarBool
local ToggleCalendar = _G.ToggleCalendar
local ToggleTimeManager = _G.ToggleTimeManager
local GameTime_GetLocalTime = _G.GameTime_GetLocalTime
local GameTime_GetGameTime = _G.GameTime_GetGameTime
local RequestRaidInfo = _G.RequestRaidInfo
local GetNumSavedInstances = _G.GetNumSavedInstances
local GetSavedInstanceInfo = _G.GetSavedInstanceInfo
local SecondsToTime = _G.SecondsToTime
local C_Calendar = _G.C_Calendar
local C_DateAndTime = _G.C_DateAndTime

local Minimap = _G.Minimap

local RAID_INFO_INTERVAL = 60
local lastRaidInfo = -RAID_INFO_INTERVAL

-- Current time string plus whether calendar invites are pending. Honours the
-- military-time and local-time CVars like the Blizzard clock does.
local function TimeText()
	local pending = C_Calendar and C_Calendar.GetNumPendingInvites and C_Calendar.GetNumPendingInvites() > 0
	local hour, minute
	if GetCVarBool("timeMgrUseLocalTime") then
		hour, minute = tonumber(date("%H")), tonumber(date("%M"))
	else
		hour, minute = GetGameTime()
	end
	hour = hour or 0
	minute = minute or 0

	if GetCVarBool("timeMgrUseMilitaryTime") then
		return format("%02d:%02d", hour, minute), pending
	end
	local suffix = hour < 12 and (_G.TIMEMANAGER_AM or "AM") or (_G.TIMEMANAGER_PM or "PM")
	local h = hour % 12
	if h == 0 then
		h = 12
	end
	return format("%d:%02d %s", h, minute, suffix), pending
end


-- Hover tooltip. Date, both clocks, and this character's saved instance lockouts.
-- point is where the tooltip opens, left of the map unless the caller says.
function Module:TimeTooltip(anchor, point)
	-- Every call is a server request, and the tooltip rebuilds on each hover, so
	-- ask at most once per RAID_INFO_INTERVAL. The lockouts barely change.
	local now = _G.GetTime()
	if RequestRaidInfo and now - lastRaidInfo >= RAID_INFO_INTERVAL then
		lastRaidInfo = now
		RequestRaidInfo()
	end
	GameTooltip:SetOwner(anchor, point or "ANCHOR_LEFT")
	GameTooltip:ClearLines()

	local today = C_DateAndTime and C_DateAndTime.GetCurrentCalendarTime and C_DateAndTime.GetCurrentCalendarTime()
	if today and _G.FULLDATE and _G.CALENDAR_WEEKDAY_NAMES and _G.CALENDAR_FULLDATE_MONTH_NAMES then
		GameTooltip:AddLine(format(_G.FULLDATE, _G.CALENDAR_WEEKDAY_NAMES[today.weekday], _G.CALENDAR_FULLDATE_MONTH_NAMES[today.month], today.monthDay, today.year), K.Colors.info[1], K.Colors.info[2], K.Colors.info[3])
		GameTooltip:AddLine(" ")
	end
	if GameTime_GetLocalTime then
		GameTooltip:AddDoubleLine(_G.TIMEMANAGER_TOOLTIP_LOCALTIME or "Local Time", GameTime_GetLocalTime(true), K.Colors.info[1], K.Colors.info[2], K.Colors.info[3], 1, 1, 1)
	end
	if GameTime_GetGameTime then
		GameTooltip:AddDoubleLine(_G.TIMEMANAGER_TOOLTIP_REALMTIME or "Realm Time", GameTime_GetGameTime(true), K.Colors.info[1], K.Colors.info[2], K.Colors.info[3], 1, 1, 1)
	end

	local saved = GetNumSavedInstances and GetNumSavedInstances() or 0
	local shownHeader = false
	for i = 1, saved do
		local name, _, reset, _, locked, extended, _, _, _, diffName = GetSavedInstanceInfo(i)
		if name and (locked or extended) then
			if not shownHeader then
				GameTooltip:AddLine(" ")
				GameTooltip:AddLine(_G.RAID_INFO or "Saved Instances", K.Colors.info[1], K.Colors.info[2], K.Colors.info[3])
				shownHeader = true
			end
			local r, g, b = extended and 0.3 or 1, 1, extended and 0.3 or 1
			GameTooltip:AddDoubleLine(name .. " " .. K.ColorText("muted", diffName or ""), SecondsToTime(reset or 0, true, nil, 3), 1, 1, 1, r, g, b)
		end
	end

	GameTooltip:AddLine(" ")
	GameTooltip:AddLine(K.ColorText("info", L["Left Click"]) .. " " .. L["Calendar"] .. "   " .. K.ColorText("info", L["Right Click"]) .. " " .. (_G.TIMEMANAGER_TITLE or L["Stopwatch"]), K.Colors.muted[1], K.Colors.muted[2], K.Colors.muted[3])
	GameTooltip:Show()
end

function Module:CreateClock()
	if not C.Minimap.ShowClock then
		return
	end

	local clock = CreateFrame("Button", nil, Minimap)
	clock:SetSize(64, 16)
	-- 3 up puts the strip about 2 above the map's bottom edge, as the zone strip
	-- sits about 2 below its top.
	clock:SetPoint("BOTTOM", Minimap, "BOTTOM", 0, 3)

	local text = clock:CreateFontString(nil, "OVERLAY")
	K.SetFont(text, C.Minimap.ClockFontSize or 12, K.FontOutlineStyle())
	-- Centred rather than filling the button, so the strip below can hug the time
	-- itself instead of stretching the full click area.
	text:SetPoint("CENTER")
	clock.Text = text
	self.clock = clock

	-- The shared strip, spanning the full map width like the zone name and the
	-- coordinates rather than hugging the time. Parented to the map, not the button,
	-- so it can reach wider than the click area.
	local shade = K.CreateTextShade(Minimap, "ARTWORK", 6)
	shade.Holder:SetPoint("LEFT", Minimap, "LEFT", 0, 0)
	shade.Holder:SetPoint("RIGHT", Minimap, "RIGHT", 0, 0)
	shade.Holder:SetPoint("TOP", text, "TOP", 0, 2)
	-- 2 above and below the text as it really draws, like the zone strip.
	shade.Holder:SetHeight(K.DrawnFontSize(text) + 4)
	shade:SetColor(K.StripColor[1], K.StripColor[2], K.StripColor[3], K.GradientAlpha.strip)
	shade:Show()
	clock.Shade = shade

	clock:SetScript("OnMouseUp", function(_, button)
		if button == "RightButton" then
			if ToggleTimeManager then
				ToggleTimeManager()
			end
		elseif ToggleCalendar then
			ToggleCalendar()
		end
	end)
	clock:SetScript("OnEnter", function(self2)
		Module:TimeTooltip(self2)
	end)
	clock:SetScript("OnLeave", GameTooltip_Hide)

	-- Once a second on the datatext itself, from a looping animation so nothing
	-- runs between ticks.
	local function Refresh()
		local str, pending = TimeText()
		text:SetText(str)
		if pending then
			text:SetTextColor(K.Colors.negative[1], K.Colors.negative[2], K.Colors.negative[3])
		else
			text:SetTextColor(K.Colors.offWhite[1], K.Colors.offWhite[2], K.Colors.offWhite[3])
		end
	end
	Refresh()
	clock.Refresh = Refresh
	K.NewTicker(clock, 1, Refresh)
end

-- Text size and on or off from the options. Built the first time it is switched
-- on. The ticker rests while the clock is hidden.
function Module:ApplyClock()
	local clock = self.clock
	if not clock then
		self:CreateClock()
		return
	end
	local text, shown = clock.Text, C.Minimap.ShowClock and true or false
	K.SetFont(text, C.Minimap.ClockFontSize or 12, K.FontOutlineStyle())
	clock.Shade.Holder:SetHeight(K.DrawnFontSize(text) + 4)
	clock.Shade:SetShown(shown)
	clock:SetShown(shown)
	if shown then
		clock.Refresh()
	end
end
