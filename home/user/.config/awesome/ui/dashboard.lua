-- By nhktmdzhg
---@diagnostic disable: undefined-global
local awful = require("awful")
local gears = require("gears")
local palette = require("themes.mocha")
local theme = require("themes.theme")
local wibox = require("wibox")
local naughty = require("naughty")
local lockscreen = require("ui.lockscreen")
local popup = require("lib.popup")
local animation = require("lib.animation")
local weather = require("ui.weather")

local dashboard = {}

local dashboard_wibox = nil
local dashboard_visible = false

local avatar_path = os.getenv("HOME") .. "/Pictures/getbrick.png"

local function create_avatar_widget()
	return wibox.widget({
		{
			image = avatar_path,
			resize = true,
			forced_height = 100,
			forced_width = 100,
			widget = wibox.widget.imagebox,
		},
		margins = 20,
		widget = wibox.container.margin,
	})
end

local function create_name_widget()
	return wibox.widget({
		{
			text = "Hello Aki",
			font = "Maple Mono NF CN 18",
			halign = "center",
			widget = wibox.widget.textbox,
		},
		fg = palette.text.hex,
		widget = wibox.container.background,
	})
end

local function create_info_rows()
	return {
		{
			create_avatar_widget(),
			create_name_widget(),
			spacing = 10,
			layout = wibox.layout.fixed.horizontal,
		},
		margins = 20,
		widget = wibox.container.margin,
	}
end

local function create_current_playing()
	local textbox = wibox.widget({
		font = "Maple Mono NF CN 12",
		widget = wibox.widget.textbox,
		halign = "center",
		valign = "center",
	})

	local current_widget = wibox.container.background(textbox, nil)
	current_widget.fg = palette.text.hex

	local scroll_container = wibox.container.scroll.horizontal(
		current_widget,
		20,
		40,
		0,
		false,
		300,
		wibox.container.scroll.step_functions.linear_back_and_forth
	)

	gears.timer({
		timeout = 1,
		autostart = true,
		call_now = true,
		callback = function()
			awful.spawn.easy_async(
				{
					"playerctl", "-a", "metadata", "--format",
					"{{playerName}}" .. "\t" .. "{{status}}" .. "\t" .. "{{artist}}" .. "\t" .. "{{title}}",
				},
				function(stdout)
					local playing, paused
					for line in stdout:gmatch("[^\r\n]+") do
						local _, status, artist, title = line:match("^([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)$")
						if title and title ~= "" then
							local entry = { artist = artist, title = title }
							if status == "Playing" and not playing then
								playing = entry
							elseif status == "Paused" and not paused then
								paused = entry
							end
						end
					end
					local current = playing or paused
					local current_song
					if current then
						current_song = current.artist ~= "" and (current.title .. " - " .. current.artist) or current.title
						current_song = "Now Playing: " .. current_song
					else
						current_song = "No song playing"
					end
					if textbox.text ~= current_song then
						textbox.text = current_song
						scroll_container:emit_signal("widget::redraw_needed")
					end
				end
			)
		end,
	})

	return scroll_container
end

local function create_dnd_button()
	local button = wibox.widget({
		{
			text = "󰖔",
			font = "JetBrainsMono Nerd Font Mono 36",
			halign = "center",
			valign = "center",
			widget = wibox.widget.textbox,
		},
		id = "button_bg",
		fg = palette.mauve.hex,
		bg = naughty.suspended and theme.focus or (palette.mauve.hex .. "33"),
		shape = gears.shape.circle,
		widget = wibox.container.background,
		forced_width = 90,
		forced_height = 90,
	})

	local function refresh()
		local bg = button:get_children_by_id("button_bg")[1]
		bg.bg = naughty.suspended and theme.focus or (palette.mauve.hex .. "33")
		bg.fg = naughty.suspended and palette.base.hex or palette.mauve.hex
	end

	button:connect_signal("mouse::enter", function()
		if not naughty.suspended then
			button:get_children_by_id("button_bg")[1].bg = palette.mauve.hex .. "59"
		end
	end)

	button:connect_signal("mouse::leave", refresh)

	button:connect_signal("button::press", function(_, _, _, btn)
		if btn == 1 then
			naughty.suspended = not naughty.suspended
			refresh()
		end
	end)

	return button
end

local function create_media_button(icon, command)
	local button = wibox.widget({
		{
			{
				text = icon,
				font = "JetBrainsMono Nerd Font Mono 16",
				halign = "center",
				widget = wibox.widget.textbox,
			},
			margins = 10,
			widget = wibox.container.margin,
		},
		bg = palette.surface0.hex,
		shape = gears.shape.rounded_rect,
		widget = wibox.container.background,
	})

	-- Click handler
	button:connect_signal("button::press", function(_, _, _, button)
		if button == 1 then
			awful.spawn(command)
		end
	end)

	-- Hover effects
	button:connect_signal("mouse::enter", function()
		button.bg = palette.surface1.hex
	end)

	button:connect_signal("mouse::leave", function()
		button.bg = palette.surface0.hex
	end)

	return button
