local awful = require("awful")

local M = {}

local HOME = os.getenv("HOME") or ""
local OVERRIDE_DIR = os.getenv("AWESOME_NOTES_DIR")
local NOTES_DIR = OVERRIDE_DIR or (HOME .. "/.notes")
M.notes_dir = NOTES_DIR

local LEGACY_DIRS = { NOTES_DIR }
if not OVERRIDE_DIR then
	LEGACY_DIRS[#LEGACY_DIRS + 1] = HOME .. "/notes"
end

local migration_checked = false
local migration_in_progress = false
local migration_waiters = nil

local function trim(s)
	s = tostring(s or "")
	s = s:gsub("^%s+", "")
	s = s:gsub("%s+$", "")
	return s
end

M.trim = trim

function M.date_key(y, m, d)
	return string.format("%04d-%02d-%02d", y, m, d)
end

function M.parse_date_key(key)
	local y, m, d = tostring(key or ""):match("^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
	if not y then
		return nil
	end
	return tonumber(y), tonumber(m), tonumber(d)
end

local function note_path(date_key, id)
	return NOTES_DIR .. "/" .. date_key .. "/" .. id .. ".note"
end

local function read_file(path)
	local f = io.open(path, "r")
	if not f then
		return nil
	end
	local content = f:read("*a")
	f:close()
	return content
end

local function write_file(path, content)
	local f, err = io.open(path, "w")
	if not f then
		return false, err
	end
	local ok, werr = f:write(content)
	f:close()
	if not ok then
		return false, werr
	end
	return true
end

local function ensure_dir(dir, cb)
	awful.spawn.easy_async({ "mkdir", "-p", dir }, function(_, err, reason, code)
		local ok = (reason == "exit" and (code == 0 or code == nil))
		if ok then
			cb(true)
		else
			cb(false, err or "mkdir failed")
		end
	end)
end

local function marker_path(path)
	return path .. ".yearly"
end

local function is_yearly(path)
	local f = io.open(marker_path(path), "r")
	if f then
		f:close()
		return true
	end
	return false
end

local function make_note(id, date_key, path, content, mtime)
	local clean = trim(content)
	local first, rest = clean:match("^([^\n]*)\n?(.*)$")
	local title = trim(first or "")
	if title == "" then
		title = trim(rest or "")
	end
	return {
		id = id,
		date_key = date_key,
		path = path,
		content = content,
		title = title ~= "" and title or "(empty note)",
		body = rest or "",
		mtime = mtime or 0,
		repeat_yearly = is_yearly(path),
	}
end

local function parse_find_entries(stdout)
	local entries = {}
	for line in (stdout or ""):gmatch("[^\n]+") do
		local path, mtime = line:match("^(.-)\t([%d%.]+)$")
		if not path then
			path = line
			mtime = "0"
		end
		entries[#entries + 1] = { path = path, mtime = tonumber(mtime) or os.time() }
	end
	return entries
end

local function migrate_legacy(cb)
	if migration_checked then
		cb()
		return
	end
	if migration_in_progress then
		migration_waiters[#migration_waiters + 1] = cb
		return
	end
	migration_in_progress = true
	migration_waiters = { cb }

	local function finish()
		migration_in_progress = false
		migration_checked = true
		local waiters = migration_waiters or {}
		migration_waiters = nil
		for _, w in ipairs(waiters) do
			w()
		end
	end

	local function process_dir(idx)
		if idx > #LEGACY_DIRS then
			finish()
			return
		end
		local dir = LEGACY_DIRS[idx]

		local function after_txt()
			if dir == NOTES_DIR then
				process_dir(idx + 1)
				return
			end
			awful.spawn.easy_async({
				"find",
				dir,
				"-maxdepth",
				"2",
				"-type",
				"f",
				"-name",
				"*.note",
				"-printf",
				"%p\t%T@\n",
			}, function(stdout2)
				local note_entries = parse_find_entries(stdout2)
				if #note_entries == 0 then
					process_dir(idx + 1)
					return
				end
				local rem2 = #note_entries
				local function done2()
					rem2 = rem2 - 1
					if rem2 == 0 then
						process_dir(idx + 1)
					end
				end
				for _, ne in ipairs(note_entries) do
					local key, id = ne.path:match("/(%d%d%d%d%-%d%d%-%d%d)/([^/]+)%.note$")
					if key and id then
						local target = note_path(key, id)
						if not read_file(target) then
							local content = read_file(ne.path)
							if content then
								ensure_dir(NOTES_DIR .. "/" .. key, function(ok)
									if ok then
										write_file(target, content)
									end
									done2()
								end)
							else
								done2()
							end
						else
							done2()
						end
					else
						done2()
					end
				end
			end)
		end

		awful.spawn.easy_async({
			"find",
			dir,
			"-maxdepth",
			"1",
			"-type",
			"f",
			"-name",
			"????-??-??.txt",
			"-printf",
			"%p\t%T@\n",
		}, function(stdout)
			local entries = {}
			for _, e in ipairs(parse_find_entries(stdout)) do
				local key = e.path:match("/(%d%d%d%d%-%d%d%-%d%d)%.txt$")
				if key then
					entries[#entries + 1] = { path = e.path, key = key, mtime = e.mtime }
				end
			end
			if #entries == 0 then
				after_txt()
				return
			end
			local remaining = #entries
			local function done_one()
				remaining = remaining - 1
				if remaining == 0 then
					after_txt()
				end
			end
			for _, e in ipairs(entries) do
				local content = read_file(e.path) or ""
				if trim(content) == "" then
					done_one()
				else
					local target_dir = NOTES_DIR .. "/" .. e.key
					ensure_dir(target_dir, function(ok)
						if ok then
							local id = "legacy-" .. tostring(math.floor(e.mtime))
							local target = note_path(e.key, id)
							if read_file(target) then
								id = id .. "-" .. tostring(math.random(100, 999))
								target = note_path(e.key, id)
							end
							if write_file(target, content) then
								local backup = e.path .. ".migrated"
								if not read_file(backup) then
									os.rename(e.path, backup)
								else
									os.rename(e.path, e.path .. "." .. tostring(os.time()) .. ".migrated")
								end
							end
						end
						done_one()
					end)
				end
			end
		end)
	end

	process_dir(1)
end

function M.load_all(cb)
	migrate_legacy(function()
		awful.spawn.easy_async({
			"find",
			NOTES_DIR,
			"-maxdepth",
			"2",
			"-type",
			"f",
			"-name",
			"*.note",
			"-printf",
			"%p\t%T@\n",
		}, function(stdout)
			local map = {}
			for line in (stdout or ""):gmatch("[^\n]+") do
				local path, mtime = line:match("^(.-)\t([%d%.]+)$")
				if not path then
					path = line
					mtime = "0"
				end
				local key, id = path:match("/(%d%d%d%d%-%d%d%-%d%d)/([^/]+)%.note$")
				if key and id then
					local content = read_file(path)
					if content and trim(content) ~= "" then
						local note = make_note(id, key, path, content, tonumber(mtime) or 0)
						map[key] = map[key] or {}
						map[key][#map[key] + 1] = note
					end
				end
			end
			for _, list in pairs(map) do
				table.sort(list, function(a, b)
					if a.mtime ~= b.mtime then
						return a.mtime < b.mtime
					end
					return a.id < b.id
				end)
			end
			cb(nil, map)
		end)
	end)
end

local function sort_notes(list)
	table.sort(list, function(a, b)
		if a.mtime ~= b.mtime then
			return a.mtime < b.mtime
		end
		return tostring(a.id) < tostring(b.id)
	end)
	return list
end

-- Notes for a date: direct notes plus yearly notes on the same month/day
-- from earlier years (or the same year).
function M.for_date(map, key)
	local ty, tm, td = M.parse_date_key(key)
	local direct = (map and map[key]) or {}
	if not ty then
		return direct
	end
	local out = {}
	local seen = {}
	local function add(n)
		if not seen[n] then
			seen[n] = true
			out[#out + 1] = n
		end
	end
	for _, n in ipairs(direct) do
		add(n)
	end
	for other, list in pairs(map or {}) do
		if other ~= key then
			local oy, om, od = M.parse_date_key(other)
			if oy and oy <= ty and om == tm and od == td then
				for _, n in ipairs(list) do
					if n.repeat_yearly then
						add(n)
					end
				end
			end
		end
	end
	return sort_notes(out)
end

-- Next occurrence date key (>= today) of a yearly note.
function M.yearly_occurrence_key(date_key, ty, tm, td)
	local oy, om, od = M.parse_date_key(date_key)
	if not oy then
		return nil
	end
	local y = ty
	if om < tm or (om == tm and od < td) then
		y = y + 1
	end
	if y < oy then
		y = oy
	end
	for _ = 0, 4 do
		local t = os.date("*t", os.time({ year = y, month = om, day = od, hour = 12 }))
		if t.month == om and t.day == od then
			return M.date_key(y, om, od)
		end
		y = y + 1
	end
	return nil
end

function M.save(date_key, id, content, repeat_yearly, cb)
	if type(repeat_yearly) == "function" then
		cb = repeat_yearly
		repeat_yearly = false
	end
	local clean = trim(content)
	if clean == "" then
		cb(false, "Note cannot be empty")
		return
	end
	local dir = NOTES_DIR .. "/" .. date_key
	ensure_dir(dir, function(ok, err)
		if not ok then
			cb(false, "Could not create notes folder: " .. tostring(err))
			return
		end
		local new_id = (id and id ~= "") and id or (tostring(os.time()) .. "-" .. tostring(math.random(100000, 999999)))
		local target = note_path(date_key, new_id)
		local tmp = target .. ".tmp"
		local written, werr = write_file(tmp, clean)
		if not written then
			cb(false, "Could not write note: " .. tostring(werr))
			return
		end
		local renamed, rerr = os.rename(tmp, target)
		if not renamed then
			os.remove(tmp)
			cb(false, "Could not save note: " .. tostring(rerr))
			return
		end
		if repeat_yearly then
			write_file(marker_path(target), "yearly\n")
		else
			os.remove(marker_path(target))
		end
		cb(true, new_id)
	end)
end

function M.delete(date_key, id, cb)
	local path = note_path(date_key, id)
	os.remove(marker_path(path))
	local ok, err = os.remove(path)
	if ok then
		cb(true)
	else
		cb(false, tostring(err or "Could not delete note"))
	end
end

return M
