--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Config/GUI/Widgets.lua
	Purpose:
		The options widgets. Every control (check, slider, dropdown, color, button,
		header) is built from a control table and wired to a config path through
		K:SetConfig. Shared on K.GUI for the window and the schema.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local format = string.format
local type = type
local pairs = pairs
local ipairs = ipairs
local tostring = tostring
local tremove = table.remove
local GetTime = GetTime

local ACCENT = K.Colors.accent

local GUI = {}
K.GUI = GUI

-- control -> function that redraws its widget from a value, for resets.
GUI.refreshers = {}

-- Settings that only take effect after a reload. The window gives each one a reload
-- icon beside the row, shown once the setting is changed.
GUI.reloadMarks = {}

-- Not every atlas is on every client, so art can fall back.
local function HasAtlas(name)
	return C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name) ~= nil
end
GUI.HasAtlas = HasAtlas

-- Row marks from the white UI icon sheet, so each takes the color of what it marks.
GUI.MARK_SIZE = 14
GUI.RELOAD_COLOR = K.Colors.warning
GUI.CHANGED_COLOR = K.Colors.warning

local function SetIcon(tex, name, size, color)
	K.Icon(tex, name)
	tex:SetSize(size, size)
	tex:SetVertexColor(color[1], color[2], color[3])
end
GUI.SetIcon = SetIcon

function GUI.SetReloadIcon(tex)
	SetIcon(tex, "reset", GUI.MARK_SIZE, GUI.RELOAD_COLOR)
end

function GUI.SetChangedIcon(tex)
	SetIcon(tex, "warning", GUI.MARK_SIZE, GUI.CHANGED_COLOR)
end

-- The reload icon inline in text: height, width, x and y offset, the sheet's size,
-- the cell's pixel bounds, then red, green and blue from 0 to 255.
function GUI.ReloadIconMarkup()
	local size, c = GUI.MARK_SIZE, GUI.RELOAD_COLOR
	local t = K.IconCoords.reset
	return format("|T%s:%d:%d:0:0:256:256:%d:%d:%d:%d:%d:%d:%d|t", C.Media.Textures.UIIcons, size, size, t[1] * 256, t[2] * 256, t[3] * 256, t[4] * 256, c[1] * 255, c[2] * 255, c[3] * 255)
end
GUI.pendingReload = {}
GUI.pendingCount = 0

-- The value each reload setting had when this session started, taken before its
-- first change. Setting it back clears the reload mark.
GUI.loadedValues = {}

function GUI.RememberLoaded(control)
	if not (control.reload and control.path) or GUI.loadedValues[control] then
		return
	end
	local value = GUI.GetValue(control.path)
	GUI.loadedValues[control] = { value = type(value) == "table" and K.DeepCopy(value) or value }
end

local function PlaceMarks(control)
	local holder = GUI.controlWidgets and GUI.controlWidgets[control]
	if holder and holder.widget and GUI.PlaceRowMarks then
		GUI.PlaceRowMarks(holder.widget)
	end
end

-- reload is true, or a test for a setting that applies live except at some values.
-- The test returns whether the value set now has to wait.
local function FlagOne(control)
	if not control.reload then
		return
	end
	local loaded = GUI.loadedValues[control]
	local settled = loaded and GUI.SameValue and GUI.SameValue(GUI.GetValue(control.path), loaded.value)
	if settled or (type(control.reload) == "function" and not control.reload()) then
		if GUI.pendingReload[control] then
			GUI.pendingReload[control] = nil
			GUI.pendingCount = GUI.pendingCount - 1
			local mark = GUI.reloadMarks[control]
			if mark then
				mark:Hide()
			end
			-- RefreshModified brings the changed dot back where it applies.
			PlaceMarks(control)
			if GUI.MarkReload then
				GUI.MarkReload()
			end
		end
		return
	end
	if not GUI.pendingReload[control] then
		GUI.pendingReload[control] = true
		GUI.pendingCount = GUI.pendingCount + 1
	end
	local mark = GUI.reloadMarks[control]
	if mark then
		mark:Show()
	end
	-- The reload icon stands in for the changed dot on the same spot.
	local dot = GUI.modifiedDots[control]
	if dot then
		dot:Hide()
	end
	PlaceMarks(control)
	if GUI.MarkReload then
		GUI.MarkReload()
	end
end

-- Two settings can decide together whether one has to wait, so the others with a
-- test are looked at again after each change.
function GUI.FlagReload(control)
	FlagOne(control)
	for other in pairs(GUI.pendingReload) do
		if other ~= control and type(other.reload) == "function" then
			FlagOne(other)
		end
	end
end

function GUI.GetValue(path)
	local node = C
	for i = 1, #path do
		node = node[path[i]]
		if node == nil then
			return nil
		end
	end
	return node
end

-- From the defaults table the live config was built from.
function GUI.GetDefault(path)
	local node = K.ConfigDefaults
	if not node then
		return nil
	end
	for i = 1, #path do
		node = node[path[i]]
		if node == nil then
			return nil
		end
	end
	return node
end

-- Copied before it reaches the live config, or editing a color would rewrite the
-- default.
local CopyDefault = K.DeepCopy

function GUI.DescribeValue(control, value)
	if value == nil then
		return nil
	end
	if type(value) == "boolean" then
		return value and L["On"] or L["Off"]
	end
	if type(value) == "table" then
		if control.kind == "color" and value[1] then
			return K.RGBToHex(value[1] or 0, value[2] or 0, value[3] or 0) .. L["this color"] .. "|r"
		end
		return nil
	end
	-- A list by its length, because the text itself can fill the screen.
	if control.kind == "list" then
		return format(L["%d entries"], GUI.CountEntries(value, control.entry))
	end
	-- Show the readable label for a dropdown rather than the stored value.
	if control.options then
		for _, opt in ipairs(control.options) do
			if opt.value == value then
				return tostring(opt.text)
			end
		end
	end
	if type(value) == "number" then
		return tostring(K.Round(value * 100) / 100)
	end
	return tostring(value)
end

-- The label and the own dependency of every setting, keyed by config path, so a
-- grayed row can say what to switch on. Built once from the schema.
local labelByPath, dependsByPath

-- The joined key of a path table. Schema paths never change, and the dependency
-- walk below runs for every grayable control on every change (each slider step
-- while dragging), so each path is joined once.
local pathKeys = setmetatable({}, { __mode = "k" })
local function PathKey(path)
	local key = pathKeys[path]
	if not key then
		key = table.concat(path, ".")
		pathKeys[path] = key
	end
	return key
end

