--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Config/GUI/Profiles.lua
	Purpose:
		The Profiles page: create, switch, copy, delete, reset, import and export
		profiles, and pick one per talent group. Most actions ask for a reload.
-----------------------------------------------------------------------------]]

local K, L = KkthnxUI[1], KkthnxUI[3]

local GUI = K.GUI

local format = string.format
local strtrim = strtrim

local MakeButton = K.CreateButton

GUI.CustomPanels = GUI.CustomPanels or {}

-- A reset or copy swaps the stored profile while the live settings stay as they
-- were, so a declined reload still leaves the footer asking for one. A switch
-- is tracked apart, so picking the active profile again clears it.
local function SetProfileFlag(key, on)
	local flags = GUI.pendingReload
	if on and not flags[key] then
		flags[key] = true
		GUI.pendingCount = GUI.pendingCount + 1
	elseif not on and flags[key] then
		flags[key] = nil
		GUI.pendingCount = GUI.pendingCount - 1
	end
end

-- Whether this character loads another profile on the next reload. The footer is
-- kept in step with that.
local function SyncSwitchFlag()
	local switched = K:GetPendingProfileName() ~= K:GetActiveProfileName()
	SetProfileFlag("profileSwitch", switched)
	GUI.MarkReload()
	return switched
end

local function AskReload(isSwitch)
	if isSwitch then
		if not SyncSwitchFlag() then
			return
		end
	else
		SetProfileFlag("profileEdit", true)
		GUI.MarkReload()
	end
	K.Confirm(L["Reload the UI now to apply this?"], ReloadUI)
end

