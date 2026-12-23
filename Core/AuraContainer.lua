--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Core/AuraContainer.lua
	Purpose:
		A thin wrapper over Blizzard's CustomAuraContainer intrinsic. Addon
		code can no longer read every aura on this client: GetAuraSlots and
		GetAuraDataByIndex throw on secret auras, and updateInfo.isFullUpdate
		is a secret boolean. The intrinsic creates and drives the aura buttons
		untainted, and we only style them in the initializeFrame callback.

		Every call into the intrinsic is guarded, so a changed API or a
		missing Blizzard addon means no auras and no errors.

		K.CreateAuraContainer(parent, opts) where opts:
			point        - {anchor, rel, relPoint, x, y} for the container
			size         - button edge in pixels
			perRow       - wrap after this many icons
			spacing      - gap between icons
			anchorPoint  - flow start corner ("TOPRIGHT", ...)
			growthH      - "Right" | "Left"
			growthV      - "Down" | "Up"
			unit         - unit token to watch
			shadow       - soft shadow instead of the hard border (nameplates, raid)
			dispelBorder - tint the border or shadow by dispel school
			dispelIcon   - dispel school badge in the icon corner
			cancel       - right-click cancels (player buffs), also set on the slot
			processAura  - true runs AuraUtil.ProcessAura on every aura, see below
			initializer  - own button setup instead of the icon, see
			               K.CreateDispelOverlay
			centered     - read by the config mode stand-ins only
			resizable    - remember the icons, so K.UpdateAuraContainer can give
			               them a new size
			slots        - list of { key, filter (string), max, sortMethod,
			               sortDirection, candidateFilters, cancel, noDispel, size }
			               noDispel skips the dispel border and badge for that
			               group, for buffs sharing a container with debuffs.
			               cancel and size, when given, override the container's
			               for that group only

		K.UpdateAuraContainer changes a built container. K.CreateAuraSlots is for a
		place that shows one aura at most.
-----------------------------------------------------------------------------]]

local K = KkthnxUI[1]

local CreateFrame = CreateFrame
local CreateColor = CreateColor
local pcall = pcall
local ipairs = ipairs
local next = next
local pairs = pairs
local unpack = unpack
local hooksecurefunc = hooksecurefunc
local InCombatLockdown = InCombatLockdown
local math_ceil = math.ceil
local math_floor = math.floor
local math_max = math.max

-- Count and timer text on an icon. At a low UI scale the game draws anything
-- under 14 at 14, so icons under 24 get text at half their size through text
-- scale, which applies after that floor.
local function SizeIconText(text, iconSize, size)
	size = size or iconSize < 24 and math_max(8, math_floor(iconSize / 2)) or 12
	K.SetFont(text, size, "OUTLINE")
	if size < 12 then
		K.ShrinkToAskedSize(text, size)
	end
end

local function IconText(parent, iconSize, size)
	local text = parent:CreateFontString(nil, "OVERLAY")
	SizeIconText(text, iconSize, size)
	return text
end
-- Config mode builds stand-in icons with the same text.
K.AuraIconText = IconText

-- Back to full scale first, since a larger icon may need no shrinking.
function K.ResizeAuraIconText(text, iconSize)
	text:SetTextScale(1)
	SizeIconText(text, iconSize)
end

-- The timers by the minimap sit on the icon's bottom border and grow with the
-- icon, at about 40% of its size.
function K.AuraTimerSize(iconSize)
	return math_max(10, math_floor(iconSize * 0.4 + 0.5))
end

-- Half of each timer hangs below its icon, so that much is added to the spacing
-- between two rows.
function K.AuraTimerLineSpacing(iconSize, spacing)
	return spacing + math_ceil(K.AuraTimerSize(iconSize) / 2)
end

-- The shadow pieces the engine tints by dispel school: one ring texture where
-- the client can slice it, four edges otherwise.
local SHADOW_RING = { "Ring" }
local SHADOW_EDGES = { "TopEdge", "BottomEdge", "LeftEdge", "RightEdge" }

-- GlowShadow's glow as one 16x16 nine slice with rounded corners, at the 4
-- pixel width the shadow draws at. The whole ring tints with a single
-- registration.
local RING_FILE = K.MediaFolder .. "Textures\\AuraShadow.tga"
local RING_MARGIN = 4

