-- The profession rank bar skin (Skins/Professions.lua). Blizzard's bar is an
-- art strip under a mask, so the skin hides that art and lays a StatusBar of
-- ours over it, in the configured texture and a colour per profession.

local env = sandbox.env
env.Enum = {
	Profession = {
		FirstAid = 0,
		Blacksmithing = 1,
		Leatherworking = 2,
		Alchemy = 3,
		Herbalism = 4,
		Cooking = 5,
		Mining = 6,
		Tailoring = 7,
		Engineering = 8,
		Enchanting = 9,
		Fishing = 10,
		Skinning = 11,
		Jewelcrafting = 12,
		Inscription = 13,
		Archaeology = 14,
	},
}
sandbox:loadCore()
sandbox:setupConfig()
local K, C = env.KkthnxUI[1], env.KkthnxUI[2]
K.CreateBorder = function() end

check(C.Skins.Professions == true, "the skin is on by default")

-- Record what the skin does to the textures and status bars it touches.
sandbox.onCreateFrame = function(frame)
	rawset(frame, "SetStatusBarTexture", function(self, texture)
		rawset(self, "__barTexture", texture)
	end)
	rawset(frame, "SetStatusBarColor", function(self, r, g, b)
		rawset(self, "__barColor", { r, g, b })
	end)
	rawset(frame, "SetValue", function(self, v)
		rawset(self, "__value", v)
	end)
end

local loaded = {}
env.EventUtil = {
	ContinueOnAddOnLoaded = function(name, fn)
		loaded[name] = fn
	end,
}

local function RankBar(parent)
	local bar = sandbox.newFrame(sandbox, "Frame", nil, parent)
	bar.Rank = sandbox.newFrame(sandbox, "Frame", nil, bar)
	bar.Rank.Text = bar.Rank:CreateFontString()
	bar.Background = bar:CreateTexture()
	bar.Border = bar:CreateTexture()
	bar.Fill = bar:CreateTexture()
	bar.Flare = bar:CreateTexture()
	bar.updates = 0
	bar.Update = function(self, info)
		self.updates = self.updates + 1
		self.Rank.Text:SetText(info.professionName .. " " .. info.skillLevel .. "/" .. info.maxSkillLevel)
		self.Flare:Show()
	end
	return bar
end

-- The professions window as Forever builds it: a book page with five slots
-- and a crafting page with one rank bar.
local window = sandbox.newFrame(sandbox, "Frame", "ProfessionsFrame", env.UIParent)
window.BookPage = sandbox.newFrame(sandbox, "Frame", nil, window)
local content = sandbox.newFrame(sandbox, "Frame", nil, window.BookPage)
window.BookPage.ProfessionsContentFrame = content
for _, key in ipairs({ "PrimaryProfession1", "PrimaryProfession2", "SecondaryProfession1", "SecondaryProfession2", "SecondaryProfession3" }) do
	content[key] = sandbox.newFrame(sandbox, "Frame", nil, content)
	content[key].StatusBar = RankBar(content[key])
end
window.CraftingPage = sandbox.newFrame(sandbox, "Frame", nil, window)
window.CraftingPage.RankBar = RankBar(window.CraftingPage)
rawset(window, "OrdersPage", false)

sandbox:load("Modules/Skins/Professions.lua")
local Module = sandbox:module("ProfessionsSkin")
Module:OnEnable()
check(type(loaded.Blizzard_Professions) == "function", "waits for the professions window to load")
loaded.Blizzard_Professions()

-- Colour lookup.
local skinning = Module.ColorFor({ profession = 11 })
check(skinning == Module.Colors[11], "Skinning is found by its profession enum")
check(Module.ColorFor({ professionID = 165 }) == Module.Colors[2], "Leatherworking is found by its skill line when the enum is missing")
check(Module.ColorFor({ professionID = 99999, parentProfessionID = 186 }) == Module.Colors[6], "a child skill line falls back to its parent's")
check(Module.ColorFor({ professionID = 99999 }) == K.Colors.accent, "an unknown profession takes the accent colour")
check(Module.ColorFor(nil) == K.Colors.accent, "missing info takes the accent colour")
check(Module.ColorFor({ profession = 11, professionName = "Leatherworking" }) == skinning, "the name is never used")

-- Every profession on the list has its own colour.
local seen, count = {}, 0
for id, color in pairs(Module.Colors) do
	count = count + 1
	local key = string.format("%.2f %.2f %.2f", color[1], color[2], color[3])
	check(not seen[key], "profession " .. id .. " has a colour of its own")
	seen[key] = true
end
check(count == 15, "every Enum.Profession value has a colour")

-- The hook: after Blizzard's update, our bar shows the configured texture,
-- the profession's colour and the skill ratio, and Blizzard's art is hidden.
local slot = content.PrimaryProfession1.StatusBar
slot:Update({ profession = 11, professionID = 393, professionName = "Skinning", skillLevel = 94, maxSkillLevel = 150, skillModifier = 0 })
check(slot.updates == 1, "Blizzard's update still runs")
check(slot.Rank.Text:GetText() == "Skinning 94/150", "the rank text is Blizzard's own")

local ours
for _, frame in ipairs(sandbox.frames) do
	if frame.__type == "StatusBar" and frame:GetParent() == slot then
		ours = frame
	end
end
check(ours ~= nil, "a status bar of ours sits on the rank bar")
check(ours.__barTexture == K.GetTexture(C.Unitframe.Texture), "it uses the configured bar texture")
check(ours.__barColor and ours.__barColor[1] == skinning[1] and ours.__barColor[3] == skinning[3], "it takes the Skinning colour")
check(math.abs((ours.__value or 0) - 94 / 150) < 1e-6, "it fills to the skill ratio")
check(slot.Fill:GetAlpha() == 0 and slot.Border:GetAlpha() == 0 and slot.Background:GetAlpha() == 0, "Blizzard's art fill, plate and frame are hidden")
check(not slot.Flare:IsShown(), "the flare Blizzard shows again is hidden after each update")

-- An empty cap does not divide by zero, and the bar stays empty.
slot:Update({ profession = 2, professionName = "Leatherworking", skillLevel = 0, maxSkillLevel = 0, skillModifier = 0 })
check(ours.__value == 0, "a zero cap leaves the bar empty")
check(ours.__barColor[1] == Module.Colors[2][1], "the colour follows a new profession")

-- The crafting page bar is styled too.
check(window.CraftingPage.RankBar.Fill:GetAlpha() == 0, "the crafting page rank bar is styled")
