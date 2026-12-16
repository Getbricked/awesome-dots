---@diagnostic disable: undefined-field
local awful = require("awful")
local gears = require("gears")
local mocha = require("themes.mocha")
package.cpath = package.cpath .. ";/usr/lib/lua-pam/?.so"
local naughty = require("naughty")
local pam = require("liblua_pam")
local wibox = require("wibox")
local wallpaper = require("lib.wallpaper")
local weather = require("ui.weather")
local settings = require("config.settings")

local lockscreen = {
	visible = false,
	screen_lock = nil,
	password_widget = nil,
	keygrabber = nil,
}

local media_actions = {
	["XF86AudioPlay"] = function()
		awful.spawn({ "playerctl", "play-pause" })
	end,
	["XF86AudioPrev"] = function()
		awful.spawn({ "playerctl", "previous" })
	end,
	["XF86AudioNext"] = function()
		awful.spawn({ "playerctl", "next" })
	end,
	["XF86AudioStop"] = function()
		awful.spawn({ "playerctl", "stop" })
	end,
	["XF86AudioRaiseVolume"] = function()
		awful.spawn({ "pactl", "set-sink-volume", "@DEFAULT_SINK@", "+5%" })
	end,
	["XF86AudioLowerVolume"] = function()
		awful.spawn({ "pactl", "set-sink-volume", "@DEFAULT_SINK@", "-5%" })
	end,
	["XF86AudioMute"] = function()
		awful.spawn({ "pactl", "set-sink-mute", "@DEFAULT_SINK@", "toggle" })
	end,
	["XF86AudioMicMute"] = function()
		awful.spawn({ "pactl", "set-source-mute", "@DEFAULT_SOURCE@", "toggle" })
	end,
	["XF86MonBrightnessUp"] = function()
		awful.spawn({ "brightnessctl", "s", "+10%" })
	end,
	["XF86MonBrightnessDown"] = function()
		awful.spawn({ "brightnessctl", "s", "10%-" })
	end,
}

local mocha_colors = {
	mocha.rosewater.hex,
	mocha.flamingo.hex,
	mocha.pink.hex,
	mocha.mauve.hex,
	mocha.red.hex,
	mocha.maroon.hex,
	mocha.peach.hex,
	mocha.yellow.hex,
	mocha.green.hex,
	mocha.teal.hex,
	mocha.sky.hex,
	mocha.sapphire.hex,
	mocha.blue.hex,
	mocha.lavender.hex,
}

