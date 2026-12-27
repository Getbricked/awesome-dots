local spawn = require("awful.spawn")
local gears = require("gears")
local nightmode = require("lib.nightmode")

awesome.connect_signal("startup", function()
	gears.timer({
		timeout = 1,
		autostart = true,
		single_shot = true,
		callback = function()
			spawn.with_shell("xset r rate 300 50")
			-- X's own blanking ignores media playback; lib/idle_timer.lua decides instead
			spawn.with_shell("xset s off dpms 0 0 0")
		end,
	})

	spawn.once("picom --config " .. os.getenv("HOME") .. "/.config/picom/picom.conf")

	spawn("fcitx5 -d --replace", false)

	spawn(os.getenv("HOME") .. "/.screenlayout/default.sh")

	nightmode.restore()
end)
