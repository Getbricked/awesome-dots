local awful = require("awful")
local key = require("awful.key")
local button = require("awful.button")
local keyboard = require("awful.keyboard")
local tag = require("awful.tag")
local screen = require("awful.screen")
local spawn = require("awful.spawn")
local gears = require("gears")
local settings = require("config.settings")
local scrolling = require("lib.layout.scrolling")

local super = "Mod4"
local alt = "Mod1"
local ctrl = "Control"
local shift = "Shift"

local lockscreen = require("ui.lockscreen")
local dashboard = require("ui.dashboard")
local notification_center = require("ui.notification_center")
local keybinds_help = require("ui.keybinds_help")
local wallpaper = require("lib.wallpaper")
local calendar = require("ui.calendar")
local daily_notes = require("ui.daily_notes")
local nightmode = require("lib.nightmode")
local notifications = require("lib.notifications")
local media = require("lib.media")
local window = require("lib.window")
local tag_switcher = require("ui.tag_switcher")

-- Switchers (hold modifier, Tab cycles, release picks)
tag_switcher.tags({ super })
tag_switcher.windows({ alt })

-- Mouse
awful.mouse.append_global_mousebindings({
	button({}, 3, function()
		spawn("rofi -show drun")
	end),
	button({}, 4, tag.viewprev),
	button({}, 5, tag.viewnext),
})

