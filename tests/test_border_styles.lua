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
check(count == 6, "all six styles were looked at")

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
