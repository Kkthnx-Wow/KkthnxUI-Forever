--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Core/Border.lua
	Purpose:
		The signature KkthnxUI 8 section border. A border is stored on its parent
		frame under a private key, or in a weak side table for frames Blizzard
		owns. Also the quality, highlight and checked marks that ride on it.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local type = type
local unpack = unpack
local error = error
local setmetatable = setmetatable
local hooksecurefunc = hooksecurefunc
local IsSecret = K.IsSecret
local C_Secrets = _G.C_Secrets

local BORDER_KEY = "KKUI_Border"

local Border = {}

-- Borders of frames Blizzard owns. A key written into a Blizzard table is
-- marked as ours, and Blizzard code that walks or reads the table then runs
-- tainted, so those borders are recorded here.
local offFrame = setmetatable({}, { __mode = "k" })

function K.GetBorder(frame)
	return frame[BORDER_KEY] or offFrame[frame]
end

-- Every border style is a folder holding the same set of files:
--   Border.tga           the eight cell border
--   Highlight.tga        laid out like Border.tga, its band in white with a
--                        soft halo, drawn ADD over the border on hover
--   ButtonHighlight.tga  single squares laid over a square button's icon as
--   ButtonPushed.tga     its own highlight and pushed textures
--   Corner.tga           the minimap button collector's corner piece, cut from
--                        Border.tga (Tools/minimap-corners.py) so it lies on
--                        the line, in the style's corner color
--
-- gold is Forever's own window trim (about RGB 130, 96, 52 in game) divided by
-- how bright the style's band reads on average, so the tinted band lands on the
-- trim. A band too dark to reach it gets the same hue at full strength. Blank
-- has no band, so its gold only shows on the hover glow.
--
-- size and offset place the band. Each cell is 32 px of art drawn size units
-- square, reaching from offset units inside the frame edge outwards. The inner
-- edge of most bands (half their peak strength) lands within a unit or two of
-- the frame edge, so the styles cover about the same share of an icon. Rounded
-- reaches about 3 in on purpose, so packed buttons and bars keep room between
-- them.
-- The cells hold 16 px of art at two texels each, so at size 16 a unit is one
-- art pixel. The art comes from Tools/border-grid.py, Tools/shestakui-border.py
-- and Tools/blizzard-border.py.
--
-- rest is the color a style has while Border Color is left at its default
-- white. The art of ShestakUI and Steel is light, so quality and class colors
-- are not dimmed with the muted line.
--
-- colored marks art with colors of its own (Tools/filigree-border.py), which
-- show while the border is white. A tint over them comes out muddy, so any
-- other color is laid on the art in gray.
local STYLES = {
	KkthnxUI = { size = 16, offset = -4, gold = { 0.96, 0.709, 0.384, 1 }, corner = { 0.45, 0.7, 1 } }, -- band 0.53
	KkthnxUI_Pixel = { size = 12, offset = -4, gold = { 0.586, 0.433, 0.234, 1 }, corner = { 0.4, 0.95, 0.62 } }, -- band 0.87
	AzeriteUI = { size = 16, offset = -3, gold = { 1, 0.738, 0.4, 1 }, corner = { 0.25, 0.85, 1 } }, -- band 0.45
	KkthnxUI_Blank = { size = 16, offset = -4, gold = { 0.586, 0.433, 0.234, 1 }, corner = { 1, 0.78, 0.35 } },
	KkthnxUI_Rounded = { size = 16, offset = -5, gold = { 1, 0.738, 0.4, 1 }, corner = { 0.74, 0.58, 1 } }, -- band 0.31
	ShestakUI = { size = 16, offset = -5, gold = { 0.51, 0.376, 0.204, 1 }, rest = { 0.37, 0.3, 0.3, 1 }, corner = { 1, 0.6, 0.22 } }, -- band 1
	ShestakUI_Shadow = { size = 16, offset = -5, gold = { 0.51, 0.376, 0.204, 1 }, rest = { 0.37, 0.3, 0.3, 1 }, corner = { 1, 0.66, 0.3 } }, -- band 1
	Blizzard = { size = 16, offset = -4, gold = { 0.714, 0.527, 0.286, 1 }, corner = { 0.8, 0.9, 1 } }, -- band 0.71
	KkthnxUI_Filigree = { size = 16, offset = -5, gold = { 0.784, 0.579, 0.314, 1 }, corner = { 1, 0.72, 0.6 }, colored = true }, -- band 0.65
	KkthnxUI_Steel = { size = 16, offset = -4, gold = { 0.65, 0.48, 0.26, 1 }, rest = { 0.675, 0.66, 0.62, 1 }, corner = { 1, 0.5, 0.45 } }, -- band 0.78
}

