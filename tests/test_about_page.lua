-- The About page: the support links with their own icons, and the santa hat on
-- the logo, which is there in December only.
local WoWAPI = getfenv(0).require("wowapi")
local game = getfenv(0).require("sandbox").new(sandbox.loadList)
WoWAPI.install(game, { class = "WARRIOR" })
for _, path in ipairs(game.loadList) do
	game:load(path)
end
game.env.KkthnxUIDB = nil
game:fire("ADDON_LOADED", "KkthnxUI", false)
local GUI = game.ns[1].GUI

local textures, urls, texts
local function Watch(object, key, into)
	local old = object[key]
	object[key] = function(self, value, ...)
		into[#into + 1] = value
		return old(self, value, ...)
	end
end
local real = game.env.CreateFrame
game.env.CreateFrame = function(kind, ...)
	local frame = real(kind, ...)
	local texture, font = frame.CreateTexture, frame.CreateFontString
	frame.CreateTexture = function(...)
		local made = texture(...)
		Watch(made, "SetTexture", textures)
		return made
	end
	frame.CreateFontString = function(...)
		local made = font(...)
		Watch(made, "SetText", texts)
		return made
	end
	if kind == "EditBox" then
		Watch(frame, "SetText", urls)
	end
	return frame
end
-- The file took its own CreateFrame when it loaded.
game:load("Config/GUI/About.lua")

local function Build(december)
	textures, urls, texts = {}, {}, {}
	GUI.IsHolidaySeason = function()
		return december
	end
	local parent = game.env.CreateFrame("Frame")
	parent:SetSize(800, 600)
	GUI.CustomPanels.About(parent)
	return parent:GetHeight()
end
local function Count(list, part)
	local found = 0
	for _, value in ipairs(list) do
		if type(value) == "string" and value:find(part, 1, true) then
			found = found + 1
		end
	end
	return found
end

local december = Build(true)
check(Count(textures, "SantaHat") == 1, "the logo wears the hat in December")
check(Count(textures, "DonateIcons") == 3, "each way to give has its own icon")
for _, url in ipairs({ "https://www.paypal.com/paypalme/kkthnxtv", "https://buymeacoffee.com/kkthnx", "https://ko-fi.com/kkthnx", "https://discord.gg/", "https://github.com/Kkthnx-Wow/KkthnxUI-Forever", "https://www.curseforge.com/projects/" }) do
	check(Count(urls, url) == 1, "one box holds " .. url)
end
check(Count(texts, "Support KkthnxUI") == 1, "the support card has its title")
local january = Build(false)
check(Count(textures, "SantaHat") == 0, "the hat is gone in January")
check(december - january == 8, "and so is the room made for it")
