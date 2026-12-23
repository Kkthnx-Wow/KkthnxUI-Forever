--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Core/Config.lua
	Purpose:
		SavedVariables backed config with named profiles. The active profile is
		deep merged onto the defaults into the live C table. On logout the values
		that still match defaults are stripped so the saved file stays small.

	Layout of KkthnxUIDB:
		{
			profileKeys = { ["Player GUID"] = "ProfileName" },
			profiles    = { ["ProfileName"] = { ...user overrides... } },
		}
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local pairs = pairs
local type = type
local UnitGUID = UnitGUID
local next = next
local ipairs = ipairs
local gmatch = string.gmatch
local sort = table.sort
local tonumber = tonumber
local abs = math.abs
local wipe = wipe

-- Table helpers

local function DeepCopy(src)
	if type(src) ~= "table" then
		return src
	end
	local copy = {}
	for k, v in pairs(src) do
		copy[k] = DeepCopy(v)
	end
	return copy
end
K.DeepCopy = DeepCopy

-- Removes values that match the defaults. A color is kept whole or dropped
-- whole, since a single saved channel would blend with a later default. A color
-- already saved in part is filled from the default.
local function SameArray(db, defaults)
	for i = 1, #defaults do
		if db[i] == nil then
			db[i] = defaults[i]
		end
	end
	-- The picker saves an alpha, so a three part default can meet a four part
	-- color.
	for key, value in pairs(db) do
		if defaults[key] ~= value then
			return false
		end
	end
	return true
end

local function StripDefaults(db, defaults)
	for k, v in pairs(defaults) do
		if type(v) == "table" and type(v[1]) == "number" and type(db[k]) == "table" then
			if SameArray(db[k], v) then
				db[k] = nil
			end
		elseif type(v) == "table" and type(db[k]) == "table" then
			StripDefaults(db[k], v)
			if not next(db[k]) then
				db[k] = nil
			end
		elseif db[k] == v then
			db[k] = nil
		end
	end
end

-- Lists per class

-- The nameplate Hidden and Shared Debuffs lists were saved as one string per
-- profile and are now kept per class. An old string goes to the class whose own
-- default IDs it holds the most of, else to the class loading now.
local CLASS_LISTS = { "HiddenDebuffs", "SharedDebuffs" }

local function IDSet(text)
	local set = {}
	for id in gmatch(text, "%d+") do
		set[tonumber(id)] = true
	end
	return set
end