function GUI.CustomPanels.Profiles(parent)
	local current = parent:CreateFontString(nil, "OVERLAY")
	K.SetFont(current, 12)
	current:SetPoint("TOPLEFT", 12, -8)

	local listHolder = CreateFrame("Frame", nil, parent)
	listHolder:SetPoint("TOPLEFT", current, "BOTTOMLEFT", 0, -12)
	listHolder:SetSize(450, 10)
	-- Rows are reused, so a refresh leaves no hidden frames behind.
	local rows = {}

	local Refresh, UpdateGroups

	local function AcquireRow(index)
		local row = rows[index]
		if row then
			return row
		end
		row = CreateFrame("Frame", nil, listHolder)
		row:SetSize(450, 28)
		K.CreateBackground(row, K.Colors.raised[1], K.Colors.raised[2], K.Colors.raised[3], 0.5)
		K.CreateBorder(row)

		local label = row:CreateFontString(nil, "OVERLAY")
		K.SetFont(label, 12)
		label:SetPoint("LEFT", 6, 0)
		label:SetJustifyH("LEFT")
		label:SetWordWrap(false)
		row.Label = label
		row:EnableMouse(true)
		row:SetScript("OnEnter", function(self)
			if self.Label:IsTruncated() then
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				GameTooltip:SetText(self.name, 1, 1, 1)
				GameTooltip:Show()
			end
		end)
		row:SetScript("OnLeave", GameTooltip_Hide)

		local del = MakeButton(row, L["Delete"], 60)
		del:SetPoint("RIGHT", -6, 0)
		del:SetScript("OnClick", function()
			local name = row.name
			K.Confirm(format(L["Delete the profile %s?"], name), function()
				if K:DeleteProfile(name) then
					-- Deleting the profile picked for the next reload points this
					-- character back at the one it runs, so nothing is pending.
					SyncSwitchFlag()
					Refresh()
				else
					K.Print(L["Cannot delete the active profile."])
				end
			end)
		end)
		row.Delete = del

		local export = MakeButton(row, L["Export"], 60)
		export:SetPoint("RIGHT", del, "LEFT", -6, 0)
		export:SetScript("OnClick", function()
			local name = row.name
			local str, err = K:ExportProfile(name)
			if str then
				K.ShowCopyText(format(L["Export %s"], name), str)
			else
				K.Print(L[err])
			end
		end)

		local copy = MakeButton(row, L["Copy"], 60)
		copy:SetPoint("RIGHT", export, "LEFT", -6, 0)
		copy:SetScript("OnClick", function()
			local name = row.name
			K.Confirm(format(L["Replace the active profile with a copy of %s?"], name), function()
				if K:CopyProfile(name) then
					Refresh()
					AskReload()
				end
			end)
		end)
		row.Copy = copy

		local use = MakeButton(row, L["Use"], 60)
		use:SetPoint("RIGHT", copy, "LEFT", -6, 0)
		use:SetScript("OnClick", function()
			K:SetProfile(row.name)
			Refresh()
			AskReload(true)
		end)
		row.Use = use
		-- Up to the buttons, which are wider in some languages.
		label:SetPoint("RIGHT", use, "LEFT", -6, 0)

		rows[index] = row
		return row
	end

	Refresh = function()
		local active = K:GetActiveProfileName()
		local pending = K:GetPendingProfileName()
		local text = format(L["Active profile %s"], K.ColorText("accent", active))
		if pending ~= active then
			text = text .. "   " .. format(L["Switches to %s after a reload"], K.ColorText("accent", pending))
		end
		current:SetText(text)

		local names = K:ListProfiles()
		table.sort(names)

		local y = 0
		for index, name in ipairs(names) do
			local row = AcquireRow(index)
			row.name = name
			row:ClearAllPoints()
			row:SetPoint("TOPLEFT", 0, y)
			-- 28 tall rows, 6 apart.
			y = y - 34
			row.Label:SetText(name)
			row.Delete:SetEnabled(name ~= active)
			row.Copy:SetEnabled(name ~= active)
			row.Use:SetEnabled(name ~= pending)
			row:Show()
		end
		for index = #names + 1, #rows do
			rows[index]:Hide()
		end
		listHolder:SetHeight(-y + 4)
		local count = K.NumTalentGroups()
		parent:SetHeight(250 - y + (count > 1 and count * 28 + 12 or 0))
		UpdateGroups()
	end

	local createLabel = parent:CreateFontString(nil, "OVERLAY")
	K.SetFont(createLabel, 12)
	createLabel:SetPoint("TOPLEFT", listHolder, "BOTTOMLEFT", 0, -18)
	createLabel:SetText(L["New profile name"])

	local edit = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
	edit:SetSize(200, 22)
	edit:SetPoint("TOPLEFT", createLabel, "BOTTOMLEFT", 0, -6)
	edit:SetAutoFocus(false)
	edit:SetMaxLetters(32)
	K.SkinEditBox(edit)

	local create = MakeButton(parent, L["Create"], 90)
	create:SetPoint("LEFT", edit, "RIGHT", 6, 0)

	-- Problems show beside the box, because chat sits behind the window.
	local createStatus = parent:CreateFontString(nil, "OVERLAY")
	K.SetFont(createStatus, 11)
	createStatus:SetTextColor(K.Colors.warning[1], K.Colors.warning[2], K.Colors.warning[3])
	createStatus:SetPoint("LEFT", create, "RIGHT", 12, 0)

	local function Create()
		local name = strtrim(edit:GetText())
		if name == "" then
			createStatus:SetText(L["Type a name first."])
		elseif K:CreateProfile(name) then
			createStatus:SetText("")
			edit:SetText("")
			edit:ClearFocus()
			Refresh()
		else
			createStatus:SetText(L["That name is already used."])
		end
	end
	create:SetScript("OnClick", Create)
	edit:SetScript("OnEnterPressed", Create)
	edit:HookScript("OnTextChanged", function()
		createStatus:SetText("")
	end)

	-- The pasted text is checked first, so a bad one is reported before any name is
	-- asked for. A name that is taken asks again instead of dropping the text.
	local function AskName(text, question, default)
		K.Prompt(question, default, function(name)
			name = strtrim(name or "")
			if name == "" then
				AskName(text, L["Type a name for the imported profile."], name)
				return
			elseif K:ProfileExists(name) then
				AskName(text, L["That name is already used. Pick another name for the imported profile."], name)
				return
			end
			local imported, err = K:ImportProfile(text, name)
			if imported then
				K.Print(L["Profile imported. Press Use on it to switch."])
				Refresh()
			else
				K.Print(L[err])
			end
		end)
	end

	local import = MakeButton(parent, L["Import Profile"], 180)
	import:SetPoint("TOPLEFT", edit, "BOTTOMLEFT", 0, -18)
	import:SetScript("OnClick", function()
		K.ShowImportBox(L["Import Profile"], function(text)
			local ok, err = K:CheckProfileString(text)
			if not ok then
				-- Returning a message shows it in the import window, which stays
				-- open with the pasted text.
				return L[err]
			end
			AskName(text, L["Name for the imported profile"], L["Imported"])
		end)
	end)

	local reset = MakeButton(parent, L["Reset Active Profile"], 180)
	reset:SetPoint("TOPLEFT", import, "BOTTOMLEFT", 0, -6)
	reset:SetScript("OnClick", function()
		K.Confirm(L["Put every setting of the active profile back to its default?"], function()
			K:ResetProfile()
			Refresh()
			AskReload()
		end)
	end)

	local groupTitle = parent:CreateFontString(nil, "OVERLAY")
	K.SetFont(groupTitle, 12)
	groupTitle:SetPoint("TOPLEFT", reset, "BOTTOMLEFT", 0, -24)
	groupTitle:SetText(L["Profile per talent group"])

	local groupNote = parent:CreateFontString(nil, "OVERLAY")
	K.SetFont(groupNote, 11)
	groupNote:SetTextColor(K.Colors.muted[1], K.Colors.muted[2], K.Colors.muted[3])
	groupNote:SetPoint("TOPLEFT", groupTitle, "BOTTOMLEFT", 0, -6)
	groupNote:SetWidth(450)
	groupNote:SetJustifyH("LEFT")

	local groups = {}
	local function OpenGroupMenu(button)
		if not (MenuUtil and MenuUtil.CreateContextMenu) or K.MenuBlocked() then
			return
		end
		local group = button.group
		MenuUtil.CreateContextMenu(button, function(_, root)
			root:SetScrollMode(480)
			local function Choice(label, name)
				root:CreateRadio(label, function()
					return K:GetSpecProfile(group) == name
				end, function()
					K:SetSpecProfile(group, name)
					SyncSwitchFlag()
					Refresh()
				end)
			end
			Choice(L["No profile of its own"], nil)
			local names = K:ListProfiles()
			table.sort(names)
			for _, name in ipairs(names) do
				Choice(name, name)
			end
		end)
	end

	UpdateGroups = function()
		local count = K.NumTalentGroups()
		groupNote:SetText(count > 1 and L["When you change talents, the UI offers to reload with that group's profile."] or L["This character has only one talent group."])
		for group = 1, count > 1 and count or 0 do
			local row = groups[group]
			if not row then
				row = { Label = parent:CreateFontString(nil, "OVERLAY"), Button = MakeButton(parent, "", 220) }
				K.SetFont(row.Label, 12)
				row.Button.group = group
				row.Button:SetPoint("TOPLEFT", groupNote, "BOTTOMLEFT", 200, -12 - (group - 1) * 28)
				row.Label:SetPoint("LEFT", row.Button, "LEFT", -200, 0)
				row.Label:SetWidth(194)
				row.Label:SetJustifyH("LEFT")
				row.Button:SetScript("OnClick", OpenGroupMenu)
				-- A long name ends in dots, with the whole of it in the tooltip.
				local text = row.Button:GetFontString()
				text:SetWidth(208)
				text:SetWordWrap(false)
				row.Button:HookScript("OnEnter", function(self)
					if text:IsTruncated() then
						GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
						GameTooltip:SetText(self:GetText(), 1, 1, 1)
						GameTooltip:Show()
					end
				end)
				row.Button:HookScript("OnLeave", GameTooltip_Hide)
				groups[group] = row
			end
			local isActive = group == K.ActiveTalentGroup()
			row.Label:SetText(format(isActive and L["Talent group %d (active)"] or L["Talent group %d"], group))
			row.Button:SetText(K:GetSpecProfile(group) or L["No profile of its own"])
		end
	end

	Refresh()
	-- The talents may have changed since the page was last open.
	parent.KKUI_Refresh = Refresh
	K:GetModule("SpecProfiles"):RegisterEvent("ACTIVE_TALENT_GROUP_CHANGED", function()
		if parent:IsVisible() then
			Refresh()
		end
	end)
end
