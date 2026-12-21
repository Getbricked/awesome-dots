local M = {}

M.terminal = "kitty"
M.editor = os.getenv("EDITOR") or "nano"
M.editor_cmd = M.terminal .. " -e " .. M.editor

-- Minutes without input before the screen locks
M.lock_after = 10

-- Gap around tiled windows (px). Windows end up 2 * gap from the screen
-- edge, and the wibar uses the same inset so their edges line up.
M.gap = 8

-- Width of a new column in the scrolling layout (fraction of the screen)
M.column_width = 0.5

M.notification = {
	position = "top_middle",
	timeout = 7, -- seconds
}

-- Super + Shift + n menu: { label, temperature in K }; no temperature = off.
-- No digits in labels: the live preview reads the temperature from the row.
M.nightmode = {
	{ "Off" },
	{ "Light", 5500 },
	{ "Medium", 4500 },
	{ "Warm", 3500 },
	{ "Candle", 2500 },
}

local wallpapers = os.getenv("HOME") .. "/Pictures/wallpapers"
M.wallpaper = {
	dir = wallpapers,
	default = wallpapers .. "/anime-original-girl-looking-away-4k-2u.png",
	by_output = { -- default per monitor
		["HDMI-0"] = wallpapers .. "/yourname.jpg",
	},
}

-- Dashboard weather (wttr.in). location = "" uses IP geolocation, which
-- only resolves to central Hanoi here, so pin Son Tay by coordinates.
M.weather = {
	location = "21.1382,105.5050", -- Son Tay, Ha Noi
	interval = 1800, -- seconds
}

-- Date shown on the lock screen (Lua os.date format)
M.date_format = "%Y年%m月%d日"

-- Daily Notes UI (Super + n): one markdown file per day in dir
M.daily_notes = {
	dir = os.getenv("HOME") .. "/.notes-daily",
	days_back = 30,
	days_ahead = 30,
}

M.touchpad = {
	name = "pointer:SYNA329D:00 06CB:CE14 Touchpad",
	natural_scrolling = true,
	scroll_distance = 30, -- pixels per scroll step, higher = slower
}

return M