-- The nameplate icon shadow, with the glow file, width and color of
-- K.CreateShadow but built from plain textures. BackdropTemplate costs 0.8 ms
-- an icon, and a new plate builds 40 icons (/kkdebug plates).
-- The four edges have no corner pieces: each tinted piece costs the engine a
-- display update, and untinted corners show as dark notches. The top and bottom
-- edges run the full width and the sides fill between them.
-- The edge file holds eight cells side by side: left, right, top and bottom
-- edge, then the four corners. The top and bottom edges are stored upright, so
-- they are drawn turned. The insets are the backdrop's: 1/128 at the sides of a
-- cell, 1/16 at its top and bottom.
local SHADOW_FILE = K.MediaFolder .. "Textures\\GlowShadow.blp"
local CELL_START = 0.0625

local function Cell(index)
	return index / 8 + 1 / 128, (index + 1) / 8 - 1 / 128
end

local function ShadowPiece(shadow)
	local piece = shadow:CreateTexture(nil, "BORDER")
	piece:SetTexture(SHADOW_FILE, true, true)
	piece:SetVertexColor(0, 0, 0, 1)
	return piece
end

local function LightShadow(frame, offset)
	local edge = offset + 1
	local shadow = CreateFrame("Frame", nil, frame)
	shadow:SetPoint("TOPLEFT", frame, "TOPLEFT", -offset, offset)
	shadow:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", offset, -offset)
	shadow:SetFrameLevel(math_max(0, frame:GetFrameLevel() - 1))

	local ring = shadow:CreateTexture(nil, "BORDER")
	if ring.SetTextureSliceMargins then
		ring:SetTexture(RING_FILE)
		ring:SetTextureSliceMargins(RING_MARGIN, RING_MARGIN, RING_MARGIN, RING_MARGIN)
		if ring.SetTextureSliceMode and Enum.UITextureSliceMode then
			ring:SetTextureSliceMode(Enum.UITextureSliceMode.Stretched)
		end
		ring:SetVertexColor(0, 0, 0, 1)
		ring:SetAllPoints(shadow)
		shadow.Ring = ring
		frame.KKUI_Shadow = shadow
		return shadow
	end
	ring:Hide()

	-- The edge art tiles once per edge width along each piece, as in the
	-- backdrop.
	local scale = frame:GetEffectiveScale()
	local width, height = frame:GetWidth() + offset * 2, frame:GetHeight() + offset * 2
	local alongX = CELL_START + math_max(0, width / edge * scale)
	local alongY = CELL_START + math_max(0, (height - edge * 2) / edge * scale)

	local top = ShadowPiece(shadow)
	top:SetPoint("TOPLEFT", shadow, "TOPLEFT")
	top:SetPoint("TOPRIGHT", shadow, "TOPRIGHT")
	top:SetHeight(edge)
	local l, r = Cell(2)
	top:SetTexCoord(l, alongX, r, alongX, l, CELL_START, r, CELL_START)
	shadow.TopEdge = top

	local bottom = ShadowPiece(shadow)
	bottom:SetPoint("BOTTOMLEFT", shadow, "BOTTOMLEFT")
	bottom:SetPoint("BOTTOMRIGHT", shadow, "BOTTOMRIGHT")
	bottom:SetHeight(edge)
	l, r = Cell(3)
	bottom:SetTexCoord(l, alongX, r, alongX, l, CELL_START, r, CELL_START)
	shadow.BottomEdge = bottom

	local left = ShadowPiece(shadow)
	left:SetPoint("TOPLEFT", top, "BOTTOMLEFT")
	left:SetPoint("BOTTOMLEFT", bottom, "TOPLEFT")
	left:SetWidth(edge)
	l, r = Cell(0)
	left:SetTexCoord(l, r, CELL_START, alongY)
	shadow.LeftEdge = left

	local right = ShadowPiece(shadow)
	right:SetPoint("TOPRIGHT", top, "BOTTOMRIGHT")
	right:SetPoint("BOTTOMRIGHT", bottom, "TOPRIGHT")
	right:SetWidth(edge)
	l, r = Cell(1)
	right:SetTexCoord(l, r, CELL_START, alongY)
	shadow.RightEdge = right

	frame.KKUI_Shadow = shadow
	return shadow
end

-- The intrinsic and its enums only exist on the Midnight client.
local function Available()
	return CreateFrame and CustomAuraContainerAuraProcessingPolicy and AuraContainerSortMethod and AnchorUtil and AnchorUtil.FlowDirection
end

-- Setup calls run once per container, so a failure is reported through the
-- error handler. Swallowed, it would hide a whole row of auras without a trace.
local function Guarded(fn, ...)
	local ok, err = pcall(fn, ...)
	if not ok then
		geterrorhandler()(err)
	end
	return ok
end

local function EnsureLoaded()
	if C_AddOns and C_AddOns.LoadAddOn and C_AddOns.IsAddOnLoaded and not C_AddOns.IsAddOnLoaded("Blizzard_AuraContainer") then
		pcall(C_AddOns.LoadAddOn, "Blizzard_AuraContainer")
	end
