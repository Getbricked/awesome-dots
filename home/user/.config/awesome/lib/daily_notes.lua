-- Daily task notes: one markdown file per day in ~/.notes-daily/YYYY-MM-DD.md
-- Format per line: `- [ ] HH:MM text` (open) or `- [x] HH:MM text` (done)
local settings = require("config.settings")

local M = {}

local function notes_dir()
	return (settings.daily_notes and settings.daily_notes.dir)
		or ((os.getenv("HOME") or "") .. "/.notes-daily")
end

function M.trim(s)
	return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

function M.date_key(y, m, d)
	return string.format("%04d-%02d-%02d", y, m, d)
end

function M.today_key()
	local t = os.date("*t")
	return M.date_key(t.year, t.month, t.day)
end

function M.parse_date_key(key)
	local y, m, d = tostring(key or ""):match("^(%d%d%d%d)-(%d%d)-(%d%d)$")
	if not y then
		return nil
	end
	return tonumber(y), tonumber(m), tonumber(d)
end

function M.path_for(key)
	return notes_dir() .. "/" .. key .. ".md"
end

-- "" stays blank; "H:MM"/"HH:MM" -> "HH:MM"; anything else -> nil (invalid)
function M.normalize_time(s)
	s = M.trim(s)
	if s == "" then
		return ""
	end
	local h, m = s:match("^(%d%d?):(%d%d)$")
	if not h then
		return nil
	end
	h, m = tonumber(h), tonumber(m)
	if h > 23 or m > 59 then
		return nil
	end
	return string.format("%02d:%02d", h, m)
end

local function time_minutes(t)
	if t.time == "" then
		return math.huge
	end
	local h, m = t.time:match("^(%d%d):(%d%d)$")
	return tonumber(h) * 60 + tonumber(m)
end

-- Timed tasks ascending; blank time last; ties keep insertion order (_order)
function M.sort(tasks)
	table.sort(tasks, function(a, b)
		local ta, tb = time_minutes(a), time_minutes(b)
		if ta ~= tb then
			return ta < tb
		end
		return (a._order or 0) < (b._order or 0)
	end)
	return tasks
end

function M.load(key)
	local tasks = {}
	local f = io.open(M.path_for(key), "r")
	if not f then
		return tasks
	end
	for line in f:lines() do
		local check, rest = line:match("^%- %[([ xX])%]%s*(.-)%s*$")
		if check then
			local done = check:lower() == "x"
			local time, text = "", ""
			local h, m, t = rest:match("^(%d%d?):(%d%d)%s+(.+)$")
			if h then
				time = string.format("%02d:%02d", tonumber(h), tonumber(m))
				text = M.trim(t)
			else
				local t2 = rest:match("^%-%-:%-%-%s+(.+)$")
				text = M.trim(t2 or rest)
			end
			if text ~= "" then
				tasks[#tasks + 1] = { time = time, done = done, text = text, _order = #tasks + 1 }
			end
		end
	end
	f:close()
	return M.sort(tasks)
end

local function serialize(tasks)
	local lines = {}
	for _, t in ipairs(tasks) do
		lines[#lines + 1] = string.format(
			"- [%s] %s %s",
			t.done and "x" or " ",
			t.time ~= "" and t.time or "--:--",
			t.text
		)
	end
	return table.concat(lines, "\n") .. "\n"
end

-- Sorts tasks in place, writes atomically; removes the file if no tasks left.
function M.save(key, tasks)
	M.sort(tasks)
	local path = M.path_for(key)
	if #tasks == 0 then
		os.remove(path)
		return true
	end
	os.execute('mkdir -p "' .. notes_dir() .. '"')
	local tmp = path .. ".tmp"
	local f = io.open(tmp, "w")
	if not f then
		return false
	end
	f:write(serialize(tasks))
	f:close()
	return os.rename(tmp, path) ~= nil
end

return M