local function create_lockscreen_ui(s)
	-- Main container with wallpaper
	local lock_container = wibox({
		screen = s,
		visible = false,
		ontop = true,
		type = "splash",
		x = s.geometry.x,
		y = s.geometry.y,
		width = s.geometry.width,
		height = s.geometry.height,
		bg = mocha.base.hex,
	})

	-- Wallpaper widget
	local wallpaper_widget = nil
	if gears.filesystem.file_readable(wallpaper.wallpaper_for(s)) then
		wallpaper_widget = wibox.widget({
			image = wallpaper.wallpaper_for(s),
			resize = true,
			widget = wibox.widget.imagebox,
		})
	end

	-- Clock widget
	local clock_widget = wibox.widget({
		format = '<span foreground="' .. mocha.text.hex .. '">%H:%M</span>',
		font = "Maple Mono NF CN 48",
		halign = "center",
		widget = wibox.widget.textclock,
	})

	-- Date widget
	local date_widget = wibox.widget({
		format = '<span foreground="' .. mocha.subtext1.hex .. '">' .. (settings.date_format or "%a %d/%m") .. "</span>",
		font = "Maple Mono NF CN 16",
		halign = "center",
		widget = wibox.widget.textclock,
	})

	-- User label
	local user_label = wibox.widget({
		markup = '<span foreground="' .. mocha.lavender.hex .. '">' .. (os.getenv("USER") or "user") .. "</span>",
		font = "Maple Mono NF CN 20",
		halign = "center",
		widget = wibox.widget.textbox,
	})

	local indicator_color = mocha.surface1.hex
	local indicator_widget = wibox.widget({
		{
			{
				text = "",
				font = "JetBrainsMono Nerd Font Mono 48",
				halign = "center",
				widget = wibox.widget.textbox,
			},
			id = "lock_icon",
			widget = wibox.container.place,
		},
		bg = indicator_color,
		shape = gears.shape.circle,
		forced_width = 100,
		forced_height = 100,
		id = "indicator_bg",
		widget = wibox.container.background,
	})

	-- Status message
	local status_message = wibox.widget({
		markup = "",
		font = "Maple Mono NF CN 12",
		halign = "center",
		widget = wibox.widget.textbox,
	})

	-- Container for the whole lock UI with semi-transparent background
	local ui_container = wibox.widget({
		{
			clock_widget,
			date_widget,
			{
				height = 50,
				widget = wibox.container.background,
			},
			user_label,
			{
				height = 30,
				widget = wibox.container.background,
			},
			indicator_widget,
			{
				height = 20,
				widget = wibox.container.background,
			},
			status_message,
			layout = wibox.layout.fixed.vertical,
		},
		bg = mocha.base.hex .. "cc",
		shape = function(cr, w, h)
			gears.shape.rounded_rect(cr, w, h, 20)
		end,
		widget = wibox.container.background,
	})

	-- Weather forecast card above the lock block; centering the pair moves
	-- the lock block down the screen.
	local column = wibox.widget({
		weather.create_box(true),
		ui_container,
		spacing = 16,
		layout = wibox.layout.fixed.vertical,
	})

	if wallpaper_widget then
		lock_container:setup({
			{
				wallpaper_widget,
				valign = "center",
				halign = "center",
				widget = wibox.container.place,
			},
			{
				{
					column,
					left = 50,
					right = 50,
					top = 50,
					bottom = 50,
					widget = wibox.container.margin,
				},
				valign = "center",
				halign = "center",
				widget = wibox.container.place,
			},
			layout = wibox.layout.stack,
		})
	else
		lock_container:setup({
			{
				{
					column,
					left = 50,
					right = 50,
					top = 50,
					bottom = 50,
					widget = wibox.container.margin,
				},
				valign = "center",
				halign = "center",
				widget = wibox.container.place,
			},
			widget = wibox.container.background,
			bg = mocha.base.hex,
		})
	end

	return lock_container, indicator_widget, status_message
end

local function authenticate(password)
	if not pam or not pam.auth_current_user then
		naughty.notification({
			title = "Cannot load PAM module",
			urgency = "critical",
		})
		return false
	end

	local ok, result = pcall(function()
		return pam.auth_current_user(password)
	end)

	if not ok then
		naughty.notification({
			title = "PAM Error",
			urgency = "critical",
		})
		return false
	end

	return result
end

