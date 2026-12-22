-- Every border style the options offer has its art, laid out as Core/Border.lua
-- reads it, and the ShestakUI style rests at its own muted colour.
local open = getfenv(0).io.open
sandbox:loadCore()
local C = sandbox:setupConfig()
local K = sandbox.env.KkthnxUI[1]

local function Read(path)
	local file = open((path:gsub("^.*AddOns\\KkthnxUI\\", ""):gsub("\\", "/")), "rb")
	local data = file and file:read("*a")
	if file then
		file:close()
	end
	return data
end

local list = Read("Config/GUI/Schema.lua"):match("local BORDER_STYLES = (%b{})")
local count = 0
for value in list:gmatch('value = "([%w_]+)"') do
	count = count + 1
	C.General.BorderStyle = value
	for _, name in ipairs({ "Border", "Highlight", "ButtonHighlight", "ButtonPushed" }) do
		local path = K.GetBorderMedia(name)
		check(path:find("\\" .. value .. "\\", 1, true) ~= nil, value .. " is a style Core/Border.lua knows")
		local data = Read(path)
		check(data ~= nil, value .. " has its " .. name)
		if data and not name:find("^Button") then
			local width, height = data:byte(13) + data:byte(14) * 256, data:byte(15) + data:byte(16) * 256
			check(width == 256 and height == 32, value .. " " .. name .. " is a strip of eight 32 px cells")
		end
	end
end
check(count == 10, "all ten styles were looked at")

-- The minimap button collector's corner piece: its art, its colour, and the place
-- of the border's own corner cell, so it lies on the line in every corner.
local env = sandbox.env
env.Minimap = sandbox.newFrame(sandbox, "Frame")
env.Minimap.GetChildren = function() end
K:NewModule("Minimap")
sandbox:load("Modules/Minimap/Buttons.lua")
local Map = sandbox:module("Minimap")
Map.RegisterEvent = function() end
local made
local CreateFrame = env.CreateFrame
env.CreateFrame = function(kind, name, ...)
	local frame = CreateFrame(kind, name, ...)
	if name == "KKUI_MinimapButtonTab" then
		local CreateTexture = frame.CreateTexture
		frame.CreateTexture = function(...)
			made = CreateTexture(...)
			made.SetVertexColor = function(_, r, g, b)
				made.color = { r, g, b }
			end
			made.SetTexture = function(_, path)
				made.path = path
			end
			return made
		end
	end
	return frame
end
sandbox:load("Modules/Minimap/Buttons.lua")
local colors = {}
for value in list:gmatch('value = "([%w_]+)"') do
	C.General.BorderStyle = value
	local data = Read(K.GetBorderMedia("Corner"))
	check(data and data:byte(13) == 128 and data:byte(15) == 128, value .. " has its corner piece")
	local r, g, b = K.GetCornerColor()
	check(not colors[r .. g .. b], value .. " has a corner colour of its own")
	colors[r .. g .. b] = true
	for corner, way in pairs({ TOPLEFT = { -1, 1 }, TOPRIGHT = { 1, 1 }, BOTTOMLEFT = { -1, -1 }, BOTTOMRIGHT = { 1, -1 } }) do
		C.Minimap.ButtonCorner = corner
		Map:CollectButtons()
		local size, offset = K.GetBorderMetrics()
		local point, anchor, _, x, y = made:GetPoint(1)
		check(point == corner and anchor == env.Minimap, value .. " " .. corner .. " sits on the map's corner")
		local out = K.Scale(size) + K.Scale(offset)
		check(x == way[1] * out and y == way[2] * out and made:GetWidth() == 2 * K.Scale(size), value .. " " .. corner .. " lies on the border's cell")
		check(made.path == K.GetBorderMedia("Corner") and made.color[1] == r * 0.8, value .. " " .. corner .. " shows the style's own piece and colour")
	end
end

local general = C.General
general.ForeverGold = false
general.BorderColor = { 1, 1, 1, 1 }
general.BorderStyle = "ShestakUI"
check(K.GetBorderColor()[1] == 0.37, "with Border Color left at white the line is muted")
general.BorderColor = { 0.2, 0.6, 1, 1 }
check(K.GetBorderColor() == general.BorderColor, "a colour of your own replaces it")
general.ForeverGold = true
check(K.GetBorderColor()[1] == 0.51, "and so does Forever Gold")
general.ForeverGold = false
general.BorderColor = { 1, 1, 1, 1 }
general.BorderStyle = "KkthnxUI"
check(K.GetBorderColor() == general.BorderColor, "the other styles stay white")
