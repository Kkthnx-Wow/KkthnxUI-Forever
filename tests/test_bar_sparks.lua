-- K.SetSpark: the art follows the height of the bar, and a spark kept inside its
-- bar is never taller than it.
local K, C = sandbox:loadCore()
sandbox:setupConfig({})
local textures = C.Media.Textures

local spark = sandbox.newFrame(sandbox, "Texture")
local file, coords, blend
spark.SetTexture = function(_, path)
	file = path
end
spark.SetTexCoord = function(_, ...)
	coords = { ... }
end
spark.SetBlendMode = function(_, mode)
	blend = mode
end

for _, case in ipairs({
	{ 4, "SparkSmall" },
	{ 10, "SparkSmall" },
	{ 11, "SparkMedium" },
	{ 20, "SparkMedium" },
	{ 21, "SparkLarge" },
	{ 40, "SparkLarge" },
}) do
	local height, key = case[1], case[2]
	K.SetSpark(spark, height, true)
	check(file == textures[key] and file ~= nil, height .. " uses " .. key)
	check(spark:GetHeight() == height, "inside, the spark is as tall as a " .. height .. " bar")
	check(coords[3] > 0 and coords[4] < 1, "inside, the tapered ends are cropped")
	K.SetSpark(spark, height)
	local past = (spark:GetHeight() - height) / 2
	check(past >= 2 and past == math.floor(past), "outside, the tips reach whole pixels past, got " .. past)
	check(coords[3] == 0 and coords[4] == 1, "a spark reused outside gets its ends back")
	check(spark:GetWidth() % 2 == 0, "an even width keeps the core centered")
end
check(blend == "ADD", "sparks add light")

local grey, tint
spark.SetDesaturated = function(_, on)
	grey = on
end
spark.SetVertexColor = function(_, ...)
	tint = { ... }
end
K.TintSpark(spark, 0.2, 0.4, 0.6)
check(grey == true and tint[3] == 0.6 and tint[4] == 1, "a tint goes on a spark without its gold")