local function IndexSchema()
	if labelByPath then
		return
	end
	labelByPath, dependsByPath = {}, {}
	local function Walk(node, depth)
		if type(node) ~= "table" or depth > 8 then
			return
		end
		if type(node.path) == "table" then
			local key = table.concat(node.path, ".")
			if type(node.label) == "string" then
				labelByPath[key] = labelByPath[key] or node.label
			end
			if type(node.dependsOn) == "table" then
				dependsByPath[key] = dependsByPath[key] or node.dependsOn
			end
		end
		for _, child in pairs(node) do
			if type(child) == "table" and child ~= node.path then
				Walk(child, depth + 1)
			end
		end
	end
	Walk(GUI.schema, 0)
end

local function DependencyLabel(path)
	IndexSchema()
	return labelByPath[PathKey(path)]
end

-- The setting that keeps this dependency from counting as on, or nil. A dependency
-- only counts while its own dependency is on, so Castbar Height grays with Enable
-- Nameplates even when Show Castbar is on. Returns the one furthest up the chain,
-- which has to be switched on first.
local function OffInChain(path)
	IndexSchema()
	local off
	local depth = 0
	while path and depth < 8 do
		if not GUI.GetValue(path) then
			off = path
		end
		path = dependsByPath[PathKey(path)]
		depth = depth + 1
	end
	return off
end
GUI.OffInChain = OffInChain

-- The window a control sits in. A side panel is a child of the options window but
-- stands beside it, so it counts as its own.
local function TopWindow(frame)
	local window = frame
	while not window.KKUI_SidePanel and window:GetParent() and window:GetParent() ~= UIParent do
		window = window:GetParent()
	end
	return window
end

-- Beside the window and level with the control, so the tooltip never covers other
-- controls. It goes left when the screen has no room on the right. Called after
-- Show, once the tooltip knows its width.
local function PlaceTooltip(owner)
	local window = TopWindow(owner)
	local winLeft, winRight = window:GetLeft(), window:GetRight()
	local left, right = owner:GetLeft(), owner:GetRight()
	if not (winLeft and winRight and left and right) then
		return
	end
	local scale = owner:GetEffectiveScale()
	local roomRight = UIParent:GetRight() * UIParent:GetEffectiveScale() - winRight * scale
	GameTooltip:ClearAllPoints()
	if roomRight >= GameTooltip:GetWidth() * GameTooltip:GetEffectiveScale() + 8 then
		GameTooltip:SetPoint("TOPLEFT", owner, "TOPRIGHT", winRight - right + 6, 0)
	else
		GameTooltip:SetPoint("TOPRIGHT", owner, "TOPLEFT", winLeft - left - 6, 0)
	end
end

