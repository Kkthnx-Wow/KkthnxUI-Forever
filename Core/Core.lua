--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Core/Core.lua
	Purpose:
		The Core module. Owns first login setup: applies the UI scale, refreshes
		pixel math on resolution changes, prints the welcome line, and registers
		the /kk slash command that opens the config GUI.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:NewModule("Core")

function Module:OnEnable()
	-- ActionButtonUseKeyDown is left to the player. The action bar KeyDown option
	-- ("Default" follows this setting) sets our own buttons per button instead.

	K:SetupUIScale()
	K.RefreshBorderColors()
	K.SetupBlizzardFonts(self)

	-- Recompute pixel math when the screen scale or resolution changes. The
	-- screen size is read (and a zero size ignored) inside SetupUIScale.
	local function Rescale()
		K:SetupUIScale()
	end
	self:RegisterEvent("UI_SCALE_CHANGED", Rescale)
	self:RegisterEvent("DISPLAY_SIZE_CHANGED", Rescale)

	if C.General.WelcomeMessage then
		K.Print(L["Version %s (build %s) loaded. Type %s for options."], K.Version, K.Build, K.ColorText("accent", "/kk"))
	end
end

-- ---------------------------------------------------------------------------
-- Slash commands
-- ---------------------------------------------------------------------------

-- Typed out of habit to open the options, so they open the window rather than
-- search it.
local OPEN_WORDS = { config = true, options = true, gui = true, settings = true }

-- What /kk help lists.
local HELP = {
	{ "/kk", L["Open the options"] },
	{ "/kk <text>", L["Open a page of the options or search them"] },
	{ "/kk move", L["Move frames"] },
	{ "/kk bind", L["Set key bindings on the action bars"] },
	{ "/kk bank", L["See your bank and other characters' items"] },
	{ "/kk chat", L["Set up the chat windows"] },
	{ "/kk install", L["Run Setup"] },
	{ "/kk rares", L["Show the rares you have seen"] },
	{ "/kk deaths", L["Show the death log"] },
	{ "/kk whispers", L["Show hidden whispers"] },
	{ "/kk buffs", L["List your buffs with their IDs"] },
	{ "/kk resetpos", L["Put every frame back in its default place"] },
	{ "/kk rl", L["Reload the UI"] },
}

