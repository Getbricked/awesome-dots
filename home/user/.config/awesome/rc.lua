pcall(require, "luarocks.loader")

require("awful.autofocus")
local beautiful = require("beautiful")
local naughty = require("naughty")

-- error handler
naughty.connect_signal("request::display_error", function(message, startup)
	naughty.notification({
		urgency = "critical",
		title = "Oops, an error happened" .. (startup and " during startup!" or "!"),
		message = message,
	})
end)

require("config.settings")
require("config.startup")
require("config.idle_timer")
require("config.wallpaper")
require("config.keybinds")
require("config.laptop")
require("config.window_rules")
require("wibar.wibar")
beautiful.init("~/.config/awesome/themes/theme.lua")
require("config.system_settings")
require("config.layout")
require("config.notifications")

-- Focus follows mouse, but only when the pointer itself moved: the layout sliding
-- a window under a still pointer also emits mouse::enter.
local still = {}
screen.connect_signal("arrange", function()
	still = mouse.coords()
end)
client.connect_signal("mouse::enter", function(c)
	local p = mouse.coords()
	if p.x == still.x and p.y == still.y then
		return
	end
	c:activate({ context = "mouse_enter", raise = false })
end)