function lockscreen.show()
	if lockscreen.visible then
		return
	end

	lockscreen.visible = true

	-- Close anything a popup may have left open above the lock.
	for _, name in ipairs({
		"config.dashboard",
		"wibar.widget.calendar",
		"config.notification_center",
		"config.keybinds_help",
	}) do
		local ok, mod = pcall(require, name)
		if ok and mod and mod.hide then
			pcall(mod.hide)
		end
	end
	-- Only one X keyboard grab can exist; a stale one would swallow the password.
	if awful.keygrabber.current_instance then
		pcall(function()
			awful.keygrabber.current_instance:stop()
		end)
	end
	-- No notification popups over the lock.
	lockscreen.naughty_was_suspended = naughty.suspended
	naughty.suspended = true

	-- Store current screen
	local current_screen = awful.screen.focused()

	-- Create lockscreen for each screen
	lockscreen.screens = {}
	lockscreen.password = ""

	---@diagnostic disable-next-line: undefined-global
	for s in screen do
		local lock_ui, indicator_widget, status_widget = create_lockscreen_ui(s)
		lock_ui.visible = true

		table.insert(lockscreen.screens, {
			ui = lock_ui,
			indicator_widget = indicator_widget,
			status_widget = status_widget,
		})

		if s == current_screen then
			lockscreen.main_screen = #lockscreen.screens
		end
	end

	local function update_status(message, is_error)
		if not lockscreen.screens then
			return
		end
		for _, screen_lock in ipairs(lockscreen.screens) do
			pcall(function()
				if is_error then
					screen_lock.status_widget.markup = '<span foreground="'
						.. mocha.red.hex
						.. '">'
						.. message
						.. "</span>"
				else
					screen_lock.status_widget.markup = '<span foreground="'
						.. mocha.green.hex
						.. '">'
						.. message
						.. "</span>"
				end
			end)
		end
	end

	local function update_indicator()
		if not lockscreen.screens then
			return
		end
		for _, screen_lock in ipairs(lockscreen.screens) do
			pcall(function()
				if screen_lock.indicator_widget then
					local random_color = mocha_colors[math.random(#mocha_colors)]
					while random_color == screen_lock.indicator_widget.fg do
						random_color = mocha_colors[math.random(#mocha_colors)]
					end
					screen_lock.indicator_widget.fg = random_color
				end
			end)
		end
	end

	local function try_unlock()
		update_status("Unlocking btw...", false)
		local ok = pcall(function()
			if authenticate(lockscreen.password) then
				lockscreen.hide()
			else
				lockscreen.password = ""
				update_indicator()
				update_status("Wrong password!", true)
			end
		end)
		if not ok then
			-- Fail closed: keep the lockscreen and the keyboard grab.
			lockscreen.password = ""
			update_indicator()
			update_status("Unlock error, try again", true)
		end
	end

	update_indicator()

	lockscreen.monitor_off_timer = gears.timer({
		timeout = 10,
		autostart = false,
		single_shot = true,
		callback = function()
			awful.spawn.with_shell("xset dpms force off")
		end,
	})

	lockscreen.keygrabber = awful.keygrabber({
		autostart = false,
		stop_key = nil,
		stop_event = nil,
		keypressed_callback = function(self, modifiers, key, event)
			local t = lockscreen.monitor_off_timer
			if t then
				if t.started then
					t:again()
				else
					t:start()
				end
			end
			if media_actions[key] then
				media_actions[key]()
			elseif key == "BackSpace" then
				if #lockscreen.password > 0 then
					lockscreen.password = lockscreen.password:sub(1, -2)
					update_indicator()
				end
			elseif #key == 1 then
				lockscreen.password = lockscreen.password .. key
				update_indicator()
			end
		end,
		keyreleased_callback = function(self, modifiers, key, event)
			if key == "Return" or key == "KP_Enter" then
				try_unlock()
			end
		end,
		stop_callback = function(self)
			naughty.notification({
				title = "Session Manager",
				message = "Welcome back " .. os.getenv("USER"),
				app_icon = "im-user-online",
			})
			awful.spawn({ "physlock", "-L" })
		end,
		start_callback = function(self)
			awful.spawn({ "physlock", "-l" })
		end,
	})

	pcall(function()
		lockscreen.keygrabber:start()
	end)
	if not lockscreen.keygrabber.grabber then
		-- Another client still holds the keyboard; retry shortly.
		gears.timer.start_new(0.5, function()
			if lockscreen.visible and lockscreen.keygrabber and not lockscreen.keygrabber.grabber then
				pcall(function()
					lockscreen.keygrabber:start()
				end)
			end
			return false
		end)
	end
	lockscreen.monitor_off_timer:start()
end

function lockscreen.hide()
	if not lockscreen.visible then
		return
	end

	lockscreen.visible = false
	if lockscreen.keygrabber then
		pcall(function()
			lockscreen.keygrabber:stop()
		end)
		lockscreen.keygrabber = nil
	end

	if lockscreen.screens then
		for _, screen_lock in ipairs(lockscreen.screens) do
			pcall(function()
				if screen_lock.ui then
					screen_lock.ui.visible = false
					screen_lock.ui:destroy()
					screen_lock.ui = nil
				end
			end)
		end
		lockscreen.screens = {}
		lockscreen.screens = nil
	end

	if lockscreen.monitor_off_timer then
		lockscreen.monitor_off_timer:stop()
		lockscreen.monitor_off_timer = nil
	end

	lockscreen.password = ""
	lockscreen.main_screen = nil

	if lockscreen.naughty_was_suspended ~= nil then
		naughty.suspended = lockscreen.naughty_was_suspended
		lockscreen.naughty_was_suspended = nil
	end

	collectgarbage("collect")
end

-- Lock before every suspend, whatever triggered it.
awful.spawn.with_line_callback({
	"dbus-monitor",
	"--system",
	"type='signal',interface='org.freedesktop.login1.Manager',member='PrepareForSleep'",
}, {
	stdout = function(line)
		if line:find("boolean true", 1, true) then
			lockscreen.show()
		end
	end,
})

return lockscreen