local function ListOwner(text, perClass)
	local held = IDSet(text)
	local classes, inClasses = {}, {}
	for class, list in pairs(perClass) do
		classes[#classes + 1] = class
		for id in pairs(IDSet(list)) do
			inClasses[id] = (inClasses[id] or 0) + 1
		end
	end
	-- Sorted so a tie always goes the same way.
	sort(classes)
	local best, bestCount = nil, 0
	for _, class in ipairs(classes) do
		local count = 0
		for id in pairs(IDSet(perClass[class])) do
			-- An ID every class starts with says nothing about who saved it.
			if held[id] and inClasses[id] < #classes then
				count = count + 1
			end
		end
		if count > bestCount then
			best, bestCount = class, count
		end
	end
	return best
end

local function MigrateClassLists(settings)
	local plates = type(settings) == "table" and settings.Nameplate
	if type(plates) ~= "table" then
		return
	end
	local defaults = K.ConfigDefaults.Nameplate
	for _, key in ipairs(CLASS_LISTS) do
		local old = plates[key]
		if type(old) == "string" then
			local owner = ListOwner(old, defaults[key]) or K.Class
			plates[key] = owner and { [owner] = old } or nil
		end
	end
end

-- Profile resolution

-- On Forever the realm name is still blank when the addon loads and the name is
-- the first name only, so characters shared the old "Name - Realm" key. It is
-- kept for moving those records over, and as a fallback when no GUID is known.
local function LegacyCharKey()
	return (K.Name or "") .. " - " .. (K.Realm or "")
end
K.LegacyCharKey = LegacyCharKey

-- Settled at the first call, so every read and write in a session uses the same
-- key.
local sessionKey
local function GetCharKey()
	if not sessionKey then
		local guid = UnitGUID("player")
		sessionKey = (guid and guid ~= "") and guid or LegacyCharKey()
	end
	return sessionKey
end
K.GetCharKey = GetCharKey

-- The old entry is removed, so a later character with the same first name does
-- not inherit it.
function K.MigrateCharEntry(tbl)
	if type(tbl) ~= "table" then
		return
	end
	local key, legacy = GetCharKey(), LegacyCharKey()
	if key == legacy or tbl[key] ~= nil or tbl[legacy] == nil then
		return
	end
	tbl[key] = tbl[legacy]
	tbl[legacy] = nil
end

-- Drops an entry under the old "FirstName - Realm" key and returns the
-- character key. For data that may belong to another character with the same
-- first name, so it is not moved over.
function K.DropLegacyCharEntry(tbl)
	local key = GetCharKey()
	local name = UnitName("player")
	local old = name and (name .. " - " .. (GetRealmName() or ""))
	if old and old ~= key then
		tbl[old] = nil
	end
	return key
end

local activeProfileName

function K:GetActiveProfileName()
	return activeProfileName
end

-- Differs from the active profile between picking one and reloading.
function K:GetPendingProfileName()
	return KkthnxUIDB.profileKeys[GetCharKey()] or activeProfileName
end

function K:ListProfiles()
	local list = {}
	for name in pairs(KkthnxUIDB.profiles) do
		list[#list + 1] = name
	end
	return list
end

-- Stores the pick for this character, making the profile if it is missing. C
-- stays as it is until the reload, which the caller offers.
function K:SetProfile(name, isQuiet)
	if not KkthnxUIDB.profiles[name] then
		KkthnxUIDB.profiles[name] = {}
	end
	KkthnxUIDB.profileKeys[GetCharKey()] = name
	self:KeepSpecProfile(name)
	if not isQuiet then
		K.Print(L["Profile set to '%s'. Reload the UI to apply."], name)
	end
end

function K:ResetProfile()
	if activeProfileName and KkthnxUIDB.profiles[activeProfileName] then
		wipe(KkthnxUIDB.profiles[activeProfileName])
	end
	-- Mover positions are stored beside the profile, so they go with it.
	local movers = KkthnxUIDB.movers and KkthnxUIDB.movers[activeProfileName]
	if movers then
		wipe(movers)
	end
	K.Print(L["Active profile reset. Reload the UI to apply."])
end

-- Returns false when the name is empty or taken.
function K:CreateProfile(name)
	if not name or name == "" or KkthnxUIDB.profiles[name] then
		return false
	end
	KkthnxUIDB.profiles[name] = {}
	return true
end

-- The active profile cannot be deleted.
function K:DeleteProfile(name)
	if not name or name == activeProfileName or not KkthnxUIDB.profiles[name] then
		return false
	end
	KkthnxUIDB.profiles[name] = nil
	self:ForgetSpecProfile(name)
	if KkthnxUIDB.movers then
		KkthnxUIDB.movers[name] = nil
	end
	-- This character's pick goes back to the profile it is running, so deleting
	-- a profile chosen for the next reload does not land it on Default.
	local me = GetCharKey()
	for charKey, profileName in pairs(KkthnxUIDB.profileKeys) do
		if profileName == name then
			KkthnxUIDB.profileKeys[charKey] = (charKey == me and activeProfileName) or "Default"
		end
	end
	return true
end

function K:CopyProfile(fromName)
	local source = KkthnxUIDB.profiles[fromName]
	if not source or fromName == activeProfileName then
		return false
	end
	wipe(K.ActiveProfile)
	for k, v in pairs(DeepCopy(source)) do
		K.ActiveProfile[k] = v
	end

	-- Positions belong to the profile they were saved under.
	KkthnxUIDB.movers = KkthnxUIDB.movers or {}
	local target = KkthnxUIDB.movers[activeProfileName]
	if not target then
		target = {}
		KkthnxUIDB.movers[activeProfileName] = target
	end
	wipe(target)
	for k, v in pairs(DeepCopy(KkthnxUIDB.movers[fromName] or {})) do
		target[k] = v
	end

	K.Print(L["Copied profile '%s'. Reload the UI to apply."], fromName)
	return true
end

-- Export and import

-- A profile travels as one line: a tag, then the settings and mover positions
-- serialized, deflated and base64 encoded. Import checks every value against
-- the defaults, so a string can only set options that exist, to the right type.

local EXPORT_TAG = "KKUI1:"
local EXPORT_LIMIT = 262144

local ANCHORS = K.ValidAnchors

-- Free form tables (favorites, item assignments, custom colors) default to an
-- empty table, so there is no template to check against. Plain strings, numbers
-- and booleans are kept, anything else is dropped.
local function CleanLoose(value, depth)
	local kind = type(value)
	if kind == "string" or kind == "boolean" then
		return value
	elseif kind == "number" then
		if K.IsFinite(value) then
			return value
		end
	elseif kind == "table" and depth < 4 then
		local copy = {}
		for k, v in pairs(value) do
			local keyKind = type(k)
			if keyKind == "string" or keyKind == "number" then
				local clean = CleanLoose(v, depth + 1)
				if clean ~= nil then
					copy[k] = clean
				end
			end
		end
		return copy
	end
end

-- Keeps only the entries of data that the defaults describe.
local function Sanitize(data, defaults)
	local out = {}
	if type(data) ~= "table" then
		return out
	end
	for key, template in pairs(defaults) do
		local value = data[key]
		if value ~= nil then
			if type(template) == "table" then
				if type(value) == "table" then
					if next(template) == nil or template[1] ~= nil then
						out[key] = CleanLoose(value, 0)
					else
						out[key] = Sanitize(value, template)
					end
				end
			elseif type(value) == type(template) then
				out[key] = CleanLoose(value, 0)
			end
		end
	end
	return out
end

-- A NaN or infinite offset from an edited string would put a frame nowhere,
-- with no box left on screen to drag it back.
local Finite = K.IsFinite

local function SanitizeMovers(data)
	local out = {}
	if type(data) ~= "table" then
		return out
	end
	for key, entry in pairs(data) do
		if type(key) == "string" and type(entry) == "table" then
			-- Offsets beyond any real screen are dropped and the default comes
			-- back.
			if type(entry.point) == "string" and ANCHORS[entry.point] and Finite(entry.x) and Finite(entry.y) and abs(entry.x) < 10000 and abs(entry.y) < 10000 then
				out[key] = { point = entry.point, x = entry.x, y = entry.y }
			elseif Finite(entry[1]) and Finite(entry[2]) and abs(entry[1]) < 10000 and abs(entry[2]) < 10000 then
				out[key] = { entry[1], entry[2] }
			end
		end
	end
	return out
end

-- Returns the export line, or nil and a reason.
function K:ExportProfile(name)
	name = name or activeProfileName
	local source = KkthnxUIDB.profiles[name]
	if type(source) ~= "table" then
		return nil, "That profile does not exist."
	end
	local encoding = _G.C_EncodingUtil
	if not (encoding and encoding.SerializeCBOR and encoding.CompressString and encoding.EncodeBase64) then
		return nil, "This game client cannot export profiles."
	end

	-- The loaded profile can still hold values equal to the defaults until logout.
	local settings = DeepCopy(source)
	StripDefaults(settings, K.ConfigDefaults)

	local payload = {
		v = 1,
		settings = settings,
		movers = DeepCopy((KkthnxUIDB.movers and KkthnxUIDB.movers[name]) or {}),
	}
	local ok, serialized = pcall(encoding.SerializeCBOR, payload)
	if not ok or not serialized then
		return nil, "The profile could not be serialized."
	end
	-- CompressString is documented as MayReturnNothing.
	local compressed = encoding.CompressString(serialized, _G.Enum.CompressionMethod.Deflate)
	if not compressed then
		return nil, "The profile could not be compressed."
	end
	return EXPORT_TAG .. encoding.EncodeBase64(compressed)
end

-- Returns the payload, or nil and a reason.
local function DecodeProfile(text)
	if type(text) ~= "string" then
		return nil, "Nothing to import."
	end
	text = text:gsub("%s+", "")
	if #text > EXPORT_LIMIT or text:sub(1, #EXPORT_TAG) ~= EXPORT_TAG then
		return nil, "That is not a KkthnxUI profile string."
	end
	local encoding = _G.C_EncodingUtil
	if not (encoding and encoding.DeserializeCBOR and encoding.DecompressString and encoding.DecodeBase64) then
		return nil, "This game client cannot import profiles."
	end

	local ok, payload = pcall(function()
		local decoded = encoding.DecodeBase64(text:sub(#EXPORT_TAG + 1))
		local inflated = encoding.DecompressString(decoded, _G.Enum.CompressionMethod.Deflate)
		return encoding.DeserializeCBOR(inflated)
	end)
	if not ok or type(payload) ~= "table" or payload.v ~= 1 or type(payload.settings) ~= "table" then
		return nil, "That profile string is damaged or from a newer version."
	end
	return payload
end

-- For a check before asking the player for a name. Returns true, or false and a
-- reason.
function K:CheckProfileString(text)
	local payload, err = DecodeProfile(text)
	if not payload then
		return false, err
	end
	return true
end

function K:ProfileExists(name)
	return KkthnxUIDB.profiles[name] ~= nil
end

-- Pick Best Reward was a plain on and off in old saves. An "off" becomes the
-- OFF reward mode. Run on every saved profile and on imports, since the old key
-- has no default and would stay in an unused profile.
local function MigrateRewardMode(settings)
	local quest = type(settings) == "table" and settings.AutoQuest
	if type(quest) ~= "table" or quest.SelectReward == nil then
		return
	end
	if quest.SelectReward == false and quest.RewardMode == nil then
		quest.RewardMode = "OFF"
	end
	quest.SelectReward = nil
end

-- Class Colored Health was a plain on and off in old saves. An "on" becomes the
-- Class mode.
local function MigrateHealthColor(settings)
	local frames = type(settings) == "table" and settings.Unitframe
	if type(frames) ~= "table" or frames.ClassHealth == nil then
		return
	end
	if frames.ClassHealth == true and frames.HealthColor == nil then
		frames.HealthColor = "Class"
	end
	frames.ClassHealth = nil
end

-- The Test border style of 1.1.17 is now called Rounded.
local function MigrateBorderStyle(settings)
	local general = type(settings) == "table" and settings.General
	if type(general) == "table" and general.BorderStyle == "KkthnxUI_Test" then
		general.BorderStyle = "KkthnxUI_Rounded"
	end
end

-- The "KkthnxUI" bar texture of 1.1.17 is now "KkthnxUI Blizzard", the same
-- picture at a higher resolution.
local function MigrateBarTexture(settings)
	local frames = type(settings) == "table" and settings.Unitframe
	if type(frames) == "table" and frames.Texture == "KkthnxUI" then
		frames.Texture = "KkthnxUI Blizzard"
	end
end

-- Class Colored Target Arrows was a plain on and off in 1.1.19. An "on" becomes
-- the Class color.
local function MigrateArrowColor(settings)
	local plates = type(settings) == "table" and settings.Nameplate
	if type(plates) ~= "table" or plates.TargetArrowClassColor == nil then
		return
	end
	if plates.TargetArrowClassColor == true and plates.TargetArrowColor == nil then
		plates.TargetArrowColor = "Class"
	end
	plates.TargetArrowClassColor = nil
end

-- Sanitize only checks types. A slider value is held to the range of the
-- options window (0 buttons per row lays a bar out at NaN), and a custom color
-- must be an npcID with three numbers.
local function ClampImport(profile)
	local schema = K.GUI and K.GUI.schema
	if type(schema) == "table" then
		local function Walk(node, depth)
			if depth > 8 then
				return
			end
			local path = node.path
			-- A value the list does not offer goes back to the default. Fonts
			-- and bar textures are left alone: a name can belong to a media
			-- addon that loads later, and drawing falls back meanwhile.
			if node.kind == "dropdown" and not node.media and type(path) == "table" and type(node.options) == "table" and #node.options > 0 then
				local parent = profile
				for i = 1, #path - 1 do
					parent = type(parent) == "table" and parent[path[i]] or nil
				end
				local key = path[#path]
				local value = type(parent) == "table" and key ~= nil and parent[key]
				if value ~= nil and value ~= false then
					local known = false
					for _, option in ipairs(node.options) do
						if type(option) == "table" and option.value == value then
							known = true
							break
						end
					end
					if not known then
						parent[key] = nil
					end
				end
			end
			if node.kind == "color" and type(path) == "table" then
				local parent = profile
				for i = 1, #path - 1 do
					parent = type(parent) == "table" and parent[path[i]] or nil
				end
				local key = path[#path]
				local value = type(parent) == "table" and key ~= nil and parent[key]
				-- Three or four channels from 0 to 1 and nothing else, or the
				-- default comes back. A junk entry would keep the changed mark
				-- on for good.
				if type(value) == "table" then
					local count = #value
					local ok = count == 3 or count == 4
					for i = 1, count do
						local channel = value[i]
						if not Finite(channel) or channel < 0 or channel > 1 then
							ok = false
						end
					end
					for k in pairs(value) do
						if type(k) ~= "number" or k < 1 or k > count or k % 1 ~= 0 then
							ok = false
						end
					end
					if not ok then
						parent[key] = nil
					end
				end
			end
			if node.kind == "slider" and type(path) == "table" and type(node.min) == "number" and type(node.max) == "number" then
				local parent = profile
				for i = 1, #path - 1 do
					parent = type(parent) == "table" and parent[path[i]] or nil
				end
				local key = path[#path]
				local value = type(parent) == "table" and key ~= nil and parent[key]
				if type(value) == "number" then
					-- NaN passes neither bounds test below, so it is dropped
					-- here.
					if not Finite(value) then
						parent[key] = nil
					elseif value < node.min then
						parent[key] = node.min
					elseif value > node.max then
						parent[key] = node.max
					end
				end
			end
			for k, child in pairs(node) do
				if k ~= "path" and type(child) == "table" then
					Walk(child, depth + 1)
				end
			end
		end
		Walk(schema, 0)
	end

	-- Tables without an option for every entry. One boolean in them stops the
	-- unit frames or the bag sections from building.
	local function Keep(group, key, isGood)
		local list = type(profile[group]) == "table" and profile[group][key]
		if type(list) == "table" then
			for k, value in pairs(list) do
				if not isGood(value, k) then
					list[k] = nil
				end
			end
		end
	end
	Keep("Unitframe", "ReactionColors", function(color, standing)
		return K.ConfigDefaults.Unitframe.ReactionColors[standing] and type(color) == "table" and Finite(color[1]) and Finite(color[2]) and Finite(color[3])
	end)
	Keep("Bags", "SortOrder", Finite)
	Keep("Bags", "CustomCategories", function(title)
		return type(title) == "string"
	end)

	-- The channel rule of the color options above.
	local custom = type(profile.Nameplate) == "table" and profile.Nameplate.CustomColors
	if type(custom) == "table" then
		for id, color in pairs(custom) do
			local ok = type(id) == "number" and type(color) == "table"
			if ok then
				for i = 1, 3 do
					local channel = color[i]
					if not Finite(channel) or channel < 0 or channel > 1 then
						ok = false
						break
					end
				end
			end
			if not ok then
				custom[id] = nil
			end
		end
	end
end

-- Returns the profile name, or nil and a reason. The new profile is not
-- activated.
function K:ImportProfile(text, name)
	if not name or name == "" or KkthnxUIDB.profiles[name] then
		return nil, "Pick a profile name that is not already used."
	end
	local payload, err = DecodeProfile(text)
	if not payload then
		return nil, err
	end

	-- Exports can carry the old forms of these options.
	MigrateClassLists(payload.settings)
	MigrateRewardMode(payload.settings)
	MigrateHealthColor(payload.settings)
	MigrateBorderStyle(payload.settings)
	MigrateBarTexture(payload.settings)
	MigrateArrowColor(payload.settings)
	local profile = Sanitize(payload.settings, K.ConfigDefaults)
	ClampImport(profile)
	KkthnxUIDB.profiles[name] = profile
	KkthnxUIDB.movers = KkthnxUIDB.movers or {}
	KkthnxUIDB.movers[name] = SanitizeMovers(payload.movers)
	return name
end

-- Removed features

-- An option with no default is kept as it is (see Overlay below) and logout
-- only strips values that match a default, so without this the old keys would
-- stay in the saved file for good.
local RETIRED_OPTIONS = {
	GroupTools = { "BoardEnable", "BoardSharedChannels", "BoardMinutes" },
	Automation = { "DeclinePetDuels" },
	-- Whispers are sticky in the stock chat. MaxLines resized the chat buffer,
	-- which broke the battleground chat filter.
	Chat = { "StickyWhisper", "MaxLines" },
	QoL = {
		"HideBossBanner",
		"Crosshair",
		"CrosshairSize",
		"CrosshairColor",
		"CrosshairCombatOnly",
		"CrosshairOffset",
		-- Forever has no Heroic or Raid Finder difficulty, so every raid is logged.
		"AutoLogRaidNormal",
		"AutoLogRaidHeroic",
		"AutoLogRaidFinder",
		"AutoLogDungeon",
		-- Replaced by the Fishing Bar.
		"EasyFishing",
	},
}
-- Choices taken out of a dropdown. A saved one goes back to the default. The
-- game refuses Say outside instances without a key press, and a level up is
-- none.
local RETIRED_VALUES = {
	{ "QoL", "LevelChannel", "SAY" },
}
local RETIRED_DATA = { "lfgBoard", "lfgBoardWatch", "lfgBoardFilters" }
local RETIRED_WINDOWS = { "LFGBoard" }
-- The options window's NEW marks, keyed by path or "label:" plus the label.
local RETIRED_SEEN = {
	"GroupTools.BoardEnable",
	"GroupTools.BoardSharedChannels",
	"GroupTools.BoardMinutes",
	"label:Open Group Board",
	"Chat.MaxLines",
	"QoL.EasyFishing",
	"Unitframe.ClassHealth",
	"Nameplate.TargetArrowClassColor",
}

local function DropRetired(db)
	for _, key in ipairs(RETIRED_DATA) do
		db[key] = nil
	end
	for _, settings in pairs(db.profiles) do
		if type(settings) == "table" then
			MigrateRewardMode(settings)
			MigrateHealthColor(settings)
			MigrateBorderStyle(settings)
			MigrateBarTexture(settings)
			MigrateArrowColor(settings)
			for group, keys in pairs(RETIRED_OPTIONS) do
				local section = settings[group]
				if type(section) == "table" then
					for _, key in ipairs(keys) do
						section[key] = nil
					end
				end
			end
			for _, entry in ipairs(RETIRED_VALUES) do
				local section = settings[entry[1]]
				if type(section) == "table" and section[entry[2]] == entry[3] then
					section[entry[2]] = nil
				end
			end
		end
	end
	if type(db.movers) == "table" then
		for _, store in pairs(db.movers) do
			if type(store) == "table" then
				for _, key in ipairs(RETIRED_WINDOWS) do
					store[key] = nil
				end
			end
		end
	end
	local seen = type(db.gui) == "table" and db.gui.seen
	if type(seen) == "table" then
		for _, key in ipairs(RETIRED_SEEN) do
			seen[key] = nil
		end
	end
end

-- Called by the engine before any module's OnInitialize.
function K:SetupConfig()
	KkthnxUIDB = KkthnxUIDB or {}
	-- Anything but a table here is a damaged file, and would stop the whole UI.
	for _, key in ipairs({ "profileKeys", "profiles", "specProfiles" }) do
		if type(KkthnxUIDB[key]) ~= "table" then
			KkthnxUIDB[key] = {}
		end
	end

	K.MigrateCharEntry(KkthnxUIDB.profileKeys)
	K.MigrateCharEntry(KkthnxUIDB.installedChars)
	DropRetired(KkthnxUIDB)
	for _, saved in pairs(KkthnxUIDB.profiles) do
		MigrateClassLists(saved)
	end
	local key = GetCharKey()
	activeProfileName = KkthnxUIDB.profileKeys[key]
	if not activeProfileName then
		activeProfileName = "Default"
		KkthnxUIDB.profileKeys[key] = activeProfileName
	end

	local profile = KkthnxUIDB.profiles[activeProfileName]
	if type(profile) ~= "table" then
		profile = {}
		KkthnxUIDB.profiles[activeProfileName] = profile
	end

	local defaults = K.ConfigDefaults
	local live = DeepCopy(defaults)
	-- A stored value whose type differs from its default (an old, edited or
	-- damaged save) is skipped, the same rule import uses. Keys with no
	-- default, such as entries in a free form list, are taken as they are.
	local function Overlay(dest, src)
		for k, v in pairs(src) do
			local current = dest[k]
			if type(v) == "table" and type(current) == "table" then
				Overlay(current, v)
			elseif current == nil or type(current) == type(v) then
				dest[k] = v
			end
		end
	end
	Overlay(live, profile)

	-- Filled in place, so references to C stay valid.
	for k in pairs(C) do
		if k ~= "Media" then
			C[k] = nil
		end
	end
	for k, v in pairs(live) do
		C[k] = v
	end

	-- Live edits are written to the stored table.
	K.ActiveProfile = profile
	K.DB = KkthnxUIDB
end

-- path is a list of keys, e.g. K:SetConfig({"ActionBar", "ButtonSize"}, 36).
function K:SetConfig(path, value)
	local node = K.ActiveProfile
	for i = 1, #path - 1 do
		local key = path[i]
		if type(node[key]) ~= "table" then
			node[key] = {}
		end
		node = node[key]
	end
	node[path[#path]] = value

	-- Builds missing parents the same way, so a path the defaults lack cannot
	-- throw.
	local live = C
	for i = 1, #path - 1 do
		local key = path[i]
		if type(live[key]) ~= "table" then
			live[key] = {}
		end
		live = live[key]
	end
	live[path[#path]] = value
end

-- Logout

local logout = CreateFrame("Frame")
logout:RegisterEvent("PLAYER_LOGOUT")
logout:SetScript("OnEvent", function()
	if K.ActiveProfile then
		StripDefaults(K.ActiveProfile, K.ConfigDefaults)
	end
end)