-- Read when it is used, because the profile is only read in on ADDON_LOADED.
-- From login on it stays what it was (K.LockBorderStyle), because borders keep
-- being made and a new style asks for a reload.
local sessionStyle

local function GetStyle()
	if sessionStyle then
		return sessionStyle
	end
	local style = C.General and C.General.BorderStyle
	if not STYLES[style] then
		style = "KkthnxUI"
	end
	return style
end

-- The style that is drawn, which can differ from the option until the reload.
K.GetBorderStyle = GetStyle

-- Called by the engine once the saved settings are in.
function K.LockBorderStyle()
	sessionStyle = GetStyle()
end

function K.GetBorderMedia(name)
	return K.MediaFolder .. "Border\\" .. GetStyle() .. "\\" .. name .. ".tga"
end

-- The default size. The style's own size and offset are applied per border when
-- it is made, after the profile has loaded.
K.BorderSize = 12

function K.GetBorderMetrics()
	local style = STYLES[GetStyle()]
	return style.size, style.offset
end

-- For a texture showing Corner.tga.
function K.GetCornerColor()
	return unpack(STYLES[GetStyle()].corner)
end

K.BorderRegistry = {}

local FALLBACK = { 1, 1, 1, 1 }

-- One table for every call.
local classColor = { 1, 1, 1, 1 }
local function ClassBorderColor()
	local c = K.ClassColor
	classColor[1], classColor[2], classColor[3] = c.r, c.g, c.b
	return classColor
end

-- The color every border rests at. Never cached, because the options window
-- replaces these tables when a setting changes.
function K.GetBorderColor()
	local general = C.General
	local style = STYLES[GetStyle()]
	if general and general.ForeverGold then
		return style.gold
	end
	if general and general.ClassBorder and K.ClassColor then
		return ClassBorderColor()
	end
	local color = (general and general.BorderColor) or FALLBACK
	if style.rest and color[1] == 1 and color[2] == 1 and color[3] == 1 then
		return style.rest
	end
	return color
end

-- r, g, b for an item quality above common, or the border color for common,
-- poor, unknown and secret ones. The fourth value says whether it is a quality
-- color.
function K.ItemQualityColor(quality)
	local common = Enum.ItemQuality and Enum.ItemQuality.Common or 1
	if not K.IsSecret(quality) and quality and quality > common and C_Item and C_Item.GetItemQualityColor then
		local r, g, b = C_Item.GetItemQualityColor(quality)
		if r then
			return r, g, b, true
		end
	end
	local c = K.GetBorderColor()
	return c[1], c[2], c[3], false
end

-- Tiling

local function GetTileCount(border, length)
	local size = border.__size or K.BorderSize
	if size == 0 then
		return 1
	end
	local offset = border.__offset or 0
	return (length + 2 * offset) / size
end

-- Top and bottom tile across the width, the sides down the height. Without a
-- readable height the sides keep the tiling they had.
local function UpdateTexCoords(border, across, down)
	border.TOP:SetTexCoord(0.25, across, 0.375, across, 0.25, 0, 0.375, 0)
	border.BOTTOM:SetTexCoord(0.375, across, 0.5, across, 0.375, 0, 0.5, 0)
	if down then
		border.LEFT:SetTexCoord(0, 0.125, 0, down)
		border.RIGHT:SetTexCoord(0.125, 0.25, 0, down)
	end
end

-- A negative offset pulls the corners inside the frame by that much.
local function PlaceCorners(border, offset)
	if border.__offset == offset then
		return
	end
	border.__offset = offset
	local p = border.__parent
	border.TOPLEFT:SetPoint("BOTTOMRIGHT", p, "TOPLEFT", -offset, offset)
	border.TOPRIGHT:SetPoint("BOTTOMLEFT", p, "TOPRIGHT", offset, offset)
	border.BOTTOMLEFT:SetPoint("TOPRIGHT", p, "BOTTOMLEFT", -offset, -offset)
	border.BOTTOMRIGHT:SetPoint("TOPLEFT", p, "BOTTOMRIGHT", offset, -offset)
