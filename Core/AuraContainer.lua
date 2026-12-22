--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Core/AuraContainer.lua
	Purpose:
		A thin wrapper over Blizzard's CustomAuraContainer intrinsic. On this
		client an addon can no longer read auras from tainted code (GetAuraSlots /
		GetAuraDataByIndex throw on secret auras, and updateInfo.isFullUpdate is a
		secret boolean). The supported path is this intrinsic frame: Blizzard
		creates and drives the aura buttons untainted, and we only style them
		through the initializeFrame callback.

		Every call into the intrinsic is guarded, so if the API shifts or the
		Blizzard addon is missing we degrade to no auras instead of erroring.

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
			processAura  - optional per-aura callback
			initializer  - own button setup instead of the icon, see
			               K.CreateDispelOverlay
			centred      - read by the config mode stand-ins only
			resizable    - remember the icons, so K.UpdateAuraContainer can give
			               them a new size
			slots        - list of { key, filter (string), max, sortMethod,
			               sortDirection, candidateFilters, cancel, noDispel, size }
			               noDispel skips the dispel border and badge for that
			               group, for buffs sharing a container with debuffs.
			               cancel and size, when given, override the container's
			               for that group only

		K.UpdateAuraContainer(container, perRow, spacing, groups) changes a built
		container, see there.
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

-- Count and timer text on an icon. A fixed 12 covered most of a 16 px raid
-- icon, and at a low UI scale the game draws anything under 14 at 14, so small
-- icons get text at about half their size through text scale, which applies
-- after that floor. Icons of 24 and up keep 12 as before.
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

-- The text of an icon that changed size. Back to full scale first, since a
-- larger icon may need no shrinking.
function K.ResizeAuraIconText(text, iconSize)
	text:SetTextScale(1)
	SizeIconText(text, iconSize)
end

-- The timers by the minimap sit on the icon's bottom border and grow with the
-- icon, at about 40% of its size.
function K.AuraTimerSize(iconSize)
	return math_max(10, math_floor(iconSize * 0.4 + 0.5))
end

-- The gap between two rows of those icons. Half of each timer hangs below its
-- icon, so that much is added to the spacing.
function K.AuraTimerLineSpacing(iconSize, spacing)
	return spacing + math_ceil(K.AuraTimerSize(iconSize) / 2)
end

-- The shadow pieces the engine tints by dispel school. One ring texture where
-- the client can slice it, four edges otherwise.
local SHADOW_RING = { "Ring" }
local SHADOW_EDGES = { "TopEdge", "BottomEdge", "LeftEdge", "RightEdge" }

-- The same glow in one 16x16 image laid out as a nine slice, rounded corners
-- and all, cut from GlowShadow's own cells at the 4 pixel width the shadow
-- draws at. One texture slices it, so the whole ring tints with a single
-- registration and keeps the backdrop's rounded corners.
local RING_FILE = K.MediaFolder .. "Textures\\AuraShadow.tga"
local RING_MARGIN = 4

-- The nameplate icon shadow, the same glow file, width and colour as
-- K.CreateShadow, built from four plain textures. BackdropTemplate cost 0.8 ms
-- an icon through its mixin and layout pass, and a new plate builds 40 icons
-- (/kkdebug plates). Each tinted piece also costs the engine a display update,
-- and leaving the corners untinted showed as dark notches on a dispel colour.
-- So there are no corner pieces. The top and bottom edges run the full width
-- and the sides fill between them, a whole ring that tints as one, with
-- slightly squarer corners than the backdrop's rounded ones.
--
-- The edge file holds eight cells side by side, left, right, top and bottom
-- edge, then the four corners. The top and bottom edges are stored upright, so
-- they are drawn turned. Each cell keeps a 1/128 margin and a 1/16 margin top
-- and bottom, the same insets the backdrop uses.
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

	-- The edge art tiles once per edge width along each piece, worked out from
	-- the size and scale at build time, as the backdrop does.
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

-- Feature probe. The intrinsic and its enums only exist on the Midnight client.
local function Available()
	return CreateFrame and CustomAuraContainerAuraProcessingPolicy and AuraContainerSortMethod and AnchorUtil and AnchorUtil.FlowDirection
end

