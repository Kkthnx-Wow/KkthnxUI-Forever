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