end

-- Corners pulled in further than half the shorter side would cross and turn the
-- edges between them inside out (a 6 unit slider track under a style that pulls
-- in 8), so there the border is pushed out until they meet.
local function FitOffset(offset, width, height)
	if offset >= 0 then
		return offset
	end
	local short = width
	if not IsSecret(height) and height and height < short then
		short = height
	end
	if short > 0 and -offset > short / 2 then
		return -short / 2
	end
	return offset
end

local function OnResize(frame)
	local border = frame and K.GetBorder(frame)
	if not border then
		return
	end
	-- A widget tooltip can become a forbidden object, and GetWidth on it throws
	-- from tainted code.
	if frame.IsForbidden and frame:IsForbidden() then
		return
	end
	local width = frame:GetWidth()
	if IsSecret(width) then
		return
	end
	local height = frame:GetHeight()
	if border.__baseOffset then
		PlaceCorners(border, FitOffset(border.__baseOffset, width, height))
	end
	local down = not IsSecret(height) and height and GetTileCount(border, height) or nil
	UpdateTexCoords(border, GetTileCount(border, width), down)
end

-- The tile counts depend on the frame's size. An OnSizeChanged script on the
-- framed object itself would taint: Blizzard code resizes tooltips and
-- trackers, the engine runs the handler in the middle of that call, and the
-- rest of it is tainted. A child frame stretched over the object is resized by
-- the layout pass, outside any Blizzard function.
-- A frame this file made itself (ownHosts) is already such a child and carries
-- the script, which spares one frame per highlight.
local ownHosts = setmetatable({}, { __mode = "k" })

local function AttachSizeWatcher(frame)
	if ownHosts[frame] then
		frame:SetScript("OnSizeChanged", function()
			OnResize(frame)
		end)
		return
	end
	local watcher = CreateFrame("Frame", nil, frame)
	watcher:SetAllPoints(frame)
	watcher:EnableMouse(false)
	watcher:SetScript("OnSizeChanged", function()
		OnResize(frame)
	end)
end

-- Border methods

function Border:SetOffset(offset)
	if type(offset) ~= "number" then
		return
	end
	offset = K.Scale(offset)
	-- The offset asked for. OnResize may place the corners closer to the edge
	-- on a small frame, see FitOffset. They are placed here first, so a frame
	-- whose size cannot be read still gets its corners.
	self.__baseOffset = offset
	PlaceCorners(self, offset)

	OnResize(self.__parent)
end

function Border:SetTexture(texture)
	if type(texture) == "table" then
		self:SetVertexColor(unpack(texture))
		return
	end
	if type(texture) == "string" then
		self.TOPLEFT:SetTexture(texture)
		self.TOPRIGHT:SetTexture(texture)
		self.BOTTOMLEFT:SetTexture(texture)
		self.BOTTOMRIGHT:SetTexture(texture)
		self.TOP:SetTexture(texture, "REPEAT", "REPEAT")
		self.BOTTOM:SetTexture(texture, "REPEAT", "REPEAT")
		self.LEFT:SetTexture(texture, "REPEAT", "REPEAT")
		self.RIGHT:SetTexture(texture, "REPEAT", "REPEAT")
	end
end

function Border:SetSize(size)
	if type(size) ~= "number" then
		error("Border:SetSize() - size must be a number", 2)
	end
	size = K.Scale(size)
	self.__size = size

	self.TOPLEFT:SetSize(size, size)
	self.TOPRIGHT:SetSize(size, size)
	self.BOTTOMLEFT:SetSize(size, size)
	self.BOTTOMRIGHT:SetSize(size, size)
	self.TOP:SetHeight(size)
	self.BOTTOM:SetHeight(size)
	self.LEFT:SetWidth(size)
	self.RIGHT:SetWidth(size)

	OnResize(self.__parent)
end

-- Unknown (API missing or a secret answer) counts as secret, the safe side.
local function AurasSecret()
	if not (C_Secrets and C_Secrets.ShouldAurasBeSecret) then
		return true
	end
	local secret = C_Secrets.ShouldAurasBeSecret()
	return IsSecret(secret) or secret ~= false
