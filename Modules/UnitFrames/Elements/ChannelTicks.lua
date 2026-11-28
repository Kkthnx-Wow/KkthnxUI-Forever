--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/UnitFrames/Elements/ChannelTicks.lua
	Purpose:
		Tick marks on the player castbar while channelling, one line where each
		damage, heal or missile lands, so you can see whether stopping a channel
		early still gets the next tick.

		The tick counts below come from the Forever client's own spell tables
		(channel duration divided by the aura period), read from build
		1.60.1.71139. No talent, rune, set bonus or haste changes the count on
		Forever. The only duration or period modifiers in the data have no player
		source, and none of these channels is flagged for haste.

		Only the player's bar gets ticks. Every other unit's cast info is secret
		on Forever, so its spell is unknown.

		Pushback moves the channel's end, not the server's tick beat, so a tick
		is placed by when it is due after the channel started and dropped once
		it falls past the new end. The bar is redrawn on every channel update.
-----------------------------------------------------------------------------]]

local K = KkthnxUI[1]

local Module = K:GetModule("UnitFrames")

local UnitChannelInfo = UnitChannelInfo
local IsSecret = K.IsSecret

-- spellID -> number of ticks over the full channel.
local TICKS = {
	-- Druid
	[740] = 5, -- Tranquility (Rank 1), 10s every 2s
	[8918] = 5, -- Tranquility (Rank 2)
	[9862] = 5, -- Tranquility (Rank 3)
	[9863] = 5, -- Tranquility (Rank 4)
	[16914] = 10, -- Hurricane (Rank 1), 10s every 1s
	[17401] = 10, -- Hurricane (Rank 2)
	[17402] = 10, -- Hurricane (Rank 3)

	-- Hunter
	[1510] = 6, -- Volley (Rank 1), 6s every 1s
	[14294] = 6, -- Volley (Rank 2)
	[14295] = 6, -- Volley (Rank 3)
	[136] = 5, -- Mend Pet (Rank 1), 5s every 1s
	[3111] = 5, -- Mend Pet (Rank 2)
	[3661] = 5, -- Mend Pet (Rank 3)
	[3662] = 5, -- Mend Pet (Rank 4)
	[13542] = 5, -- Mend Pet (Rank 5)
	[13543] = 5, -- Mend Pet (Rank 6)
	[13544] = 5, -- Mend Pet (Rank 7)

	-- Mage
	[10] = 8, -- Blizzard (Rank 1), 8s every 1s
	[6141] = 8, -- Blizzard (Rank 2)
	[8427] = 8, -- Blizzard (Rank 3)
	[10185] = 8, -- Blizzard (Rank 4)
	[10186] = 8, -- Blizzard (Rank 5)
	[10187] = 8, -- Blizzard (Rank 6)
	[5143] = 3, -- Arcane Missiles (Rank 1), 3s every 1s
	[5144] = 4, -- Arcane Missiles (Rank 2), 4s every 1s
	[5145] = 5, -- Arcane Missiles (Rank 3), 5s every 1s
	[8416] = 5, -- Arcane Missiles (Rank 4)
	[8417] = 5, -- Arcane Missiles (Rank 5)
	[10211] = 5, -- Arcane Missiles (Rank 6)
	[10212] = 5, -- Arcane Missiles (Rank 7)
	[25345] = 5, -- Arcane Missiles (Rank 8)
	[401417] = 3, -- Regeneration, 3s every 1s
	[412510] = 3, -- Mass Regeneration, 3s every 1s
	-- Evocation is left out on purpose. Its mana arrives on the normal regen
	-- beat, not on its 1s dummy period, so lines would not match the gains.

	-- Priest
	[15407] = 3, -- Mind Flay (Rank 1), 3s every 1s
	[17311] = 3, -- Mind Flay (Rank 2)
	[17312] = 3, -- Mind Flay (Rank 3)
	[17313] = 3, -- Mind Flay (Rank 4)
	[17314] = 3, -- Mind Flay (Rank 5)
	[18807] = 3, -- Mind Flay (Rank 6)
	[413259] = 6, -- Mind Sear, 6s every 1s
	[10797] = 6, -- Starshards (Rank 1), 6s every 1s
	[19296] = 6, -- Starshards (Rank 2)
	[19299] = 6, -- Starshards (Rank 3)
	[19302] = 6, -- Starshards (Rank 4)
	[19303] = 6, -- Starshards (Rank 5)
	[19304] = 6, -- Starshards (Rank 6)
	[19305] = 6, -- Starshards (Rank 7)
	-- Penance is a cast that hands off to a 2s channel ticking every 1s, plus
	-- a bolt as it starts. Both the cast and the channel IDs are listed, since
	-- which one the channel reports is not confirmed.
	[402174] = 2, -- Penance (Rank 1)
	[1240720] = 2, -- Penance (Rank 2)
	[1240721] = 2, -- Penance (Rank 3)
	[1316995] = 2, -- Penance (Rank 4)
	[402261] = 2, -- Penance channel (Rank 1)
	[402277] = 2, -- Penance channel (Rank 1)
	[1240732] = 2, -- Penance channel (Rank 2)
	[1240734] = 2, -- Penance channel (Rank 2)
	[1240733] = 2, -- Penance channel (Rank 3)
	[1240736] = 2, -- Penance channel (Rank 3)
	[1316992] = 2, -- Penance channel (Rank 4)
	[1316994] = 2, -- Penance channel (Rank 4)

	-- Warlock
	[689] = 5, -- Drain Life (Rank 1), 5s every 1s
	[699] = 5, -- Drain Life (Rank 2)
	[709] = 5, -- Drain Life (Rank 3)
	[7651] = 5, -- Drain Life (Rank 4)
	[11699] = 5, -- Drain Life (Rank 5)
	[11700] = 5, -- Drain Life (Rank 6)
	[5138] = 5, -- Drain Mana (Rank 1), 5s every 1s
	[6226] = 5, -- Drain Mana (Rank 2)
	[11703] = 5, -- Drain Mana (Rank 3)
	[11704] = 5, -- Drain Mana (Rank 4)
	[1120] = 5, -- Drain Soul (Rank 1), 15s every 3s
	[8288] = 5, -- Drain Soul (Rank 2)
	[8289] = 5, -- Drain Soul (Rank 3)
	[11675] = 5, -- Drain Soul (Rank 4)
	[755] = 10, -- Health Funnel (Rank 1), 10s every 1s
	[3698] = 10, -- Health Funnel (Rank 2)
	[3699] = 10, -- Health Funnel (Rank 3)
	[3700] = 10, -- Health Funnel (Rank 4)
	[11693] = 10, -- Health Funnel (Rank 5)
	[11694] = 10, -- Health Funnel (Rank 6)
	[11695] = 10, -- Health Funnel (Rank 7)
	[1949] = 15, -- Hellfire (Rank 1), 15s every 1s
	[11683] = 15, -- Hellfire (Rank 2)
	[11684] = 15, -- Hellfire (Rank 3)
	[5740] = 4, -- Rain of Fire (Rank 1), 8s every 2s
	[6219] = 4, -- Rain of Fire (Rank 2)
	[11677] = 4, -- Rain of Fire (Rank 3)
	[11678] = 4, -- Rain of Fire (Rank 4)
	[1316697] = 6, -- Wrack (Rank 1), 6s every 1s

	-- Racial
	[1260270] = 5, -- Rapid Regeneration (Troll), 6s every 1.2s

	-- First Aid, every bandage heals once a second
	[746] = 6, -- Linen Bandage
	[1159] = 6, -- Heavy Linen Bandage
	[3267] = 7, -- Wool Bandage
	[3268] = 7, -- Heavy Wool Bandage
	[7926] = 8, -- Silk Bandage
	[7927] = 8, -- Heavy Silk Bandage
	[23569] = 8, -- Heavy Silk Bandage (battleground)
	[24412] = 8, -- Heavy Silk Bandage (battleground)
	[1290867] = 8, -- Heavy Silk Bandage (Forever)
	[10838] = 8, -- Mageweave Bandage
	[10839] = 8, -- Heavy Mageweave Bandage
	[23568] = 8, -- Heavy Mageweave Bandage (battleground)
	[24413] = 8, -- Heavy Mageweave Bandage (battleground)
	[1290863] = 8, -- Heavy Mageweave Bandage (Forever)
	[18608] = 8, -- Runecloth Bandage
	[18610] = 8, -- Heavy Runecloth Bandage
	[23567] = 8, -- Warsong Gulch Runecloth Bandage
	[23696] = 8, -- Alterac Heavy Runecloth Bandage
	[24414] = 8, -- Arathi Basin Runecloth Bandage
	[1290865] = 8, -- Heavy Runecloth Bandage (Forever)
	[470345] = 8, -- First Aid (Rank 11)
	[30020] = 10, -- First Aid, 10s every 1s

	-- Items
	[13183] = 10, -- Goblin Dragon Gun, 10s every 1s
	[17447] = 10, -- Circle of Flame, 10s every 1s
	[462858] = 10, -- Circle of Flame
	[435167] = 10, -- Miniaturized Combustion Chamber, 10s every 1s
	[1213297] = 6, -- Badge of the Swarmguard, 6s every 1s
	[9632] = 3, -- Bladestorm, 9s every 3s
	[1231547] = 6, -- Bladestorm, 9s every 1.5s
	[363881] = 5, -- CHUG! CHUG! CHUG! CHUG!, 5s every 1s
	[7914] = 3, -- Capture Spirit, 9s every 3s
	[16627] = 3, -- Capture Felhound Spirit
	[16628] = 3, -- Capture Infernal Spirit
	[24828] = 3, -- Shatter Soul Gem, 3s every 1s
	[434851] = 4, -- Minor Evocation, 4s every 1s
}