end

local function create_media_controls()
	return wibox.widget({
		create_media_button("󰒮", { "playerctl", "previous" }),
		create_media_button("󰐎", { "playerctl", "play-pause" }),
		create_media_button("󰒭", { "playerctl", "next" }),
		layout = wibox.layout.flex.horizontal,
		spacing = 8,
	})
end

local function create_control(cfg)
	local muted = false
	local value = 0

	local slider = wibox.widget({
		widget = wibox.widget.slider,
		bar_shape = function(cr, width, height)
			gears.shape.rounded_rect(cr, width, height, 3)
		end,
		bar_height = 25,
		bar_color = palette.surface0.hex,
		bar_active_color = theme.focus,
		handle_shape = gears.shape.rectangle,
		handle_color = theme.focus,
		handle_width = 15,
		handle_border_width = 1,
		handle_border_color = theme.focus,
		minimum = cfg.minimum,
		maximum = cfg.maximum,
	})

	local icon = wibox.widget({
		{
			{
				id = "icon_text",
				text = cfg.icon,
				font = "JetBrainsMono Nerd Font Mono 22",
				valign = "center",
				halign = "center",
				widget = wibox.widget.textbox,
			},
			widget = wibox.container.margin,
			margins = 10,
		},
		id = "icon_bg",
		bg = palette.surface0.hex,
		shape = gears.shape.rounded_rect,
		forced_width = 50,
		widget = wibox.container.background,
	})

	local function update_icon()
		local glyph, color = cfg.icon_for(value, muted)
		icon:get_children_by_id("icon_text")[1].markup = "<span foreground='" .. color .. "'>" .. glyph .. "</span>"
	end

	local updating = false
	local function refresh()
		cfg.get(function(result)
			updating = true
			if result.value then
				value = result.value
				slider.value = value
			end
			muted = result.muted or false
			updating = false
			update_icon()
		end)
	end

	gears.timer({
		timeout = 1,
		call_now = true,
		autostart = true,
		callback = refresh,
	})

	slider:connect_signal("property::value", function(_, new_value)
		if updating then
			return
		end
		value = math.floor(new_value)
		cfg.apply(value)
		update_icon()
	end)

	icon:connect_signal("mouse::enter", function()
		icon:get_children_by_id("icon_bg")[1].bg = palette.surface1.hex
	end)

	icon:connect_signal("mouse::leave", function()
		icon:get_children_by_id("icon_bg")[1].bg = palette.surface0.hex
	end)

	icon:connect_signal("button::press", function(_, _, _, button)
		if button == 1 and cfg.toggle then
			cfg.toggle(function()
				muted = not muted
				update_icon()
			end)
		end
	end)

	return wibox.widget({
		icon,
		{
			slider,
			widget = wibox.container.margin,
			margins = 10,
		},
		layout = wibox.layout.fixed.horizontal,
		forced_height = 50,
	})
end

local function create_volume_control()
	return create_control({
		minimum = 0,
		maximum = 150,
		icon = "\u{F057E}",
		get = function(cb)
			awful.spawn.easy_async({ "wpctl", "get-volume", "@DEFAULT_AUDIO_SINK@" }, function(stdout)
				local vol = stdout:match("Volume: ([%d%.]+)")
				cb({
					value = vol and math.floor(tonumber(vol) * 100) or nil,
					muted = stdout:find("%[MUTED%]") ~= nil,
				})
			end)
		end,
		apply = function(v)
			awful.spawn({ "wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", v .. "%" })
		end,
		toggle = function(cb)
			awful.spawn.easy_async({ "wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle" }, cb)
		end,
		icon_for = function(v, m)
			if m or v == 0 then
				return "\u{F075F}", palette.red.hex
			elseif v < 30 then
				return "\u{F057F}", palette.blue.hex
			elseif v < 70 then
				return "\u{F0580}", palette.blue.hex
			else
				return "\u{F057E}", palette.blue.hex
			end
		end,
	})
end

local function create_brightness_control()
	return create_control({
		minimum = 0,
		maximum = 95,
		icon = "\u{F0599}",
		get = function(cb)
			awful.spawn.easy_async({ "brightnessctl", "i" }, function(stdout)
				local cur = tonumber(stdout:match("Current brightness: (%d+)"))
					or tonumber(stdout:match("brightness: (%d+)"))
				local max = tonumber(stdout:match("Max brightness: (%d+)"))
					or tonumber(stdout:match("max_brightness: (%d+)"))
					or 65535
				cb({ value = cur and max > 0 and math.floor((cur / max) * 100) or nil })
			end)
		end,
		apply = function(v)
			awful.spawn({ "brightnessctl", "set", v .. "%" })
		end,
		icon_for = function(v)
			if v == 0 then
				return "\u{F00DE}", palette.overlay1.hex
			elseif v < 30 then
				return "\u{F00DE}", palette.yellow.hex
			elseif v < 70 then
				return "\u{F00DF}", palette.yellow.hex
			else
				return "\u{F0599}", palette.yellow.hex
			end
		end,
	})