end
K.AurasSecret = AurasSecret

-- The client forbids tainted code to color a border on a forbidden frame
-- (widget tooltips in battlegrounds) and on an aura button while auras are
-- secret (DenyTaintedAccessWhenAurasAreSecret, PvP). Neither shows on the
-- border's own textures, whose IsForbidden stays false, so the owning frame
-- and the aura mark are asked.
local function IsLocked(border)
	local parent = border.__parent
	if parent and parent.IsForbidden and parent:IsForbidden() then
		return true
	end
	if border.TOPLEFT:IsForbidden() then
		return true
	end
	local constrained = border.__aura
	if not constrained and parent and parent.HasAccessConstraints then
		local value = parent:HasAccessConstraints()
		constrained = IsSecret(value) or value
	end
	return constrained and AurasSecret() or false
end

-- For a border whose color the game sets on the textures itself, past
-- SetVertexColor below: aura buttons, by dispel school. Art with colors of its
-- own goes gray for good there. Returns the color for an aura without a school.
function K.PrepareEngineTint(border)
	local style, base = STYLES[GetStyle()], K.GetBorderColor()
	if style.colored then
		border.__engineTint = true
		if base[1] == 1 and base[2] == 1 and base[3] == 1 then
			base = style.gold
		end
		-- Called while the button is being made, when the client still allows
		-- colors even if auras are secret. The mark would stop this one as
		-- well.
		local aura = border.__aura
		border.__aura = nil
		border:SetVertexColor(base[1], base[2], base[3], 1)
		border.__aura = aura
	end
	return base
end

function Border:SetVertexColor(r, g, b, a)
	if IsLocked(self) then
		return
	end
	if STYLES[GetStyle()].colored then
		local tinted = self.__engineTint or IsSecret(r) or IsSecret(g) or IsSecret(b) or r ~= 1 or g ~= 1 or b ~= 1
		if self.__tinted ~= tinted then
			self.__tinted = tinted
			self:SetDesaturated(tinted)
		end
	end
	self.TOPLEFT:SetVertexColor(r, g, b, a)
	self.TOPRIGHT:SetVertexColor(r, g, b, a)
	self.BOTTOMLEFT:SetVertexColor(r, g, b, a)
	self.BOTTOMRIGHT:SetVertexColor(r, g, b, a)
	self.TOP:SetVertexColor(r, g, b, a)
	self.BOTTOM:SetVertexColor(r, g, b, a)
	self.LEFT:SetVertexColor(r, g, b, a)
	self.RIGHT:SetVertexColor(r, g, b, a)
end

local function AddProxy(method)
	Border[method] = function(self, ...)
		self.TOPLEFT[method](self.TOPLEFT, ...)
		self.TOPRIGHT[method](self.TOPRIGHT, ...)
		self.BOTTOMLEFT[method](self.BOTTOMLEFT, ...)
		self.BOTTOMRIGHT[method](self.BOTTOMRIGHT, ...)
		self.TOP[method](self.TOP, ...)
		self.BOTTOM[method](self.BOTTOM, ...)
		self.LEFT[method](self.LEFT, ...)
		self.RIGHT[method](self.RIGHT, ...)
	end
end

AddProxy("Hide")
AddProxy("Show")
AddProxy("SetShown")
AddProxy("SetAlpha")
AddProxy("SetIgnoreParentAlpha")
AddProxy("SetDrawLayer")
AddProxy("SetBlendMode")
AddProxy("SetDesaturated")

function Border:IsObjectType(t)
	return t == "Border"
end

-- Factory

