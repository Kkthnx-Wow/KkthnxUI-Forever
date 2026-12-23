-- Social colors (Skins/SocialColors.lua): Friends rows and /who rows take the
-- class palette and difficulty colors, a friend in another game keeps
-- Blizzard's label, and a redraw never stacks color codes.

local env = sandbox.env
env.FRIENDS_BUTTON_TYPE_WOW = 2
env.FRIENDS_BUTTON_TYPE_BNET = 3
env.BNET_CLIENT_WOW = "WoW"
env.FRIENDS_LEVEL_TEMPLATE = "Level %d %s"
env.FRIENDS_WOW_NAME_COLOR_CODE = "|cfffde05c"
env.GetAreaText = function()
	return "Elwynn Forest"
end
env.GetGuildInfo = function()
	return "Kkthnx"
end
env.UnitRace = function()
	return "Human"
end
env.GetQuestDifficultyColor = function(level)
	return level >= 60 and { r = 1, g = 0.1, b = 0.1 } or { r = 0.25, g = 0.75, b = 0.25 }
end
local friends = {
	{ connected = true, name = "Arthas Menethil", level = 60, className = "Warrior", area = "Elwynn Forest" },
	{ connected = false, name = "Offline Bob" },
}
local accounts = {
	{ accountName = "|Kq1|k", gameAccountInfo = { isOnline = true, clientProgram = "WoW", characterName = "Jaina", className = "Mage", areaName = "Duskwood" } },
	{ accountName = "|Kq2|k", gameAccountInfo = { isOnline = true, clientProgram = "WoW", characterName = "Retailguy", className = "Mage", areaName = "Dornogal" } },
}
env.C_FriendList = {
	GetFriendInfoByIndex = function(i)
		return friends[i]
	end,
	GetWhoInfo = function()
		return nil
	end,
}
env.C_BattleNet = {
	GetFriendAccountInfo = function(i)
		return accounts[i]
	end,
}
env.BNet_GetBNetAccountName = function(info)
	return info.accountName
end
env.CanCooperateWithGameAccount = function(info)
	return info.gameAccountInfo.characterName ~= "Retailguy"
end
env.LOCALIZED_CLASS_NAMES_MALE = { WARRIOR = "Warrior", MAGE = "Mage" }

local K, C = sandbox:loadCore()
sandbox:setupConfig({})
sandbox:load("Modules/Skins/SocialColors.lua")
local Social = sandbox:module("SocialColors")

local function text()
	local t = { value = "", r = 1, g = 1, b = 1 }
	function t:SetText(v)
		self.value = v
	end
	function t:GetText()
		return self.value
	end
	function t:SetTextColor(r, g, b)
		self.r, self.g, self.b = r, g, b
	end
	function t:GetTextColor()
		return self.r, self.g, self.b
	end
	function t:GetStringWidth()
		return 100
	end
	return t
end

local function friendButton(kind, id)
	return { buttonType = kind, id = id, name = text(), info = text() }
end

local warrior = K.ClassColorHex("WARRIOR")
local b = friendButton(2, 1)
Social.ColorFriendButton(nil, b)
check(b.name.value:find(warrior .. "Arthas Menethil|r", 1, true) ~= nil, "a WoW friend's name takes the class colour")
check(b.name.value:find("Level |cff", 1, true) ~= nil and b.name.value:find("Warrior", 1, true), "the level is difficulty coloured and the class name stays")
check(b.info.value:find("Elwynn Forest", 1, true) and b.info.value:sub(1, 4) == "|cff", "a friend in your zone shows it in green")
local first = b.name.value
Social.ColorFriendButton(nil, b)
check(b.name.value == first, "drawing the row again gives the same text")

b = friendButton(2, 2)
b.name.value = "Offline Bob"
Social.ColorFriendButton(nil, b)
check(b.name.value == "Offline Bob", "an offline friend is left as Blizzard drew it")

b = friendButton(3, 1)
Social.ColorFriendButton(nil, b)
check(b.name.value:find("|Kq1|k", 1, true) == 1 and b.name.value:find(K.ClassColorHex("MAGE") .. "Jaina", 1, true), "a Battle.net friend in this game gets a class coloured character")

b = friendButton(3, 2)
b.name.value = "blizzard"
Social.ColorFriendButton(nil, b)
check(b.name.value == "blizzard", "a friend in another WoW game keeps Blizzard's label")

local row = { Name = text(), Level = text(), Class = text(), Variable = text() }
row.Variable.value = "Kkthnx"
local r, g = K.ClassColorRGB("MAGE")
Social.ColorWhoButton(nil, row, { info = { filename = "MAGE", level = 60 } })
check(row.Name.r == r and row.Class.g == g, "a /who row's name and class take the class colour")
check(row.Level.r == 1 and row.Level.g == 0.1, "a /who level takes its difficulty colour")
check(row.Variable.r == K.Colors.jade[1], "your own guild in the /who column turns green")
row.Variable.value = "Other Guild"
Social.ColorWhoButton(nil, row, { info = { filename = "MAGE", level = 10 } })
check(row.Variable.r == 1 and row.Variable.g == 1, "a reused row goes back to the column's own colour")
