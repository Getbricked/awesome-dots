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
require("lib.idle_timer")
require("lib.wallpaper")
require("config.keybinds")
require("lib.laptop")
require("config.window_rules")
require("wibar.wibar")
beautiful.init("~/.config/awesome/themes/theme.lua")
require("config.system_settings")
require("lib.layout")
require("lib.notifications")
require("lib.mouse")
require("lib.focus_guard")