-- Dark lines read on the gold and green fill, which is where the ticks still to
-- come sit, since a channel drains toward the left.
local TICK_R, TICK_G, TICK_B, TICK_A = 0, 0, 0, 0.75

local Ticks = {}
Module.ChannelTicks = Ticks

function Ticks.Attach(cast)
	cast.__ticks = {}
end

local function HideFrom(lines, first)
	for i = first, #lines do
		lines[i]:Hide()
	end
end

function Ticks.Hide(cast)
	local lines = cast.__ticks
	if not lines then
		return
	end
	HideFrom(lines, 1)
	cast.__tickSpell = nil
	cast.__tickStart = nil
	cast.__tickPeriod = nil
end

local function GetLine(cast, i)
	local lines = cast.__ticks
	local line = lines[i]
	if not line then
		-- Over the fill and the latency zone, under the spark and the text.
		line = cast:CreateTexture(nil, "ARTWORK", nil, 3)
		line:SetColorTexture(TICK_R, TICK_G, TICK_B, TICK_A)
		lines[i] = line
	end
	return line
end

-- isStart is true from the cast start callback, where the tick beat is taken
-- from the fresh channel. A channel update keeps the first beat.
function Ticks.Update(cast, unit, isStart)
	local lines = cast.__ticks
	if not lines then
		return
	end

	local name, _, _, startMS, endMS, _, _, spellID, isEmpowered = UnitChannelInfo(unit)
	if not name or IsSecret(name) or IsSecret(startMS) or IsSecret(endMS) or IsSecret(spellID) or isEmpowered then
		Ticks.Hide(cast)
		return
	end

	local count = TICKS[spellID]
	local span = endMS - startMS
	if not count or count < 2 or span <= 0 then
		Ticks.Hide(cast)
		return
	end

	if isStart or cast.__tickSpell ~= spellID or not cast.__tickStart then
		cast.__tickSpell = spellID
		cast.__tickStart = startMS
		cast.__tickPeriod = span / count
	end

	local width = cast:GetWidth()
	if not width or width <= 0 then
		HideFrom(lines, 1)
		return
	end

	local reverse = cast:GetReverseFill()
	local lineWidth = 2 * (K.Mult or 1)
	local start, period = cast.__tickStart, cast.__tickPeriod
	local shown = 0
	for i = 1, count - 1 do
		local due = start + i * period
		-- A tick pushed past the new end will never land. One ms of slack keeps
		-- the last real tick from flickering against rounding.
		if due > startMS and due < endMS - 1 then
			shown = shown + 1
			-- The bar shows time left, so a tick sits where the fill edge will be
			-- when it lands.
			local x = width * (endMS - due) / span
			local line = GetLine(cast, shown)
			line:SetWidth(lineWidth)
			line:ClearAllPoints()
			if reverse then
				line:SetPoint("TOP", cast, "TOPRIGHT", -x, 0)
				line:SetPoint("BOTTOM", cast, "BOTTOMRIGHT", -x, 0)
			else
				line:SetPoint("TOP", cast, "TOPLEFT", x, 0)
				line:SetPoint("BOTTOM", cast, "BOTTOMLEFT", x, 0)
			end
			line:Show()
		end
	end
	HideFrom(lines, shown + 1)
end

-- Exposed for the offline test only.
Ticks.TICKS = TICKS