keyboard.append_global_keybindings({
	-- Session
	key({ super, ctrl }, "r", awesome.restart),
	key({ super, ctrl }, "q", awesome.quit),
	key({ super }, "l", function()
		lockscreen.show()
	end),

	-- Apps
	key({ super }, "Return", function()
		spawn(settings.terminal)
	end),
	key({ super }, "d", function()
		spawn("rofi -show drun")
	end),
	key({ super, alt }, "v", function()
		spawn.with_shell("CM_LAUNCHER=rofi clipmenu")
	end),
	key({ super }, "v", function()
		spawn("env GTK_THEME=Flat-Remix-GTK-Blue-Dark pavucontrol")
	end),
	key({ super }, "e", function()
		spawn("thunar")
	end),
	key({ super }, "w", function()
		wallpaper.select()
	end),
	key({ super }, "b", function()
		spawn("xdg-open https://about:blank")
	end),

	-- Menus / overlays
	key({ super }, "a", function()
		dashboard.toggle()
	end),
	key({ super }, "p", function()
		notification_center.toggle()
	end),
	key({ super }, "h", function()
		keybinds_help.toggle()
	end),
	key({ super }, "c", function()
		calendar.toggle()
	end),
	key({ super }, "n", function()
		daily_notes.toggle()
	end),
	key({ super, shift }, "n", function()
		nightmode.select()
	end),

	-- Tag / window focus
	key({ super }, "Escape", tag.history.restore),
	key({ super }, "Left", function()
		awful.client.focus.global_bydirection("left")
		if client.focus then
			client.focus:raise()
			scrolling.reveal(client.focus)
		end
	end),
	key({ super }, "Right", function()
		awful.client.focus.global_bydirection("right")
		if client.focus then
			client.focus:raise()
			scrolling.reveal(client.focus)
		end
	end),
	key({ super }, "Up", function()
		awful.client.focus.global_bydirection("up")
		if client.focus then
			client.focus:raise()
		end
	end),
	key({ super }, "Down", function()
		awful.client.focus.global_bydirection("down")
		if client.focus then
			client.focus:raise()
		end
	end),

	-- Layout / window management
	key({ super }, "space", function()
		local c = client.focus
		if c and c.valid then
			c.floating = not c.floating

			if c.floating then
				awful.placement.centered(c, { honor_workarea = true })
			end
		end
	end),
	key({ super, ctrl }, "space", function()
		awful.layout.inc(1)
	end),
	key({ super }, "s", function()
		local t = awful.screen.focused().selected_tag
		if not t then
			return
		end
		local on
		for _, c in ipairs(t:clients()) do
			if on == nil then
				on = not c.keep_mapped
			end
			c.keep_mapped = on
		end
		if on ~= nil then
			notifications.notify("keep_mapped", "Stream-park", on and "Enabled" or "Disabled")
		end
	end),
	key({ super, shift }, "b", function()
		for s in _G.screen do
			if s.mywibox then
				s.wibar_hidden = s.mywibox.visible
				s.mywibox.visible = not s.wibar_hidden
			end
		end
	end),

	-- Layout / window sizing
	key({ super, shift }, "Left", function()
		local c = client.focus
		if c and c.valid then
			local t = awful.screen.focused().selected_tag
			if c.floating or (t and t.layout == awful.layout.suit.floating) then
				c:relative_move(80, 0, -160, 0)
			elseif t and t.layout == scrolling then
				scrolling.adjust(t, -0.05)
			else
				tag.incmwfact(-0.05)
			end
		end
	end),
	key({ super, shift }, "Right", function()
		local c = client.focus
		if c and c.valid then
			local t = awful.screen.focused().selected_tag
			if c.floating or (t and t.layout == awful.layout.suit.floating) then
				c:relative_move(-80, 0, 160, 0)
			elseif t and t.layout == scrolling then
				scrolling.adjust(t, 0.05)
			else
				tag.incmwfact(0.05)
			end
		end
	end),
	key({ super, shift }, "Up", function()
		local c = client.focus
		if c and c.valid then
			local t = awful.screen.focused().selected_tag
			if c.floating or (t and t.layout == awful.layout.suit.floating) then
				c:relative_move(0, 80, 0, -160)
			else
				tag.incnmaster(1, nil, true)
			end
		end
	end),
	key({ super, shift }, "Down", function()
		local c = client.focus
		if c and c.valid then
			local t = awful.screen.focused().selected_tag
			if c.floating or (t and t.layout == awful.layout.suit.floating) then
				c:relative_move(0, -80, 0, 160)
			else
				tag.incnmaster(-1, nil, true)
			end
		end
	end),

	-- Move windows between tags / screens
	key({ super, alt }, "Left", function()
		window.move("left", true)
	end),
	key({ super, alt }, "Right", function()
		window.move("right", true)
	end),
	key({ super, ctrl }, "Left", function()
		window.move("left")
	end),
	key({ super, ctrl }, "Right", function()
		window.move("right")
	end),

	-- Tags (numrow)
	key({
		modifiers = { super },
		keygroup = "numrow",
		on_press = function(index)
			local s = screen.focused()
			local tag = s.tags[index]
			if tag then
				-- Let the WM restore the tag's last focused client (and its
				-- scroll offset) instead of forcing the first column.
				tag:view_only()
			end
		end,
	}),
	key({
		modifiers = { super, ctrl },
		keygroup = "numrow",
		on_press = function(index)
			local s = screen.focused()
			local tag = s.tags[index]
			if tag then
				awful.tag.viewtoggle(tag)
			end
		end,
	}),
	key({
		modifiers = { super, shift },
		keygroup = "numrow",
		on_press = function(index)
			if client.focus then
				local tag = client.focus.screen.tags[index]
				if tag then
					client.focus:move_to_tag(tag)
					tag:view_only()
				end
			end
		end,
	}),
	key({
		modifiers = { super, ctrl, shift },
		keygroup = "numrow",
		on_press = function(index)
			if client.focus then
				local tag = client.focus.screen.tags[index]
				if tag then
					client.focus:toggle_tag(tag)
				end
			end
		end,
	}),
	-- Layouts (numpad)
	key({
		modifiers = { super },
		keygroup = "numpad",
		on_press = function(index)
			local t = screen.focused().selected_tag
			if t then
				t.layout = t.layouts[index] or t.layout
			end
		end,
	}),

	-- Screenshot
	key({ super, shift }, "s", function()
		spawn.with_shell("systemctl --user stop clipmenud.service")
		local ss = awful.screenshot({
			interactive = true,
			directory = "/tmp",
		})

		ss:connect_signal("file::saved", function(_, file_path)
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
	end),

	-- Hardware / media keys
	key({}, "XF86MonBrightnessUp", function()
		spawn("brightnessctl s +10%")
		awesome.emit_signal("widget::brightness")
	end),
	key({}, "XF86MonBrightnessDown", function()
		awful.spawn.easy_async_with_shell("brightnessctl i", function(stdout)
			local level = tonumber(stdout:match("(%d+)%%"))
			if level and level > 10 then
				spawn("brightnessctl s " .. (level - 10) .. "%")
			end
			awesome.emit_signal("widget::brightness")
		end)
	end),
	key({}, "XF86AudioRaiseVolume", function()
		spawn("pactl set-sink-volume @DEFAULT_SINK@ +5%", false)
		awesome.emit_signal("widget::volume")
	end),
	key({}, "XF86AudioLowerVolume", function()
		spawn("pactl set-sink-volume @DEFAULT_SINK@ -5%", false)
		awesome.emit_signal("widget::volume")
	end),
	key({}, "XF86AudioMute", function()
		spawn("pactl set-sink-mute @DEFAULT_SINK@ toggle", false)
		awesome.emit_signal("widget::volume")
	end),
	key({}, "XF86AudioMicMute", function()
		spawn("pactl set-source-mute @DEFAULT_SOURCE@ toggle", false)
		awesome.emit_signal("widget::volume")
	end),
	key({}, "XF86AudioPlay", function()
		media.control("play-pause")
	end),
	key({}, "XF86AudioPrev", function()
		media.control("previous")
	end),
	key({}, "XF86AudioNext", function()
		media.control("next")
	end),
	key({}, "XF86AudioStop", function()
		media.control("stop")
	end),
	key({}, "XF86TouchpadToggle", function()
		spawn.with_shell("xinput set-prop $(xinput list --id-only '" .. settings.touchpad.name .. "') 325 0")
	end),
	key({}, "XF86WLAN", function()
		spawn("nmcli radio wifi toggle", false)
	end),
	key({}, "XF86Bluetooth", function()
		spawn.with_shell("bluetoothctl power off && sleep 1 && bluetoothctl power on")
	end),
	key({}, "XF86Sleep", function()
		spawn("systemctl suspend", false)
	end),
})