function K.CreateBorder(frame, drawLayer, subLevel, keepOffFrame, isAura)
	local existing = K.GetBorder(frame)
	if existing then
		return existing
	end

	local border = setmetatable({ __parent = frame }, { __index = Border })
	local layer = type(drawLayer) == "string" and drawLayer or "OVERLAY"
	local sub = type(subLevel) == "number" and subLevel or 1

	local function CreateEdge(c1, c2, c3, c4)
		local tex = frame:CreateTexture(nil, layer, nil, sub)
		tex:SetTexCoord(c1, c2, c3, c4)
		-- The game's own snapping stays on. A frame can sit between two pixels,
		-- and the line would be smeared over both. The pieces are whole pixels
		-- wide, so they move together.
		return tex
	end

	border.TOPLEFT = CreateEdge(0.5, 0.625, 0, 1)
	border.TOPRIGHT = CreateEdge(0.625, 0.75, 0, 1)
	border.BOTTOMLEFT = CreateEdge(0.75, 0.875, 0, 1)
	border.BOTTOMRIGHT = CreateEdge(0.875, 1, 0, 1)
	border.TOP = CreateEdge(0.25, 0.375, 0, 1)
	border.BOTTOM = CreateEdge(0.375, 0.5, 0, 1)
	border.LEFT = CreateEdge(0, 0.125, 0, 1)
	border.RIGHT = CreateEdge(0.125, 0.25, 0, 1)

	border.TOP:SetPoint("TOPLEFT", border.TOPLEFT, "TOPRIGHT", 0, 0)
	border.TOP:SetPoint("TOPRIGHT", border.TOPRIGHT, "TOPLEFT", 0, 0)
	border.BOTTOM:SetPoint("BOTTOMLEFT", border.BOTTOMLEFT, "BOTTOMRIGHT", 0, 0)
	border.BOTTOM:SetPoint("BOTTOMRIGHT", border.BOTTOMRIGHT, "BOTTOMLEFT", 0, 0)
	border.LEFT:SetPoint("TOPLEFT", border.TOPLEFT, "BOTTOMLEFT", 0, 0)
	border.LEFT:SetPoint("BOTTOMLEFT", border.BOTTOMLEFT, "TOPLEFT", 0, 0)
	border.RIGHT:SetPoint("TOPRIGHT", border.TOPRIGHT, "BOTTOMRIGHT", 0, 0)
	border.RIGHT:SetPoint("BOTTOMRIGHT", border.BOTTOMRIGHT, "TOPRIGHT", 0, 0)

	AttachSizeWatcher(frame)

	if keepOffFrame then
		offFrame[frame] = border
	else
		frame[BORDER_KEY] = border
	end

	local size, offset = K.GetBorderMetrics()
	border:SetOffset(offset)
	border:SetSize(size)
	border:SetTexture(K.GetBorderMedia("Border"))
	-- Set here too, for borders made after the login refresh (a tooltip, a bag,
	-- a skinned window opened later).
	local color = K.GetBorderColor()
	border:SetVertexColor(color[1], color[2], color[3], color[4] or 1)
	-- Marks a border on a Blizzard aura button, see IsLocked. Set after the
	-- first color: the client locks the button only after its init callback, so
	-- that color is allowed and later ones may not be.
	border.__aura = isAura or nil

	K.BorderRegistry[#K.BorderRegistry + 1] = border
	return border
end

-- Highlight.tga drawn ADD as a second border over the real one. It has its own
-- child frame because a frame carries one border, and it keeps its tint when
-- the border color is refreshed. Returns the frame to Show and Hide.
function K.CreateHighlightBorder(frame, r, g, b, a)
	local host = CreateFrame("Frame", nil, frame)
	host:SetAllPoints(frame)
	host:SetFrameLevel(frame:GetFrameLevel() + 3)
	ownHosts[host] = true

	local glow = K.CreateBorder(host, "OVERLAY", 7)
	glow:SetTexture(K.GetBorderMedia("Highlight"))
	glow:SetBlendMode("ADD")
	K.SetBorderColor(glow, r or 1, g or 1, b or 1, a or 0.5)

	host.Glow = glow
	host:Hide()
	return host
end

-- The game shows and hides a button's own highlight and pushed textures, so
-- this is safe on secure action buttons in combat. Every style's band ends
-- within about a pixel of the frame edge, so one inset fits them all.
local function StateTexture(texture, file, blend, inset, r, g, b, a)
	texture:SetTexture(file)
	texture:SetTexCoord(0, 1, 0, 1)
	texture:SetDesaturated(false)
	texture:SetBlendMode(blend)
	texture:SetVertexColor(r, g, b, a)
	texture:SetAlpha(1)
	texture:ClearAllPoints()
	texture:SetPoint("TOPLEFT", texture:GetParent(), "TOPLEFT", inset, -inset)
	texture:SetPoint("BOTTOMRIGHT", texture:GetParent(), "BOTTOMRIGHT", -inset, inset)
end

-- A button we built has no state textures yet. Setting a file makes the game
-- create one.
local function GetState(button, kind, file)
	local get, set = button["Get" .. kind .. "Texture"], button["Set" .. kind .. "Texture"]
	if not get then
		return
	end
	local texture = get(button)
	if not texture and set then
		set(button, file)
		texture = get(button)
	end
	return texture
end

local CHECKED = { 0.965, 0.769, 0.259 }
local CHECKED_WASH = 0.25

-- A checked button gets a gold wash and a gold lit border. The client's own
-- checked texture is left empty: it draws at full strength whatever alpha its
-- color has, and the game sets its alpha itself on pet buttons.
-- Both are kept here and not on the button, since some of these are the game's
-- own pet and stance buttons.
local checkedGlow = setmetatable({}, { __mode = "k" })
local checkedWash = setmetatable({}, { __mode = "k" })

local function SyncChecked(button)
	local glow = checkedGlow[button]
	if glow then
		local on = button:GetChecked() and true or false
		glow:SetShown(on)
		checkedWash[button]:SetShown(on)
	end
end

local function LightWhenChecked(button, inset)
	if checkedGlow[button] then
		return
	end
	local wash = button:CreateTexture(nil, "ARTWORK", nil, 7)
	wash:SetColorTexture(CHECKED[1], CHECKED[2], CHECKED[3], CHECKED_WASH)
	wash:SetPoint("TOPLEFT", button, "TOPLEFT", inset, -inset)
	wash:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -inset, inset)
	wash:Hide()
	checkedWash[button] = wash
	checkedGlow[button] = K.CreateHighlightBorder(button, CHECKED[1], CHECKED[2], CHECKED[3], 1)
	-- A click flips the state in the client without SetChecked, so it is
	-- watched too.
	hooksecurefunc(button, "SetChecked", SyncChecked)
	button:HookScript("OnClick", SyncChecked)
	SyncChecked(button)