end

-- Bare seconds (no "s"), then "1m", "2h", "3d". With classColor the letter
-- takes the player's class color and the number stays white. Each of the two is
-- built once and shared by every button.
local durationFormatters = {}
local function GetDurationFormatter(classColor)
	classColor = classColor and true or false
	if durationFormatters[classColor] ~= nil then
		return durationFormatters[classColor] or nil
	end
	durationFormatters[classColor] = false
	local function Unit(letter)
		return classColor and "%d" .. K.RGBToHex(K.ClassColor) .. letter .. "|r" or "%d" .. letter
	end
	if C_StringUtil and C_StringUtil.CreateNumericRuleFormatter and Enum and Enum.NumericRuleFormatRounding then
		local up = Enum.NumericRuleFormatRounding.Up
		local down = Enum.NumericRuleFormatRounding.Down
		local f = C_StringUtil.CreateNumericRuleFormatter()
		local ok = pcall(f.SetBreakpoints, f, {
			{ threshold = 0, format = "%d", step = 1, rounding = up },
			{ threshold = 60, format = Unit("m"), step = 1, rounding = up, components = { { div = 60 } } },
			{ threshold = 61, format = Unit("m"), step = 1, rounding = down, components = { { div = 60 } } },
			{ threshold = 3600, format = Unit("h"), step = 1, rounding = down, components = { { div = 3600 } } },
			{ threshold = 86400, format = Unit("d"), step = 1, rounding = down, components = { { div = 86400 } } },
		})
		if ok then
			durationFormatters[classColor] = f
		end
	end
	return durationFormatters[classColor] or nil
end
K.GetAuraDurationFormatter = GetDurationFormatter

local debugStream

local function NoteDeferred(button)
	-- Registered in Core/Debug.lua, which loads after this file.
	debugStream = debugStream or (K.Debug and K.Debug.Get("auras"))
	if not debugStream then
		return
	end
	-- Checked here so the aura update hook allocates nothing while the stream is off.
	if debugStream.enabled then
		debugStream:Log("put off for %s", button:GetName() or tostring(button))
	end
end

-- Without a size a button draws nothing, the child frame with the art included,
-- and in combat ApplyLocked has to wait. So each button is born with a size
-- from a template. Any size will do, as the art has its own.
-- It has to be one of the game's templates. One of ours would leave the rest of
-- the button's creation running as addon code, which the client refuses while
-- auras are secret, and the whole row would be missing. This one is a bare 5 by
-- 15 frame, too small to catch clicks meant for a neighbor.
local SIZE_TEMPLATE = "GossipSpacerFrameTemplate"

local function ButtonTemplates()
	local info = C_XMLUtil and C_XMLUtil.GetTemplateInfo
	return info and info(SIZE_TEMPLATE) and { SIZE_TEMPLATE } or nil
end

-- Once a button's setup is over, the client also refuses addon code on it while
-- auras are secret, which in a raid or battleground can last past the fight. A
-- refused call fails without a word, so jobs wait here.
local finished = {}
local waiting = {}
local waitFrame = CreateFrame("Frame")

local function RunWaiting()
	if InCombatLockdown() or K.AurasSecret() then
		return
	end
	waitFrame:UnregisterAllEvents()
	local jobs = waiting
	waiting = {}
	for _, job in pairs(jobs) do
		K.SafeCall(job)
	end
end

-- A moment later, as the client lifts a restriction around these events.
waitFrame:SetScript("OnEvent", function()
	K.Coalesce("AuraButtonsWaiting", 0.5, RunWaiting)
end)

local function WaitForAuras(key, job)
	if not next(waiting) then
		waitFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
		waitFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
		waitFrame:RegisterEvent("ADDON_RESTRICTION_STATE_CHANGED")
	end
	waiting[key] = job
end

-- For work on the art of several buttons. Returns true when it has to wait, and
-- the job then runs once it can.
function K.PutOffAuraWork(key, job)
	if InCombatLockdown() then
		K.DeferCombat(key, job)
		return true
	end
	if K.AurasSecret() then
		WaitForAuras(key, job)
		return true
	end
	return false
end

-- The same for one button.
local function PutOff(button, key, job)
	if InCombatLockdown() then
		NoteDeferred(button)
		K.DeferCombat(key, job)
		return true
	end
	if finished[button] and K.AurasSecret() then
		WaitForAuras(key, job)
		return true
	end
	return false
end

local ApplyClicks

