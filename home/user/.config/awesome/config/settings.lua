local M = {}

M.terminal = "kitty"
M.editor = os.getenv("EDITOR") or "nano"
M.editor_cmd = M.terminal .. " -e " .. M.editor

-- Minutes without input before the screen locks
M.lock_after = 10

-- Width of a new column in the scrolling layout (fraction of the screen)
M.column_width = 0.5

M.notification = {
	position = "top_middle",
	timeout = 7, -- seconds
}

-- Super + n menu: { label, temperature in K }; no temperature = off.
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

M.touchpad = {
	name = "pointer:SYNA329D:00 06CB:CE14 Touchpad",
	natural_scrolling = true,
	scroll_distance = 30, -- pixels per scroll step, higher = slower
}

return M