end

-- In place of the shared gold. Call it after K.StyleButtonStates.
function K.SetCheckedColor(button, r, g, b)
	local glow = checkedGlow[button]
	if glow then
		checkedWash[button]:SetColorTexture(r, g, b, CHECKED_WASH)
		K.SetBorderColor(glow.Glow, r, g, b, 1)
	end
end

function K.StyleButtonStates(button, inset)
	inset = inset or 1
	-- The inner glow alone is only a pixel or two wide on a small button, and
	-- the border covers most of it.
	K.AddBorderHover(button, 1, 1, 1, 0.5)
	local file = K.GetBorderMedia("ButtonHighlight")
	local highlight = GetState(button, "Highlight", file)
	if highlight then
		StateTexture(highlight, file, "ADD", inset, 1, 1, 1, 0.5)
	end
	-- Just above the icon (icons sit at ARTWORK or below), like the checked
	-- wash, and under the border and text on OVERLAY.
	file = K.GetBorderMedia("ButtonPushed")
	local pushed = GetState(button, "Pushed", file)
	if pushed then
		StateTexture(pushed, file, "BLEND", inset, 1, 1, 1, 1)
		pushed:SetDrawLayer("ARTWORK", 7)
	end
	if button.GetCheckedTexture then
		local checked = button:GetCheckedTexture()
		if checked then
			checked:SetTexture(nil)
		end
		LightWhenChecked(button, inset)
	end
end

-- For a button another addon skins from here on (Masque). The checked marks are
-- forgotten, so nothing brings them back.
function K.ReleaseButtonArt(button)
	local border = K.GetBorder(button)
	if border then
		border:Hide()
	end
	-- Its own hover script shows it, so it is made invisible and not hidden.
	if button.KKUI_HoverGlow then
		button.KKUI_HoverGlow:SetAlpha(0)
	end
	if checkedGlow[button] then
		checkedGlow[button]:Hide()
		checkedWash[button]:Hide()
		checkedGlow[button], checkedWash[button] = nil, nil
	end
end