SLASH_KKTHNXUI1 = "/kk"
SLASH_KKTHNXUI2 = "/kkthnxui"
SlashCmdList.KKTHNXUI = function(msg)
	-- Map pin captures carry a name, so they are read before the spaces go.
	local word, rest = (msg or ""):match("^%s*(%S+)%s*(.-)%s*$")
	word = word and word:lower()
	if word == "rares" then
		local qol = K:GetModule("QoL", true)
		if qol and qol.RareCommand then
			qol:RareCommand(rest and rest:lower() or "")
		end
		return
	end
	if word == "mappin" or word == "mappins" then
		local map = K:GetModule("WorldMap", true)
		if map and word == "mappin" and map.CaptureMapPin then
			map:CaptureMapPin(rest)
		elseif map and map.ExportMapPins then
			map:ExportMapPins()
		end
		return
	end

	if word == "help" or word == "?" then
		-- The addon's name once, on the first line.
		K.Print(L["Commands"])
		for _, line in ipairs(HELP) do
			print(K.ColorText("accent", line[1]) .. "  " .. line[2])
		end
		return
	end

	if word == "bank" then
		local bags = K:GetModule("Bags", true)
		if bags and bags.ToggleViewer and C.Bags.Enable then
			bags:ToggleViewer()
		else
			K.Print(L["Turn on Enable Bags first."])
		end
		return
	end

	if word == "whispers" then
		local qol = K:GetModule("QoL", true)
		if qol and qol.ShowHiddenWhispers then
			qol:ShowHiddenWhispers()
		end
		return
	end

	if word == "deaths" or word == "deathlog" then
		if K.ToggleDeathLog then
			K.ToggleDeathLog()
		end
		return
	end

	if word == "note" then
		if K.PlayerNotes then
			K.PlayerNotes:Command(rest)
		end
		return
	end

	msg = (msg or ""):lower():gsub("%s+", "")

	if msg == "reset" then
		-- One typed word would wipe the whole profile and its frame positions, so
		-- ask first, then offer the reload that puts the defaults in place.
		K.Confirm(L["Put every setting of the active profile back to its default?"], function()
			K:ResetProfile()
			K.Confirm(L["Reload the UI now to apply this?"], ReloadUI)
		end)
		return
	elseif msg == "rl" or msg == "reload" then
		ReloadUI()
		return
	elseif msg == "move" or msg == "unlock" then
		K.ToggleMovers()
		return
	elseif msg == "bind" or msg == "kb" then
		local bars = K:GetModule("ActionBars", true)
		if bars and bars.ToggleBindMode then
			bars:ToggleBindMode()
		end
		return
	elseif msg == "resetpos" then
		K.Confirm(L["Put every frame back in its default place? This affects every character that uses this profile."], K.ResetMovers)
		return
	elseif msg == "install" then
		if K.OpenInstaller then
			K.OpenInstaller()
		end
		return
	elseif msg == "installinfo" or msg == "installreset" then
		local installer = K:GetModule("Installer", true)
		if installer and installer.Debug then
			installer:Debug(msg == "installreset")
		end
		return
	elseif msg == "chat" then
		if K.InstallChat then
			K.InstallChat()
		end
		return
	elseif msg == "test" or msg == "testparty" or msg == "testraid" or msg == "testbigraid" then
		-- Spaces are gone by here, so "test raid" arrives as "testraid".
		local uf = K:GetModule("UnitFrames", true)
		if uf and uf.ToggleTest then
			uf:ToggleTest(msg:match("^test(%a+)$"))
		end
		return
	elseif msg == "nptest" then
		local np = K:GetModule("Nameplates", true)
		if np and np.TogglePreview then
			np:TogglePreview()
		end
		return
	elseif msg == "questblock" then
		local automation = K:GetModule("Automation", true)
		if automation and automation.ToggleBlockedNPC then
			automation:ToggleBlockedNPC()
		end
		return
	elseif msg == "flighttest" or msg == "flights" then
		local qol = K:GetModule("QoL", true)
		if qol and msg == "flighttest" and qol.ToggleFlightTest then
			qol:ToggleFlightTest()
		elseif qol and qol.ExportFlightTimes then
			qol:ExportFlightTimes()
		end
		return
	elseif msg == "swingtest" then
		local swing = K:GetModule("SwingTimer", true)
		if swing and swing.ToggleTest then
			swing:ToggleTest()
		end
		return
	elseif msg == "rangecal" then
		local range = K:GetModule("RangeDisplay", true)
		if range and range.ToggleCalibration then
			range:ToggleCalibration()
		end
		return
	elseif msg == "rangeinfo" then
		local range = K:GetModule("RangeDisplay", true)
		if range and range.PrintRangeInfo then
			range:PrintRangeInfo()
		end
		return
	elseif msg == "proctest" then
		local bars = K:GetModule("ActionBars", true)
		if bars and bars.ToggleProcTest then
			bars:ToggleProcTest()
		end
		return
	elseif msg == "questtest" then
		local questButton = K:GetModule("QuestItemButton", true)
		if questButton and questButton.ToggleTest then
			questButton:ToggleTest()
		end
		return
	elseif msg == "afktest" then
		local afk = K:GetModule("AFKScreen", true)
		if afk and afk.ToggleTest then
			afk:ToggleTest()
		end
		return
	elseif msg == "buffs" then
		local qol = K:GetModule("QoL", true)
		if qol and qol.PrintBuffs then
			qol:PrintBuffs()
		end
		return
	elseif msg == "auras" then
		local auras = K:GetModule("Auras", true)
		if auras and auras.ToggleTest then
			auras:ToggleTest()
		end
		return
	end

	-- Anything else is a page name or a search, so /kk castbar opens on the
	-- castbar settings.
	if word and not OPEN_WORDS[word] and K.GUI and K.GUI.OpenTo then
		local text = word .. (rest ~= "" and " " .. rest or "")
		if not K.GUI.OpenTo(text) then
			K.Print(L["No options match \"%s\"."], text)
		end
		return
	end

	if K.ToggleConfigGUI then
		K.ToggleConfigGUI()
	else
		K.Print(L["Config GUI is not available yet."])
	end
end
