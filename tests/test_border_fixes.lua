-- Border colours and hover glows: the style stays the one the session began with,
-- a chat link tooltip and a switched off option keep no quality colour, and no
-- button loses its hover glow to a later SetScript.
local env = sandbox.env
local open = getfenv(0).io.open

local postCalls = {}
env.Enum = { TooltipDataType = setmetatable({ Item = 0, Unit = 2 }, {
	__index = function()
		return 99
	end,
}) }
env.TooltipDataProcessor = {
	AllTypes = "ALL",
	AddTooltipPostCall = function(kind, fn)
		postCalls[kind] = postCalls[kind] or {}
		table.insert(postCalls[kind], fn)
	end,
}
env.C_Item = {
	GetItemInfo = function()
		return "Item", "link", 4
	end,
	GetItemQualityColor = function()
		return 0.64, 0.21, 0.93
	end,
}

local K, C = sandbox:loadCore()
sandbox:setupConfig({})
K.CreateMover = function() end

-- ---------------------------------------------------------------------------
-- The style of the session
-- ---------------------------------------------------------------------------

C.General.BorderStyle = "KkthnxUI"
check(type(K.LockBorderStyle) == "function", "the style can be fixed for the session")
if K.LockBorderStyle then
	K.LockBorderStyle()
end
local size = K.GetBorderMetrics()
C.General.BorderStyle = "AzeriteUI"
check(K.GetBorderMedia("Border"):find("\\KkthnxUI\\Border", 1, true) ~= nil, "a new style waits for the reload")
check(K.GetBorderMetrics() == size, "its size too")
check(K.GetBorderStyle and K.GetBorderStyle() == "KkthnxUI", "and the proc glow can ask which one is drawn")

-- ---------------------------------------------------------------------------
-- Tooltips
-- ---------------------------------------------------------------------------

local function Tip()
	local tt = sandbox.newFrame(sandbox, "GameTooltip")
	local border = {}
	function border:SetVertexColor(r, g, b, a)
		self.color = { r, g, b, a }
	end
	tt.KKUI_Border = border
	tt.SetOwner = function() end
	tt.GetItem = function()
		return "Item", "link"
	end
	return tt, border
end
local game = Tip()
local ref, border = Tip()
env.GameTooltip, env.ItemRefTooltip = game, ref
env.GameTooltip_SetDefaultAnchor = function() end

K:NewModule("Tooltip")
sandbox:load("Modules/Tooltip/Anchor.lua")
sandbox:load("Modules/Tooltip/UnitInfo.lua")
local TT = sandbox:module("Tooltip")
TT:SetupAnchor()
TT:SetupUnitInfo()

local function Data(tt, kind)
	for _, key in ipairs({ "ALL", kind }) do
		for _, fn in ipairs(postCalls[key] or {}) do
			fn(tt, { type = kind })
		end
	end
end
C.Tooltip.BorderColor = true
Data(ref, 0)
check(border.__customColor and border.color[1] == 0.64, "an item link takes the quality colour")
Data(ref, 1)
check(not border.__customColor, "a spell link after it does not keep it")
Data(ref, 0)
ref:SetOwner(env.UIParent, "ANCHOR_PRESERVE")
check(not border.__customColor, "nor does a tooltip that starts over")

Data(ref, 0)
C.Tooltip.BorderColor = false
Data(ref, 0)
check(not border.__customColor, "with the option off the colour goes")
game.KKUI_Border.__customColor = true
game:SetOwner(env.UIParent, "ANCHOR_NONE")
check(not game.KKUI_Border.__customColor, "on the game's main tooltip too")

-- ---------------------------------------------------------------------------
-- Hover glows
-- ---------------------------------------------------------------------------

-- The glow is hooked on OnEnter and OnLeave, so a SetScript further down in the
-- same function takes it away. Every file the addon loads is read for that.
local GLOWS = { "StyleButtonStates", "AddBorderHover", "SkinCheckBox", "SkinButton" }
local files = 0
for _, path in ipairs(sandbox.loadList) do
	path = path:gsub("\\", "/")
	local file = not path:find("^Libraries/") and open(path, "rb")
	if file then
		files = files + 1
		local lit, number = {}, 0
		for line in (file:read("*a"):gsub("\r", "") .. "\n"):gmatch("(.-)\n") do
			number = number + 1
			if line:find("^%S") or line:find("function%(") and line:find("^\t?local function") then
				lit = {}
			end
			local fresh = line:match("^%s*local ([%w_]+) =") or line:match("^%s*([%w_]+) = CreateFrame")
			if fresh then
				lit[fresh] = nil
			end
			for _, name in ipairs(GLOWS) do
				local target = line:match("K%." .. name .. "%(([%w_]+)")
				if target then
					lit[target] = true
				end
			end
			local target = line:match('([%w_]+):SetScript%("OnEnter"') or line:match('([%w_]+):SetScript%("OnLeave"')
			if target and lit[target] then
				check(false, path .. ":" .. number .. " drops the hover glow of " .. target)
			end
		end
		file:close()
	end
end
check(files > 100, "the addon's own files were read")
local fishing = open("Modules/QoL/FishingBar.lua", "rb"):read("*a")
check(not fishing:find('Button:SetScript("OnEnter"', 1, true), "the fishing buttons keep theirs")