-- For controls that are not square icon buttons. hoverFrame is what the mouse
-- is over when that is not the bordered frame itself, such as a slider over its
-- track. A disabled control does not light.
function K.AddBorderHover(frame, r, g, b, a, hoverFrame)
	if frame.KKUI_HoverGlow then
		return frame.KKUI_HoverGlow
	end
	hoverFrame = hoverFrame or frame
	local glow = K.CreateHighlightBorder(frame, r, g, b, a)
	frame.KKUI_HoverGlow = glow
	hoverFrame:HookScript("OnEnter", function(self)
		if self.IsEnabled and not self:IsEnabled() then
			return
		end
		glow:Show()
	end)
	hoverFrame:HookScript("OnLeave", function()
		glow:Hide()
	end)
	if hoverFrame.HasScript and hoverFrame:HasScript("OnDisable") then
		hoverFrame:HookScript("OnDisable", function()
			glow:Hide()
		end)
	end
	return glow
end

-- Textures drawn in the border color without being a border (the dropdown
-- arrow). They follow color changes like the borders do. __customColor on a
-- texture takes it out of that for a while.
K.BorderTinted = setmetatable({}, { __mode = "k" })

function K.TintWithBorder(texture)
	K.BorderTinted[texture] = true
	local color = K.GetBorderColor()
	texture:SetVertexColor(color[1], color[2], color[3], color[4] or 1)
end

-- A backdrop frame a few pixels outside the target whose only art is a fuzzy
-- edge glow, for places where the border is too heavy, such as nameplates.
local SHADOW_TEXTURE = K.MediaFolder .. "Textures\\GlowShadow.blp"

function K.CreateShadow(frame, size, r, g, b, a)
	if frame.KKUI_Shadow then
		return frame.KKUI_Shadow
	end
	local anchor = frame
	if frame:IsObjectType("Texture") then
		anchor = frame:GetParent()
	end
	local offset = size or 4
	local shadow = CreateFrame("Frame", nil, anchor, "BackdropTemplate")
	shadow:SetPoint("TOPLEFT", frame, "TOPLEFT", -offset, offset)
	shadow:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", offset, -offset)
	shadow:SetFrameLevel(math.max(0, anchor:GetFrameLevel() - 1))
	shadow:SetBackdrop({ edgeFile = SHADOW_TEXTURE, edgeSize = offset + 1 })
	shadow:SetBackdropBorderColor(r or 0, g or 0, b or 0, a or 1)
	frame.KKUI_Shadow = shadow
	return shadow
end

-- Does nothing on a frame without a shadow.
function K.SetShadowColor(frame, r, g, b, a)
	local shadow = frame and frame.KKUI_Shadow
	if shadow then
		shadow:SetBackdropBorderColor(r, g, b, a or 1)
	end
end

function K.CreateBackdrop(frame, colorTable)
	if frame.KKUI_Background then
		return frame
	end
	local c = colorTable or { 0.06, 0.06, 0.06, 0.9 }
	K.CreateBackground(frame, c[1], c[2], c[3], c[4])
	K.CreateBorder(frame)
	return frame
end

-- Gives a border a color of its own (quality, threat, hover, dispel school),
-- which a change of the configured color leaves alone until K.ResetBorderColor.
-- Any other color has to go through here, or the next refresh paints over it.
function K.SetBorderColor(border, r, g, b, a)
	if not border then
		return
	end
	border.__customColor = true
	border:SetVertexColor(r, g, b, a or 1)
end

-- Tints a border to an item quality above common, or puts it back to the
-- configured color. Returns whether it got a quality color.
function K.SetQualityBorder(border, quality)
	if not border then
		return false
	end
	local r, g, b, isQuality = K.ItemQualityColor(quality)
	if isQuality then
		K.SetBorderColor(border, r, g, b, 1)
	else
		K.ResetBorderColor(border)
	end
	return isQuality
end

-- For when something that owned the color for a while (threat, dispel school)
-- lets go of it.
function K.ResetBorderColor(border)
	if not border then
		return
	end
	border.__customColor = nil
	local color = K.GetBorderColor()
	border:SetVertexColor(color[1], color[2], color[3], color[4] or 1)
end

function K.RefreshBorderColors()
	local color = K.GetBorderColor()
	for _, border in ipairs(K.BorderRegistry) do
		if not border.__customColor and not border.__engineTint then
			border:SetVertexColor(color[1], color[2], color[3], color[4] or 1)
		end
	end
	for texture in pairs(K.BorderTinted) do
		if not texture.__customColor and not texture:IsForbidden() then
			texture:SetVertexColor(color[1], color[2], color[3], color[4] or 1)
		end
	end
end
