-- The durability tab under the character window (Skins/DurabilityTab.lua).
local env = sandbox.env
env.issecretvalue = function(v)
	return v == "secret"
end
local K, C = sandbox:loadCore()
sandbox:setupConfig({})
check(C.Skins.DurabilityTab == true, "the tab is on by default")

env.STAT_FORMAT = "%s:"
env.INVSLOT_FIRST_EQUIPPED, env.INVSLOT_LAST_EQUIPPED = 1, 19

local gear = {}
env.GetInventoryItemDurability = function(slot)
	local item = gear[slot]
	if item then
		return item[1], item[2]
	end
end
env.GetInventoryItemLink = function(_, slot)
	return "|cff1eff00|Hitem:" .. slot .. "|h[Piece " .. slot .. "]|h|r"
end
env.GetInventoryItemTexture = function()
	return 134400
end
env.C_TooltipInfo = {
	GetInventoryItem = function(_, slot)
		return { repairCost = slot * 100 }
	end,
}
K.CoinString = function(copper)
	return copper .. "c"
end

local glows = {}
K.CreateHighlightBorder = function(host)
	local glow = sandbox.newFrame(sandbox, "Frame", nil, host)
	glow.Glow = {}
	glow:Hide()
	glows[#glows + 1] = glow
	return glow
end
K.SetBorderColor = function(target, r)
	target.red = r
end
local function Lit()
	local n = 0
	for _, glow in ipairs(glows) do
		n = n + (glow:IsShown() and 1 or 0)
	end
	return n
end

local lines, owner = {}, nil
env.GameTooltip = {
	SetOwner = function(_, frame)
		owner, lines = frame, {}
	end,
	GetOwner = function()
		return owner
	end,
	ClearAllPoints = function() end,
	SetPoint = function() end,
	AddLine = function(_, text)
		lines[#lines + 1] = { text }
	end,
	AddDoubleLine = function(_, left, right)
		lines[#lines + 1] = { left, right }
	end,
	Show = function() end,
	Hide = function()
		owner = nil
	end,
}

local window = sandbox.newFrame(sandbox, "Frame", "CharacterFrame", env.UIParent)
local page = sandbox.newFrame(sandbox, "Frame", "PaperDollFrame", window)
local pane = sandbox.newFrame(sandbox, "Frame", nil, window)
rawset(window, "RightPaneHost", pane)
env.CharacterFrame, env.PaperDollFrame = window, page
for _, name in ipairs({ "Head", "Chest", "MainHand" }) do
	env["Character" .. name .. "Slot"] = sandbox.newFrame(sandbox, "Button", nil, page)
end

sandbox:load("Modules/Skins/DurabilityTab.lua")
local Tab = sandbox:module("DurabilityTab")
Tab:OnEnable()

local watcher, tab
for _, frame in ipairs(sandbox.frames) do
	if frame:GetParent() == page and frame:GetScript("OnEvent") then
		watcher = frame
	end
end
check(watcher ~= nil, "the watcher hangs from the paper doll page")
for _, frame in ipairs(sandbox.frames) do
	if frame:GetParent() == watcher then
		tab = frame
	end
end
check(tab ~= nil, "and holds the tab")
check(rawget(page, "Tabs") == nil and rawget(window, "Tabs") == nil, "nothing is added to Blizzard's tab lists")
local function Under(frame, side)
	side = side or ""
	local point, relative, relativePoint = tab:GetPoint(1)
	return tab:GetNumPoints() == 1 and point == "TOP" .. side and relative == frame and relativePoint == "BOTTOM" .. side
end
check(Under(pane), "it is centred under the stats pane")
pane:Hide()
pane:GetScript("OnHide")(pane)
check(Under(window, "RIGHT"), "and at the window's bottom right while the pane is folded away")
pane:Show()
pane:GetScript("OnShow")(pane)
check(Under(pane), "and back again")
pane:Hide()
window:GetScript("OnShow")(window)
check(Under(window, "RIGHT"), "a pane saved as folded is seen as the window opens")
pane:Show()
window:GetScript("OnShow")(window)
check(not watcher:IsEventRegistered("UPDATE_INVENTORY_DURABILITY"), "no events while the window is closed")

local function Open()
	watcher:GetScript("OnShow")(watcher)
end

Open()
check(watcher:IsEventRegistered("UPDATE_INVENTORY_DURABILITY"), "events are heard while it shows")
check(not tab:IsShown(), "no tab with nothing on that wears")

gear = { [1] = { 60, 60 }, [5] = { 42, 100 }, [16] = { 80, 100 } }
sandbox:fire("UPDATE_INVENTORY_DURABILITY")
check(tab.Label:GetText() == "Durability:", "labelled like a stat row")
check(tab:IsShown() and tab.Value:GetText():find("42%", 1, true), "the tab shows the most worn piece")

tab:GetScript("OnEnter")(tab)
check(owner == tab and #lines == 5, "a title, two damaged pieces, a gap and the cost")
check(lines[2][1]:find("Piece 5", 1, true) and lines[3][1]:find("Piece 16", 1, true), "worst first, and the whole piece is left out")
check(not lines[2][1]:find("[", 1, true), "item names have no brackets")
check(lines[2][2]:find("42 / 100", 1, true) and lines[2][2]:find("42%", 1, true), "with what is left")
check(lines[5][2] == "2100c", "the cost adds up the damaged pieces")
check(Lit() == 2, "both slots light up")

gear[16] = { 0, 100 }
sandbox:fire("UPDATE_INVENTORY_DURABILITY")
check(lines[2][1]:find("Piece 16", 1, true) and lines[2][2]:find("Broken", 1, true), "a piece that breaks moves to the top of the open list")
check(tab.Value:GetText():find("0%", 1, true), "and the tab reads zero")

gear = { [1] = { 60, 60 } }
sandbox:fire("UPDATE_INVENTORY_DURABILITY")
check(tab.Value:GetText() == "100%", "and whole gear is plain white text")
check(#lines == 2 and lines[2][1] == "Nothing you have on is damaged.", "repaired gear says so")
check(Lit() == 0, "and no slot stays lit")
tab:GetScript("OnLeave")(tab)
check(owner == nil, "the list closes with the mouse")

-- A value the game hides counts as nothing to show.
gear = { [5] = { "secret", "secret" } }
check(pcall(tab:GetScript("OnEnter"), tab), "the list opens whatever the game sends")

C.Skins.DurabilityTab = false
Tab:Refresh()
check(not watcher:IsShown(), "switching the option off hides it at once")
watcher:GetScript("OnHide")(watcher)
check(not watcher:IsEventRegistered("UPDATE_INVENTORY_DURABILITY"), "and it stops listening")
C.Skins.DurabilityTab = true
Tab:Refresh()
check(watcher:IsShown(), "switching it on brings it back")
