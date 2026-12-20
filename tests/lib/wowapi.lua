--[[-----------------------------------------------------------------------------
	More of the fake game, for tests that boot the whole addon
	(tests/test_boot_all.lua). WoWAPI.install(sandbox) turns one sandbox into a
	stricter, fuller client:

	- Globals follow the real client instead of "anything is a hole". A name the
	  client defines (from Blizzard's own UI code, see below) is a fake or a
	  hole; any other name is nil, the way it is in game, so a typo in the
	  addon's code raises the same error it would in game.
	- Every function the client documents (Blizzard_APIDocumentationGenerated)
	  returns values of its documented types: numbers where it returns numbers,
	  false for bools, tables built from the documented structures, nothing for
	  "may return nothing" and nil for nilable returns. Enum and Constants come
	  from the same documents.
	- Widget methods are typed the same way, from the ScriptObject documents.
	  A method no widget has is nil on the addon's own frames, as in game.
	- Numeric and string constants of FrameXML (NUM_CHAT_WINDOWS = ...) are
	  evaluated from the source. Named Blizzard frames from its XML and Lua are
	  fake frames, made when first used.
	- A few of Blizzard's pure Lua helpers (Mixin, CreateColor, TableUtil ...)
	  are loaded from the source itself.
	- Hand-written fakes below set the state of the world: a level 60 human
	  warrior, solo, out of combat, full health, in Elwynn Forest.

	The source is BlizzardInterfaceCode/Interface/AddOns next to the client
	(override with the KKUI_BLIZZARD_CODE environment variable). Its index is
	read once per run and shared by every sandbox.

	Not modeled: GlobalStrings (they are not in the exported source). An unknown
	ALL_CAPS name is a string holding its own name, so string code runs, but a
	typo in a GlobalString name is not caught.
-----------------------------------------------------------------------------]]

local Sandbox = require("sandbox")

local WoWAPI = {}

WoWAPI.root = os.getenv("KKUI_BLIZZARD_CODE") or "../../../BlizzardInterfaceCode/Interface/AddOns"

-- Events of ordinary play the boot test sends after login, with payloads.
WoWAPI.playEvents = {
	{ "PLAYER_TARGET_CHANGED" },
	{ "PLAYER_FOCUS_CHANGED" },
	{ "GROUP_ROSTER_UPDATE" },
	{ "UNIT_AURA", "player", { isFullUpdate = true } },
	{ "UNIT_HEALTH", "player" },
	{ "UNIT_POWER_UPDATE", "player", "MANA" },
	{ "UNIT_MAXHEALTH", "player" },
	{ "UNIT_INVENTORY_CHANGED", "player" },
	{ "PLAYER_EQUIPMENT_CHANGED", 16, false },
	{ "BAG_UPDATE", 0 },
	{ "BAG_UPDATE_DELAYED" },
	{ "PLAYER_MONEY" },
	{ "PLAYER_XP_UPDATE", "player" },
	{ "UPDATE_FACTION" },
	{ "ZONE_CHANGED" },
	{ "ZONE_CHANGED_NEW_AREA" },
	{ "UPDATE_MOUSEOVER_UNIT" },
	{ "ACTIONBAR_SLOT_CHANGED", 1 },
	{ "ACTIONBAR_UPDATE_COOLDOWN" },
	{ "SPELL_UPDATE_COOLDOWN" },
	{ "UPDATE_BINDINGS" },
	{ "MODIFIER_STATE_CHANGED", "LSHIFT", 1 },
	{ "PLAYER_REGEN_DISABLED" },
	{ "PLAYER_REGEN_ENABLED" },
	{ "UI_SCALE_CHANGED" },
	{ "DISPLAY_SIZE_CHANGED" },
	{ "CVAR_UPDATE", "uiScale", "1" },
}

-- GlobalStrings the addon reads that the client's exported code never does,
-- with their enUS text where the addon parses it.
WoWAPI.globalStrings = {
	-- Set by Blizzard_Fonts_Shared/Shared/GameFonts.xml for enUS.
	STANDARD_TEXT_FONT = "Fonts\\FRIZQT__.TTF",
	UNIT_NAME_FONT = "Fonts\\FRIZQT__.TTF",
	DAMAGE_TEXT_FONT = "Fonts\\FRIZQT__.TTF",
	NAMEPLATE_FONT = "GameFontWhite",
	NAMEPLATE_SPELLCAST_FONT = "GameFontWhiteTiny",
}

-- Blizzard addons KkthnxUI waits on through K.OnAddOnLoaded or by name
-- (grep "Blizzard_" in Core and Modules). The boot test fires their
-- ADDON_LOADED after entering the world, the way they arrive when the player
-- first opens the window. C_AddOns.IsAddOnLoaded says no until then.
WoWAPI.loadedBlizzardAddOns = {
	"Blizzard_ObjectiveTracker",
	"Blizzard_CombatLog",
	"Blizzard_DamageMeter",
	"Blizzard_HybridMinimap",
	"Blizzard_GroupFinder_VanillaStyle",
	"Blizzard_InspectUI",
	"Blizzard_TrainerUI",
	"Blizzard_FlightMap",
	"Blizzard_BattlefieldMap",
	"Blizzard_AuctionHouseUI",
	"Blizzard_GuildBankUI",
	"Blizzard_AuraContainer",
	"Blizzard_GamepadActionBars",
}

local isWindows = package.config:sub(1, 1) == "\\"

local function listFiles(dir, ext)
	local cmd = isWindows and ('dir /s /b "' .. dir:gsub("/", "\\") .. "\\*." .. ext .. '" 2>nul')
		or ('find "' .. dir .. '" -name "*.' .. ext .. '" 2>/dev/null')
	local out, pipe = {}, io.popen(cmd)
	if pipe then
		for line in pipe:lines() do
			out[#out + 1] = line:gsub("\\", "/")
		end
		pipe:close()
	end
	table.sort(out)
	return out
end

local function readFile(path)
	local fh = io.open(path, "rb")
	if not fh then
		return nil
	end
	local text = fh:read("*a")
	fh:close()
	return text
end

-- Folders that hold another client's version of a file (the TOCs pick one by
-- game type). Forever loads the Mainline and Shared ones.
local otherFlavors = { Camelot = true, Cata = true, Classic = true, Mists = true, TBC = true, Vanilla = true, Wrath = true }
local function isForeverFile(path)
	if path:find("/Blizzard_Glue") or path:find("/Blizzard_APIDocumentation/") then
		return false
	end
	for dir in path:gmatch("/([^/]+)/") do
		if otherFlavors[dir] then
			return false
		end
	end
	return true
end

-- ---------------------------------------------------------------------------
-- Index of the client (built once per run)
-- ---------------------------------------------------------------------------

local index

local function buildIndex()
	local root = WoWAPI.root
	local idx = {
		root = root,
		systems = {}, -- namespace or "" -> { name -> function doc }
		tables = {}, -- type name -> table doc (Enumeration, Structure, Constants ...)
		widgetMethods = {}, -- method name -> function doc
		scriptObjects = {}, -- object doc name (SecondsFormatterAPI) -> its function docs
		known = {}, -- global names the client defines
		frames = {}, -- named Blizzard frame -> widget type
		constants = {}, -- FrameXML constant -> number/string/bool
		events = {},
		tableGlobals = {}, -- globals assigned a table or a call result
		capsUsed = {}, -- ALL_CAPS names read by the client's code
	}

	-- API documentation: each file hands one table to AddDocumentationTable.
	local docs = listFiles(root .. "/Blizzard_APIDocumentationGenerated", "lua")
	if #docs == 0 then
		return nil, "no API documentation under " .. root .. "/Blizzard_APIDocumentationGenerated"
	end
	-- Some documents name an enum value as a default (Enum.X.Y); any number does.
	local anyEnum = setmetatable({}, {
		__index = function()
			return setmetatable({}, { __index = function()
				return 0
			end })
		end,
	})
	for _, path in ipairs(docs) do
		local chunk = loadfile(path)
		if chunk then
			local doc
			setfenv(chunk, { Enum = anyEnum, Constants = anyEnum, APIDocumentation = { AddDocumentationTable = function(_, t)
				doc = t
			end } })
			if pcall(chunk) and doc then
				for _, t in ipairs(doc.Tables or {}) do
					idx.tables[t.Name] = t
				end
				for _, e in ipairs(doc.Events or {}) do
					idx.events[e.LiteralName] = e
				end
				if doc.Type == "ScriptObject" then
					idx.scriptObjects[doc.Name] = doc.Functions or {}
					for _, f in ipairs(doc.Functions or {}) do
						idx.widgetMethods[f.Name] = idx.widgetMethods[f.Name] or f
					end
				else
					local ns = doc.Namespace or ""
					local sys = idx.systems[ns] or {}
					idx.systems[ns] = sys
					for _, f in ipairs(doc.Functions or {}) do
						sys[f.Name] = f
					end
					if ns ~= "" then
						idx.known[ns:match("^[^.]+")] = true
					end
				end
			end
		end
	end
	for name in pairs(idx.systems[""] or {}) do
		idx.known[name] = true
	end

	-- Enum and Constants, built from the documented tables.
	local Enum, Constants = {}, {}
	for name, t in pairs(idx.tables) do
		if t.Type == "Enumeration" then
			local e = {}
			for _, f in ipairs(t.Fields or {}) do
				e[f.Name] = f.EnumValue
			end
			Enum[name] = e
		elseif t.Type == "Constants" then
			local c = {}
			for _, f in ipairs(t.Values or {}) do
				c[f.Name] = f.Value
			end
			Constants[name] = c
		end
	end
	idx.Enum, idx.Constants = Enum, Constants
	idx.known.Enum, idx.known.Constants = true, true

	-- FrameXML: global functions, globals, named frames and constants.
	local assigns = {}
	local tableAssigns = {}
	for _, path in ipairs(listFiles(root, "lua")) do
		if isForeverFile(path) and not path:find("Blizzard_APIDocumentationGenerated") then
			local text = readFile(path) or ""
			-- Table literals at the top level (SHAMAN_TOTEM_PRIORITIES = { ... }),
			-- evaluated below when they hold only plain values.
			for name, literal in ("\n" .. text):gmatch("\n([%a_][%w_]*)%s*=%s*(%b{})") do
				if not literal:find("[%(]") and not literal:find("function") then
					tableAssigns[#tableAssigns + 1] = { name, literal }
				end
			end
			for line in text:gmatch("[^\r\n]+") do
				local fn = line:match("^function%s+([%a_][%w_]*)%s*%(")
				if fn then
					idx.known[fn] = true
				else
					local name, rhs = line:match("^([%a_][%w_]*)%s*=%s*(.-)%s*;?%s*$")
					if name and name ~= "local" then
						idx.known[name] = true
						assigns[#assigns + 1] = { name, rhs }
						if rhs == "" or rhs:find("^[%{%w_]") and (rhs:find("[%{%(]") or rhs:find("^[%a_][%w_]*$")) then
							idx.tableGlobals[name] = true
						end
					end
				end
				-- ALL_CAPS names the client's code reads: GlobalStrings for the most
				-- part, which the exported source does not define.
				for caps in line:gmatch("[^%w_%.:]([A-Z][A-Z0-9_]*[A-Z0-9])%f[^%w_]") do
					idx.capsUsed[caps] = true
				end
				-- A capitalized name the client's own code calls exists in the client,
				-- documented or not (GetBindingText, GetInventoryItemLink ...).
				for called in line:gmatch("[^%w_%.:\"']([A-Z][%w_]*)%s*%(") do
					idx.known[called] = true
				end
				local ftype, fname = line:match("CreateFrame%(%s*\"(%a+)\"%s*,%s*\"([%a_][%w_]*)\"")
				if fname then
					idx.frames[fname] = idx.frames[fname] or ftype
					idx.known[fname] = true
				end
			end
		end
	end
	-- XML: named frames and font objects. A child named "$parentTab" inside a
	-- named frame is <frame>Tab; inside a virtual template it is made for every
	-- frame that inherits the template (ChatFrame1 -> ChatFrame1EditBox).
	local notWidgets = {
		Include = true, Script = true, Binding = true, Attribute = true, KeyValue = true, Anchor = true,
		Layer = true, Layers = true, Frames = true, Scripts = true, Anchors = true, Size = true,
		Animations = true, Ui = true, ButtonText = true, Offset = true, Color = true,
	}
	local templates = {} -- template name -> { children = { {suffix, tag} }, inherits = "A, B" }
	local concrete = {} -- { name, inherits }
	for _, path in ipairs(listFiles(root, "xml")) do
		if isForeverFile(path) then
			local text = (readFile(path) or ""):gsub("<!%-%-.-%-%->", "")
			local stack = {}
			for close, tag, attrs, selfClose in text:gmatch("<(/?)([%a_]+)([^>]-)(/?)>") do
				if close == "/" then
					stack[#stack] = nil
				else
					local name = attrs:match("%f[%w]name%s*=%s*\"([%$%a_][%w_%$]*)\"")
					local virtual = attrs:find("virtual%s*=%s*\"true\"") ~= nil
					local inherits = attrs:match("inherits%s*=%s*\"([^\"]*)\"")
					local parent = stack[#stack]
					local str = attrs:match("text%s*=%s*\"([A-Z][A-Z0-9_]+)\"")
					if str then
						idx.capsUsed[str] = true
					end
					local entry = { tag = tag, virtual = virtual or (parent and parent.virtual), template = parent and parent.template }
					if tag == "Font" and name then
						idx.frames[name] = "Font"
						idx.known[name] = true
					elseif name and not notWidgets[tag] then
						-- The nearest named ancestor is $parent.
						local owner
						for i = #stack, 1, -1 do
							if stack[i].name then
								owner = stack[i]
								break
							end
						end
						if virtual and not name:find("%$") then
							entry.template = name
							templates[name] = templates[name] or { children = {}, inherits = inherits }
						end
						if name:find("^%$[Pp]arent") and owner then
							local suffix = name:gsub("^%$[Pp]arent", "")
							if owner.virtual and owner.template then
								local t = templates[owner.template]
								t.children[#t.children + 1] = { owner.suffix and (owner.suffix .. suffix) or suffix, tag, inherits }
								entry.suffix = owner.suffix and (owner.suffix .. suffix) or suffix
								entry.name = name
							elseif owner.name and not owner.name:find("%$") then
								name = owner.name .. suffix
							end
						end
						if not entry.virtual and not name:find("%$") then
							idx.frames[name] = idx.frames[name] or tag
							idx.known[name] = true
							entry.name = name
							if inherits then
								concrete[#concrete + 1] = { name, inherits }
							end
						end
						entry.name = entry.name or name
					end
					if selfClose ~= "/" then
						stack[#stack + 1] = entry
					end
				end
			end
		end
	end
	local function expand(name, inherits, depth)
		if depth > 6 or not inherits then
			return
		end
		for t in inherits:gmatch("[%w_]+") do
			local tpl = templates[t]
			if tpl then
				for _, c in ipairs(tpl.children) do
					local full = name .. c[1]
					if not idx.frames[full] then
						idx.frames[full] = c[2]
						idx.known[full] = true
					end
					expand(full, c[3], depth + 1)
				end
				expand(name, tpl.inherits, depth + 1)
			end
		end
	end
	for _, c in ipairs(concrete) do
		expand(c[1], c[2], 0)
	end

	-- Constants such as NUM_CHAT_WINDOWS = Constants.ChatFrameConstants.MaxChatWindows.
	-- Each right-hand side is evaluated against Enum, Constants and the constants
	-- found so far; anything that is not a plain value is left out.
	local cenv = setmetatable({ Enum = Enum, Constants = Constants, math = math }, {
		__index = function(_, k)
			return idx.constants[k]
		end,
	})
	for _ = 1, 3 do
		for _, a in ipairs(assigns) do
			local name, rhs = a[1], a[2]
			if idx.constants[name] == nil and not rhs:find("[%(%{]") and rhs ~= "" then
				local chunk = loadstring("return " .. rhs)
				if chunk then
					setfenv(chunk, cenv)
					local ok, v = pcall(chunk)
					local tv = type(v)
					if ok and (tv == "number" or tv == "string" or tv == "boolean") then
						idx.constants[name] = v
					end
				end
			end
		end
	end
	-- Tables whose every value is plain data (no holes, no functions).
	local function plain(t, depth)
		if depth > 4 then
			return false
		end
		for k, v in pairs(t) do
			local tk, tv = type(k), type(v)
			if tk == "table" or tv == "function" or tv == "userdata" then
				return false
			end
			if tv == "table" and not plain(v, depth + 1) then
				return false
			end
		end
		return true
	end
	for _, a in ipairs(tableAssigns) do
		local name, literal = a[1], a[2]
		if idx.constants[name] == nil then
			local chunk = loadstring("return " .. literal)
			if chunk then
				setfenv(chunk, cenv)
				local ok, v = pcall(chunk)
				if ok and type(v) == "table" and next(v) ~= nil and plain(v, 0) then
					idx.constants[name] = v
				end
			end
		end
	end
	return idx
end

function WoWAPI.index()
	if index == nil then
		local idx, err = buildIndex()
		if idx then
			idx.makeTyped = function(doc)
				return WoWAPI.typedFunction(idx, doc)
			end
		end
		index = idx or false
		WoWAPI.indexError = err
	end
	return index or nil, WoWAPI.indexError
end

-- ---------------------------------------------------------------------------
-- Typed defaults
-- ---------------------------------------------------------------------------

local stringTypes = {
	string = true, cstring = true, WOWGUID = true, UnitToken = true, uiUnit = true, UnitTokenType = true,
	UnitTokenVariant = true, textureAtlas = true, textureKit = true, ClubId = true, kstringClubMessage = true,
	SingleColorValue = false, uiFontHeight = false, AnimationDataEnum = false,
}
local numberTypes = {
	number = true, luaIndex = true, fileID = true, BigUInteger = true, BigInteger = true, time_t = true,
	size = true, uiMapID = true, SingleColorValue = true, uiFontHeight = true, FragmentID = true,
	BagIndex = true, ClubStreamId = true, normalizedValue = true, uiRect = false,
}

local function defaultFor(idx, field, depth, seen)
	local t = field.Type
	if field.Nilable then
		return nil
	end
	if t == "bool" then
		return false
	end
	if numberTypes[t] then
		return 0
	end
	if stringTypes[t] then
		return ""
	end
	if t == "table" then
		return {}
	end
	local doc = idx.tables[t]
	if doc then
		if doc.Type == "Enumeration" then
			return doc.MinValue or (doc.Fields and doc.Fields[1] and doc.Fields[1].EnumValue) or 0
		elseif doc.Type == "Structure" then
			if depth > 3 or seen[t] then
				return {}
			end
			seen[t] = true
			local out = {}
			for _, f in ipairs(doc.Fields or {}) do
				if f.InnerType then
					out[f.Name] = {}
				else
					out[f.Name] = defaultFor(idx, f, depth + 1, seen)
				end
			end
			seen[t] = nil
			return out
		end
	end
	-- An object the API hands out (C_StringUtil.CreateSecondsFormatter returns a
	-- SecondsFormatter): a table with that object's documented methods.
	local object = idx.scriptObjects[t] or idx.scriptObjects[t .. "API"] or idx.scriptObjects[t .. "ObjectAPI"]
	if object then
		local out = {}
		for _, f in ipairs(object) do
			out[f.Name] = idx.makeTyped(f)
		end
		return out
	end
	if t and (t:find("ID$") or t:find("Index$") or t:find("Count$")) then
		return 0
	end
	if t and t:find("Mixin$") then
		return {}
	end
	return nil
end

-- A fake for a documented function: its documented returns, typed.
local function typedFunction(idx, doc)
	if doc.MayReturnNothing or not doc.Returns or #doc.Returns == 0 then
		return function() end
	end
	local returns = doc.Returns
	return function()
		local out, n = {}, #returns
		for i = 1, n do
			local r = returns[i]
			if r.InnerType then
				out[i] = (not r.Nilable) and {} or nil
			else
				out[i] = defaultFor(idx, r, 0, {})
			end
		end
		return unpack(out, 1, n)
	end
end
WoWAPI.typedFunction = typedFunction

-- ---------------------------------------------------------------------------
-- Install
-- ---------------------------------------------------------------------------

function WoWAPI.setLoggedIn(sb)
	sb.loggedIn = true
end

local NIL = {}

-- Blizzard's own pure Lua helpers, run from the source into the sandbox. Each
-- must load cleanly; one that stops doing so is a harness problem to look at.
WoWAPI.blizzardHelpers = {
	"Blizzard_SharedXMLBase/Mixin.lua",
	"Blizzard_SharedXMLBase/TableUtil.lua",
	"Blizzard_SharedXMLBase/FunctionUtil.lua",
	"Blizzard_SharedXMLBase/MathUtil.lua",
	"Blizzard_SharedXMLBase/Color.lua",
	"Blizzard_SharedXMLBase/EnumUtil.lua",
	"Blizzard_SharedXMLBase/Flags.lua",
	"Blizzard_SharedXMLBase/CurveConstants.lua",
	"Blizzard_SharedXML/SharedColorConstants.lua",
	"Blizzard_FrameXMLUtil/AuraUtil.lua",
	"Blizzard_UnitFrame/Mainline/PowerBarColorUtil.lua",
}

-- Fields a Blizzard frame's OnLoad sets, for the frames the addon reads them on.
-- Values from the frame's own Lua in BlizzardInterfaceCode.
WoWAPI.blizzardFields = {
	-- Blizzard_UIPanels_Game/Mainline/GroupLootFrame.lua, GroupLootContainer_OnLoad.
	GroupLootContainer = { rollFrames = {}, reservedSize = 100, maxIndex = 0 },
	-- MapCanvasMixin (Blizzard_MapCanvas.lua): the canvas is ScrollContainer.Child.
	-- Elwynn Forest is uiMap 1429.
	WorldMapFrame = function(frame)
		frame.GetCanvas = function(self)
			return self.ScrollContainer.Child
		end
		frame.GetMapID = function()
			return 1429
		end
	end,
}

-- The game's Lua adds these to the string and table libraries.
local function wowLibraries(env)
	local str, tbl = {}, {}
	for k, v in pairs(string) do
		str[k] = v
	end
	for k, v in pairs(table) do
		tbl[k] = v
	end
	str.split = env.strsplit
	str.trim = env.strtrim
	str.join = env.strjoin
	tbl.wipe = env.wipe
	tbl.removemulti = function(t, pos, count)
		for _ = 1, count or 1 do
			table.remove(t, pos)
		end
	end
	tbl.count = function(t)
		local n = 0
		for _ in pairs(t) do
			n = n + 1
		end
		return n
	end
	env.string, env.table = str, tbl
	env.strsplittable = function(sep, s)
		return { env.strsplit(sep, s) }
	end
	env.tostringall = function(...)
		local out = {}
		for i = 1, select("#", ...) do
			out[i] = tostring((select(i, ...)))
		end
		return unpack(out, 1, select("#", ...))
	end
	env.strcmputf8i = function(a, b)
		a, b = a:lower(), b:lower()
		return a < b and -1 or (a > b and 1 or 0)
	end
	env.securecall = function(fn, ...)
		if type(fn) == "string" then
			fn = env[fn]
		end
		return fn(...)
	end
	env.securecallfunction = env.securecall
	env.secureexecuterange = function(t, fn, ...)
		for k, v in pairs(t) do
			fn(k, v, ...)
		end
	end
	env.getn = table.getn
	env.tinsert, env.tremove = table.insert, table.remove
	env.max, env.min = math.max, math.min
	env.fastrandom = math.random
	env.Round = function(v)
		return math.floor(v + 0.5)
	end
end

-- Classes the boot test can log in as. Power types are Enum.PowerType values
-- (UnitConstantsDocumentation): Mana 0, Rage 1, Energy 3. Races are ones the
-- class can be in vanilla content.
WoWAPI.classes = {
	WARRIOR = { name = "Warrior", id = 1, power = "RAGE", powerType = 1, maxPower = 100, power0 = 0, race = "Human", faction = "Alliance" },
	PALADIN = { name = "Paladin", id = 2, power = "MANA", powerType = 0, maxPower = 4000, race = "Human", faction = "Alliance" },
	HUNTER = { name = "Hunter", id = 3, power = "MANA", powerType = 0, maxPower = 3000, race = "Dwarf", faction = "Alliance" },
	ROGUE = { name = "Rogue", id = 4, power = "ENERGY", powerType = 3, maxPower = 100, race = "Human", faction = "Alliance" },
	PRIEST = { name = "Priest", id = 5, power = "MANA", powerType = 0, maxPower = 5000, race = "Human", faction = "Alliance" },
	SHAMAN = { name = "Shaman", id = 7, power = "MANA", powerType = 0, maxPower = 4000, race = "Orc", faction = "Horde" },
	MAGE = { name = "Mage", id = 8, power = "MANA", powerType = 0, maxPower = 5000, race = "Human", faction = "Alliance" },
	WARLOCK = { name = "Warlock", id = 9, power = "MANA", powerType = 0, maxPower = 4500, race = "Human", faction = "Alliance" },
	DRUID = { name = "Druid", id = 11, power = "MANA", powerType = 0, maxPower = 4000, race = "NightElf", faction = "Alliance" },
}

-- options.class: a key of WoWAPI.classes (WARRIOR by default).
function WoWAPI.install(sb, options)
	sb.playerClass = options and options.class or "WARRIOR"
	sb.player = assert(WoWAPI.classes[sb.playerClass], "wowapi: unknown class " .. tostring(sb.playerClass))
	local idx, err = WoWAPI.index()
	if not idx then
		error("wowapi: cannot read the Blizzard UI source: " .. tostring(err), 2)
	end
	local env = sb.env
	local isHole = Sandbox.isHole

	wowLibraries(env)
	env.GetCurrentEnvironment = function()
		return env
	end

	-- hooksecurefunc replaces the global it hooks, as in game. Remember which,
	-- so a hooked Blizzard function does not count as a global the addon made.
	sb.hookedGlobals = {}
	local hook = env.hooksecurefunc
	env.hooksecurefunc = function(a, b, c)
		if type(a) == "string" then
			sb.hookedGlobals[a] = true
			if rawget(env, a) == nil then
				local _ = env[a]
			end
		end
		return hook(a, b, c)
	end

	-- Documented namespaces and global functions, typed.
	for ns, functions in pairs(idx.systems) do
		local target = env
		if ns ~= "" then
			target = rawget(env, ns)
			if type(target) ~= "table" or isHole(target) then
				target = {}
				rawset(env, ns, target)
			end
		end
		for name, doc in pairs(functions) do
			if rawget(target, name) == nil then
				rawset(target, name, typedFunction(idx, doc))
			end
		end
	end
	env.Enum = idx.Enum
	env.Constants = idx.Constants
	local function copy(v)
		if type(v) ~= "table" then
			return v
		end
		local out = {}
		for k, x in pairs(v) do
			out[k] = copy(x)
		end
		return out
	end
	for k, v in pairs(idx.constants) do
		if rawget(env, k) == nil then
			rawset(env, k, copy(v))
		end
	end

	-- Widget methods ------------------------------------------------------

	local typedMethods = {}
	for name, doc in pairs(idx.widgetMethods) do
		typedMethods[name] = typedFunction(idx, doc)
	end
	sb.widgetMethods = typedMethods
	sb.extraMethods = WoWAPI.widgetState(sb)

	-- Mixin methods start with a verb; UnitFrames is a list, UpdateButtons is not.
	local verbs = {}
	for v in ("Get Set Update Refresh Show Hide Clear Release Acquire Remove Add Reset Layout Init Initialize Enumerate On Apply Create Toggle Mark Evaluate Check Process Handle Register Unregister Hook"):gmatch("%a+") do
		verbs[v] = true
	end

	local function loose(frame)
		return rawget(frame, "__blizzard") or rawget(frame, "__template")
	end

	-- A child of a Blizzard or templated frame the harness does not model (a
	-- parentKey such as .NineSlice or .editBox, or a mixin method): a fake
	-- frame that can also be called as a method, doing nothing.
	local function ghost(frame, k)
		local child = Sandbox.newFrame(sb, "Frame", nil, frame)
		rawset(child, "__blizzard", true)
		rawset(child, "__ghost", tostring(rawget(frame, "__name") or rawget(frame, "__type")) .. "." .. tostring(k))
		getmetatable(child).__call = function() end
		rawset(frame, k, child)
		return child
	end
	sb.ghost = ghost

	-- On the addon's own plain frames, a key no widget has is nil, as in game.
	sb.frameIndex = function(frame, k)
		local m = sb.extraMethods[k]
		if m then
			return m
		end
		m = typedMethods[k]
		if m then
			return m
		end
		if loose(frame) and type(k) == "string" and not k:find("^__") then
			-- Pools and pin enumerators of Blizzard mixins: nothing in them.
			if k:find("^Enumerate") then
				return function()
					return function() end
				end
			end
			-- A lowercase plural (overlayFrames, memberUnitFrames) is a list the
			-- frame's Lua keeps: empty until something fills it.
			if k:find("^%l") and k:find("s$") or (k:find("Frames$") or k:find("Buttons$")) and not verbs[k:match("^%u%l+")] then
				local list = {}
				rawset(frame, k, list)
				return list
			end
			return ghost(frame, k)
		end
		return NIL
	end
	sb.frameIndexNil = NIL

	sb.onCreateFrame = function(frame, frameType, name, parent, template)
		if type(name) == "string" and name:find("%$[Pp]arent") then
			local parentName = parent and parent.GetName and parent:GetName() or ""
			local resolved = name:gsub("%$[Pp]arent", parentName)
			rawset(env, name, nil)
			rawset(frame, "__name", resolved)
			rawset(env, resolved, frame)
		end
		if template then
			rawset(frame, "__template", template)
			if template:find("Secure") or template:find("Protected") then
				rawset(frame, "IsProtected", function()
					return true, true
				end)
			end
		end
	end

	-- Named Blizzard frames, made when first used.
	local function blizzardFrame(name)
		local frame = Sandbox.newFrame(sb, idx.frames[name], name, rawget(env, "UIParent"))
		rawset(frame, "__blizzard", true)
		local fields = WoWAPI.blizzardFields[name]
		if type(fields) == "function" then
			fields(frame, sb)
		elseif fields then
			for k, v in pairs(fields) do
				rawset(frame, k, type(v) == "table" and env.CopyTable(v) or v)
			end
		end
		return frame
	end
	sb.blizzardFrame = blizzardFrame

	local colors = {}
	setmetatable(env, {
		__index = function(t, k)
			if type(k) ~= "string" then
				return nil
			end
			if idx.frames[k] then
				return blizzardFrame(k)
			end
			local caps = k:match("^[A-Z][A-Z0-9_]*$") ~= nil
			-- An ALL_CAPS global FrameXML computes from something the harness
			-- cannot evaluate is left nil rather than a hole a loop would trip on.
			if idx.known[k] and (not caps or idx.tableGlobals[k]) then
				local h = Sandbox.holeOf(k)
				rawset(t, k, h)
				return h
			end
			-- GlobalStrings are not in the exported source. One the client's own
			-- code reads (or WoWAPI.globalStrings names) is a string holding its
			-- own name; it is not stored, so it is no new global.
			if caps and (idx.capsUsed[k] or WoWAPI.globalStrings[k]) and not idx.known[k] then
				-- Colors such as DEBUFF_TYPE_MAGIC_COLOR come from the client's
				-- color table (C_UIColor) at load: white ColorMixin objects here.
				if (k:find("_COLOR$") or k:find("_COLOR_") and not k:find("CODE")) and env.CreateColor and not isHole(env.CreateColor) then
					colors[k] = colors[k] or env.CreateColor(1, 1, 1, 1)
					return colors[k]
				end
				return WoWAPI.globalStrings[k] or k
			end
			return nil
		end,
	})

	WoWAPI.curves(sb)

	for _, rel in ipairs(WoWAPI.blizzardHelpers) do
		local chunk, cerr = loadfile(idx.root .. "/" .. rel)
		if not chunk then
			error("wowapi: " .. tostring(cerr), 2)
		end
		setfenv(chunk, env)
		local ok, rerr = pcall(chunk)
		if not ok then
			error("wowapi: Blizzard helper " .. rel .. " failed: " .. tostring(rerr), 2)
		end
	end

	WoWAPI.installFakes(sb, idx)
end

-- ---------------------------------------------------------------------------
-- Curves (C_CurveUtil, LuaCurveObjectAPI): linear between the points added
-- ---------------------------------------------------------------------------

function WoWAPI.curves(sb)
	local env = sb.env
	local function newCurve(isColor)
		local points = {}
		local curve = {}
		local function sorted()
			table.sort(points, function(a, b)
				return a.x < b.x
			end)
		end
		function curve:AddPoint(x, y)
			points[#points + 1] = { x = x, y = y }
			sorted()
		end
		function curve:SetType(t)
			self.__type = t
		end
		function curve:GetType()
			return self.__type or 0
		end
		function curve:ClearPoints()
			points = {}
		end
		function curve:GetPointCount()
			return #points
		end
		function curve:HasSecretValues()
			return false
		end
		local function lerp(a, b, t)
			return a + (b - a) * t
		end
		function curve:Evaluate(x)
			if #points == 0 then
				return isColor and env.CreateColor(1, 1, 1, 1) or 0
			end
			local lo, hi = points[1], points[#points]
			for i = 1, #points - 1 do
				if x >= points[i].x and x <= points[i + 1].x then
					lo, hi = points[i], points[i + 1]
					break
				end
			end
			if x <= points[1].x then
				lo, hi = points[1], points[1]
			elseif x >= points[#points].x then
				lo, hi = points[#points], points[#points]
			end
			local t = hi.x == lo.x and 0 or (x - lo.x) / (hi.x - lo.x)
			if isColor then
				local a, b = lo.y, hi.y
				return env.CreateColor(lerp(a.r, b.r, t), lerp(a.g, b.g, t), lerp(a.b, b.b, t), lerp(a.a or 1, b.a or 1, t))
			end
			return lerp(lo.y, hi.y, t)
		end
		function curve:EvaluateUnpacked(x)
			return self:Evaluate(x):GetRGBA()
		end
		function curve:Copy()
			local c = newCurve(isColor)
			for _, p in ipairs(points) do
				c:AddPoint(p.x, p.y)
			end
			return c
		end
		return curve
	end
	env.C_CurveUtil.CreateCurve = function()
		return newCurve(false)
	end
	env.C_CurveUtil.CreateColorCurve = function()
		return newCurve(true)
	end
	-- Percent helpers evaluate the optional curve, as UnitHealthPercent does.
	local function percent(cur, max, curve)
		local p = (max and max > 0) and cur / max or 0
		return curve and curve.Evaluate and curve:Evaluate(p) or p
	end
	env.UnitHealthPercent = function(unit, _, curve)
		return percent(env.UnitHealth(unit), env.UnitHealthMax(unit), curve)
	end
	env.UnitHealthMissing = function(unit)
		return env.UnitHealthMax(unit) - env.UnitHealth(unit)
	end
	env.UnitPowerPercent = function(unit, powerType, _, curve)
		return percent(env.UnitPower(unit, powerType), env.UnitPowerMax(unit, powerType), curve)
	end
	env.UnitPowerMissing = function(unit, powerType)
		return env.UnitPowerMax(unit, powerType) - env.UnitPower(unit, powerType)
	end
end

-- ---------------------------------------------------------------------------
-- Widget state: methods whose results the addon computes with
-- ---------------------------------------------------------------------------

function WoWAPI.widgetState(sb)
	local M = {}
	local function child(self, key, kind)
		local c = rawget(self, key)
		if not c then
			c = Sandbox.newFrame(sb, kind or "Texture", nil, self)
			rawset(self, key, c)
		end
		return c
	end
	local function store(key, n)
		return function(self, ...)
			rawset(self, key, { n = select("#", ...), ... })
		end
	end
	local function fetch(key, ...)
		local defaults = { n = select("#", ...), ... }
		return function(self)
			local v = rawget(self, key) or defaults
			return unpack(v, 1, v.n)
		end
	end

	M.SetFont = function(self, font, size, flags)
		rawset(self, "__font", { n = 3, font, size, flags or "" })
		return true
	end
	M.GetFont = fetch("__font", "Fonts\\FRIZQT__.TTF", 12, "")
	M.SetFontObject = function(self, obj)
		rawset(self, "__fontObject", obj)
	end
	M.GetFontObject = function(self)
		return rawget(self, "__fontObject")
	end
	M.GetStringWidth = function(self)
		return #(tostring(rawget(self, "__text") or "")) * 6
	end
	M.GetUnboundedStringWidth = M.GetStringWidth
	M.GetStringHeight = function()
		return 12
	end
	M.GetLineHeight = M.GetStringHeight
	M.GetNumLines = function()
		return 1
	end
	M.SetTextScale = store("__textScale")
	M.GetTextScale = fetch("__textScale", 1)
	M.SetTextColor = store("__textColor")
	M.GetTextColor = fetch("__textColor", 1, 1, 1, 1)
	M.SetVertexColor = store("__vertexColor")
	M.GetVertexColor = fetch("__vertexColor", 1, 1, 1, 1)
	M.SetShadowColor = store("__shadowColor")
	M.GetShadowColor = fetch("__shadowColor", 0, 0, 0, 0)
	M.SetShadowOffset = store("__shadowOffset")
	M.GetShadowOffset = fetch("__shadowOffset", 0, 0)
	M.SetJustifyH = store("__justifyH")
	M.GetJustifyH = fetch("__justifyH", "CENTER")
	M.SetJustifyV = store("__justifyV")
	M.GetJustifyV = fetch("__justifyV", "MIDDLE")
	M.SetFormattedText = function(self, fmt, ...)
		rawset(self, "__text", string.format(fmt, ...))
	end

	M.SetTexture = function(self, tex)
		rawset(self, "__texture", tex)
		return true
	end
	M.GetTexture = function(self)
		return rawget(self, "__texture")
	end
	M.GetTextureFileID = function()
		return nil
	end
	M.SetAtlas = function(self, atlas)
		rawset(self, "__atlas", atlas)
		return true
	end
	M.GetAtlas = function(self)
		return rawget(self, "__atlas")
	end
	local keepTexCoord = store("__texCoord")
	-- Four numbers are left, right, top, bottom. The game always answers with the
	-- eight of the corners.
	M.SetTexCoord = function(self, ...)
		if select("#", ...) == 4 then
			local left, right, top, bottom = ...
			return keepTexCoord(self, left, top, left, bottom, right, top, right, bottom)
		end
		return keepTexCoord(self, ...)
	end
	M.GetTexCoord = fetch("__texCoord", 0, 0, 0, 1, 1, 0, 1, 1)
	M.SetColorTexture = function(self, ...)
		rawset(self, "__vertexColor", { n = 4, ... })
	end
	M.SetDesaturated = store("__desaturated")
	M.IsDesaturated = fetch("__desaturated", false)
	M.GetBlendMode = function()
		return "BLEND"
	end
	M.GetDrawLayer = function(self)
		return "ARTWORK", 0
	end

	M.SetMinMaxValues = store("__minmax")
	M.GetMinMaxValues = fetch("__minmax", 0, 1)
	M.SetValue = function(self, v)
		rawset(self, "__value", v)
	end
	M.GetValue = function(self)
		return rawget(self, "__value") or 0
	end
	M.SetStatusBarTexture = function(self, tex)
		child(self, "__statusTexture"):SetTexture(tex)
		return true
	end
	M.GetStatusBarTexture = function(self)
		return child(self, "__statusTexture")
	end
	M.SetStatusBarColor = store("__statusColor")
	M.GetStatusBarColor = fetch("__statusColor", 1, 1, 1, 1)
	M.GetOrientation = function()
		return "HORIZONTAL"
	end
	M.GetReverseFill = function()
		return false
	end
	M.GetValueStep = function()
		return 1
	end

	for _, part in ipairs({ "Normal", "Pushed", "Highlight", "Checked", "Disabled", "DisabledChecked" }) do
		local key = "__" .. part .. "Texture"
		M["Get" .. part .. "Texture"] = function(self)
			return child(self, key)
		end
		M["Set" .. part .. "Texture"] = function(self, tex)
			if type(tex) == "table" then
				rawset(self, key, tex)
			else
				child(self, key):SetTexture(tex)
			end
		end
		M["Set" .. part .. "Atlas"] = function(self, atlas)
			child(self, key):SetAtlas(atlas)
		end
	end
	-- A cooldown's countdown is a real font string, with its points and font.
	M.GetCountdownFontString = function(self)
		return child(self, "__countdownString", "FontString")
	end
	M.GetFontString = function(self)
		return child(self, "__fontString", "FontString")
	end
	M.SetFontString = function(self, fs)
		rawset(self, "__fontString", fs)
	end
	M.SetText = function(self, text)
		rawset(self, "__text", text)
		local fs = rawget(self, "__fontString")
		if fs then
			rawset(fs, "__text", text)
		end
	end
	M.GetTextWidth = M.GetStringWidth
	M.GetTextHeight = M.GetStringHeight
	M.SetChecked = store("__checked")
	M.GetChecked = fetch("__checked", false)
	M.IsEnabled = function(self)
		return rawget(self, "__disabled") ~= true
	end
	M.Enable = function(self)
		rawset(self, "__disabled", false)
	end
	M.Disable = function(self)
		rawset(self, "__disabled", true)
	end
	M.SetEnabled = function(self, on)
		rawset(self, "__disabled", not on)
	end
	M.GetButtonState = function()
		return "NORMAL"
	end
	M.GetNumber = function()
		return 0
	end
	M.GetCursorPosition = function()
		return 0
	end
	M.GetMaxLetters = function()
		return 0
	end
	M.HasFocus = function()
		return false
	end

	M.SetAttribute = function(self, k, v)
		local attrs = rawget(self, "__attributes") or {}
		rawset(self, "__attributes", attrs)
		attrs[k] = v
		local fn = rawget(self, "__scripts").OnAttributeChanged
		if fn then
			fn(self, k, v)
		end
	end
	M.GetAttribute = function(self, k)
		local attrs = rawget(self, "__attributes")
		return attrs and attrs[k]
	end
	M.SetID = store("__id")
	M.GetID = fetch("__id", 0)
	M.SetFrameStrata = store("__strata")
	M.SetFrameLevel = store("__level")
	M.SetMovable = store("__movable")
	M.IsMovable = fetch("__movable", false)
	M.SetClampedToScreen = store("__clamped")
	M.IsClampedToScreen = fetch("__clamped", false)
	M.IsMouseEnabled = function()
		return false
	end
	M.IsMouseOver = function()
		return false
	end
	M.IsDragging = function()
		return false
	end
	M.IsRectValid = function()
		return true
	end
	M.IsAnchoringRestricted = function()
		return false
	end
	M.IsUserPlaced = function()
		return false
	end
	M.IsToplevel = function()
		return false
	end
	M.GetChildren = function() end
	M.GetRegions = function() end
	M.GetNumChildren = function()
		return 0
	end
	M.GetNumRegions = function()
		return 0
	end
	M.GetCenter = function(self)
		return 960, 540
	end
	M.GetLeft = function(self)
		return 960 - (rawget(self, "__w") or 0) / 2
	end
	M.GetRight = function(self)
		return 960 + (rawget(self, "__w") or 0) / 2
	end
	M.GetTop = function(self)
		return 540 + (rawget(self, "__h") or 0) / 2
	end
	M.GetBottom = function(self)
		return 540 - (rawget(self, "__h") or 0) / 2
	end
	M.GetRect = function(self)
		return M.GetLeft(self), M.GetBottom(self), rawget(self, "__w") or 0, rawget(self, "__h") or 0
	end
	M.GetScaledRect = M.GetRect
	M.GetBoundsRect = M.GetRect
	M.GetHitRectInsets = function()
		return 0, 0, 0, 0
	end
	M.GetClampRectInsets = M.GetHitRectInsets
	M.GetEffectiveAlpha = function(self)
		return rawget(self, "__alpha") or 1
	end
	M.GetDepth = function()
		return 0
	end
	M.GetDebugName = function(self)
		return rawget(self, "__name") or ""
	end

	-- Animation groups: Play does nothing, nothing is playing.
	M.IsPlaying = function()
		return false
	end
	M.GetDuration = function()
		return 0
	end
	M.GetProgress = function()
		return 0
	end
	M.GetLooping = function()
		return "NONE"
	end

	-- Cooldowns.
	M.GetCooldownTimes = function()
		return 0, 0
	end
	M.GetCooldownDuration = function()
		return 0
	end

	-- Scrolling and messages.
	M.GetNumMessages = function()
		return 0
	end
	M.GetVerticalScroll = function()
		return 0
	end
	M.GetHorizontalScroll = function()
		return 0
	end
	M.GetVerticalScrollRange = function()
		return 0
	end
	M.GetHorizontalScrollRange = function()
		return 0
	end
	M.GetScrollChild = function(self)
		return rawget(self, "__scrollChild")
	end
	M.SetScrollChild = function(self, c)
		rawset(self, "__scrollChild", c)
	end
	M.GetTimeVisible = function()
		return 120
	end
	M.GetFading = function()
		return true
	end
	M.GetMaxLines = function()
		return 128
	end
	M.GetInsertMode = function()
		return "BOTTOM"
	end

	-- Tooltips own no lines until something sets them.
	M.NumLines = function()
		return 0
	end
	M.GetOwner = function(self)
		return rawget(self, "__owner")
	end
	M.SetOwner = function(self, owner)
		rawset(self, "__owner", owner)
	end
	M.IsOwned = function(self, owner)
		return rawget(self, "__owner") == owner
	end
	M.GetUnit = function() end
	M.GetItem = function() end
	M.GetSpell = function() end
	return M
end

-- ---------------------------------------------------------------------------
-- Hand-written fakes: the state of the world
-- ---------------------------------------------------------------------------

function WoWAPI.installFakes(sb, idx)
	local env = sb.env
	local isHole = Sandbox.isHole

	-- Files: the client knows its own art and the addon's files that exist.
	local function knownFile(path)
		if type(path) == "number" then
			return true
		end
		if type(path) ~= "string" then
			return false
		end
		local rel = path:gsub("/", "\\"):match("^[Ii]nterface\\[Aa]dd[Oo]ns\\KkthnxUI\\(.+)$")
		if not rel then
			return true
		end
		rel = rel:gsub("\\", "/")
		for _, ext in ipairs({ "", ".tga", ".blp", ".TGA", ".BLP" }) do
			local fh = io.open(rel .. ext, "rb")
			if fh then
				fh:close()
				return true
			end
		end
		return false
	end
	env.C_UIFileAsset.IsKnownFile = knownFile
	WoWAPI.knownFile = knownFile

	-- Atlases: the atlas table is client data, not in the exported source, so
	-- any named atlas exists (TextureUtilsDocumentation AtlasInfo shape).
	env.C_Texture.GetAtlasInfo = function(atlas)
		if type(atlas) ~= "string" or atlas == "" then
			return nil
		end
		return {
			elementName = atlas, width = 64, height = 64, rawSize = { x = 64, y = 64 },
			leftTexCoord = 0, rightTexCoord = 1, topTexCoord = 0, bottomTexCoord = 1,
			tilesHorizontally = false, tilesVertically = false, file = 1, filename = "Interface\\Atlas",
		}
	end

	-- CVars: one store behind GetCVar, C_CVar and SetCVar. Unset ones read "0".
	local cvars = {
		uiScale = "1", useUiScale = "0", nameplateMaxDistance = "41", cameraDistanceMaxZoomFactor = "1.9",
		chatStyle = "im", whisperMode = "inline", Sound_EnableAllSound = "1", autoLootDefault = "0",
	}
	sb.cvars = cvars
	local function getCVar(name)
		return cvars[name] or "0"
	end
	local function getCVarBool(name)
		local v = cvars[name]
		return v ~= nil and v ~= "0" and v ~= "" and v ~= "false"
	end
	local function setCVar(name, value)
		cvars[name] = tostring(value)
		return true
	end
	env.GetCVar, env.GetCVarBool, env.SetCVar = getCVar, getCVarBool, setCVar
	env.GetCVarDefault = getCVar
	env.C_CVar.GetCVar, env.C_CVar.GetCVarBool, env.C_CVar.SetCVar = getCVar, getCVarBool, setCVar
	env.C_CVar.GetCVarDefault = getCVar

	-- The player: level 60 of sb.player's class, full health, full mana or
	-- energy and no rage, solo.
	local me = sb.player
	local classToken = sb.playerClass
	env.UnitClass = function(unit)
		if unit == "player" then
			return me.name, classToken, me.id
		end
	end
	env.UnitRace = function(unit)
		if unit == "player" then
			return me.race, me.race, 1
		end
	end
	env.UnitFactionGroup = function(unit)
		if unit == "player" then
			return me.faction, me.faction
		end
	end
	local function isPlayer(unit)
		return unit == "player"
	end
	env.UnitExists = function(unit)
		return unit == "player"
	end
	env.UnitIsUnit = function(a, b)
		return a == b and a ~= nil
	end
	env.UnitIsPlayer = isPlayer
	env.UnitPlayerControlled = isPlayer
	env.UnitIsConnected = isPlayer
	env.UnitIsVisible = isPlayer
	env.UnitInRange = function()
		return false, false
	end
	env.UnitIsDeadOrGhost = function()
		return false
	end
	env.UnitHealth = function(unit)
		return isPlayer(unit) and 1000 or 0
	end
	env.UnitHealthMax = function(unit)
		return isPlayer(unit) and 1000 or 0
	end
	env.UnitPowerType = function()
		return me.powerType, me.power, nil, nil, nil
	end
	env.UnitPower = function(unit, powerType)
		if not isPlayer(unit) or powerType and powerType ~= me.powerType then
			return 0
		end
		return me.power0 or me.maxPower
	end
	env.UnitPowerMax = function(unit, powerType)
		if not isPlayer(unit) or powerType and powerType ~= me.powerType then
			return 0
		end
		return me.maxPower
	end
	env.UnitXP = function()
		return 0
	end
	-- Not 0: the addon divides by it.
	env.UnitXPMax = function()
		return 1
	end
	env.GetXPExhaustion = function()
		return nil
	end
	env.UnitClassBase = function(unit)
		if isPlayer(unit) then
			return classToken, me.id
		end
	end
	env.UnitSex = function()
		return 2
	end
	env.UnitEffectiveLevel = env.UnitLevel
	env.GetMaxPlayerLevel = function()
		return 60
	end
	env.GetMaxLevelForPlayerExpansion = env.GetMaxPlayerLevel
	env.GetNumGroupMembers = function()
		return 0
	end
	env.GetNumSubgroupMembers = env.GetNumGroupMembers
	env.IsInGroup = function()
		return false
	end
	env.IsInRaid = env.IsInGroup
	env.IsInInstance = function()
		return false, "none"
	end
	env.GetInstanceInfo = function()
		return "Eastern Kingdoms", "none", 0, "", 0, 0, false, 0, 0, nil
	end
	env.GetNumShapeshiftForms = function()
		return 0
	end
	env.GetNumArenaOpponentSpecs = function()
		return 0
	end
	env.GetInventoryItemCount = function()
		return 0
	end
	env.UnitWatchRegistered = function()
		return false
	end
	env.IsWatchingHonorAsXP = function()
		return false
	end
	env.GameRulesUtil = env.GameRulesUtil or {}
	if isHole(env.GameRulesUtil) then
		env.GameRulesUtil = {}
	end
	env.GameRulesUtil.IsPlayerAtEffectiveMaxLevel = function()
		return true
	end
	env.InputUtil = { IsGamepadUIEnabled = function()
		return false
	end }

	-- Bindings: none are set. GetBindingText shows a key as itself.
	env.GetBindingKey = function() end
	env.GetBindingText = function(key)
		return key or ""
	end
	env.GetBindingAction = function()
		return ""
	end
	env.GetNumBindings = function()
		return 0
	end

	-- Nobody is casting. The documented returns are not nilable, so the typed
	-- fake would claim a cast of "" that started and ends at 0.
	env.UnitCastingInfo = function() end
	env.UnitChannelInfo = function() end
	env.GetNetStats = function()
		return 0, 0, 40, 40
	end
	env.GetActiveLootRollIDs = function()
		return {}
	end

	-- Chat: ChatFrame1 is the default frame. Lines it is handed are kept in
	-- sb.chat so a test can count what the addon printed.
	local chat1 = env.ChatFrame1
	sb.chat = {}
	rawset(chat1, "AddMessage", function(_, text)
		sb.chat[#sb.chat + 1] = tostring(text)
	end)
	env.DEFAULT_CHAT_FRAME = chat1
	env.SELECTED_DOCK_FRAME = chat1
	env.SELECTED_CHAT_FRAME = chat1
end

return WoWAPI