-- Mouse bindings on clients
client.connect_signal("request::default_mousebindings", function()
	awful.mouse.append_client_mousebindings({
		button({}, 1, function(c)
			c:activate({ context = "mouse_click" })
		end),
		button({ super }, 1, function(c)
			if c.maximized then
				c.maximized = false
				c.maximized_vertical = false
				c.maximized_horizontal = false
			end
			if not c.floating then
				c._was_tiled = true
				local geo = c:geometry()
				c.floating = true
				c:geometry(geo)
			end
			c._drag_start = mouse.coords()
			c:activate({ context = "mouse_click" })
			awful.mouse.client.move(c)
		end),
		button({ super }, 3, function(c)
			c:activate({ context = "mouse_click" })
			awful.mouse.client.resize(c)
		end),
	})
end)

awful.mouse.resize.add_leave_callback(function(c)
	if c._was_tiled then
		c._was_tiled = nil
		local finish = mouse.coords()
		local wa = c.screen and c.screen.workarea
		if wa then
			local midpoint = wa.x + wa.width / 2
			if finish.x < midpoint then
				c:to_primary_section()
			else
				c:to_secondary_section()
			end
		end
		c.floating = false
	end
end, "mouse.move")

-- Keybindings on focused client
client.connect_signal("request::default_keybindings", function()
	keyboard.append_client_keybindings({
		key({ super }, "f", function(c)
			if c.fullscreen then
				c.fullscreen = false
				-- Clients reopened from a fullscreen state may come back maximized,
				-- which awesome treats as floating and keeps out of the layout.
				c.maximized = false
				c.maximized_horizontal = false
				c.maximized_vertical = false
				awful.layout.arrange(c.screen)
			else
				c.fullscreen = true
			end
			c:raise()
		end),
		key({ super }, "q", function(c)
			c:kill()
		end),
		key({ super, shift }, "q", function()
			local c = client.focus
			if c and c.valid and c.pid then
				spawn("kill -9 " .. c.pid)
			end
		end),
	})
end)
