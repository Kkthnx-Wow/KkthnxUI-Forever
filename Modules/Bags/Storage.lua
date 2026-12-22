--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Bags/Storage.lua
	Purpose:
		Remember what each character carries, wears, keeps in the bank and has in
		the mailbox, so the item tooltip can count it on your other characters and
		the storage window (Viewer.lua) can show it anywhere.

		Saved account wide in KkthnxUIDB.itemStorage.chars, keyed by the character
		key. Each place is one string of "item=count" pairs with equal stacks
		added up, which keeps a character at a few kilobytes. Gear keeps its full
		item string for its suffix and enchant, everything else only its item ID.

		The bags are read a moment after they settle and never in a fight. The bank
		and the mailbox can only be read while they are open.
-----------------------------------------------------------------------------]]

local K, _, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("Bags", true)
if not Module then
	return
end

local _G = _G
local pairs = pairs
local ipairs = ipairs
local type = type
local tonumber = tonumber
local time = time
local match = string.match
local gmatch = string.gmatch
local gsub = string.gsub
local tconcat = table.concat
local tsort = table.sort
local select = select

local C_Container = C_Container
local C_Item = C_Item
local C_Bank = C_Bank
local Enum = Enum
local InCombatLockdown = InCombatLockdown
local GetInventoryItemLink = GetInventoryItemLink
local GetInventoryItemID = GetInventoryItemID
local IsSecret = K.IsSecret

local Storage = {}
Module.Storage = Storage

-- The places a character keeps items, in the order they are listed.
Storage.PLACES = { "bags", "bank", "worn", "mail" }

-- How long each place is left to settle before it is read.
local BAG_DELAY = 2
local BANK_DELAY = 0.5
local MAIL_DELAY = 0.3

local FIRST_WORN, LAST_WORN = 1, 19
local WEAPON, ARMOR = 2, 4

-- Every character has one, so counting it would put a list on its tooltip that
-- says nothing.
local HEARTHSTONE = 6948

-- ---------------------------------------------------------------------------
-- The store
-- ---------------------------------------------------------------------------

local function Chars()
	local root = _G.KkthnxUIDB
	if not root then
		return nil
	end
	if type(root.itemStorage) ~= "table" then
		root.itemStorage = {}
	end
	local store = root.itemStorage
	if type(store.chars) ~= "table" then
		store.chars = {}
	end
	return store.chars
end

-- This character's entry, with what may have changed since it was made.
local function Own()
	local chars = Chars()
	if not chars then
		return nil
	end
	local key = K.GetCharKey()
	local entry = chars[key]
	if type(entry) ~= "table" then
		entry = {}
		chars[key] = entry
	end
	entry.name = K.PlayerFullName()
	entry.realm = GetRealmName()
	entry.class = select(2, UnitClass("player"))
	entry.level = UnitLevel("player")
	entry.seen = time()
	return entry
end

-- ---------------------------------------------------------------------------
-- Packing
-- ---------------------------------------------------------------------------

-- What tells one item from another: the item string for gear, the ID for the rest.
local function ItemKey(link, itemID)
	local classID = select(6, C_Item.GetItemInfoInstant(itemID))
	if classID == WEAPON or classID == ARMOR then
		local payload = type(link) == "string" and match(link, "item:([%-%d:]+)")
		if payload then
			return (gsub(payload, ":+$", ""))
		end
	end
	return tostring(itemID)
end

local function NewPack()
	return { order = {}, counts = {} }
end

