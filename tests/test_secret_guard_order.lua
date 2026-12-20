-- A secret value errors on any test or comparison, so the IsSecret check has
-- to come first. `not x or IsSecret(x)` or `x == nil or IsSecret(x)` throws on
-- the first half before the guard is reached. This scans every loaded file for
-- a value tested and then checked in the same expression.
-- The sandbox stubs io out; the runner's own globals are the thread's.
local realIO = getfenv(0).io
local function read(path)
	local f = realIO.open(path, "rb")
	if not f then
		return nil
	end
	local s = f:read("*a")
	f:close()
	return s
end

local files = {}
local list = sandbox.loadList or {}
for _, path in ipairs(list) do
	if path:match("%.lua$") and not path:match("^Libraries") then
		files[#files + 1] = path
	end
end

local GUARD = "[%w_]*[Ss]ecret[%w_]*"
local patterns = {
	-- not x or IsSecret(x)
	"not%s+([%w_%.]+)%s+or%s+" .. GUARD .. "%(%s*([%w_%.]+)%s*%)",
	-- x == nil or IsSecret(x), x ~= nil and not IsSecret(x)
	"([%w_%.]+)%s*[=~]=%s*nil%s+[ao][nr]d?%s+n?o?t?%s*" .. GUARD .. "%(%s*([%w_%.]+)%s*%)",
	-- x and not IsSecret(x)
	"([%w_%.]+)%s+and%s+not%s+" .. GUARD .. "%(%s*([%w_%.]+)%s*%)",
}

-- The same with other tests in between: not x or not y or IsSecret(x), and
-- x and IsSecret(x).
local function TestedFirst(line)
	for at, name in line:gmatch("()%f[%w_]" .. GUARD .. "%(%s*([%a_][%w_%.]*)%s*%)") do
		local before = line:sub(1, at - 1)
		local plain = name:gsub("%.", "%%.")
		local guarded = before:find(GUARD .. "%(%s*" .. plain .. "%s*%)")
		if not guarded and (before:find("%f[%w_]not%s+" .. plain .. "%s+or%s") or before:find("%f[%w_%.]" .. plain .. "%s+and%s")) then
			return true
		end
	end
end

local offenders = {}
for _, path in ipairs(files) do
	local text = read(path)
	if text then
		local n = 0
		for line in (text .. "\n"):gmatch("([^\n]*)\n") do
			n = n + 1
			if not line:match("^%s*%-%-") then
				if TestedFirst(line) then
					offenders[#offenders + 1] = path .. ":" .. n .. "  " .. line:gsub("^%s+", "")
				end
				for _, pattern in ipairs(patterns) do
					for a, b in line:gmatch(pattern) do
						if a == b then
							offenders[#offenders + 1] = path .. ":" .. n .. "  " .. line:gsub("^%s+", "")
						end
					end
				end
			end
		end
	end
end

local readable = 0
for _, path in ipairs(files) do
	if read(path) then
		readable = readable + 1
	end
end
check(#files > 100 and readable == #files, "the scan reads every addon file (" .. readable .. " of " .. #files .. ")")
for _, where in ipairs(offenders) do
	check(false, "value tested before its secret check: " .. where)
end
