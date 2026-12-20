-- Tint Known Collectibles switches on and off without a reload. Off puts the
-- colours Blizzard gave back and leaves no hook running, including the Guild
-- Bank hook made when that addon loads; on again hooks nothing twice.

local K = sandbox:loadCore()
sandbox:setupConfig({})
local env = sandbox.env
local C = env.KkthnxUI[2]

-- A texture that remembers its colour.
local function newIcon()
	local icon = { r = 1, g = 1, b = 1 }
	function icon:SetVertexColor(r, g, b)
		self.r, self.g, self.b = r, g, b
	end
	function icon:GetVertexColor()
		return self.r, self.g, self.b
	end
	return icon
end

local function newButton()
	local button = sandbox:newFrame("Button")
	button.Icon = newIcon()
	return button
end

local tintCalls = 0
env.GetItemButtonIconTexture = function(button)
	return button.Icon
end
env.SetItemButtonTextureVertexColor = function(button, r, g, b)
	tintCalls = tintCalls + 1
	button.Icon:SetVertexColor(r, g, b)
end

env.ITEM_SPELL_KNOWN = "Already known"
env.COLLECTED = "Collected"
env.MERCHANT_ITEMS_PER_PAGE = 2
env.BUYBACK_ITEMS_PER_PAGE = 2
env.MAX_GUILDBANK_SLOTS_PER_TAB = 1
env.NUM_SLOTS_PER_GUILDBANK_GROUP = 14
local RECIPE = 9
env.Enum.ItemClass = env.Enum.ItemClass or {}
env.Enum.ItemClass.Recipe = RECIPE

-- Two known recipes on the vendor; the second is sold out.
local function link(id)
	return "|cffffffff|Hitem:" .. id .. "::::::::|h[Recipe]|h|r"
end
env.GetMerchantNumItems = function()
	return 2
end
env.GetMerchantItemLink = function(i)
	return link(1000 + i)
end
env.C_MerchantFrame.GetItemInfo = function(i)
	return { isUsable = true, numAvailable = i == 2 and 0 or -1 }
end
env.C_Item.GetItemInfo = function()
	return "Recipe", nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, RECIPE
end
env.C_Item.IsCosmeticItem = function()
	return false
end
env.C_TooltipInfo.GetHyperlink = function()
	return { lines = { { leftText = "Already known" } } }
end

local buttons = { newButton(), newButton() }
env.MerchantItem1ItemButton = buttons[1]
env.MerchantItem2ItemButton = buttons[2]
local merchant = sandbox:newFrame("Frame", "MerchantFrame")
merchant.page = 1
merchant.selectedTab = 1
env.MerchantFrame = merchant
-- Blizzard's own paint: white, grey for the sold out one.
env.MerchantFrame_UpdateMerchantInfo = function()
	buttons[1].Icon:SetVertexColor(1, 1, 1)
	buttons[2].Icon:SetVertexColor(0.5, 0.5, 0.5)
end
env.MerchantFrame_UpdateBuybackInfo = function() end

-- Guild Bank slot 1 holds a known recipe (read once the bank loads).
env.GetCurrentGuildBankTab = function()
	return 1
end
env.GetGuildBankItemInfo = function()
	return 134939, 1, false
end
env.GetGuildBankItemLink = function()
	return link(2001)
end

-- The Guild Bank is not loaded yet.
local loaded = {}
env.C_AddOns.IsAddOnLoaded = function(name)
	return loaded[name] or false, loaded[name] or false
end

sandbox:load("Modules/Misc/AlreadyKnown.lua")
local Module = sandbox:module("AlreadyKnown")
local jade = K.Colors.jade

local function near(icon, r, g, b)
	return math.abs(icon.r - r) < 0.001 and math.abs(icon.g - g) < 0.001 and math.abs(icon.b - b) < 0.001
end

local function set(on)
	C.AlreadyKnown.Enable = on
	Module:ApplyEnable()
end

-- On at login.
C.AlreadyKnown.Enable = true
Module:OnEnable()
check(Module:IsFeatureRunning("AlreadyKnown"), "on at login, the feature runs")
local updateMerchant = env.MerchantFrame_UpdateMerchantInfo
env.MerchantFrame_UpdateMerchantInfo()
check(near(buttons[1].Icon, jade[1], jade[2], jade[3]), "a known item is tinted")
check(near(buttons[2].Icon, jade[1] * 0.5, jade[2] * 0.5, jade[3] * 0.5), "a sold out known item gets the darker tint")