-- Setup calls run once per container, so a failure there is reported through the
-- error handler instead of being swallowed. A swallowed failure here is what hid
-- the player buffs on WoW Forever without a single error.
local function Guarded(fn, ...)
	local ok, err = pcall(fn, ...)
	if not ok then
		geterrorhandler()(err)
	end
	return ok
end

-- Make sure the Blizzard addon that defines the intrinsic template is loaded.
local function EnsureLoaded()
	if C_AddOns and C_AddOns.LoadAddOn and C_AddOns.IsAddOnLoaded and not C_AddOns.IsAddOnLoaded("Blizzard_AuraContainer") then
		pcall(C_AddOns.LoadAddOn, "Blizzard_AuraContainer")
	end
end

-- A compact duration formatter. Bare seconds (no "s"), then "1m", "2h", "3d".
-- With classColor the letter takes the player's class colour and the number
-- stays white. Each of the two is built once, guarded, and shared by every
-- button that uses it.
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

-- A button the engine makes starts without a size, and one without a size draws
-- nothing on it, the child frame that holds the art included. Ten are made with
-- each group. The rest are made when an eleventh aura shows up, mostly in a raid
-- fight, where ApplyLocked has to wait. So each button is born with a size from a
-- template. Any size will do, as the art has its own and hangs from the corner the
-- row is laid out by. It has to be one of the game's templates: a template of ours
-- would leave the rest of the button's creation running as addon code, which the
-- client refuses while auras are secret, and the whole row would be missing. This
-- one is a bare 5 by 15 frame, too small to catch clicks meant for a neighbour.
local SIZE_TEMPLATE = "GossipSpacerFrameTemplate"

local function ButtonTemplates()
	local info = C_XMLUtil and C_XMLUtil.GetTemplateInfo
	return info and info(SIZE_TEMPLATE) and { SIZE_TEMPLATE } or nil
end

-- Once a button's setup is over, the client also refuses addon code on it while
-- auras are secret, which in a raid or battleground can last past the fight. A
-- refused call fails without a word, so jobs wait here until auras are readable.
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

-- True when the button cannot be changed now. The job then runs once it can.
local function PutOff(button, key, job)
	if InCombatLockdown() then
		NoteDeferred(button)
		K.DeferCombat(key, job)
		return true
	end
	if finished[button] and K.AurasSecret() then
		if not next(waiting) then
			waitFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
			waitFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
			waitFrame:RegisterEvent("ADDON_RESTRICTION_STATE_CHANGED")
		end
		waiting[key] = job
		return true
	end
	return false
end

local ApplyClicks

-- Resizing a button and changing what it answers clicks to are protected calls
-- on these buttons. From addon code during combat the client blocks them and
-- reports the addon, and a pcall does not stop that report. Because they are
-- reached through pcall(method, object) the report carries no function name,
-- only UNKNOWN(). So they wait for combat to end, one pending job per button,
-- and the job reads the live state when it runs. look holds the size the
-- button's group has now.
local function ApplyLocked(button, cancel, look)
	if
		PutOff(button, button, function()
			ApplyLocked(button, cancel, look)
		end)
	then
		return
	end
	pcall(button.SetSize, button, look.size, look.size)
	ApplyClicks(button, cancel)
end

-- Cancel-on-click slots (player buffs) need clicks explicitly enabled or the
-- button stays click-through and right-click never reaches the cancel path.
-- Everything else turns clicks off so aura icons do not eat target-switch clicks
-- on nameplates. The cancel tokens are re-applied after every display update,
-- since the engine's update resets the button's click state.
-- The display update hook runs on every aura change, in combat too, so the
-- pending job is built once per button and reused as its own queue key. Aura
-- buttons are pooled for the whole session, so nothing here needs to be weak.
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
		-- Cancel on the DOWN edge. The intrinsic denies addon buttons the input
		-- aspects that let Blizzard's legacy icons swallow the right-button press,
		-- so an Up token loses the release to WorldFrame mouselook and the buff
		-- survives. Firing on press cancels before mouselook can grab the mouse.
		pcall(button.SetCancelAuraButtons, button, "RightButtonDown")
	end
end

