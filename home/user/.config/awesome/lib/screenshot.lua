local awful = require("awful")
local gears = require("gears")
local spawn = require("awful.spawn")
local notifications = require("lib.notifications")

local M = {}

local function capture(interactive)
	spawn.with_shell("systemctl --user stop clipmenud.service")
	local ss = awful.screenshot({
		interactive = interactive,
		directory = "/tmp",
	})

	ss:connect_signal("file::saved", function(_, file_path)
		spawn({
			"paplay",
			"/usr/share/sounds/freedesktop/stereo/camera-shutter.oga",
		}, false)
		notifications.notify("screenshot", "Screenshot", "Copied to clipboard")
		spawn.with_shell(
			"xclip -selection clipboard -t image/png -i '" .. file_path .. "' && rm '" .. file_path .. "'"
		)

		gears.timer.start_new(1, function()
			spawn.with_shell("systemctl --user start clipmenud.service")
			return false
		end)
	end)

	ss:connect_signal("snipping::cancelled", function()
		spawn.with_shell("systemctl --user start clipmenud.service")
	end)

	ss:refresh()
	if not interactive then
		ss:save()
	end

	return ss
end

function M.fullscreen()
	return capture(false)
end

function M.interactive()
	return capture(true)
end

return M
