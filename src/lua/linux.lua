-- What PoB's Windows runtime provides and a plain LuaJIT does not. Run before PoB, outside Windows only.
-- PoB's own files are not changed: numbers still come from PoB's code.
if not loadstring("local x = 1 x += 1 return x") then
	error("this LuaJIT is too old for Path of Building (it cannot read '+='): run scripts/setup-linux.sh", 0)
end

-- PoB's entry files start with a "#@" line, which PoB's own lua51.dll skips
local plainLoadfile = loadfile
function loadfile(name, ...)
	local f = name and io.open(name, "rb")
	if not f then return plainLoadfile(name, ...) end
	local text = f:read("*a")
	f:close()
	if text:sub(1, 1) ~= "#" then return plainLoadfile(name, ...) end
	return loadstring("--" .. text, "@" .. name)
end
function dofile(name)
	local fn, err = loadfile(name)
	if not fn then error(err, 0) end
	return fn()
end

-- lua-utf8 (a DLL in PoB's runtime): the functions PoB uses. Patterns work on bytes, as PoB's are plain ASCII.
local utf8 = { find = string.find, gsub = string.gsub, match = string.match, gmatch = string.gmatch, lower = string.lower, upper = string.upper }
local CHAR = "[%z\1-\127\194-\244][\128-\191]*"
function utf8.len(s) local _, n = s:gsub(CHAR, "") return n end
function utf8.reverse(s)
	local t = {}
	for c in s:gmatch(CHAR) do table.insert(t, 1, c) end
	return table.concat(t)
end
function utf8.sub(s, i, j)
	local t = {}
	for c in s:gmatch(CHAR) do t[#t + 1] = c end
	i, j = i or 1, j or -1
	if i < 0 then i = math.max(1, #t + i + 1) elseif i == 0 then i = 1 end
	if j < 0 then j = #t + j + 1 end
	return table.concat(t, "", i, math.max(i - 1, math.min(j, #t)))
end
-- Byte position offset characters away from byte position i
function utf8.next(s, i, offset)
	i, offset = i or 1, offset or 1
	local function cont(p) local b = s:byte(p) return b and b >= 128 and b < 192 end
	while offset > 0 do
		if i > #s then return nil end
		i = i + 1
		while cont(i) do i = i + 1 end
		offset = offset - 1
	end
	while offset < 0 do
		if i <= 1 then return nil end
		i = i - 1
		while i > 1 and cont(i) do i = i - 1 end
		offset = offset + 1
	end
	return i, s:byte(i)
end
package.preload["lua-utf8"] = function() return utf8 end
