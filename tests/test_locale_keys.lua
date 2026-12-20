-- Every text the addon asks for as L["..."] needs a translation in all six
-- locale files, and a translation must take the same format codes in the same
-- order as the English text, or string.format errors in that language only.
-- The sandbox stubs io out; the runner's own globals are the thread's.
local realIO = getfenv(0).io
local function read(path)
	local f = realIO.open(path, "rb")
	if not f then
		return ""
	end
	local s = f:read("*a")
	f:close()
	return (s:gsub("\r", ""))
end

-- Reads the quoted string that starts at pos and returns it and the place after it.
local function Quoted(text, pos)
	local i = pos + 1
	while true do
		local c = text:sub(i, i)
		if c == "" or c == "\n" then
			return nil
		elseif c == "\\" then
			i = i + 2
		elseif c == '"' then
			return text:sub(pos + 1, i - 1), i + 1
		else
			i = i + 1
		end
	end
end

local used, count = {}, 0
for _, path in ipairs(sandbox.loadList or {}) do
	if path:match("%.lua$") and not path:match("^Libraries") and not path:match("^Locales") then
		local text = read(path):gsub("\n%s*%-%-[^\n]*", "\n")
		for at in text:gmatch('%f[%w_]L%[()"') do
			local key = Quoted(text, at)
			if key and not used[key] then
				used[key] = path
				count = count + 1
			end
		end
	end
end
check(count > 1500, "the scan finds the addon's texts (" .. count .. ")")

local function Codes(text)
	local codes = {}
	for flags, kind in text:gsub("%%%%", ""):gmatch("%%([%d%.%$%-%+#]*)(%a)") do
		-- "%2$s" names its argument, "%s" takes the next one.
		local index, rest = flags:match("^(%d+)%$(.*)$")
		index = tonumber(index) or #codes + 1
		if codes[index] then
			return "argument " .. index .. " twice"
		end
		codes[index] = (rest or flags) .. kind
	end
	local count = 0
	for _ in pairs(codes) do
		count = count + 1
	end
	if count ~= #codes then
		return "gap"
	end
	return table.concat(codes, " ")
end

for _, locale in ipairs({ "deDE", "frFR", "koKR", "ruRU", "zhCN", "zhTW" }) do
	local text = read("Locales/" .. locale .. ".lua")
	local have, entries, wrong = {}, 0, {}
	for at in text:gmatch('\n%s*%[()"') do
		local key, after = Quoted(text, at)
		local valueAt = key and text:match('^%]%s*=%s*()"', after)
		local value = valueAt and Quoted(text, valueAt)
		if value then
			have[key] = true
			entries = entries + 1
			if Codes(key) ~= Codes(value) then
				wrong[#wrong + 1] = key
			end
		end
	end
	local missing = {}
	for key, path in pairs(used) do
		if not have[key] then
			missing[#missing + 1] = key .. " (" .. path .. ")"
		end
	end
	table.sort(missing)
	check(entries > 1500, locale .. " is read (" .. entries .. " texts)")
	check(#missing == 0, locale .. " has every text: " .. table.concat(missing, "; "))
	check(#wrong == 0, locale .. " keeps the format codes: " .. table.concat(wrong, "; "))
end
