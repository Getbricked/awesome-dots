local awful = require("awful")

local M = {}

-- Menu entries: { label, temperature in K }; no temperature = off
local OPTIONS = {
	{ "Off" },
	{ "Light", 5500 },
	{ "Medium", 4500 },
	{ "Warm", 3500 },
	{ "Candle", 2500 },
}

local cache_dir = os.getenv("HOME") .. "/.cache/awesome"
local file = cache_dir .. "/nightmode"

-- Saved temperature, nil when off
local function load()
	local f = io.open(file, "r")
	if not f then
		return nil
	end
	local content = f:read("*all")
	f:close()
	if content:match("true") then -- old on/off format
		return 4500
	end
	return tonumber(content:match("%d+"))
end

local function save(temp)
	os.execute("mkdir -p " .. cache_dir)
	local f = io.open(file, "w")
	if not f then
		return
	end
	f:write(temp and tostring(temp) or "false")
	f:close()
end

-- Reapply the saved temperature (startup / restart)
function M.restore()
	local temp = load()
	if temp then
		awful.spawn("redshift -P -O " .. temp, false)
	end
end

function M.select()
	local current = load()
	local rows, selected = {}, 0
	for i, o in ipairs(OPTIONS) do
		rows[i] = o[2] and ("%s (%dK)"):format(o[1], o[2]) or o[1]
		if o[2] == current then
			selected = i - 1
		end
	end
	-- Live preview: the digits in the highlighted row are the temperature, none = off.
	-- Debounced by PID: rofi highlights row 1 before -selected-row, so only the newest
	-- highlight may apply, and none once the menu has closed ($f removed).
	local preview = [[sh -c 'echo $$ >> "$f"; sleep 0.08; [ "$(sort -n "$f" | tail -n 1)" = $$ ] || exit; ]]
		.. [[t=$(echo "$*" | tr -dc 0-9); redshift ${t:+-P -O} ${t:--x}' _ {entry}]]
	awful.spawn.easy_async(
		{
			"sh",
			"-c",
			"export f=$(mktemp); printf '%s\\n' '"
				.. table.concat(rows, "' '")
				.. "' | rofi -dmenu -i -no-custom -format i -p Nightmode -hover-select"
				.. ' -on-selection-changed "$0" -selected-row '
				.. selected
				.. '; rm -f "$f"',
			preview,
		},
		function(stdout)
			local o = OPTIONS[(tonumber(stdout) or -1) + 1]
			local temp = current -- cancelled: revert the preview
			if o then
				temp = o[2]
				save(temp)
			end
			awful.spawn(temp and ("redshift -P -O " .. temp) or "redshift -x", false)
		end
	)
end

return M
