-- Tooltip review fixes (Modules/Tooltip): aura tooltips are read through the
-- UnitAura post call, which covers every aura setter the buff frame uses
-- (SetUnitAuraByAuraInstanceID among them), never call Show, and follow the
-- Show IDs option live. The inline icon crop leaves markup that already
-- carries its own texcoords alone.
local env = sandbox.env

local UNIT_AURA = 7
local postCalls = {}
env.Enum = { TooltipDataType = { Item = 0, Spell = 1, Unit = 2, Currency = 5, Mount = 6, UnitAura = UNIT_AURA, Toy = 8 } }
env.TooltipDataProcessor = {
	AddTooltipPostCall = function(kind, fn)
		postCalls[kind] = postCalls[kind] or {}
		table.insert(postCalls[kind], fn)
	end,
}
env.issecretvalue = function(v)
	return type(v) == "table" and v.secret == true
end

-- Lines are font strings found by name, the way the files look them up.
local function FakeTooltip(name)
	local tt = { name = name, shows = 0, rows = {}, info = nil, setters = {} }
	function tt:GetName()
		return self.name
	end
	function tt:IsForbidden()
		return false
	end
	function tt:NumLines()
		return #self.rows
	end
	function tt:AddLine(text)
		local row = { text = text }
		function row.GetText()
			return row.text
		end
		function row.SetText(_, value)
			row.text = value
		end
		function row.SetFormattedText(_, fmt, ...)
			row.text = string.format(fmt, ...)
		end
		self.rows[#self.rows + 1] = row
		env[self.name .. "TextLeft" .. #self.rows] = row
	end
	function tt:AddDoubleLine(left, right)
		self:AddLine(left .. ": " .. right)
	end
	function tt:Show()
		self.shows = self.shows + 1
	end
	function tt:GetProcessingTooltipInfo()
		return self.info
	end
	function tt:GetTooltipData()
		return nil
	end
	-- A hook on any aura setter is recorded, so the test can see none is made.
	for _, setter in ipairs({ "SetUnitAura", "SetUnitBuffByAuraInstanceID", "SetUnitAuraByAuraInstanceID" }) do
		tt[setter] = function() end
	end
	return tt
end

local tip = FakeTooltip("GameTooltip")
env.GameTooltip = tip
env.ItemRefTooltip = FakeTooltip("ItemRefTooltip")

local hookedSetters = {}
local realHook = env.hooksecurefunc
env.hooksecurefunc = function(a, b, c)
	if a == tip then
		hookedSetters[#hookedSetters + 1] = b
		return
	end
	return realHook(a, b, c)
end

local auraByInstance = { [55] = { spellId = 1234 } }
env.C_UnitAuras = {
	GetAuraDataByIndex = function()
		return nil
	end,
	GetAuraDataByAuraInstanceID = function(_, id)
		return auraByInstance[id]
	end,
}
env.IsShiftKeyDown = function()
	return true
end
env.UnitIsPlayer = function()
	return true
end
env.UnitIsUnit = function()
	return false
end
env.SOURCE = "Source:"
env.COLLECTED = "Collected"
env.NOT_COLLECTED = "Not collected"
env.C_MountJournal = {
	GetMountFromSpell = function(spell)
		return spell == 458 and 6 or nil
	end,
	GetMountInfoByID = function()
		return "Brown Horse", 458, nil, nil, nil, nil, nil, nil, nil, nil, true
	end,
	GetMountInfoExtraByID = function()
		return nil, nil, "Vendor: Katie Hunter"
	end,
}

local K, C = sandbox:loadCore()
sandbox:setupConfig({})
sandbox:load("Modules/Tooltip/Core.lua")
sandbox:load("Modules/Tooltip/IDs.lua")
sandbox:load("Modules/Tooltip/Icons.lua")
sandbox:load("Modules/Tooltip/MountSource.lua")
local Module = sandbox:module("Tooltip")

C.Tooltip.ShowIDs = true
C.Tooltip.ShowIcons = true
C.Tooltip.ShowMountSource = true
Module:SetupIDs()
Module:SetupIcons()
Module:SetupMountSource()

check(#hookedSetters == 0, "no aura setter on the tooltip is hooked (got " .. table.concat(hookedSetters, ", ") .. ")")
check(postCalls[UNIT_AURA] ~= nil, "aura tooltips are read through the UnitAura post call")

local function ShowAura(data, info)
	tip.rows, tip.shows, tip.info = {}, 0, info
	tip:AddLine("Rejuvenation")
	for _, fn in ipairs(postCalls[UNIT_AURA] or {}) do
		fn(tip, data)
	end
	local texts = {}
	for i, row in ipairs(tip.rows) do
		texts[i] = row.text
	end
	return texts
end

local function Has(texts, wanted)
	for _, text in ipairs(texts) do
		if text == wanted then
			return true
		end
	end
	return false
end

-- The spell id the data carries.
local lines = ShowAura({ id = 774 }, { getterName = "GetUnitAuraByAuraInstanceID", getterArgs = { "player", 9, n = 2 } })
check(Has(lines, "Spell ID: 774"), "an aura found by instance id shows its spell id")
check(tip.shows == 0, "the aura post call does not Show the tooltip")

-- No id in the data: read from the aura the getter names.
lines = ShowAura({}, { getterName = "GetUnitAuraByAuraInstanceID", getterArgs = { "target", 55, n = 2 } })
check(Has(lines, "Spell ID: 1234"), "without data.id the spell id comes from the aura instance")

-- A secret id is skipped.
lines = ShowAura({ id = { secret = true } }, nil)
check(not Has(lines, "Spell ID: table"), "a secret spell id is not shown")

-- Show IDs stays live.
K:SetConfig({ "Tooltip", "ShowIDs" }, false)
lines = ShowAura({ id = 774 }, nil)
check(not Has(lines, "Spell ID: 774"), "turned off without reload: no aura spell id")
K:SetConfig({ "Tooltip", "ShowIDs" }, true)

-- Mount source on another player's mount buff, with Shift held.
lines = ShowAura({ id = 458 }, { getterName = "GetUnitAuraByAuraInstanceID", getterArgs = { "target", 3, n = 2 } })
check(Has(lines, "Source:: Not collected") or Has(lines, "Source:: Collected"), "the mount source shows on an aura found by instance id")
check(Has(lines, "Vendor: Katie Hunter"), "the mount's source text shows")
check(tip.shows == 0, "the mount source does not Show the tooltip")

-- ---------------------------------------------------------------------------
-- Inline icon crop
-- ---------------------------------------------------------------------------
local CROP = "0:0:64:64:5:59:5:59"
local function Crop(text)
	tip.rows = {}
	tip:AddLine("Title")
	tip:AddLine(text)
	Module.AddTooltipIcon(tip)
	return tip.rows[2].text
end

check(Crop("|Tpath\\icon:0|t Reagent") == "|Tpath\\icon:14:14:" .. CROP .. "|t Reagent", "a sized icon is cropped")
check(Crop("|Tpath\\icon|t Reagent") == "|Tpath\\icon:14:14:" .. CROP .. "|t Reagent", "an unsized icon is cropped")
local sheet = "|Tpath\\sheet:0:0:0:0:256:256:0:64:0:64|t Part"
check(Crop(sheet) == sheet, "markup with its own texcoords is left alone")
local done = "|Tpath\\icon:14:14:" .. CROP .. "|t Reagent"
check(Crop(done) == done, "an icon already cropped stays the same")