end

local function create_round_button(icon, color, cmd)
	local button = wibox.widget({
		{
			text = icon,
			font = "JetBrainsMono Nerd Font Mono 36",
			halign = "center",
			valign = "center",
			widget = wibox.widget.textbox,
		},
		id = "button_bg",
		fg = color,
		bg = color .. "33",
		shape = gears.shape.circle,
		widget = wibox.container.background,
		forced_width = 90,
		forced_height = 90,
	})

	button:connect_signal("mouse::enter", function()
		button:get_children_by_id("button_bg")[1].bg = color .. "59"
	end)

	button:connect_signal("mouse::leave", function()
		button:get_children_by_id("button_bg")[1].bg = color .. "33"
	end)

	button:connect_signal("button::press", function(_, _, _, button)
		if button == 1 then
			if type(cmd) == "function" then
				cmd()
			else
				awful.spawn(cmd)
			end
		end
	end)

	return button
end

local function confirm(msg, cmd)
	awful.spawn.easy_async_with_shell(
		"printf 'Yes\\nNo\\n' | rofi -dmenu -i -p '" .. msg .. "'",
		function(stdout)
			if stdout:match("^Yes") then
				awful.spawn(cmd)
			end
		end
	)
end

local function create_power_grid()
	local grid_content = wibox.widget({
		layout = wibox.layout.grid,
		spacing = 10,
		forced_num_cols = 5,
	})

	local btn_lists = {
		create_dnd_button(),
		create_round_button("", palette.blue.hex, function()
			lockscreen.show()
		end),
		create_round_button("", palette.red.hex, function()
			confirm("Power off?", { "systemctl", "poweroff" })
		end),
		create_round_button("󰜉", palette.yellow.hex, function()
			confirm("Reboot?", { "systemctl", "reboot" })
		end),
		create_round_button("󰍃", palette.green.hex, function()
			confirm("Log out?", { "loginctl", "terminate-user", os.getenv("USER") })
		end),
	}

	for _, btn in ipairs(btn_lists) do
		grid_content:add(btn)
	end

	return grid_content
end

function dashboard.create()
	if dashboard_wibox then
		return
	end

	dashboard_wibox = wibox({
		screen = screen.primary,
		width = screen.primary.geometry.width / 2,
		height = 580,
		x = screen.primary.geometry.width / 4,
		y = 30,
		ontop = true,
		visible = false,
		bg = "#000000cc",
		border_width = 2,
		border_color = theme.focus,
		type = "dock",
		shape = gears.shape.rounded_rect,
	})

	dashboard_wibox:setup({
		{
			{
				{
					{
						{
							{
								create_info_rows(),
								halign = "center",
								widget = wibox.container.place,
							},
							{
								create_current_playing(),
								halign = "center",
								widget = wibox.container.place,
							},
							{
								create_media_controls(),
								halign = "center",
								widget = wibox.container.place,
							},
							spacing = 10,
							layout = wibox.layout.fixed.vertical,
						},
						bg = palette.surface0.hex .. "99",
						shape = function(cr, w, h)
							gears.shape.rounded_rect(cr, w, h, 10)
						end,
						widget = wibox.container.background,
					},
					weather.create(),
					spacing = 20,
					layout = wibox.layout.flex.horizontal,
				},
				{
					create_volume_control(),
					halign = "center",
					widget = wibox.container.place,
				},
				{
					create_brightness_control(),
					halign = "center",
					widget = wibox.container.place,
				},
				{
					create_power_grid(),
					halign = "center",
					widget = wibox.container.place,
				},
				spacing = 10,
				layout = wibox.layout.fixed.vertical,
			},
			margins = 20,
			widget = wibox.container.margin,
		},
		valign = "top",
		widget = wibox.container.place,
	})
end

function dashboard.toggle()
	dashboard.create()
	if dashboard_visible then
		dashboard.hide()
	else
		dashboard.show()
	end
end

function dashboard.show()
	dashboard.create()
	if dashboard_wibox then
		popup.show(dashboard_wibox, dashboard.hide)
		dashboard_visible = true
		dashboard_wibox.y = dashboard_wibox.screen.workarea.y - dashboard_wibox.height
		dashboard_wibox.visible = true
		animation.slide_y(dashboard_wibox, 30)
	end
end

function dashboard.hide()
	if not dashboard_wibox or not dashboard_visible then
		return
	end
	dashboard_visible = false
	popup.hide()
	animation.slide_y(dashboard_wibox, dashboard_wibox.screen.workarea.y - dashboard_wibox.height, function()
		dashboard_wibox.visible = false
	end)
end

return dashboard