-- Build the per-button styling callback. The engine calls this once when it
-- creates a button, then drives the registered regions itself. Regions must be
-- created and given a font BEFORE they are registered, because each register
-- immediately runs the engine's display update, and an unstyled FontString
-- errors inside it.
local shadowDispelOpts
local BADGE_SHARE = 0.45 -- the dispel badge's part of the icon

-- look is { size = n } and shared by a group's buttons. The size is read when a
-- button is made, as the engine makes more of them long after the group was set
-- up. A resizable group also lists its icons there.
local function MakeInitializer(opts, look)
	local corner = opts.anchorPoint or "TOPLEFT"
	return function(button)
		local size = look.size
		-- The flow layout pins each button by its anchor corner and reserves a full
		-- cell for it, but never sizes it. Until ApplyLocked may, it has the small size
		-- of its template. All art lives on this child, which is sized here and
		-- pinned to the same corner, so it fills the cell even then.
		-- The nameplate profiler times each part of a button's setup while it runs.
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
		-- Aura timing the way Blizzard's own target and nameplate auras show it. A
		-- fresh aura is clear and the shade grows as it runs out, with the edge
		-- line marking the time left. The action bar style (dark while time
		-- remains) hid the icon for nearly the whole duration.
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
			-- The timer is centred on the bottom border, so the count moves out of
			-- the bottom corner.
			count:SetPoint("TOPRIGHT", skin, "TOPRIGHT", -1, -1)
			duration = IconText(textParent, size, K.AuraTimerSize(size))
			duration:SetPoint("CENTER", skin, "BOTTOM", 0, 0)
		else
			count:SetPoint("BOTTOMRIGHT", skin, "BOTTOMRIGHT", -1, 1)
			duration = IconText(textParent, size)
			duration:SetPoint("CENTER", skin, "CENTER", 0, 0)
		end

		-- Nameplate auras wear our soft shadow to match the plate. Everything else
		-- gets the hard border.
		if mark then
			mark("aura button: frames and text")
		end
		if opts.shadow then
			LightShadow(skin, 3)
		else
			-- Marked as an aura border so no colour is set on it while the client
			-- locks aura buttons against addon code (secret auras, PvP).
			K.CreateBorder(skin, nil, nil, nil, true)
		end

		if mark then
			mark("aura button: shadow or border")
		end
		-- Dispel-type border. The engine shows and tints this only on debuffs the
		-- player can act on, coloured by dispel school, so purgeable auras stand
		-- out. We cannot read an aura's dispel type from tainted code, but the engine
		-- can tint textures we register (PreserveAsset keeps the art, tints the
		-- vertex colour by dispel school).
		if opts.dispelBorder and button.AddDispelTypeTexture and Enum and Enum.CustomAuraButtonDispelTypeTextureStyle then
			local border = skin.KKUI_Border
			if border then
				-- Bordered buttons. Tint our own eight border segments. Untyped
				-- debuffs fall back to the normal border colour, not red.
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
				-- Shadow buttons (nameplates). Tint the shadow's own edges, so a poison
				-- or magic debuff glows in its school colour and an untyped one keeps
				-- the plain black shadow. Tiled edges avoid the ragged bars a single
				-- stretched glow texture gave. The engine copies the options, so one
				-- table serves every button.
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
				-- Fallback when the shadow has no backdrop pieces, a thin coloured
				-- edge on all four sides. Untyped debuffs map "None" to transparent,
				-- so only real schools light up.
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

		-- A dispel-school badge in the bottom-right corner, or the top-left one when
		-- the timer sits on the bottom border. It is the same art the raid
		-- frames use (RaidFrame-Icon-DebuffMagic and friends). The engine sets the
		-- right atlas per school through the Icon style and leaves it blank for a
		-- debuff with no school, so this needs no tainted dispel-type read.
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

		-- Size before registering so the flow layout has a rect. In combat this waits
		-- until combat ends (see ApplyLocked).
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

		-- Register the regions with the engine.
		pcall(button.SetIcon, button, icon)
		pcall(button.SetDurationCooldown, button, cooldown)
		if mark then
			mark("aura button: register icon and cooldown")
		end

		-- Blizzard drives this cooldown through ApplyDurationCooldown, which passes
		-- clearIfZero as false. Buttons are pooled, so a button that held a timed
		-- aura and now holds a permanent one keeps the old swipe painted across the
		-- icon, which is the stray dark wedge that shows up on buffs that have no
		-- timer. Clear it ourselves when the duration comes through as zero.
		--
		-- Hooked on the instance rather than the template, since only our own
		-- cooldowns should behave this way. Everything is pcalled because the
		-- cooldown carries the Cooldown secret aspect and writes are denied while
		-- auras are secret. The engine runs this setup once per button it creates,
		-- so each hook is added once.
		if cooldown.SetCooldownFromDurationObject then
			hooksecurefunc(cooldown, "SetCooldownFromDurationObject", function(self, auraDuration)
				if not auraDuration then
					return
				end
				-- The duration carries the aura's own values, so IsZero can
				-- answer with a secret boolean in combat, and testing that errors.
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
			-- The engine runs UpdateAuraDisplay right after this callback and on each
			-- aura change, which resets the button's click state and wipes a one-time
			-- setup. Re-assert the clicks after every update so it sticks.
			hooksecurefunc(button, "UpdateAuraDisplay", function(self)
				ApplyClicks(self, true)
			end)
		end
		finished[button] = true
	end
end

-- Create and return a configured aura container, or nil if unsupported.
function K.CreateAuraContainer(parent, opts)
	if not Available() then
		return nil
	end
	EnsureLoaded()

	local ok, container = pcall(CreateFrame, "AuraContainer", nil, parent, "CustomAuraContainerTemplate")
	if not ok then
		geterrorhandler()(container)
	end
	if not ok or not container then
		return nil
	end

	if opts.point then
		container:SetPoint(unpack(opts.point))
	end
	container:SetSize(1, 1)
	-- Kept so config mode can draw stand-in icons with the same geometry.
	container.__kkuiOpts = opts

	-- The default policy adds nothing to the aura data and is all the groups here
	-- need. ProcessAura makes the container classify every aura through
	-- AuraUtil.ProcessAura before it is placed, which is only for groups that filter
	-- on processedAuraType. On WoW Forever it left every aura unassigned, so no
	-- button was ever drawn, and nothing reported an error because the container
	-- runs in the secure environment. It stays opt-in for a caller that needs it.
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

	-- A group can differ from its container. The dispel border segments are shown
	-- only on harmful auras, so a buff group in a debuff container is built
	-- without them or it would lose its border. A buff group can cancel on
	-- right-click while the debuffs beside it stay click-through, and each group
	-- can keep its own icon size. Each different mix gets its own button setup,
	-- built once. In a resizable container every group gets its own, since two
	-- groups of one size may not stay that way.
	local variants = {}
	local looks = opts.resizable and {} or nil
	container.__kkuiLooks = looks
	local size = opts.size or 26
	local spacing = opts.spacing or 6
	-- Groups (not slots). A slot shows a single preferred aura, a group shows many
	-- (up to maxFrameCount), which is what a buff or debuff row wants.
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

	-- Unit LAST. Assigning it re-evaluates event registration, which is gated on
	-- the container already having slots.
	if opts.unit then
		Guarded(container.SetUnit, container, opts.unit)
	end
	-- A container starts disabled. Blizzard only registers it for aura events while
	-- IsEnabled() is true, and nothing but SetEnabled turns that on. Without this the
	-- groups exist and the unit is set, yet no aura is ever drawn on WoW Forever.
	if container.SetEnabled then
		Guarded(container.SetEnabled, container, true)
	end
	Guarded(container.UpdateAllAuras, container)

	return container
end

-- Lights up a bar while its unit has a debuff the player can dispel: a wash over
-- the bar and a border around it, both in the colour of the school. An addon
-- cannot read auras in combat, so the client does the drawing. It shows an aura
-- button for the first such debuff and tints what is registered on it, and here
-- that is art laid over the bar instead of an icon.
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

-- Give a built, resizable container new numbers. groups maps a group's key to
-- { size, max, filter }, and what is left out stays as it is. Groups the
-- container does not have are passed over, so one table can serve several.
-- Call it out of combat. While auras are secret the client refuses addon code on
-- the buttons, so the icons keep their size then and this returns false, for the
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
