--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Tooltip/ItemCount.lua
	Purpose:
		Tell the player how many of an item they hold, in the bags and in the bank,
		at the bottom of the item tooltip. Only shown when it adds something: more
		than one in the bags, or any in the bank. The bank count is the difference
		between the total and the bag count, so it follows whatever the client
		counts as bank on this build.

		Below it, the other characters on this realm that hold the item, from what
		the bags remember of them (Bags/Storage.lua).
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("Tooltip")

local ipairs = ipairs
local format = string.format
local tconcat = table.concat

local C_Item = C_Item
local IsSecret = K.IsSecret

-- Characters named on a tooltip. The total counts the rest.
local MAX_CHARACTERS = 6

-- "5  Bags", or "12  Bags 5  Bank 7" when they are in more than one place.
local function PlacesText(row, storage)
	local parts = {}
	for _, place in ipairs(storage.PLACES) do
		if row[place] > 0 then
			parts[#parts + 1] = storage.NAMES[place] .. " " .. row[place]
		end
	end
	if #parts == 1 then
		-- The one place holds them all, so its number would only repeat the total.
		parts[1] = parts[1]:match("^(.-) %d+$")
	end
	return row.total .. "  " .. K.ColorText("muted", tconcat(parts, "  "))
end

local function AddOthers(tt, id, ownCount)
	local bags = K:GetModule("Bags", true)
	if not (bags and bags.OtherCounts and C.Bags.Enable) then
		return
	end
	local list, sum = bags:OtherCounts(id)
	if #list == 0 then
		return
	end
	local info, gold = K.Colors.info, K.Colors.gold
	for i, row in ipairs(list) do
		if i > MAX_CHARACTERS then
			tt:AddLine(format(L["%d more"], #list - MAX_CHARACTERS), K.Colors.muted[1], K.Colors.muted[2], K.Colors.muted[3])
			break
		end
		tt:AddDoubleLine(K.ClassColorText(row.class, row.name), PlacesText(row, bags.Storage), 1, 1, 1, info[1], info[2], info[3])
	end
	if #list > 1 or ownCount > 0 then
		tt:AddDoubleLine(L["Total"], sum + ownCount, gold[1], gold[2], gold[3], info[1], info[2], info[3])
	end
end

function Module:SetupItemCount()
	if not (TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item) then
		return
	end
	if not (C_Item and C_Item.GetItemCount) then
		return
	end

	TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt, data)
		if not C.Tooltip.ShowItemCount then
			return
		end
		data = Module.ReadableData(data)
		if tt:IsForbidden() or not data then
			return
		end
		local id = data.id
		if IsSecret(id) or not id then
			return
		end

		local bags = C_Item.GetItemCount(id, false) or 0
		local total = C_Item.GetItemCount(id, true) or 0
		local bank = total - bags
		if bags > 1 or bank > 0 then
			local muted, info = K.Colors.muted, K.Colors.info
			local right = bank > 0 and format("%d  %s %d|r", bags, K.ColorHex("muted") .. (BANK or "Bank"), bank) or tostring(bags)
			tt:AddDoubleLine(BAGSLOT or "Bags", right, muted[1], muted[2], muted[3], info[1], info[2], info[3])
		end
		if C.Tooltip.ShowAltItemCount then
			AddOthers(tt, id, total)
		end
	end)
end
