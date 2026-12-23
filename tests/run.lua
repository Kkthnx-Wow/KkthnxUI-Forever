--[[-----------------------------------------------------------------------------
	KkthnxUI headless checks. Run from the addon folder:
		luajit tests/run.lua            every check and every test
		luajit tests/run.lua --quick    structure and syntax only

	Structure: every file the load XMLs name exists, and every addon .lua
	outside Libraries is named by one of them.
	Syntax: each file compiles. LuaJIT accepts goto and ::labels::, the game's
	Lua 5.1 does not, so those are flagged on top.
	Tests: each tests/test_*.lua runs in its own fresh sandbox.
	Exit code 0 only when everything passed.
-----------------------------------------------------------------------------]]

package.path = "tests/lib/?.lua;" .. package.path

local quick = false
for i = 1, #arg do
	if arg[i] == "--quick" then
		quick = true
	end
end

local failures = 0
local function fail(msg)
	failures = failures + 1
	print("  FAIL " .. msg)
end

local function readFile(path)
	local fh = io.open(path, "rb")
	if not fh then
		return nil
	end
	local text = fh:read("*a")
	fh:close()
	return text
end

-- Structure

local function dirOf(path)
	return path:match("^(.*)/[^/]*$") or "."
end

local loadList, seen = {}, {}
local function walkXML(path)
	local text = readFile(path)
	if not text then
		fail("missing load file: " .. path)
		return
	end
	text = text:gsub("<!%-%-.-%-%->", "")
	local base = dirOf(path)
	for tag, file in text:gmatch('<(%a+)%s+file%s*=%s*"([^"]+)"') do
		local full = (base == "." and "" or base .. "/") .. file:gsub("\\", "/")
		if tag == "Include" then
			walkXML(full)
		elseif tag == "Script" then
			if not readFile(full) then
				fail(path .. " names a missing file: " .. full)
			elseif not seen[full:lower()] then
				seen[full:lower()] = true
				loadList[#loadList + 1] = full
			end
		end
	end
end

print("== structure ==")
walkXML("KkthnxUI.xml")

-- Every .lua under the addon's own folders must be loaded by something.
local isWindows = package.config:sub(1, 1) == "\\"
local function listLua(dir)
	local cmd = isWindows and ('dir /s /b "' .. dir:gsub("/", "\\") .. '\\*.lua" 2>nul') or ('find "' .. dir .. '" -name "*.lua" 2>/dev/null')
	local out, pipe = {}, io.popen(cmd)
	if pipe then
		for line in pipe:lines() do
			out[#out + 1] = line
		end
		pipe:close()
	end
	return out
end

local cwd = (isWindows and io.popen("cd"):read("*l") or io.popen("pwd"):read("*l")):gsub("\\", "/")
local orphans = 0
for _, dir in ipairs({ "Core", "Config", "Modules", "Locales" }) do
	for _, abs in ipairs(listLua(dir)) do
		local rel = abs:gsub("\\", "/")
		if rel:sub(1, #cwd + 1):lower() == (cwd .. "/"):lower() then
			rel = rel:sub(#cwd + 2)
		end
		if not seen[rel:lower()] then
			orphans = orphans + 1
			fail("not loaded by any XML: " .. rel)
		end
	end
end
print(string.format("  %d files in load order, %d orphans", #loadList, orphans))

-- Syntax

-- Blank out comments and strings so a word inside them is not code.
local function stripCode(src)
	local out, i, n = {}, 1, #src
	while i <= n do
		local c = src:sub(i, i)
		if src:sub(i, i + 1) == "--" then
			local eqs = src:match("^%[(=*)%[", i + 2)
			if eqs then
				local close = src:find("]" .. eqs .. "]", i, true)
				i = close and close + #eqs + 2 or n + 1
			else
				local nl = src:find("\n", i, true)
				i = nl or n + 1
			end
			out[#out + 1] = " "
		elseif c == "[" and src:match("^%[=*%[", i) then
			local eqs = src:match("^%[(=*)%[", i)
			local close = src:find("]" .. eqs .. "]", i, true)
			i = close and close + #eqs + 2 or n + 1
			out[#out + 1] = '""'
		elseif c == '"' or c == "'" then
			local j = i + 1
			while j <= n do
				local d = src:sub(j, j)
				if d == "\\" then
					j = j + 2
				elseif d == c or d == "\n" then
					break
				else
					j = j + 1
				end
			end
			i = j + 1
			out[#out + 1] = '""'
		else
			out[#out + 1] = c
			i = i + 1
		end
	end
	return table.concat(out)
end

print("== syntax ==")
local compiled = 0
for _, path in ipairs(loadList) do
	local chunk, err = loadfile(path)
	if not chunk then
		fail("syntax: " .. tostring(err))
	else
		compiled = compiled + 1
	end
	if not path:find("^Libraries/") then
		local code = stripCode(readFile(path) or "")
		local lineNo = 1
		for line in (code .. "\n"):gmatch("([^\n]*)\n") do
			if line:find("%f[%w_]goto%f[^%w_]") then
				fail(string.format("%s:%d uses goto, which the game's Lua 5.1 rejects", path, lineNo))
			end
			if line:find("::[%a_][%w_]*::") then
				fail(string.format("%s:%d uses a ::label::, which the game's Lua 5.1 rejects", path, lineNo))
			end
			lineNo = lineNo + 1
		end
	end
end
print(string.format("  %d files compiled", compiled))

-- Tests

if not quick then
	print("== tests ==")
	local Sandbox = require("sandbox")
	local files = listLua("tests")
	table.sort(files)
	local ran, pass = 0, 0
	for _, abs in ipairs(files) do
		local rel = abs:gsub("\\", "/")
		local name = rel:match("([^/]+)$")
		if name:match("^test_.*%.lua$") then
			ran = ran + 1
			local before = failures
			local sb = Sandbox.new(loadList)
			local env = sb.env
			local checks = 0
			env.check = function(cond, label)
				checks = checks + 1
				if not cond then
					fail("[" .. name .. "] " .. tostring(label))
				end
			end
			env.sandbox = sb
			local chunk, err = loadfile(rel)
			if not chunk then
				fail("[" .. name .. "] does not load: " .. tostring(err))
			else
				setfenv(chunk, env)
				local ok, runErr = xpcall(chunk, debug.traceback)
				if not ok then
					fail("[" .. name .. "] error: " .. tostring(runErr))
				end
			end
			for _, e in ipairs(sb.errors) do
				fail("[" .. name .. "] addon error: " .. tostring(e))
			end
			if checks == 0 and failures == before then
				fail("[" .. name .. "] made no checks, which is not a pass")
			end
			if failures == before then
				pass = pass + 1
			end
			print(string.format("  %-40s %d checks", name, checks))
		end
	end
	print(string.format("  %d/%d test files passed", pass, ran))
end

print(failures == 0 and "=> all passed" or string.format("=> %d failure(s)", failures))
os.exit(failures == 0 and 0 or 1)