-- Resizing one of these buttons and changing what clicks it takes are protected
-- calls. In combat the client blocks them and reports the addon, as UNKNOWN()
-- because they are reached through pcall(method, object), and the pcall does
-- not stop that report. So they wait for combat to end, one pending job per
-- button. look holds the size the group has now.
local function ApplyLocked(button, cancel, look)
	if PutOff(button, button, function()
		ApplyLocked(button, cancel, look)
	end) then
		return
	end
	pcall(button.SetSize, button, look.size, look.size)
	-- A group's layout places its buttons. One in a slot of its own is ours to
	-- place.
	if look.point then
		pcall(button.SetPoint, button, unpack(look.point))
		-- Such a dot sits on a unit frame. The pointer passes through to the frame.
		pcall(button.SetMouseMotionEnabled, button, false)
	end
	ApplyClicks(button, cancel)
end

-- Buttons that cancel on click (player buffs) need clicks enabled, or a
-- right-click never reaches the cancel path. All others turn clicks off, so
-- icons on nameplates do not eat clicks that switch targets.
-- This runs on every aura change, in combat too, so the pending job is built
-- once per button and serves as its own queue key. Aura buttons are pooled for
-- the whole session, so the table is not weak.
local clickJobs = {}

function ApplyClicks(button, cancel)
	local job = clickJobs[button]
	if not job then
		job = function()
			ApplyClicks(button, cancel)
		end
		clickJobs[button] = job
	end
	if PutOff(button, job, job) then
		return
	end
	pcall(button.SetMouseClickEnabled, button, cancel)
	if cancel then
		-- On the down edge. The intrinsic denies addon buttons the input
		-- aspects that let Blizzard's old icons swallow the press, so an Up
		-- token loses the release to the mouselook of WorldFrame.
		pcall(button.SetCancelAuraButtons, button, "RightButtonDown")
	end
end

-- The styling callback, called by the engine once per button. Each register
-- runs the engine's display update at once, and a FontString without a font
-- errors in it, so regions get their font first.
local shadowDispelOpts
local BADGE_SHARE = 0.45 -- the dispel badge's part of the icon

