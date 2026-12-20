-- Gold a player turned down is not asked for again. The game asks before it
-- hands over gold from a stranger, and Cancel leaves the gold in the mail.
local env = sandbox.env

local asked, openingAll = {}, nil
local inbox = {}
env.GetInboxNumItems = function()
	return #inbox
end
env.GetInboxHeaderInfo = function(index)
	local mail = inbox[index]
	if mail then
		return nil, nil, mail.sender, "Hello", mail.money, 0, 1, 0
	end
end
env.HasInboxItem = function()
	return false
end
-- The gold stays in the mail, as it does while the game waits for an answer and
-- after a Cancel.
env.TakeInboxMoney = function(index)
	asked[#asked + 1] = index
end
env.C_Mail = {
	HasInboxMoney = function(index)
		return inbox[index] ~= nil and inbox[index].money > 0
	end,
	IsCommandPending = function()
		return false
	end,
	SetOpeningAll = function(on)
		openingAll = on
	end,
}
env.ATTACHMENTS_MAX_RECEIVE = 12
env.InboxFrame = env.CreateFrame("Frame", "InboxFrame")
env.OpenMailFrame = env.CreateFrame("Frame", "OpenMailFrame")
env.OpenMailReplyButton = env.CreateFrame("Button", "OpenMailReplyButton")

local K, C = sandbox:loadCore()
sandbox:setupConfig({})
C.Misc.EnhancedMail = true
sandbox:load("Modules/Misc/Mail.lua")
local Mail = sandbox:module("Mail")
Mail:OnEnable()

local function Run(frame, times)
	for _ = 1, times do
		local update = frame:GetScript("OnUpdate")
		if update then
			update(frame, 1)
		end
	end
end

-- Take All on one mail with gold from a stranger.
inbox = { { sender = "Stranger", money = 500 } }
env.InboxFrame.openMailID = 1
env.OpenMailFrame:Show()
local takeAll = Mail.TakeAllButton
takeAll:GetScript("OnClick")(takeAll)
Run(takeAll, 5)
check(#asked == 1, "Take All asks for the gold once (asked " .. #asked .. " times)")
takeAll:GetScript("OnClick")(takeAll)
Run(takeAll, 5)
check(#asked == 2, "pressing it again asks again")

-- A mail that closes ends its run, as the button gets no more updates then and the
-- next mail opened can have the same sender and subject.
takeAll:GetScript("OnClick")(takeAll)
check(takeAll:GetScript("OnUpdate") ~= nil, "Take All runs")
env.OpenMailFrame:GetScript("OnHide")(env.OpenMailFrame)
check(takeAll:GetScript("OnUpdate") == nil, "and stops when the mail closes")

-- Collect Gold over several mails stops when the player cancels.
asked = {}
inbox = { { sender = "A", money = 1 }, { sender = "B", money = 2 }, { sender = "C", money = 3 } }
local gold = Mail.GoldButton
gold:GetScript("OnClick")(gold)
check(openingAll == true, "Collect Gold starts a run")
sandbox:fire("MAIL_OPEN_ALL_CANCELED")
check(openingAll == false, "cancelling the gold question ends the run")

check(#sandbox.errors == 0, "no errors: " .. tostring(sandbox.errors[1]))

-- The game runs a row's hover code every frame. The attachments are read once
-- for a mail and again only after the inbox changed.
local reads, lines = 0, 0
env.GetInboxHeaderInfo = function()
	return nil, nil, "A", "Hello", 0, 0, 1, 2
end
env.GetInboxItem = function(_, slot)
	reads = reads + 1
	if slot <= 2 then
		return "Thing" .. slot, slot, 1, 3, 1
	end
end
env.C_Item = {
	GetItemQualityColor = function()
		return 1, 1, 1
	end,
}
env.GameTooltip = {
	AddLine = function() end,
	Show = function() end,
	AddDoubleLine = function()
		lines = lines + 1
	end,
}
env.InboxFrameItem_OnEnter = function() end
sandbox:load("Modules/Misc/Mail.lua")
sandbox:module("Mail"):OnEnable()
for _ = 1, 60 do
	env.InboxFrameItem_OnEnter({ index = 1 })
end
check(reads == 12 and lines == 120, "60 frames on one mail read it once and still list it, reads " .. reads .. " lines " .. lines)
sandbox:fire("MAIL_INBOX_UPDATE")
env.InboxFrameItem_OnEnter({ index = 1 })
check(reads == 24, "a changed inbox is read again")
check(#sandbox.errors == 0, "no errors: " .. tostring(sandbox.errors[1]))
