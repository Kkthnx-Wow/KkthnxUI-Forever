-- K.ShortValue shortens from 1,000 on the same breakpoints as K.AbbreviateNumbers,
-- cutting the fraction like the game does and leaving off a zero one.

local K = sandbox:loadCore()
local cases = {
	{ 0, "0" },
	{ 999, "999" },
	{ 999.6, "999" },
	{ 1000, "1k" },
	{ 1234, "1.2k" },
	{ 1999, "1.9k" },
	{ 3000, "3k" },
	{ 12345, "12.3k" },
	{ 99999, "99.9k" },
	{ 100000, "100k" },
	{ 123456, "123k" },
	{ 999999, "999k" },
	{ 1000000, "1m" },
	{ 1234567, "1.2m" },
	{ 12345678, "12m" },
	{ 1234567890, "1.2b" },
	{ 12345678901, "12b" },
	{ -1234, "-1.2k" },
	{ -3000, "-3k" },
	{ 12.6, "13" },
}
for _, case in ipairs(cases) do
	local got = K.ShortValue(case[1])
	check(got == case[2], case[1] .. " reads " .. case[2] .. " (got " .. got .. ")")
end