-- look is { size = n } and shared by a group's buttons. The size is read when a
-- button is made, as the engine makes more of them long after the group was set
-- up. A resizable group also lists its icons there.
local function MakeInitializer(opts, look)
	local corner = opts.anchorPoint or "TOPLEFT"
	return function(button)
		local size = look.size
		-- The flow layout pins each button by its anchor corner and reserves a
		-- full cell, but never sizes it. All art lives on this child, which has
		-- its own size and is pinned to the same corner, so it fills the cell
		-- even before ApplyLocked may size the button.
		-- mark lets the nameplate profiler time each part of the setup.
		local mark = K.ProfileAuraMark
		if mark then
			mark()
		end
		local skin = CreateFrame("Frame", nil, button)
		skin:SetSize(size, size)
		skin:SetPoint(corner, button, corner, 0, 0)

		local icon = skin:CreateTexture(nil, "ARTWORK")
		icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		icon:SetPoint("TOPLEFT", skin, "TOPLEFT", 1, -1)
		icon:SetPoint("BOTTOMRIGHT", skin, "BOTTOMRIGHT", -1, 1)

		local cooldown = CreateFrame("Cooldown", nil, skin, "CooldownFrameTemplate")
		cooldown:SetAllPoints(icon)
		cooldown:SetHideCountdownNumbers(true)
		-- As on Blizzard's own target and nameplate auras: a fresh aura is
		-- clear, and the shade grows as it runs out. The action bar style, dark
		-- while time remains, would hide the icon for most of the duration.
		K.StyleCooldownSwipe(cooldown, 0, 0, 0, 0.5)
		cooldown:SetReverse(true)
		cooldown:SetDrawEdge(true)

		-- Text rides a frame above the cooldown, or the swipe draws over it.
		local textParent = CreateFrame("Frame", nil, skin)
		textParent:SetAllPoints(skin)
		textParent:SetFrameLevel(cooldown:GetFrameLevel() + 1)

		local count = IconText(textParent, size)
		local duration
		if opts.timerOnBorder then
			-- The timer sits on the bottom border, so the count leaves the
			-- bottom corner.
			count:SetPoint("TOPRIGHT", skin, "TOPRIGHT", -1, -1)
			duration = IconText(textParent, size, K.AuraTimerSize(size))
			duration:SetPoint("CENTER", skin, "BOTTOM", 0, 0)
		else
			count:SetPoint("BOTTOMRIGHT", skin, "BOTTOMRIGHT", -1, 1)
			duration = IconText(textParent, size)
			duration:SetPoint("CENTER", skin, "CENTER", 0, 0)
		end

		-- Nameplate auras wear the soft shadow of the plate.
		if mark then
			mark("aura button: frames and text")
		end
		if opts.shadow then
			LightShadow(skin, 3)
		else
			-- Marked as an aura border, so no color is set on it while the
			-- client locks aura buttons against addon code (secret auras, PvP).
			K.CreateBorder(skin, nil, nil, nil, true)
		end

		if mark then
			mark("aura button: shadow or border")
		end
		-- An aura's dispel type cannot be read from tainted code, but the
		-- engine can tint textures we register by it. PreserveAsset keeps the
		-- art and tints the vertex color.
		if opts.dispelBorder and button.AddDispelTypeTexture and Enum and Enum.CustomAuraButtonDispelTypeTextureStyle then
			local border = skin.KKUI_Border
			if border then
				-- Untyped debuffs fall back to the normal border color, not
				-- red.
				local segments = { border.TOPLEFT, border.TOPRIGHT, border.BOTTOMLEFT, border.BOTTOMRIGHT, border.TOP, border.BOTTOM, border.LEFT, border.RIGHT }
				local base = K.PrepareEngineTint(border)
				local dispelOpts = {
					style = Enum.CustomAuraButtonDispelTypeTextureStyle.PreserveAsset,
					showWhenHarmful = true,
					showWithoutDispelType = true,
					customDispelColorMap = { None = CreateColor(base[1], base[2], base[3]) },
				}
				for i = 1, #segments do
					if segments[i] then
						pcall(button.AddDispelTypeTexture, button, segments[i], dispelOpts)
					end
				end
			elseif skin.KKUI_Shadow and (skin.KKUI_Shadow.Ring or skin.KKUI_Shadow.TopEdge) then
				-- A poison or magic debuff glows in its school color and an
				-- untyped one keeps the plain black shadow. The engine copies
				-- the options, so one table serves every button.
				local shadow = skin.KKUI_Shadow
				if not shadowDispelOpts then
					shadowDispelOpts = {
						style = Enum.CustomAuraButtonDispelTypeTextureStyle.PreserveAsset,
						showWhenHarmful = true,
						showWithoutDispelType = true,
						customDispelColorMap = { None = CreateColor(0, 0, 0, 1) },
					}
				end
				local dispelOpts = shadowDispelOpts
				for _, key in ipairs(shadow.Ring and SHADOW_RING or SHADOW_EDGES) do
					local piece = shadow[key]
					if piece then
						pcall(button.AddDispelTypeTexture, button, piece, dispelOpts)
					end
				end
			else
				-- Without shadow pieces, a thin colored edge on all four sides.
				-- Untyped debuffs map "None" to transparent, so only real
				-- schools light up.
				local dispelOpts = {
					style = Enum.CustomAuraButtonDispelTypeTextureStyle.PreserveAsset,
					showWhenHarmful = true,
					customDispelColorMap = { None = CreateColor(0, 0, 0, 0) },
				}
				local function Edge()
					local edge = skin:CreateTexture(nil, "OVERLAY")
					edge:SetTexture("Interface\\BUTTONS\\WHITE8X8")
					return edge
				end
				local top = Edge()
				top:SetPoint("TOPLEFT", skin, "TOPLEFT", -1, 1)
				top:SetPoint("TOPRIGHT", skin, "TOPRIGHT", 1, 1)
				top:SetHeight(2)
				local bottom = Edge()
				bottom:SetPoint("BOTTOMLEFT", skin, "BOTTOMLEFT", -1, -1)
				bottom:SetPoint("BOTTOMRIGHT", skin, "BOTTOMRIGHT", 1, -1)
				bottom:SetHeight(2)
				local left = Edge()
				left:SetPoint("TOPLEFT", skin, "TOPLEFT", -1, 1)
				left:SetPoint("BOTTOMLEFT", skin, "BOTTOMLEFT", -1, -1)
				left:SetWidth(2)
				local right = Edge()
				right:SetPoint("TOPRIGHT", skin, "TOPRIGHT", 1, 1)
				right:SetPoint("BOTTOMRIGHT", skin, "BOTTOMRIGHT", 1, -1)
				right:SetWidth(2)
				for _, edge in ipairs({ top, bottom, left, right }) do
					pcall(button.AddDispelTypeTexture, button, edge, dispelOpts)
				end
			end
		end

		-- The badge is the art the raid frames use (RaidFrame-Icon-DebuffMagic
		-- and the like). The engine sets the atlas per school through the Icon
		-- style and leaves it blank for a debuff with no school.
		if opts.dispelIcon and button.AddDispelTypeTexture and Enum and Enum.CustomAuraButtonDispelTypeTextureStyle then
			local badgeTex = skin:CreateTexture(nil, "OVERLAY", nil, 3)
			local badge = size * BADGE_SHARE
			badgeTex:SetSize(badge, badge)
			skin.__kkuiBadge = badgeTex
			if opts.timerOnBorder then
				badgeTex:SetPoint("TOPLEFT", skin, "TOPLEFT", -1, 1)
			else
				badgeTex:SetPoint("BOTTOMRIGHT", skin, "BOTTOMRIGHT", 1, -1)
			end
			pcall(button.AddDispelTypeTexture, button, badgeTex, {
				style = Enum.CustomAuraButtonDispelTypeTextureStyle.Icon,
				showWhenHarmful = true,
				showWithoutDispelType = false,
			})
		end

		-- Sized before registering, so the flow layout has a rect.
		if mark then
			mark("aura button: dispel textures")
		end
		ApplyLocked(button, opts.cancel and true or false, look)
		if mark then
			mark("aura button: size and clicks")
		end
		if look.skins then
			skin.__kkuiButton, skin.__kkuiCount, skin.__kkuiTime = button, count, duration
			look.skins[#look.skins + 1] = skin
		end

		pcall(button.SetIcon, button, icon)
		pcall(button.SetDurationCooldown, button, cooldown)
		if mark then
			mark("aura button: register icon and cooldown")
		end

		-- Blizzard's ApplyDurationCooldown passes clearIfZero as false. Buttons
		-- are pooled, so one that held a timed aura and now holds a permanent
		-- one keeps the old swipe across the icon, unless we clear it.
		-- The cooldown carries the Cooldown secret aspect, so writes are denied
		-- while auras are secret, hence the pcalls. This setup runs once per
		-- button, so the hook is added once.
		if cooldown.SetCooldownFromDurationObject then
			hooksecurefunc(cooldown, "SetCooldownFromDurationObject", function(self, auraDuration)
				if not auraDuration then
					return
				end
				-- IsZero can answer with a secret boolean in combat, and
				-- testing that errors.
				local ok, isZero = pcall(auraDuration.IsZero, auraDuration)
				if ok and not K.IsSecret(isZero) and isZero then
					pcall(self.Clear, self)
				end
			end)
		end
		pcall(button.SetApplicationCount, button, count, {})
		local fmt = GetDurationFormatter(opts.timerClassColor)
		pcall(button.SetDurationText, button, duration, fmt and { textFormatter = fmt } or {})
		if mark then
			mark("aura button: hook, count and duration")
		end

		if opts.cancel and button.UpdateAuraDisplay then
			-- The engine runs UpdateAuraDisplay right after this callback and
			-- on each aura change, and it resets the button's click state.
			hooksecurefunc(button, "UpdateAuraDisplay", function(self)
				ApplyClicks(self, true)
			end)
		end
		finished[button] = true
	end
end

local function NewContainer(parent)
	if not Available() then
		return nil
	end
	EnsureLoaded()

	local ok, container = pcall(CreateFrame, "AuraContainer", nil, parent, "CustomAuraContainerTemplate")
	if not ok then
		geterrorhandler()(container)
		return nil
	end
	return container
end

-- Returns false when the client refuses the slot.
function K.AddAuraSlot(container, slot)
	return Guarded(container.AddAuraSlot, container, slot.key, slot.filter, {
		templateNames = ButtonTemplates(),
		candidateFilters = slot.candidateFilters,
		initializeFrame = function(button)
			slot.build(button)
			ApplyLocked(button, false, slot.look)
			finished[button] = true
		end,
	})
end

-- Without a filter the slot is switched off.
function K.SetAuraSlot(container, key, filter, candidateFilters)
	if filter then
		Guarded(container.SetAuraSlotFilterString, container, key, filter)
		Guarded(container.SetAuraSlotCandidateFilters, container, key, candidateFilters or {})
	end
	Guarded(container.SetAuraSlotEnabled, container, key, filter ~= nil)
end

-- For places that show a single aura at most: a group makes ten buttons at
-- once, a slot one. slots is a list of { key, filter, candidateFilters, build,
-- look }, with look = { size, point }. Returns nil when the client has no slots
-- or refuses one.
-- build(button) puts the art on the button. Anchor that to frames of ours,
-- since in a fight the button itself has to wait for its place.
function K.CreateAuraSlots(parent, slots)
	local container = NewContainer(parent)
	if not (container and container.AddAuraSlot) then
		return nil
	end
	container:SetSize(1, 1)
	container:SetPoint("CENTER", parent, "CENTER", 0, 0)
	for _, slot in ipairs(slots) do
		if not K.AddAuraSlot(container, slot) then
			container:Hide()
			return nil
		end
	end
	if container.SetEnabled then
		Guarded(container.SetEnabled, container, true)
	end
	Guarded(container.UpdateAllAuras, container)
	return container
end

-- Returns nil when the client does not support it.
function K.CreateAuraContainer(parent, opts)
	local container = NewContainer(parent)
	if not container then
		return nil
	end

	if opts.point then
		container:SetPoint(unpack(opts.point))
	end
	container:SetSize(1, 1)
	-- Config mode draws stand-in icons with the same geometry.
	container.__kkuiOpts = opts

	-- ProcessAura is for groups that filter on processedAuraType. On WoW
	-- Forever it left every aura unassigned and no button was drawn, without an
	-- error, as the container runs in the secure environment. No group here
	-- needs it.
	if opts.processAura then
		Guarded(container.SetAuraProcessingPolicy, container, CustomAuraContainerAuraProcessingPolicy.ProcessAura, {})
	end

	local FD = AnchorUtil.FlowDirection
	if container.SetFlowLayoutAnchorPoint and opts.anchorPoint then
		pcall(container.SetFlowLayoutAnchorPoint, container, opts.anchorPoint)
	end
	if container.SetFlowLayoutGrowthDirection then
		pcall(container.SetFlowLayoutGrowthDirection, container, FD[opts.growthH or "Right"], FD[opts.growthV or "Down"])
	end
	if container.SetFlowLayoutMaximumLineSize and opts.perRow then
		local step = (opts.size or 26) + (opts.spacing or 6)
		pcall(container.SetFlowLayoutMaximumLineSize, container, opts.perRow * step)
	end

	-- Each different mix of options gets its own button setup. A buff group in
	-- a debuff container is built without the dispel border, which shows only
	-- on harmful auras. In a resizable container every group gets its own,
	-- since two groups of one size may not stay that way.
	local variants = {}
	local looks = opts.resizable and {} or nil
	container.__kkuiLooks = looks
	local size = opts.size or 26
	local spacing = opts.spacing or 6
	-- Groups, not slots: a slot shows a single preferred aura, a group up to
	-- maxFrameCount.
	for _, slot in ipairs(opts.slots or {}) do
		local plain = slot.noDispel and (opts.dispelBorder or opts.dispelIcon) and true or false
		local cancel = opts.cancel and true or false
		if slot.cancel ~= nil then
			cancel = slot.cancel and true or false
		end
		local slotSize = slot.size or size
		local key = looks and slot.key or (plain and "p" or "") .. (cancel and "c" or "") .. slotSize
		local slotInit = opts.initializer or variants[key]
		if not slotInit then
			local variant = opts
			if plain or cancel ~= (opts.cancel and true or false) then
				variant = {}
				for k, v in pairs(opts) do
					variant[k] = v
				end
				if plain then
					variant.dispelBorder, variant.dispelIcon = nil, nil
				end
				variant.cancel = cancel
			end
			local look = { size = slotSize }
			if looks then
				look.skins = {}
				looks[slot.key] = look
			end
			slotInit = MakeInitializer(variant, look)
			variants[key] = slotInit
		end
		Guarded(container.AddAuraGroup, container, slot.key, slot.filter, {
			maxFrameCount = slot.max or 40,
			sortMethod = slot.sortMethod or AuraContainerSortMethod.Default,
			sortDirection = slot.sortDirection or (AuraContainerSortDirection and AuraContainerSortDirection.Normal) or nil,
			initializeFrame = slotInit,
			templateNames = ButtonTemplates(),
			candidateFilters = slot.candidateFilters,
			layout = {
				elementWidth = slotSize,
				elementHeight = slotSize,
				elementSpacing = spacing,
				lineSpacing = opts.lineSpacing or spacing,
			},
		})
	end

	-- Set last. It re-evaluates event registration, which needs the container
	-- to have its groups.
	if opts.unit then
		Guarded(container.SetUnit, container, opts.unit)
	end
	-- A container starts disabled, and Blizzard only registers it for aura
	-- events while IsEnabled() is true. Without this no aura is ever drawn.
	if container.SetEnabled then
		Guarded(container.SetEnabled, container, true)
	end
	Guarded(container.UpdateAllAuras, container)

	return container
end

-- Lights up a bar while its unit has a debuff the player can dispel, with a
-- wash and a border in the color of the school. An addon cannot read auras in
-- combat, so the client draws it: the aura button for that debuff carries this
-- art.
local OVERLAY_LOOK = { size = 1 }

function K.CreateDispelOverlay(parent, bar)
	local styles = Enum and Enum.CustomAuraButtonDispelTypeTextureStyle
	if not styles then
		return nil
	end
	-- A debuff without a school still shows, in white.
	local tint = {
		style = styles.PreserveAsset,
		showWhenHarmful = true,
		showWithoutDispelType = true,
		customDispelColorMap = { None = CreateColor(1, 1, 1) },
	}

	local function Initialize(button)
		if not button.AddDispelTypeTexture then
			return
		end
		-- On the bar's own level, so the texts drawn over the bar stay on top.
		local host = CreateFrame("Frame", nil, button)
		host:SetAllPoints(bar)
		host:SetFrameLevel(bar:GetFrameLevel())
		local wash = host:CreateTexture(nil, "OVERLAY", nil, -2)
		wash:SetTexture(K.MediaFolder .. "Textures\\DispelWash.tga")
		wash:SetAllPoints(host)
		pcall(button.AddDispelTypeTexture, button, wash, tint)

		-- Over the bar's border and under the hover and target glow.
		local edge = CreateFrame("Frame", nil, button)
		edge:SetAllPoints(bar)
		edge:SetFrameLevel(bar:GetFrameLevel() + 2)
		local border = K.CreateBorder(edge, nil, nil, nil, true)
		K.PrepareEngineTint(border)
		for _, key in ipairs({ "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT", "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
			pcall(button.AddDispelTypeTexture, button, border[key], tint)
		end

		ApplyLocked(button, false, OVERLAY_LOOK)
		finished[button] = true
	end

	return K.CreateAuraContainer(parent, {
		point = { "CENTER", bar, "CENTER", 0, 0 },
		size = 1,
		spacing = 0,
		perRow = 1,
		initializer = Initialize,
		slots = { { key = "dispel", filter = "HARMFUL|RAID", max = 1 } },
	})
end

local function ResizeSkin(skin, size)
	skin:SetSize(size, size)
	K.ResizeAuraIconText(skin.__kkuiCount, size)
	K.ResizeAuraIconText(skin.__kkuiTime, size)
	local badge = skin.__kkuiBadge
	if badge then
		badge:SetSize(size * BADGE_SHARE, size * BADGE_SHARE)
	end
	local button = skin.__kkuiButton
	button:SetSize(size, size)
end

-- Free to call in combat.
function K.SetAuraFilter(container, key, filter)
	for _, slot in ipairs(container.__kkuiOpts.slots) do
		if slot.key == key and slot.filter ~= filter then
			slot.filter = filter
			Guarded(container.SetAuraGroupFilterString, container, key, filter)
		end
	end
end

-- Gives a built, resizable container new numbers. groups maps a group's key to
-- { size, max, filter }, and what is left out stays as it is. Unknown groups
-- are passed over, so one table can serve several containers.
-- Call it out of combat. While auras are secret the client refuses addon code
-- on the buttons, so the icons keep their size and this returns false, for the
-- caller to try again later. Everything else is applied either way.
function K.UpdateAuraContainer(container, perRow, spacing, groups)
	local opts, looks = container.__kkuiOpts, container.__kkuiLooks
	if not looks then
		return true
	end
	perRow, spacing = perRow or opts.perRow, spacing or opts.spacing or 6
	local done = true
	local newSpacing = spacing ~= opts.spacing
	opts.perRow, opts.spacing = perRow, spacing

	for index, slot in ipairs(opts.slots) do
		local group, look = groups[slot.key], looks[slot.key]
		if group and look then
			local size = group.size or look.size
			local resize = size ~= look.size
			if resize and K.AurasSecret() then
				resize, done = false, false
			end
			if resize then
				look.size = size
				for _, skin in ipairs(look.skins) do
					Guarded(ResizeSkin, skin, size)
				end
			end
			if resize or newSpacing then
				Guarded(container.SetAuraGroupLayout, container, slot.key, {
					elementWidth = look.size,
					elementHeight = look.size,
					elementSpacing = spacing,
					lineSpacing = opts.lineSpacing or spacing,
				})
			end
			slot.size = look.size
			if index == 1 then
				opts.size = look.size
			end
			if group.max and group.max ~= slot.max then
				slot.max = group.max
				Guarded(container.SetAuraGroupMaxFrameCount, container, slot.key, group.max)
			end
			if group.filter and group.filter ~= slot.filter then
				slot.filter = group.filter
				Guarded(container.SetAuraGroupFilterString, container, slot.key, group.filter)
			end
		end
	end
	Guarded(container.SetFlowLayoutMaximumLineSize, container, perRow * ((opts.size or 26) + spacing))
	return done
end
