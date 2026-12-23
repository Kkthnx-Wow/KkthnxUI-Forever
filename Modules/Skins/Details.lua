--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Skins/Details.lua
	Purpose:
		A skin for the Details damage meter addon. It is registered through the
		public Details:InstallSkin(name, table), so nothing is hooked, and it
		only shows once a window picks it.

		A Details skin carries dozens of nested properties that change between
		versions. This copies one of Details' own skins at install time and
		overrides only the look, so every key the installed version needs is there.

		Details resolves bar textures and fonts by LibSharedMedia name and
		overwrites its own file fields from that name, so the overrides use
		names rather than file paths.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:NewModule("DetailsSkin")

local _G = _G

local SKIN_NAME = "KkthnxUI"

-- The skin to copy, a clean one with no wallpaper art.
local BASE_SKIN = "Minimalistic v2"

-- The LibSharedMedia names the skin points at. The statusbar is already shared
-- by Core/Media.lua. The font is shared elsewhere under the generic "Normal",
-- so it gets its own name here.
local MEDIA_NAME = "KkthnxUI"

local function RegisterFont()
	local LSM = K.LibSharedMedia
	if LSM then
		LSM:Register("font", MEDIA_NAME, K.GetFont(C.General and C.General.Font))
	end
end

local function Rgba(color, alpha)
	return { color[1], color[2], color[3], alpha or 1 }
end

local function BuildSkin(Details)
	local base = Details.skins and Details.skins[BASE_SKIN]
	if not base then
		return nil
	end

	local skin = K.DeepCopy(base)
	skin.author = "Kkthnx"
	skin.version = K.Version
	skin.site = "https://github.com/Kkthnx-Wow/KkthnxUI"
	skin.desc = L["Matches the KkthnxUI palette: a dark panel, class-colored bars, and our bar texture and font."]

	-- Rebuilt each session, never cached into Details' saved data.
	skin.no_cache = true
	skin.is_cached_skin = nil
	skin.skin_options = nil

	local colors = K.Colors
	local props = skin.instance_cprops or {}
	skin.instance_cprops = props

	props.skin = SKIN_NAME

	-- Window body, mostly opaque, no sidebars or status bar.
	props.bg_r, props.bg_g, props.bg_b = colors.voidDark[1], colors.voidDark[2], colors.voidDark[3]
	props.bg_alpha = 0.9
	props.color = { 1, 1, 1, 1 }
	props.show_sidebars = false
	props.show_statusbar = false
	if type(props.wallpaper) == "table" then
		props.wallpaper.enabled = false
	end

	-- Bars, class colored with a dark track behind them.
	local row = props.row_info or {}
	props.row_info = row
	row.texture = MEDIA_NAME
	row.texture_background = MEDIA_NAME
	row.texture_class_colors = true
	row.texture_background_class_color = false
	row.fixed_texture_background_color = Rgba(colors.voidDark, 0.55)
	row.height = 18
	row.space = row.space or {}
	row.space.between = 2

	-- Bar text, outlined so it holds up on any class color.
	row.font_face = MEDIA_NAME
	row.font_size = 12
	row.textL_class_colors = false
	row.textR_class_colors = false
	row.fixed_text_color = Rgba(colors.offWhite)
	row.textL_outline = true
	row.textR_outline = true

	-- The border art for a bar lives in a Details media set of its own.
	if type(row.backdrop) == "table" then
		row.backdrop.enabled = false
	end

	local title = props.attribute_text or {}
	props.attribute_text = title
	title.enabled = true
	title.text_face = MEDIA_NAME
	title.text_size = 12
	title.text_color = Rgba(colors.accent)
	title.shadow = true

	if type(skin.micro_frames) == "table" then
		skin.micro_frames.font = MEDIA_NAME
		skin.micro_frames.color = Rgba(colors.offWhite, 0.8)
	end

	return skin
end

local function Install()
	local Details = _G.Details
	if not (Details and Details.InstallSkin) then
		return false
	end

	RegisterFont()

	local skin = BuildSkin(Details)
	if not skin then
		return false
	end
	return Details:InstallSkin(SKIN_NAME, skin)
end

-- Offered from our own config, so nobody has to pick the skin in each window's
-- options. Returns how many windows were changed.
function Module:ApplyToAll()
	local Details = _G.Details
	if not (Details and Details.GetNumInstances) then
		return 0
	end
	if not (Details.skins and Details.skins[SKIN_NAME]) then
		Install()
		-- The base skin can be missing from a Details version, and then there
		-- is no skin of ours to switch a window to.
		if not (Details.skins and Details.skins[SKIN_NAME]) then
			return 0
		end
	end

	local applied = 0
	for id = 1, Details:GetNumInstances() do
		local instance = Details:GetInstance(id)
		if instance and instance:IsEnabled() then
			instance:ChangeSkin(SKIN_NAME)
			applied = applied + 1
		end
	end
	return applied
end

function Module:OnEnable()
	if not C.Skins.Details then
		return
	end

	-- Details may load before or after this addon.
	K.OnAddOnLoaded("Details", Install)
end