-- Off with the vendor open: Blizzard's colours come back, nothing runs after.
set(false)
check(not Module:IsFeatureRunning("AlreadyKnown"), "off stops the feature")
check(not Module:IsHooked("MerchantFrame_UpdateMerchantInfo"), "off switches the vendor hook off")
check(near(buttons[1].Icon, 1, 1, 1), "off puts the known item back to white")
check(near(buttons[2].Icon, 0.5, 0.5, 0.5), "off puts the sold out item back to Blizzard's grey")
tintCalls = 0
env.MerchantFrame_UpdateMerchantInfo()
check(tintCalls == 0, "off, a vendor repaint is left alone")

-- On again with the vendor open: painted at once, the same wrapper reused.
set(true)
check(near(buttons[1].Icon, jade[1], jade[2], jade[3]), "on again, the open vendor is tinted at once")
check(env.MerchantFrame_UpdateMerchantInfo == updateMerchant, "on again does not hook a second time")
tintCalls = 0
env.MerchantFrame_UpdateMerchantInfo()
check(tintCalls == 2, "on again, each item is tinted once per repaint: " .. tintCalls)

set(false)
check(near(buttons[2].Icon, 0.5, 0.5, 0.5), "off after the open-window paint restores Blizzard's grey")

-- A Blizzard repaint after the tint: that colour is left as it is.
set(true)
env.MerchantFrame_UpdateMerchantInfo()
buttons[1].Icon:SetVertexColor(0.9, 0, 0)
set(false)
check(near(buttons[1].Icon, 0.9, 0, 0), "a colour Blizzard set after the tint is not overwritten")

-- The Guild Bank loads while the option is on: hooked then, unhooked by off.
set(true)
local slot = newButton()
local bank = sandbox:newFrame("Frame", "GuildBankFrame")
bank.mode = "bank"
bank.Columns = { { Buttons = { slot } } }
bank.Update = function() end
env.GuildBankFrame = bank
loaded.Blizzard_GuildBankUI = true
sandbox:fire("ADDON_LOADED", "Blizzard_GuildBankUI")
check(Module:IsHooked(bank, "Update"), "the Guild Bank is hooked when it loads")
bank:Update()
check(near(slot.Icon, jade[1], jade[2], jade[3]), "a known Guild Bank item is tinted")

set(false)
check(not Module:IsHooked(bank, "Update"), "off switches the Guild Bank hook off too")
check(near(slot.Icon, 1, 1, 1), "off puts the Guild Bank item back to white")
tintCalls = 0
bank:Update()
check(tintCalls == 0, "off, a Guild Bank repaint is left alone")

-- On again: the already loaded Guild Bank is hooked inside the feature.
local update = bank.Update
set(true)
check(Module:IsHooked(bank, "Update"), "on again hooks the loaded Guild Bank")
check(bank.Update == update, "on again does not wrap the Guild Bank a second time")
set(false)
check(not Module:IsHooked(bank, "Update"), "and off takes it off again")

-- The auction house paints the rows its list shows, and only once it has a list.
local rows = {}
for i = 1, 3 do
	local cell = { Icon = newIcon(), IconBorder = newIcon(), rowData = { itemKey = { itemID = 3000 + i } } }
	local highlight = newIcon()
	highlight.SetAlpha, highlight.Show, highlight.Hide = function() end, function() end, function() end
	rows[i] = { cells = { {}, cell }, SelectedHighlight = highlight }
end
rows[2].cells = nil
local view = false
local scrollBox = { Update = function() end, HasView = function()
	return view
end, EnumerateFrames = function()
	return ipairs(rows)
end }
local auction = sandbox:newFrame("Frame", "AuctionHouseFrame")
auction.BrowseResultsFrame = { ItemList = { ScrollBox = scrollBox } }
env.AuctionHouseFrame = auction
set(true)
Module:HookAuctionHouse()
scrollBox:Update()
check(near(rows[1].cells[2].Icon, 1, 1, 1), "nothing is painted before the list is set up")
view = true
scrollBox:Update()
check(near(rows[1].cells[2].Icon, jade[1], jade[2], jade[3]) and near(rows[3].cells[2].Icon, jade[1], jade[2], jade[3]), "every row with an item is tinted")
set(false)
check(near(rows[1].cells[2].Icon, 1, 1, 1), "and goes back to white when switched off")