local function Add(pack, link, itemID, count)
	local key = ItemKey(link, itemID)
	if not pack.counts[key] then
		pack.order[#pack.order + 1] = key
		pack.counts[key] = 0
	end
	pack.counts[key] = pack.counts[key] + count
end

local function Pack(pack)
	local out = {}
	for i, key in ipairs(pack.order) do
		local count = pack.counts[key]
		out[i] = count > 1 and (key .. "=" .. count) or key
	end
	return tconcat(out, " ")
end

-- Walks a saved place as item string, item ID, count.
local function Each(text)
	local nextPair = gmatch(type(text) == "string" and text or "", "([%-%d:]+)=?(%d*)")
	return function()
		local payload, count = nextPair()
		if payload then
			return payload, tonumber(match(payload, "^%d+")) or 0, tonumber(count) or 1
		end
	end
end
Storage.Each = Each

-- ---------------------------------------------------------------------------
-- Reading the game
-- ---------------------------------------------------------------------------

-- Everything in a list of containers, with their size and free slots. Nil when
-- they cannot be read now, so a bad read never replaces a good one.
local function ReadContainers(bags)
	local pack, size, used = NewPack(), 0, 0
	for _, bag in ipairs(bags) do
		local slots = C_Container.GetContainerNumSlots(bag) or 0
		size = size + slots
		for slot = 1, slots do
			local info = C_Container.GetContainerItemInfo(bag, slot)
			if info then
				local itemID, link, count = info.itemID, info.hyperlink, info.stackCount
				if IsSecret(itemID) or IsSecret(link) or IsSecret(count) then
					return nil
				end
				used = used + 1
				if itemID then
					Add(pack, link, itemID, count or 1)
				end
			end
		end
	end
	if size == 0 then
		return nil
	end
	return Pack(pack), size, size - used
end

local function CaptureBags()
	local text, size, free = ReadContainers(Module.BagIDs)
	local entry = text and Own()
	if not entry then
		return
	end
	entry.bags, entry.bagSize, entry.bagFree = text, size, free
	-- The keys have a bag of their own and are not part of the room left.
	if Module.HasKeyring() then
		entry.keys = ReadContainers({ Module.KeyringBag }) or entry.keys
	end

	local worn = NewPack()
	for slot = FIRST_WORN, LAST_WORN do
		local link, itemID = GetInventoryItemLink("player", slot), GetInventoryItemID("player", slot)
		if IsSecret(link) or IsSecret(itemID) then
			return
		end
		if itemID then
			Add(worn, link, itemID, 1)
		end
	end
	entry.worn = Pack(worn)
end

local function CanReadBank()
	local character = Enum.BankType and Enum.BankType.Character
	return Module.GetBankBags and C_Bank and C_Bank.CanViewBank and character and C_Bank.CanViewBank(character) and true or false
end

-- Which of the two are open, from their own events.
local isOpen = { bank = false, mail = false }

local function CaptureBank()
	if not CanReadBank() then
		return
	end
	local text, size, free = ReadContainers(Module:GetBankBags())
	local entry = text and Own()
	-- An empty bank read as it closes is as likely one the client already let go of.
	if entry and text == "" and not isOpen.bank and (entry.bank or "") ~= "" then
		return
	end
	if entry then
		entry.bank, entry.bankSize, entry.bankFree, entry.bankSeen = text, size, free, time()
	end
end

-- Attachments in the inbox. Ones that cost money on delivery are not yours yet.
local function CaptureMail()
	local pack, mails = NewPack(), GetInboxNumItems() or 0
	-- The same for an empty inbox.
	if mails == 0 and not isOpen.mail then
		return
	end
	for mail = 1, mails do
		local cod = select(6, GetInboxHeaderInfo(mail))
		if IsSecret(cod) then
			return
		end
		if (cod or 0) == 0 then
			for slot = 1, _G.ATTACHMENTS_MAX_RECEIVE or 16 do
				local _, itemID, _, count, _, _, isCurrency = GetInboxItem(mail, slot)
				if IsSecret(itemID) or IsSecret(count) then
					return
				end
				if not itemID and HasInboxItem(mail, slot) then
					-- Not loaded yet. The inbox updates again once it is.
					return
				end
				if itemID and not isCurrency then
					local link = _G.GetInboxItemLink and _G.GetInboxItemLink(mail, slot)
					Add(pack, not IsSecret(link) and link or nil, itemID, count or 1)
				end
			end
		end
	end
	local entry = Own()
	if entry then
		entry.mail, entry.mailSeen = Pack(pack), time()
	end
end

-- Read now what is waiting to be read.
local waiting = {}
local READERS = { bags = CaptureBags, bank = CaptureBank, mail = CaptureMail }

-- Never in a fight. What is waiting then is read after it, the bank and the
-- mailbox only if they are still open.
local function AfterFight()
	for _, place in ipairs({ "bags", "bank", "mail" }) do
		if place == "bags" or isOpen[place] then
			Module:ReadStored(place)
		else
			waiting[place] = nil
		end
	end
end

local function Flush(place)
	if waiting[place] and InCombatLockdown() then
		K.DeferCombat("Bags.Storage", AfterFight)
	elseif waiting[place] then
		waiting[place] = nil
		READERS[place]()
		return true
	end
end

-- A read on its own time, with the storage window drawn again when it is open.
function Module:ReadStored(place)
	if Flush(place) and self.RefreshViewer then
		self:RefreshViewer()
	end
end

local function RunBags()
	Module:ReadStored("bags")
end
local function RunBank()
	Module:ReadStored("bank")
end
local function RunMail()
	Module:ReadStored("mail")
end

local function Queue(place, delay, run)
	waiting[place] = true
	K.Coalesce("Bags.Store." .. place, delay, run)
end

-- ---------------------------------------------------------------------------
-- What the tooltip and the window ask
-- ---------------------------------------------------------------------------

-- The counts per place of every other character on this realm, unpacked once.
-- Nothing changes them while this character is played.
local others

local function Tally(counts, text)
	for _, itemID, count in Each(text) do
		counts[itemID] = (counts[itemID] or 0) + count
	end
	return counts
end

local function Others()
	if others then
		return others
	end
	others = {}
	local own, realm = K.GetCharKey(), GetRealmName()
	for key, entry in pairs(Chars() or {}) do
		if key ~= own and type(entry) == "table" and entry.realm == realm then
			others[#others + 1] = {
				name = entry.name or key,
				class = entry.class,
				bags = Tally(Tally({}, entry.bags), entry.keys),
				bank = Tally({}, entry.bank),
				worn = Tally({}, entry.worn),
				mail = Tally({}, entry.mail),
			}
		end
	end
	return others
end

-- The other characters holding an item, most first, as { name, class, total,
-- bags, bank, worn, mail }, and how many they hold together.
local lastID, lastList, lastTotal
function Module:OtherCounts(itemID)
	if itemID == lastID and lastList then
		return lastList, lastTotal
	end
	local list, sum = {}, 0
	if itemID ~= HEARTHSTONE then
		for _, char in ipairs(Others()) do
			local row = { name = char.name, class = char.class, total = 0 }
			for _, place in ipairs(Storage.PLACES) do
				local count = char[place][itemID] or 0
				row[place] = count
				row.total = row.total + count
			end
			if row.total > 0 then
				list[#list + 1] = row
				sum = sum + row.total
			end
		end
		tsort(list, function(a, b)
			if a.total ~= b.total then
				return a.total > b.total
			end
			return a.name < b.name
		end)
	end
	lastID, lastList, lastTotal = itemID, list, sum
	return list, sum
end

-- Every saved character, this one first, then by name.
function Module:StoredCharacters()
	local own, list = K.GetCharKey(), {}
	for key, entry in pairs(Chars() or {}) do
		if type(entry) == "table" then
			list[#list + 1] = { key = key, name = entry.name or key, class = entry.class, level = entry.level, realm = entry.realm, own = key == own }
		end
	end
	tsort(list, function(a, b)
		if a.own ~= b.own then
			return a.own
		end
		if a.name ~= b.name then
			return a.name < b.name
		end
		return a.key < b.key
	end)
	return list
end

-- One character's saved entry. This character's bags are read first when they
-- changed and no fight is on.
function Module:StoredEntry(key)
	if key == K.GetCharKey() then
		Flush("bags")
	end
	local chars = Chars()
	local entry = chars and chars[key]
	return type(entry) == "table" and entry or nil
end

-- Drop what is saved for a character that is gone. Not for the one you play.
function Module:ForgetStored(key)
	local chars = Chars()
	if not chars or key == K.GetCharKey() then
		return
	end
	chars[key] = nil
	others, lastID, lastList = nil, nil, nil
end

-- The name of a place, for the tooltip and the window's tabs.
Storage.NAMES = { bags = L["Bags"], bank = L["Bank"], worn = L["Equipped"], mail = L["Mail"] }

-- ---------------------------------------------------------------------------
-- Setup
-- ---------------------------------------------------------------------------

function Module:SetupStorage()
	local function BagsChanged()
		Queue("bags", BAG_DELAY, RunBags)
		-- Bank slots report through the same event while the bank is open.
		if isOpen.bank then
			Queue("bank", BANK_DELAY, RunBank)
		end
	end
	self:RegisterEvent("BAG_UPDATE_DELAYED", BagsChanged)
	self:RegisterEvent("PLAYERBANKSLOTS_CHANGED", BagsChanged)
	self:RegisterEvent("PLAYER_EQUIPMENT_CHANGED", BagsChanged)
	self:RegisterEvent("PLAYER_ENTERING_WORLD", BagsChanged)

	self:RegisterEvent("BANKFRAME_OPENED", function()
		isOpen.bank = true
		Queue("bank", BANK_DELAY, RunBank)
	end)
	-- A deposit made right before walking away is read here, while it still can be.
	self:RegisterEvent("BANKFRAME_CLOSED", function()
		isOpen.bank = false
		self:ReadStored("bank")
		-- With it the bags, or what went between the two would be missing or
		-- counted twice after a quick logout.
		self:ReadStored("bags")
	end)
	self:RegisterEvent("MAIL_SHOW", function()
		isOpen.mail = true
	end)
	self:RegisterEvent("MAIL_CLOSED", function()
		isOpen.mail = false
		self:ReadStored("mail")
		self:ReadStored("bags")
	end)
	self:RegisterEvent("MAIL_INBOX_UPDATE", function()
		Queue("mail", MAIL_DELAY, RunMail)
	end)
end
