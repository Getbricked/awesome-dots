local gears = require("gears")
local awful = require("awful")
local settings = require("config.settings")
local lockscreen = require("ui.lockscreen")

-- Prints "u <pid>" for each MPRIS player that is currently playing
local playing_pids_cmd = [[
playerctl -a status --format '{{playerInstance}} {{status}}' 2>/dev/null | while read -r player state; do
	[ "$state" = Playing ] && busctl --user call org.freedesktop.DBus /org/freedesktop/DBus \
		org.freedesktop.DBus GetConnectionUnixProcessID s "org.mpris.MediaPlayer2.$player" 2>/dev/null
done
]]

-- Last time something on a viewed tag kept the screen awake
local last_active = 0

-- True if a client on a viewed tag is fullscreen or owned by a playing pid
local function is_active(playing)
	for _, c in ipairs(client.get()) do
		if c:isvisible() and (c.fullscreen or playing[c.pid]) then
			return true
		end
	end
	return false
end

gears.timer({
	timeout = 10,
	autostart = true,
	callback = function()
		awful.spawn.easy_async_with_shell(playing_pids_cmd, function(stdout)
			local playing = {}
			for pid in stdout:gmatch("u (%d+)") do
				playing[tonumber(pid)] = true
			end

			if is_active(playing) then
				last_active = os.time()
				return
			end

			awful.spawn.easy_async("xprintidle", function(idle_stdout)
				local idle_ms = tonumber(idle_stdout:match("%d+"))
				local lock_after = settings.lock_after * 60
				if idle_ms and idle_ms >= lock_after * 1000 and os.time() - last_active >= lock_after then
					lockscreen.show()
				end
			end)
		end)
	end,
})