-- parts lists the mouse-enabled pieces that cover the frame (a slider's track, a
-- dropdown's button). They take the mouse from it, so they get the same tooltip and
-- reset. refresh redraws the widget after a reset.
function GUI.AttachTooltip(frame, control, refresh, parts)
	local resettable = control.path ~= nil
	if not (control.tooltip or resettable) then
		return
	end

	if refresh and control.path then
		GUI.refreshers[control] = refresh
	end

	local function ShowTip()
		GameTooltip:SetOwner(frame, "ANCHOR_NONE")
		GameTooltip:SetText(control.label or "", 1, 1, 1)
		if control.tooltip then
			GameTooltip:AddLine(control.tooltip, K.Colors.silver[1], K.Colors.silver[2], K.Colors.silver[3], true)
		end
		if control.kind == "slider" or control.kind == "dropdown" then
			GameTooltip:AddLine(L["Shift + mouse wheel to change"], K.Colors.info[1], K.Colors.info[2], K.Colors.info[3], true)
		end
		if GUI.IsNew(control) then
			GameTooltip:AddLine(format(L["New in %s"], control.since), K.Colors.highlight[1], K.Colors.highlight[2], K.Colors.highlight[3])
		end
		if GUI.IsModified(control) then
			GameTooltip:AddLine(L["Changed from the default."], K.Colors.warning[1], K.Colors.warning[2], K.Colors.warning[3])
		end
		if control.reload then
			if GUI.pendingReload[control] then
				GameTooltip:AddLine(L["Changed. Reload to apply."], K.Colors.warning[1], K.Colors.warning[2], K.Colors.warning[3])
			elseif control.reload == true then
				GameTooltip:AddLine(L["Takes effect after a reload."], K.Colors.muted[1], K.Colors.muted[2], K.Colors.muted[3])
			end
		end
		local blocker = control.dependsOn and OffInChain(control.dependsOn)
		if blocker then
			local dependency = DependencyLabel(blocker)
			GameTooltip:AddLine(" ")
			GameTooltip:AddLine(dependency and format(L["Turn on %s first to use this."], dependency) or L["Another setting has to be on first."], K.Colors.warning[1], K.Colors.warning[2], K.Colors.warning[3], true)
		end
		if control.enabledWhen and not control.enabledWhen() and control.whenReason then
			GameTooltip:AddLine(" ")
			GameTooltip:AddLine(control.whenReason, K.Colors.warning[1], K.Colors.warning[2], K.Colors.warning[3], true)
		end
		if control.disabledWhen and GUI.GetValue(control.disabledWhen) then
			local managing = DependencyLabel(control.disabledWhen)
			GameTooltip:AddLine(" ")
			GameTooltip:AddLine(managing and format(L["Turn off %s to change this."], managing) or L["Another setting is managing this one."], K.Colors.warning[1], K.Colors.warning[2], K.Colors.warning[3], true)
		end
		if resettable then
			local shown = GUI.DescribeValue(control, GUI.GetDefault(control.path))
			GameTooltip:AddLine(" ")
			if shown then
				GameTooltip:AddLine(format(L["Right click to reset to default (%s)"], shown), 0.6, 0.8, 1, true)
			else
				GameTooltip:AddLine(L["Right click to reset to default"], K.Colors.info[1], K.Colors.info[2], K.Colors.info[3], true)
			end
		end
		GameTooltip:Show()
		PlaceTooltip(frame)
	end
	frame:HookScript("OnEnter", ShowTip)
	frame:HookScript("OnLeave", GameTooltip_Hide)
	for _, part in ipairs(parts or {}) do
		if part.SetMotionScriptsWhileDisabled then
			part:SetMotionScriptsWhileDisabled(true)
		end
		part:HookScript("OnEnter", ShowTip)
		part:HookScript("OnLeave", GameTooltip_Hide)
	end

	if not resettable then
		return
	end

	local function Reset(_, button)
		if button ~= "RightButton" then
			return
		end
		-- A grayed out control keeps its value.
		if frame.KKUI_Disabled then
			return
		end
		local default = GUI.GetDefault(control.path)
		if default == nil then
			return
		end
		GUI.ApplyChange(control, CopyDefault(default))
		if refresh then
			refresh(default)
		end
	end

	frame:EnableMouse(true)
	-- Only a Button has OnClick. Plain frames (the slider and dropdown holders)
	-- take the right-click through OnMouseUp.
	if frame.RegisterForClicks then
		frame:RegisterForClicks("AnyUp")
		frame:HookScript("OnClick", Reset)
	else
		frame:HookScript("OnMouseUp", Reset)
	end
	for _, part in ipairs(parts or {}) do
		part:HookScript("OnMouseUp", Reset)
	end
end

-- Undo

-- What the last changes replaced, newest last. Each step is a list of { control,
-- value }, so a page reset goes back in one press. Bounded, because a step can hold
-- copies of colors and lists.
local UNDO_MAX = 30
-- Seconds. Changes to one control this close together are one step, because a
-- slider drag or the color wheel applies on every move.
local UNDO_MERGE = 1
local undoSteps = {}
local lastControl, lastTime
local stepSerial = 0

local function Snapshot(control)
	local value = GUI.GetValue(control.path)
	return { control = control, value = type(value) == "table" and K.DeepCopy(value) or value }
end

local function PushUndo(step)
	undoSteps[#undoSteps + 1] = step
	if #undoSteps > UNDO_MAX then
		tremove(undoSteps, 1)
	end
end

local function RecordUndo(control)
	local now = GetTime()
	if control == lastControl and (control.kind == "slider" or control.kind == "color") and now - lastTime < UNDO_MERGE then
		lastTime = now
		return
	end
	lastControl, lastTime = control, now
	local step = { Snapshot(control) }
	stepSerial = stepSerial + 1
	step.serial = stepSerial
	PushUndo(step)
end

-- For the color picker, which can be canceled. BeginEdit starts a fresh step and
-- returns a marker, CancelEdit drops the steps made since.
function GUI.BeginEdit()
	lastControl = nil
	return stepSerial
end

-- The frame it happened on is kept, see the Undo button.
function GUI.CancelEdit(control, since)
	GUI.cancelledAt = GetTime()
	local step = undoSteps[#undoSteps]
	while step and step.serial and step.serial > since and step[1].control == control do
		tremove(undoSteps)
		step = undoSteps[#undoSteps]
	end
	lastControl = nil
end

-- Some settings can also be changed outside this window, such as Map Reveal on the
-- map itself.
function GUI.RefreshControls()
	for control, refresh in pairs(GUI.refreshers) do
		if control.path then
			refresh(GUI.GetValue(control.path))
		end
	end
	GUI.RefreshDependencies()
	GUI.RefreshModified()
end

-- The label of the setting the next undo puts back and how many settings that step
-- holds, or nil.
function GUI.NextUndo()
	local step = undoSteps[#undoSteps]
	if step then
		return step[1].control.label, #step
	end
end

function GUI.Undo()
	local step = tremove(undoSteps)
	if not step then
		return
	end
	lastControl = nil
	for _, entry in ipairs(step) do
		local control = entry.control
		K:SetConfig(control.path, entry.value)
		local refresh = GUI.refreshers[control]
		if refresh then
			refresh(entry.value)
		end
		-- An error in one module must not keep the rest of the step from going back.
		if control.apply then
			K.SafeCall(control.apply, GUI.GetValue(control.path))
		end
		GUI.FlagReload(control)
	end
	GUI.RefreshDependencies()
	GUI.RefreshModified()
	return step[1].control
end

-- A setting another one manages, before the reset and after it.
local function StaysManaged(control)
	local manager = control.disabledWhen
	return manager and GUI.GetValue(manager) and GUI.GetDefault(manager)
end

-- Flyout pages are reached through searchControls, so a page reset covers the
-- per-bar and per-unit settings too.
local function ResetControls(controls, count, step)
	for _, control in ipairs(controls or {}) do
		if control.path and not StaysManaged(control) then
			local default = GUI.GetDefault(control.path)
			-- Only settings that differ count, so a page at its defaults reports
			-- nothing and flags no reload.
			if default ~= nil and not GUI.SameValue(GUI.GetValue(control.path), default) then
				GUI.RememberLoaded(control)
				step[#step + 1] = Snapshot(control)
				K:SetConfig(control.path, CopyDefault(default))
				local refresh = GUI.refreshers[control]
				if refresh then
					refresh(default)
				end
				-- Refreshers only redraw, so the live setting is applied here,
				-- once.
				if control.apply then
					K.SafeCall(control.apply, GUI.GetValue(control.path))
				end
				GUI.FlagReload(control)
				count = count + 1
			end
		end
		count = ResetControls(control.searchControls, count, step)
	end
	return count
end

function GUI.ResetCategory(category)
	if not category then
		return 0
	end
	local step = {}
	local count = ResetControls(category.controls, 0, step)
	if count > 0 then
		lastControl = nil
		PushUndo(step)
		GUI.RefreshDependencies()
		GUI.RefreshModified()
	end
	return count
end

-- A value that is already set leaves nothing to undo.
function GUI.ApplyChange(control, value, noUndo)
	GUI.RememberLoaded(control)
	if not noUndo and not GUI.SameValue(GUI.GetValue(control.path), value) then
		RecordUndo(control)
	end
	K:SetConfig(control.path, value)
	if control.apply then
		-- An error in the module must not keep the window from showing the change.
		K.SafeCall(control.apply, value)
	end
	GUI.FlagReload(control)
	GUI.RefreshDependencies()
	GUI.RefreshModified()
end

-- Dependencies

-- Each builder attaches widget.KKUI_SetEnabled(enabled), so one refresh pass can
-- gray out every widget that should be.

GUI.dependents = {}

-- `dependsOn` grays a control while that setting is off, `disabledWhen` while that
-- setting is on, for a value another setting manages (the UI scale slider while
-- Auto UI Scale is on). `enabledWhen` is a test for anything else, with
-- `whenReason` as the tooltip line saying why.
function GUI.RegisterDependent(widget, control)
	if control.dependsOn or control.disabledWhen or control.enabledWhen then
		GUI.dependents[#GUI.dependents + 1] = { widget = widget, path = control.dependsOn, off = control.disabledWhen, when = control.enabledWhen }
	end
end

-- A padlock after the label of a setting that cannot be changed right now. Made on
-- first need, and kept at full strength while the row itself is faded.
function GUI.SetLockIcon(tex)
	SetIcon(tex, "lock", 14, K.Colors.muted)
end

function GUI.SetLocked(widget, locked)
	local lock = widget.KKUI_LockIcon
	if not lock then
		if not locked then
			return
		end
		lock = widget:CreateTexture(nil, "OVERLAY")
		GUI.SetLockIcon(lock)
		lock:SetIgnoreParentAlpha(true)
		lock:SetPoint("LEFT", widget.KKUI_LockAnchor or widget, "RIGHT", 6, 0)
		widget.KKUI_LockIcon = lock
	end
	lock:SetShown(locked)
	GUI.PlaceRowMarks(widget)
end

-- Everything that rides after a label, in one line: the padlock, the changed or
-- reload mark (they share a spot), then the NEW label. Each steps past the ones
-- before it, so run this whenever one of them shows or hides.
function GUI.PlaceRowMarks(widget)
	local anchor = widget.KKUI_LockAnchor
	if not anchor then
		return
	end
	local lock = widget.KKUI_LockIcon
	if lock and lock:IsShown() then
		anchor = lock
	end

	local reload, changed = widget.KKUI_ReloadMark, widget.KKUI_ChangedMark
	if reload then
		reload:ClearAllPoints()
		reload:SetPoint("LEFT", anchor, "RIGHT", 6, 0)
	end
	if changed then
		changed:ClearAllPoints()
		changed:SetPoint("LEFT", anchor, "RIGHT", 6, 0)
	end
	local mark = (reload and reload:IsShown() and reload) or (changed and changed:IsShown() and changed)

	local badge = widget.KKUI_NewBadge
	if badge then
		badge:ClearAllPoints()
		-- A slider keeps its value box at the end of the label row. When a long
		-- label leaves no room there, the tag goes under the bar.
		local box = widget.KKUI_BadgeBox
		if box then
			local room = widget:GetWidth() - box:GetWidth() - 8
			local used = widget.KKUI_LockAnchor:GetStringWidth() + 12 + badge:GetWidth()
			if lock and lock:IsShown() then
				used = used + 6 + lock:GetWidth()
			end
			if mark then
				used = used + 6 + mark:GetWidth()
			end
			if used > room then
				-- On the min and max number line, centered, so it stays off the
				-- setting below.
				badge:SetPoint("CENTER", widget.KKUI_BadgeBelow, "BOTTOM", 0, -8)
				return
			end
		end
		if mark then
			badge:SetPoint("LEFT", mark, "RIGHT", 12, 0)
		elseif anchor == lock then
			badge:SetPoint("LEFT", lock, "RIGHT", 12, 0)
		else
			badge:SetPoint("LEFT", anchor, "RIGHT", 12, 0)
		end
	end
end
GUI.PlaceNewBadge = GUI.PlaceRowMarks

function GUI.RefreshDependencies()
	for _, entry in ipairs(GUI.dependents) do
		if entry.widget.KKUI_SetEnabled then
			local enabled = true
			if entry.path then
				enabled = OffInChain(entry.path) == nil
			end
			if enabled and entry.off and GUI.GetValue(entry.off) then
				enabled = false
			end
			if enabled and entry.when and not entry.when() then
				enabled = false
			end
			-- Only a row whose state flipped is redrawn, because this runs on each
			-- slider step. A row not set yet (nil) always gets its first state.
			local widget = entry.widget
			if widget.KKUI_Disabled ~= not enabled then
				widget.KKUI_Disabled = not enabled
				widget.KKUI_SetEnabled(enabled)
				GUI.SetLocked(widget, not enabled)
			end
		end
	end
end

-- A small dot beside every setting that differs from its default.
GUI.modifiedDots = {}

function GUI.RefreshModified()
	for control, dot in pairs(GUI.modifiedDots) do
		local shown = GUI.IsModified(control) and not GUI.pendingReload[control]
		if dot:IsShown() ~= shown then
			dot:SetShown(shown)
			-- The row marks follow the label, so they are placed again.
			PlaceMarks(control)
		end
	end
end

local function SkinButton(button)
	K.CreateBackground(button, K.Colors.raised[1], K.Colors.raised[2], K.Colors.raised[3], 0.7)
	K.CreateBorder(button)
	K.AddBorderHover(button, ACCENT[1], ACCENT[2], ACCENT[3], 0.6)
	local fs = button:GetFontString()
	if fs then
		fs:SetTextColor(K.Colors.offWhite[1], K.Colors.offWhite[2], K.Colors.offWhite[3])
	end
end

-- Header and description

function GUI.CreateHeader(parent, control)
	local frame = CreateFrame("Frame", nil, parent)
	frame:SetSize(440, 24)

	local fs = frame:CreateFontString(nil, "OVERLAY")
	K.SetFont(fs, 14, "OUTLINE")
	fs:SetTextColor(ACCENT[1], ACCENT[2], ACCENT[3])
	fs:SetPoint("LEFT", frame, "LEFT", 0, 0)
	fs:SetText(control.label)

	local rule = frame:CreateTexture(nil, "ARTWORK")
	K.StyleLine(rule, ACCENT[1], ACCENT[2], ACCENT[3], 0.6)
	rule:SetPoint("LEFT", fs, "RIGHT", 6, -K.LINE_SPARE / 2)
	rule:SetPoint("RIGHT", frame, "RIGHT", -6, -K.LINE_SPARE / 2)

	frame.height = 28
	return frame
end

function GUI.CreateDescription(parent, control)
	local fs = parent:CreateFontString(nil, "OVERLAY")
	K.SetFont(fs, 11)
	fs:SetTextColor(K.Colors.muted[1], K.Colors.muted[2], K.Colors.muted[3])
	fs:SetWidth(440)
	fs:SetJustifyH("LEFT")
	fs:SetSpacing(3)
	fs:SetText(control.label)
	fs.height = (fs:GetStringHeight() or 12) + 8
	return fs
end

function GUI.CreateCheck(parent, control)
	local check = CreateFrame("CheckButton", nil, parent, "InterfaceOptionsCheckButtonTemplate")
	K.SkinCheckBox(check)

	check.Text:ClearAllPoints()
	check.Text:SetPoint("LEFT", check, "RIGHT", 6, 0)
	check.Text:SetText(control.label)
	K.SetFont(check.Text, 12)
	check.Text:SetTextColor(K.Colors.offWhite[1], K.Colors.offWhite[2], K.Colors.offWhite[3])
	-- Hovering or clicking the label works like the 16 pixel box.
	check:SetHitRectInsets(0, -(math.ceil(check.Text:GetStringWidth()) + 6), 0, 0)

	check:SetChecked(GUI.GetValue(control.path) and true or false)
	check:SetScript("OnClick", function(self, button)
		-- Right-click is the reset gesture, but the template flips the box on any
		-- button. Put it back and let the shared handler do the reset.
		if button == "RightButton" then
			self:SetChecked(GUI.GetValue(control.path) and true or false)
			return
		end
		GUI.ApplyChange(control, self:GetChecked() and true or false)
	end)
	GUI.AttachTooltip(check, control, function(value)
		check:SetChecked(value and true or false)
	end)

	check.KKUI_LockAnchor = check.Text
	check:SetMotionScriptsWhileDisabled(true)
	local glow = check:GetHighlightTexture()
	check.KKUI_SetEnabled = function(enabled)
		check:SetEnabled(enabled)
		if glow then
			glow:SetAlpha(enabled and 1 or 0)
		end
		local c = enabled and K.Colors.text or K.Colors.disabled
		check.Text:SetTextColor(c[1], c[2], c[3])
	end
	GUI.RegisterDependent(check, control)

	check.height = 30
	return check
end

function GUI.CreateSlider(parent, control)
	local holder = CreateFrame("Frame", nil, parent)
	holder:SetSize(260, 50)

	local label = holder:CreateFontString(nil, "OVERLAY")
	K.SetFont(label, 12)
	label:SetPoint("TOPLEFT")
	label:SetText(control.label)

	-- Built from scratch, so no Blizzard template art shows. Track is a sibling
	-- frame one level below the slider, so the thumb (a texture on the slider)
	-- draws above it.
	local slider = CreateFrame("Slider", nil, holder)
	slider:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -12)
	slider:SetPoint("RIGHT", holder, "RIGHT", 0, 0)
	slider:SetHeight(16)
	slider:SetOrientation("HORIZONTAL")
	slider:SetMinMaxValues(control.min, control.max)
	slider:SetValueStep(control.step)
	slider:SetObeyStepOnDrag(true)
	slider:SetHitRectInsets(0, 0, -8, -8)

	local track = CreateFrame("Frame", nil, holder)
	track:SetFrameLevel(math.max(0, slider:GetFrameLevel() - 1))
	track:SetPoint("LEFT", slider, "LEFT", 0, 0)
	track:SetPoint("RIGHT", slider, "RIGHT", 0, 0)
	track:SetHeight(6)
	K.CreateBackground(track, K.Colors.bg[1], K.Colors.bg[2], K.Colors.bg[3], 0.95)
	K.CreateBorder(track)
	local glow = K.AddBorderHover(track, ACCENT[1], ACCENT[2], ACCENT[3], 0.6, slider)
	glow:SetFrameLevel(track:GetFrameLevel())

	local thumb = slider:CreateTexture(nil, "OVERLAY")
	K.SetGripThumb(thumb)
	slider:SetThumbTexture(thumb)

	local function TintThumb(hover)
		local c = (slider:IsEnabled() == false and K.Colors.disabled) or (hover and K.Colors.text) or K.Colors.info
		thumb:SetVertexColor(c[1], c[2], c[3])
	end
	TintThumb(false)
	slider:HookScript("OnEnter", function()
		TintThumb(true)
	end)
	slider:HookScript("OnLeave", function()
		TintThumb(false)
	end)

	local low = holder:CreateFontString(nil, "OVERLAY")
	K.SetFont(low, 11)
	low:SetTextColor(K.Colors.muted[1], K.Colors.muted[2], K.Colors.muted[3])
	low:SetPoint("TOPLEFT", slider, "BOTTOMLEFT", 0, -2)
	low:SetText(control.min)

	local high = holder:CreateFontString(nil, "OVERLAY")
	K.SetFont(high, 11)
	high:SetTextColor(K.Colors.muted[1], K.Colors.muted[2], K.Colors.muted[3])
	high:SetPoint("TOPRIGHT", slider, "BOTTOMRIGHT", 0, -2)
	high:SetText(control.max)

	local step = control.step
	local function Round(v)
		return step >= 1 and K.Round(v) or K.Round(v, 2)
	end

	local valueBox = CreateFrame("EditBox", nil, holder, "InputBoxTemplate")
	valueBox:SetSize(52, 18)
	valueBox:SetPoint("TOPRIGHT", holder, "TOPRIGHT", -2, 0)
	valueBox:SetAutoFocus(false)
	valueBox:SetJustifyH("CENTER")
	K.SkinEditBox(valueBox)
	valueBox:SetScript("OnEnterPressed", function(self)
		local v = tonumber(self:GetText())
		if v then
			slider:SetValue(K.Clamp(Round(v), control.min, control.max))
		end
		self:ClearFocus()
	end)
	valueBox:SetScript("OnEscapePressed", valueBox.ClearFocus)
	-- Losing focus for any reason (Enter, Escape, a click elsewhere) shows the
	-- slider's real value again, so a canceled or invalid entry never stays.
	valueBox:HookScript("OnEditFocusLost", function(self)
		self:SetText(Round(slider:GetValue()))
	end)

	-- The slider's own value is snapped to the step, so an imported off-step value
	-- reads the same in the box and on the thumb.
	slider:SetValue(GUI.GetValue(control.path) or control.min)
	valueBox:SetText(Round(slider:GetValue()))

	-- Set while a reset redraws the thumb. The reset already applied the value, and
	-- a second apply would run every live hook twice.
	local syncing
	slider:SetScript("OnValueChanged", function(_, v)
		v = Round(v)
		if not valueBox:HasFocus() then
			valueBox:SetText(v)
		end
		if syncing then
			return
		end
		GUI.ApplyChange(control, v)
	end)

	-- Shift + wheel moves one step per notch. A plain wheel scrolls the page.
	slider:EnableMouseWheel(true)
	slider:SetScript("OnMouseWheel", function(self, delta)
		if not self:IsEnabled() then
			GUI.ForwardWheel(self, delta)
			return
		end
		GUI.WheelOrScroll(self, delta, function(d)
			self:SetValue(K.Clamp(Round(self:GetValue() + d * step), control.min, control.max))
		end)
	end)

	holder.KKUI_LockAnchor = label
	-- The NEW tag must not land on the value box, see PlaceRowMarks. The card sets
	-- the holder's width after building, so the fit is checked again then.
	holder.KKUI_BadgeBox = valueBox
	holder.KKUI_BadgeBelow = slider
	holder:SetScript("OnSizeChanged", function(self)
		if self.KKUI_NewBadge then
			GUI.PlaceRowMarks(self)
		end
	end)
	holder.KKUI_SetEnabled = function(enabled)
		slider:SetEnabled(enabled)
		valueBox:SetEnabled(enabled)
		TintThumb(false)
		holder:SetAlpha(enabled and 1 or 0.4)
		local c = enabled and K.Colors.text or K.Colors.disabled
		label:SetTextColor(c[1], c[2], c[3])
	end
	GUI.AttachTooltip(holder, control, function(reset)
		syncing = true
		slider:SetValue(K.Clamp(Round(reset), control.min, control.max))
		syncing = false
		valueBox:SetText(Round(slider:GetValue()))
	end, { slider, valueBox })
	GUI.RegisterDependent(holder, control)

	holder.KKUI_SetWidth = function(w)
		holder:SetWidth(w)
	end

	holder.height = 66
	return holder
end

-- Dropdown

local MENU_ROWS = 12 -- rows a list shows before it scrolls
local MENU_ROW = 20
local WHITE = { 1, 1, 1 }

-- Built without UIDropDownMenu, which spreads taint. One list opens at a time.
-- While one is open, Escape closes it and not the window: the window's entry in
-- UISpecialFrames is swapped for a small frame whose hiding closes the list.
local openMenu, openButton
local WINDOW_NAME = "KKUI_ConfigWindow"
local CLOSER_NAME = "KKUI_ConfigMenuCloser"

local closer = CreateFrame("Frame", CLOSER_NAME, UIParent)
closer:Hide()
closer:SetScript("OnHide", function()
	if openMenu then
		openMenu:Hide()
	end
end)
closer:SetScript("OnEvent", function()
	if openMenu and not openMenu:IsMouseOver() and not (openButton and openButton:IsMouseOver()) then
		openMenu:Hide()
	end
end)

-- Swapped in place, so the list keeps its size and order.
local specialFrames = UISpecialFrames

local function SwapEscape(from, to)
	for i, name in ipairs(specialFrames) do
		if name == from then
			specialFrames[i] = to -- luacheck: ignore 122 (addons are meant to edit this list)
			return
		end
	end
end

local function OpenMenu(menu, button)
	if openMenu and openMenu ~= menu then
		openMenu:Hide()
	end
	openMenu, openButton = menu, button
	SwapEscape(WINDOW_NAME, CLOSER_NAME)
	closer:Show()
	closer:RegisterEvent("GLOBAL_MOUSE_DOWN")
end

local function CloseMenu(menu)
	if openMenu ~= menu then
		return
	end
	openMenu, openButton = nil, nil
	closer:UnregisterEvent("GLOBAL_MOUSE_DOWN")
	closer:Hide()
	SwapEscape(CLOSER_NAME, WINDOW_NAME)
end

-- True when there was one.
function GUI.CloseOpenMenu()
	if openMenu then
		openMenu:Hide()
		return true
	end
	-- The game's own menus, which our pages open too
	return Menu ~= nil and Menu.GetManager():HandleESC()
end

-- Hands a wheel turn to the page the control sits on.
function GUI.ForwardWheel(frame, delta)
	local parent = frame:GetParent()
	while parent and parent:GetObjectType() ~= "ScrollFrame" do
		parent = parent:GetParent()
	end
	local handler = parent and parent:GetScript("OnMouseWheel")
	if handler then
		handler(parent, delta)
	end
end

-- Shift + wheel changes a slider or dropdown. A plain wheel always scrolls the
-- page, or scrolling with the cursor resting on a control would change it.
function GUI.WheelOrScroll(frame, delta, adjust)
	if not IsShiftKeyDown() then
		GUI.ForwardWheel(frame, delta)
		return
	end
	adjust(delta)
end

function GUI.CreateDropdown(parent, control)
	if control.media then
		GUI.RefillMedia(control)
	end
	local holder = CreateFrame("Frame", nil, parent)
	holder:SetSize(260, 46)

	local label = holder:CreateFontString(nil, "OVERLAY")
	K.SetFont(label, 12)
	label:SetPoint("TOPLEFT")
	label:SetText(control.label)

	local button = CreateFrame("Button", nil, holder)
	button:SetHeight(22)
	button:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -6)
	button:SetPoint("RIGHT", holder, "RIGHT", 0, 0)
	SkinButton(button)

	-- The chevron points up while the list is open.
	local arrow = button:CreateTexture(nil, "OVERLAY")
	K.Icon(arrow, "chevron-down")
	arrow:SetSize(14, 14)
	arrow:SetPoint("RIGHT", -7, 0)
	local function TintArrow(hover)
		local c = (button:IsEnabled() == false and K.Colors.disabled) or (hover and ACCENT) or K.Colors.muted
		arrow:SetVertexColor(c[1], c[2], c[3])
	end
	TintArrow(false)
	button:HookScript("OnEnter", function(self)
		if self:IsEnabled() then
			TintArrow(true)
		end
	end)
	button:HookScript("OnLeave", function()
		TintArrow(false)
	end)

	local text = button:CreateFontString(nil, "OVERLAY")
	K.SetFont(text, 12)
	text:SetPoint("LEFT", 6, 0)
	text:SetPoint("RIGHT", arrow, "LEFT", -4, 0)
	text:SetJustifyH("LEFT")

	-- Each choice is drawn as the bar itself, in the player's class color.
	local CLASS = K.ClassColor
	local function AddBarPreview(owner, inset)
		local preview = owner:CreateTexture(nil, "ARTWORK")
		preview:SetPoint("TOPLEFT", inset, -inset)
		preview:SetPoint("BOTTOMRIGHT", -inset, inset)
		preview:SetVertexColor(CLASS.r, CLASS.g, CLASS.b, 0.85)
		return preview
	end

	-- Each choice is a small square of the art, lit the way the trail draws it, in
	-- the class color.
	local function AddGlyphPreview(owner, entry)
		local glyph = owner:CreateTexture(nil, "ARTWORK")
		glyph:SetSize(18, 18)
		glyph:SetBlendMode("ADD")
		glyph:SetVertexColor(CLASS.r, CLASS.g, CLASS.b)
		if entry then
			K.SetTrailArt(glyph, entry)
		end
		return glyph
	end

	local buttonGlyph
	if control.glyphPreview then
		buttonGlyph = AddGlyphPreview(button)
		buttonGlyph:SetPoint("RIGHT", arrow, "LEFT", -4, 0)
		text:SetPoint("RIGHT", buttonGlyph, "LEFT", -4, 0)
	end

	local buttonPreview
	if control.barPreview then
		buttonPreview = AddBarPreview(button, 3)
		buttonPreview:SetPoint("BOTTOMRIGHT", arrow, "BOTTOMLEFT", -4, -1)
		K.SetFont(text, 12, "OUTLINE")
	end

	local function CurrentText()
		local value = GUI.GetValue(control.path)
		for _, opt in ipairs(control.options) do
			if opt.value == value then
				if buttonPreview and opt.bar then
					K.SetTextureAsset(buttonPreview, opt.bar)
				end
				if buttonGlyph and opt.glyph then
					K.SetTrailArt(buttonGlyph, opt.glyph)
				end
				return opt.text
			end
		end
		-- A name that is not installed here shows the bar drawn in its place.
		if buttonPreview and control.media then
			K.SetTextureAsset(buttonPreview, K.GetTexture(value))
		end
		return tostring(value)
	end
	text:SetText(CurrentText())

	local options = control.options
	local count = #options
	local shown = math.min(count, MENU_ROWS)

	local menu = CreateFrame("Frame", nil, button)
	menu:SetPoint("TOPLEFT", button, "BOTTOMLEFT", 0, -2)
	menu:SetPoint("TOPRIGHT", button, "BOTTOMRIGHT", 0, -2)
	menu:SetHeight(shown * MENU_ROW + 8)
	menu:SetFrameStrata("FULLSCREEN_DIALOG")
	menu:SetClampedToScreen(true)
	K.CreateBackground(menu, K.Colors.bg[1], K.Colors.bg[2], K.Colors.bg[3], 0.95)
	K.CreateBorder(menu)
	menu:Hide()

	-- A long list shows twelve rows at a time and scrolls.
	local list = CreateFrame("ScrollFrame", nil, menu)
	list:SetPoint("TOPLEFT", menu, "TOPLEFT", 4, -4)
	list:SetPoint("BOTTOMRIGHT", menu, "BOTTOMRIGHT", count > MENU_ROWS and -10 or -4, 4)
	local content = CreateFrame("Frame", nil, list)
	content:SetSize(1, count * MENU_ROW)
	list:SetScrollChild(content)

	local track, thumb
	if count > MENU_ROWS then
		track = menu:CreateTexture(nil, "ARTWORK")
		track:SetColorTexture(1, 1, 1, 0.06)
		track:SetPoint("TOPRIGHT", menu, "TOPRIGHT", -4, -4)
		track:SetPoint("BOTTOMRIGHT", menu, "BOTTOMRIGHT", -4, 4)
		track:SetWidth(3)
		thumb = menu:CreateTexture(nil, "OVERLAY")
		thumb:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.8)
		thumb:SetWidth(3)
		thumb:SetHeight(math.max(12, (shown * MENU_ROW) * shown / count))
	end
	local maxScroll = (count - shown) * MENU_ROW
	local function ScrollList(offset)
		offset = K.Clamp(offset, 0, maxScroll)
		list:SetVerticalScroll(offset)
		if thumb then
			local room = shown * MENU_ROW - thumb:GetHeight()
			thumb:SetPoint("TOPRIGHT", track, "TOPRIGHT", 0, -(room * offset / maxScroll))
		end
	end
	list:EnableMouseWheel(true)
	list:SetScript("OnMouseWheel", function(_, delta)
		ScrollList(list:GetVerticalScroll() - delta * MENU_ROW * 2)
	end)

	local rows = {}
	for i, opt in ipairs(options) do
		local row = CreateFrame("Button", nil, content)
		row:SetHeight(MENU_ROW)
		row:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -(i - 1) * MENU_ROW)
		row:SetPoint("TOPRIGHT", content, "TOPRIGHT", 0, -(i - 1) * MENU_ROW)
		local rowText = row:CreateFontString(nil, "OVERLAY")
		if opt.bar then
			K.SetTextureAsset(AddBarPreview(row, 2), opt.bar)
			K.SetFont(rowText, 12, "OUTLINE")
		else
			K.SetFont(rowText, 12)
		end
		rowText:SetPoint("LEFT", 8, 0)
		rowText:SetPoint("RIGHT", -4, 0)
		if opt.glyph then
			AddGlyphPreview(row, opt.glyph):SetPoint("RIGHT", row, "RIGHT", -6, 0)
			rowText:SetPoint("RIGHT", -28, 0)
		end
		rowText:SetJustifyH("LEFT")
		rowText:SetText(opt.text)
		local mark = row:CreateTexture(nil, "OVERLAY")
		mark:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 1)
		mark:SetPoint("TOPLEFT", 0, -2)
		mark:SetPoint("BOTTOMLEFT", 0, 2)
		mark:SetWidth(3)
		row.Text, row.Mark, row.value = rowText, mark, opt.value
		row:SetHighlightTexture(C.Media.Textures.White8x8)
		row:GetHighlightTexture():SetVertexColor(ACCENT[1], ACCENT[2], ACCENT[3], 0.3)
		row:SetScript("OnClick", function()
			GUI.ApplyChange(control, opt.value)
			text:SetText(CurrentText())
			menu:Hide()
		end)
		rows[i] = row
	end

	menu:SetScript("OnShow", function()
		K.Icon(arrow, "chevron-up")
		content:SetWidth(list:GetWidth())
		local value = GUI.GetValue(control.path)
		local current = 1
		for i, row in ipairs(rows) do
			local on = row.value == value
			row.Mark:SetShown(on)
			local c = on and WHITE or K.Colors.offWhite
			row.Text:SetTextColor(c[1], c[2], c[3])
			if on then
				current = i
			end
		end
		ScrollList((current - math.ceil(shown / 2)) * MENU_ROW)
		OpenMenu(menu, button)
	end)
	menu:SetScript("OnHide", function()
		K.Icon(arrow, "chevron-down")
		CloseMenu(menu)
	end)

	button:SetScript("OnClick", function()
		menu:SetShown(not menu:IsShown())
	end)

	-- Shift + wheel steps through the choices without opening the list. A plain
	-- wheel scrolls the page.
	button:EnableMouseWheel(true)
	button:SetScript("OnMouseWheel", function(self, delta)
		if not self:IsEnabled() or menu:IsShown() then
			GUI.ForwardWheel(self, delta)
			return
		end
		GUI.WheelOrScroll(self, delta, function(d)
			local value = GUI.GetValue(control.path)
			local index = 1
			for i, opt in ipairs(options) do
				if opt.value == value then
					index = i
				end
			end
			local nextIndex = K.Clamp(index - d, 1, count)
			if nextIndex ~= index then
				GUI.ApplyChange(control, options[nextIndex].value)
				text:SetText(CurrentText())
			end
		end)
	end)

	GUI.AttachTooltip(holder, control, function()
		text:SetText(CurrentText())
	end, { button })

	holder.KKUI_LockAnchor = label
	holder.KKUI_SetEnabled = function(enabled)
		button:SetEnabled(enabled)
		TintArrow(false)
		holder:SetAlpha(enabled and 1 or 0.4)
		local c = enabled and K.Colors.text or K.Colors.disabled
		label:SetTextColor(c[1], c[2], c[3])
		if not enabled then
			menu:Hide()
		end
	end
	GUI.RegisterDependent(holder, control)

	holder.KKUI_SetWidth = function(w)
		holder:SetWidth(w)
	end

	holder.height = 50
	return holder
end

-- Color picker

-- The picker works in 255 steps.
local function SameColor(a, b)
	for i = 1, 4 do
		if math.abs((a[i] or 1) - (b[i] or 1)) > 1 / 255 then
			return false
		end
	end
	return true
end

function GUI.CreateColor(parent, control)
	local holder = CreateFrame("Frame", nil, parent)
	holder:SetSize(260, 26)

	local swatch = CreateFrame("Button", nil, holder)
	swatch:SetSize(18, 18)
	swatch:SetPoint("LEFT")
	swatch:SetMotionScriptsWhileDisabled(true)
	K.CreateBorder(swatch)
	K.AddBorderHover(swatch, ACCENT[1], ACCENT[2], ACCENT[3], 0.6)
	-- A checker under the color, so transparency reads as see-through instead of
	-- darker.
	local checker = swatch:CreateTexture(nil, "BACKGROUND")
	checker:SetAllPoints()
	checker:SetTexture(K.MediaFolder .. "Textures\\Checker.tga")
	local tex = swatch:CreateTexture(nil, "ARTWORK")
	tex:SetAllPoints()
	tex:SetColorTexture(1, 1, 1)

	local label = holder:CreateFontString(nil, "OVERLAY")
	K.SetFont(label, 12)
	label:SetPoint("LEFT", swatch, "RIGHT", 6, 0)
	label:SetText(control.label)

	local function Refresh()
		local c = GUI.GetValue(control.path) or { 1, 1, 1, 1 }
		tex:SetColorTexture(c[1], c[2], c[3], c[4] or 1)
	end
	Refresh()
	-- For Reset Section and preset buttons
	GUI.refreshers[control] = Refresh

	swatch:SetScript("OnClick", function(_, button)
		-- Right-click is the reset, hooked on by AttachTooltip below.
		if button ~= "LeftButton" then
			return
		end
		local c = GUI.GetValue(control.path) or { 1, 1, 1, 1 }
		-- Alpha comes from GetColorAlpha (1 is opaque), and info.opacity is that
		-- same alpha. Only colors that carry alpha by default get the alpha slider,
		-- so Okay with no change does not read as changed.
		local hasAlpha = (GUI.GetDefault(control.path) or c)[4] ~= nil
		-- The picker calls both callbacks on every move, so a value already applied
		-- is skipped.
		local last
		local opened = GUI.BeginEdit()
		local function apply()
			local r, g, b = ColorPickerFrame:GetColorRGB()
			local value
			if hasAlpha then
				local a = ColorPickerFrame.GetColorAlpha and ColorPickerFrame:GetColorAlpha() or (c[4] or 1)
				value = { r, g, b, a }
			else
				value = { r, g, b }
			end
			-- Opening the picker reports the starting color, a little rounded.
			if last and GUI.SameValue(value, last) or not last and SameColor(value, c) then
				return
			end
			last = value
			GUI.ApplyChange(control, value)
			Refresh()
		end
		local info = {
			r = c[1],
			g = c[2],
			b = c[3],
			opacity = c[4] or 1,
			hasOpacity = hasAlpha,
			swatchFunc = apply,
			opacityFunc = hasAlpha and apply or nil,
			cancelFunc = function()
				if not last then
					return
				end
				GUI.CancelEdit(control, opened)
				GUI.ApplyChange(control, c, true)
				Refresh()
			end,
		}
		if ColorPickerFrame.SetupColorPickerAndShow then
			ColorPickerFrame:SetupColorPickerAndShow(info)
		else
			ColorPickerFrame:Show()
		end
	end)

	GUI.AttachTooltip(swatch, control, Refresh)
	GUI.AttachTooltip(holder, control, Refresh)

	holder.KKUI_LockAnchor = label
	holder.KKUI_SetEnabled = function(enabled)
		swatch:SetEnabled(enabled)
		holder:SetAlpha(enabled and 1 or 0.4)
	end
	GUI.RegisterDependent(holder, control)

	holder.height = 30
	return holder
end

-- Action button

-- Grows the button to fit its text, with the requested width as the minimum. Call
-- after the label is set.
function GUI.FitButtonWidth(button, minWidth)
	local fs = button:GetFontString()
	local width = minWidth
	if fs then
		width = math.max(minWidth, math.ceil(fs:GetStringWidth()) + 24)
	end
	button:SetWidth(width)
end

function GUI.CreateButton(parent, control)
	local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	button:SetSize(control.width or 150, 24)
	button:SetText(control.label)
	K.SkinButton(button)
	GUI.FitButtonWidth(button, control.width or 150)
	button:SetScript("OnClick", function()
		if control.onClick then
			control.onClick()
		end
	end)
	GUI.AttachTooltip(button, control)
	-- The tooltip names the setting the button needs, so it has to work while
	-- disabled.
	button:SetMotionScriptsWhileDisabled(true)
	-- Inside the button after its text. Buttons share rows, so a lock outside would
	-- land on the neighbor.
	button.KKUI_LockAnchor = button:GetFontString()
	button.KKUI_SetEnabled = function(enabled)
		button:SetEnabled(enabled)
	end
	GUI.RegisterDependent(button, control)
	button.height = 30
	return button
end

-- Text entry

function GUI.CreateEditBox(parent, control)
	local holder = CreateFrame("Frame", nil, parent)
	holder:SetSize(260, 44)

	local label = holder:CreateFontString(nil, "OVERLAY")
	K.SetFont(label, 12)
	label:SetPoint("TOPLEFT")
	label:SetText(control.label)

	local edit = CreateFrame("EditBox", nil, holder)
	edit:SetSize(control.width or 220, 22)
	edit:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -4)
	edit:SetAutoFocus(false)
	edit:SetFontObject("ChatFontNormal")
	edit:SetTextInsets(6, 6, 0, 0)
	K.SkinEditBox(edit)

	-- An edit box scrolls to its cursor, and SetText leaves the cursor at the end,
	-- so a long text would show only its tail.
	local function ShowText(text)
		edit:SetText(text or "")
		edit:SetCursorPosition(0)
	end
	ShowText(GUI.GetValue(control.path))

	-- Focus loss also lands here, Escape included, so only a real edit applies and
	-- flags a reload.
	local function Commit()
		local text = edit:GetText() or ""
		if text ~= tostring(GUI.GetValue(control.path) or "") then
			GUI.ApplyChange(control, text)
		end
		edit:ClearFocus()
		edit:SetCursorPosition(0)
	end
	edit:SetScript("OnEnterPressed", Commit)
	edit:HookScript("OnEditFocusLost", Commit)
	edit:SetScript("OnEscapePressed", function()
		ShowText(GUI.GetValue(control.path))
		edit:ClearFocus()
	end)

	holder.KKUI_LockAnchor = label
	holder.KKUI_SetEnabled = function(enabled)
		edit:EnableMouse(enabled)
		edit:SetAlpha(enabled and 1 or 0.4)
		label:SetAlpha(enabled and 1 or 0.4)
	end
	GUI.AttachTooltip(holder, control, ShowText, { edit })
	GUI.RegisterDependent(holder, control)

	holder.height = 48
	return holder
end

-- Used by the window when laying out a panel.
GUI.Builders = {
	header = GUI.CreateHeader,
	description = GUI.CreateDescription,
	check = GUI.CreateCheck,
	slider = GUI.CreateSlider,
	dropdown = GUI.CreateDropdown,
	color = GUI.CreateColor,
	button = GUI.CreateButton,
	editbox = GUI.CreateEditBox,
}

-- Placeholder, so ApplyChange can call it before the window defines it.
GUI.MarkReload = GUI.MarkReload or function() end
