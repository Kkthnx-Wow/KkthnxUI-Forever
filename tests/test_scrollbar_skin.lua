-- The shared grip and the scroll bar look (Core/Skins.lua), used by the options
-- window, the dialogs, the chat copy window, the bug report and the death log.

local env = sandbox.env
sandbox:loadCore()
sandbox:setupConfig()
local K = env.KkthnxUI[1]

local function Spy(thumb)
	rawset(thumb, "SetTexCoord", function(self, ...)
		rawset(self, "coords", { ... })
	end)
	rawset(thumb, "SetVertexColor", function(self, ...)
		rawset(self, "tint", { ... })
	end)
	rawset(thumb, "coords", false)
	rawset(thumb, "tint", false)
	return thumb
end
local function Tinted(thumb, color)
	return thumb.tint and thumb.tint[1] == color[1] and thumb.tint[2] == color[2] and thumb.tint[3] == color[3]
end

local grip = Spy(env.UIParent:CreateTexture())
K.SetGripThumb(grip)
check(grip:GetWidth() == 12 and grip:GetHeight() == 22, "the grip is 12 by 22")
local cell, cut = K.IconCoords["grip-tall"], grip.coords
check(cut[1] > cell[1] and cut[2] < cell[2] and cut[3] == cell[3] and cut[4] == cell[4], "only the sides of its cell are cut")
check(math.abs((cut[2] - cut[1]) / (cut[4] - cut[3]) - 12 / 22) < 1e-6, "cut to the grip's shape, so it is not squeezed")

local LEVEL = 5
local function Bar()
	local bar = env.CreateFrame("Slider", nil, env.UIParent)
	rawset(bar, "GetFrameLevel", function()
		return LEVEL
	end)
	rawset(bar, "IsEnabled", function()
		return true
	end)
	bar.ScrollUpButton = false
	bar.ScrollDownButton = false
	bar.ThumbTexture = Spy(bar:CreateTexture())
	return bar
end
-- The sandbox gives every frame the same level, so here they are kept.
local realCreate = env.CreateFrame
env.CreateFrame = function(...)
	local frame = realCreate(...)
	local level = 1
	rawset(frame, "SetFrameLevel", function(_, value)
		level = value
	end)
	rawset(frame, "GetFrameLevel", function()
		return level
	end)
	return frame
end
sandbox:load("Core/Border.lua")
sandbox:load("Core/Skins.lua")

local bar = Bar()
local before = #sandbox.frames
K.SkinScrollBar(bar)
local thumb, track = bar.ThumbTexture, nil
for i = before + 1, #sandbox.frames do
	if sandbox.frames[i].__parent == bar and sandbox.frames[i].__type == "Frame" then
		track = sandbox.frames[i]
	end
end
check(track ~= nil and track:GetFrameLevel() == LEVEL - 1, "the track is a level below the bar")
check(track.KKUI_HoverGlow:GetFrameLevel() < LEVEL, "its glow does not cover the grip")
check(thumb:GetWidth() == 18 and thumb:GetHeight() == 33, "the grip is half again as large as on a slider")
check(Tinted(thumb, K.Colors.info), "light blue at rest")
bar.__scripts.OnEnter(bar)
check(Tinted(thumb, K.Colors.text) and track.KKUI_HoverGlow:IsShown(), "white and lit under the pointer")
bar.__scripts.OnLeave(bar)
check(Tinted(thumb, K.Colors.info) and not track.KKUI_HoverGlow:IsShown(), "and back after it")

before = #sandbox.frames
K.SkinScrollBar(bar)
check(#sandbox.frames == before, "a bar is skinned once")

local short = Bar()
K.SkinScrollBar(short, 1)
check(short.ThumbTexture:GetHeight() == 22, "a short bar can ask for a smaller grip")

local bare = Bar()
bare.ThumbTexture = false
rawset(bare, "GetThumbTexture", function() end)
check(pcall(K.SkinScrollBar, bare), "a bar without a thumb is fine")
check(#sandbox.errors == 0, "no errors")
