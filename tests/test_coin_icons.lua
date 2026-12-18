-- Coin icons across the UI: K.CoinString (Core/Media.lua) formats money with
-- our coin art, our modules use it instead of Blizzard's formatters, and the
-- money frame skin (Modules/Skins/MoneyFrames.lua) swaps the coin textures on
-- Blizzard's money buttons.
local env = sandbox.env

-- Blizzard's formatter, as a marker: what comes back from it is easy to spot.
local blizzardCalls = {}
env.C_CurrencyInfo = {
	GetCoinTextureString = function(copper)
		blizzardCalls[#blizzardCalls + 1] = copper
		return "blizzard:" .. tostring(copper)
	end,
}
env.BreakUpLargeNumbers = function(n)
	local s = tostring(n)
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (out:gsub("^,", ""))
end
env.issecretvalue = function(v)
	return type(v) == "table" and v.secret == true
end

local K, C = sandbox:loadCore()
sandbox:setupConfig({})

local MEDIA = "Interface\\AddOns\\KkthnxUI\\Media\\Textures\\"
local GOLD = "|T" .. MEDIA .. "Coin_Gold.tga:0|t"
local SILVER = "|T" .. MEDIA .. "Coin_Silver.tga:0|t"
local COPPER = "|T" .. MEDIA .. "Coin_Copper.tga:0|t"

-- ---------------------------------------------------------------------------
-- K.CoinString
-- ---------------------------------------------------------------------------
check(type(K.CoinString) == "function", "K.CoinString exists")
C.Chat.CoinIcons = true
check(K.CoinString(123456) == "12" .. GOLD .. " 34" .. SILVER .. " 56" .. COPPER, "every coin: " .. tostring(K.CoinString(123456)))
check(K.CoinString(3400) == "34" .. SILVER, "only the non-zero coins")
check(K.CoinString(10005) == "1" .. GOLD .. " 5" .. COPPER, "a zero silver is skipped")
check(K.CoinString(0) == "0" .. COPPER, "nothing at all is 0 copper")
check(K.CoinString(12345670000) == "1,234,567" .. GOLD, "gold gets thousands separators: " .. tostring(K.CoinString(12345670000)))
check(K.CoinString(-250) == "-2" .. SILVER .. " 50" .. COPPER, "a loss keeps its sign")
check(#blizzardCalls == 0, "Blizzard's formatter is not used while the icons are on")

local secret = { secret = true }
check(K.CoinString(secret) == "blizzard:" .. tostring(secret), "a secret amount goes straight to Blizzard")

C.Chat.CoinIcons = false
check(K.CoinString(123456) == "blizzard:123456", "icons off returns Blizzard's own string")
C.Chat.CoinIcons = true

-- ---------------------------------------------------------------------------
-- No module formats money itself any more
-- ---------------------------------------------------------------------------
-- The sandbox has no io, so the real one comes from the thread's globals.
local io = getfenv(0).io
local function read(path)
	local fh = io.open(path, "rb")
	if not fh then
		return nil
	end
	local text = fh:read("*a")
	fh:close()
	return text
end

for _, path in ipairs(sandbox.loadList) do
	if path:find("^Modules/") then
		local src = read(path) or ""
		check(not src:find("GetCoinTextureString", 1, true), path .. " uses K.CoinString, not GetCoinTextureString")
		check(not src:find("GetMoneyString", 1, true), path .. " uses K.CoinString, not GetMoneyString")
	end
end

-- ---------------------------------------------------------------------------
-- Blizzard's money frames
-- ---------------------------------------------------------------------------
local function NewTexture()
	local t = { atlas = "coin-gold" }
	function t:SetTexture(path)
		self.path, self.atlas = path, nil
	end
	function t:SetTexCoord(...)
		self.coords = { ... }
	end
	function t:GetSize()
		return self.w or 13, self.h or 13
	end
	function t:GetAtlas()
		return self.atlas
	end
	return t
end
local function NewButton()
	local b = { normal = NewTexture(), points = 0 }
	function b:GetNormalTexture()
		return self.normal
	end
	function b:SetPoint()
		self.points = self.points + 1
	end
	return b
end
local function NewMoneyFrame()
	return { GoldButton = NewButton(), SilverButton = NewButton(), CopperButton = NewButton() }
end

local updates = 0
env.MoneyFrame_Update = function()
	updates = updates + 1
end
local original = env.MoneyFrame_Update
env.GetMoneyFrame = function(frameOrName)
	if type(frameOrName) == "string" then
		return env[frameOrName]
	end
	return frameOrName
end

-- A window with a gold box on a child frame, there before we are.
local function NewWindow(atlas, children)
	local region = NewTexture()
	region.atlas = atlas
	local w = { region = region }
	function w:IsForbidden() return self.forbidden end
	function w:GetRegions() return region end
	function w:GetChildren() return unpack(children or {}) end
	return w
end
local goldBox, other = NewWindow("coin-gold"), NewWindow("some-border")
env.TradeFrame = NewWindow("coin-copper", { goldBox, other })
env.CoinPickupCopperIcon = NewTexture()
env.CoinPickupCopperIcon.atlas = "coin-silver"
env.MoneyDenominationDisplayMixin = { UpdateDisplayType = function(self)
	self.Icon.atlas, self.Icon.w, self.Icon.h = "coin-silver", 12, 14
end }
env.C_AddOns = env.C_AddOns or {}
env.C_AddOns.IsAddOnLoaded = function()
	return false, false
end
-- A tooltip that keeps its lines the way the game does.
local tip = { lines = {} }
function tip:IsForbidden() return false end
function tip:GetName() return "FakeTip" end
function tip:NumLines() return #self.lines end
env.GameTooltip_AddColoredLine = function(tooltip, text)
	local line = { text = text }
	function line:GetText() return self.text end
	function line:SetText(t) self.text = t end
	tooltip.lines[#tooltip.lines + 1] = line
	env["FakeTipTextLeft" .. #tooltip.lines] = line
end

sandbox:load("Modules/Skins/MoneyFrames.lua")
local Money = sandbox:module("MoneyFrames")
check(Money ~= nil, "the money frame skin is a module")
Money:OnEnable()
check(env.MoneyFrame_Update ~= original, "MoneyFrame_Update is hooked, not replaced by hand")

local frame = NewMoneyFrame()
env.MoneyFrame_Update(frame, 12345)
check(updates == 1, "Blizzard's update still runs")
check(frame.GoldButton.normal.path == MEDIA .. "Coin_Gold.tga", "gold button shows our gold coin")
check(frame.SilverButton.normal.path == MEDIA .. "Coin_Silver.tga", "silver button shows our silver coin")
check(frame.CopperButton.normal.path == MEDIA .. "Coin_Copper.tga", "copper button shows our copper coin")
check(frame.GoldButton.normal.coords and frame.GoldButton.normal.coords[2] == 1, "the atlas crop is cleared")
check(frame.GoldButton.points == 0, "no layout is touched")

-- By name, as tooltips and merchant frames call it.
env.MerchantMoneyFrame = NewMoneyFrame()
env.MoneyFrame_Update("MerchantMoneyFrame", 500)
check(env.MerchantMoneyFrame.SilverButton.normal.path == MEDIA .. "Coin_Silver.tga", "a frame passed by name is restyled")

-- Colourblind mode has no coin textures: Blizzard cleared them for text and
-- marked the frame.
local plain = NewMoneyFrame()
plain.colorblind = true
env.MoneyFrame_Update(plain, 500)
check(plain.GoldButton.normal.atlas == "coin-gold" and plain.GoldButton.normal.path == nil, "colourblind mode is left alone")

-- Option off: the hook leaves Blizzard's coins.
C.Chat.CoinIcons = false
local off = NewMoneyFrame()
env.MoneyFrame_Update(off, 500)
check(off.GoldButton.normal.path == nil, "icons off leaves Blizzard's coins")
C.Chat.CoinIcons = true

-- A frame without coin buttons, such as a half-built one, is skipped quietly.
env.MoneyFrame_Update({}, 1)
check(#sandbox.errors == 0, "no errors from the money frame hook")

-- ---------------------------------------------------------------------------
-- The places this client draws money without a money frame
-- ---------------------------------------------------------------------------
local function Atlas(coin)
	return "|A:coin-" .. coin .. ":14:14:2:0|a"
end
check(K.CoinMarkup("12" .. Atlas("gold") .. " 3" .. Atlas("copper")) == "12" .. GOLD .. " 3" .. COPPER, "atlas coins in text become ours")
check(K.CoinMarkup("|A:some-icon:14:14|a") == "|A:some-icon:14:14|a", "another atlas is left alone")

env.GameTooltip_AddColoredLine(tip, "Iron Bar")
env.GameTooltip_AddColoredLine(tip, "Sell Price: 2" .. Atlas("silver") .. " 50" .. Atlas("copper"))
check(tip.lines[1].text == "Iron Bar", "a tooltip line without money is untouched")
check(tip.lines[2].text == "Sell Price: 2" .. SILVER .. " 50" .. COPPER, "the sell price shows our coins: " .. tip.lines[2].text)
env.GameTooltip_AddColoredLine(tip, { secret = true })
check(#sandbox.errors == 0, "a hidden line is not read")

check(goldBox.region.path == MEDIA .. "Coin_Gold.tga" and env.TradeFrame.region.path == MEDIA .. "Coin_Copper.tga", "gold boxes in a window are found")
check(other.region.path == nil, "other textures in it are not")
check(env.CoinPickupCopperIcon.path == MEDIA .. "Coin_Copper.tga", "splitting copper shows copper")

local display = { Icon = NewTexture() }
env.MoneyDenominationDisplayMixin.UpdateDisplayType(display)
check(display.Icon.path == MEDIA .. "Coin_Silver.tga", "an auction house price made later shows our coin")
local l, r = display.Icon.coords[1], display.Icon.coords[2]
check(math.abs((r - l) - 12 / 14) < 1e-6 and math.abs(l + r - 1) < 1e-6, "and is not squeezed into its narrow texture")

env.AuctionHouseFrame = NewWindow("coin-gold")
sandbox:fire("ADDON_LOADED", "Blizzard_AuctionHouseUI")
check(env.AuctionHouseFrame.region.path == MEDIA .. "Coin_Gold.tga", "a window that loads later is searched then")

C.Chat.CoinIcons = false
env.GameTooltip_AddColoredLine(tip, "1" .. Atlas("gold"))
check(tip.lines[#tip.lines].text == "1" .. Atlas("gold"), "icons off leaves tooltip money alone")
C.Chat.CoinIcons = true
check(#sandbox.errors == 0, "no errors from any of it")
